import 'dart:async';
import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/feed/models/interaction_write_response.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_edit.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/providers/edit_post_provider.dart';
import 'package:craftsky_app/feed/providers/like_post_overlay.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_like_post_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_repost_post_provider.dart';
import 'package:craftsky_app/feed/widgets/external_card.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/feed/widgets/post_image_gallery.dart';
import 'package:craftsky_app/feed/widgets/post_interaction_summary.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/moderation/models/moderation_metadata.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/profile/providers/profile_relationship_provider.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar_hero.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/widgets/project_card.dart';
import 'package:craftsky_app/saved_posts/data/saved_post_repository.dart';
import 'package:craftsky_app/saved_posts/models/saved_post.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_folder.dart';
import 'package:craftsky_app/saved_posts/providers/saved_post_repository_provider.dart';
import 'package:craftsky_app/saved_posts/widgets/save_post_dialog.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/public_read_transport.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/mutations/pds_record_operation_controller.dart';
import 'package:craftsky_app/shared/rich_text/providers/facet_action_providers.dart';
import 'package:craftsky_app/shared/time/relative_time_text.dart';
import 'package:craftsky_app/shared/widgets/post_summary.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_action_icon.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/brand_colors.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/plus_tier_icon.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/auth_session_fakes.dart';
import '../../fakes/recording_messenger.dart';
import '../../profile/fakes/fake_profile_repository.dart';
import '../../test_support/member_browsing_context.dart';
import '../fakes/fake_post_repository.dart';

Post _post({
  String uri = 'at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
  String text = 'Cast on for the Hitchhiker shawl tonight.',
  List<Map<String, dynamic>>? facets,
  String? displayName,
  String handle = 'alice.craftsky.social',
  int likeCount = 0,
  int repostCount = 0,
  int quoteCount = 0,
  int replyCount = 0,
  bool viewerHasLiked = false,
  bool viewerHasReposted = false,
  bool viewerHasReplied = false,
  bool viewerHasSaved = false,
  bool sponsored = false,
  String? viewerSavedFolderId,
  List<PostImage>? images,
  DateTime? createdAt,
  ModerationMetadata? moderation,
  Project? project,
  PostReply? reply,
  QuoteView? quoteView,
  ExternalImport? externalImport,
  PostExternal? external,
  bool? authorMuted,
  bool? authorBlocking,
  bool? authorBlockedBy,
  ProfileCustomisation customisation = ProfileCustomisation.defaults,
}) {
  return Post(
    uri: uri,
    cid: 'bafy123',
    rkey: '3lf2abc',
    text: text,
    facets: facets,
    tags: const [],
    likeCount: likeCount,
    repostCount: repostCount,
    quoteCount: quoteCount,
    replyCount: replyCount,
    viewerHasLiked: viewerHasLiked,
    viewerHasReposted: viewerHasReposted,
    viewerHasReplied: viewerHasReplied,
    viewerHasSaved: viewerHasSaved,
    sponsored: sponsored,
    viewerSavedFolderId: viewerSavedFolderId,
    reply: reply,
    images: images,
    createdAt: createdAt ?? DateTime.now().subtract(const Duration(minutes: 3)),
    indexedAt: DateTime.now().subtract(const Duration(minutes: 2)),
    author: PostAuthor(
      did: 'did:plc:alice',
      handle: handle,
      displayName: displayName,
      muted: authorMuted,
      blocking: authorBlocking,
      blockedBy: authorBlockedBy,
      customisation: customisation,
    ),
    moderation: moderation,
    project: project,
    quoteView: quoteView,
    externalImport: externalImport,
    external: external,
  );
}

InteractionWriteResponse _interaction(Post post) => InteractionWriteResponse(
  uri: 'at://did:plc:viewer/social.craftsky.feed.like/like1',
  cid: 'bafy_like',
  rkey: 'like1',
  subject: PostRef(uri: post.uri, cid: post.cid),
  createdAt: DateTime.parse('2026-05-04T18:25:00.000Z'),
);

