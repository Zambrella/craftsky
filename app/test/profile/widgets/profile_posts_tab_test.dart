import 'dart:async';

import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/feed/models/interaction_write_response.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/widgets/external_card.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_posts_tab.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/pages/subscription_page.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_page_model_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/auth_session_fakes.dart';
import '../../fakes/recording_messenger.dart';
import '../../feed/fakes/fake_post_repository.dart';
import '../../test_support/member_browsing_context.dart';
import 'profile_tab_test_harness.dart';

final class _ProfilePinRegistryStorage implements SessionRegistryStorage {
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

Post _post(String rkey, {PostExternal? external}) {
  return Post(
    uri: 'at://did:plc:alice/social.craftsky.feed.post/$rkey',
    cid: 'bafy_$rkey',
    rkey: rkey,
    text: 'post $rkey',
    tags: const [],
    likeCount: 0,
    repostCount: 0,
    replyCount: 0,
    viewerHasLiked: false,
    viewerHasReposted: false,
    viewerHasSaved: false,
    sponsored: false,
    external: external,
    createdAt: DateTime.now().subtract(const Duration(minutes: 3)),
    indexedAt: DateTime.now().subtract(const Duration(minutes: 2)),
    author: PostAuthor(
      did: 'did:plc:alice',
      handle: 'alice.craftsky.social',
      displayName: 'Alice',
    ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required FakePostRepository repo,
  required bool isOwnProfile,
  RecordingMessenger? messenger,
  List<dynamic> overrides = const [],
  SubscriptionTier tier = SubscriptionTier.plus,
  bool memberFixture = true,
}) {
  return pumpProfileTab(
    tester,
    sliver: ProfilePostsTab(
      did: Did.parse('did:plc:alice'),
      isOwnProfile: isOwnProfile,
    ),
    repository: repo,
    memberFixture: memberFixture,
    messenger: messenger,
    overrides: [
      subscriptionAccessProvider.overrideWith(
        (ref, lease) async => SubscriptionAccess(
          did: lease.account.did,
          effectiveTier: tier,
          givesAccess: tier != SubscriptionTier.free,
          assignedTier: tier == SubscriptionTier.free ? null : tier,
        ),
      ),
      ...overrides,
    ],
  );
}

void main() {
  group('ProfilePostsTab', () {
    testWidgets('shows post skeletons during the initial load', (tester) async {
      final pending = Completer<PostPage>();
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) => pending.future,
      );

      await _pump(tester, repo: repo, isOwnProfile: false);
      await tester.pump();

      expect(find.byType(CraftskySkeletonSliverList), findsOneWidget);
      expect(find.byType(PostCardSkeleton), findsWidgets);
    });

    testWidgets('IT-014 renders a full external card on profile posts', (
      tester,
    ) async {
      Uri? launched;
      final post = _post(
        'external',
        external: const PostExternal(
          uri: 'https://example.com/profile-pattern?token=final#section',
          title: 'Profile pattern',
          description: 'Profile description',
        ),
      );
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => PostPage(items: [post]),
      );

      await _pump(
        tester,
        repo: repo,
        isOwnProfile: false,
        overrides: [
          externalCardLauncherProvider.overrideWithValue((uri) async {
            launched = uri;
            return true;
          }),
        ],
      );
      await tester.pumpAndSettle();

      expect(find.byType(ExternalCard), findsOneWidget);
      expect(find.text('Profile pattern'), findsOneWidget);
      expect(find.text('Profile description'), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(ExternalCard));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open link'));
      await tester.pumpAndSettle();
      expect(
        launched.toString(),
        'https://example.com/profile-pattern?token=final#section',
      );
    });

    testWidgets('AT-001 pins an own standard post from the profile menu', (
      tester,
    ) async {
      final pinnedTargets = <String>[];
      final messenger = RecordingMessenger();
      final post = _post('standard');
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => PostPage(items: [post]),
        onProfilePins: () async => const ProfilePinState(),
        onPin: (did, rkey) async {
          pinnedTargets.add('$did/$rkey');
          return ProfilePinState(standardPostUri: post.uri.value);
        },
      );

      await _pump(
        tester,
        repo: repo,
        isOwnProfile: true,
        memberFixture: false,
        messenger: messenger,
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _ProfilePinRegistryStorage(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin post'));
      await tester.pumpAndSettle();

      expect(pinnedTargets, ['did:plc:alice/standard']);
      expect(messenger.calls, [('info', 'Post pinned', null)]);
    });

    testWidgets(
      'AT-007 Free profile pin menu opens the Plus prompt without pinning',
      (tester) async {
        var pinCalls = 0;
        final post = _post('standard');
        final repo = FakePostRepository(
          onListByAuthor: (_, {cursor, limit}) async => PostPage(items: [post]),
          onProfilePins: () async => const ProfilePinState(),
          onPin: (did, rkey) async {
            pinCalls++;
            return const ProfilePinState();
          },
        );
        await _pump(
          tester,
          repo: repo,
          isOwnProfile: true,
          memberFixture: false,
          tier: SubscriptionTier.free,
          overrides: [
            authSessionProvider.overrideWith(
              () => SignedInAuthSession(did: 'did:plc:alice'),
            ),
            secureSessionRegistryStorageProvider.overrideWithValue(
              _ProfilePinRegistryStorage(),
            ),
            subscriptionPageModelProvider.overrideWith(
              (ref) => Completer<SubscriptionPageModel>().future,
            ),
          ],
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(CraftskyIconsBold.more));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Pin post'));
        if (subscriptionsEnabled) {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          final page = tester.widget<SubscriptionPage>(
            find.byType(SubscriptionPage),
          );
          expect(page.featureTier, SubscriptionTier.plus);
        } else {
          await tester.pumpAndSettle();
          expect(
            find.text(
              "Pin post isn't available yet. "
              "We'll let you know when it launches.",
            ),
            findsOneWidget,
          );
        }
        expect(pinCalls, 0);
      },
    );

    testWidgets('UIP-001 uses the themed message for unpin confirmation', (
      tester,
    ) async {
      final messenger = RecordingMessenger();
      final post = _post('standard');
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => PostPage(items: [post]),
        onProfilePins: () async => ProfilePinState(
          standardPostUri: post.uri.value,
        ),
        onUnpin: (_, _) async => const ProfilePinState(),
      );

      await _pump(
        tester,
        repo: repo,
        isOwnProfile: true,
        memberFixture: false,
        messenger: messenger,
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _ProfilePinRegistryStorage(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Unpin post'));
      await tester.pumpAndSettle();

      expect(messenger.calls, [('info', 'Post unpinned', null)]);
    });

    testWidgets('UIP-001 uses the themed error message for pin failure', (
      tester,
    ) async {
      final messenger = RecordingMessenger();
      final post = _post('standard');
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => PostPage(items: [post]),
        onProfilePins: () async => const ProfilePinState(),
        onPin: (_, _) async => throw StateError('network failed'),
      );

      await _pump(
        tester,
        repo: repo,
        isOwnProfile: true,
        memberFixture: false,
        messenger: messenger,
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _ProfilePinRegistryStorage(),
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pin post'));
      await tester.pumpAndSettle();

      expect(
        messenger.calls,
        [('error', 'Couldn’t pin post. Try again.', null)],
      );
    });

    testWidgets('AT-005 annotates only page-one pinned metadata', (
      tester,
    ) async {
      final pinned = _post('pinned');
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => PostPage(
          items: [pinned, _post('ordinary')],
          pinnedPostUri: pinned.uri.value,
        ),
      );

      await _pump(tester, repo: repo, isOwnProfile: false);
      await tester.pumpAndSettle();

      expect(find.text('Pinned post'), findsOneWidget);
      expect(find.byIcon(CraftskyIcons.pin), findsOneWidget);
    });

    testWidgets('renders posts from userPostsProvider', (tester) async {
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async =>
            PostPage(items: [_post('a'), _post('b')]),
      );

      await _pump(tester, repo: repo, isOwnProfile: false);
      await tester.pumpAndSettle();

      expect(find.text('post a'), findsOneWidget);
      expect(find.text('post b'), findsOneWidget);
      expect(find.text('New post'), findsNothing);
    });

    testWidgets('does not show a top-level composer on own profile', (
      tester,
    ) async {
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => const PostPage(items: []),
      );

      await _pump(tester, repo: repo, isOwnProfile: true);
      await tester.pumpAndSettle();

      expect(find.text('New post'), findsNothing);
      expect(find.text('No posts yet.'), findsOneWidget);
    });

