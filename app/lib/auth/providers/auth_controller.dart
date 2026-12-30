import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:craftsky_app/auth/data/oauth_handoff_mode.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/models/pending_handoff.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/account_boundary_provider.dart';
import 'package:craftsky_app/auth/providers/auth_api_client_provider.dart';
import 'package:craftsky_app/auth/providers/handoff_api_client_provider.dart';
import 'package:craftsky_app/auth/providers/pending_auth_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    hide SessionRegistry;
import 'package:craftsky_app/projects/providers/project_bluesky_consent_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/models/login_response.dart';
import 'package:craftsky_app/shared/browsing/guest_session.dart';
import 'package:craftsky_app/shared/device/device_id_provider.dart';
import 'package:craftsky_app/shared/errors/app_error_mapper.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart' as url_launcher;

part 'auth_controller.g.dart';

class SignOutResult {
  const new _({this.activeHandle});

  const new signedOut() : this._();

  const new switchedTo(String handle) : this._(activeHandle: handle);

  final String? activeHandle;

  @override
  String toString() => 'SignOutResult(<redacted>)';
}

final _log = Logger('AuthController');

enum AuthLaunch { completed, external, cancelled, failed }

enum AuthPurpose { signIn, registration, messaging, bluesky, deletion }

final class AuthRequest {
  const new({
    required this.uri,
    required this.mode,
    required this.purpose,
    this.jobId,
  });
  final Uri uri;
  final String mode;
  final AuthPurpose purpose;
  final String? jobId;
}

typedef AuthUrlLauncher = Future<AuthLaunch> Function(AuthRequest request);

const _channel = MethodChannel('social.craftsky/authentication');

typedef AuthRouterReady = Future<void> Function(
  Future<void> Function(String jobId) cancelDeletion,
);

// A recreated Android activity has no pending MethodChannel reply. Install
// the receiver before releasing buffered results to the mounted router.
final authRouterReadyProvider = Provider<AuthRouterReady>((ref) {
  ref.onDispose(() => _channel.setMethodCallHandler(null));
  return (cancelDeletion) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'restoredOutcome') throw MissingPluginException();
      final args = call.arguments;
      if (args is! Map<Object?, Object?>) return;
      final id = args['attempt'];
      final outcome = args['outcome'];
      final purpose = AuthPurpose.values
          .where((p) => p.name == args['purpose'])
          .firstOrNull;
      if (id is! String ||
          id.isEmpty ||
          purpose == null ||
          (outcome != 'cancelled' && outcome != 'failed')) {
        return;
      }
      final registry = await ref.read(sessionRegistryProvider.future);
      if (purpose == AuthPurpose.deletion) {
        if (registry.pendingAccountDeletion?.jobId != id) return;
        await cancelDeletion(id);
      } else {
        if (registry.mobileAttempt != id || registry.pendingHandoff != null) {
          return;
        }
        await ref
            .read(sessionRegistryProvider.notifier)
            .abandonMobileAttempt(id);
      }
      if (outcome == 'failed') {
        ref.read(authBrowserProvider)._retryExternally.add(purpose);
      }
    });
    await _channel.invokeMethod<void>('routerReady');
  };
});

// Decide before creating the server request. A consumed PAR URL must never
// be relaunched after an asynchronous session failure.
class AuthBrowser {
  new({this.mobile = true, this.openExternal = _external});
  final Future<bool> Function(Uri) openExternal;
  static Future<bool> _external(Uri uri) => url_launcher.launchUrl(
    uri,
    mode: url_launcher.LaunchMode.externalApplication,
  );
  final bool mobile;
  final _retryExternally = <AuthPurpose>{};
  bool _active = false;

  Future<String> mode(AuthPurpose purpose) async {
    final fallback = oauthHandoffModeForCurrentBuild();
    if (!mobile ||
        fallback != 'verified_link' ||
        _retryExternally.contains(purpose)) {
      return fallback;
    }
    try {
      if (await _channel.invokeMethod<bool>('supported') == true) {
        return 'native_session';
      }
    } on MissingPluginException {
      return fallback;
    } on PlatformException {
      return fallback;
    }
    return fallback;
  }

