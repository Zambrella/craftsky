import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/auth/models/account_deletion.dart';
import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/pending_account_deletion.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/account_boundary_provider.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/router/router.dart' show goRouterProvider;
import 'package:craftsky_app/settings/providers/account_deletion_controller.dart';
import 'package:craftsky_app/settings/services/account_deletion_acceptance_coordinator.dart';
import 'package:craftsky_app/settings/services/account_product_data_cleaner.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:material_ui/material_ui.dart';

final class _DeletionRegistryStorage implements SessionRegistryStorage {
  new(this.value);

  SessionRegistry value;

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

void main() {
  testWidgets('restored failure only retires the matching mobile attempt', (
    tester,
  ) async {
    final storage = _DeletionRegistryStorage(
      SessionRegistry.empty().beginMobileAttempt('current'),
    );
    final browser = AuthBrowser();
    final container = ProviderContainer(
      overrides: [
        secureSessionRegistryStorageProvider.overrideWithValue(storage),
        authBrowserProvider.overrideWithValue(browser),
      ],
    );
    addTearDown(container.dispose);
    const channel = MethodChannel('social.craftsky/authentication');
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'supported' ? true : null,
      );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await container.read(authRouterReadyProvider)((_) async {
      fail('A sign-in failure cannot cancel deletion');
    });
    Future<void> failAttempt(String id) async {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('restoredOutcome', {
            'attempt': id,
            'purpose': 'signIn',
            'outcome': 'failed',
          }),
        ),
        (data) => const StandardMethodCodec().decodeEnvelope(data!),
      );
    }

