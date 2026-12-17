import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/pending_account_deletion.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/account_activation_coordinator.dart';
import 'package:craftsky_app/auth/providers/account_boundary_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/feed/models/interaction_write_response.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/providers/timeline_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_like_post_provider.dart';
import 'package:craftsky_app/feed/providers/user_posts_provider.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../feed/fakes/fake_post_repository.dart';

final class _RegistryStorage implements SessionRegistryStorage {
  new(this.value);

  SessionRegistry value;

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

Post _post(String rkey) => PostMapper.fromMap({
  'uri': 'at://did:plc:author/social.craftsky.feed.post/$rkey',
  'cid': 'bafy_$rkey',
  'rkey': rkey,
  'text': 'post $rkey',
  'tags': <String>[],
  'likeCount': 0,
  'repostCount': 0,
  'replyCount': 0,
  'viewerHasLiked': false,
  'viewerHasReposted': false,
  'viewerHasSaved': false,
  'sponsored': false,
  'createdAt': '2026-05-04T18:23:45.000Z',
  'indexedAt': '2026-05-04T18:23:47.000Z',
  'author': {'did': 'did:plc:author', 'handle': 'author.test'},
});

TimelinePage _timelinePage(Post post, {String? cursor}) => TimelinePage(
  items: [TimelineItem(itemKey: 'post:${post.uri}', post: post)],
  cursor: cursor,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  setUpAll(initializeMappers);

  test(
    'authoritative active removal invalidates state and resets fallback Home',
    () async {
      var registry = SessionRegistry.empty()
          .upsertAndActivate(
            token: 'token-alice',
            did: 'did:plc:alice',
            handle: 'alice.test',
          )
          .upsertAndActivate(
            token: 'token-bob',
            did: 'did:plc:bob',
            handle: 'bob.test',
          );
      final aliceLease = registry.leaseFor(AccountKey('did:plc:alice'))!;
      final effects = <String>[];
      final coordinator = AccountSessionInvalidationCoordinator(
        readRegistry: () async => registry,
        clearSessionState: (lease) async => effects.add('clear-private'),
        invalidateLease: (lease) async {
          if (registry.leaseFor(lease.account) == lease) {
            registry = registry.remove(lease.account.did.value);
          }
        },
        invalidateAccountState: () async => effects.add('invalidate-account'),
        resetHome: () async => effects.add('home'),
      );

      await coordinator.invalidate(registry.activeLease!.session);

      expect(registry.activeDid?.value, aliceLease.account.did);
      expect(effects, [
        'invalidate-account',
        'clear-private',
        'home',
      ]);
    },
  );

  test(
    'inactive and stale removals do not disturb the active UI boundary',
    () async {
      var registry = SessionRegistry.empty()
          .upsertAndActivate(
            token: 'token-alice',
            did: 'did:plc:alice',
            handle: 'alice.test',
          )
          .upsertAndActivate(
            token: 'token-bob',
            did: 'did:plc:bob',
            handle: 'bob.test',
          );
      final aliceLease = registry.leaseFor(AccountKey('did:plc:alice'))!;
      final effects = <String>[];
      final coordinator = AccountSessionInvalidationCoordinator(
        readRegistry: () async => registry,
        clearSessionState: (lease) async => effects.add('clear-private'),
        invalidateLease: (lease) async {
          if (registry.leaseFor(lease.account) == lease) {
            registry = registry.remove(lease.account.did.value);
          }
        },
        invalidateAccountState: () async => effects.add('invalidate-account'),
        resetHome: () async => effects.add('home'),
      );

      await coordinator.invalidate(aliceLease);
      await coordinator.invalidate(
        AccountSessionLease(
          account: AccountKey('did:plc:bob'),
          sessionGeneration: 999,
        ),
      );

      expect(registry.activeDid?.value, 'did:plc:bob');
      expect(effects, ['clear-private']);
    },
  );

  test(
    'REG-018 pending deletion protects only its exact recovery lease from '
    'ordinary invalidation',
    () async {
      var registry = SessionRegistry.empty().upsertAndActivate(
        token: 'token-alice',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final protected = registry.activeLease!.session;
      final effects = <String>[];
      final coordinator = AccountSessionInvalidationCoordinator(
        readRegistry: () async => registry,
        protectRecoveryLease: (lease) => lease == protected,
        clearSessionState: (_) async => effects.add('clear-private'),
        invalidateLease: (lease) async {
          registry = registry.remove(lease.account.did.value);
        },
        invalidateAccountState: () async => effects.add('invalidate-account'),
        resetHome: () async => effects.add('home'),
      );

      await coordinator.invalidate(protected);

      expect(registry.leaseFor(protected.account), protected);
      expect(effects, isEmpty);
    },
  );

  test(
    'REG-018 production invalidator retains the durably pending recovery lease',
    () async {
      var initial = SessionRegistry.empty().upsertAndActivate(
        token: 'token-alice',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final pending = PendingAccountDeletion.capture(
        jobId: '10000000-0000-4000-8000-000000000001',
        lease: initial.activeLease!,
        confirmationDid: 'did:plc:alice',
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
      );
      initial = initial.stageAccountDeletion(pending);
      final storage = _RegistryStorage(initial);
      final container = ProviderContainer.test(
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(storage),
        ],
      );
      await container.read(sessionRegistryProvider.future);

      await container.read(accountSessionInvalidatorProvider)(
        pending.lease.session,
      );

      expect(
        storage.value.leaseFor(pending.lease.session.account),
        pending.lease.session,
      );
      expect(storage.value.pendingAccountDeletion?.jobId, pending.jobId);
    },
  );

  test('REG-018 account switching removes recovery-lease protection', () async {
    var initial = SessionRegistry.empty().upsertAndActivate(
      token: 'token-alice',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final pending = PendingAccountDeletion.capture(
      jobId: '10000000-0000-4000-8000-000000000001',
      lease: initial.activeLease!,
      confirmationDid: 'did:plc:alice',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 1)),
    );
    initial = initial
        .stageAccountDeletion(pending)
        .upsertAndActivate(
          token: 'token-bob',
          did: 'did:plc:bob',
          handle: 'bob.test',
        );
    final storage = _RegistryStorage(initial);
    final container = ProviderContainer.test(
      overrides: [
        secureSessionRegistryStorageProvider.overrideWithValue(storage),
      ],
    );
    await container.read(sessionRegistryProvider.future);

    await container.read(accountSessionInvalidatorProvider)(
      pending.lease.session,
    );

    expect(storage.value.leaseFor(pending.lease.session.account), isNull);
    expect(storage.value.activeDid?.value, 'did:plc:bob');
    expect(storage.value.pendingAccountDeletion, isNull);
  });

  test(
    'UT-004 IT-003 late A reads errors and rollback cannot publish as B',
    () async {
      final postA = _post('account-a');
      final postALate = _post('account-a-late');
      final postB = _post('account-b');
      final lateTimeline = Completer<TimelinePage>();
      final lateUserPosts = Completer<PostPage>();
      final lateLike = Completer<InteractionWriteResponse>();
      var firstTimeline = true;
      var firstUserPosts = true;
      final repository = FakePostRepository(
        onListTimeline: ({cursor, limit}) {
          if (cursor != null) return lateTimeline.future;
          if (firstTimeline) {
            firstTimeline = false;
            return Future.syncValue(_timelinePage(postA, cursor: 'a-next'));
          }
          return Future.syncValue(_timelinePage(postB));
        },
        onListByAuthor: (id, {cursor, limit}) {
          if (firstUserPosts) {
            firstUserPosts = false;
            return lateUserPosts.future;
          }
          return Future.syncValue(PostPage(items: [postB]));
        },
        onLike: (did, rkey) => lateLike.future,
      );
      final initial = SessionRegistry.empty()
          .upsertAndActivate(
            token: 'token-b',
            did: 'did:plc:bob',
            handle: 'bob.test',
          )
          .upsertAndActivate(
            token: 'token-a',
            did: 'did:plc:alice',
            handle: 'alice.test',
          );
      final container = ProviderContainer.test(
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(initial),
          ),
          postRepositoryProvider.overrideWithValue(repository),
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: [],
            ),
          ),
        ],
      );
      await container.read(sessionRegistryProvider.future);
      final timelineSubscription = container.listen(
        timelineProvider,
        (_, _) {},
        fireImmediately: true,
      );
      final userPostsSubscription = container.listen(
        userPostsProvider(Did.parse('did:plc:author')),
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(timelineSubscription.close);
      addTearDown(userPostsSubscription.close);

      await container.read(timelineProvider.future);
      final lateLoadMore = container.read(timelineProvider.notifier).loadMore();
      final lateRollback = container
          .read(toggleLikePostProvider.notifier)
          .toggle(post: postA);
      await Future<void>.delayed(Duration.zero);
      expect(
        container
            .read(timelineProvider)
            .requireValue
            .items
            .single
            .post
            .viewerHasLiked,
        isFalse,
      );

      final target = container
          .read(sessionRegistryProvider)
          .requireValue
          .leaseFor(AccountKey('did:plc:bob'))!;
      final coordinator = AccountActivationCoordinator(
        readRegistry: () =>
            container.read(sessionRegistryProvider).requireValue,
        commitActivation: container
            .read(sessionRegistryProvider.notifier)
            .activate,
        invalidateAccountState: container.read(accountStateInvalidatorProvider),
        resetToHome: () async {},
      );
      await coordinator.activate(target);
      for (var index = 0; index < 5; index++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(
        container
            .read(timelineProvider)
            .requireValue
            .items
            .map((item) => item.post.rkey),
        ['account-b'],
      );
      expect(
        container
            .read(userPostsProvider(Did.parse('did:plc:author')))
            .requireValue
            .items
            .map((post) => post.rkey),
        ['account-b'],
      );

      lateTimeline.complete(_timelinePage(postALate));
      lateUserPosts.completeError(StateError('late A read failed'));
      lateLike.completeError(StateError('late A like failed'));
      await Future.wait([lateLoadMore, lateRollback]);
      for (var index = 0; index < 5; index++) {
        await Future<void>.delayed(Duration.zero);
      }

      expect(
        container
            .read(timelineProvider)
            .requireValue
            .items
            .map((item) => item.post.rkey),
        ['account-b'],
      );
      expect(
        container
            .read(userPostsProvider(Did.parse('did:plc:author')))
            .requireValue
            .items
            .map((post) => post.rkey),
        ['account-b'],
      );
      expect(container.read(toggleLikePostProvider).hasError, isFalse);
      expect(
        container.read(sessionRegistryProvider).requireValue.activeDid?.value,
        'did:plc:bob',
      );
    },
  );
}