    testWidgets('scrolling near the end appends the next page', (tester) async {
      final calls = <ProfilePageRequest>[];
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async {
          calls.add((cursor: cursor, limit: limit));
          if (calls.length == 1) {
            return PostPage(
              items: [for (var i = 0; i < 10; i++) _post('a$i')],
              cursor: 'c1',
            );
          }
          expect(cursor, 'c1');
          return PostPage(items: [_post('b')]);
        },
      );

      await expectProfileTabInfiniteScroll(
        tester,
        sliver: ProfilePostsTab(
          did: Did.parse('did:plc:alice'),
          isOwnProfile: false,
        ),
        repository: repo,
        requests: calls,
        lastInitialItem: find.text('post a9'),
        appendedItem: find.text('post b'),
      );
      expect(find.text('Load more posts'), findsNothing);
    });

    testWidgets('wires like and repost actions', (
      tester,
    ) async {
      final calls = <String>[];
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async =>
            PostPage(items: [_post('a')]),
        onLike: (did, rkey) async {
          calls.add('like:$did/$rkey');
          final post = _post(rkey);
          return InteractionWriteResponse(
            uri: 'at://did:plc:viewer/social.craftsky.feed.like/like1',
            cid: 'bafy_like',
            rkey: 'like1',
            subject: PostRef(uri: post.uri, cid: post.cid),
            createdAt: DateTime.now(),
          );
        },
        onRepost: (did, rkey) async {
          calls.add('repost:$did/$rkey');
          final post = _post(rkey);
          return InteractionWriteResponse(
            uri: 'at://did:plc:viewer/social.craftsky.feed.repost/repost1',
            cid: 'bafy_repost',
            rkey: 'repost1',
            subject: PostRef(uri: post.uri, cid: post.cid),
            createdAt: DateTime.now(),
          );
        },
      );

      await _pump(tester, repo: repo, isOwnProfile: false);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.like));
      await tester.pump();
      await tester.tap(find.byIcon(CraftskyIconsBold.repost));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Repost'));
      await tester.pumpAndSettle();

      expect(calls, [
        'like:did:plc:alice/a',
        'repost:did:plc:alice/a',
      ]);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
    });

    testWidgets('comment button opens the thread comments without composing', (
      tester,
    ) async {
      GoRouterState? threadState;
      final root = _post('root');
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => PostPage(items: [root]),
      );
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: CustomScrollView(
                slivers: [
                  ProfilePostsTab(
                    did: Did.parse('did:plc:alice'),
                    isOwnProfile: false,
                  ),
                ],
              ),
            ),
          ),
          GoRoute(
            path: '/posts/:did/:rkey',
            builder: (context, state) {
              threadState = state;
              return const Scaffold(body: Text('Thread route'));
            },
          ),
        ],
      );

      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            postRepositoryProvider.overrideWithValue(repo),
          ],
          child: MessengerScope(
            messenger: RecordingMessenger(),
            child: MaterialApp.router(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(CraftskyIconsBold.comment));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      expect(find.text('Thread route'), findsOneWidget);
      expect(threadState?.pathParameters['did'], root.author.did);
      expect(threadState?.pathParameters['rkey'], root.rkey);
      expect(threadState?.uri.queryParameters['show-comments'], 'true');
      expect(threadState?.uri.queryParameters['focus'], isNull);
      expect(threadState?.extra, isNull);
    });

    testWidgets('delete confirmation removes a post', (tester) async {
      final messenger = RecordingMessenger();
      final deleted = <String>[];
      final repo = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async =>
            PostPage(items: [_post('a'), _post('b')]),
        onDelete: (_, rkey) async => deleted.add(rkey),
      );

      await _pump(tester, repo: repo, isOwnProfile: true, messenger: messenger);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(CraftskyIconsBold.more).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete post').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(deleted, ['a']);
      expect(find.text('post a'), findsNothing);
      expect(find.text('post b'), findsOneWidget);
      expect(messenger.calls.last.$2, 'Post deleted.');
    });
  });
}