  Future<AuthLaunch> launch(
    AuthRequest request, {
    required String attempt,
    Future<void> Function()? prepare,
  }) async {
    if (_active) return AuthLaunch.failed;
    _active = true;
    try {
      try {
        await prepare?.call();
      } on SessionRegistryStorageException {
        return AuthLaunch.failed;
      } on CapabilityHandoffSourceUnavailable {
        return AuthLaunch.failed;
      }
      if (request.mode != 'native_session') {
        final opened = await openExternal(request.uri);
        if (opened) _retryExternally.remove(request.purpose);
        return opened ? AuthLaunch.external : AuthLaunch.failed;
      }
      final outcome = await _channel.invokeMethod<String>('start', {
        'url': request.uri.toString(),
        'purpose': request.purpose.name,
        'attempt': attempt,
        'path': request.purpose == AuthPurpose.deletion
            ? '/account-deletion/reauth-complete'
            : '/auth/complete',
      });
      if (outcome == 'completed') return AuthLaunch.completed;
      if (outcome == 'cancelled') return AuthLaunch.cancelled;
      _retryExternally.add(request.purpose);
      return AuthLaunch.failed;
    } on PlatformException {
      _retryExternally.add(request.purpose);
      return AuthLaunch.failed;
    } finally {
      _active = false;
    }
  }
}

final authBrowserProvider = Provider<AuthBrowser>(
  (ref) => AuthBrowser(mobile: Platform.isAndroid || Platform.isIOS),
);
final authUrlLauncherProvider = Provider<AuthUrlLauncher>(
  (ref) {
    final browser = ref.watch(authBrowserProvider);
    return (request) async {
      // Deletion already has its own durable, owner-bound job ID.
      if (request.purpose == AuthPurpose.deletion) {
        final jobId = request.jobId;
        if (jobId == null || jobId.isEmpty) return AuthLaunch.failed;
        return await browser.launch(request, attempt: jobId);
      }
      final par = request.uri.queryParameters['request_uri'];
      if (par == null || par.isEmpty) return AuthLaunch.failed;
      final id = base64Url
          .encode(sha256.convert(utf8.encode(par)).bytes)
          .replaceAll('=', '');
      await ref.read(sessionRegistryProvider.future);
      final registry = ref.read(sessionRegistryProvider.notifier);
      var prepared = false;
      final result = await browser.launch(
        request,
        attempt: id,
        prepare: () async {
          await registry.beginMobileAttempt(id);
          prepared = true;
        },
      );
      if (prepared &&
          (result == AuthLaunch.cancelled || result == AuthLaunch.failed)) {
        await registry.abandonMobileAttempt(id);
      }
      return result;
    };
  },
);

/// Sign-in / sign-out orchestrator.
@Riverpod(keepAlive: true)
class AuthController extends _$AuthController {
  ActiveAccountLease? _completedChatLease;
  // One-shot handoff result read by the auth-completion listener, which checks
  // the active lease before navigating. Reactive loading/error UI uses state.
  // ignore: riverpod_lint/avoid_public_notifier_properties
  ActiveAccountLease? get completedChatLease => _completedChatLease;
  String? _confirmingReceiptId;
  Future<void>? _confirmationOperation;

  @override
  FutureOr<void> build() => null;

  // A callback can reach the router before the native method reply. Only
  // the latest operation may publish state or clear pending UI.
  int _operation = 0;

  // Retire the previous browser attempt before the new API request. An
  // already-staged receipt must still finish through durable recovery.
  Future<void> _retireBrowserAttempt() async {
    final registry = ref.read(sessionRegistryProvider).value;
    final previous = registry?.mobileAttempt;
    if (previous == null) return;
    await ref
        .read(sessionRegistryProvider.notifier)
        .abandonMobileAttempt(previous);
  }

