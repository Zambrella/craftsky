import 'dart:async';

import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/feed/models/interaction_write_response.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_comment_section.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/pages/post_thread_page.dart';
import 'package:craftsky_app/feed/providers/post_comment_section_provider.dart'
    hide PostCommentSection;
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/feed/widgets/post_interaction_summary.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/auth_session_fakes.dart';
import '../../fakes/recording_messenger.dart';
import '../../test_support/member_browsing_context.dart';
import '../fakes/fake_post_repository.dart';

final class _ThreadPinRegistryStorage implements SessionRegistryStorage {
  new()
    : value = SessionRegistry.empty().upsertAndActivate(
        token: 'token-alice',
        did: 'did:plc:alice',
        handle: 'alice.craftsky.social',
      );

  SessionRegistry value;

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

Post _rootPost(
  String text, {
  int likeCount = 0,
  int repostCount = 0,
  int quoteCount = 0,
  bool viewerHasLiked = false,
  bool viewerHasReposted = false,
}) => Post(
  uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
  cid: 'bafyroot',
  rkey: 'root',
  text: text,
  tags: const [],
  createdAt: DateTime.utc(2026, 7, 16),
  indexedAt: DateTime.utc(2026, 7, 16),
  author: PostAuthor(
    did: 'did:plc:alice',
    handle: 'alice.craftsky.social',
  ),
  likeCount: likeCount,
  repostCount: repostCount,
  quoteCount: quoteCount,
  replyCount: 0,
  viewerHasLiked: viewerHasLiked,
  viewerHasReposted: viewerHasReposted,
  viewerHasSaved: false,
  sponsored: false,
);

PostCommentSection _section(
  String text, {
  int likeCount = 0,
  int repostCount = 0,
  int quoteCount = 0,
  bool viewerHasLiked = false,
  bool viewerHasReposted = false,
  List<CommentItem> comments = const [],
}) => PostCommentSection(
  post: _rootPost(
    text,
    likeCount: likeCount,
    repostCount: repostCount,
    quoteCount: quoteCount,
    viewerHasLiked: viewerHasLiked,
    viewerHasReposted: viewerHasReposted,
  ),
  sort: CommentSort.oldest,
  comments: CommentPage(items: comments),
);

Post _responsePost({
  required String did,
  required String rkey,
  required PostRef parent,
  int likeCount = 2,
}) {
  final root = PostRef(
    uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
    cid: 'bafyroot',
  );
  return _rootPost('response $rkey', likeCount: likeCount).copyWith(
    uri: 'at://$did/social.craftsky.feed.post/$rkey',
    cid: 'bafy$rkey',
    rkey: rkey,
    author: PostAuthor(did: did, handle: '$rkey.craftsky.social'),
    reply: PostReply(root: root, parent: parent),
  );
}

InteractionWriteResponse _interaction(Post post) => InteractionWriteResponse(
  uri: 'at://did:plc:viewer/social.craftsky.feed.like/interaction',
  cid: 'bafyinteraction',
  rkey: 'interaction',
  subject: PostRef(uri: post.uri, cid: post.cid),
  createdAt: DateTime.utc(2026, 9, 6),
);

Post _post({required String rkey, required String text, PostReply? reply}) =>
    Post(
      uri: 'at://did:plc:alice/social.craftsky.feed.post/$rkey',
      cid: 'bafy$rkey',
      rkey: rkey,
      text: text,
      tags: const [],
      createdAt: DateTime.utc(2026, 7, 16),
      indexedAt: DateTime.utc(2026, 7, 16),
      author: PostAuthor(
        did: 'did:plc:alice',
        handle: 'alice.craftsky.social',
      ),
      likeCount: 0,
      repostCount: 0,
      replyCount: 0,
      viewerHasLiked: false,
      viewerHasReposted: false,
      viewerHasSaved: false,
      sponsored: false,
      reply: reply,
    );

Future<GoRouter> _pumpThreadRoute(
  WidgetTester tester, {
  required FakePostRepository repository,
  required RecordingMessenger messenger,
  bool openDirectly = false,
}) async {
  const postLocation = '/posts/did%3Aplc%3Aalice/root';
  final router = GoRouter(
    initialLocation: openDirectly ? postLocation : '/feed',
    routes: [
      GoRoute(
        path: '/feed',
        builder: (_, _) => const Scaffold(body: Text('Feed destination')),
      ),
      GoRoute(
        path: '/posts/:did/:rkey',
        builder: (_, state) => FormFactorWidget(
          child: PostThreadPage(
            did: Did.parse(state.pathParameters['did']!),
            rkey: RecordKey.parse(state.pathParameters['rkey']!),
          ),
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        testMemberBrowsingOverride,
        postRepositoryProvider.overrideWithValue(repository),
        authSessionProvider.overrideWith(
          () => SignedInAuthSession(did: 'did:plc:alice'),
        ),
      ],
      child: MessengerScope(
        messenger: messenger,
        child: MaterialApp.router(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    ),
  );
  if (!openDirectly) unawaited(router.push<void>(postLocation));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  for (final openDirectly in [true, false]) {
    testWidgets('Back returns to the feed (direct link: $openDirectly)', (
      tester,
    ) async {
      final router = await _pumpThreadRoute(
        tester,
        repository: FakePostRepository(
          onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
              _section('thread root'),
        ),
        messenger: RecordingMessenger(),
        openDirectly: openDirectly,
      );

      expect(find.text('thread root'), findsOneWidget);
      expect(router.canPop(), !openDirectly);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Feed destination'), findsOneWidget);
    });
  }

  testWidgets('Android system Back from a direct link opens the feed', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _pumpThreadRoute(
      tester,
      repository: FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section('thread root'),
      ),
      messenger: RecordingMessenger(),
      openDirectly: true,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Feed destination'), findsOneWidget);
  });

  testWidgets('guest detail hides the standalone comment prompt', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 932);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _pumpThread(
      tester,
      FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section('Public thread root'),
      ),
      guest: true,
    );
    expect(find.text('Public thread root'), findsOneWidget);
    expect(find.byKey(const ValueKey('threadStickyReplyPrompt')), findsNothing);
    expect(find.byKey(const ValueKey('threadInlineReplyPrompt')), findsNothing);
    expect(find.byType(PostCard), findsOneWidget);
  });

