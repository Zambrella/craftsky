import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/auth/data/auth_api_client.dart';
import 'package:craftsky_app/auth/data/handoff_api_client.dart';
import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/models/pending_auth.dart' as model;
import 'package:craftsky_app/auth/models/pending_handoff.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/account_boundary_provider.dart';
import 'package:craftsky_app/auth/providers/auth_api_client_provider.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/handoff_api_client_provider.dart';
import 'package:craftsky_app/auth/providers/pending_auth_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/auth/services/session_validation_coordinator.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/projects/providers/project_bluesky_consent_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/models/login_response.dart';
import 'package:craftsky_app/shared/api/models/whoami.dart';
import 'package:craftsky_app/shared/device/device_id_provider.dart';
import 'package:craftsky_app/shared/errors/app_error_mapper.dart';
import 'package:craftsky_app/shared/observability/diagnostic_details.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:craftsky_app/shared/observability/diagnostic_outcome.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/observability/sentry_error_reporter.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import '../../test_support/serialized_sentry_transport.dart';

// --- Fakes (services, not notifiers — per riverpod.md Testing rules) ---

class _FakeRegistryStorage implements SessionRegistryStorage {
  new(this.value);

  SessionRegistry value;
  bool failWrites = false;
  int? failOnWrite;
  int writeCount = 0;

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async {
    writeCount++;
    if (failWrites || writeCount == failOnWrite) {
      throw const SessionRegistryStorageException('writeFailed');
    }
    value = registry;
  }
}

class _FakeAuthApi implements AuthApiClient {
  // Allow current tests to omit onWhoami (the default in [whoami] covers
  // the AuthSession background-validation path); future tests can stub it.
  new({
    this.onLogin,
    this.onRegister,
    this.onLogout,
    // Reserved for future tests that want a non-default whoami.
    // ignore: unused_element_parameter
    this.onWhoami,
  });
  final Future<LoginResponse> Function(String)? onLogin;
  final Future<LoginResponse> Function(String?, String?)? onRegister;
  final Future<void> Function()? onLogout;
  final Future<WhoAmI> Function()? onWhoami;

  @override
  Future<LoginResponse> login({required String handle, String? handoffMode}) =>
      onLogin?.call(handle) ?? Future.error(UnimplementedError());
  @override
  Future<LoginResponse> register({
    String? handoffMode,
    String? loopbackRedirectUri,
  }) =>
      onRegister?.call(handoffMode, loopbackRedirectUri) ??
      Future.error(UnimplementedError());
  @override
  Future<WhoAmI> whoami() =>
      onWhoami?.call() ??
      // AuthSession.build's _validateInBackground calls this on cold
      // start. Default to a handle/did that matches the stored session
      // used in the sign-out test, so validation is a no-op.
      Future.syncValue(WhoAmI(did: 'did:plc:test', handle: 'h.test'));
  @override
  Future<void> logout() => onLogout?.call() ?? Future.value();
}

class _FakeHandoffApi implements HandoffApiClient {
  new({this.onExchange, this.onConfirm});

  final Future<PendingHandoff> Function(String code)? onExchange;
  final Future<void> Function(String token, String receiptId)? onConfirm;
  final List<String> exchangedCodes = [];
  final List<({String token, String receiptId})> confirmations = [];

  @override
  Future<PendingHandoff> exchange({required String code}) {
    exchangedCodes.add(code);
    return onExchange?.call(code) ?? Future.error(UnimplementedError());
  }

  @override
  Future<void> confirm({required String token, required String receiptId}) {
    confirmations.add((token: token, receiptId: receiptId));
    return onConfirm?.call(token, receiptId) ?? Future.value();
  }
}

class _LaunchRecorder {
  final List<Uri> launched = [];
  bool nextResult = true;
  bool cancelled = false;
  Error? error;
  void Function()? onLaunch;
  Future<AuthLaunch> launch(AuthRequest request) async {
    final uri = request.uri;
    launched.add(uri);
    onLaunch?.call();
    if (error case final error?) throw error;
    if (cancelled) return AuthLaunch.cancelled;
    return nextResult ? AuthLaunch.external : AuthLaunch.failed;
  }
}

ProviderContainer _container({
  _FakeAuthApi? api,
  _FakeHandoffApi? handoff,
  _LaunchRecorder? launch,
  _FakeRegistryStorage? registryStorage,
  Future<void> Function()? invalidateAccountState,
  Future<void> Function()? clearSessionPrivateState,
  Future<void> Function()? resetToHome,
  void Function()? onAccountClientDispose,
  List<ProviderObserver> observers = const [],
}) {
  final resolvedApi = api ?? _FakeAuthApi();
  launch ??= _LaunchRecorder();
  return ProviderContainer.test(
    observers: observers,
    overrides: [
      if (registryStorage != null)
        secureSessionRegistryStorageProvider.overrideWithValue(registryStorage),
      sessionValidationLauncherProvider.overrideWithValue((_) async {}),
      authApiClientProvider.overrideWithValue(resolvedApi),
      accountAuthApiClientProvider.overrideWith(
        (ref, account) async {
          if (onAccountClientDispose != null) {
            ref.onDispose(onAccountClientDispose);
          }
          return resolvedApi;
        },
      ),
      authUrlLauncherProvider.overrideWithValue(launch.launch),
      if (handoff != null) handoffApiClientProvider.overrideWithValue(handoff),
      // Stub deviceIdProvider so completeFromDeepLink doesn't touch
      // the real FlutterSecureStorage (unavailable in unit tests).
      deviceIdProvider.overrideWith((ref) async => 'test-device-id'),
      if (invalidateAccountState != null)
        accountStateInvalidatorProvider.overrideWithValue(
          invalidateAccountState,
        ),
      if (clearSessionPrivateState != null)
        accountSessionPrivateStateCleanerProvider.overrideWithValue(
          (_) => clearSessionPrivateState(),
        ),
      if (resetToHome != null)
        accountHomeResetProvider.overrideWithValue(resetToHome),
    ],
  );
}

