import 'dart:async';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/pages/auth_complete_page.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/providers/project_bluesky_consent_provider.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/auth_session_fakes.dart';

class _FakeAuthController extends AuthController {
  new({required this.onComplete, this.onStartRegistration, this.chatLease});
  final ActiveAccountLease? chatLease;
  @override
  ActiveAccountLease? get completedChatLease => chatLease;
  final Future<void> Function(String code) onComplete;
  final Future<void> Function()? onStartRegistration;

  @override
  FutureOr<void> build() => null;

  @override
  Future<void> completeFromDeepLink(String code) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      if (chatLease != null) await ref.read(sessionRegistryProvider.future);
      await onComplete(code);
    });
  }

  @override
  Future<void> startRegistration() =>
      onStartRegistration?.call() ?? Future.value();
}

Future<GoRouter> _pumpCompletionRouter(
  WidgetTester tester, {
  required Future<void> Function(String code) onComplete,
  required bool signedIn,
  String? code = 'code-123',
  String? error,
  String? attemptId,
  SessionRegistry? registry,
  ActiveAccountLease? completedChatLease,
}) async {
  final router = GoRouter(
    initialLocation: '/auth/complete',
    routes: [
      GoRoute(
        path: '/auth/complete',
        builder: (context, state) => AuthCompletePage(
          code: code,
          error: error,
          attemptId: attemptId,
        ),
      ),
      GoRoute(
        path: '/messages',
        builder: (context, state) => const Scaffold(body: Text('Messages')),
      ),
      GoRoute(
        path: '/feed',
        builder: (context, state) => const Scaffold(body: Text('Feed')),
      ),
      GoRoute(
        path: '/sign-in',
        builder: (context, state) => const Scaffold(body: Text('Sign-in page')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (registry != null)
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
        authControllerProvider.overrideWith(
          () => _FakeAuthController(
            onComplete: onComplete,
            chatLease: completedChatLease,
          ),
        ),
        authSessionProvider.overrideWith(
          signedIn ? SignedInAuthSession.new : SignedOutAuthSession.new,
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  return router;
}

void main() {
  testWidgets('AT-005 returns from declined Bluesky consent with sharing off', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    const attemptId = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
    final registry = SessionRegistry.empty().upsertAndActivate(
      token: 'synthetic',
      did: 'did:plc:test',
      handle: 'test.test',
    );
    final active = registry.activeLease!;
    final beforeBrowser = ProviderContainer();
    await beforeBrowser
        .read(projectBlueskyConsentProvider.notifier)
        .begin(
          draftId: 'saved-project',
          revision: 3,
          source: active,
          attemptId: attemptId,
        );
    beforeBrowser.dispose();

    final router = await _pumpCompletionRouter(
      tester,
      signedIn: true,
      registry: registry,
      code: null,
      error: 'bluesky_consent_denied',
      attemptId: attemptId,
      onComplete: (_) async => fail('Denial cannot exchange a code'),
    );
    addTearDown(router.dispose);
    await tester.pumpAndSettle();

    final resumed = ProviderScope.containerOf(tester.element(find.text('Feed')))
        .read(projectBlueskyConsentProvider);
    expect(resumed?.draftId, 'saved-project');
    expect(resumed?.revision, 3);
    expect(resumed?.lease, active);
    expect(resumed?.authorized, isFalse);
  });

  for (final stale in [false, true]) {
    testWidgets(
      'IT-015 consent returns only the exact active chat owner stale=$stale',
      (tester) async {
        final registry = SessionRegistry.empty().upsertAndActivate(
          token: 'synthetic',
          did: 'did:plc:test',
          handle: 'test.test',
        );
        final lease = registry.activeLease!;
        final completed = stale
            ? ActiveAccountLease(
                session: lease.session,
                activationGeneration: lease.activationGeneration + 1,
              )
            : lease;
        final router = await _pumpCompletionRouter(
          tester,
          signedIn: true,
          registry: registry,
          completedChatLease: completed,
          onComplete: (_) async {},
        );
        addTearDown(router.dispose);
        await tester.pumpAndSettle();
        expect(
          router.routeInformationProvider.value.uri.path,
          stale ? '/feed' : '/messages',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('reopening a used link returns an existing session to the app', (
    tester,
  ) async {
    final seen = <String>[];
    final router = await _pumpCompletionRouter(
      tester,
      signedIn: true,
      onComplete: (code) async {
        seen.add(code);
        throw const SignInTimedOut();
      },
    );
    addTearDown(router.dispose);

    await tester.pumpAndSettle();

    expect(seen, ['code-123']);
    expect(router.routeInformationProvider.value.uri.path, '/feed');
    expect(find.text('Feed'), findsOneWidget);
    expect(find.text('Sign in again'), findsNothing);
  });

  testWidgets('an expired link without a session offers a fresh sign-in', (
    tester,
  ) async {
    final seen = <String>[];
    final router = await _pumpCompletionRouter(
      tester,
      signedIn: false,
      onComplete: (code) async {
        seen.add(code);
        throw const SignInTimedOut();
      },
    );
    addTearDown(router.dispose);

    await tester.pumpAndSettle();
    expect(seen, ['code-123']);
    expect(
      find.textContaining('already been used or has expired'),
      findsOneWidget,
    );

    await tester.tap(find.text('Sign in again'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/sign-in');
  });

  testWidgets('a valid add-account link is exchanged even when signed in', (
    tester,
  ) async {
    final seen = <String>[];
    final router = await _pumpCompletionRouter(
      tester,
      signedIn: true,
      onComplete: (code) async => seen.add(code),
    );
    addTearDown(router.dispose);

    await tester.pumpAndSettle();
    expect(seen, ['code-123']);
    expect(router.routeInformationProvider.value.uri.path, '/feed');
  });

  testWidgets('a transient failure stays retryable even when signed in', (
    tester,
  ) async {
    final seen = <String>[];
    final retryInProgress = Completer<void>();
    final router = await _pumpCompletionRouter(
      tester,
      signedIn: true,
      onComplete: (code) async {
        seen.add(code);
        if (seen.length == 1) throw const ServerUnavailable();
        await retryInProgress.future;
      },
    );
    addTearDown(router.dispose);

    await tester.pump();
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.path, '/auth/complete');
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(seen, ['code-123', 'code-123']);
  });

  testWidgets('calls completeFromDeepLink with the browser code on init', (
    tester,
  ) async {
    final seen = <String>[];
    final neverCompletes = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(
              onComplete: (t) async {
                seen.add(t);
                await neverCompletes.future;
              },
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AuthCompletePage(code: 'code-123'),
        ),
      ),
    );
    await tester.pump(); // one frame for addPostFrameCallback
    expect(seen, ['code-123']);
  });

  testWidgets('renders spinner by default', (tester) async {
    final neverCompletes = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(
              onComplete: (_) => neverCompletes.future,
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AuthCompletePage(code: 'code'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(StitchProgressIndicator), findsOneWidget);
    expect(find.text('Signing in…'), findsOneWidget);
  });

  testWidgets('retries a transient handoff failure with the same code', (
    tester,
  ) async {
    final seen = <String>[];
    final retryInProgress = Completer<void>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(
              onComplete: (code) async {
                seen.add(code);
                if (seen.length == 1) throw const ServerUnavailable();
                await retryInProgress.future;
              },
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AuthCompletePage(code: 'retry-code'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(); // allow AsyncError to propagate
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();

    expect(seen, ['retry-code', 'retry-code']);
  });

  testWidgets(
    'UT-008 renders bounded outcomes and retries only with fresh registration',
    (tester) async {
      const outcomes = {
        'canceled': 'Account creation was canceled.',
        'providerUnavailable': 'Bluesky is temporarily unavailable.',
        'registrationIncomplete':
            "We couldn't verify or complete account creation.",
      };

      for (final MapEntry(key: code, value: message) in outcomes.entries) {
        final completedCodes = <String>[];
        var registrationStarts = 0;
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(code),
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthController(
                  onComplete: (value) async => completedCodes.add(value),
                  onStartRegistration: () async {
                    registrationStarts++;
                  },
                ),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: AuthCompletePage(
                code: 'must-not-exchange',
                error: code,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining(message), findsOneWidget, reason: code);
        expect(find.text(code), findsNothing);
        expect(completedCodes, isEmpty);
        expect(registrationStarts, 0);
        expect(find.text('Retry'), findsOneWidget);

        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Retry'))
            .onPressed!();
        await tester.pump();

        expect(registrationStarts, 1);
        expect(completedCodes, isEmpty);
        expect(tester.takeException(), isNull);
      }

      const internalValue = 'issuer-token-lifecycle-secret';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(onComplete: (_) async {}),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AuthCompletePage(error: internalValue),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining(internalValue), findsNothing);
      expect(find.text('Retry'), findsNothing);
    },
  );

  testWidgets('a callback without a code fails closed without exchanging', (
    tester,
  ) async {
    final seen = <String>[];
    final router = await _pumpCompletionRouter(
      tester,
      signedIn: false,
      code: null,
      onComplete: (code) async => seen.add(code),
    );
    addTearDown(router.dispose);

    await tester.pump();
    expect(seen, isEmpty);
    expect(
      find.textContaining(
        'already been used or has expired',
        findRichText: true,
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Sign in again'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/sign-in');
  });

  testWidgets('renders a coarse pending-deletion outcome without signing in', (
    tester,
  ) async {
    final seen = <String>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthController(
              onComplete: (token) async => seen.add(token),
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: AuthCompletePage(error: 'account_deletion_pending'),
        ),
      ),
    );

    await tester.pump();
    expect(seen, isEmpty);
    expect(find.textContaining('already in progress'), findsOneWidget);
  });
}

class _RegistryStorage implements SessionRegistryStorage {
  new(this.value);
  SessionRegistry value;
  @override
  Future<SessionRegistry> read() async => value;
  @override
  Future<void> write(SessionRegistry value) async {
    this.value = value;
  }
}