    await failAttempt('older');
    expect(storage.value.mobileAttempt, 'current');
    expect(await browser.mode(AuthPurpose.signIn), 'native_session');
    await failAttempt('current');
    expect(storage.value.mobileAttempt, isNull);
    expect(await browser.mode(AuthPurpose.signIn), 'verified_link');
    expect(await browser.mode(AuthPurpose.registration), 'native_session');
  });

  testWidgets(
    'restored cancellation ignores stale jobs and survives offline retry',
    (tester) async {
      var initial = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      initial = initial.stageAccountDeletion(
        PendingAccountDeletion.capture(
          jobId: 'job',
          lease: initial.activeLease!,
          confirmationDid: 'did:plc:alice',
          expiresAt: DateTime.now().add(const Duration(minutes: 10)),
        ),
      );
      final storage = _DeletionRegistryStorage(initial);
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.invalid'));
      final calls = <String>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls.add('${options.method} ${options.path}');
            if (calls.length == 1) {
              handler.reject(DioException(requestOptions: options));
              return;
            }
            handler.resolve(
              Response<void>(requestOptions: options, statusCode: 204),
            );
          },
        ),
      );
      ProviderContainer create() => ProviderContainer(
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(storage),
          accountDioProvider.overrideWith((ref, account) async => dio),
        ],
      );
      final first = create();
      await first.read(sessionRegistryProvider.future);
      final controller = first.read(accountDeletionControllerProvider.notifier);
      const channel = MethodChannel('social.craftsky/authentication');
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'routerReady');
          return null;
        });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await first.read(authRouterReadyProvider)(controller.cancelPendingIntent);
      Future<void> restore(String id) async {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('restoredOutcome', {
              'attempt': id,
              'purpose': 'deletion',
              'outcome': 'cancelled',
            }),
          ),
          (data) => const StandardMethodCodec().decodeEnvelope(data!),
        );
      }

      await restore('superseded');
      expect(calls, isEmpty);
      expect(controller.canComplete('job'), isTrue);
      final cancellation = restore('job');
      await tester.pump(const Duration(seconds: 1));
      await cancellation;
      expect(controller.canComplete('job'), isFalse);
      first.dispose();
      storage.value = SessionRegistry.fromJson(storage.value.toJson());
      expect(storage.value.pendingAccountDeletion?.cancelling, isTrue);
      final second = create();

      await second.read(sessionRegistryProvider.future);
      second.read(deletionCancellationRecoveryProvider);
      await tester.pump(const Duration(seconds: 16));
      expect(calls, List.filled(2, 'DELETE /v1/account-deletion/intents/job'));
      expect(storage.value.pendingAccountDeletion, isNull);
      expect(storage.value.activeDid, 'did:plc:alice');
      second.dispose();
    },
  );

  for (final action in ['start', 'cancel', 'confirm']) {
    test(
      'deletion $action owns its transport across the pending request',
      () async {
        const jobId = '10000000-0000-4000-8000-000000000001';
        var initial = SessionRegistry.empty().upsertAndActivate(
          token: 'alice-token',
          did: 'did:plc:alice',
          handle: 'alice.test',
        );
        if (action != 'start') {
          initial = initial.stageAccountDeletion(
            PendingAccountDeletion.capture(
              jobId: jobId,
              lease: initial.activeLease!,
              confirmationDid: 'did:plc:alice',
              expiresAt: DateTime.now().toUtc().add(
                const Duration(minutes: 10),
              ),
            ),
          );
        }
        final started = Completer<void>();
        final finish = Completer<void>();
        var disposed = false;
        final dio = Dio(BaseOptions(baseUrl: 'https://appview.invalid'));
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) async {
              started.complete();
              await finish.future;
              handler.resolve(
                Response<Object?>(
                  requestOptions: options,
                  statusCode: switch (action) {
                    'start' => 201,
                    'confirm' => 202,
                    _ => 204,
                  },
                  data: action == 'start'
                      ? {
                          'jobId': jobId,
                          'authUrl': 'https://pds.invalid/oauth',
                          'confirmationDid': 'did:plc:alice',
                          'expiresAt': DateTime.now()
                              .toUtc()
                              .add(const Duration(minutes: 10))
                              .toIso8601String(),
                        }
                      : null,
                ),
              );
            },
          ),
        );
        addTearDown(() => dio.close(force: true));
        final router = GoRouter(
          initialLocation: '/sign-in',
          routes: [
            GoRoute(path: '/sign-in', builder: (_, _) => const SizedBox()),
            GoRoute(path: '/welcome', builder: (_, _) => const SizedBox()),
          ],
        );
        addTearDown(router.dispose);
        final storage = _DeletionRegistryStorage(initial);
        final container = ProviderContainer.test(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(storage),
            accountDioProvider.overrideWith((ref, account) async {
              ref.onDispose(() => disposed = true);
              return dio;
            }),
            accountStateInvalidatorProvider.overrideWithValue(() async {}),
            accountProductDataCleanerProvider.overrideWithValue((_) async {}),
            authUrlLauncherProvider.overrideWithValue(
              (_) async => AuthLaunch.external,
            ),
            goRouterProvider.overrideWithValue(router),
          ],
        );
        await container.read(sessionRegistryProvider.future);
        final controller = container.read(
          accountDeletionControllerProvider.notifier,
        );
        final operation = switch (action) {
          'start' => controller.startReauthentication(),
          'cancel' =>
            controller.cancelPendingIntent(jobId).then<Object?>((_) => null),
          _ => controller.confirm(
            jobId: jobId,
            reauthProof: 'one-time-proof',
            confirmationDid: 'did:plc:alice',
          ),
        };
        try {
          await started.future;
          await container.pump();
          expect(
            disposed,
            isFalse,
            reason: 'the pending deletion request still uses this transport',
          );
        } finally {
          finish.complete();
          await operation;
        }
        await container.pump();
        expect(disposed, isTrue);
        expect(
          container.read(accountDeletionControllerProvider).hasError,
          isFalse,
        );
        if (action == 'start') {
          expect(storage.value.pendingAccountDeletion?.jobId, jobId);
        } else {
          expect(storage.value.pendingAccountDeletion, isNull);
        }
      },
    );
  }

  test('retries deletion after a persisted intent expired', () async {
    const oldJob = '10000000-0000-4000-8000-000000000001';
    const freshJob = '10000000-0000-4000-8000-000000000002';
    var registry = SessionRegistry.empty().upsertAndActivate(
      token: 'alice-token',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    registry = registry.stageAccountDeletion(
      PendingAccountDeletion.capture(
        jobId: oldJob,
        lease: registry.activeLease!,
        confirmationDid: 'did:plc:alice',
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 10)),
      ),
    );
    final encoded = jsonDecode(registry.toJson()) as Map<String, dynamic>;
    (encoded['pendingAccountDeletion']
        as Map<String, dynamic>)['expiresAt'] = DateTime.now()
        .toUtc()
        .subtract(const Duration(minutes: 1))
        .toIso8601String();
    final storage = _DeletionRegistryStorage(
      SessionRegistry.fromJson(jsonEncode(encoded)),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.invalid'));
    final requests = <String>[];
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add('${options.method} ${options.path}');
          handler.next(options);
        },
      ),
    );
    DioAdapter(dio: dio).onPost(
      '/v1/account-deletion/intents',
      (server) => server.reply(201, {
        'jobId': freshJob,
        'authUrl': 'https://pds.invalid/oauth',
        'confirmationDid': 'did:plc:alice',
        'expiresAt': DateTime.now()
            .toUtc()
            .add(const Duration(minutes: 10))
            .toIso8601String(),
      }),
    );
    final launched = <Uri>[];
    final container = ProviderContainer.test(
      overrides: [
        secureSessionRegistryStorageProvider.overrideWithValue(storage),
        accountDioProvider.overrideWith((ref, account) async => dio),
        accountStateInvalidatorProvider.overrideWithValue(() async {}),
        authUrlLauncherProvider.overrideWithValue((uri) async {
          launched.add(uri.uri);
          return AuthLaunch.external;
        }),
      ],
    );
    await container.read(sessionRegistryProvider.future);
    final controller = container.read(
      accountDeletionControllerProvider.notifier,
    );

    expect(await controller.startReauthentication(), freshJob);
    expect(storage.value.pendingAccountDeletion?.jobId, freshJob);
    expect(launched, [Uri.parse('https://pds.invalid/oauth')]);
    expect(requests, ['POST /v1/account-deletion/intents']);
    expect(controller.canComplete(oldJob), isFalse);
    expect(controller.canComplete(freshJob), isTrue);
  });

  test('accepted deletion of the last account routes to welcome', () async {
    const jobId = '10000000-0000-4000-8000-000000000001';
    var initial = SessionRegistry.empty().upsertAndActivate(
      token: 'alice-token',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    initial = initial.stageAccountDeletion(
      PendingAccountDeletion.capture(
        jobId: jobId,
        lease: initial.activeLease!,
        confirmationDid: 'did:plc:alice',
        expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 10)),
      ),
    );
    final storage = _DeletionRegistryStorage(initial);
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.invalid'));
    DioAdapter(dio: dio).onPost(
      '/v1/account-deletions/$jobId',
      (server) => server.reply(202, null),
      data: {
        'reauthProof': 'one-time-proof',
        'confirmationDid': 'did:plc:alice',
      },
    );
    final router = GoRouter(
      initialLocation: '/sign-in',
      routes: [
        GoRoute(path: '/sign-in', builder: (_, _) => const SizedBox()),
        GoRoute(path: '/welcome', builder: (_, _) => const SizedBox()),
      ],
    );
    addTearDown(router.dispose);
    final container = ProviderContainer.test(
      overrides: [
        secureSessionRegistryStorageProvider.overrideWithValue(storage),
        accountDioProvider.overrideWith((ref, account) async => dio),
        accountStateInvalidatorProvider.overrideWithValue(() async {}),
        accountProductDataCleanerProvider.overrideWithValue((_) async {}),
        goRouterProvider.overrideWithValue(router),
      ],
    );
    await container.read(sessionRegistryProvider.future);

    final accepted = await container
        .read(accountDeletionControllerProvider.notifier)
        .confirm(
          jobId: jobId,
          reauthProof: 'one-time-proof',
          confirmationDid: 'did:plc:alice',
        );

    expect(accepted, isTrue);
    expect(storage.value.sessions, isEmpty);
    expect(router.routeInformationProvider.value.uri.path, '/welcome');
  });

  test(
    'UT-013 controller restores exact-DID confirmation from the durable '
    'pending intent',
    () async {
      final initial = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final storage = _DeletionRegistryStorage(initial);
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.invalid'));
      DioAdapter(dio: dio)
        ..onPost(
          '/v1/account-deletion/intents',
          (server) => server.reply(201, {
            'jobId': '10000000-0000-4000-8000-000000000001',
            'authUrl': 'https://pds.invalid/oauth',
            'confirmationDid': 'did:plc:alice',
            'expiresAt': DateTime.now()
                .toUtc()
                .add(const Duration(minutes: 10))
                .toIso8601String(),
          }),
        )
        ..onDelete(
          '/v1/account-deletion/intents/'
          '10000000-0000-4000-8000-000000000001',
          (server) => server.reply(204, null),
        );
      final launched = <Uri>[];
      var invalidations = 0;
      ProviderContainer container() => ProviderContainer.test(
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(storage),
          accountDioProvider.overrideWith((ref, account) async => dio),
          authUrlLauncherProvider.overrideWithValue((uri) async {
            launched.add(uri.uri);
            return AuthLaunch.external;
          }),
          accountStateInvalidatorProvider.overrideWithValue(() async {
            invalidations++;
          }),
        ],
      );
      final first = container();
      await first.read(sessionRegistryProvider.future);

      final jobId = await first
          .read(accountDeletionControllerProvider.notifier)
          .startReauthentication();

      expect(jobId, '10000000-0000-4000-8000-000000000001');
      expect(storage.value.pendingAccountDeletion?.jobId, jobId);
      expect(launched.single, Uri.parse('https://pds.invalid/oauth'));
      expect(invalidations, 1);

      final restored = container();
      await restored.read(sessionRegistryProvider.future);
      final controller = restored.read(
        accountDeletionControllerProvider.notifier,
      );
      expect(controller.canComplete(jobId!), isTrue);
      expect(controller.confirmationDid(jobId), 'did:plc:alice');

      await controller.cancelPendingIntent(jobId);

      expect(storage.value.pendingAccountDeletion, isNull);
      expect(storage.value.sessions.values.single.token, 'alice-token');
    },
  );

  test(
    'cleans the account and activates the MRU fallback without status state',
    () async {
      var registry = SessionRegistry.empty()
          .upsertAndActivate(
            token: 'alice-token',
            did: 'did:plc:alice',
            handle: 'alice.test',
          )
          .upsertAndActivate(
            token: 'bob-token',
            did: 'did:plc:bob',
            handle: 'bob.test',
          );
      registry = registry.activate(
        registry.leaseFor(AccountKey('did:plc:alice'))!,
      );
      final fence = AccountDeletionLeaseFence.capture(registry);
      final effects = <String>[];
      final coordinator = AccountDeletionAcceptanceCoordinator(
        readRegistry: () async => registry,
        invalidateActiveState: () async => effects.add('invalidate-active'),
        cleanProductData: (_) async => effects.add('clean-alice'),
        removeOrdinarySession: (lease) async {
          effects.add('remove-alice');
          registry = registry.remove(lease.account.did.value);
        },
        routeAfterActiveRemoval: ({required hasFallback}) async =>
            effects.add('route:$hasFallback'),
      );

      final result = await coordinator.reconcile(fence: fence);

      expect(result, DeletionAcceptanceResult.activeRemoved);
      expect(effects, [
        'invalidate-active',
        'clean-alice',
        'remove-alice',
        'route:true',
      ]);
      expect(registry.activeDid?.value, 'did:plc:bob');
    },
  );

  test('local cleanup failure still removes the accepted account', () async {
    var registry = SessionRegistry.empty().upsertAndActivate(
      token: 'alice-token',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final fence = AccountDeletionLeaseFence.capture(registry);
    var routed = false;
    final coordinator = AccountDeletionAcceptanceCoordinator(
      readRegistry: () async => registry,
      invalidateActiveState: () async {},
      cleanProductData: (_) async => throw StateError('cache cleanup failed'),
      removeOrdinarySession: (lease) async {
        registry = registry.remove(lease.account.did.value);
      },
      routeAfterActiveRemoval: ({required hasFallback}) async => routed = true,
    );

    await expectLater(coordinator.reconcile(fence: fence), throwsStateError);
    expect(registry.sessions, isEmpty);
    expect(routed, isTrue);
  });

  test('late Alice acceptance cannot disturb active Bob UI', () async {
    var registry = SessionRegistry.empty()
        .upsertAndActivate(
          token: 'alice-token',
          did: 'did:plc:alice',
          handle: 'alice.test',
        )
        .upsertAndActivate(
          token: 'bob-token',
          did: 'did:plc:bob',
          handle: 'bob.test',
        );
    registry = registry.activate(
      registry.leaseFor(AccountKey('did:plc:alice'))!,
    );
    final fence = AccountDeletionLeaseFence.capture(registry);
    registry = registry.activate(
      registry.leaseFor(AccountKey('did:plc:bob'))!,
    );
    final effects = <String>[];
    final coordinator = AccountDeletionAcceptanceCoordinator(
      readRegistry: () async => registry,
      invalidateActiveState: () async => effects.add('invalidate-active'),
      cleanProductData: (_) async => effects.add('clean-alice'),
      removeOrdinarySession: (lease) async {
        effects.add('remove-alice');
        registry = registry.remove(lease.account.did.value);
      },
      routeAfterActiveRemoval: ({required hasFallback}) async =>
          effects.add('route'),
    );

    final result = await coordinator.reconcile(fence: fence);

    expect(result, DeletionAcceptanceResult.inactiveRemoved);
    expect(effects, ['clean-alice', 'remove-alice']);
    expect(registry.activeDid?.value, 'did:plc:bob');
  });
}
