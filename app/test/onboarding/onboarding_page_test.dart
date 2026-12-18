import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/keys.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/onboarding/models/onboarding_flow_state.dart';
import 'package:craftsky_app/onboarding/pages/onboarding_page.dart';
import 'package:craftsky_app/onboarding/providers/onboarding_flow_provider.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/shared/image/basic_image_editor.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/recording_messenger.dart';

final _lease = ActiveAccountLease(
  session: AccountSessionLease(
    account: AccountKey('did:plc:alice'),
    sessionGeneration: 1,
  ),
  activationGeneration: 1,
);

final class _Flow extends OnboardingFlow {
  new(this.initial);
  final OnboardingFlowState initial;
  @visibleForTesting
  int completionCalls = 0;
  @visibleForTesting
  ImageSource? avatarSource;
  @visibleForTesting
  BasicImageEditor? avatarEditor;

  @override
  Future<OnboardingFlowState> build(ActiveAccountLease lease) async => initial;

  @override
  Future<void> complete() async => completionCalls++;

  @override
  Future<void> pickAvatar(
    ImageSource source, {
    BasicImageEditor? editImage,
  }) async {
    avatarSource = source;
    avatarEditor = editImage;
  }
}

final class _PendingFlow extends OnboardingFlow {
  @visibleForTesting
  int completionCalls = 0;

  @override
  Future<OnboardingFlowState> build(ActiveAccountLease lease) =>
      Completer<OnboardingFlowState>().future;

  @override
  Future<void> complete() async => completionCalls++;
}

final class _ErrorFlow extends OnboardingFlow {
  @visibleForTesting
  int completionCalls = 0;

  @override
  Future<OnboardingFlowState> build(ActiveAccountLease lease) async =>
      throw StateError('offline');