void main() {
  setUpAll(initializeMappers);
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test(
    'IT-018 chat handoff storage failure selects private serialized context',
    () async {
      final output = <String>[];
      final emitter = DiagnosticEmitter(platformSink: output.add);
      final subscription = Logger.root.onRecord.listen(emitter.emitLocal);
      addTearDown(subscription.cancel);
      final sourceHash = base64Url
          .encode(sha256.convert(utf8.encode('private-source-token')).bytes)
          .replaceAll('=', '');
      final initial = SessionRegistry.empty().upsertAndActivate(
        token: 'private-source-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final storage = _FakeRegistryStorage(initial)..failOnWrite = 2;
      final handoff = _FakeHandoffApi(
        onExchange: (_) async => PendingHandoff.fromMap({
          'token': 'private-chat-child',
          'did': 'did:plc:alice',
          'handle': 'alice.test',
          'receiptId': 'private-receipt',
          'confirmBy': '2026-10-20T00:00:00Z',
          'purpose': 'chat',
          'sourceTokenHash': sourceHash,
        }),
      );
      final container = _container(
        handoff: handoff,
        registryStorage: storage,
        invalidateAccountState: () async {},
      );
      await container.read(sessionRegistryProvider.future);
      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('private-browser-code');
      await Future<void>.delayed(Duration.zero);
      final diagnostic = output
          .map((line) => jsonDecode(line) as Map<String, dynamic>)
          .lastWhere((line) => line['feature'] == 'AuthController');
      expect(diagnostic['failureStage'], 'handoff_confirm_storage');
      final selected = diagnostic['diagnostic'] as Map<String, dynamic>;
      expect(selected['operationAccountDid'], 'did:plc:alice');
      expect(selected, isNot(contains('actorDid')));
      final serialized = jsonEncode(diagnostic);
      for (final value in [
        'private-source-token',
        'private-chat-child',
        'private-receipt',
        'private-browser-code',
        sourceHash,
      ]) {
        expect(serialized, isNot(contains(value)));
      }
    },
  );
  for (final duringConfirmation in [false, true]) {
    test('IT-015 replaced source rejects chat confirmation '
        '(during=$duringConfirmation)', () async {
      final sourceHash = base64Url
          .encode(sha256.convert(utf8.encode('alice-token')).bytes)
          .replaceAll('=', '');
      var initial = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      initial = initial.stageHandoff(
        PendingHandoff.fromMap({
          'token': 'chat-child',
          'did': 'did:plc:alice',
          'handle': 'alice.test',
          'receiptId': 'chat-receipt',
          'confirmBy': '2026-10-20T00:00:00Z',
          'purpose': 'chat',
          'sourceTokenHash': sourceHash,
        }),
      );
      if (!duringConfirmation) {
        initial = initial.upsertAndActivate(
          token: 'newer-token',
          did: 'did:plc:alice',
          handle: 'alice.test',
        );
      }
      final storage = _FakeRegistryStorage(initial);
      late ProviderContainer container;
      final handoff = _FakeHandoffApi(
        onConfirm: (_, _) async {
          if (duringConfirmation) {
            await container
                .read(sessionRegistryProvider.notifier)
                .upsertAndActivate(
                  token: 'newer-token',
                  did: 'did:plc:alice',
                  handle: 'alice.test',
                );
          }
        },
      );
      container = _container(handoff: handoff, registryStorage: storage);
      await container.read(sessionRegistryProvider.future);
      await container
          .read(authControllerProvider.notifier)
          .resumePendingHandoff();
      expect(
        container.read(authControllerProvider).error,
        isA<SignInTimedOut>(),
      );
      expect(storage.value.sessions['did:plc:alice']!.token, 'newer-token');
      expect(storage.value.pendingHandoff, isNull);
      expect(handoff.confirmations, hasLength(duringConfirmation ? 1 : 0));
    });
  }

  test(
    'IT-015 chat confirmation preserves another active account boundary',
    () async {
      final sourceHash = base64Url
          .encode(sha256.convert(utf8.encode('alice-token')).bytes)
          .replaceAll('=', '');
      final initial = SessionRegistry.empty()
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
      final storage = _FakeRegistryStorage(initial);
      final handoff = _FakeHandoffApi(
        onExchange: (_) async => PendingHandoff.fromMap({
          'token': 'chat-child',
          'did': 'did:plc:alice',
          'handle': 'alice.test',
          'receiptId': 'chat-receipt',
          'confirmBy': '2026-10-20T00:00:00Z',
          'purpose': 'chat',
          'sourceTokenHash': sourceHash,
        }),
      );
      var invalidations = 0;
      final container = _container(
        handoff: handoff,
        registryStorage: storage,
        invalidateAccountState: () async {
          invalidations++;
        },
      );
      await container.read(sessionRegistryProvider.future);
      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('chat-code');
      expect(container.read(authControllerProvider).hasError, isFalse);
      expect(storage.value.activeLease, initial.activeLease);
      expect(storage.value.sessions['did:plc:alice']!.token, 'chat-child');
      expect(invalidations, 0);
      expect(handoff.confirmations, hasLength(1));
    },
  );
  test(
    'IT-015 active chat confirmation publishes the exact completed activation',
    () async {
      final sourceHash = base64Url
          .encode(sha256.convert(utf8.encode('alice-token')).bytes)
          .replaceAll('=', '');
      var initial = SessionRegistry.empty()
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
      initial = initial.activate(
        initial.leaseFor(AccountKey('did:plc:alice'))!,
      );
      final storage = _FakeRegistryStorage(initial);
      final handoff = _FakeHandoffApi(
        onExchange: (_) async => PendingHandoff.fromMap({
          'token': 'chat-child',
          'did': 'did:plc:alice',
          'handle': 'alice.test',
          'receiptId': 'chat-receipt',
          'confirmBy': '2026-10-20T00:00:00Z',
          'purpose': 'chat',
          'sourceTokenHash': sourceHash,
        }),
      );
      var invalidations = 0;
      final container = _container(
        handoff: handoff,
        registryStorage: storage,
        invalidateAccountState: () async {
          invalidations++;
        },
      );
      await container.read(sessionRegistryProvider.future);
      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('chat-code');
      expect(container.read(authControllerProvider).hasError, isFalse);
      expect(
        container.read(authControllerProvider.notifier).completedChatLease,
        storage.value.activeLease,
      );
      expect(storage.value.activeLease, isNot(initial.activeLease));
      expect(storage.value.sessions['did:plc:alice']!.token, 'chat-child');
      expect(invalidations, 1);
      expect(handoff.confirmations, hasLength(1));
    },
  );

  test('signIn trims handle + @ prefix and posts to /login', () async {
    final launch = _LaunchRecorder();
    final api = _FakeAuthApi(
      onLogin: (h) async {
        expect(h, 'alice.bsky.social');
        return const LoginResponse(authUrl: 'https://pds.example.com/a?b=1');
      },
    );
    final container = _container(api: api, launch: launch);

    await container
        .read(authControllerProvider.notifier)
        .signIn(handle: '  @alice.bsky.social  ');

    expect(launch.launched, hasLength(1));
    expect(launch.launched.single.toString(), 'https://pds.example.com/a?b=1');
  });

  test('closing native sign-in clears pending UI quietly', () async {
    final launch = _LaunchRecorder()..cancelled = true;
    final container = _container(
      launch: launch,
      api: _FakeAuthApi(
        onLogin: (_) async =>
            const LoginResponse(authUrl: 'https://provider.example/authorize'),
      ),
    );
    await container
        .read(authControllerProvider.notifier)
        .signIn(handle: 'alice.test');
    expect(container.read(pendingAuthProvider), isNull);
    expect(container.read(authControllerProvider), isA<AsyncData<void>>());
  });

  test('signIn with empty handle surfaces HandleRequired', () async {
    final container = _container();
    await container.read(authControllerProvider.notifier).signIn(handle: '');
    expect(
      container.read(authControllerProvider).error,
      isA<HandleRequired>(),
    );
  });

  test('signIn maps ApiBadRequest(handle_required) → HandleRequired', () async {
    final container = _container(
      api: _FakeAuthApi(
        onLogin: (_) async => throw const ApiBadRequest('handle_required'),
      ),
    );
    await container
        .read(authControllerProvider.notifier)
        .signIn(handle: 'a.bsky.social');
    expect(
      container.read(authControllerProvider).error,
      isA<HandleRequired>(),
    );
  });

  test(
    'IT-010 auth network wrapper preserves the initiating API cause and stack',
    () async {
      const failure = ApiNetworkError('private provider prose canary');
      final stack = StackTrace.fromString(
        '#0 authLogin (package:craftsky_app/auth/auth_api.dart:42:3)',
      );
      final container = _container(
        api: _FakeAuthApi(
          onLogin: (_) async => Error.throwWithStackTrace(failure, stack),
        ),
      );
      await container
          .read(authControllerProvider.notifier)
          .signIn(handle: 'private-input.test');
      final error = container.read(authControllerProvider).error!;
      expect(error, isA<ServerUnavailable>());
      expect(
        selectedCauses(error).map((cause) => cause['type']),
        contains('ApiNetworkError'),
      );
      expect((error as DiagnosticFailureCause).diagnosticCause, same(failure));
      expect(error.diagnosticStack.toString(), contains('authLogin'));
      expect(
        isExpectedDiagnostic(
          error,
          const ReportContext(
            feature: 'Auth',
            operation: 'auth.login',
            classification: 'auth.failed',
          ),
        ),
        isTrue,
      );
      expect(
        jsonEncode(selectedCause(error)),
        isNot(contains('private provider prose')),
      );
    },
  );

  test('IT-010 auth server wrapper retains safe API correlation', () async {
    const failure = ApiServerError(
      'private provider response canary',
      details: ApiFailureDetails(
        statusCode: 503,
        appViewError: 'internal_error',
        requestId: 'req-auth-failed',
        method: 'POST',
      ),
    );
    final container = _container(
      api: _FakeAuthApi(onLogin: (_) async => throw failure),
    );
    await container
        .read(authControllerProvider.notifier)
        .signIn(handle: 'private-input.test');
    final error = container.read(authControllerProvider).error!;
    final mapped = AppErrorMapper.map(error);
    expect(mapped.safeDiagnostics, containsPair('httpStatus', 503));
    expect(
      mapped.safeDiagnostics,
      containsPair('appViewRequestId', 'req-auth-failed'),
    );
    expect(mapped.reportable, isTrue);
    expect(
      jsonEncode(mapped.safeDiagnostics),
      isNot(contains('private provider')),
    );
  });

  test('signIn maps ApiNetworkError → ServerUnavailable', () async {
    final container = _container(
      api: _FakeAuthApi(
        onLogin: (_) async => throw const ApiNetworkError('offline'),
      ),
    );
    await container
        .read(authControllerProvider.notifier)
        .signIn(handle: 'a.bsky.social');
    expect(
      container.read(authControllerProvider).error,
      isA<ServerUnavailable>(),
    );
  });

  test(
    'signIn surfaces BrowserLaunchFailed when launchUrl returns false',
    () async {
      final launch = _LaunchRecorder()..nextResult = false;
      final container = _container(
        api: _FakeAuthApi(
          onLogin: (_) async => const LoginResponse(authUrl: 'https://x'),
        ),
        launch: launch,
      );
      await container
          .read(authControllerProvider.notifier)
          .signIn(handle: 'a.bsky.social');
      expect(
        container.read(authControllerProvider).error,
        isA<BrowserLaunchFailed>(),
      );
      // Pending was started then cleared on browser-launch failure.
      expect(container.read(pendingAuthProvider), isNull);
    },
  );

  test(
    'UT-006 registration launches once with pending set immediately before it',
    () async {
      for (final launchOutcome in ['success', 'false', 'throw']) {
        final launch = _LaunchRecorder();
        final registerCalls = <({String? handoffMode, String? loopback})>[];
        final container = _container(
          api: _FakeAuthApi(
            onRegister: (handoffMode, loopback) async {
              registerCalls.add((
                handoffMode: handoffMode,
                loopback: loopback,
              ));
              return const LoginResponse(
                authUrl: 'https://provider.example/authorize',
              );
            },
          ),
          launch: launch,
          registryStorage: _FakeRegistryStorage(SessionRegistry.empty()),
        );
        launch.onLaunch = () {
          expect(
            container.read(pendingAuthProvider)?.purpose,
            model.PendingAuthPurpose.registration,
          );
        };
        if (launchOutcome == 'false') launch.nextResult = false;
        if (launchOutcome == 'throw') launch.error = StateError('launcher');

        await container
            .read(authControllerProvider.notifier)
            .startRegistration();

        expect(registerCalls, [(handoffMode: 'verified_link', loopback: null)]);
        expect(launch.launched, [
          Uri.parse('https://provider.example/authorize'),
        ]);
        final state = container.read(authControllerProvider);
        if (launchOutcome == 'success') {
          expect(state, isA<AsyncData<void>>());
          expect(
            container.read(pendingAuthProvider)?.purpose,
            model.PendingAuthPurpose.registration,
          );
        } else {
          expect(
            state.error,
            isA<RegistrationStartFailure>().having(
              (failure) => failure.outcome,
              'outcome',
              RegistrationFailure.registrationIncomplete,
            ),
          );
          expect(container.read(pendingAuthProvider), isNull);
        }
      }
    },
  );

  for (final requestFails in [true, false]) {
    final phase = requestFails ? 'request' : 'browser launch';
    test(
      'registration preserves protected $phase diagnostics',
      () async {
        final transport = SerializedTransport();
        await Sentry.init((options) {
          options
            ..dsn = 'https://public@example.invalid/1'
            ..transport = transport;
          configureDiagnosticOptions(options);
        });
        addTearDown(Sentry.close);
        final local = <String>[];
        final logs = Logger.root.onRecord.listen(
          DiagnosticEmitter(platformSink: local.add).emitLocal,
        );
        addTearDown(logs.cancel);

        const requestId = 'a0000000-0000-4000-8000-000000000001';
        const apiFailure = ApiServerError(
          'PRIVATE_REGISTRATION_RESPONSE',
          details: ApiFailureDetails(
            statusCode: 503,
            appViewError: 'registration_provider_unavailable',
            method: 'POST',
            requestId: requestId,
            responseKind: 'appViewError',
          ),
        );
        final launcherFailure = StateError('PRIVATE_BROWSER_CAPABILITY');
        final stack = StackTrace.fromString(
          '#0 requestRegistration (package:craftsky_app/register.dart:12:3)',
        );
        final container = _container(
          api: _FakeAuthApi(
            onRegister: (_, _) => requestFails
                ? Future.error(apiFailure, stack)
                : Future.syncValue(
                    const LoginResponse(
                      authUrl:
                          'https://provider.example/PRIVATE_REGISTRATION_URL',
                    ),
                  ),
          ),
          launch: _LaunchRecorder()..error = launcherFailure,
          observers: [const ProviderLogger(reporter: SentryErrorReporter())],
        );
        await container
            .read(authControllerProvider.notifier)
            .startRegistration();
        await transport.issueReceived.future.timeout(
          const Duration(seconds: 5),
        );
        await Sentry.close();

        final failure =
            container.read(authControllerProvider).error!
                as RegistrationStartFailure;
        expect(
          failure.diagnosticCause,
          same(requestFails ? apiFailure : launcherFailure),
        );
        expect(
          failure.outcome,
          requestFails
              ? RegistrationFailure.providerUnavailable
              : RegistrationFailure.registrationIncomplete,
        );
        final event = transport.payloads
            .map(jsonDecode)
            .cast<Map<String, dynamic>>()
            .singleWhere((payload) => payload.containsKey('exception'));
        final stage = requestFails
            ? 'registration_request'
            : 'registration_browser_launch';
        expect(
          event['exception'].toString(),
          contains(failure.diagnosticCause.runtimeType.toString()),
        );
        expect(event.toString(), contains(stage));
        expect(local.join(), contains(stage));
        if (requestFails) {
          expect(failure.diagnosticStack, same(stack));
          expect(
            event['exception'].toString(),
            contains('requestRegistration'),
          );
          expect(event.toString(), contains(requestId));
          expect(event.toString(), contains('httpStatus: 503'));
        }
        expect(
          local.join() + transport.payloads.join(),
          isNot(contains('PRIVATE_')),
        );
      },
    );
  }

  test(
    'UT-010 registry limit remains authoritative before start and after race',
    () async {
      SessionRegistry registryWith(int count) {
        var registry = SessionRegistry.empty();
        for (var index = 0; index < count; index++) {
          registry = registry.upsertAndActivate(
            token: 'token-$index',
            did: 'did:plc:a$index',
            handle: 'a$index.test',
          );
        }
        return registry;
      }

      var fullRegistryApiCalls = 0;
      final fullRegistryLaunch = _LaunchRecorder();
      final fullRegistryContainer = _container(
        api: _FakeAuthApi(
          onRegister: (_, _) async {
            fullRegistryApiCalls++;
            return const LoginResponse(authUrl: 'https://provider.example');
          },
        ),
        launch: fullRegistryLaunch,
        registryStorage: _FakeRegistryStorage(registryWith(5)),
      );

      await fullRegistryContainer
          .read(authControllerProvider.notifier)
          .startRegistration();

      expect(fullRegistryApiCalls, 0);
      expect(fullRegistryLaunch.launched, isEmpty);
      expect(
        fullRegistryContainer.read(authControllerProvider).error,
        isA<AccountLimitReached>(),
      );

      for (final returnedDid in ['did:plc:a0', 'did:plc:new']) {
        final initial = registryWith(4);
        final storage = _FakeRegistryStorage(initial);
        final handoff = _FakeHandoffApi(
          onExchange: (_) async => PendingHandoff(
            token: 'replacement-token',
            did: returnedDid,
            handle: returnedDid == 'did:plc:a0'
                ? 'replacement.test'
                : 'new.test',
            receiptId: returnedDid == 'did:plc:a0'
                ? '00000000-0000-4000-8000-000000000830'
                : '00000000-0000-4000-8000-000000000831',
            confirmBy: DateTime.utc(2026, 8, 30, 12),
          ),
        );
        final container = _container(
          api: _FakeAuthApi(
            onRegister: (_, _) async => const LoginResponse(
              authUrl: 'https://provider.example/authorize',
            ),
          ),
          handoff: handoff,
          registryStorage: storage,
          invalidateAccountState: () async {},
        );

        await container
            .read(authControllerProvider.notifier)
            .startRegistration();
        await container
            .read(sessionRegistryProvider.notifier)
            .upsertAndActivate(
              token: 'token-final',
              did: 'did:plc:a4',
              handle: 'a4.test',
            );
        final fullSnapshot = storage.value.toJson();

        await container
            .read(authControllerProvider.notifier)
            .completeFromDeepLink('race-code');

        final registry = storage.value;
        expect(registry.sessions, hasLength(5));
        if (returnedDid == 'did:plc:a0') {
          expect(registry.activeDid, 'did:plc:a0');
          expect(
            registry.sessions[registry.activeDid]?.token,
            'replacement-token',
          );
          expect(container.read(authControllerProvider).hasError, isFalse);
        } else {
          expect(registry.toJson(), fullSnapshot);
          expect(registry.sessions.containsKey(returnedDid), isFalse);
          expect(
            container.read(authControllerProvider).error,
            isA<AccountLimitReached>(),
          );
          expect(handoff.confirmations, isEmpty);
        }
      }
    },
  );

  test(
    'AT-003 resume without callback permits an explicit fresh start',
    () async {
      var registerCalls = 0;
      final launch = _LaunchRecorder();
      final container = _container(
        api: _FakeAuthApi(
          onRegister: (_, _) async {
            registerCalls++;
            return const LoginResponse(
              authUrl: 'https://provider.example/authorize',
            );
          },
        ),
        launch: launch,
        registryStorage: _FakeRegistryStorage(SessionRegistry.empty()),
      );

      await container.read(authControllerProvider.notifier).startRegistration();
      TestWidgetsFlutterBinding.ensureInitialized()
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      expect(container.read(authControllerProvider), isA<AsyncData<void>>());
      expect(
        container.read(pendingAuthProvider)?.purpose,
        model.PendingAuthPurpose.registration,
      );

      await container.read(authControllerProvider.notifier).startRegistration();

      expect(registerCalls, 2);
      expect(launch.launched, hasLength(2));
      expect(container.read(authControllerProvider), isA<AsyncData<void>>());
    },
  );

  test(
    'superseded code is rejected after restart and during exchange',
    () async {
      final old = 'a' * 43;
      final latest = 'b' * 43;
      final snapshot = SessionRegistry.empty()
          .beginMobileAttempt(old)
          .beginMobileAttempt(latest);
      final storage = _FakeRegistryStorage(
        SessionRegistry.fromJson(snapshot.toJson()),
      );
      final gate = Completer<PendingHandoff>();
      final started = Completer<void>();
      final handoff = _FakeHandoffApi(
        onExchange: (_) {
          started.complete();
          return gate.future;
        },
      );
      final container = _container(handoff: handoff, registryStorage: storage);
      final controller = container.read(authControllerProvider.notifier);
      await controller.completeFromDeepLink('$old.secret');
      expect(handoff.exchangedCodes, isEmpty);
      final redeem = controller.completeFromDeepLink('$latest.secret');
      await started.future;
      await container
          .read(sessionRegistryProvider.notifier)
          .beginMobileAttempt('c' * 43);
      gate.complete(
        PendingHandoff(
          token: 'synthetic',
          did: 'did:plc:alice',
          handle: 'alice.test',
          receiptId: 'receipt',
          confirmBy: DateTime.now().add(const Duration(minutes: 1)),
        ),
      );
      await redeem;
      expect(handoff.confirmations, isEmpty);
      expect(storage.value.pendingHandoff, isNull);
      expect(storage.value.activeDid, isNull);
    },
  );

  test('process restart can exchange a device-bound code', () async {
    final storage = _FakeRegistryStorage(SessionRegistry.empty());
    final handoff = _FakeHandoffApi(
      onExchange: (_) async => PendingHandoff(
        token: 'restarted-browser-token',
        did: 'did:plc:browser-restart',
        handle: 'browser-restart.test',
        receiptId: '00000000-0000-4000-8000-000000000819',
        confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
      ),
    );
    final container = _container(handoff: handoff, registryStorage: storage);

    final controller = container.read(authControllerProvider.notifier);
    await Future.wait([
      controller.completeFromDeepLink('restart-browser-code'),
      controller.completeFromDeepLink('restart-browser-code'),
    ]);

    expect(handoff.exchangedCodes, ['restart-browser-code']);
    expect(storage.value.activeDid, 'did:plc:browser-restart');
  });

  test('client clock does not reject a server-valid handoff', () async {
    final storage = _FakeRegistryStorage(SessionRegistry.empty());
    final handoff = _FakeHandoffApi(
      onExchange: (_) async => PendingHandoff(
        token: 'server-valid-token',
        did: 'did:plc:valid',
        handle: 'valid.test',
        receiptId: '00000000-0000-4000-8000-000000000818',
        confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
      ),
    );
    final container = _container(handoff: handoff, registryStorage: storage);
    container
        .read(pendingAuthProvider.notifier)
        .debugSet(
          model.PendingAuth.signIn(
            handle: 'a.bsky.social',
            startedAt: DateTime.now().subtract(const Duration(minutes: 15)),
          ),
        );

    await container
        .read(authControllerProvider.notifier)
        .completeFromDeepLink('server-valid-code');

    expect(handoff.exchangedCodes, ['server-valid-code']);
    expect(storage.value.activeDid, 'did:plc:valid');
  });

  test(
    'completeFromDeepLink happy path writes storage + flips SignedIn',
    () async {
      final registryStorage = _FakeRegistryStorage(SessionRegistry.empty());
      final handoff = _FakeHandoffApi(
        onExchange: (_) async => PendingHandoff(
          token: 'pending-bearer',
          did: 'did:plc:a',
          handle: 'a.bsky.social',
          receiptId: '00000000-0000-4000-8000-000000000811',
          confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
        ),
      );
      final container = _container(
        handoff: handoff,
        registryStorage: registryStorage,
      );

      // Seed AuthSession build so setSignedIn lands on a ready state.
      await container.read(authSessionProvider.future);
      container.read(pendingAuthProvider.notifier).startSignIn('a.bsky.social');

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('browser-code');

      final state = await container.read(authSessionProvider.future);
      expect(state, isA<SignedIn>());
      expect((state as SignedIn).did, 'did:plc:a');

      final stored = await registryStorage.read();
      expect(stored.sessions['did:plc:a']?.token, 'pending-bearer');
      expect(stored.activeDid, 'did:plc:a');
      expect(stored.pendingHandoff, isNull);
      expect(handoff.exchangedCodes, ['browser-code']);
      expect(handoff.confirmations, [
        (
          token: 'pending-bearer',
          receiptId: '00000000-0000-4000-8000-000000000811',
        ),
      ]);
      expect(container.read(pendingAuthProvider), isNull);
    },
  );

  test(
    'lost exchange response retries the same code without partial state',
    () async {
      var attempts = 0;
      final storage = _FakeRegistryStorage(SessionRegistry.empty());
      final handoff = _FakeHandoffApi(
        onExchange: (_) async {
          attempts++;
          if (attempts == 1) throw const ApiNetworkError('response_lost');
          return PendingHandoff(
            token: 'same-pending-bearer',
            did: 'did:plc:retry',
            handle: 'retry.test',
            receiptId: '00000000-0000-4000-8000-000000000814',
            confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
          );
        },
      );
      final container = _container(handoff: handoff, registryStorage: storage);
      await container.read(sessionRegistryProvider.future);
      container.read(pendingAuthProvider.notifier).startSignIn('retry.test');

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('same-browser-code');

      expect(
        container.read(authControllerProvider).error,
        isA<ServerUnavailable>(),
      );
      expect(container.read(pendingAuthProvider), isNotNull);
      expect(storage.value.pendingHandoff, isNull);

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('same-browser-code');

      expect(handoff.exchangedCodes, [
        'same-browser-code',
        'same-browser-code',
      ]);
      expect(handoff.confirmations, hasLength(1));
      expect(storage.value.activeDid, 'did:plc:retry');
      expect(storage.value.pendingHandoff, isNull);
    },
  );

  test(
    'lost confirmation response retries the durable receipt idempotently',
    () async {
      var confirmations = 0;
      final storage = _FakeRegistryStorage(SessionRegistry.empty());
      final handoff = _FakeHandoffApi(
        onExchange: (_) async => PendingHandoff(
          token: 'pending-confirm-token',
          did: 'did:plc:confirm',
          handle: 'confirm.test',
          receiptId: '00000000-0000-4000-8000-000000000815',
          confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
        ),
        onConfirm: (_, _) async {
          confirmations++;
          if (confirmations == 1) {
            throw const ApiNetworkError('confirmation_response_lost');
          }
        },
      );
      final container = _container(handoff: handoff, registryStorage: storage);
      await container.read(sessionRegistryProvider.future);
      container.read(pendingAuthProvider.notifier).startSignIn('confirm.test');

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('one-browser-code');

      expect(
        container.read(authControllerProvider).error,
        isA<ServerUnavailable>(),
      );
      expect(storage.value.sessions, isEmpty);
      expect(storage.value.pendingHandoff?.token, 'pending-confirm-token');
      expect(container.read(pendingAuthProvider), isNull);

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('one-browser-code');

      expect(handoff.exchangedCodes, ['one-browser-code']);
      expect(handoff.confirmations, hasLength(2));
      expect(storage.value.pendingHandoff, isNull);
      expect(storage.value.activeDid, 'did:plc:confirm');
    },
  );

  test(
    'confirmed receipt remains retryable when final local storage fails',
    () async {
      final records = <LogRecord>[];
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(subscription.cancel);
      final storage = _FakeRegistryStorage(SessionRegistry.empty())
        ..failOnWrite = 2;
      final handoff = _FakeHandoffApi(
        onExchange: (_) async => PendingHandoff(
          token: 'durable-pending-token',
          did: 'did:plc:storage-retry',
          handle: 'storage-retry.test',
          receiptId: '00000000-0000-4000-8000-000000000822',
          confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
        ),
      );
      final container = _container(handoff: handoff, registryStorage: storage);

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('storage-retry-code');

      expect(
        container.read(authControllerProvider).error,
        isA<StorageFailure>(),
      );
      expect(
        selectedCause(container.read(authControllerProvider).error!).toString(),
        contains('SessionRegistryStorageException'),
      );
      final diagnostic = selectDiagnosticRecord(
        records.lastWhere((record) => record.loggerName == 'AuthController'),
      );
      expect(diagnostic['failureStage'], 'handoff_confirm_storage');
      expect(
        diagnostic.toString(),
        contains('SessionRegistryStorageException'),
      );
      expect(diagnostic.toString(), isNot(contains('durable-pending-token')));
      expect(storage.value.sessions, isEmpty);
      expect(storage.value.pendingHandoff?.token, 'durable-pending-token');
      expect(handoff.confirmations, hasLength(1));

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('storage-retry-code');

      expect(handoff.exchangedCodes, ['storage-retry-code']);
      expect(handoff.confirmations, hasLength(2));
      expect(storage.value.pendingHandoff, isNull);
      expect(storage.value.activeDid, 'did:plc:storage-retry');
    },
  );

  test('restart resumes a stored receipt without the browser code', () async {
    final pending = PendingHandoff(
      token: 'restart-pending-token',
      did: 'did:plc:restart',
      handle: 'restart.test',
      receiptId: '00000000-0000-4000-8000-000000000816',
      confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
    );
    final storage = _FakeRegistryStorage(
      SessionRegistry.empty().stageHandoff(pending),
    );
    final handoff = _FakeHandoffApi();
    final container = _container(handoff: handoff, registryStorage: storage);

    await container
        .read(authControllerProvider.notifier)
        .resumePendingHandoff();

    expect(handoff.exchangedCodes, isEmpty);
    expect(handoff.confirmations, [
      (token: pending.token, receiptId: pending.receiptId),
    ]);
    expect(storage.value.pendingHandoff, isNull);
    expect(storage.value.activeDid, 'did:plc:restart');
  });

  for (final (afterRestart, matches) in [
    (true, true),
    (true, false),
    (false, true),
    (false, false),
  ]) {
    test(
      'checks the Bluesky attempt before confirmation '
      '(restart=$afterRestart, match=$matches)',
      () async {
        FlutterSecureStorage.setMockInitialValues({});
        const attemptId = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
        const staleAttemptId = 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBA';
        final original = SessionRegistry.empty().upsertAndActivate(
          token: 'alice-token',
          did: 'did:plc:alice',
          handle: 'alice.test',
        );
        final originalContainer = ProviderContainer();
        await originalContainer
            .read(projectBlueskyConsentProvider.notifier)
            .begin(
              draftId: 'prepared-project',
              revision: 4,
              source: original.activeLease!,
              attemptId: attemptId,
            );
        originalContainer.dispose();
        final pending = PendingHandoff.fromMap({
          'token': 'granted-token',
          'did': 'did:plc:alice',
          'handle': 'alice.test',
          'receiptId': 'bluesky-receipt',
          'confirmBy': '2026-12-13T01:00:00Z',
          'purpose': 'blueskyCrossPost',
          'sourceTokenHash': base64Url
              .encode(
                sha256.convert(utf8.encode('alice-token')).bytes,
              )
              .replaceAll('=', ''),
          'attemptId': matches ? attemptId : staleAttemptId,
        });
        final storage = _FakeRegistryStorage(
          afterRestart ? original.stageHandoff(pending) : original,
        );
        final handoff = _FakeHandoffApi(onExchange: (_) async => pending);
        final container = _container(
          handoff: handoff,
          registryStorage: storage,
        );

        final controller = container.read(authControllerProvider.notifier);
        if (afterRestart) {
          await controller.resumePendingHandoff();
        } else {
          await controller.completeFromDeepLink('authorization-code');
        }

        expect(
          handoff.exchangedCodes,
          afterRestart ? <String>[] : ['authorization-code'],
        );
        expect(handoff.confirmations, hasLength(matches ? 1 : 0));
        expect(storage.value.pendingHandoff, isNull);
        expect(
          storage.value.sessions['did:plc:alice']!.token,
          matches ? 'granted-token' : 'alice-token',
        );
        final returned = container.read(projectBlueskyConsentProvider);
        if (matches) {
          expect(returned?.draftId, 'prepared-project');
          expect(returned?.revision, 4);
          expect(returned?.authorized, isTrue);
          expect(returned?.lease, storage.value.activeLease);
        } else {
          if (!afterRestart) expect(storage.writeCount, 0);
          expect(returned, isNull);
          expect(
            container.read(authControllerProvider).error,
            isA<SignInTimedOut>(),
          );
        }
      },
    );
  }

  test(
    'server-invalid stored receipt is discarded without activation',
    () async {
      final pending = PendingHandoff(
        token: 'expired-pending-token',
        did: 'did:plc:expired',
        handle: 'expired.test',
        receiptId: '00000000-0000-4000-8000-000000000823',
        confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
      );
      final storage = _FakeRegistryStorage(
        SessionRegistry.empty().stageHandoff(pending),
      );
      final handoff = _FakeHandoffApi(
        onConfirm: (_, _) async => throw const ApiBadRequest('invalid_handoff'),
      );
      final container = _container(handoff: handoff, registryStorage: storage);

      await container
          .read(authControllerProvider.notifier)
          .resumePendingHandoff();

      expect(storage.value.pendingHandoff, isNull);
      expect(storage.value.sessions, isEmpty);
      expect(storage.value.activeDid, isNull);
      expect(
        container.read(authControllerProvider).error,
        isA<SignInTimedOut>(),
      );
    },
  );

  test('concurrent recovery shares one confirmation operation', () async {
    final pending = PendingHandoff(
      token: 'concurrent-pending-token',
      did: 'did:plc:concurrent',
      handle: 'concurrent.test',
      receiptId: '00000000-0000-4000-8000-000000000820',
      confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
    );
    final storage = _FakeRegistryStorage(
      SessionRegistry.empty().stageHandoff(pending),
    );
    final confirmationStarted = Completer<void>();
    final releaseConfirmation = Completer<void>();
    final handoff = _FakeHandoffApi(
      onConfirm: (_, _) async {
        if (!confirmationStarted.isCompleted) confirmationStarted.complete();
        await releaseConfirmation.future;
      },
    );
    final container = _container(handoff: handoff, registryStorage: storage);
    final controller = container.read(authControllerProvider.notifier);

    final coldStartRecovery = controller.resumePendingHandoff();
    await confirmationStarted.future;
    final deepLinkRecovery = controller.completeFromDeepLink('unused-code');
    await Future<void>.delayed(Duration.zero);

    expect(handoff.confirmations, hasLength(1));

    releaseConfirmation.complete();
    await Future.wait([coldStartRecovery, deepLinkRecovery]);
    expect(storage.value.pendingHandoff, isNull);
    expect(storage.value.activeDid, 'did:plc:concurrent');
    expect(container.read(authControllerProvider).hasError, isFalse);
  });

  test('Add account completion preserves A and activates new B', () async {
    final boundaryEvents = <String>[];
    final initial = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final registryStorage = _FakeRegistryStorage(initial);
    final handoff = _FakeHandoffApi(
      onExchange: (_) async => PendingHandoff(
        token: 'token-b',
        did: 'did:plc:bob',
        handle: 'bob.test',
        receiptId: '00000000-0000-4000-8000-000000000812',
        confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
      ),
    );
    final container = _container(
      handoff: handoff,
      registryStorage: registryStorage,
      invalidateAccountState: () async => boundaryEvents.add('invalidate'),
    );
    await container.read(sessionRegistryProvider.future);
    container.read(pendingAuthProvider.notifier).startSignIn('bob.test');

    await container
        .read(authControllerProvider.notifier)
        .completeFromDeepLink('token-b');

    final registry = container.read(sessionRegistryProvider).requireValue;
    expect(registry.sessions.keys, {'did:plc:alice', 'did:plc:bob'});
    expect(registry.activeDid, 'did:plc:bob');
    expect(registry.sessions['did:plc:bob']?.token, 'token-b');
    expect(boundaryEvents, ['invalidate']);
    expect(container.read(pendingAuthProvider), isNull);
  });

  test('Add account storage failure preserves the entire A snapshot', () async {
    final initial = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final registryStorage = _FakeRegistryStorage(initial)..failWrites = true;
    final handoff = _FakeHandoffApi(
      onExchange: (_) async => PendingHandoff(
        token: 'token-b',
        did: 'did:plc:bob',
        handle: 'bob.test',
        receiptId: '00000000-0000-4000-8000-000000000813',
        confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
      ),
    );
    final container = _container(
      handoff: handoff,
      registryStorage: registryStorage,
    );
    await container.read(sessionRegistryProvider.future);
    container.read(pendingAuthProvider.notifier).startSignIn('bob.test');

    await container
        .read(authControllerProvider.notifier)
        .completeFromDeepLink('token-b');

    final registry = container.read(sessionRegistryProvider).requireValue;
    expect(registry.toJson(), initial.toJson());
    expect(container.read(authControllerProvider).error, isA<StorageFailure>());
    expect(container.read(pendingAuthProvider), isNotNull);
    expect(handoff.confirmations, isEmpty);
  });

  test(
    'invalid handoff clears pending and leaves storage empty',
    () async {
      final registryStorage = _FakeRegistryStorage(SessionRegistry.empty());
      final handoff = _FakeHandoffApi(
        onExchange: (_) async => throw const ApiBadRequest('invalid_handoff'),
      );
      final container = _container(
        registryStorage: registryStorage,
        handoff: handoff,
      );

      await container.read(authSessionProvider.future);
      container.read(pendingAuthProvider.notifier).startSignIn('a.bsky.social');

      await container
          .read(authControllerProvider.notifier)
          .completeFromDeepLink('tok');

      expect(registryStorage.value.sessions, isEmpty);
      expect(container.read(pendingAuthProvider), isNull);
      expect(
        container.read(authControllerProvider).error,
        isA<SignInTimedOut>(),
      );
    },
  );

  test(
    'confirmed signOut removes only active A and selects retained B',
    () async {
      final events = <String>[];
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
      final registryStorage = _FakeRegistryStorage(initial);
      final container = _container(
        api: _FakeAuthApi(onLogout: () async => events.add('server-logout')),
        registryStorage: registryStorage,
        invalidateAccountState: () async => events.add('invalidate-account'),
        clearSessionPrivateState: () async => events.add('clear-private'),
        resetToHome: () async => events.add('home'),
      );

      await container.read(authSessionProvider.future);
      final result = await container
          .read(authControllerProvider.notifier)
          .signOut();

      expect(events, [
        'server-logout',
        'invalidate-account',
        'clear-private',
        'home',
      ]);
      expect(result?.activeHandle, 'bob.test');
      final registry = container.read(sessionRegistryProvider).requireValue;
      expect(registry.sessions.keys, {'did:plc:bob'});
      expect(registry.activeDid, 'did:plc:bob');
      expect(
        (await container.read(authSessionProvider.future) as SignedIn).did,
        'did:plc:bob',
      );
    },
  );

  test('signOut owns its account client across a pending logout', () async {
    final initial = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final started = Completer<void>();
    final finish = Completer<void>();
    var disposed = false;
    final container = _container(
      registryStorage: _FakeRegistryStorage(initial),
      api: _FakeAuthApi(
        onLogout: () {
          started.complete();
          return finish.future;
        },
      ),
      onAccountClientDispose: () => disposed = true,
    );
    await container.read(authSessionProvider.future);
    final operation = container.read(authControllerProvider.notifier).signOut();
    try {
      await started.future;
      await container.pump();
      expect(
        disposed,
        isFalse,
        reason: 'the pending logout still uses this client',
      );
    } finally {
      finish.complete();
      await operation;
    }
    await container.pump();
    expect(disposed, isTrue, reason: 'operation ownership ends after logout');
    expect(await container.read(authSessionProvider.future), isA<SignedOut>());
  });

  test('confirmed signOut of the last account projects SignedOut', () async {
    final initial = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final container = _container(
      registryStorage: _FakeRegistryStorage(initial),
      api: _FakeAuthApi(),
    );
    await container.read(authSessionProvider.future);

    final result = await container
        .read(authControllerProvider.notifier)
        .signOut();

    expect(result?.activeHandle, isNull);
    expect(await container.read(authSessionProvider.future), isA<SignedOut>());
    expect(
      container.read(sessionRegistryProvider).requireValue.sessions,
      isEmpty,
    );
  });

  test(
    'SIM-UT-002 offline signOut keeps the active account for retry',
    () async {
      final events = <String>[];
      final initial = SessionRegistry.empty().upsertAndActivate(
        token: 't',
        did: 'did:plc:test',
        handle: 'h.test',
      );
      final registryStorage = _FakeRegistryStorage(initial);
      final container = _container(
        registryStorage: registryStorage,
        api: _FakeAuthApi(
          onLogout: () async {
            events.add('server-logout');
            throw const ApiNetworkError('offline');
          },
        ),
        invalidateAccountState: () async => events.add('invalidate-account'),
      );

      await container.read(authSessionProvider.future);
      final result = await container
          .read(authControllerProvider.notifier)
          .signOut();

      final registry = container.read(sessionRegistryProvider).requireValue;
      expect(result, isNull);
      expect(registry.toJson(), initial.toJson());
      expect(registry.activeDid, 'did:plc:test');
      expect(events, ['server-logout']);
      expect(
        container.read(authControllerProvider).error,
        isA<ApiNetworkError>(),
      );
      expect(await container.read(authSessionProvider.future), isA<SignedIn>());
    },
  );
}
