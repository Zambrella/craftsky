import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/pages/welcome_page.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_comment_section.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/pages/feed_page.dart';
import 'package:craftsky_app/feed/pages/post_interaction_accounts_page.dart';
import 'package:craftsky_app/feed/pages/post_quotes_page.dart';
import 'package:craftsky_app/feed/pages/post_thread_page.dart';
import 'package:craftsky_app/feed/providers/post_interaction_lists_provider.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/feed/widgets/post_image_carousel.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/search/models/search_post_page.dart';
import 'package:craftsky_app/search/pages/tag_search_page.dart';
import 'package:craftsky_app/search/providers/search_repository_provider.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/auth_session_fakes.dart';
import '../feed/fakes/fake_post_repository.dart';
import '../search/fakes/fake_search_repository.dart';
import '../test_support/empty_collections.dart';
import '../test_support/member_browsing_context.dart'
    show testDefaultHomeFeedPreferencesOverride;

const _did = 'did:plc:alice';
const _rkey = 'root';

ActiveAccountInitialization _completedInitialization() =>
    ActiveAccountInitialization(
      lease: ActiveAccountLease(
        session: AccountSessionLease(
          account: AccountKey('did:plc:test'),
          sessionGeneration: 1,
        ),
        activationGeneration: 1,
      ),
      languagePreferences: const LanguagePreferences(
        primaryLanguage: 'en',
        contentLanguages: ['en'],
      ),
      onboardingComplete: true,
    );

Post _post() => Post(
  uri: 'at://$_did/social.craftsky.feed.post/$_rkey',
  cid: 'bafy-root',
  rkey: _rkey,
  text: 'Originating thread state',
  tags: const [],
  likeCount: 1,
  repostCount: 1,
  replyCount: 0,
  quoteCount: 1,
  viewerHasLiked: false,
  viewerHasReposted: false,
  viewerHasSaved: false,
  sponsored: false,
  createdAt: DateTime.utc(2026, 9, 6),
  indexedAt: DateTime.utc(2026, 9, 6),
  author: PostAuthor(did: _did, handle: 'alice.test'),
);

FakePostRepository _repository({void Function()? onThreadLoad}) =>
    FakePostRepository(
      onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async {
        onThreadLoad?.call();
        return PostCommentSection(
          post: _post(),
          comments: const CommentPage(items: []),
          sort: CommentSort.oldest,
        );
      },
      onListLikes: (did, rkey, {cursor, limit}) async =>
          const ProfileAccountPage(items: [], totalCount: 0),
      onListReposts: (did, rkey, {cursor, limit}) async =>
          const ProfileAccountPage(items: [], totalCount: 0),
      onListQuotes: (did, rkey, {cursor, limit}) async =>
          const PostPage(items: []),
    );

FakePostRepository _repositoryWithResponse({void Function()? onThreadLoad}) {
  final root = _post();
  final response = Post(
    uri: 'at://did:plc:bob/social.craftsky.feed.post/comment',
    cid: 'bafy-comment',
    rkey: 'comment',
    text: 'Liked response',
    tags: const [],
    likeCount: 2,
    repostCount: 0,
    replyCount: 0,
    viewerHasLiked: false,
    viewerHasReposted: false,
    viewerHasSaved: false,
    sponsored: false,
    createdAt: DateTime.utc(2026, 9, 6),
    indexedAt: DateTime.utc(2026, 9, 6),
    author: PostAuthor(did: 'did:plc:bob', handle: 'bob.test'),
    reply: PostReply(
      root: PostRef(uri: root.uri, cid: root.cid),
      parent: PostRef(uri: root.uri, cid: root.cid),
    ),
  );
  return FakePostRepository(
    onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async {
      onThreadLoad?.call();
      return PostCommentSection(
        post: root,
        comments: CommentPage(
          items: [
            CommentItem(
              post: response,
              placement: CommentPlacement.normal,
              replies: const ReplyPage(loaded: false, items: []),
            ),
          ],
        ),
        sort: CommentSort.oldest,
      );
    },
    onListLikes: (did, rkey, {cursor, limit}) async =>
        const ProfileAccountPage(items: [], totalCount: 0),
    onListReposts: (did, rkey, {cursor, limit}) async =>
        const ProfileAccountPage(items: [], totalCount: 0),
    onListQuotes: (did, rkey, {cursor, limit}) async =>
        const PostPage(items: []),
  );
}

