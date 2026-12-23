import 'dart:async';

import 'package:craftsky_app/auth/data/auth_api_client.dart';
import 'package:craftsky_app/auth/data/oauth_handoff_mode.dart';
import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/pages/welcome_page.dart';
import 'package:craftsky_app/auth/providers/auth_api_client_provider.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/pending_auth_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/services/session_validation_coordinator.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/api/providers/error_mapping_interceptor.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/recording_messenger.dart';

class _RecordingAuthController extends AuthController {
  @visibleForTesting
  int registrationCalls = 0;
  final List<String> signInCalls = [];

  @override
  FutureOr<void> build() => null;

  @override
  Future<void> startRegistration() async {
    registrationCalls++;
  }

  @override
  Future<void> signIn({required String handle}) async {
    signInCalls.add(handle);
  }
}

class _LoadingAuthController extends AuthController {
  @override
  Future<void> build() => Completer<void>().future;
}

class _UnavailableAuthController extends _RecordingAuthController {
  @override
  Future<void> signIn({required String handle}) async {
    state = const AsyncLoading();
    state = const AsyncError(ServerUnavailable(), StackTrace.empty);
  }
}

final class _RegistryStorage implements SessionRegistryStorage {
  SessionRegistry value = SessionRegistry.empty();

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

void main() {
  setUpAll(initializeMappers);

  testWidgets('sign-in failures are visible inside the guest dialog', (
    tester,
  ) async {
    final messenger = RecordingMessenger();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_UnavailableAuthController.new),
        ],
        child: MessengerScope(
          messenger: messenger,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        const Dialog(child: WelcomePage(embedded: true)),
                  ),
                  child: const Text('Join'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    final signIn = find.widgetWithText(ChunkyButton, 'Sign in');
    await tester.enterText(find.byType(BrandTextField), 'alice.test');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    final error = find.descendant(
      of: find.byType(Dialog),
      matching: find.text("Couldn't reach the server. Please try again."),
    );
    expect(error, findsOneWidget);
    expect(
      tester.getRect(find.byType(Dialog)).contains(tester.getCenter(error)),
      isTrue,
    );
    expect(messenger.calls, isEmpty);
  });