  @override
  Future<void> complete() async => completionCalls++;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final copyProfile in [true, false]) {
    testWidgets(
      'Bluesky setup starts with an explicit choice (copyProfile $copyProfile)',
      (tester) async {
        Future<void> pump(OnboardingFlow flow) => tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              activeAccountInitializationProvider.overrideWith(
                (ref) => ActiveAccountInitialization(
                  lease: _lease,
                  languagePreferences: const LanguagePreferences(
                    primaryLanguage: 'en',
                    contentLanguages: ['en'],
                  ),
                  onboardingComplete: false,
                ),
              ),
              onboardingFlowProvider.overrideWith2((_) => flow),
            ],
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const OnboardingPage(),
            ),
          ),
        );

        final flow = _Flow(
          OnboardingFlowState.fromProfile(
            Profile(
              did: 'did:plc:alice',
              handle: 'alice.test',
              crafts: const [],
              blueskyCid: 'source',
              displayName: 'Blue Maker',
              description: 'Blue bio',
              pronouns: 'they/them',
            ),
          ),
        );
        await pump(flow);
        await tester.pumpAndSettle();
        expect(find.text('Import from Bluesky'), findsOneWidget);
        expect(find.text('Start from scratch'), findsOneWidget);
        final left = tester.getRect(find.text('Import from Bluesky'));
        final right = tester.getRect(find.text('Start from scratch'));
        expect(left.center.dy, closeTo(right.center.dy, 1));
        expect(left.right, lessThan(right.left));
        await tester.tap(
          copyProfile
              ? find.byKey(keys.onboarding.importBluesky)
              : find.text('Start from scratch'),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Blue Maker'),
          copyProfile ? findsOneWidget : findsNothing,
        );
        if (copyProfile) {
          expect(find.byType(CupertinoSwitch), findsNothing);
          final toggle = tester.widget<Switch>(find.byType(Switch));
          final colors = AppTheme.lightThemeData.colorScheme;
          expect(toggle.activeTrackColor, colors.primary);
          expect(toggle.activeThumbColor, colors.onPrimary);
          expect(find.text('@alice.test'), findsOneWidget);
          expect(find.text('Blue bio'), findsOneWidget);
          expect(find.text('they/them'), findsOneWidget);
          expect(find.byKey(const Key('onboarding-pronouns')), findsNothing);
          expect(
            find.byKey(const Key('onboarding-display-name')),
            findsNothing,
          );
          expect(find.byKey(keys.onboarding.bio), findsNothing);
          await tester.tap(find.byKey(keys.onboarding.syncBluesky));
          await tester.pumpAndSettle();
          expect(find.text('Blue Maker'), findsOneWidget);
        }
        expect(find.byKey(keys.onboarding.bio), findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );
  }
  testWidgets('Skip is absent during prefill loading and error', (
    tester,
  ) async {
    Future<void> pump(OnboardingFlow flow) => tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          activeAccountInitializationProvider.overrideWith(
            (ref) => ActiveAccountInitialization(
              lease: _lease,
              languagePreferences: const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
              onboardingComplete: false,
            ),
          ),
          onboardingFlowProvider.overrideWith2((_) => flow),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const OnboardingPage(),
        ),
      ),
    );

    final pending = _PendingFlow();
    await pump(pending);
    await tester.pump();
    expect(find.text('Skip'), findsNothing);
    expect(pending.completionCalls, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    final failed = _ErrorFlow();
    await pump(failed);
    await tester.pump();
    await tester.pump();
    expect(find.text('Skip'), findsNothing);
    expect(failed.completionCalls, 0);
  });

  testWidgets('shows localized sequential progress and deterministic Back', (
    tester,
  ) async {
    final profile = Profile(
      did: 'did:plc:alice',
      handle: 'alice.test',
      crafts: const [],
    );
    final flow = _Flow(OnboardingFlowState.fromProfile(profile));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeAccountInitializationProvider.overrideWith(
            (ref) => ActiveAccountInitialization(
              lease: _lease,
              languagePreferences: const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
              onboardingComplete: false,
            ),
          ),
          onboardingFlowProvider.overrideWith2((_) => flow),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const OnboardingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Step 1 of 3'), findsOneWidget);
    expect(find.text('Signed in as @alice.test'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.tap(find.text('Change avatar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('onboarding-avatar-take-photo')));
    await tester.pumpAndSettle();
    expect(flow.avatarSource, ImageSource.camera);
    expect(
      flow.avatarEditor,
      isNotNull,
      reason: 'image editing AT-005: onboarding supplies editor',
    );

    ScrollPosition scrollPosition() =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    scrollPosition().jumpTo(scrollPosition().maxScrollExtent);
    expect(scrollPosition().pixels, greaterThan(0));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(find.text('What do you make?'), findsOneWidget);
    expect(scrollPosition().pixels, 0);

    scrollPosition().jumpTo(scrollPosition().maxScrollExtent);
    expect(scrollPosition().pixels, greaterThan(0));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Step 3 of 3'), findsOneWidget);
    expect(scrollPosition().pixels, 0);

    scrollPosition().jumpTo(scrollPosition().maxScrollExtent);
    expect(scrollPosition().pixels, greaterThan(0));
    await tester.tap(find.byIcon(CraftskyIconsBold.back));
    await tester.pumpAndSettle();
    expect(find.text('Step 2 of 3'), findsOneWidget);
    expect(scrollPosition().pixels, 0);
    await tester.tap(find.byIcon(CraftskyIconsBold.back));
    await tester.pump();
    expect(find.text('Step 1 of 3'), findsOneWidget);
  });

  testWidgets('Skip is absent from the loaded flow', (tester) async {
    final flow = _Flow(
      OnboardingFlowState.fromProfile(
        Profile(did: 'did:plc:alice', handle: 'alice.test', crafts: const []),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeAccountInitializationProvider.overrideWith(
            (ref) => ActiveAccountInitialization(
              lease: _lease,
              languagePreferences: const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
              onboardingComplete: false,
            ),
          ),
          onboardingFlowProvider.overrideWith2((_) => flow),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const OnboardingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Skip'), findsNothing);
    expect(flow.completionCalls, 0);
  });

  testWidgets('complete flow content is centered and capped at tablet width', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final flow = _Flow(
      OnboardingFlowState.fromProfile(
        Profile(did: 'did:plc:alice', handle: 'alice.test', crafts: const []),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeAccountInitializationProvider.overrideWith(
            (ref) => ActiveAccountInitialization(
              lease: _lease,
              languagePreferences: const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
              onboardingComplete: false,
            ),
          ),
          onboardingFlowProvider.overrideWith2((_) => flow),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const OnboardingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bounds = tester.getRect(
      find.byKey(const Key('onboarding-flow-content')),
    );
    expect(bounds.width, 900);
    expect(bounds.center.dx, 700);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Request more opens support without changing the craft draft', (
    tester,
  ) async {
    final initial = OnboardingFlowState.fromProfile(
      Profile(
        did: 'did:plc:alice',
        handle: 'alice.test',
        crafts: const ['sewing', 'weaving'],
      ),
    ).copyWith(step: OnboardingStep.crafts);
    final flow = _Flow(initial);
    Uri? launchedUri;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeAccountInitializationProvider.overrideWith(
            (ref) => ActiveAccountInitialization(
              lease: _lease,
              languagePreferences: const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
              onboardingComplete: false,
            ),
          ),
          onboardingFlowProvider.overrideWith2((_) => flow),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: OnboardingPage(
            linkLauncher: (uri) async {
              launchedUri = uri;
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Request more'));
    await tester.tap(find.text('Request more'));
    await tester.pump();

    const expected =
        'https://userinput.app/s/did:plc:lmmx63zcns6gewgxqfdt4kof/'
        '3mpr5izppvt2k?lang=en';
    expect(launchedUri.toString(), expected);
    expect(flow.state.requireValue.selectedCraftIds, initial.selectedCraftIds);
    expect(find.text('What do you make?'), findsOneWidget);
  });

  testWidgets(
    'View full guidelines opens the trusted draft document directly',
    (tester) async {
      final flow = _Flow(
        OnboardingFlowState.fromProfile(
          Profile(did: 'did:plc:alice', handle: 'alice.test', crafts: const []),
        ).copyWith(step: OnboardingStep.guidelines),
      );
      Uri? launchedUri;
      final messenger = RecordingMessenger();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeAccountInitializationProvider.overrideWith(
              (ref) => ActiveAccountInitialization(
                lease: _lease,
                languagePreferences: const LanguagePreferences(
                  primaryLanguage: 'en',
                  contentLanguages: ['en'],
                ),
                onboardingComplete: false,
              ),
            ),
            onboardingFlowProvider.overrideWith2((_) => flow),
          ],
          child: MessengerScope(
            messenger: messenger,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: OnboardingPage(
                linkLauncher: (uri) async {
                  launchedUri = uri;
                  return false;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final action = find.text('View full guidelines');
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pump();

      expect(
        launchedUri.toString(),
        'https://craftsky.social/community-guidelines',
      );
      expect(find.text('Open link?'), findsNothing);
      expect(
        messenger.calls,
        [('error', "Couldn't open that link.", null)],
      );
    },
  );
}
