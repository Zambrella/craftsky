import 'dart:async';

import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/pending_auth_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/providers/project_bluesky_consent_provider.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/browsing/guest_session.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class AuthCompletePage extends ConsumerStatefulWidget {
  const new({this.code, this.error, this.attemptId, super.key});

  final String? code;
  final String? error;
  final String? attemptId;

  @override
  ConsumerState<AuthCompletePage> createState() => _AuthCompletePageState();
}

class _AuthCompletePageState extends ConsumerState<AuthCompletePage> {
  bool get _isBlueskyError =>
      widget.error == 'bluesky_consent_denied' ||
      widget.error == 'bluesky_consent_unavailable';

  @override
  void initState() {
    super.initState();
    if (_isBlueskyError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_returnAfterBlueskyFailure());
      });
      return;
    }
    if (widget.error != null) {
      ref.read(guestSessionProvider).cancelEntry();
      if (RegistrationFailure.fromCallback(widget.error) != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) ref.read(pendingAuthProvider.notifier).clear();
        });
      }
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_complete());
    });
  }

  Future<void> _complete() async {
    final code = widget.code;
    if (code == null || code.isEmpty) return;
    await ref.read(authControllerProvider.notifier).completeFromDeepLink(code);
    if (!mounted) return;
    final completion = ref.read(authControllerProvider);
    if (completion case AsyncError(:final error) when error is SignInTimedOut) {
      // A used link cannot be redeemed again. Only an existing local session
      // authorizes returning to the app; a valid new/add-account code is still
      // exchanged above before we consider this fallback.
      AuthState auth;
      try {
        auth = await ref.read(authSessionProvider.future);
      } on Object {
        // Leave the expired-link action visible if local session lookup fails.
        return;
      }
      if (mounted && auth is SignedIn) {
        context.go(ref.read(guestSessionProvider).returnTo);
      }
    }
  }

  Future<void> _returnAfterBlueskyFailure() async {
    final registry = await ref.read(sessionRegistryProvider.future);
    if (!mounted) return;
    final active = registry.activeLease;
    await ref
        .read(projectBlueskyConsentProvider.notifier)
        .finish(
          source: active,
          current: active,
          attemptId: widget.attemptId,
          authorized: false,
        );
    if (mounted) context.go(ref.read(guestSessionProvider).returnTo);
  }

  void _startFreshRegistration() {
    unawaited(ref.read(authControllerProvider.notifier).startRegistration());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider, (previous, next) {
      if (next.hasError) ref.read(guestSessionProvider).cancelEntry();
      if (widget.error == null &&
          widget.code?.isNotEmpty == true &&
          previous is AsyncLoading<void> &&
          next is AsyncData<void>) {
        final controller = ref.read(authControllerProvider.notifier);
        final chatLease = controller.completedChatLease;
        final active = ref.read(sessionRegistryProvider).value?.activeLease;
        if (chatLease != null && active == chatLease) {
          const ChatInboxRoute().go(context);
        } else {
          if (active != null) ref.read(guestSessionProvider).confirmEntry();
          context.go(ref.read(guestSessionProvider).returnTo);
        }
      }
    });
    final state = ref.watch(authControllerProvider);

    if (_isBlueskyError) {
      return const Scaffold(body: Center(child: StitchProgressIndicator()));
    }

    if (widget.error == 'account_deletion_pending') {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              AppLocalizations.of(context).accountDeletionAlreadyInProgress,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final registrationFailure = RegistrationFailure.fromCallback(widget.error);
    if (registrationFailure != null) {
      return Scaffold(
        body: Center(
          child: _AuthCompleteError(
            error: registrationFailure,
            onRetry: _startFreshRegistration,
          ),
        ),
      );
    }

    if (widget.error != null) {
      return const Scaffold(
        body: Center(
          child: _AuthCompleteError(error: GenericAuthError('unknown')),
        ),
      );
    }

    if (widget.code == null || widget.code!.isEmpty) {
      return Scaffold(
        body: Center(
          child: _AuthCompleteError(
            error: const SignInTimedOut(),
            onSignIn: () => const SignInRoute().go(context),
          ),
        ),
      );
    }

    return Scaffold(
      body: Center(
        child: switch (state) {
          AsyncError(:final error) when error is AuthError =>
            _AuthCompleteError(
              error: error,
              onRetry: error is ServerUnavailable || error is StorageFailure
                  ? _complete
                  : null,
              onSignIn: error is SignInTimedOut
                  ? () => const SignInRoute().go(context)
                  : null,
            ),
          AsyncError(:final error) => _AuthCompleteError(
            error: GenericAuthError(error),
          ),
          _ => const _AuthCompleteLoading(),
        },
      ),
    );
  }
}

class _AuthCompleteLoading extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const StitchProgressIndicator(),
        SizedBox(height: spacing.sp4),
        Text(l10n.authCompleteSigningIn),
      ],
    );
  }
}

class _AuthCompleteError extends StatelessWidget {
  const new({required this.error, this.onRetry, this.onSignIn});

  final Object error;
  final VoidCallback? onRetry;
  final VoidCallback? onSignIn;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    final message = switch (error) {
      RegistrationFailure.canceled => l10n.authRegistrationCanceledError,
      RegistrationFailure.providerUnavailable =>
        l10n.authRegistrationProviderUnavailableError,
      RegistrationFailure.registrationIncomplete =>
        l10n.authRegistrationIncompleteError,
      SignInTimedOut() => l10n.authCompleteTimedOutError,
      StorageFailure() => l10n.authCompleteStorageError,
      _ => l10n.authCompleteGenericError,
    };

    return Padding(
      padding: EdgeInsets.all(spacing.sp5),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(message, textAlign: TextAlign.center),
          if (onRetry case final retry?) ...[
            SizedBox(height: spacing.sp4),
            TextButton(onPressed: retry, child: Text(l10n.retryButton)),
          ],
          if (onSignIn case final signIn?) ...[
            SizedBox(height: spacing.sp4),
            FilledButton(
              onPressed: signIn,
              child: Text(l10n.authCompleteSignInAgain),
            ),
          ],
        ],
      ),
    );
  }
}

/// Stand-in for non-AuthError failures so the switch stays exhaustive.
class GenericAuthError implements Exception {
  const new(this.cause);
  final Object cause;
}