final class _PinRegistryStorage implements SessionRegistryStorage {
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

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  List<dynamic> overrides = const [],
  ThemeData? theme,
  SubscriptionTier pinTier = SubscriptionTier.plus,
  Future<SubscriptionTier> Function()? loadPinTier,
}) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: List.from([
        subscriptionAccessProvider.overrideWith(
          (ref, lease) async {
            final tier = loadPinTier == null ? pinTier : await loadPinTier();
            return SubscriptionAccess(
              did: lease.account.did,
              effectiveTier: tier,
              givesAccess: tier != SubscriptionTier.free,
              assignedTier: tier == SubscriptionTier.free ? null : tier,
            );
          },
        ),
        ...overrides,
      ]),
      child: MessengerScope(
        messenger: RecordingMessenger(),
        child: MaterialApp(
          theme: theme ?? AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    ),
  );
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('regular post shows only its own crafts below the author', (
    tester,
  ) async {
    final post = PostMapper.fromMap({
      ..._post().toMap(),
      'crafts': [
        {'craftType': 'social.craftsky.feed.defs#sewing'},
        {'craftType': 'social.craftsky.feed.defs#crochet'},
      ],
    });
    await _pump(tester, PostCard(post: post));
    await tester.pumpAndSettle();
    final badges = find.byType(CraftBadges);
    expect(
      find.descendant(of: badges, matching: find.text('Sewing')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: badges, matching: find.text('Crochet')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(badges).dy,
      greaterThan(tester.getBottomLeft(find.byType(RelativeTimeText).first).dy),
    );
    await _pump(tester, PostCard(post: _post()));
    await tester.pumpAndSettle();
    expect(badges, findsNothing);
  });

  testWidgets('compact card date keeps the year on the same line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pump(
      tester,
      PostCard(post: _post(createdAt: DateTime(2025, 10, 8))),
    );
    await tester.pumpAndSettle();
    final date = find.descendant(
      of: find.byType(RelativeTimeText).first,
      matching: find.byType(RichText),
    );
    final paragraph = tester.renderObject<RenderParagraph>(date);
    expect(
      paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 9),
      ),
      hasLength(1),
    );
    expect(tester.getSize(date).width, greaterThan(48));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'UT-007 visible card shows a confirmed edit without a public read',
    (tester) async {
      final post = _post(text: 'Original caption', likeCount: 7);
      final pending = Completer<Post>();
      await _pump(
        tester,
        PostCard(post: post),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _PinRegistryStorage(),
          ),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onFetch: (_, _) => pending.future,
              onEdit:
                  (
                    did,
                    key, {
                    required changes,
                    required expectedCid,
                    required operationKey,
                  }) async => PostEditResult(
                    acceptedCid: Cid.parse('bafyaccepted'),
                    changed: true,
                    editedAt: DateTime.utc(2026),
                  ),
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PostCard)),
      );
      final listener = container.listen(editPostProvider, (_, _) {});
      addTearDown(listener.close);
      await container.read(editPostProvider.future);
      await container
          .read(editPostProvider.notifier)
          .save(
            seed: PostEditSeed(
              post: post,
              baseCid: post.cid,
              recordRevision: null,
              editable: {'text': post.text, 'sponsored': false},
            ),
            changes: PostEditChanges({'text': 'Edited caption'}),
          );
      await tester.pumpAndSettle();
      expect(pending.isCompleted, isFalse);
      expect(find.text('Edited caption', findRichText: true), findsOneWidget);
      expect(find.text('Original caption', findRichText: true), findsNothing);
      expect(
        container.read(pdsRecordOperationControllerProvider).activeOverlays,
        hasLength(1),
      );
    },
  );

  for (final owner in [false, true]) {
    testWidgets('Share as image on own photos (owner=$owner)', (
      tester,
    ) async {
      final post = _post(
        project: const Project(
          common: ProjectCommon(
            craftType: ProjectOptionCatalogs.knittingCraftToken,
            title: 'Seaside',
          ),
        ),
        images: [
          PostImage(
            cid: 'bafyphoto',
            mime: 'image/jpeg',
            size: 10,
            alt: '',
            fullsize: 'https://example.com/photo.jpg',
          ),
        ],
      );
      await _pump(
        tester,
        PostCard(post: post),
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(
              did: owner ? 'did:plc:alice' : 'did:plc:bob',
            ),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _PinRegistryStorage(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byIcon(CraftskyIconsBold.more));
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      expect(
        find.text('Share as image'),
        owner ? findsOneWidget : findsNothing,
      );
      if (owner) {
        await tester.tap(find.text('Share as image'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Your project card'), findsOneWidget);
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        final copy = find.text('Copy link');
        await tester.ensureVisible(copy);
        await tester.tap(copy);
        await tester.pump();
        expect(Uri.parse(copied!).pathSegments, [
          'posts',
          post.author.did.value,
          post.rkey.value,
        ]);
        expect(find.text('Link copied'), findsNothing);
        await tester.pump(const Duration(seconds: 11));
        expect(find.text('Retry'), findsOneWidget);
      }
    });
  }
  for (final kind in ['general', 'project', 'reply', 'quote']) {
    for (final owner in [false, true]) {
      testWidgets('REG-005 $kind menu exposes Edit only to the active owner '
          '(owner=$owner)', (tester) async {
        final reference = PostRef(
          uri: 'at://did:plc:target/social.craftsky.feed.post/target',
          cid: 'bafytarget',
        );
        final post = _post(
          createdAt: DateTime.utc(2020),
          project: kind == 'project'
              ? const Project(
                  common: ProjectCommon(
                    craftType: 'social.craftsky.feed.defs#sewing',
                    title: 'Shirt',
                  ),
                )
              : null,
          reply: kind == 'reply'
              ? PostReply(root: reference, parent: reference)
              : null,
        ).copyWith(quote: kind == 'quote' ? reference : null);
        await _pump(
          tester,
          PostCard(
            post: post,
            onAddToCollections: kind == 'project' ? () {} : null,
          ),
          overrides: [
            authSessionProvider.overrideWith(
              () => SignedInAuthSession(
                did: owner ? 'did:plc:alice' : 'did:plc:bob',
              ),
            ),
            secureSessionRegistryStorageProvider.overrideWithValue(
              _PinRegistryStorage(),
            ),
          ],
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(CraftskyIconsBold.more));
        await tester.pumpAndSettle();
        expect(find.text('Edit'), owner ? findsOneWidget : findsNothing);
        expect(find.text('Share as image'), findsNothing);
        expect(
          find.text('Add to collections'),
          owner && kind == 'project' ? findsOneWidget : findsNothing,
        );
      });
    }
  }

  testWidgets('AT-001 owner menu opens a fresh editor for an old publication', (
    tester,
  ) async {
    final post = _post(createdAt: DateTime.utc(2020));
    var reads = 0;
    await _pump(
      tester,
      PostCard(post: post),
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
        authSessionProvider.overrideWith(
          () => SignedInAuthSession(did: 'did:plc:alice'),
        ),
        secureSessionRegistryStorageProvider.overrideWithValue(
          _PinRegistryStorage(),
        ),
        postRepositoryProvider.overrideWithValue(
          FakePostRepository(
            onFetchEdit: (did, key) async {
              reads++;
              expect(did, post.author.did);
              expect(key, post.rkey);
              return PostEditSeed(
                post: post,
                baseCid: post.cid,
                recordRevision: '3aaaaaaaaaaa2',
                editable: {
                  'text': post.text,
                  'sponsored': false,
                  'langs': ['en'],
                },
              );
            },
          ),
        ),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(CraftskyIconsBold.more));
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('Save changes'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller?.text,
      post.text,
    );
  });

  testWidgets(
    'AT-003 post time includes edit icon with one combined timestamp tooltip',
    (tester) async {
      final post = _post().copyWith(
        editedAt: DateTime.utc(2026, 10, 26, 12),
      );
      await _pump(tester, PostCard(post: post));
      await tester.pumpAndSettle();
      expect(find.byIcon(CraftskyIcons.edit), findsOneWidget);
      final time = find.byType(RelativeTimeText).first;
      expect(tester.widget<RelativeTimeText>(time).editedAt, post.editedAt);
      final text = tester.widget<Text>(
        find.descendant(of: time, matching: find.byType(Text)).first,
      );
      expect(
        tester.getCenter(find.byIcon(CraftskyIcons.edit)).dx,
        lessThan(tester.getCenter(time).dx),
      );
      expect(text.textSpan!.toPlainText(), isNot(contains('·')));

      expect(find.textContaining('Edited', findRichText: true), findsNothing);
      final tooltips = find.descendant(
        of: time,
        matching: find.byType(Tooltip),
      );
      expect(tooltips, findsOneWidget);
      final message = tester.widget<Tooltip>(tooltips).message!;
      expect(message.split('\n'), hasLength(2));
      expect(message.split('\n').last, startsWith('Edited '));
      expect(message, contains('2026'));
      final hold = await tester.startGesture(tester.getCenter(time));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(message), findsOneWidget);
      await hold.up();
      Tooltip.dismissAllToolTips();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.byIcon(CraftskyIcons.edit));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(message), findsOneWidget);
      Tooltip.dismissAllToolTips();
      await tester.pump(const Duration(milliseconds: 250));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(time));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text(message), findsOneWidget);
      await mouse.removePointer();
    },
  );
  group('PostCard', () {
    for (final kind in ['post', 'comment', 'reply']) {
      testWidgets('rendering does not initialize relationship providers', (
        tester,
      ) async {
        await _pump(
          tester,
          PostCard(post: _post()),
          overrides: [
            authSessionProvider.overrideWith(SignedInAuthSession.new),
          ],
        );
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(PostCard)),
        );
        expect(
          container
              .read(
                profileRelationshipProvider(
                  AccountKey('did:plc:test'),
                  Did.parse('did:plc:alice'),
                ),
              )
              .initialized,
          isFalse,
        );
      });

      testWidgets('$kind menu copies the selected record link', (tester) async {
        final root = PostRef(
          uri: 'at://did:plc:bob/social.craftsky.feed.post/root',
          cid: 'root-cid',
        );
        final post = _post(
          reply: kind == 'post'
              ? null
              : PostReply(
                  root: root,
                  parent: kind == 'comment'
                      ? root
                      : PostRef(
                          uri: 'at://did:plc:carol/social.craftsky.feed.post/comment',
                          cid: 'comment-cid',
                        ),
                ),
        );
        String? copied;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied = (call.arguments as Map)['text'] as String;
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await _pump(tester, PostCard(post: post));
        await tester.tap(find.byType(CraftskyContextMenuButton).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Copy link'));
        await tester.pumpAndSettle();
        final link = Uri.parse(copied!);
        expect(link.origin, 'https://app.craftsky.social');
        expect(
          link.pathSegments,
          kind == 'post'
              ? ['posts', post.author.did.value, post.rkey.value]
              : ['posts', 'did:plc:bob', 'root'],
        );
        expect(
          link.queryParameters['focus'],
          kind == 'post' ? null : post.uri.value,
        );
      });
    }

    testWidgets('IT-014 renders full external card and applies images-win', (
      tester,
    ) async {
      const external = PostExternal(
        uri: 'https://example.com/pattern',
        title: 'Full pattern card',
        description: 'Description',
      );
      await _pump(tester, PostCard(post: _post(external: external)));

      expect(find.byType(ExternalCard), findsOneWidget);
      await _pump(
        tester,
        PostCard(
          post: _post(
            external: external,
            images: [
              PostImage(cid: 'bafyimage', mime: 'image/jpeg', size: 1, alt: ''),
            ],
          ),
        ),
      );
      expect(find.byType(ExternalCard), findsNothing);
    });

    testWidgets(
      'UT-005 exposes the authoritative pin action only on eligible owner '
      'cards',
      (tester) async {
        final repository = FakePostRepository(
          onProfilePins: () async => const ProfilePinState(),
        );
        final overrides = [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _PinRegistryStorage(),
          ),
          postRepositoryProvider.overrideWithValue(repository),
        ];

        await _pump(
          tester,
          PostCard(post: _post(), allowProfilePinAction: true),
          overrides: overrides,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(CraftskyIconsBold.more));
        await tester.pumpAndSettle();
        expect(find.text('Pin post'), findsOneWidget);
        expect(find.text('Unpin post'), findsNothing);
        await tester.tapAt(Offset.zero);
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await _pump(tester, PostCard(post: _post()), overrides: overrides);
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(CraftskyIconsBold.more));
        await tester.pumpAndSettle();
        expect(find.text('Pin post'), findsNothing);
      },
    );

    testWidgets('locked post pin keeps its label and pin icon', (tester) async {
      await _pump(
        tester,
        PostCard(post: _post(), allowProfilePinAction: true),
        pinTier: SubscriptionTier.free,
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _PinRegistryStorage(),
          ),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onProfilePins: () async => const ProfilePinState(),
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();

      expect(find.text('Pin post'), findsOneWidget);
      expect(find.textContaining('requires Plus'), findsNothing);
      final icon = find.byType(PlusActionIcon);
      expect(icon, findsOneWidget);
      expect(
        find.descendant(of: icon, matching: find.byIcon(CraftskyIconsBold.pin)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: icon,
          matching: find.byType(PlusTierIcon),
        ),
        subscriptionsEnabled ? findsOneWidget : findsNothing,
      );
    });

    testWidgets('pin action locks while paid access refreshes', (tester) async {
      final refreshedTier = Completer<SubscriptionTier>();
      var loads = 0;
      var writes = 0;
      await _pump(
        tester,
        PostCard(post: _post(), allowProfilePinAction: true),
        loadPinTier: () => loads++ == 0
            ? Future.syncValue(SubscriptionTier.plus)
            : refreshedTier.future,
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _PinRegistryStorage(),
          ),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onProfilePins: () async => const ProfilePinState(),
              onPin: (_, _) async {
                writes++;
                return const ProfilePinState();
              },
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PostCard)),
      );
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      container.invalidate(subscriptionAccessProvider);
      await tester.pumpAndSettle();
      expect(loads, 2);
      await tester.tap(find.text('Pin post'));
      await tester.pumpAndSettle();
      expect(writes, 0);
      refreshedTier.complete(SubscriptionTier.free);
      await tester.pumpAndSettle();
    });

    testWidgets('UT-005 derives Unpin and rejects non-owner and reply cards', (
      tester,
    ) async {
      final standard = _post();
      final repository = FakePostRepository(
        onProfilePins: () async =>
            ProfilePinState(standardPostUri: standard.uri.value),
      );
      final ownerOverrides = [
        authSessionProvider.overrideWith(
          () => SignedInAuthSession(did: 'did:plc:alice'),
        ),
        secureSessionRegistryStorageProvider.overrideWithValue(
          _PinRegistryStorage(),
        ),
        postRepositoryProvider.overrideWithValue(repository),
      ];

      await _pump(
        tester,
        PostCard(post: standard, allowProfilePinAction: true),
        overrides: ownerOverrides,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      expect(find.text('Unpin post'), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await _pump(
        tester,
        PostCard(post: standard, allowProfilePinAction: true),
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:bob'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _PinRegistryStorage(),
          ),
          postRepositoryProvider.overrideWithValue(repository),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      expect(find.text('Pin post'), findsNothing);
      expect(find.text('Unpin post'), findsNothing);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      final reply = _post(
        reply: PostReply(
          root: PostRef(uri: standard.uri.value, cid: standard.cid.value),
          parent: PostRef(uri: standard.uri.value, cid: standard.cid.value),
        ),
      );
      await _pump(
        tester,
        PostCard(post: reply, allowProfilePinAction: true),
        overrides: ownerOverrides,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      expect(find.text('Pin post'), findsNothing);
      expect(find.text('Unpin post'), findsNothing);
    });

    testWidgets('unpins a displayed project update through the saved target', (
      tester,
    ) async {
      const saved = 'at://did:plc:alice/social.craftsky.feed.post/original';
      final update = PostMapper.fromMap({
        ..._post(
          project: const Project(
            common: ProjectCommon(
              craftType: 'social.craftsky.feed.defs#knitting',
            ),
          ),
        ).toMap(),
        'profilePinSourceUri': saved,
      });
      final writes = <String>[];
      final repository = FakePostRepository(
        onProfilePins: () async => const ProfilePinState(projectPostUri: saved),
        onUnpin: (did, rkey) async {
          writes.add('$did/$rkey');
          return const ProfilePinState();
        },
      );
      await _pump(
        tester,
        PostCard(post: update, allowProfilePinAction: true),
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _PinRegistryStorage(),
          ),
          postRepositoryProvider.overrideWithValue(repository),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpin post'));
      await tester.pumpAndSettle();
      expect(writes, ['did:plc:alice/original']);
    });

    testWidgets('UT-005 disables only actions in the pending slot', (
      tester,
    ) async {
      final standardPin = Completer<ProfilePinState>();
      final repository = FakePostRepository(
        onProfilePins: () async => const ProfilePinState(),
        onPin: (_, _) => standardPin.future,
      );
      final overrides = [
        authSessionProvider.overrideWith(
          () => SignedInAuthSession(did: 'did:plc:alice'),
        ),
        secureSessionRegistryStorageProvider.overrideWithValue(
          _PinRegistryStorage(),
        ),
        postRepositoryProvider.overrideWithValue(repository),
      ];
      final project = _post(
        project: const Project(
          common: ProjectCommon(
            craftType: 'social.craftsky.feed.defs#knitting',
          ),
        ),
      );
      await _pump(
        tester,
        ListView(
          children: [
            PostCard(post: _post(), allowProfilePinAction: true),
            PostCard(post: project, allowProfilePinAction: true),
          ],
        ),
        overrides: overrides,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(CraftskyIconsBold.more).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin post'));
      await tester.pump();

      await tester.pump(const Duration(milliseconds: 400));
      final standardMenu = find.byType(CraftskyContextMenuButton).first;
      expect(
        find.descendant(
          of: standardMenu,
          matching: find.byType(StitchProgressIndicator),
        ),
        findsOneWidget,
      );
      final standardButton = tester.widget<IconButton>(
        find.descendant(of: standardMenu, matching: find.byType(IconButton)),
      );
      expect(standardButton.onPressed, isNull);

      await tester.tap(find.byIcon(CraftskyIconsBold.more).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final projectTile = tester.widget<ListTile>(
        find.ancestor(
          of: find.text('Pin post'),
          matching: find.byType(ListTile),
        ),
      );
      expect(projectTile.enabled, isTrue);

      standardPin.complete(const ProfilePinState());
      await tester.pumpAndSettle();
    });

    testWidgets(
      'UT-007 renders a non-interactive accessible pinned attribution',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await _pump(
          tester,
          MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 800),
              textScaler: TextScaler.linear(2),
            ),
            child: PostCard(post: _post(), showPinnedProfileAttribution: true),
          ),
        );

        expect(find.text('Pinned post'), findsOneWidget);
        expect(find.byIcon(CraftskyIcons.pin), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.label == 'Pinned post',
          ),
          findsOneWidget,
        );
        final attributionSemantics = tester.widget<Semantics>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.label == 'Pinned post',
          ),
        );
        expect(attributionSemantics.properties.button, isNot(true));
        expect(attributionSemantics.properties.onTap, isNull);
        semantics.dispose();
      },
    );

    testWidgets('AT-003 author identity opens the full DID profile route', (
      tester,
    ) async {
      GoRouterState? destination;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: PostCard(post: _post(displayName: 'Alice')),
            ),
          ),
          GoRoute(
            path: '/profiles/:did',
            builder: (_, state) {
              destination = state;
              return const Scaffold(body: Text('Profile'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authSessionProvider.overrideWith(SignedInAuthSession.new),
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

      await tester.tap(find.text('Alice'));
      await tester.pumpAndSettle();

      expect(destination?.uri.path, '/profiles/did%3Aplc%3Aalice');
      expect(destination?.extra, isA<ProfileAvatarTransition>());
    });

    testWidgets('AT-001 renders bookmark immediately before overflow', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        PostCard(post: _post()),
        overrides: [authSessionProvider.overrideWith(SignedInAuthSession.new)],
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(CraftskyIconsBold.unsaved), findsOneWidget);
      expect(find.byIcon(CraftskyIcons.saved), findsNothing);
      final bookmarkCenter = tester.getCenter(
        find.byIcon(CraftskyIconsBold.unsaved),
      );
      final overflowCenter = tester.getCenter(
        find.byIcon(CraftskyIconsBold.more),
      );
      expect(bookmarkCenter.dx, lessThan(overflowCenter.dx));
      expect(
        tester
            .getSemantics(find.byTooltip('Save post'))
            .flagsCollection
            .isSelected,
        Tristate.isFalse,
      );
      expect(find.textContaining('save'), findsNothing);
      semantics.dispose();
    });

    testWidgets('AT-001 renders selected bookmark semantics', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(
        tester,
        PostCard(post: _post(viewerHasSaved: true)),
        overrides: [authSessionProvider.overrideWith(SignedInAuthSession.new)],
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(CraftskyIcons.saved), findsOneWidget);
      expect(
        tester
            .getSemantics(find.byTooltip('Remove from saved posts'))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      semantics.dispose();
    });

    testWidgets('AT-001 unsaved bookmark opens chooser without saving', (
      tester,
    ) async {
      final account = AccountKey('did:plc:test');
      final repository = _PostCardSavedRepository();
      await _pump(
        tester,
        PostCard(post: _post()),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          accountSavedPostRepositoryProvider(
            account,
          ).overrideWith((ref) async => repository),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Save post'));
      await tester.pumpAndSettle();

      expect(find.byType(SavePostDialog), findsOneWidget);
      expect(repository.saveCalls, 0);
    });

    testWidgets('AT-001 saved bookmark starts one optimistic unsave', (
      tester,
    ) async {
      final account = AccountKey('did:plc:test');
      final repository = _PostCardSavedRepository()
        ..unsaveCompleter = Completer<void>();
      await _pump(
        tester,
        PostCard(
          post: _post(viewerHasSaved: true, viewerSavedFolderId: 'folder-a'),
        ),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          accountSavedPostRepositoryProvider(
            account,
          ).overrideWith((ref) async => repository),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Remove from saved posts'));
      await tester.pump();
      await tester.tap(find.byIcon(CraftskyIconsBold.unsaved));
      await tester.pump();

      expect(find.byIcon(CraftskyIconsBold.unsaved), findsOneWidget);
      expect(repository.unsaveCalls, 1);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('AT-003 failed unsave restores bookmark with safe feedback', (
      tester,
    ) async {
      final account = AccountKey('did:plc:test');
      final repository = _PostCardSavedRepository()
        ..unsaveCompleter = Completer<void>();
      await _pump(
        tester,
        PostCard(
          post: _post(
            viewerHasSaved: true,
            viewerSavedFolderId: 'private-folder-sentinel',
          ),
        ),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          accountSavedPostRepositoryProvider(
            account,
          ).overrideWith((ref) async => repository),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Remove from saved posts'));
      await tester.pump();
      expect(find.byIcon(CraftskyIconsBold.unsaved), findsOneWidget);

      repository.unsaveCompleter!.completeError(
        StateError('private-folder-sentinel request failed'),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(CraftskyIcons.saved), findsOneWidget);
      expect(
        find.text("This post couldn't be removed. Try again."),
        findsOneWidget,
      );
      expect(find.textContaining('private-folder-sentinel'), findsNothing);
      expect(find.text('Undo'), findsNothing);
      expect(repository.unsaveCalls, 1);
    });

    testWidgets('AT-003 canceled unsave restores bookmark silently', (
      tester,
    ) async {
      final account = AccountKey('did:plc:test');
      final repository = _PostCardSavedRepository()
        ..unsaveCompleter = Completer<void>();
      await _pump(
        tester,
        PostCard(
          post: _post(viewerHasSaved: true, viewerSavedFolderId: 'folder-a'),
        ),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          accountSavedPostRepositoryProvider(
            account,
          ).overrideWith((ref) async => repository),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Remove from saved posts'));
      await tester.pump();
      expect(find.byIcon(CraftskyIconsBold.unsaved), findsOneWidget);

      repository.unsaveCompleter!.completeError(const ApiCanceled());
      await tester.pumpAndSettle();

      expect(find.byIcon(CraftskyIcons.saved), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(
        find.text("This post couldn't be removed. Try again."),
        findsNothing,
      );
      expect(repository.unsaveCalls, 1);
    });

    testWidgets('renders author, handle, body, and relative time', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post(displayName: 'Alice')));

      expect(find.text('Alice'), findsOneWidget);
      expect(find.textContaining('@alice.craftsky.social'), findsOneWidget);
      expect(
        find.text('Cast on for the Hitchhiker shawl tonight.'),
        findsOneWidget,
      );
      expect(find.textContaining('3m'), findsOneWidget);
      expect(find.byIcon(CraftskyIconsBold.more), findsOneWidget);
      expect(find.byIcon(CraftskyIconsBold.like), findsOneWidget);
      expect(find.byIcon(CraftskyIconsBold.comment), findsOneWidget);
      expect(find.text('Reply'), findsNothing);
      expect(find.byIcon(CraftskyIconsBold.repost), findsOneWidget);
      expect(find.text('0'), findsNothing);

      final replyIcon = tester.widget<Icon>(
        find.byIcon(CraftskyIconsBold.comment),
      );
      final likeIcon = tester.widget<Icon>(find.byIcon(CraftskyIconsBold.like));
      final repostIcon = tester.widget<Icon>(
        find.byIcon(CraftskyIconsBold.repost),
      );
      expect(replyIcon.color, BrandColors.ink2);
      expect(likeIcon.color, BrandColors.ink2);
      expect(repostIcon.color, BrandColors.ink2);
    });

    testWidgets('author identity tap target does not fill the header row', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post(displayName: 'Alice')));

      final identityTarget = find.ancestor(
        of: find.text('Alice'),
        matching: find.byType(GestureDetector),
      );
      final time = find.textContaining('3m');

      expect(
        tester.getTopRight(identityTarget.first).dx,
        lessThan(tester.getTopLeft(time).dx),
      );
      expect(
        tester.getRect(find.byType(CraftskyCard).first).right -
            tester.getRect(time).right,
        lessThan(32),
      );
    });

    testWidgets('large text identity uses available width before truncating', (
      tester,
    ) async {
      await _pump(
        tester,
        MediaQuery(
          data: const MediaQueryData(
            size: Size(430, 900),
            textScaler: TextScaler.linear(2),
          ),
          child: PostCard(
            post: _post(displayName: 'Doug Todd', handle: 'dougtodd.dev'),
          ),
        ),
      );

      final identityTarget = find.ancestor(
        of: find.text('@dougtodd.dev'),
        matching: find.byType(GestureDetector),
      );
      final time = find.textContaining('3m');
      expect(tester.getSize(identityTarget.first).width, greaterThan(180));
      expect(
        tester.getTopRight(identityTarget.first).dx,
        lessThanOrEqualTo(tester.getTopLeft(time).dx),
      );
    });

    testWidgets(
      'AT-009 IT-015 renders accessible Instagram provenance on a full post',
      (tester) async {
        final semantics = tester.ensureSemantics();

        await _pump(
          tester,
          PostCard(
            post: _post(
              externalImport: const ExternalImport(source: 'instagram'),
            ),
          ),
        );

        expect(find.text('Imported from Instagram'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Imported from Instagram'),
          findsOneWidget,
        );
        final label = tester.widget<Text>(find.text('Imported from Instagram'));
        final theme = Theme.of(tester.element(find.byType(PostCard)));
        expect(label.style?.color, theme.colorScheme.outline);
        expect(label.style?.fontSize, theme.textTheme.labelSmall?.fontSize);
        semantics.dispose();
      },
    );

    testWidgets(
      'IR-004 REG-004 guest transport preserves imported-card disclosure',
      (tester) async {
        final wire =
            _post(
                externalImport: const ExternalImport(source: 'instagram'),
              ).toMap()
              ..remove('indexedAt')
              ..remove('viewerHasLiked')
              ..remove('viewerHasReposted')
              ..remove('viewerHasReplied')
              ..remove('viewerHasSaved');
        final display =
            PublicReadRequest.resolve(
                  '/v1/posts/did:plc:alice/3lf2abc',
                  'GET',
                  {},
                ).adapt(wire)!
                as Map<String, dynamic>;
        final post = PostMapper.fromMap(display);
        for (final audience in [
          testMemberBrowsingOverride,
          testGuestBrowsingOverride,
        ]) {
          await tester.pumpWidget(const SizedBox.shrink());
          await _pump(tester, PostCard(post: post), overrides: [audience]);
          expect(find.text('Imported from Instagram'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'REG-007 ordinary and unknown full posts show no provenance label',
      (tester) async {
        for (final provenance in <ExternalImport?>[
          null,
          const ExternalImport(source: 'future-service'),
        ]) {
          await _pump(
            tester,
            PostCard(post: _post(externalImport: provenance)),
          );

          expect(find.text('Imported from Instagram'), findsNothing);
        }
      },
    );

    testWidgets('AT-005 styles valid post facets with theme primary color', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            text: 'Hi @alice #Lace',
            facets: [
              _facet(3, 9, {
                r'$type': 'app.bsky.richtext.facet#mention',
                'did': 'did:plc:alice',
              }),
              _facet(10, 15, {
                r'$type': 'app.bsky.richtext.facet#tag',
                'tag': 'Lace',
              }),
            ],
          ),
        ),
      );

      final body = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.textSpan?.toPlainText() == 'Hi @alice #Lace',
        ),
      );
      final spans = _leafTextSpans(body.textSpan! as TextSpan);

      expect(spans.map((span) => span.text), ['Hi ', '@alice', ' ', '#Lace']);
      expect(spans[1].style?.color, BrandColors.cobalt);
      expect(spans[3].style?.color, BrandColors.cobalt);
    });

    testWidgets('renders post body links with the shared display label', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            text: 'See https://example.com/patterns/top?utm_source=feed',
            facets: [
              _facet(4, 52, {
                r'$type': 'app.bsky.richtext.facet#link',
                'uri': 'https://example.com/patterns/top?utm_source=feed',
              }),
            ],
          ),
        ),
      );

      final body = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.textSpan?.toPlainText() == 'See example.com/patterns/top',
        ),
      );
      final spans = _leafTextSpans(body.textSpan! as TextSpan);

      expect(spans.map((span) => span.text), [
        'See ',
        'example.com/patterns/top',
      ]);
      expect(spans[1].style?.color, BrandColors.cobalt);
    });

    testWidgets('post body links confirm before opening', (tester) async {
      Uri? launched;
      await _pump(
        tester,
        PostCard(
          post: _post(
            text: 'https://example.com/patterns/top?utm_source=feed',
            facets: [
              _facet(0, 48, {
                r'$type': 'app.bsky.richtext.facet#link',
                'uri': 'https://example.com/patterns/top?utm_source=feed',
              }),
            ],
          ),
        ),
        overrides: [
          facetUrlLauncherProvider.overrideWithValue((uri) async {
            launched = uri;
            return true;
          }),
        ],
      );

      await tester.tap(find.text('example.com/patterns/top'));
      await tester.pumpAndSettle();

      expect(find.text('Open link?'), findsOneWidget);
      expect(
        find.text('https://example.com/patterns/top?utm_source=feed'),
        findsOneWidget,
      );
      expect(launched, isNull);

      await tester.tap(find.text('Open link'));
      await tester.pumpAndSettle();

      expect(
        launched,
        Uri.parse('https://example.com/patterns/top?utm_source=feed'),
      );
    });

    testWidgets('renders engagement counts and selected colours', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            likeCount: 5,
            repostCount: 2,
            replyCount: 3,
            viewerHasLiked: true,
            viewerHasReposted: true,
            viewerHasReplied: true,
          ),
        ),
      );

      expect(find.byIcon(CraftskyIcons.liked), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      final replyIcon = tester.widget<Icon>(
        find.byIcon(CraftskyIconsBold.comment),
      );
      final likeIcon = tester.widget<Icon>(find.byIcon(CraftskyIcons.liked));
      final repostIcon = tester.widget<Icon>(
        find.byIcon(CraftskyIconsBold.repost),
      );
      final replyCount = tester.widget<Text>(find.text('3'));
      final likeCount = tester.widget<Text>(find.text('5'));
      final repostCount = tester.widget<Text>(find.text('2'));

      expect(replyIcon.color, BrandColors.clay);
      expect(likeIcon.color, BrandColors.red);
      expect(repostIcon.color, BrandColors.moss);
      expect(replyCount.style?.color, BrandColors.clay);
      expect(likeCount.style?.color, BrandColors.red);
      expect(repostCount.style?.color, BrandColors.moss);
    });

    testWidgets('like feedback stays on the initiating copy of a post', (
      tester,
    ) async {
      var likes = 0;
      await _pump(
        tester,
        Column(
          children: [
            PostCard(post: _post(), onLike: () => likes++),
            PostCard(post: _post(), onLike: () => likes++),
          ],
        ),
      );
      await tester.tap(find.byIcon(CraftskyIconsBold.like).first);
      await tester.pump();
      expect(likes, 1);
      expect(
        find.descendant(
          of: find.byType(PostCard).first,
          matching: find.byKey(const Key('post-like-reaction')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(PostCard).last,
          matching: find.byKey(const Key('post-like-reaction')),
        ),
        findsNothing,
      );
      await tester.pump(const Duration(milliseconds: 1500));
      expect(find.byKey(const Key('post-like-reaction')), findsNothing);
    });

    for (final (kind, reverseCompletion, failFirst) in [
      (PostCardContentKind.comment, false, false),
      (PostCardContentKind.comment, true, false),
      (PostCardContentKind.reply, true, false),
      (PostCardContentKind.comment, false, true),
    ]) {
      testWidgets(
        'rapid ${kind.name} likes remain independent '
        '(reverse=$reverseCompletion, failure=$failFirst)',
        (tester) async {
          final posts = [
            for (final key in ['first', 'second'])
              _post(
                uri: 'at://did:plc:alice/social.craftsky.feed.post/$key',
                text: key,
              ).copyWith(rkey: RecordKey.parse(key)),
          ];
          final responses = [
            Completer<InteractionWriteResponse>(),
            Completer<InteractionWriteResponse>(),
          ];
          final mutations = <Future<void>>[];
          await _pump(
            tester,
            Consumer(
              builder: (context, ref, child) => Column(
                children: [
                  for (final post in posts)
                    PostCard(
                      post: post,
                      contentKind: kind,
                      onLike: () => mutations.add(
                        ref
                            .read(toggleLikePostProvider.notifier)
                            .toggle(post: post),
                      ),
                    ),
                ],
              ),
            ),
            overrides: [
              postRepositoryProvider.overrideWithValue(
                FakePostRepository(
                  onLike: (_, key) =>
                      responses[key == posts.first.rkey ? 0 : 1].future,
                ),
              ),
            ],
          );
          for (var index = 0; index < 2; index++) {
            await tester.tap(
              find.descendant(
                of: find.byType(PostCard).at(index),
                matching: find.byWidgetPredicate(
                  (widget) => widget is Tooltip && widget.message == 'Like',
                ),
              ),
            );
            await tester.pump();
            expect(find.byIcon(CraftskyIcons.liked), findsNWidgets(index + 1));
          }
          expect(responses.every((response) => !response.isCompleted), isTrue);
          final completionOrder = reverseCompletion ? [1, 0] : [0, 1];
          for (final index in completionOrder) {
            if (index == 0 && failFirst) {
              responses[index].completeError(Exception('first like rejected'));
            } else {
              responses[index].complete(_interaction(posts[index]));
            }
            await mutations[index];
            await tester.pump();
            for (var row = 0; row < 2; row++) {
              final rolledBack =
                  row == 0 && failFirst && responses[0].isCompleted;
              expect(
                find.descendant(
                  of: find.byType(PostCard).at(row),
                  matching: find.byIcon(CraftskyIcons.liked),
                ),
                rolledBack ? findsNothing : findsOneWidget,
              );
              expect(
                find.descendant(
                  of: find.byType(PostCard).at(row),
                  matching: find.text('1'),
                ),
                rolledBack ? findsNothing : findsOneWidget,
              );
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets('like keeps its icon while its request is pending', (
      tester,
    ) async {
      final request = Completer<void>();
      await _pump(
        tester,
        PostCard(post: _post(), onLike: () => request.future),
      );
      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is Tooltip && widget.message == 'Like',
        ),
      );
      await tester.pump();
      expect(find.byType(StitchProgressIndicator), findsNothing);
      expect(find.byIcon(CraftskyIconsBold.like), findsOneWidget);
      request.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('optimistically renders a like and rolls it back on failure', (
      tester,
    ) async {
      final post = _post(likeCount: 2);
      final response = Completer<InteractionWriteResponse>();
      final fake = FakePostRepository(
        onLike: (did, rkey) => response.future,
      );
      late Future<void> mutation;
      await _pump(
        tester,
        Consumer(
          builder: (context, ref, child) => PostCard(
            post: post,
            onLike: () {
              mutation = ref
                  .read(toggleLikePostProvider.notifier)
                  .toggle(post: post);
            },
          ),
        ),
        overrides: [postRepositoryProvider.overrideWithValue(fake)],
      );

      await tester.tap(
        find.byWidgetPredicate(
          (widget) => widget is Tooltip && widget.message == 'Like',
        ),
      );
      await tester.pump();

      expect(find.byIcon(CraftskyIcons.liked), findsOneWidget);
      expect(find.byKey(const Key('post-like-reaction')), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      response.completeError(Exception('rejected'));
      await mutation;
      await tester.pump();

      expect(find.byIcon(CraftskyIcons.liked), findsNothing);
      expect(find.byKey(const Key('post-like-reaction')), findsNothing);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('ignores completed mutation state after overlay expiry', (
      tester,
    ) async {
      var authoritative = _post(likeCount: 2);
      var now = DateTime.utc(2026, 10, 29);
      final controller = PdsRecordOperationController(
        now: () => now,
        schedule: (_, _) {},
      );
      addTearDown(controller.reset);
      late WidgetRef widgetRef;
      late StateSetter update;
      final fake = FakePostRepository(
        onLike: (did, rkey) async => _interaction(authoritative),
      );
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return Consumer(
              builder: (context, ref, child) {
                widgetRef = ref;
                return PostCard(post: authoritative);
              },
            );
          },
        ),
        overrides: [
          postRepositoryProvider.overrideWithValue(fake),
          pdsRecordOperationControllerProvider.overrideWithValue(controller),
        ],
      );

      await widgetRef
          .read(toggleLikePostProvider.notifier)
          .toggle(post: authoritative);
      await tester.pump();
      expect(find.byIcon(CraftskyIcons.liked), findsOneWidget);

      widgetRef
          .read(pdsRecordOperationControllerProvider)
          .reconcile(
            likePostMutationScopeForLease(null, authoritative),
            true,
          );
      expect(controller.activeOverlays, hasLength(1));
      now = now.add(const Duration(seconds: 30));
      controller.advanceTime();
      update(() {
        authoritative = authoritative.copyWith(
          viewerHasLiked: false,
          likeCount: 2,
        );
      });
      await tester.pump();

      expect(find.byIcon(CraftskyIcons.liked), findsNothing);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets(
      'optimistically renders a repost and rolls it back on failure',
      (tester) async {
        final post = _post(repostCount: 2);
        final response = Completer<InteractionWriteResponse>();
        final fake = FakePostRepository(
          onRepost: (did, rkey) => response.future,
        );
        late Future<void> mutation;
        await _pump(
          tester,
          Consumer(
            builder: (context, ref, child) => PostCard(
              post: post,
              onRepost: () {
                mutation = ref
                    .read(toggleRepostPostProvider.notifier)
                    .toggle(post: post);
              },
              onQuote: (_) {},
            ),
          ),
          overrides: [postRepositoryProvider.overrideWithValue(fake)],
        );

        await tester.tap(find.byIcon(CraftskyIconsBold.repost));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Repost'));
        await tester.pumpAndSettle();

        expect(find.text('3'), findsOneWidget);
        expect(
          tester.widget<Icon>(find.byIcon(CraftskyIconsBold.repost)).color,
          BrandColors.moss,
        );

        response.completeError(Exception('rejected'));
        await mutation;
        await tester.pump();

        expect(find.text('2'), findsOneWidget);
        expect(
          tester.widget<Icon>(find.byIcon(CraftskyIconsBold.repost)).color,
          isNot(BrandColors.moss),
        );
      },
    );

    testWidgets('renders combined share count from reposts and quotes', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post(repostCount: 2, quoteCount: 3)));

      expect(find.text('5'), findsOneWidget);
      expect(find.text('2'), findsNothing);
      expect(find.text('3'), findsNothing);
    });

    testWidgets('AT-008 shared cards do not render interaction summaries', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(post: _post(likeCount: 3, repostCount: 2, quoteCount: 1)),
      );

      expect(find.byType(PostInteractionSummary), findsNothing);
      expect(find.text('3 Likes'), findsNothing);
      expect(find.text('2 Reposts'), findsNothing);
      expect(find.text('1 Quote'), findsNothing);
    });

    testWidgets('renders tappable repost attribution inside the card', (
      tester,
    ) async {
      var reposterTaps = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(),
          repostReason: RepostReason(
            type: RepostReasonType.repost,
            by: PostAuthor(
              did: 'did:plc:bob',
              handle: 'bob.craftsky.social',
              displayName: 'Bob',
            ),
            uri: 'at://did:plc:bob/social.craftsky.feed.repost/repost-target',
            createdAt: DateTime(2026, 5, 22, 13),
            indexedAt: DateTime(2026, 5, 22, 13),
          ),
          onReposterTap: () => reposterTaps++,
        ),
      );

      final attribution = find.text('Reposted by Bob');
      expect(attribution, findsOneWidget);
      expect(
        find.ancestor(of: attribution, matching: find.byType(CraftskyCard)),
        findsOneWidget,
      );

      await tester.tap(attribution);
      expect(reposterTaps, 1);
    });

    testWidgets('renders an accessible disclosure on a sponsored post', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();

      await _pump(tester, PostCard(post: _post(sponsored: true)));

      expect(find.bySemanticsLabel('Sponsored'), findsOneWidget);
      final target = find.byKey(const Key('sponsored-info-tooltip-trigger'));
      expect(target, findsOneWidget);
      expect(
        tester.getSize(target).width,
        lessThan(tester.getSize(find.byType(CraftskyCard).first).width / 2),
      );
      expect(
        tester.getCenter(find.byIcon(CraftskyIcons.info)).dx,
        lessThan(tester.getCenter(find.text('Sponsored')).dx),
      );
      expect(
        tester.getTopLeft(target).dy,
        closeTo(tester.getBottomLeft(find.byType(ProfileAvatar).first).dy, 0.5),
      );
      semantics.dispose();
    });

    testWidgets('explains sponsored content when the info icon is tapped', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post(sponsored: true)));

      await tester.tap(find.text('Sponsored'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        find.text(
          'The creator marked this post as sponsored because they received '
          'money, products, or another benefit.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('explains sponsored content when the label is hovered', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post(sponsored: true)));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer();

      final label = find.byKey(const Key('sponsored-info-tooltip-trigger'));
      final card = find.byType(CraftskyCard).first;
      await mouse.moveTo(
        Offset(
          tester.getTopRight(card).dx - 16,
          tester.getCenter(label).dy,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The creator marked this post as sponsored because they received '
          'money, products, or another benefit.',
        ),
        findsNothing,
      );

      await mouse.moveTo(tester.getCenter(find.text('Sponsored')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'The creator marked this post as sponsored because they received '
          'money, products, or another benefit.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('AT-010 renders visible quote through PostSummary', (
      tester,
    ) async {
      var quotedPostTaps = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(
            text: 'My take on this pattern.',
            quoteView: QuoteView(
              state: 'visible',
              post: QuotePreviewPost(
                uri: 'at://did:plc:bob/social.craftsky.feed.post/target',
                cid: 'bafyquote',
                text: 'Original quoted post',
                author: PostAuthor(
                  did: 'did:plc:bob',
                  handle: 'bob.craftsky.social',
                  displayName: 'Bob',
                ),
                createdAt: DateTime(2026, 5, 22, 12),
                sponsored: false,
              ),
            ),
          ),
          onQuotedPostTap: () => quotedPostTaps++,
        ),
      );

      expect(find.byType(PostSummary), findsOneWidget);
      await tester.tap(find.text('Original quoted post'));
      expect(quotedPostTaps, 1);
    });

    testWidgets('protected post card never renders sentinel content', (
      tester,
    ) async {
      final post = PostMapper.fromMap({
        'availability': 'blocked',
        'sponsored': false,
        'relationship': {'state': 'blocked', 'revealable': false},
      });
      await _pump(tester, PostCard(post: post));

      expect(find.text('Post unavailable'), findsOneWidget);
      expect(find.byIcon(CraftskyIconsBold.like), findsNothing);
      expect(find.byIcon(CraftskyIconsBold.unsaved), findsNothing);
      expect(find.byIcon(CraftskyIcons.saved), findsNothing);
      expect(find.byIcon(CraftskyIconsBold.more), findsNothing);
      expect(find.textContaining('unavailable.invalid'), findsNothing);
    });

    for (final kind in [
      PostCardContentKind.comment,
      PostCardContentKind.reply,
    ]) {
      testWidgets(
        'labels $kind action Reply without public parent references',
        (
          tester,
        ) async {
          await _pump(
            tester,
            PostCard(
              post: _post(),
              contentKind: kind,
              showReplyCount: false,
              showReplyLabel: true,
            ),
          );
          expect(find.text('Reply'), findsOneWidget);
          expect(find.text('Comment'), findsNothing);
        },
      );
    }

    testWidgets('colours reply label when viewer has replied', (tester) async {
      await _pump(
        tester,
        PostCard(
          post: _post(viewerHasReplied: true),
          showReplyCount: false,
          showReplyLabel: true,
        ),
      );

      final replyIcon = tester.widget<Icon>(
        find.byIcon(CraftskyIconsBold.comment),
      );
      final replyLabel = tester.widget<Text>(find.text('Comment'));

      expect(replyIcon.color, BrandColors.clay);
      expect(replyLabel.style?.color, BrandColors.clay);
    });

    testWidgets('uses bright clay for selected replies in dark mode', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(viewerHasReplied: true),
          showReplyCount: false,
          showReplyLabel: true,
        ),
        theme: AppTheme.darkThemeData,
      );

      final replyIcon = tester.widget<Icon>(
        find.byIcon(CraftskyIconsBold.comment),
      );
      final replyLabel = tester.widget<Text>(find.text('Comment'));

      expect(replyIcon.color, BrandColors.clay);
      expect(replyLabel.style?.color, BrandColors.clay);
      expect(
        _contrastRatio(
          BrandColors.clay,
          AppTheme.darkThemeData.colorScheme.surface,
        ),
        greaterThanOrEqualTo(4.5),
      );
    });

    testWidgets('formats large engagement counts compactly', (tester) async {
      await _pump(
        tester,
        PostCard(
          post: _post(likeCount: 1234, repostCount: 15000, replyCount: 2000000),
        ),
      );

      expect(find.text('1.2k'), findsOneWidget);
      expect(find.text('15k'), findsOneWidget);
      expect(find.text('2m'), findsOneWidget);
      expect(find.text('1234'), findsNothing);
    });

    testWidgets('can hide reply count while keeping reply action', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(replyCount: 3),
          showReplyCount: false,
          showReplyLabel: true,
        ),
      );

      expect(find.byIcon(CraftskyIconsBold.comment), findsOneWidget);
      expect(find.text('3'), findsNothing);
      expect(find.text('Comment'), findsOneWidget);
    });

    testWidgets('can hide reply label while keeping reply count', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post(replyCount: 3)));

      expect(find.byIcon(CraftskyIconsBold.comment), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Comment'), findsNothing);
    });

    testWidgets('flat style does not use the card surface', (tester) async {
      await _pump(
        tester,
        PostCard(
          post: _post(),
          style: PostCardStyle.flat,
          showReplyLabel: true,
        ),
      );

      expect(find.byType(CraftskyCard), findsNothing);
      expect(find.text('Comment'), findsOneWidget);
    });

    testWidgets('renders project summary before body text', (tester) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            text: 'Process shots, swipe through.',
            images: [
              PostImage(
                cid: 'bafkprojectimage1',
                mime: 'image/jpeg',
                size: 10,
                alt: 'Indigo jacket on a hanger',
                aspectRatio: const PostImageAspectRatio(width: 4, height: 1),
                thumb: 'https://cdn.example.com/project-thumb.jpg',
                fullsize: 'https://cdn.example.com/project-full.jpg',
              ),
            ],
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.sewingCraftToken,
                status: ProjectOptionCatalogs.finishedStatusToken,
                title: 'Wiksten Haori in indigo linen',
                pattern: ProjectPattern(
                  name: 'Wiksten Haori',
                  designer: 'Jenny Gordy',
                ),
              ),
              details: SewingProjectDetails(sizeMade: 'Medium'),
            ),
          ),
        ),
      );

      expect(find.text('Wiksten Haori in indigo linen'), findsOneWidget);
      expect(find.text('Finished'), findsOneWidget);
      expect(find.text('Sewing'), findsOneWidget);
      expect(find.text('PATTERN'), findsOneWidget);
      expect(find.text('Wiksten Haori'), findsOneWidget);
      expect(find.text('Jenny Gordy'), findsOneWidget);
      expect(find.text('SIZE'), findsNothing);
      expect(find.text('Medium'), findsNothing);
      expect(find.text('Process shots, swipe through.'), findsOneWidget);
      expect(
        tester.getCenter(find.byKey(const Key('post-image-carousel'))).dy,
        lessThan(
          tester.getCenter(find.text('Wiksten Haori in indigo linen')).dy,
        ),
      );
      expect(
        tester.getCenter(find.text('Wiksten Haori in indigo linen')).dy,
        lessThan(
          tester.getCenter(find.text('Process shots, swipe through.')).dy,
        ),
      );

      final title = tester.widget<Text>(
        find.text('Wiksten Haori in indigo linen'),
      );
      final theme = Theme.of(tester.element(find.byType(PostCard)));
      expect(title.style?.fontFamily, theme.textTheme.displaySmall?.fontFamily);
      expect(title.style?.fontSize, theme.textTheme.headlineSmall?.fontSize);

      expect(
        tester.getCenter(find.text('PATTERN')).dy,
        moreOrLessEquals(
          tester.getCenter(find.text('Wiksten Haori')).dy,
          epsilon: 1,
        ),
      );
      expect(
        tester.getBottomLeft(find.byKey(const Key('post-image-carousel'))).dy,
        lessThan(
          tester.getTopLeft(find.text('Wiksten Haori in indigo linen')).dy,
        ),
      );
      expect(
        tester.getTopLeft(find.text('Wiksten Haori in indigo linen')).dy,
        lessThan(
          tester.getTopLeft(find.text('Process shots, swipe through.')).dy,
        ),
      );
    });

    testWidgets('project details omit the standalone update shortcuts', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post:
              _post(
                project: const Project(
                  common: ProjectCommon(
                    craftType: 'knitting',
                    title: 'A sweater',
                  ),
                ),
              ).copyWith(
                projectNavigation: const {
                  'hasHistory': true,
                  'previousPost': {
                    'uri':
                        'at://did:plc:alice/social.craftsky.feed.post/previous',
                    'did': 'did:plc:alice',
                    'rkey': 'previous',
                  },
                  'latestPost': {
                    'uri':
                        'at://did:plc:alice/social.craftsky.feed.post/latest',
                    'did': 'did:plc:alice',
                    'rkey': 'latest',
                  },
                },
              ),
          projectVariant: ProjectCardVariant.detail,
        ),
      );

      expect(find.text('A sweater'), findsOneWidget);
      expect(find.text('Previous update'), findsNothing);
      expect(find.text('Latest update'), findsNothing);
    });

    testWidgets('renders clickable facets in project pattern metadata', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            project: Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.knittingCraftToken,
                pattern: ProjectPattern(
                  name: '#hitchhiker',
                  nameFacets: [
                    _facet(0, 11, {
                      r'$type': 'app.bsky.richtext.facet#tag',
                      'tag': 'hitchhiker',
                    }),
                  ],
                  designer: '@alice.craftsky.social',
                  designerFacets: [
                    _facet(0, 22, {
                      r'$type': 'app.bsky.richtext.facet#mention',
                      'did': 'did:plc:alice',
                    }),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      final patternName = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text && widget.textSpan?.toPlainText() == '#hitchhiker',
        ),
      );
      final designer = tester.widget<Text>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.textSpan?.toPlainText() == '@alice.craftsky.social',
        ),
      );
      final patternNameSpan = _leafTextSpans(
        patternName.textSpan! as TextSpan,
      ).single;
      final designerSpan = _leafTextSpans(
        designer.textSpan! as TextSpan,
      ).single;

      expect(patternNameSpan.style?.color, BrandColors.cobalt);
      expect(patternNameSpan.recognizer, isNotNull);
      expect(designerSpan.style?.color, BrandColors.cobalt);
      expect(designerSpan.recognizer, isNotNull);
    });

    testWidgets('renders partial pattern metadata without empty rows', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.knittingCraftToken,
                pattern: ProjectPattern(name: 'Hitchhiker'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('PATTERN'), findsOneWidget);
      expect(find.text('Hitchhiker'), findsOneWidget);
      expect(find.textContaining(' by '), findsNothing);

      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.knittingCraftToken,
                pattern: ProjectPattern(designer: 'Martina Behm'),
              ),
            ),
          ),
        ),
      );

      expect(find.text('PATTERN'), findsOneWidget);
      expect(find.text('Martina Behm'), findsOneWidget);

      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.knittingCraftToken,
                pattern: ProjectPattern(),
              ),
            ),
          ),
        ),
      );

      expect(find.text('PATTERN'), findsNothing);
    });

    testWidgets('hides retired craft-specific size metadata', (tester) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.knittingCraftToken,
              ),
              details: KnittingProjectDetails(finishedSize: '40 in bust'),
            ),
          ),
        ),
      );
      expect(find.text('FINISHED SIZE'), findsNothing);
      expect(find.text('40 in bust'), findsNothing);

      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.crochetCraftToken,
              ),
              details: CrochetProjectDetails(finishedSize: 'Baby blanket'),
            ),
          ),
        ),
      );
      expect(find.text('FINISHED SIZE'), findsNothing);
      expect(find.text('Baby blanket'), findsNothing);

      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.quiltingCraftToken,
              ),
              details: QuiltingProjectDetails(size: '60 x 72 in'),
            ),
          ),
        ),
      );
      expect(find.text('SIZE'), findsNothing);
      expect(find.text('60 x 72 in'), findsNothing);

      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: ProjectOptionCatalogs.embroideryCraftToken,
              ),
            ),
          ),
        ),
      );
      expect(find.text('SIZE'), findsNothing);
      expect(find.text('FINISHED SIZE'), findsNothing);
    });

    testWidgets('falls back to readable labels for unknown project tokens', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            project: const Project(
              common: ProjectCommon(
                craftType: 'social.craftsky.feed.defs#machineKnitting',
                status: 'social.craftsky.feed.defs#blockedOut',
              ),
            ),
          ),
        ),
      );

      expect(find.text('Machine Knitting'), findsOneWidget);
      expect(find.text('Blocked Out'), findsOneWidget);
      expect(find.textContaining('social.craftsky'), findsNothing);
    });

    testWidgets('uses stronger treatment when highlighted', (tester) async {
      await _pump(tester, PostCard(post: _post(), isHighlighted: true));

      final highlighted = tester.widget<AnimatedContainer>(
        find.byWidgetPredicate(
          (widget) =>
              widget is AnimatedContainer && widget.decoration is BoxDecoration,
        ),
      );
      final decoration = highlighted.decoration! as BoxDecoration;
      final border = decoration.border! as Border;

      expect(decoration.color, BrandColors.sky.withValues(alpha: 0.32));
      expect(border.left.color, BrandColors.cobalt);
      expect(border.left.width, 6);
    });

    testWidgets('shows full timestamp tooltip on relative time', (
      tester,
    ) async {
      final createdAt = DateTime(2026, 5, 15, 14, 30);
      await _pump(tester, PostCard(post: _post(createdAt: createdAt)));

      final tooltip = tester.widget<Tooltip>(find.byType(Tooltip).first);
      expect(tooltip.message, contains('2026'));
      expect(tooltip.message, contains('2:30'));
    });

    testWidgets('lays out interaction actions left-aligned at natural widths', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(post: _post(likeCount: 5, repostCount: 2, replyCount: 3)),
      );

      expect(find.byType(TextButton), findsNWidgets(3));
      final likeRect = tester.getRect(find.byType(TextButton).at(0));
      final replyRect = tester.getRect(find.byType(TextButton).at(1));
      final repostRect = tester.getRect(find.byType(TextButton).at(2));

      expect(likeRect.left, lessThan(replyRect.left));
      expect(replyRect.left, lessThan(repostRect.left));
      expect(replyRect.width, likeRect.width);

      final replyCountRect = tester.getRect(find.text('3'));
      final likeCountRect = tester.getRect(find.text('5'));
      final repostCountRect = tester.getRect(find.text('2'));

      expect(replyCountRect.right, lessThan(replyRect.right));
      expect(likeCountRect.right, lessThan(likeRect.right));
      expect(repostCountRect.right, lessThan(repostRect.right));

      final replyCount = tester.widget<Text>(find.text('3'));
      expect(
        replyCount.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    testWidgets(
      'passes the visible carousel image when quoting after rebuild',
      (tester) async {
        int? chosen;
        final post = _post(
          images: [
            for (var i = 0; i < 4; i++)
              PostImage(
                cid: 'image-$i',
                mime: 'image/jpeg',
                size: 1,
                alt: 'Photo $i',
              ),
          ],
        );
        late StateSetter rebuild;
        await _pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return PostCard(post: post, onQuote: (index) => chosen = index);
            },
          ),
        );
        final page = tester.widget<PageView>(find.byType(PageView));
        page.controller!.jumpToPage(2);
        await tester.pumpAndSettle();
        rebuild(() {});
        await tester.pump();
        await tester.ensureVisible(find.byIcon(CraftskyIconsBold.repost));
        await tester.tap(find.byIcon(CraftskyIconsBold.repost));
        await tester.pumpAndSettle();
        expect(find.text('Use current image (3 of 4)'), findsOneWidget);
        expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(chosen, isNull);
        expect(find.text('Quote'), findsOneWidget);
        expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
        await tester.tap(find.text('Quote'));
        await tester.pumpAndSettle();
        expect(chosen, 2);
      },
    );

    testWidgets(
      'quote image choice defaults off and resets when menu reopens',
      (tester) async {
        var calls = 0;
        int? chosen = -1;
        await _pump(
          tester,
          PostCard(
            post: _post(
              images: [
                for (var i = 0; i < 2; i++)
                  PostImage(
                    cid: 'image-$i',
                    mime: 'image/jpeg',
                    size: 1,
                    alt: 'Photo $i',
                  ),
              ],
            ),
            onQuote: (index) {
              chosen = index;
              calls++;
            },
          ),
        );
        tester
            .widget<PageView>(find.byType(PageView))
            .controller!
            .jumpToPage(1);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byIcon(CraftskyIconsBold.repost));
        await tester.tap(find.byIcon(CraftskyIconsBold.repost));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(calls, 0);
        await tester.tap(find.byIcon(CraftskyIconsBold.repost));
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
        await tester.tap(find.text('Quote'));
        await tester.pumpAndSettle();
        expect(calls, 1);
        expect(chosen, isNull);
      },
    );

    testWidgets('single-image quote menu has no image toggle', (tester) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            images: [
              PostImage(
                cid: 'one',
                mime: 'image/jpeg',
                size: 1,
                alt: 'Only photo',
              ),
            ],
          ),
          onQuote: (_) {},
        ),
      );
      await tester.ensureVisible(find.byIcon(CraftskyIconsBold.repost));
      await tester.tap(find.byIcon(CraftskyIconsBold.repost));
      await tester.pumpAndSettle();
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('opens share menu with repost and quote choices', (
      tester,
    ) async {
      var reposts = 0;
      var quotes = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(),
          onRepost: () => reposts++,
          onQuote: (_) => quotes++,
        ),
      );

      await tester.tap(find.byIcon(CraftskyIconsBold.repost));
      await tester.pumpAndSettle();

      expect(find.text('Repost'), findsOneWidget);
      expect(find.text('Quote'), findsOneWidget);

      await tester.tap(find.text('Quote'));
      await tester.pumpAndSettle();

      expect(reposts, 0);
      expect(quotes, 1);
    });

    testWidgets('share count opens the same menu', (tester) async {
      await _pump(
        tester,
        PostCard(post: _post(repostCount: 2), onRepost: () {}, onQuote: (_) {}),
      );

      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();

      expect(find.text('Repost'), findsOneWidget);
      expect(find.text('Quote'), findsOneWidget);
    });

    testWidgets('hides share action for reply posts', (tester) async {
      final root = PostRef(
        uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
        cid: 'bafyroot',
      );
      final parent = PostRef(
        uri: 'at://did:plc:alice/social.craftsky.feed.post/parent',
        cid: 'bafyparent',
      );

      await _pump(
        tester,
        PostCard(
          post: _post(
            reply: PostReply(root: root, parent: parent),
          ),
          onRepost: () {},
          onQuote: (_) {},
        ),
      );

      expect(find.byIcon(CraftskyIconsBold.repost), findsNothing);
    });

    testWidgets(
      'UT-006 liked response puts localized View likes first in its own '
      'non-destructive menu group',
      (tester) async {
        var views = 0;
        final root = PostRef(
          uri: 'at://did:plc:root/social.craftsky.feed.post/root',
          cid: 'bafyroot',
        );
        await _pump(
          tester,
          PostCard(
            post: _post(
              likeCount: 2,
              reply: PostReply(root: root, parent: root),
            ),
            onViewLikes: () => views++,
            onDelete: () {},
          ),
        );

        final menu = tester.widget<CraftskyContextMenuButton>(
          find.byType(CraftskyContextMenuButton),
        );
        expect(menu.groups, hasLength(3));
        expect(menu.groups.first.items, hasLength(1));
        expect(menu.groups.first.items.single.text, 'View likes');
        expect(
          menu.groups.first.items.single.style,
          CraftskyContextMenuItemStyle.normal,
        );
        expect(menu.groups.last.items.single.text, 'Delete post');
        final labels = menu.groups
            .expand((group) => group.items)
            .map((item) => item.text);
        expect(labels, isNot(contains('View reposts')));
        expect(labels, isNot(contains('View quotes')));
        expect(find.byType(PostInteractionSummary), findsNothing);

        await menu.groups.first.items.single.onPressed!();
        expect(views, 1);
      },
    );

    for (final variant in [
      (name: 'zero-like response', likeCount: 0, isReply: true, callback: true),
      (
        name: 'response without callback',
        likeCount: 2,
        isReply: true,
        callback: false,
      ),
      (name: 'root post', likeCount: 2, isReply: false, callback: true),
    ]) {
      testWidgets('UT-006 omits View likes for ${variant.name}', (
        tester,
      ) async {
        final root = PostRef(
          uri: 'at://did:plc:root/social.craftsky.feed.post/root',
          cid: 'bafyroot',
        );
        await _pump(
          tester,
          PostCard(
            post: _post(
              likeCount: variant.likeCount,
              reply: variant.isReply
                  ? PostReply(root: root, parent: root)
                  : null,
            ),
            onViewLikes: variant.callback ? () {} : null,
          ),
        );

        final menu = tester.widget<CraftskyContextMenuButton>(
          find.byType(CraftskyContextMenuButton),
        );
        expect(
          menu.groups.expand((group) => group.items).map((item) => item.text),
          isNot(contains('View likes')),
        );
        expect(find.byType(PostInteractionSummary), findsNothing);
      });
    }

    testWidgets(
      'REG-001 list navigation never replaces like or combined share actions',
      (tester) async {
        var replies = 0;
        var likes = 0;
        var reposts = 0;
        var quotes = 0;
        var listViews = 0;
        await _pump(
          tester,
          PostCard(
            post: _post(repostCount: 2, quoteCount: 3),
            onReply: () => replies++,
            onLike: () => likes++,
            onViewLikes: () => listViews++,
            onRepost: () => reposts++,
            onQuote: (_) => quotes++,
          ),
        );

        expect(find.text('5'), findsOneWidget);
        await tester.tap(find.byIcon(CraftskyIconsBold.like));
        await tester.tap(find.byIcon(CraftskyIconsBold.comment));
        await tester.tap(find.byIcon(CraftskyIconsBold.repost));
        await tester.pumpAndSettle();
        expect(find.text('Repost'), findsOneWidget);
        expect(find.text('Quote'), findsOneWidget);
        await tester.tap(find.text('Repost'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(CraftskyIconsBold.repost));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Quote'));

        expect(replies, 1);
        expect(likes, 1);
        expect(reposts, 1);
        expect(quotes, 1);
        expect(listViews, 0);
      },
    );

    testWidgets('invokes card tap from body', (tester) async {
      var taps = 0;
      await _pump(tester, PostCard(post: _post(), onTap: () => taps++));

      await tester.tap(find.text('Cast on for the Hitchhiker shawl tonight.'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(taps, 1);
    });

    testWidgets('makes the full unused card surface tappable with InkWell', (
      tester,
    ) async {
      var taps = 0;
      await _pump(tester, PostCard(post: _post(), onTap: () => taps++));

      final tapTarget = find.byKey(const Key('post-card-tap-target'));
      final inkWell = tester.widget<InkWell>(tapTarget);
      final rect = tester.getRect(tapTarget);

      expect(inkWell.onTap, isNotNull);
      await tester.tapAt(Offset(rect.left + 4, rect.center.dy));
      await tester.pumpAndSettle();

      expect(taps, 1);
    });

    testWidgets('keeps the full flat card surface tappable', (tester) async {
      var taps = 0;
      await _pump(
        tester,
        PostCard(post: _post(), style: PostCardStyle.flat, onTap: () => taps++),
      );

      final tapTarget = find.byKey(const Key('post-card-tap-target'));
      final rect = tester.getRect(tapTarget);
      await tester.tapAt(Offset(rect.left + 4, rect.center.dy));
      await tester.pumpAndSettle();

      expect(taps, 1);
    });

    testWidgets('disables the card InkWell when navigation is unavailable', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post()));

      final inkWell = tester.widget<InkWell>(
        find.byKey(const Key('post-card-tap-target')),
      );

      expect(inkWell.onTap, isNull);
    });

    testWidgets('shows long post bodies in full by default', (tester) async {
      final text = '${List.filled(300, 'a').join()}z';

      await _pump(tester, PostCard(post: _post(text: text)));

      expect(find.text(text), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Show more')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Show less')), findsNothing);

      final exactlyAtCutoff = List.filled(300, 'a').join();
      await _pump(
        tester,
        PostCard(post: _post(text: exactlyAtCutoff), collapseBody: true),
      );
      expect(find.text(exactlyAtCutoff), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Show more')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Show less')), findsNothing);
    });

    testWidgets('collapses after 300 graphemes and expands only the body', (
      tester,
    ) async {
      final prefix = '${List.filled(299, 'a').join()}👨‍👩‍👧‍👦';
      final text = '${prefix}z';
      var taps = 0;
      var likes = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(text: text),
          collapseBody: true,
          onTap: () => taps++,
          onLike: () => likes++,
        ),
      );

      final collapsed = tester.widget<RichText>(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().startsWith(prefix),
        ),
      );
      expect(collapsed.text.toPlainText(), startsWith('$prefix… '));

      await tester.tap(find.text('Show more'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.bySemanticsLabel(RegExp('Show more')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Show less')), findsOneWidget);

      await tester.ensureVisible(find.text('Show less'));
      await tester.tap(find.text('Show less'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.bySemanticsLabel(RegExp('Show more')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Show less')), findsNothing);
      expect(taps, 0);
      expect(likes, 0);
    });

    for (final (leading, trailing) in [
      (700.0, 2000.0),
      (700.0, 0.0),
      (0.0, 2000.0),
    ]) {
      testWidgets(
        'Show less preserves its anchor '
        'with $leading before and $trailing after',
        (tester) async {
          tester.view.physicalSize = const Size(390, 700);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final text = List.generate(
            120,
            (index) => 'Line $index: knitting a colourful scarf.',
          ).join('\n');
          await _pump(
            tester,
            ListView.builder(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(0),
              itemCount: 3,
              itemBuilder: (context, index) => switch (index) {
                0 => SizedBox(height: leading),
                1 => PostCard(post: _post(text: text), collapseBody: true),
                _ => SizedBox(height: trailing),
              },
            ),
          );
          await tester.pumpAndSettle();
          controller.jumpTo(leading);
          await tester.pumpAndSettle();
          expect(find.text('Show more').hitTestable(), findsOneWidget);
          final beforeExpansion = controller.offset;
          await tester.tap(find.text('Show more'));
          await tester.pump(const Duration(milliseconds: 350));
          await tester.pumpAndSettle();
          expect(controller.offset, beforeExpansion);
          await Scrollable.ensureVisible(
            tester.element(find.text('Show less')),
            alignment: leading == 0 ? 1 : 0,
          );
          await tester.pumpAndSettle();
          final expandedOffset = controller.offset;
          final anchorY = tester.getBottomLeft(find.text('Show less')).dy;
          await tester.tap(find.text('Show less'));
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.text('Show more').hitTestable(), findsOneWidget);
          if (leading > 0) {
            expect(
              tester.getBottomLeft(find.text('Show more')).dy,
              closeTo(anchorY, 1),
            );
          }
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Show more').hitTestable(), findsOneWidget);
          expect(controller.offset, lessThan(expandedOffset));
          if (leading == 0) {
            expect(controller.offset, 0);
          } else {
            expect(
              tester.getBottomLeft(find.text('Show more')).dy,
              closeTo(anchorY, 1),
            );
          }
        },
      );
    }

    testWidgets('keeps facets before the collapsed cutoff active', (
      tester,
    ) async {
      final text = 'https://example.com ${List.filled(300, 'a').join()}';
      await _pump(
        tester,
        PostCard(
          post: _post(
            text: text,
            facets: [
              {
                'index': {'byteStart': 0, 'byteEnd': 19},
                'features': [
                  {
                    r'$type': 'app.bsky.richtext.facet#link',
                    'uri': 'https://example.com',
                  },
                ],
              },
            ],
          ),
          collapseBody: true,
        ),
      );

      final richText = tester.widget<RichText>(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().startsWith('example.com'),
        ),
      );
      final facetSpan = _leafTextSpans(
        richText.text as TextSpan,
      ).singleWhere((span) => span.text == 'example.com');
      expect(facetSpan.recognizer, isNotNull);
      expect(find.bySemanticsLabel(RegExp('Show more')), findsOneWidget);
    });

    testWidgets('does not expose a partial facet at the collapsed cutoff', (
      tester,
    ) async {
      final prefix = List.filled(295, 'a').join();
      final text = '${prefix}https://example.com trailing';
      await _pump(
        tester,
        PostCard(
          post: _post(
            text: text,
            facets: [
              {
                'index': {'byteStart': 295, 'byteEnd': 314},
                'features': [
                  {
                    r'$type': 'app.bsky.richtext.facet#link',
                    'uri': 'https://example.com',
                  },
                ],
              },
            ],
          ),
          collapseBody: true,
        ),
      );

      final collapsed = tester.widget<RichText>(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().startsWith(prefix),
        ),
      );
      expect(collapsed.text.toPlainText(), startsWith('$prefix…'));
      expect(collapsed.text.toPlainText(), isNot(contains('https')));

      await tester.tap(find.text('Show more'));
      await tester.pump();
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().startsWith(prefix) &&
              widget.text.toPlainText().contains('example.com trailing'),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Show more')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Show less')), findsOneWidget);
    });

    testWidgets('resets body expansion when post identity changes', (
      tester,
    ) async {
      final firstText = '${List.filled(300, 'a').join()}1';
      final secondText = '${List.filled(300, 'b').join()}2';
      await _pump(
        tester,
        PostCard(post: _post(text: firstText), collapseBody: true),
      );
      await tester.tap(find.text('Show more'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.bySemanticsLabel(RegExp('Show more')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Show less')), findsOneWidget);

      await _pump(
        tester,
        PostCard(
          post: _post(
            uri: 'at://did:plc:alice/social.craftsky.feed.post/different',
            text: secondText,
          ),
          collapseBody: true,
        ),
      );

      expect(find.bySemanticsLabel(RegExp('Show more')), findsOneWidget);
      final richText = tester.widget<RichText>(
        find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().startsWith(
                List.filled(300, 'b').join(),
              ),
        ),
      );
      expect(
        richText.text.toPlainText(),
        startsWith('${List.filled(300, 'b').join()}… '),
      );
    });

    testWidgets('double tapping likes without a spinner or navigation', (
      tester,
    ) async {
      final request = Completer<void>();
      var likes = 0;
      var taps = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(),
          onTap: () => taps++,
          onLike: () async {
            likes++;
            await request.future;
          },
        ),
      );
      await _doubleTap(
        tester,
        find.text('Cast on for the Hitchhiker shawl tonight.'),
      );
      await tester.pump();
      expect(find.byType(StitchProgressIndicator), findsNothing);
      expect(likes, 1);
      expect(taps, 0);
      expect(find.byKey(const Key('post-like-reaction')), findsOneWidget);
      request.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('double tapping an already-liked card is a no-op', (
      tester,
    ) async {
      var likes = 0;
      var taps = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(viewerHasLiked: true),
          onTap: () => taps++,
          onLike: () => likes++,
        ),
      );

      await _doubleTap(
        tester,
        find.text('Cast on for the Hitchhiker shawl tonight.'),
      );
      await tester.pumpAndSettle();

      expect(likes, 0);
      expect(taps, 0);
      expect(find.byKey(const Key('post-like-reaction')), findsNothing);
    });

    testWidgets('reply tap does not invoke card tap', (tester) async {
      var replies = 0;
      var taps = 0;
      await _pump(
        tester,
        PostCard(post: _post(), onTap: () => taps++, onReply: () => replies++),
      );

      await tester.tap(find.byIcon(CraftskyIconsBold.comment));

      await tester.pump();
      expect(replies, 1);
      expect(taps, 0);
      expect(find.byType(StitchProgressIndicator), findsNothing);
    });

    testWidgets('falls back to handle when display name is absent', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post()));

      expect(find.text('alice.craftsky.social'), findsOneWidget);
    });

    testWidgets('opens empty menu when delete callback is absent', (
      tester,
    ) async {
      await _pump(tester, PostCard(post: _post()));

      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();

      expect(find.text('Delete post'), findsNothing);
    });

    testWidgets('shows delete action when callback is supplied', (
      tester,
    ) async {
      var tapped = false;
      await _pump(
        tester,
        PostCard(post: _post(), onDelete: () => tapped = true),
      );

      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete post'));
      expect(tapped, isTrue);
    });

    testWidgets('shows report action only when callback is supplied', (
      tester,
    ) async {
      var reports = 0;
      await _pump(tester, PostCard(post: _post(), onReport: () => reports++));

      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report post'));

      expect(reports, 1);

      await _pump(tester, PostCard(post: _post()));
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();

      expect(find.text('Report post'), findsNothing);
    });

    testWidgets('top-level card disappears as soon as mute starts', (
      tester,
    ) async {
      final completer = Completer<ProfileRelationship>();
      final account = AccountKey('did:plc:test');
      final repo = FakeProfileRepository(onMute: (_) => completer.future);
      await _pump(
        tester,
        PostCard(post: _post(), hideWhenAuthorProtected: true),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          accountRelationshipRepositoryProvider(
            account,
          ).overrideWith((ref) async => repo),
        ],
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mute account'));
      await tester.pump();

      expect(
        find.text('Cast on for the Hitchhiker shawl tonight.'),
        findsNothing,
      );
      completer.complete(const ProfileRelationship(muted: true));
      await tester.pumpAndSettle();
    });

    testWidgets('IT-009 repost row disappears when reposter mute starts', (
      tester,
    ) async {
      final completer = Completer<ProfileRelationship>();
      final account = AccountKey('did:plc:test');
      final repo = FakeProfileRepository(onMute: (_) => completer.future);
      final reason = RepostReason(
        type: RepostReasonType.repost,
        by: PostAuthor(
          did: 'did:plc:bob',
          handle: 'bob.craftsky.social',
          muted: false,
          blocking: false,
          blockedBy: false,
        ),
        uri: 'at://did:plc:bob/social.craftsky.feed.repost/r1',
        createdAt: DateTime(2026, 7, 19),
        indexedAt: DateTime(2026, 7, 19),
      );
      await _pump(
        tester,
        PostCard(
          post: _post(),
          repostReason: reason,
          hideWhenAuthorProtected: true,
        ),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          accountRelationshipRepositoryProvider(
            account,
          ).overrideWith((ref) async => repo),
        ],
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(PostCard)),
      );
      unawaited(
        container
            .read(
              profileRelationshipProvider(
                account,
                Did.parse('did:plc:bob'),
              ).notifier,
            )
            .mutate(ProfileRelationshipAction.mute),
      );
      await tester.pump();

      expect(
        find.text('Cast on for the Hitchhiker shawl tonight.'),
        findsNothing,
      );
      completer.complete(const ProfileRelationship(muted: true));
      await tester.pumpAndSettle();
    });

    testWidgets('AT-003 fresh muted post shows annotation and Unmute action', (
      tester,
    ) async {
      final account = AccountKey('did:plc:test');
      await _pump(
        tester,
        PostCard(
          post: _post(
            authorMuted: true,
            authorBlocking: false,
            authorBlockedBy: false,
          ),
        ),
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          accountRelationshipRepositoryProvider(
            account,
          ).overrideWith((ref) async => FakeProfileRepository()),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.text('Muted account'), findsOneWidget);
      expect(
        find.text('Cast on for the Hitchhiker shawl tonight.'),
        findsOneWidget,
      );

      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();

      expect(find.text('Unmute account'), findsOneWidget);
      expect(find.text('Mute account'), findsNothing);
    });

    testWidgets('renders generic warning copy without raw reason text', (
      tester,
    ) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            moderation: const ModerationMetadata(warningKind: 'author'),
          ),
        ),
      );

      expect(
        find.text('This author may not follow CraftSky community guidelines.'),
        findsOneWidget,
      );
      expect(find.textContaining('raw unsafe reason fixture'), findsNothing);
    });

    testWidgets('uses custom delete label when supplied', (tester) async {
      await _pump(
        tester,
        PostCard(post: _post(), deleteLabel: 'Delete comment', onDelete: () {}),
      );

      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();

      expect(find.text('Delete comment'), findsOneWidget);
      expect(find.text('Delete post'), findsNothing);
    });

    testWidgets('renders regular-post text above its image', (tester) async {
      await _pump(
        tester,
        PostCard(
          post: _post(
            images: [
              PostImage(
                cid: 'bafkimage1',
                mime: 'image/jpeg',
                size: 10,
                alt: 'Blue shawl drying flat',
              ),
            ],
          ),
        ),
      );

      expect(
        tester
            .getCenter(find.text('Cast on for the Hitchhiker shawl tonight.'))
            .dy,
        lessThan(
          tester.getCenter(find.byKey(const Key('post-image-carousel'))).dy,
        ),
      );
    });

    testWidgets(
      'tapping image opens the gallery without invoking card routing',
      (tester) async {
        var cardTaps = 0;
        await _pump(
          tester,
          PostCard(
            post: _post(
              images: [
                PostImage(
                  cid: 'bafkimage1',
                  mime: 'image/jpeg',
                  size: 10,
                  alt: 'Image one',
                  thumb: 'https://cdn.example.com/thumb1.jpg',
                  fullsize: 'https://cdn.example.com/full1.jpg',
                ),
                PostImage(
                  cid: 'bafkimage2',
                  mime: 'image/png',
                  size: 11,
                  alt: 'Image two',
                  thumb: 'https://cdn.example.com/thumb2.jpg',
                  fullsize: 'https://cdn.example.com/full2.jpg',
                ),
              ],
            ),
            onTap: () => cardTaps++,
          ),
        );

        await tester.tap(find.byKey(const Key('post-image-carousel')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 250));

        expect(find.byType(PostImageGallery), findsOneWidget);
        expect(cardTaps, 0);
      },
    );

    testWidgets('list image tap navigates without opening gallery', (
      tester,
    ) async {
      var cardTaps = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(
            images: [
              PostImage(
                cid: 'bafkimage1',
                mime: 'image/jpeg',
                size: 10,
                alt: 'Image one',
              ),
            ],
          ),
          imageInteractionMode: PostCardImageInteractionMode.navigate,
          onTap: () => cardTaps++,
        ),
      );

      await tester.tap(find.byKey(const Key('post-image-carousel')));
      await tester.pump(const Duration(milliseconds: 350));

      expect(cardTaps, 1);
      expect(find.byType(PostImageGallery), findsNothing);
    });

    testWidgets('double tapping list image likes once without navigating', (
      tester,
    ) async {
      var likes = 0;
      var cardTaps = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(
            images: [
              PostImage(
                cid: 'bafkimage1',
                mime: 'image/jpeg',
                size: 10,
                alt: 'Image one',
              ),
            ],
          ),
          imageInteractionMode: PostCardImageInteractionMode.navigate,
          onTap: () => cardTaps++,
          onLike: () => likes++,
        ),
      );

      await _doubleTap(tester, find.byKey(const Key('post-image-carousel')));
      await tester.pumpAndSettle();

      expect(likes, 1);
      expect(cardTaps, 0);
      expect(find.byType(PostImageGallery), findsNothing);
    });

    testWidgets('double tapping an already-liked image is a no-op', (
      tester,
    ) async {
      var likes = 0;
      var cardTaps = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(
            viewerHasLiked: true,
            images: [
              PostImage(
                cid: 'bafkimage1',
                mime: 'image/jpeg',
                size: 10,
                alt: 'Image one',
              ),
            ],
          ),
          imageInteractionMode: PostCardImageInteractionMode.navigate,
          onTap: () => cardTaps++,
          onLike: () => likes++,
        ),
      );

      await _doubleTap(tester, find.byKey(const Key('post-image-carousel')));

      expect(likes, 0);
      expect(cardTaps, 0);
    });

    testWidgets('image-card action taps do not open gallery', (tester) async {
      var replies = 0;
      await _pump(
        tester,
        PostCard(
          post: _post(
            images: [
              PostImage(
                cid: 'bafkimage1',
                mime: 'image/jpeg',
                size: 10,
                alt: 'Image one',
                thumb: 'https://cdn.example.com/thumb1.jpg',
                fullsize: 'https://cdn.example.com/full1.jpg',
              ),
            ],
          ),
          onReply: () => replies++,
        ),
      );

      await tester.tap(find.byIcon(CraftskyIconsBold.comment));
      await tester.pumpAndSettle();

      expect(replies, 1);
      expect(find.byType(PostImageGallery), findsNothing);
    });
  });
}