ProviderContainer _container({
  required bool signedIn,
  FakePostRepository? repo,
  FakeSearchRepository? searchRepo,
}) {
  return ProviderContainer.test(
    overrides: [
      emptyCollectionsOverride,
      if (signedIn) testDefaultHomeFeedPreferencesOverride,
      authSessionProvider.overrideWith(
        signedIn ? SignedInAuthSession.new : SignedOutAuthSession.new,
      ),
      activeAccountInitializationProvider.overrideWith(
        (ref) => _completedInitialization(),
      ),
      secureSessionRegistryStorageProvider.overrideWithValue(
        _MemoryRegistryStorage(),
      ),
      postRepositoryProvider.overrideWithValue(repo ?? _repository()),
      if (searchRepo != null)
        searchRepositoryProvider.overrideWithValue(searchRepo),
    ],
    retry: (_, _) => null,
  );
}

final class _MemoryRegistryStorage implements SessionRegistryStorage {
  SessionRegistry registry = SessionRegistry.empty().upsertAndActivate(
    token: 'token-test',
    did: 'did:plc:test',
    handle: 'test.craftsky.social',
  );

  @override
  Future<SessionRegistry> read() async => registry;

  @override
  Future<void> write(SessionRegistry value) async => registry = value;
}

Future<void> _pumpRouter(
  WidgetTester tester,
  ProviderContainer container, {
  required String initialLocation,
  required Size size,
}) async {
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;

  final subscription = container.listen(goRouterProvider, (_, _) {});
  addTearDown(subscription.close);
  final router = subscription.read()..go(initialLocation);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) =>
            FormFactorWidget(child: child ?? const SizedBox.shrink()),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _expectDestination(String suffix, WidgetTester tester) {
  switch (suffix) {
    case 'likes':
      final page = tester.widget<PostInteractionAccountsPage>(
        find.byType(PostInteractionAccountsPage),
      );
      expect(page.did, Did.parse(_did));
      expect(page.rkey, RecordKey.parse(_rkey));
      expect(page.kind, PostInteractionAccountKind.likes);
    case 'reposts':
      final page = tester.widget<PostInteractionAccountsPage>(
        find.byType(PostInteractionAccountsPage),
      );
      expect(page.did, Did.parse(_did));
      expect(page.rkey, RecordKey.parse(_rkey));
      expect(page.kind, PostInteractionAccountKind.reposts);
    case 'quotes':
      final page = tester.widget<PostQuotesPage>(find.byType(PostQuotesPage));
      expect(page.did, Did.parse(_did));
      expect(page.rkey, RecordKey.parse(_rkey));
  }
}