  Future<void> signIn({required String handle}) async {
    final operation = ++_operation;
    state = const AsyncLoading();
    final result = await AsyncValue.guard<void>(() async {
      final trimmed = handle.trim().replaceFirst(RegExp('^@'), '');
      if (trimmed.isEmpty) throw const HandleRequired();

      await _retireBrowserAttempt();
      if (!ref.mounted || operation != _operation) return;
      final api = ref.read(authApiClientProvider);
      final mode = await ref.read(authBrowserProvider).mode(AuthPurpose.signIn);
      final LoginResponse response;
      try {
        response = await api.login(handle: trimmed, handoffMode: mode);
      } on ApiException catch (e, stackTrace) {
        throw switch (e) {
          ApiBadRequest(code: 'handle_required') => const HandleRequired(),
          ApiBadRequest() => const InvalidHandle(),
          ApiNetworkError() ||
          ApiServerError() ||
          ApiUnauthorized() ||
          ApiCanceled() => ServerUnavailable(cause: e, stackTrace: stackTrace),
        };
      }

      if (!ref.mounted || operation != _operation) return;
      ref.read(pendingAuthProvider.notifier).startSignIn(trimmed);

      final launched = await ref.read(authUrlLauncherProvider)(
        AuthRequest(
          uri: Uri.parse(response.authUrl),
          mode: mode,
          purpose: AuthPurpose.signIn,
        ),
      );
      if (!ref.mounted || operation != _operation) return;
      if (launched == AuthLaunch.cancelled || launched == AuthLaunch.failed) {
        ref.read(guestSessionProvider).cancelEntry();
        if (ref.mounted) ref.read(pendingAuthProvider.notifier).clear();
        if (launched == AuthLaunch.failed) throw const BrowserLaunchFailed();
      }
    });
    if (ref.mounted && operation == _operation) state = result;
  }

  Future<void> startRegistration() async {
    final operation = ++_operation;
    state = const AsyncLoading();
    var stage = 'registration_request';
    final result = await AsyncValue.guard(() async {
      final registry = await ref.read(sessionRegistryProvider.future);
      if (registry.sessions.length >= SessionRegistry.maxRetainedAccounts) {
        throw const AccountLimitReached();
      }

      await _retireBrowserAttempt();
      if (!ref.mounted || operation != _operation) return;
      final mode = await ref
          .read(authBrowserProvider)
          .mode(AuthPurpose.registration);
      if (!ref.mounted) return;
      final LoginResponse response;
      try {
        response = await ref
            .read(authApiClientProvider)
            .register(handoffMode: mode);
      } on Object catch (error, stackTrace) {
        final failure = RegistrationFailure.fromStartError(error);
        if (failure != null) {
          throw RegistrationStartFailure(failure, error, stackTrace);
        }
        Error.throwWithStackTrace(error, stackTrace);
      }
      if (!ref.mounted || operation != _operation) return;

      stage = 'registration_browser_launch';
      final launcher = ref.read(authUrlLauncherProvider);
      ref.read(pendingAuthProvider.notifier).startRegistration();
      try {
        final launched = await launcher(
          AuthRequest(
            uri: Uri.parse(response.authUrl),
            mode: mode,
            purpose: AuthPurpose.registration,
          ),
        );
        if (!ref.mounted || operation != _operation) return;
        if (launched == AuthLaunch.cancelled) {
          ref.read(guestSessionProvider).cancelEntry();
          ref.read(pendingAuthProvider.notifier).clear();
        }
        if (launched == AuthLaunch.failed) throw const BrowserLaunchFailed();
      } on Object catch (error, stackTrace) {
        if (ref.mounted) ref.read(pendingAuthProvider.notifier).clear();
        throw RegistrationStartFailure(
          RegistrationFailure.registrationIncomplete,
          error,
          stackTrace,
        );
      }
    });
    if (!ref.mounted || operation != _operation) return;
    if (result case AsyncError(:final error)
        when error is RegistrationStartFailure) {
      withFailureDiagnosticContext(
        error,
        ReportContext(
          feature: 'Auth',
          operation: 'auth.register',
          classification: 'auth.registration.failed',
          safeDiagnostics: {
            ...AppErrorMapper.map(error).safeDiagnostics,
            'failureStage': stage,
          },
        ),
        () => state = result,
      );
    } else {
      state = result;
    }
  }