  for (final showComments in [false, true]) {
    for (final hasComments in [false, true]) {
      testWidgets(
        'comments entry scrolls past long post: $showComments, '
        'comments: $hasComments',
        (tester) async {
          final rootRef = PostRef(
            uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
            cid: 'bafyroot',
          );
          await _pumpThread(
            tester,
            FakePostRepository(
              onCommentSection:
                  (did, rkey, {cursor, sort, focus, limit}) async => _section(
                    List.filled(60, 'A long project update.').join('\n'),
                    comments: [
                      if (hasComments)
                        CommentItem(
                          placement: CommentPlacement.normal,
                          replies: const ReplyPage(loaded: false, items: []),
                          post: _responsePost(
                            did: 'did:plc:bob',
                            rkey: 'first-comment',
                            parent: rootRef,
                          ),
                        ),
                    ],
                  ),
            ),
            showComments: showComments,
          );
          final scrollable = tester.state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(YarnRefreshScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(scrollable.position.pixels, showComments ? greaterThan(0) : 0);
          expect(find.byType(TextField), findsNothing);
          if (showComments && hasComments) {
            expect(
              find.text('response first-comment').hitTestable(),
              findsOneWidget,
            );
          }
          // A rebuild after the user scrolls must not force them back down.
          scrollable.position.jumpTo(0);
          await tester.pumpAndSettle();
          expect(scrollable.position.pixels, 0);
        },
      );
    }
  }

  testWidgets('detail comment button still opens the comment composer', (
    tester,
  ) async {
    await _pumpThread(
      tester,
      FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section('Thread root'),
      ),
    );
    await tester.tap(find.byIcon(CraftskyIconsBold.comment).first);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.widgetWithText(ChunkyButton, 'Comment'), findsOneWidget);
  });

  for (final hasReposted in [false, true]) {
    testWidgets(
      'root repost menu offers Quote when viewerHasReposted is $hasReposted',
      (tester) async {
        await _pumpThread(
          tester,
          FakePostRepository(
            onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
                _section('thread root', viewerHasReposted: hasReposted),
          ),
        );

        await tester.tap(find.byIcon(CraftskyIconsBold.repost));
        await tester.pumpAndSettle();

        expect(find.text(hasReposted ? 'Unrepost' : 'Repost'), findsOneWidget);
        expect(find.text('Quote'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'muted comments and replies use subtle, contextual placeholders',
    (
      tester,
    ) async {
      final rootRef = PostRef(
        uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
        cid: 'bafyroot',
      );
      final mutedComment =
          _responsePost(
            did: 'did:plc:bob',
            rkey: 'muted-comment',
            parent: rootRef,
          ).copyWith(
            availability: 'muted',
            relationship: const ContentRelationship(
              state: 'muted',
              revealable: true,
            ),
          );
      final visibleComment = _responsePost(
        did: 'did:plc:carol',
        rkey: 'visible-comment',
        parent: rootRef,
      );
      final mutedReply =
          _responsePost(
            did: 'did:plc:dave',
            rkey: 'muted-reply',
            parent: PostRef(uri: visibleComment.uri, cid: visibleComment.cid),
          ).copyWith(
            availability: 'muted',
            relationship: const ContentRelationship(
              state: 'muted',
              revealable: true,
            ),
          );
      final section = _section(
        'thread root',
        comments: [
          CommentItem(
            post: mutedComment,
            placement: CommentPlacement.normal,
            replies: const ReplyPage(loaded: false, items: []),
          ),
          CommentItem(
            post: visibleComment,
            placement: CommentPlacement.normal,
            replies: ReplyPage(
              loaded: true,
              items: [ReplyItem(post: mutedReply, flattened: false)],
            ),
          ),
        ],
      );

      await _pumpThread(
        tester,
        FakePostRepository(
          onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
              section,
        ),
      );

      for (final (post, label) in [
        (mutedComment, 'Comment from a muted account'),
        (mutedReply, 'Reply from a muted account'),
      ]) {
        final card = find.byWidgetPredicate(
          (widget) => widget is PostCard && widget.post.uri == post.uri,
        );
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: card, matching: find.text(label)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.byType(CraftskyCard)),
          findsNothing,
        );
      }
      expect(find.text('Show comment'), findsOneWidget);
      expect(find.text('Post from a muted account'), findsNothing);
    },
  );

  testWidgets('shows comment skeletons during the initial thread load', (
    tester,
  ) async {
    final pending = Completer<PostCommentSection>();
    final repository = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) =>
          pending.future,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testMemberBrowsingOverride,
          postRepositoryProvider.overrideWithValue(repository),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FormFactorWidget(
            child: PostThreadPage(
              did: Did.parse('did:plc:alice'),
              rkey: RecordKey.parse('root'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(CraftskySkeletonList), findsOneWidget);
    expect(find.byType(CommentRowSkeleton), findsWidgets);
  });

  testWidgets('pulling a short post detail reloads the post and comments', (
    tester,
  ) async {
    var calls = 0;
    final pending = Completer<PostCommentSection>();
    await _pumpThread(
      tester,
      FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) {
          calls++;
          if (calls == 1) return Future.syncValue(_section('original post'));
          return pending.future;
        },
      ),
    );

    expect(find.text('original post'), findsOneWidget);
    expect(find.byType(YarnRefreshScrollView), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(calls, 2);
    expect(find.text('original post'), findsOneWidget);
    final root = _rootPost('updated post');
    pending.complete(
      _section(
        'updated post',
        likeCount: 2,
        comments: [
          CommentItem(
            post: _responsePost(
              did: 'did:plc:bob',
              rkey: 'new-comment',
              parent: PostRef(uri: root.uri, cid: root.cid),
            ),
            placement: CommentPlacement.normal,
            replies: const ReplyPage(loaded: false, items: []),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('updated post'), findsOneWidget);
    expect(find.text('response new-comment'), findsOneWidget);
    expect(find.text('original post'), findsNothing);
    expect(find.byType(PostInteractionSummary), findsOneWidget);
  });

  testWidgets(
    'AT-001 renders the root summary immediately after the card',
    (tester) async {
      final response =
          _rootPost(
            'liked response',
            likeCount: 9,
            repostCount: 8,
            quoteCount: 7,
          ).copyWith(
            uri: 'at://did:plc:bob/social.craftsky.feed.post/comment',
            cid: 'bafycomment',
            rkey: 'comment',
            author: PostAuthor(
              did: 'did:plc:bob',
              handle: 'bob.craftsky.social',
            ),
            reply: PostReply(
              root: PostRef(
                uri: AtUri.parse(
                  'at://did:plc:alice/social.craftsky.feed.post/root',
                ),
                cid: Cid.parse('bafyroot'),
              ),
              parent: PostRef(
                uri: AtUri.parse(
                  'at://did:plc:alice/social.craftsky.feed.post/root',
                ),
                cid: Cid.parse('bafyroot'),
              ),
            ),
          );
      final section = _section(
        'thread root',
        likeCount: 3,
        quoteCount: 1,
        comments: [
          CommentItem(
            post: response,
            placement: CommentPlacement.normal,
            replies: const ReplyPage(loaded: false, items: []),
          ),
        ],
      );

      await _pumpThread(
        tester,
        FakePostRepository(
          onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
              section,
        ),
      );

      final summary = find.byType(PostInteractionSummary);
      final rootCard = find.byWidgetPredicate(
        (widget) => widget is PostCard && widget.post.uri == section.post.uri,
      );
      final responseCard = find.byWidgetPredicate(
        (widget) => widget is PostCard && widget.post.uri == response.uri,
      );
      final rootSliver = find.ancestor(
        of: rootCard,
        matching: find.byType(SliverToBoxAdapter),
      );

      expect(summary, findsOneWidget);
      expect(
        tester.widget<PostInteractionSummary>(summary).post.uri,
        section.post.uri,
      );
      expect(
        find.descendant(of: rootSliver, matching: summary),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(rootCard).dy,
        lessThan(tester.getTopLeft(summary).dy),
      );
      expect(
        tester.getTopLeft(summary).dy,
        lessThan(tester.getTopLeft(responseCard).dy),
      );
    },
  );

  for (final responseType in ['comment', 'nested reply']) {
    testWidgets(
      'AT-005 $responseType View likes opens the response-specific route',
      (tester) async {
        final rootRef = PostRef(
          uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
          cid: 'bafyroot',
        );
        final comment = _responsePost(
          did: 'did:plc:bob',
          rkey: 'c1',
          parent: rootRef,
        );
        final nested = _responsePost(
          did: 'did:plc:carol',
          rkey: 'r1',
          parent: PostRef(uri: comment.uri, cid: comment.cid),
        );
        final target = responseType == 'comment' ? comment : nested;
        final section = _section(
          'thread root',
          likeCount: 1,
          comments: [
            CommentItem(
              post: comment,
              placement: CommentPlacement.normal,
              replies: ReplyPage(
                loaded: true,
                items: responseType == 'nested reply'
                    ? [ReplyItem(post: nested, flattened: false)]
                    : const [],
              ),
            ),
          ],
        );
        Uri? opened;
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => FormFactorWidget(
                child: PostThreadPage(
                  did: Did.parse('did:plc:alice'),
                  rkey: RecordKey.parse('root'),
                ),
              ),
            ),
            GoRoute(
              path: '/posts/:did/:rkey/likes',
              builder: (_, state) {
                opened = state.uri;
                return const Scaffold(body: Text('Response likes'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        await _pumpThreadRouter(
          tester,
          FakePostRepository(
            onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
                section,
          ),
          router,
        );

        final targetCard = find.byWidgetPredicate(
          (widget) => widget is PostCard && widget.post.uri == target.uri,
        );
        await tester.ensureVisible(targetCard);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: targetCard,
            matching: find.byIcon(CraftskyIconsBold.more),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('View likes'), findsOneWidget);
        expect(find.text('View reposts'), findsNothing);
        expect(find.text('View quotes'), findsNothing);
        expect(find.byType(PostInteractionSummary), findsOneWidget);
        expect(
          tester
              .widget<PostInteractionSummary>(
                find.byType(PostInteractionSummary),
              )
              .post
              .uri,
          section.post.uri,
        );

        await tester.tap(find.text('View likes'));
        await tester.pumpAndSettle();

        expect(
          Uri.decodeComponent(opened!.path),
          '/posts/${target.author.did}/${target.rkey}/likes',
        );
        expect(opened!.path, isNot(contains('/did:plc:alice/root/likes')));
      },
    );
  }

  testWidgets(
    'AT-005 zero-like response and root omit response interaction actions',
    (tester) async {
      final rootRef = PostRef(
        uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
        cid: 'bafyroot',
      );
      final comment = _responsePost(
        did: 'did:plc:bob',
        rkey: 'c0',
        parent: rootRef,
        likeCount: 0,
      );
      await _pumpThread(
        tester,
        FakePostRepository(
          onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
              _section(
                'thread root',
                comments: [
                  CommentItem(
                    post: comment,
                    placement: CommentPlacement.normal,
                    replies: const ReplyPage(loaded: false, items: []),
                  ),
                ],
              ),
        ),
      );

      for (final card in find.byType(PostCard).evaluate()) {
        final menu = find.descendant(
          of: find.byWidget(card.widget),
          matching: find.byIcon(CraftskyIconsBold.more),
        );
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(find.text('View likes'), findsNothing);
        expect(find.text('View reposts'), findsNothing);
        expect(find.text('View quotes'), findsNothing);
        await tester.tapAt(Offset.zero);
        await tester.pumpAndSettle();
      }
      expect(find.byType(PostInteractionSummary), findsNothing);
    },
  );

  testWidgets(
    'REG-002 summary is root-only and View likes is positive-response-only',
    (tester) async {
      final rootRef = PostRef(
        uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
        cid: 'bafyroot',
      );
      final comment = _responsePost(
        did: 'did:plc:bob',
        rkey: 'comment',
        parent: rootRef,
      );
      final nested = _responsePost(
        did: 'did:plc:carol',
        rkey: 'nested',
        parent: PostRef(uri: comment.uri, cid: comment.cid),
      );
      final unliked = _responsePost(
        did: 'did:plc:dana',
        rkey: 'unliked',
        parent: rootRef,
        likeCount: 0,
      );
      final section = _section(
        'thread root',
        likeCount: 4,
        repostCount: 3,
        quoteCount: 2,
        comments: [
          CommentItem(
            post: comment,
            placement: CommentPlacement.normal,
            replies: ReplyPage(
              loaded: true,
              items: [ReplyItem(post: nested, flattened: false)],
            ),
          ),
          CommentItem(
            post: unliked,
            placement: CommentPlacement.normal,
            replies: const ReplyPage(loaded: false, items: []),
          ),
        ],
      );

      await _pumpThread(
        tester,
        FakePostRepository(
          onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
              section,
        ),
      );

      expect(find.byType(PostInteractionSummary), findsOneWidget);
      expect(
        tester
            .widget<PostInteractionSummary>(
              find.byType(PostInteractionSummary),
            )
            .post
            .uri,
        section.post.uri,
      );

      for (final expectation in [
        (post: section.post, viewLikes: false),
        (post: comment, viewLikes: true),
        (post: nested, viewLikes: true),
        (post: unliked, viewLikes: false),
      ]) {
        final card = find.byWidgetPredicate(
          (widget) =>
              widget is PostCard && widget.post.uri == expectation.post.uri,
        );
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        final menu = tester.widget<CraftskyContextMenuButton>(
          find.descendant(
            of: card,
            matching: find.byType(CraftskyContextMenuButton),
          ),
        );
        final labels = menu.groups
            .expand((group) => group.items)
            .map((item) => item.text);
        expect(labels.contains('View likes'), expectation.viewLikes);
        expect(labels, isNot(contains('View reposts')));
        expect(labels, isNot(contains('View quotes')));
        expect(
          find.descendant(
            of: card,
            matching: find.byType(PostInteractionSummary),
          ),
          findsNothing,
        );
      }
    },
  );

  for (final destination in [
    (
      label: '3 Likes',
      child: 'likes',
      expected: '/posts/did:plc:alice/root/likes',
    ),
    (
      label: '2 Reposts',
      child: 'reposts',
      expected: '/posts/did:plc:alice/root/reposts',
    ),
    (
      label: '1 Quote',
      child: 'quotes',
      expected: '/posts/did:plc:alice/root/quotes',
    ),
  ]) {
    testWidgets(
      'AT-002 ${destination.label} opens its post-specific route '
      'without mutation',
      (tester) async {
        var mutations = 0;
        Uri? opened;
        final section = _section(
          'thread root',
          likeCount: 3,
          repostCount: 2,
          quoteCount: 1,
        );
        final repository = FakePostRepository(
          onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
              section,
          onLike: (did, rkey) async {
            mutations++;
            return _interaction(section.post);
          },
          onUnlike: (did, rkey) async => mutations++,
          onRepost: (did, rkey) async {
            mutations++;
            return _interaction(section.post);
          },
          onUnrepost: (did, rkey) async => mutations++,
        );
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => FormFactorWidget(
                child: PostThreadPage(
                  did: Did.parse('did:plc:alice'),
                  rkey: RecordKey.parse('root'),
                ),
              ),
            ),
            GoRoute(
              path: '/posts/:did/:rkey/${destination.child}',
              builder: (_, state) {
                opened = state.uri;
                return const Scaffold(body: Text('Interaction destination'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        await _pumpThreadRouter(tester, repository, router);
        await tester.tap(find.text(destination.label));
        await tester.pumpAndSettle();

        expect(Uri.decodeComponent(opened!.path), destination.expected);
        expect(mutations, 0);
      },
    );
  }

  testWidgets('AT-008 successful like rebuilds the model-backed summary', (
    tester,
  ) async {
    final section = _section('mutable root');
    final repository = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
          section,
      onLike: (did, rkey) async => _interaction(section.post),
    );

    await _pumpThread(tester, repository);
    tester.widget<PostCard>(find.byType(PostCard).first).onLike!();
    await tester.pumpAndSettle();

    expect(find.byType(PostInteractionSummary), findsOneWidget);
    expect(
      tester
          .widget<PostInteractionSummary>(
            find.byType(PostInteractionSummary),
          )
          .post,
      section.post.copyWith(likeCount: 1, viewerHasLiked: true),
    );
    expect(find.text('1 Like'), findsOneWidget);
    expect(find.byIcon(CraftskyIcons.liked), findsOneWidget);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
  });

  testWidgets('successful root deletion returns to the previous route', (
    tester,
  ) async {
    final messenger = RecordingMessenger();
    final repository = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
          _section('thread root'),
      onDelete: (did, rkey) async {},
    );
    await _pumpThreadRoute(
      tester,
      repository: repository,
      messenger: messenger,
    );

    await tester.tap(find.byIcon(CraftskyIconsBold.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete post'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Feed destination'), findsOneWidget);
    expect(messenger.calls.last.$2, 'Post deleted.');
  });

  testWidgets('failed root deletion keeps the thread open', (tester) async {
    final messenger = RecordingMessenger();
    final repository = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
          _section('thread root'),
      onDelete: (did, rkey) async => throw Exception('delete failed'),
    );
    await _pumpThreadRoute(
      tester,
      repository: repository,
      messenger: messenger,
    );

    await tester.tap(find.byIcon(CraftskyIconsBold.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete post'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('thread root'), findsOneWidget);
    expect(find.text('Feed destination'), findsNothing);
    expect(
      messenger.calls.last.$2,
      "Couldn't delete that comment or reply.",
    );
  });

  testWidgets('successful comment deletion keeps the thread open', (
    tester,
  ) async {
    final messenger = RecordingMessenger();
    final initialSection = _section('thread root');
    final rootRef = PostRef(
      uri: initialSection.post.uri,
      cid: initialSection.post.cid,
    );
    final section = initialSection.copyWith(
      comments: CommentPage(
        items: [
          CommentItem(
            post: _post(
              rkey: 'comment',
              text: 'owned comment',
              reply: PostReply(root: rootRef, parent: rootRef),
            ),
            placement: CommentPlacement.viewerAuthored,
            replies: const ReplyPage(loaded: false, items: []),
          ),
        ],
      ),
    );
    final repository = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
          section,
      onDelete: (did, rkey) async {},
    );
    await _pumpThreadRoute(
      tester,
      repository: repository,
      messenger: messenger,
    );

    await tester.tap(find.byIcon(CraftskyIconsBold.more).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('thread root'), findsOneWidget);
    expect(find.text('Feed destination'), findsNothing);
    expect(find.text('owned comment'), findsNothing);
    expect(messenger.calls.last.$2, 'Comment deleted.');
  });

  for (final deleteReply in [false, true]) {
    testWidgets(
      'confirmed ${deleteReply ? 'reply' : 'comment'} deletion removes it '
      'only after AppView responds, despite a stale section refresh',
      (tester) async {
        final pending = Completer<void>();
        final root = _rootPost('thread root').copyWith(replyCount: 1);
        final rootRef = PostRef(uri: root.uri, cid: root.cid);
        final comment = _post(
          rkey: 'comment',
          text: 'owned comment',
          reply: PostReply(root: rootRef, parent: rootRef),
        ).copyWith(replyCount: deleteReply ? 1 : 0);
        final reply = _post(
          rkey: 'reply',
          text: 'owned reply',
          reply: PostReply(
            root: rootRef,
            parent: PostRef(uri: comment.uri, cid: comment.cid),
          ),
        );
        final section = _section('thread root').copyWith(
          post: root,
          comments: CommentPage(
            items: [
              CommentItem(
                post: comment,
                placement: CommentPlacement.viewerAuthored,
                replies: ReplyPage(
                  loaded: deleteReply,
                  items: deleteReply
                      ? [ReplyItem(post: reply, flattened: false)]
                      : const [],
                ),
              ),
            ],
          ),
        );
        final messenger = RecordingMessenger();
        final repository = FakePostRepository(
          onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
              section,
          onListCommentBranchReplies: (did, rkey, {cursor, limit}) async =>
              throw const ApiNetworkError('offline'),
          onDelete: (did, rkey) => pending.future,
        );
        await _pumpThreadRoute(
          tester,
          repository: repository,
          messenger: messenger,
        );

        final target = deleteReply ? 'owned reply' : 'owned comment';
        final card = find.byWidgetPredicate(
          (widget) => widget is PostCard && widget.post.text == target,
        );
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: card,
            matching: find.byIcon(CraftskyIconsBold.more),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(deleteReply ? 'Delete reply' : 'Delete comment'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pump();

        expect(find.text(target), findsOneWidget);
        expect(messenger.calls, isEmpty);

        pending.complete();
        await tester.pumpAndSettle();
        expect(find.text(target), findsNothing);
        expect(find.text('thread root'), findsOneWidget);
        expect(
          find.text('owned comment'),
          deleteReply ? findsOneWidget : findsNothing,
        );
        expect(
          messenger.calls.last.$2,
          deleteReply ? 'Reply deleted.' : 'Comment deleted.',
        );
      },
    );
  }

  testWidgets('failed comment deletion keeps the comment visible', (
    tester,
  ) async {
    final pending = Completer<void>();
    final root = _rootPost('thread root');
    final rootRef = PostRef(uri: root.uri, cid: root.cid);
    final comment = _post(
      rkey: 'comment',
      text: 'owned comment',
      reply: PostReply(root: rootRef, parent: rootRef),
    );
    final messenger = RecordingMessenger();
    await _pumpThreadRoute(
      tester,
      repository: FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section(
              'thread root',
              comments: [
                CommentItem(
                  post: comment,
                  placement: CommentPlacement.viewerAuthored,
                  replies: const ReplyPage(loaded: false, items: []),
                ),
              ],
            ),
        onDelete: (did, rkey) => pending.future,
      ),
      messenger: messenger,
    );

    await tester.tap(find.byIcon(CraftskyIconsBold.more).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete comment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pump();
    expect(find.text('owned comment'), findsOneWidget);

    pending.completeError(Exception('delete failed'));
    await tester.pumpAndSettle();
    expect(find.text('owned comment'), findsOneWidget);
    expect(messenger.calls.last.$2, "Couldn't delete that comment or reply.");
  });

  testWidgets('AT-002 REG-006 pins the owner-authored thread root', (
    tester,
  ) async {
    final targets = <String>[];
    final messenger = RecordingMessenger();
    final section = _section('thread root');
    final repository = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
          section,
      onProfilePins: () async => const ProfilePinState(),
      onPin: (did, rkey) async {
        targets.add('$did/$rkey');
        return ProfilePinState(standardPostUri: section.post.uri.value);
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postRepositoryProvider.overrideWithValue(repository),
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _ThreadPinRegistryStorage(),
          ),
          subscriptionAccessProvider.overrideWith(
            (ref, lease) async => SubscriptionAccess(
              did: lease.account.did,
              effectiveTier: SubscriptionTier.plus,
              givesAccess: true,
              assignedTier: SubscriptionTier.plus,
            ),
          ),
        ],
        child: MessengerScope(
          messenger: messenger,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: FormFactorWidget(
              child: PostThreadPage(
                did: Did.parse('did:plc:alice'),
                rkey: RecordKey.parse('root'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(CraftskyIconsBold.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pin post'));
    await tester.pumpAndSettle();

    expect(targets, ['did:plc:alice/root']);
    expect(messenger.calls, [('info', 'Post pinned', null)]);
  });

  testWidgets(
    'REG-006 response liker group preserves report and delete actions',
    (tester) async {
      final rootRef = PostRef(
        uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
        cid: 'bafyroot',
      );
      final comment = _responsePost(
        did: 'did:plc:bob',
        rkey: 'comment',
        parent: rootRef,
      );
      final nested = _responsePost(
        did: 'did:plc:alice',
        rkey: 'nested',
        parent: PostRef(uri: comment.uri, cid: comment.cid),
      );
      final deleted = <String>[];
      final repository = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section(
              'thread root',
              comments: [
                CommentItem(
                  post: comment,
                  placement: CommentPlacement.normal,
                  replies: ReplyPage(
                    loaded: true,
                    items: [ReplyItem(post: nested, flattened: false)],
                  ),
                ),
              ],
            ),
        onProfilePins: () async => const ProfilePinState(),
        onDelete: (did, rkey) async => deleted.add('$did/$rkey'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            postRepositoryProvider.overrideWithValue(repository),
            authSessionProvider.overrideWith(
              () => SignedInAuthSession(did: 'did:plc:alice'),
            ),
            secureSessionRegistryStorageProvider.overrideWithValue(
              _ThreadPinRegistryStorage(),
            ),
          ],
          child: MessengerScope(
            messenger: RecordingMessenger(),
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: FormFactorWidget(
                child: PostThreadPage(
                  did: Did.parse('did:plc:alice'),
                  rkey: RecordKey.parse('root'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final commentCard = find.byWidgetPredicate(
        (widget) => widget is PostCard && widget.post.uri == comment.uri,
      );
      final nestedCard = find.byWidgetPredicate(
        (widget) => widget is PostCard && widget.post.uri == nested.uri,
      );
      final commentMenu = tester.widget<CraftskyContextMenuButton>(
        find.descendant(
          of: commentCard,
          matching: find.byType(CraftskyContextMenuButton),
        ),
      );
      final nestedMenu = tester.widget<CraftskyContextMenuButton>(
        find.descendant(
          of: nestedCard,
          matching: find.byType(CraftskyContextMenuButton),
        ),
      );

      expect(commentMenu.groups.first.items.single.text, 'View likes');
      expect(
        commentMenu.groups
            .skip(1)
            .expand((group) => group.items)
            .map(
              (item) => item.text,
            ),
        contains('Report comment'),
      );
      expect(nestedMenu.groups.first.items.single.text, 'View likes');
      expect(
        nestedMenu.groups
            .skip(1)
            .expand((group) => group.items)
            .map(
              (item) => item.text,
            ),
        contains('Delete reply'),
      );
      expect(tester.widget<PostCard>(commentCard).onReply, isNotNull);
      expect(tester.widget<PostCard>(nestedCard).onReply, isNotNull);

      final report = commentMenu.groups
          .expand((group) => group.items)
          .singleWhere((item) => item.text == 'Report comment')
          .onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Report comment'), findsOneWidget);
      Navigator.of(tester.element(find.text('Report comment'))).pop();
      await tester.pumpAndSettle();
      await report;

      final deletion = nestedMenu.groups
          .expand((group) => group.items)
          .singleWhere((item) => item.text == 'Delete reply')
          .onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Delete reply?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      await deletion;
      expect(deleted, ['did:plc:alice/nested']);
    },
  );

  testWidgets('notification destination 404 shows permanent recovery actions', (
    tester,
  ) async {
    final repo = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
          throw const ApiBadRequest(
            'post_not_found',
            details: ApiFailureDetails(statusCode: 404),
          ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testMemberBrowsingOverride,
          postRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FormFactorWidget(
            child: PostThreadPage(
              did: Did.parse('did:plc:alice'),
              rkey: RecordKey.parse('root'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Post'), findsOneWidget);
    expect(find.text('This is no longer available'), findsOneWidget);
    expect(
      find.text('This post or profile may have been deleted or hidden.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextButton, 'Back'), findsOneWidget);
    expect(
      find.widgetWithText(TextButton, 'View notifications'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('permanent refresh error hides previously loaded post content', (
    tester,
  ) async {
    final did = Did.parse('did:plc:alice');
    final rkey = RecordKey.parse('root');
    var calls = 0;
    final repo = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async {
        if (calls++ == 0) {
          return _section('previously loaded private content');
        }
        throw const ApiBadRequest(
          'post_not_found',
          details: ApiFailureDetails(statusCode: 404),
        );
      },
    );
    final container = ProviderContainer(
      overrides: [
        testMemberBrowsingOverride,
        postRepositoryProvider.overrideWithValue(repo),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FormFactorWidget(
            child: PostThreadPage(did: did, rkey: rkey),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('previously loaded private content'), findsOneWidget);

    container.invalidate(
      postCommentSectionProvider(
        did,
        rkey,
        audience: container.read(browsingContextProvider),
      ),
    );
    await tester.pumpAndSettle();

    expect(calls, 2);
    final state = container.read(
      postCommentSectionProvider(
        did,
        rkey,
        audience: container.read(browsingContextProvider),
      ),
    );
    expect(state.hasError, isTrue);
    expect(state.error, isA<ApiBadRequest>());
    expect(find.text('This is no longer available'), findsOneWidget);
    expect(find.text('previously loaded private content'), findsNothing);
  });

  testWidgets('transient refresh error keeps destination Retry available', (
    tester,
  ) async {
    final did = Did.parse('did:plc:alice');
    final rkey = RecordKey.parse('root');
    var calls = 0;
    final repo = FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async {
        if (calls++ == 0) return _section('authenticated cached post');
        throw const ApiNetworkError('offline');
      },
    );
    final container = ProviderContainer(
      overrides: [
        testMemberBrowsingOverride,
        postRepositoryProvider.overrideWithValue(repo),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: FormFactorWidget(
            child: PostThreadPage(did: did, rkey: rkey),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('authenticated cached post'), findsOneWidget);

    container.invalidate(
      postCommentSectionProvider(
        did,
        rkey,
        audience: container.read(browsingContextProvider),
      ),
    );
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('authenticated cached post'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
  });

  testWidgets(
    'permanent recovery actions use back stack and notifications route',
    (
      tester,
    ) async {
      final repo = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            throw const ApiBadRequest(
              'post_not_found',
              details: ApiFailureDetails(statusCode: 404),
            ),
      );
      final router = GoRouter(
        initialLocation: '/feed',
        routes: [
          GoRoute(
            path: '/feed',
            builder: (_, _) => const Scaffold(body: Text('Feed destination')),
          ),
          GoRoute(
            path: '/notifications',
            builder: (_, _) =>
                const Scaffold(body: Text('Notifications destination')),
          ),
          GoRoute(
            path: '/posts/:did/:rkey',
            builder: (_, state) => FormFactorWidget(
              child: PostThreadPage(
                did: Did.parse(state.pathParameters['did']!),
                rkey: RecordKey.parse(state.pathParameters['rkey']!),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            postRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      unawaited(router.push<void>('/posts/did:plc:alice/root'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Back'));
      await tester.pumpAndSettle();
      expect(find.text('Feed destination'), findsOneWidget);

      unawaited(router.push<void>('/posts/did:plc:alice/root'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'View notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Notifications destination'), findsOneWidget);
    },
  );

  testWidgets(
    'transient destination failure retries in place and then renders',
    (
      tester,
    ) async {
      var calls = 0;
      final repo = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async {
          if (calls++ == 0) throw const ApiNetworkError('offline');
          return _section('loaded after destination retry');
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            postRepositoryProvider.overrideWithValue(repo),
          ],
          retry: (_, _) => null,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: FormFactorWidget(
              child: PostThreadPage(
                did: Did.parse('did:plc:alice'),
                rkey: RecordKey.parse('root'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("That didn't load"), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
      expect(calls, 1);

      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('loaded after destination retry'), findsOneWidget);
      expect(find.text('This is no longer available'), findsNothing);
    },
  );

  testWidgets(
    'authentication loss exposes no notification-specific error state',
    (
      tester,
    ) async {
      final repo = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            throw const ApiUnauthorized(
              details: ApiFailureDetails(statusCode: 401),
            ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            postRepositoryProvider.overrideWithValue(repo),
          ],
          retry: (_, _) => null,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: FormFactorWidget(
              child: PostThreadPage(
                did: Did.parse('did:plc:alice'),
                rkey: RecordKey.parse('root'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Post'), findsOneWidget);
      expect(find.text('This is no longer available'), findsNothing);
      expect(find.text("That didn't load"), findsNothing);
      expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
    },
  );
}

Future<void> _pumpThread(
  WidgetTester tester,
  FakePostRepository repository, {
  bool showComments = false,
  bool guest = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (guest) testGuestBrowsingOverride else testMemberBrowsingOverride,
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
        postRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: FormFactorWidget(
          child: PostThreadPage(
            did: Did.parse('did:plc:alice'),
            rkey: RecordKey.parse('root'),
            showComments: showComments,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpThreadRouter(
  WidgetTester tester,
  FakePostRepository repository,
  GoRouter router,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        testMemberBrowsingOverride,
        postRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp.router(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}