void main() {
  testWidgets('published thread survives router state restoration and back', (
    tester,
  ) async {
    final container = _container(signedIn: true);
    await _pumpRouter(
      tester,
      container,
      initialLocation: '/feed',
      size: const Size(390, 844),
    );
    final router = container.read(goRouterProvider);
    final post = _post();
    final context = tester.element(find.byType(FeedPage));
    unawaited(
      PostThreadRoute(did: _did, rkey: _rkey, $extra: post).push<void>(context),
    );
    await tester.pumpAndSettle();
    final thread = find.byType(PostThreadPage);
    expect(
      tester.widget<PostThreadPage>(thread).initialCreatedPost,
      same(post),
    );

    final parser = router.routeInformationParser;
    final info = parser.restoreRouteInformation(
      router.routerDelegate.currentConfiguration,
    )!;
    final restored = await parser.parseRouteInformationWithDependencies(
      info,
      tester.element(thread),
    );
    await router.routerDelegate.setNewRoutePath(restored);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<PostThreadPage>(thread).initialCreatedPost?.uri,
      post.uri,
    );
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(FeedPage), findsOneWidget);
  });

  for (final entry in ['text', 'image']) {
    for (final imageState in ['original', 'reordered', 'removed']) {
      testWidgets(
        'feed $entry opens its selected image in details ($imageState)',
        (tester) async {
          final images = [
            PostImage(
              cid: 'first-image',
              mime: 'image/jpeg',
              size: 1,
              alt: 'First',
            ),
            PostImage(
              cid: 'second-image',
              mime: 'image/jpeg',
              size: 1,
              alt: 'Second',
            ),
          ];
          final feedPost = _post().copyWith(
            text: 'Route media post',
            images: images,
          );
          final detailPost = feedPost.copyWith(
            images: switch (imageState) {
              'reordered' => images.reversed.toList(),
              'removed' => [images.first],
              _ => images,
            },
          );
          final repo = FakePostRepository(
            onListTimeline: ({cursor, limit}) async => TimelinePage(
              items: [TimelineItem(itemKey: 'selected-photo', post: feedPost)],
            ),
            onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
                PostCommentSection(
                  post: detailPost,
                  comments: const CommentPage(items: []),
                  sort: CommentSort.oldest,
                ),
          );
          final container = _container(signedIn: true, repo: repo);
          addTearDown(container.dispose);
          await _pumpRouter(
            tester,
            container,
            initialLocation: '/feed',
            size: const Size(390, 844),
          );
          tester
              .widget<PageView>(
                find.descendant(
                  of: find.byType(PostImageCarousel),
                  matching: find.byType(PageView),
                ),
              )
              .controller!
              .jumpToPage(1);
          await tester.pumpAndSettle();
          await tester.tap(
            entry == 'text'
                ? find.text('Route media post')
                : find.byKey(const Key('post-image-carousel')),
          );
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          final detail = tester.widget<PostThreadPage>(
            find.byType(PostThreadPage),
          );
          expect(detail.initialImageCid, 'second-image');
          expect(
            tester
                .widget<PostImageCarousel>(find.byType(PostImageCarousel))
                .initialIndex,
            imageState == 'original' ? 1 : 0,
          );
        },
      );
    }
  }

  for (final size in [const Size(390, 844), const Size(1200, 800)]) {
    for (final imageState in ['original', 'reordered', 'removed']) {
      testWidgets(
        'quoted image opens selected in details ($imageState, $size)',
        (tester) async {
          final first = PostImage(
            cid: 'first-image',
            mime: 'image/jpeg',
            size: 1,
            alt: 'First',
          );
          final second = PostImage(
            cid: 'second-image',
            mime: 'image/jpeg',
            size: 1,
            alt: 'Second',
          );
          final original = _post().copyWith(
            text: 'Quoted image target',
            images: switch (imageState) {
              'reordered' => [second, first],
              'removed' => [first],
              _ => [first, second],
            },
          );
          final quoting = _post().copyWith(
            uri: AtUri.parse('at://$_did/social.craftsky.feed.post/quote'),
            rkey: RecordKey.parse('quote'),
            text: 'My quote',
            quoteView: QuoteView(
              state: 'visible',
              post: QuotePreviewPost(
                uri: original.uri,
                cid: original.cid,
                text: original.text,
                author: original.author,
                createdAt: original.createdAt,
                sponsored: false,
                images: [second, first],
              ),
            ),
          );
          final repo = FakePostRepository(
            onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
                PostCommentSection(
                  post: rkey.toString() == 'quote' ? quoting : original,
                  comments: const CommentPage(items: []),
                  sort: CommentSort.oldest,
                ),
          );
          final container = _container(signedIn: true, repo: repo);
          addTearDown(container.dispose);
          await _pumpRouter(
            tester,
            container,
            initialLocation: '/posts/$_did/quote',
            size: size,
          );
          await tester.tap(find.text('Quoted image target'));
          await tester.pumpAndSettle();
          final page = tester.widget<PostThreadPage>(
            find.byType(PostThreadPage).last,
          );
          expect(page.rkey, RecordKey.parse(_rkey));
          expect(page.initialImageCid, 'second-image');
          final carousel = tester.widget<PostImageCarousel>(
            find.byType(PostImageCarousel),
          );
          final wantedIndex = imageState == 'original' ? 1 : 0;
          expect(carousel.initialIndex, wantedIndex);
          expect(
            tester.widget<PageView>(find.byType(PageView)).controller!.page,
            wantedIndex,
          );
        },
      );
    }

    for (final fromDetail in [false, true]) {
      testWidgets(
        '${fromDetail ? 'project detail' : 'feed'} hashtag opens results '
        'and returns at $size',
        (
          tester,
        ) async {
          final project = _post().copyWith(
            text: '#SockKAL',
            facets: [
              {
                'index': {'byteStart': 0, 'byteEnd': 8},
                'features': [
                  {r'$type': 'app.bsky.richtext.facet#tag', 'tag': 'SockKAL'},
                ],
              },
            ],
            project: const Project(
              common: ProjectCommon(craftType: 'knitting', title: 'My socks'),
            ),
          );
          var detailLoads = 0;
          final searchedTags = <String>[];
          final container = _container(
            signedIn: true,
            repo: FakePostRepository(
              onListTimeline: ({cursor, limit}) async => TimelinePage(
                items: [
                  TimelineItem(itemKey: project.uri.toString(), post: project),
                ],
              ),
              onCommentSection:
                  (did, rkey, {cursor, sort, focus, limit}) async {
                    detailLoads++;
                    return PostCommentSection(
                      post: project,
                      comments: const CommentPage(items: []),
                      sort: CommentSort.oldest,
                    );
                  },
            ),
            searchRepo: FakeSearchRepository(
              onSearchHashtagPosts: (tag, {sort, limit, cursor}) async {
                searchedTags.add(tag);
                return SearchPostPage(items: [_post()]);
              },
            ),
          );
          await _pumpRouter(
            tester,
            container,
            initialLocation: '/feed',
            size: size,
          );
          if (fromDetail) {
            await tester.tap(find.text('My socks'));
            await tester.pumpAndSettle();
            expect(find.byType(PostThreadPage), findsOneWidget);
          }
          await tester.tapAt(
            tester.getTopLeft(find.text('#SockKAL')) + const Offset(16, 8),
          );
          await tester.pumpAndSettle();

          expect(find.byType(TagSearchPage), findsOneWidget);
          expect(find.text('Originating thread state'), findsOneWidget);
          expect(searchedTags, ['SockKAL']);

          container.read(goRouterProvider).pop();
          await tester.pumpAndSettle();
          expect(
            fromDetail ? find.byType(PostThreadPage) : find.byType(FeedPage),
            findsOneWidget,
          );
          expect(find.text('#SockKAL'), findsOneWidget);
          expect(detailLoads, fromDetail ? 1 : 0);
        },
      );
    }
  }
  group('AT-009 interaction detail routes', () {
    for (final suffix in ['likes', 'reposts', 'quotes']) {
      testWidgets('authenticated direct $suffix parses DID and rkey', (
        tester,
      ) async {
        await _pumpRouter(
          tester,
          _container(signedIn: true),
          initialLocation: '/posts/$_did/$_rkey/$suffix',
          size: const Size(390, 844),
        );

        _expectDestination(suffix, tester);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(NavigationBar), findsNothing);
      });

      testWidgets(
        'signed-out direct $suffix reads public interaction details',
        (
          tester,
        ) async {
          await _pumpRouter(
            tester,
            _container(signedIn: false),
            initialLocation: '/posts/$_did/$_rkey/$suffix',
            size: const Size(390, 844),
          );

          expect(find.byType(WelcomePage), findsNothing);
          _expectDestination(suffix, tester);
        },
      );
    }

    testWidgets('large direct route retains authenticated shell rail', (
      tester,
    ) async {
      await _pumpRouter(
        tester,
        _container(signedIn: true),
        initialLocation: '/posts/$_did/$_rkey/likes',
        size: const Size(1200, 800),
      );

      _expectDestination('likes', tester);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byKey(const Key('large-shell-content')), findsOneWidget);
    });

    testWidgets('pushed route pops to existing originating thread state', (
      tester,
    ) async {
      var threadLoads = 0;
      final container = _container(
        signedIn: true,
        repo: _repository(onThreadLoad: () => threadLoads++),
      );
      await _pumpRouter(
        tester,
        container,
        initialLocation: '/posts/$_did/$_rkey',
        size: const Size(390, 844),
      );
      expect(find.text('Originating thread state'), findsOneWidget);
      expect(threadLoads, 1);

      final context = tester.element(find.byType(PostThreadPage));
      final routeResult = const PostLikesRoute(
        did: _did,
        rkey: _rkey,
      ).push<void>(context);
      await tester.pumpAndSettle();
      expect(find.byType(PostInteractionAccountsPage), findsOneWidget);

      container.read(goRouterProvider).pop();
      await tester.pumpAndSettle();
      await routeResult;

      expect(find.byType(PostThreadPage), findsOneWidget);
      expect(find.text('Originating thread state'), findsOneWidget);
      expect(threadLoads, 1);
    });

    for (final size in [const Size(390, 844), const Size(1200, 800)]) {
      for (final entry in ['root summary', 'response menu']) {
        testWidgets(
          'REG-006 $entry preserves ${size.width == 390 ? 'compact' : 'large'} '
          'thread shell and back state',
          (tester) async {
            var threadLoads = 0;
            final container = _container(
              signedIn: true,
              repo: _repositoryWithResponse(
                onThreadLoad: () => threadLoads++,
              ),
            );
            await _pumpRouter(
              tester,
              container,
              initialLocation: '/posts/$_did/$_rkey',
              size: size,
            );

            if (entry == 'root summary') {
              await tester.tap(find.text('1 Like'));
            } else {
              final responseCard = find.byWidgetPredicate(
                (widget) =>
                    widget is PostCard &&
                    widget.post.rkey.toString() == 'comment',
              );
              await tester.ensureVisible(responseCard);
              await tester.tap(
                find.descendant(
                  of: responseCard,
                  matching: find.byIcon(CraftskyIconsBold.more),
                ),
              );
              await tester.pumpAndSettle();
              await tester.tap(find.text('View likes'));
            }
            await tester.pumpAndSettle();

            expect(find.byType(PostInteractionAccountsPage), findsOneWidget);
            expect(
              find.byType(NavigationRail),
              size.width == 390 ? findsNothing : findsOneWidget,
            );

            container.read(goRouterProvider).pop();
            await tester.pumpAndSettle();

            expect(find.byType(PostThreadPage), findsOneWidget);
            expect(find.text('Originating thread state'), findsOneWidget);
            expect(find.text('Liked response'), findsOneWidget);
            expect(threadLoads, 1);
            expect(
              find.byType(NavigationRail),
              size.width == 390 ? findsNothing : findsOneWidget,
            );
          },
        );
      }
    }
  });
}