double _contrastRatio(Color first, Color second) {
  final lighter = first.computeLuminance() > second.computeLuminance()
      ? first
      : second;
  final darker = identical(lighter, first) ? second : first;
  return (lighter.computeLuminance() + 0.05) /
      (darker.computeLuminance() + 0.05);
}

final class _PostCardSavedRepository implements SavedPostRepository {
  int saveCalls = 0;
  int unsaveCalls = 0;
  Completer<void>? unsaveCompleter;

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) async {
    saveCalls++;
    return SavedPostState(
      savedAt: DateTime.utc(2026, 7, 21),
      folderId: folderId,
    );
  }

  @override
  Future<void> unsave(Post post) {
    unsaveCalls++;
    return unsaveCompleter?.future ?? Future<void>.value();
  }

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) => throw UnimplementedError();

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) =>
      throw UnimplementedError();

  @override
  Future<SavedPostFolder> createFolder(String name) =>
      throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(String folderId, {required bool deleteSaves}) =>
      throw UnimplementedError();
}

List<TextSpan> _leafTextSpans(TextSpan root) {
  final leaves = <TextSpan>[];

  void visit(TextSpan span) {
    final children = span.children;
    if (children == null || children.isEmpty) {
      leaves.add(span);
      return;
    }
    for (final child in children) {
      if (child is TextSpan) visit(child);
    }
  }

  visit(root);
  return leaves;
}

Map<String, dynamic> _facet(
  int byteStart,
  int byteEnd,
  Map<String, dynamic> feature,
) {
  return {
    'index': {'byteStart': byteStart, 'byteEnd': byteEnd},
    'features': [feature],
  };
}
