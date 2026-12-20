import 'dart:async';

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
import 'package:craftsky_app/shared/device/device_id_provider.dart';
import 'package:craftsky_app/shared/errors/app_error_mapper.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:flutter/foundation.dart';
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

/// The URL-launch function. Overridable in tests so we don't trigger
/// the real system browser.
typedef AuthUrlLauncher = Future<bool> Function(Uri uri);

final authUrlLauncherProvider = Provider<AuthUrlLauncher>(
  (ref) => (uri) async {
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        uri.scheme == 'https' &&
        oauthHandoffModeForCurrentBuild() == 'verified_link') {
      const channel = MethodChannel('social.craftsky/authentication');
      final started = await channel.invokeMethod<bool>('start', uri.toString());
      if (started != null) return started;
    }
    return await url_launcher.launchUrl(
      uri,
      mode: url_launcher.LaunchMode.externalApplication,
    );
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

  Future<void> signIn({required String handle}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final trimmed = handle.trim().replaceFirst(RegExp('^@'), '');
      if (trimmed.isEmpty) throw const HandleRequired();

      final api = ref.read(authApiClientProvider);
      final LoginResponse response;
      try {
        response = await api.login(handle: trimmed);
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

      if (!ref.mounted) return;
      ref.read(pendingAuthProvider.notifier).startSignIn(trimmed);

      final launched = await ref.read(authUrlLauncherProvider)(
        Uri.parse(response.authUrl),
      );
      if (!launched) {
        if (ref.mounted) ref.read(pendingAuthProvider.notifier).clear();
        throw const BrowserLaunchFailed();
      }
    });
  }

  Future<void> startRegistration() async {
    state = const AsyncLoading();
    var stage = 'registration_request';
    final result = await AsyncValue.guard(() async {
      final registry = await ref.read(sessionRegistryProvider.future);
      if (registry.sessions.length >= SessionRegistry.maxRetainedAccounts) {
        throw const AccountLimitReached();
      }

      final LoginResponse response;
      try {
        response = await ref.read(authApiClientProvider).register();
      } on Object catch (error, stackTrace) {
        final failure = RegistrationFailure.fromStartError(error);
        if (failure != null) {
          throw RegistrationStartFailure(failure, error, stackTrace);
        }
        Error.throwWithStackTrace(error, stackTrace);
      }
      if (!ref.mounted) return;

      stage = 'registration_browser_launch';
      final launcher = ref.read(authUrlLauncherProvider);
      ref.read(pendingAuthProvider.notifier).startRegistration();
      try {
        final launched = await launcher(Uri.parse(response.authUrl));
        if (!launched) throw const BrowserLaunchFailed();
      } on Object catch (error, stackTrace) {
        if (ref.mounted) ref.read(pendingAuthProvider.notifier).clear();
        throw RegistrationStartFailure(
          RegistrationFailure.registrationIncomplete,
          error,
          stackTrace,
        );
      }
    });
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

  Future<void> completeFromDeepLink(String code) async {
    _completedChatLease = null;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final registry = await ref.read(sessionRegistryProvider.future);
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

      if (!ref.mounted) return;
      if (handoff.purpose == HandoffPurpose.blueskyCrossPost &&
          !await _isCurrentBlueskyAttempt(handoff, registry.activeLease)) {
        throw const SignInTimedOut();
      }
      try {
        await ref.read(sessionRegistryProvider.notifier).stageHandoff(handoff);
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