  final _redemptions = <String, Future<void>>{};
  Future<void> completeFromDeepLink(String code) => _redemptions.putIfAbsent(
    code,
    () => _redeem(code).whenComplete(() {
      unawaited(_redemptions.remove(code));
    }),
  );

  Future<void> _redeem(String code) async {
    final registry = await ref.read(sessionRegistryProvider.future);
    if (!ref.mounted || !registry.acceptsCode(code)) return;
    final operation = ++_operation;
    _completedChatLease = null;
    state = const AsyncLoading();
    final result = await AsyncValue.guard<void>(() async {
      final storedHandoff = registry.pendingHandoff;
      if (storedHandoff != null) {
        await _confirmStoredHandoff(storedHandoff);
        if (ref.mounted) ref.read(pendingAuthProvider.notifier).clear();
        return;
      }

      // Resolve the stable installation ID before redemption. The anonymous
      // handoff Dio attaches the same value to exchange and confirmation.
      await ref.read(deviceIdProvider.future);
      if (!ref.mounted) return;

      final api = ref.read(handoffApiClientProvider);
      final PendingHandoff handoff;
      try {
        handoff = await api.exchange(code: code);
      } on ApiException catch (error, stackTrace) {
        if (!ref.mounted || operation != _operation) return;
        switch (error) {
          case ApiBadRequest(code: 'invalid_handoff'):
            ref.read(pendingAuthProvider.notifier).clear();
            throw const SignInTimedOut();
          case ApiNetworkError() || ApiServerError() || ApiCanceled():
            throw ServerUnavailable(cause: error, stackTrace: stackTrace);
          default:
            rethrow;
        }
      }

      if (!ref.mounted || operation != _operation) return;
      if (handoff.purpose == HandoffPurpose.blueskyCrossPost &&
          !await _isCurrentBlueskyAttempt(handoff, registry.activeLease)) {
        throw const SignInTimedOut();
      }
      try {
        await ref
            .read(sessionRegistryProvider.notifier)
            .stageHandoff(handoff, code: code);
      } on CapabilityHandoffSourceUnavailable {
        throw const SignInTimedOut();
      } on SessionRegistryStorageException catch (error, stackTrace) {
        _log.warning(
          DiagnosticMessage(
            'pending handoff storage failed',
            context: ReportContext(
              feature: 'AuthController',
              operation: 'auth.handoff',
              classification: 'storage.unavailable',
              safeDiagnostics: const {'failureStage': 'handoff_stage_storage'},
              workflow: handoff.purpose.isCapability
                  ? PrivateOperationalFailureContext(
                      accountDid: handoff.did.value,
                    )
                  : PublicRecordContext(actorDid: handoff.did),
            ),
          ),
          error,
          stackTrace,
        );
        throw StorageFailure(error, stackTrace: stackTrace);
      } on AccountLimitReached {
        rethrow;
      } on Object catch (error, stackTrace) {
        _log.warning(
          DiagnosticMessage(
            'pending handoff mutation failed',
            context: ReportContext(
              feature: 'AuthController',
              operation: 'auth.handoff',
              classification: 'storage.unavailable',
              safeDiagnostics: const {'failureStage': 'handoff_stage_mutation'},
              workflow: handoff.purpose.isCapability
                  ? PrivateOperationalFailureContext(
                      accountDid: handoff.did.value,
                    )
                  : PublicRecordContext(actorDid: handoff.did),
            ),
          ),
          error,
          stackTrace,
        );
        throw StorageFailure(error, stackTrace: stackTrace);
      }
      if (!ref.mounted) return;
      ref.read(pendingAuthProvider.notifier).clear();
      await _confirmStoredHandoff(handoff);
    });
    if (ref.mounted && operation == _operation) state = result;
  }

