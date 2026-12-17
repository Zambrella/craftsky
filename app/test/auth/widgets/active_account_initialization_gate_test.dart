import 'dart:async';

import 'package:craftsky_app/account_eligibility/data/account_eligibility_repository.dart';
import 'package:craftsky_app/account_eligibility/models/account_eligibility_status.dart';
import 'package:craftsky_app/account_eligibility/providers/account_eligibility_provider.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/auth/widgets/account_switcher_content.dart';
import 'package:craftsky_app/auth/widgets/active_account_initialization_gate.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/data/language_preferences_repository.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_repository_provider.dart';
import 'package:craftsky_app/onboarding/data/onboarding_repository.dart';
import 'package:craftsky_app/onboarding/models/onboarding_completion.dart';
import 'package:craftsky_app/onboarding/providers/onboarding_repository_provider.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/messaging/scaffold_messenger_impl.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

final class _RegistryStorage implements SessionRegistryStorage {
  new(this.value);

  SessionRegistry value;

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

final class _PreferencesRepository implements LanguagePreferencesRepository {
  new(this.loaded);

  final Future<LanguagePreferences> loaded;

  @override
  Future<LanguagePreferences> initialize(
    LanguagePreferences proposal,
  ) => loaded;

  @override
  Future<LanguagePreferences> load() => loaded;

  @override
  Future<LanguagePreferences> replace(
    LanguagePreferences preferences,
  ) async => preferences;
}

final class _RetryPreferencesRepository
    implements LanguagePreferencesRepository {
  new(this.loadPreferences);

  final Future<LanguagePreferences> Function() loadPreferences;

  @override
  Future<LanguagePreferences> initialize(
    LanguagePreferences proposal,
  ) => loadPreferences();

  @override
  Future<LanguagePreferences> load() => loadPreferences();

  @override
  Future<LanguagePreferences> replace(
    LanguagePreferences preferences,
  ) async => preferences;
}

final class _RecordingAuthController extends AuthController {
  @visibleForTesting
  int signOutCalls = 0;

  @override
  FutureOr<void> build() => null;

  @override
  Future<SignOutResult?> signOut() async {
    signOutCalls++;
    return const SignOutResult.signedOut();
  }
}

final class _OnboardingRepository implements OnboardingRepository {
  const new();
  @override
  Future<OnboardingCompletion> readStatus() async =>
      const OnboardingCompletion(completed: false);
  @override
  Future<OnboardingCompletion> complete({
    required bool meetsMinimumAge,
    required String policyVersion,
  }) async => const OnboardingCompletion(completed: true);
}

final class _RetryOnboardingRepository implements OnboardingRepository {
  int readAttempts = 0;

  @override
  Future<OnboardingCompletion> readStatus() async {
    readAttempts++;
    if (readAttempts == 1) throw StateError('status unavailable');
    return const OnboardingCompletion(completed: false);
  }