  testWidgets('AT-002 reusable welcome content offers Explore CraftSky', (
    tester,
  ) async {
    var explored = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WelcomePage(onExplore: () => explored = true),
        ),
      ),
    );
    expect(
      tester.getTopLeft(find.text('What is an Atmosphere account?')).dy,
      lessThan(tester.getTopLeft(find.text('Explore CraftSky')).dy),
    );
    expect(
      find.ancestor(
        of: find.text('Explore CraftSky'),
        matching: find.byType(TextButton),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Explore CraftSky'));
    await tester.tap(find.text('Explore CraftSky'));
    expect(explored, true);
    expect(find.text('Safety and support'), findsNothing);
  });

  testWidgets('renders the craft icon scaffold background', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WelcomePage(),
        ),
      ),
    );

    expect(find.byKey(const Key('welcome-craft-background')), findsOneWidget);
    expect(find.byType(CraftIcon), findsNWidgets(5));
  });

  testWidgets('iOS session rejection clears pending sign-in and allows retry', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    const channel = MethodChannel('social.craftsky/authentication');
    final platform = tester.binding.defaultBinaryMessenger;
    final session = Completer<String>();
    var starts = 0;
    platform.setMockMethodCallHandler(channel, (call) {
      if (call.method == 'supported') return Future.syncValue(true);
      starts++;
      return session.future;
    });
    addTearDown(() {
      platform.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'))
      ..interceptors.add(const ErrorMappingInterceptor());
    DioAdapter(dio: dio).onPost(
      '/v1/auth/login',
      (server) => server.reply(200, {
        'authUrl': 'https://provider.example/authorize?request_uri=example',
      }),
      data: {
        'handle': 'alice.test',
        'handoffMode': 'native_session',
      },
    );
    final messenger = RecordingMessenger();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authBrowserProvider.overrideWithValue(AuthBrowser()),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(),
          ),
          authApiClientProvider.overrideWithValue(AuthApiClient(dio)),
        ],
        child: MessengerScope(
          messenger: messenger,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const WelcomePage(),
          ),
        ),
      ),
    );

    final signIn = find.widgetWithText(ChunkyButton, 'Sign in');
    await tester.enterText(find.byType(BrandTextField), 'alice.test');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pump(const Duration(milliseconds: 100));
    expect(starts, 1);
    expect(tester.container().read(pendingAuthProvider), isNotNull);
    expect(messenger.calls, isEmpty);
    session.complete('failed');
    await tester.pumpAndSettle();
    expect(tester.container().read(pendingAuthProvider), isNull);
    expect(
      messenger.calls.single.$2,
      'Sign-in didn’t finish. Please try again.',
    );
    expect(
      await tester
          .container()
          .read(authBrowserProvider)
          .mode(AuthPurpose.signIn),
      'verified_link',
    );
    expect(starts, 1);
  });

  testWidgets('IR-004 HTTP 502 registration_incomplete is visible on Welcome', (
    tester,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'))
      ..interceptors.add(const ErrorMappingInterceptor());
    DioAdapter(dio: dio).onPost(
      '/v1/auth/registrations',
      (server) => server.reply(502, {
        'error': 'registration_incomplete',
        'message': 'safe bounded registration failure',
        'requestId': 'req_registration_incomplete',
      }),
      data: {'handoffMode': oauthHandoffModeForCurrentBuild()},
    );
    final messenger = RecordingMessenger();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authApiClientProvider.overrideWithValue(AuthApiClient(dio)),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(),
          ),
          sessionValidationLauncherProvider.overrideWithValue((_) async {}),
          authUrlLauncherProvider.overrideWithValue(
            (_) async => AuthLaunch.external,
          ),
        ],
        child: MessengerScope(
          messenger: messenger,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const WelcomePage(),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    expect(
      tester.container().read(authControllerProvider).error,
      isA<RegistrationStartFailure>().having(
        (failure) => failure.outcome,
        'outcome',
        RegistrationFailure.registrationIncomplete,
      ),
    );
    expect(messenger.calls, [
      ('error', "We couldn't verify or complete account creation.", null),
    ]);
  });

  testWidgets('IR-004 browser-launch failure is visible on Welcome', (
    tester,
  ) async {
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'))
      ..interceptors.add(const ErrorMappingInterceptor());
    DioAdapter(dio: dio).onPost(
      '/v1/auth/registrations',
      (server) => server.reply(200, {
        'authUrl': 'https://provider.example/authorize?request_uri=example',
      }),
      data: {'handoffMode': oauthHandoffModeForCurrentBuild()},
    );
    final messenger = RecordingMessenger();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authApiClientProvider.overrideWithValue(AuthApiClient(dio)),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(),
          ),
          sessionValidationLauncherProvider.overrideWithValue((_) async {}),
          authUrlLauncherProvider.overrideWithValue(
            (_) async => AuthLaunch.failed,
          ),
        ],
        child: MessengerScope(
          messenger: messenger,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const WelcomePage(),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();

    expect(
      tester.container().read(authControllerProvider).error,
      isA<RegistrationStartFailure>().having(
        (failure) => failure.outcome,
        'outcome',
        RegistrationFailure.registrationIncomplete,
      ),
    );
    expect(messenger.calls.single.$2, contains("couldn't verify or complete"));
  });

  testWidgets('AT-001 starts registration directly from Welcome', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WelcomePage(),
        ),
      ),
    );
    expect(find.text('Join CraftSky'), findsOneWidget);
    expect(find.textContaining('Feedback'), findsNothing);
    expect(find.widgetWithText(ChunkyButton, 'Sign in'), findsOneWidget);
    expect(find.text('Register'), findsOneWidget);
    expect(
      find.text(
        "You'll create your account with Bluesky, then return to CraftSky.",
      ),
      findsOneWidget,
    );
    expect(find.byType(BrandTextField), findsOneWidget);

    await tester.tap(find.text('Register'));
    await tester.pump();

    final controller = tester.container().read(
      authControllerProvider.notifier,
    ) as _RecordingAuthController;
    expect(controller.registrationCalls, 1);
    expect(find.byType(Dialog), findsNothing);
    expect(find.byType(WelcomePage), findsOneWidget);
  });

  testWidgets('AT-002 signs in with the entered handle from Welcome', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WelcomePage(),
        ),
      ),
    );

    await tester.enterText(find.byType(BrandTextField), 'alice.bsky.social');
    final signInButton = find.widgetWithText(ChunkyButton, 'Sign in');
    await tester.ensureVisible(signInButton);
    await tester.tap(signInButton);
    await tester.pump();

    final controller = tester.container().read(
      authControllerProvider.notifier,
    ) as _RecordingAuthController;
    expect(controller.signInCalls, ['alice.bsky.social']);
  });

  testWidgets(
    'Welcome disables handoff controls during unrelated auth loading',
    (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(_LoadingAuthController.new),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const WelcomePage(),
          ),
        ),
      );

      expect(
        find.widgetWithText(ChunkyButton, 'Sign in'),
        findsOneWidget,
      );
      expect(find.byType(StitchProgressIndicator), findsNothing);
      for (final button in tester.widgetList<ChunkyButton>(
        find.byType(ChunkyButton),
      )) {
        expect(button.onPressed, isNull);
      }
    },
  );

  testWidgets('AT-003 resume without a callback leaves Welcome retryable', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WelcomePage(),
        ),
      ),
    );

    await tester.tap(find.text('Register'));
    await tester.pump();
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    final action = tester.widget<ChunkyButton>(
      find.widgetWithText(ChunkyButton, 'Register'),
    );
    expect(action.onPressed, isNotNull);
    expect(find.byType(Dialog), findsNothing);

    await tester.tap(find.text('Register'));
    await tester.pump();

    final controller = tester.container().read(
      authControllerProvider.notifier,
    ) as _RecordingAuthController;
    expect(controller.registrationCalls, 2);
  });

  testWidgets('Welcome expands the Atmosphere account explainer', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WelcomePage(),
        ),
      ),
    );

    expect(
      find.textContaining('CraftSky is built on the AT Protocol'),
      findsNothing,
    );
    await tester.ensureVisible(find.text('What is an Atmosphere account?'));
    await tester.tap(find.text('What is an Atmosphere account?'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('CraftSky is built on the AT Protocol'),
      findsOneWidget,
    );
  });

  testWidgets('Welcome opens Terms and Privacy links', (tester) async {
    final opened = <Uri>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WelcomePage(
            linkLauncher: (uri) async {
              opened.add(uri);
              return true;
            },
          ),
        ),
      ),
    );

    final legalLinks = find.byKey(const Key('legal-links'));
    await tester.ensureVisible(legalLinks);
    final richText = tester.widget<Text>(legalLinks);
    final spans = (richText.textSpan! as TextSpan).children!;
    ((spans[1] as TextSpan).recognizer! as TapGestureRecognizer).onTap!();
    ((spans[3] as TextSpan).recognizer! as TapGestureRecognizer).onTap!();
    await tester.pump();

    expect(opened, [
      Uri.parse('https://craftsky.social/terms'),
      Uri.parse('https://craftsky.social/privacy'),
    ]);
  });

  testWidgets(
    'embedded welcome scrolls inside a fixed card above the keyboard',
    (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(390, 700)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(_RecordingAuthController.new),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Dialog(
                child: WelcomePage(embedded: true, onExplore: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find
          .ancestor(
            of: find.text('Join CraftSky'),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Container &&
                  widget.decoration is BoxDecoration &&
                  (widget.decoration! as BoxDecoration).boxShadow != null,
            ),
          )
          .first;
      final initialBounds = tester.getRect(card);
      expect(initialBounds.top, greaterThanOrEqualTo(0));
      expect(initialBounds.bottom, lessThanOrEqualTo(700));
      final handle = find.byType(TextField);
      final signIn = find.widgetWithText(ChunkyButton, 'Sign in');
      await tester.ensureVisible(handle);
      await tester.tap(handle);
      await tester.pumpAndSettle();
      for (final inset in [200.0, 340.0]) {
        tester.view.viewInsets = FakeViewPadding(bottom: inset);
        await tester.pumpAndSettle();
        final viewport = tester.getRect(find.byType(SingleChildScrollView));
        expect(tester.getRect(handle).top, greaterThanOrEqualTo(viewport.top));
        expect(
          tester.getRect(signIn).bottom,
          lessThanOrEqualTo(viewport.bottom),
        );
        expect(signIn.hitTestable(), findsOneWidget);
      }
      FocusManager.instance.primaryFocus?.unfocus();
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Join CraftSky'));
      final titleTop = tester.getTopLeft(find.text('Join CraftSky')).dy;
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(card), initialBounds);
      expect(
        tester.getTopLeft(find.text('Join CraftSky')).dy,
        lessThan(titleTop),
      );
      await tester.ensureVisible(find.text('Explore CraftSky'));
      expect(find.text('Explore CraftSky').hitTestable(), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getRect(card).bottom, lessThanOrEqualTo(400));
      await tester.ensureVisible(find.byKey(const Key('legal-links')));
      expect(tester.takeException(), isNull);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.getRect(card), initialBounds);
    },
  );

  testWidgets('Welcome remains usable on a narrow screen', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(_RecordingAuthController.new),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const WelcomePage(),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    final handle = find.byType(TextField);
    final signIn = find.widgetWithText(ChunkyButton, 'Sign in');
    await tester.ensureVisible(handle);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 285);
    await tester.pumpAndSettle();
    expect(handle.hitTestable(), findsOneWidget);
    expect(signIn.hitTestable(), findsOneWidget);
    expect(tester.getRect(signIn).bottom, lessThanOrEqualTo(283));

    FocusManager.instance.primaryFocus?.unfocus();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('legal-links')));
    expect(find.byKey(const Key('legal-links')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