  /// Retries confirmation of an already durable receipt. A lost confirmation
  /// response or process restart therefore cannot strand an active server
  /// session outside the local registry.
  Future<void> resumePendingHandoff() async {
    _completedChatLease = null;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final registry = await ref.read(sessionRegistryProvider.future);
      final pending = registry.pendingHandoff;
      if (pending == null) return;
      await ref.read(deviceIdProvider.future);
      if (!ref.mounted) return;
      await _confirmStoredHandoff(pending);
    });
  }

  Future<void> _confirmStoredHandoff(PendingHandoff handoff) {
    final inFlight = _confirmationOperation;
    if (inFlight != null && _confirmingReceiptId == handoff.receiptId) {
      return inFlight;
    }

    final operation = _runHandoffConfirmation(handoff);
    _confirmingReceiptId = handoff.receiptId;
    _confirmationOperation = operation;
    unawaited(
      operation.then<void>(
        (_) => _clearConfirmationOperation(operation),
        onError: (Object _, StackTrace _) =>
            _clearConfirmationOperation(operation),
      ),
    );
    return operation;
  }

  void _clearConfirmationOperation(Future<void> operation) {
    if (!identical(_confirmationOperation, operation)) return;
    _confirmationOperation = null;
    _confirmingReceiptId = null;
  }

  Future<void> _runHandoffConfirmation(PendingHandoff handoff) async {
    final sourceLease = ref
        .read(sessionRegistryProvider)
        .requireValue
        .activeLease;
    if (handoff.purpose.isCapability) {
      try {
        ref
            .read(sessionRegistryProvider)
            .requireValue
            .handoffForConfirmation(handoff.receiptId);
        if (handoff.purpose == HandoffPurpose.blueskyCrossPost &&
            !await _isCurrentBlueskyAttempt(handoff, sourceLease)) {
          throw const CapabilityHandoffSourceUnavailable();
        }
      } on CapabilityHandoffSourceUnavailable {
        await ref
            .read(sessionRegistryProvider.notifier)
            .discardHandoff(handoff.receiptId);
        throw const SignInTimedOut();
      }
    }
    final api = ref.read(handoffApiClientProvider);
    try {
      await api.confirm(token: handoff.token, receiptId: handoff.receiptId);
    } on ApiException catch (error, stackTrace) {
      switch (error) {
        case ApiBadRequest(code: 'invalid_handoff') || ApiUnauthorized():
          await ref
              .read(sessionRegistryProvider.notifier)
              .discardHandoff(handoff.receiptId);
          throw const SignInTimedOut();
        case ApiNetworkError() || ApiServerError() || ApiCanceled():
          throw ServerUnavailable(cause: error, stackTrace: stackTrace);
        default:
          rethrow;
      }
    }
    if (!ref.mounted) return;

    try {
      final isBlueskyConsent =
          handoff.purpose == HandoffPurpose.blueskyCrossPost;
      if (isBlueskyConsent &&
          !await _isCurrentBlueskyAttempt(handoff, sourceLease)) {
        throw const CapabilityHandoffSourceUnavailable();
      }
      final current = ref.read(sessionRegistryProvider).requireValue;
      await ref
          .read(sessionRegistryProvider.notifier)
          .confirmHandoff(
            handoff.receiptId,
            expectedActiveLease: isBlueskyConsent ? sourceLease : null,
            beforePublish:
                current.sessions.isEmpty ||
                    (handoff.purpose == HandoffPurpose.chat &&
                        current.activeDid != handoff.did)
                ? null
                : ref.read(accountStateInvalidatorProvider),
          );
      if (ref.mounted && handoff.purpose.isCapability) {
        final confirmed = ref.read(sessionRegistryProvider).requireValue;
        final lease = confirmed.activeLease;
        if (lease != null &&
            lease.session.account.did == handoff.did &&
            confirmed.sessions[handoff.did]?.token == handoff.token) {
          if (handoff.purpose == HandoffPurpose.chat) {
            _completedChatLease = lease;
          } else {
            await ref
                .read(projectBlueskyConsentProvider.notifier)
                .finish(
                  source: sourceLease,
                  current: lease,
                  attemptId: handoff.attemptId,
                  authorized: true,
                );
          }
        }
      }
    } on CapabilityHandoffSourceUnavailable {
      await ref
          .read(sessionRegistryProvider.notifier)
          .discardHandoff(handoff.receiptId);
      throw const SignInTimedOut();
    } on SessionRegistryStorageException catch (error, stackTrace) {
      _log.warning(
        DiagnosticMessage(
          'confirmed handoff storage failed',
          context: ReportContext(
            feature: 'AuthController',
            operation: 'auth.handoff',
            classification: 'storage.unavailable',
            safeDiagnostics: const {'failureStage': 'handoff_confirm_storage'},
            workflow: handoff.purpose.isCapability
                ? PrivateOperationalFailureContext(
                    accountDid: handoff.did.value,
                  )
                : PublicRecordContext(actorDid: handoff.did),
          ),
        ),
        error,
        stackTrace,
      );
      throw StorageFailure(error, stackTrace: stackTrace);
    } on AccountLimitReached {
      rethrow;
    } on Object catch (error, stackTrace) {
      _log.warning(
        DiagnosticMessage(
          'confirmed handoff mutation failed',
          context: ReportContext(
            feature: 'AuthController',
            operation: 'auth.handoff',
            classification: 'storage.unavailable',
            safeDiagnostics: const {'failureStage': 'handoff_confirm_mutation'},
            workflow: handoff.purpose.isCapability
                ? PrivateOperationalFailureContext(
                    accountDid: handoff.did.value,
                  )
                : PublicRecordContext(actorDid: handoff.did),
          ),
        ),
        error,
        stackTrace,
      );
      throw StorageFailure(error, stackTrace: stackTrace);
    }
  }

  Future<bool> _isCurrentBlueskyAttempt(
    PendingHandoff handoff,
    ActiveAccountLease? source,
  ) async {
    if (source?.session.account.did != handoff.did) return false;
    final matches = await ref
        .read(projectBlueskyConsentProvider.notifier)
        .matches(source, handoff.attemptId);
    return matches &&
        ref.mounted &&
        ref.read(sessionRegistryProvider).value?.activeLease == source;
  }

  Future<SignOutResult?> signOut() async {
    SignOutResult? result;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final registry = await ref.read(sessionRegistryProvider.future);
      final lease = registry.activeLease?.session;
      if (lease == null) return;
      try {
        final target = accountAuthApiClientProvider(lease.account);
        // This operation has no widget watching the account-scoped client.
        // Own it until the request completes so auto-disposal cannot close Dio.
        final subscription = ref.listen(target, (_, _) {});
        try {
          final api = await ref.read(target.future);
          await api.logout();
        } finally {
          subscription.close();
        }
      } on ApiUnauthorized {
        // The server has already made this credential unusable, which is an
        // authoritative confirmation that local removal is safe.
      } on ApiException catch (error, stackTrace) {
        _log.warning(
          'logout was not confirmed; retaining the account for retry',
          error,
          stackTrace,
        );
        rethrow;
      }
      await ref.read(accountStateInvalidatorProvider)();
      await ref.read(accountSessionPrivateStateCleanerProvider)(lease);
      await ref.read(sessionRegistryProvider.notifier).removeConfirmed(lease);
      final next = ref.read(sessionRegistryProvider).requireValue;
      final activeDid = next.activeDid;
      if (activeDid == null) {
        result = const SignOutResult.signedOut();
      } else {
        result = SignOutResult.switchedTo(
          next.sessions[activeDid]!.handle.value,
        );
        await ref.read(accountHomeResetProvider)();
      }
    });
    return state.hasError ? null : result;
  }
}