  @override
  Future<OnboardingCompletion> complete({
    required bool meetsMinimumAge,
    required String policyVersion,
  }) async => const OnboardingCompletion(completed: true);
}

// Inferred as Riverpod's internal override type, which is not publicly
// exported.
// ignore: specify_nonobvious_property_types
final _onboardingOverride = onboardingRepositoryProvider.overrideWith(
  (ref, lease) async => const _OnboardingRepository(),
);

// Inferred as Riverpod's internal override type, which is not publicly
// exported.
// ignore: specify_nonobvious_property_types
final _eligibilityOverride = accountEligibilityProvider.overrideWith(
  (ref, lease) async => const AccountEligibilityStatus(
    state: AccountEligibilityState.eligible,
    appealable: false,
  ),
);

void main() {
  for (final (error, message) in <(ApiException, String)>[
    (
      const ApiNetworkError('PRIVATE_NETWORK'),
      "You're offline. Check your connection and try again.",
    ),
    (
      const ApiServerError('PRIVATE_SERVER'),
      'CraftSky is having trouble right now. Please try again.',
    ),
    (
      const ApiBadRequest(
        'rate_limited',
        details: ApiFailureDetails(statusCode: 429),
      ),
      'Too many requests. Please wait a moment and try again.',
    ),
  ]) {
    testWidgets('account recovery explains ${error.runtimeType}', (
      tester,
    ) async {
      final registry = SessionRegistry.empty().upsertAndActivate(
        token: 'test-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            _onboardingOverride,
            _eligibilityOverride,
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(registry),
            ),
            activeAccountInitializationProvider.overrideWith((ref) async {
              await ref.watch(sessionRegistryProvider.future);
              throw error;
            }),
            authControllerProvider.overrideWith(_RecordingAuthController.new),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => ActiveAccountInitializationGate(
              child: child!,
            ),
            home: const Text('signed-in-content'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
      expect(find.textContaining('PRIVATE_'), findsNothing);
    });
  }

  testWidgets(
    'root initialization gate keeps a pending snackbar inside an Overlay',
    (tester) async {
      final key = GlobalKey<ScaffoldMessengerState>();
      final messenger = ScaffoldMessengerImpl(key);
      var initialized = Future<ActiveAccountInitialization?>.value();
      final container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(SessionRegistry.empty()),
          ),
          activeAccountInitializationProvider.overrideWith(
            (ref) async => await initialized,
          ),
        ],
      );
      await container.read(sessionRegistryProvider.future);
      await container.read(activeAccountInitializationProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            scaffoldMessengerKey: key,
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) =>
                ActiveAccountInitializationGate(child: child!),
            home: const Scaffold(body: Text('Sign in')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      messenger.error('Check your handle.');
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsOneWidget);
      final pending = Completer<ActiveAccountInitialization?>();
      initialized = pending.future;
      container.invalidate(activeAccountInitializationProvider);
      await container
          .read(sessionRegistryProvider.notifier)
          .upsertAndActivate(
            token: 'synthetic',
            did: 'did:plc:alice',
            handle: 'alice.test',
          );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.byType(StitchProgressIndicator), findsOneWidget);
      pending.completeError(StateError('initialization unavailable'));
      await tester.pumpAndSettle();
      expect(find.text('We couldn’t load this account'), findsOneWidget);
      expect(tester.takeException(), isNull);
      initialized = Future.syncValue(
        ActiveAccountInitialization(
          lease: container
              .read(sessionRegistryProvider)
              .requireValue
              .activeLease!,
          languagePreferences: const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
          onboardingComplete: true,
        ),
      );
      container.invalidate(activeAccountInitializationProvider);
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('cached profile updates preserve mounted signed-in content', (
    tester,
  ) async {
    final registry = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final onboarding = _ProfileUpdateOnboardingRepository();
    final eligibility = _ProfileUpdateEligibilityRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
          languagePreferencesRepositoryProvider.overrideWith(
            (ref, account) async => _PreferencesRepository(
              Future.syncValue(
                const LanguagePreferences(
                  primaryLanguage: 'en',
                  contentLanguages: ['en'],
                ),
              ),
            ),
          ),
          onboardingRepositoryProvider.overrideWith(
            (ref, lease) async => onboarding,
          ),
          accountEligibilityRepositoryProvider.overrideWith(
            (ref, lease) async => eligibility,
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ActiveAccountInitializationGate(child: Text('profile-page')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final mountedProfile = tester.element(find.text('profile-page'));
    final container = ProviderScope.containerOf(mountedProfile);
    final update = container
        .read(sessionRegistryProvider.notifier)
        .updateCachedIdentity(
          registry.activeLease!.session,
          displayName: 'Updated profile',
          avatarUrl: 'https://example.com/new.jpg',
          customisation: const ProfileCustomisation(colour: 'seafoam'),
        );
    await tester.pump();
    await update;
    await tester.pump();
    expect(onboarding.reads, 1);
    expect(eligibility.reads, 1);
    expect(find.text('profile-page'), findsOneWidget);
    expect(tester.element(find.text('profile-page')), same(mountedProfile));
    expect(find.byType(StitchProgressIndicator), findsNothing);
    onboarding.pending.complete(const OnboardingCompletion(completed: true));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('signed-out content remains available', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _onboardingOverride,
          _eligibilityOverride,
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(SessionRegistry.empty()),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ActiveAccountInitializationGate(
            child: Text('signed-out-content'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('signed-out-content'), findsOneWidget);
    expect(find.byType(StitchProgressIndicator), findsNothing);
  });

  testWidgets('restored signed-in content stays unmounted until ready', (
    tester,
  ) async {
    final preferences = Completer<LanguagePreferences>();
    final registry = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _onboardingOverride,
          _eligibilityOverride,
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
          languagePreferencesRepositoryProvider.overrideWith(
            (ref, account) async => _PreferencesRepository(preferences.future),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              ActiveAccountInitializationGate(child: child!),
          home: const Text('signed-in-content'),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(StitchProgressIndicator), findsOneWidget);
    expect(find.text('signed-in-content'), findsNothing);

    preferences.complete(
      const LanguagePreferences(
        primaryLanguage: 'en',
        contentLanguages: ['en'],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('signed-in-content'), findsOneWidget);
    expect(find.byType(StitchProgressIndicator), findsNothing);
  });

  testWidgets('failure exposes retry, account switching, and sign out', (
    tester,
  ) async {
    final logRecords = <LogRecord>[];
    final logSubscription = Logger.root.onRecord.listen(logRecords.add);
    addTearDown(logSubscription.cancel);
    final registry = SessionRegistry.empty()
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

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          _onboardingOverride,
          _eligibilityOverride,
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
          activeAccountInitializationProvider.overrideWith(
            (ref) async {
              await ref.watch(sessionRegistryProvider.future);
              throw StateError(
                'preferences unavailable for did:plc:secret token-secret',
              );
            },
          ),
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => ActiveAccountInitializationGate(
            child: child!,
          ),
          home: const Text('signed-in-content'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('We couldn’t load this account'), findsOneWidget);
    expect(
      find.text('Try again, switch accounts, or sign out.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Retry'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Switch account'),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextButton, 'Sign out'), findsOneWidget);
    expect(find.text('signed-in-content'), findsNothing);
    expect(find.textContaining('preferences unavailable'), findsNothing);
    final initializationLogs = logRecords.where(
      (record) =>
          record.loggerName == 'ActiveAccountInitialization' &&
          record.level == Level.SEVERE,
    );
    expect(initializationLogs, hasLength(1));
    expect(
      initializationLogs.single.message,
      'Active account failed to initialize',
    );
    expect(initializationLogs.single.error, isA<StateError>());
    expect(initializationLogs.single.stackTrace, isNotNull);
    final selected = selectDiagnosticRecord(initializationLogs.single);
    expect(selected['operation'], 'account.initialize');
    expect(selected['failureStage'], 'initialization');
    expect(selected['diagnostic'], containsPair('actorDid', 'did:plc:alice'));
    expect(selected.toString(), isNot(contains('token-secret')));
    expect(selected.toString(), isNot(contains('preferences unavailable')));

    await tester.tap(
      find.widgetWithText(OutlinedButton, 'Switch account'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AccountSwitcherContent), findsOneWidget);
    expect(find.text('alice.test'), findsOneWidget);
    expect(find.text('bob.test'), findsOneWidget);
    expect(find.text('Add account'), findsNothing);

    Navigator.of(
      tester.element(find.byType(AccountSwitcherContent)),
    ).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await tester.pumpAndSettle();
    final authController = tester.container().read(
      authControllerProvider.notifier,
    ) as _RecordingAuthController;
    expect(authController.signOutCalls, 1);
  });

  testWidgets('retry starts a fresh attempt and remounts ready content', (
    tester,
  ) async {
    const readyPreferences = LanguagePreferences(
      primaryLanguage: 'en',
      contentLanguages: ['en'],
    );
    final registry = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    var loadAttempts = 0;

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          _onboardingOverride,
          _eligibilityOverride,
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
          languagePreferencesRepositoryProvider.overrideWith(
            (ref, account) async => _RetryPreferencesRepository(() async {
              loadAttempts++;
              if (loadAttempts == 1) {
                throw StateError('preferences unavailable');
              }
              return readyPreferences;
            }),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ActiveAccountInitializationGate(
            child: Text('signed-in-content'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('We couldn’t load this account'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
    await tester.pumpAndSettle();

    expect(loadAttempts, 2);
    expect(find.text('signed-in-content'), findsOneWidget);
  });

  testWidgets('AT-013 onboarding status failure Retry remounts content', (
    tester,
  ) async {
    const readyPreferences = LanguagePreferences(
      primaryLanguage: 'en',
      contentLanguages: ['en'],
    );
    final registry = SessionRegistry.empty().upsertAndActivate(
      token: 'token-a',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final onboarding = _RetryOnboardingRepository();

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
          languagePreferencesRepositoryProvider.overrideWith(
            (ref, account) async => _PreferencesRepository(
              Future.syncValue(readyPreferences),
            ),
          ),
          onboardingRepositoryProvider.overrideWith(
            (ref, lease) async => onboarding,
          ),
          _eligibilityOverride,
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ActiveAccountInitializationGate(
            child: Text('signed-in-content'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('We couldn’t load this account'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Retry'));
    await tester.pumpAndSettle();

    expect(onboarding.readAttempts, 2);
    expect(find.text('signed-in-content'), findsOneWidget);
  });
}

class _ProfileUpdateOnboardingRepository implements OnboardingRepository {
  int reads = 0;
  final pending = Completer<OnboardingCompletion>();
  @override
  Future<OnboardingCompletion> readStatus() {
    reads++;
    return reads == 1
        ? Future.syncValue(const OnboardingCompletion(completed: true))
        : pending.future;
  }

  @override
  Future<OnboardingCompletion> complete({
    required bool meetsMinimumAge,
    required String policyVersion,
  }) async => const OnboardingCompletion(completed: true);
}

class _ProfileUpdateEligibilityRepository
    implements AccountEligibilityRepository {
  int reads = 0;
  @override
  Future<AccountEligibilityStatus> readStatus() async {
    reads++;
    return const AccountEligibilityStatus(
      state: AccountEligibilityState.eligible,
      appealable: false,
    );
  }
}
