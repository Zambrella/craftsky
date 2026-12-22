import 'dart:async';

import 'package:craftsky_app/account_eligibility/models/account_eligibility_status.dart';
import 'package:craftsky_app/app_dependencies.dart';
import 'package:craftsky_app/auth/data/handoff_api_client.dart';
import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/models/pending_handoff.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/pages/auth_complete_page.dart';
import 'package:craftsky_app/auth/pages/sign_in_page.dart';
import 'package:craftsky_app/auth/pages/welcome_page.dart';
import 'package:craftsky_app/auth/providers/account_boundary_provider.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/auth_controller.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/handoff_api_client_provider.dart';
import 'package:craftsky_app/auth/providers/pending_auth_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/auth/services/session_validation_coordinator.dart';
import 'package:craftsky_app/auth/widgets/active_account_initialization_gate.dart';
import 'package:craftsky_app/chat/providers/chat_session_runtime_provider.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_comment_section.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/pages/feed_page.dart';
import 'package:craftsky_app/feed/pages/post_thread_page.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/home/pages/home_page.dart';
import 'package:craftsky_app/home/pages/manage_feeds_page.dart';
import 'package:craftsky_app/initialization_loading_screen.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/notifications/data/notification_repository.dart';
import 'package:craftsky_app/notifications/providers/notification_repository_provider.dart';
import 'package:craftsky_app/onboarding/models/onboarding_flow_state.dart';
import 'package:craftsky_app/onboarding/pages/onboarding_page.dart';
import 'package:craftsky_app/onboarding/providers/onboarding_flow_provider.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/providers/preferred_project_crafts_provider.dart';
import 'package:craftsky_app/projects/providers/project_repository_provider.dart';
import 'package:craftsky_app/router/app_shell.dart';
import 'package:craftsky_app/router/route_locations.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/service_status/status_destinations.dart';
import 'package:craftsky_app/settings/pages/settings_page.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/shared/device/device_id_provider.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/auth_session_fakes.dart';
import '../feed/fakes/fake_post_repository.dart';
import '../profile/fakes/fake_profile_repository.dart';
import '../projects/fakes/fake_project_repository.dart';
import '../test_support/member_browsing_context.dart';

ActiveAccountInitialization _initialization(bool completed) =>
    ActiveAccountInitialization(
      lease: ActiveAccountLease(
        session: AccountSessionLease(
          account: AccountKey('did:plc:test'),
          sessionGeneration: 1,
        ),
        activationGeneration: 1,
      ),
      languagePreferences: const LanguagePreferences(
        primaryLanguage: 'en',
        contentLanguages: ['en'],
      ),
      onboardingComplete: completed,
    );

SessionRegistry _activeTestRegistry() =>
    SessionRegistry.empty().upsertAndActivate(
      token: 'token',
      did: 'did:plc:test',
      handle: 'test.test',
    );

final class _LoadingOnboardingFlow extends OnboardingFlow {
  @override
  Future<OnboardingFlowState> build(ActiveAccountLease lease) =>
      Completer<OnboardingFlowState>().future;
}

final class _RegistryStorage implements SessionRegistryStorage {
  new(this.value);

  SessionRegistry value;

  @override
  Future<SessionRegistry> read() async => value;

  @override
  Future<void> write(SessionRegistry registry) async => value = registry;
}

final class _HandoffApi implements HandoffApiClient {
  @override
  Future<PendingHandoff> exchange({required String code}) async =>
      PendingHandoff(
        token: 'token-b',
        did: 'did:plc:bob',
        handle: 'bob.test',
        receiptId: '00000000-0000-4000-8000-000000000821',
        confirmBy: DateTime.utc(2026, 8, 14, 12, 5),
      );

  @override
  Future<void> confirm({
    required String token,
    required String receiptId,
  }) async {}
}

final class _ZeroCountRepository implements NotificationNewnessRepository {
  @override
  Future<int> count() async => 0;

  @override
  Future<void> markSeen() async {}
}

final class _CompletionAuthController extends AuthController {
  new({
    required this.onComplete,
    required this.onStartRegistration,
  });

  final Future<void> Function(String code) onComplete;
  final Future<void> Function() onStartRegistration;

  @override
  FutureOr<void> build() => null;

  @override
  Future<void> completeFromDeepLink(String code) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => onComplete(code));
  }

  @override
  Future<void> startRegistration() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(onStartRegistration);
  }
}

Post _post(String did, String rkey) => Post(
  uri: 'at://$did/social.craftsky.feed.post/$rkey',
  cid: 'bafy_$rkey',
  rkey: rkey,
  text: '$did/$rkey',
  tags: const [],
  likeCount: 0,
  repostCount: 0,
  replyCount: 0,
  viewerHasLiked: false,
  viewerHasReposted: false,
  viewerHasSaved: false,
  sponsored: false,
  createdAt: DateTime(2026, 5, 4, 18, 23, 45),
  indexedAt: DateTime(2026, 5, 4, 18, 23, 47),
  author: PostAuthor(did: did, handle: 'alice.craftsky.social'),
);

PostCommentSection _section(String did, String rkey) => PostCommentSection(
  post: _post(did, rkey),
  comments: const CommentPage(items: []),
  sort: CommentSort.oldest,
);

Future<void> _pumpRouter(
  WidgetTester tester,
  ProviderContainer container, {
  String initialLocation = RouteLocations.welcome,
  bool settle = true,
  Size? size,
}) async {
  if (size case final value?) {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = value;
  }
  // Drive the router to a specific initial location before pumping
  // the app, so deep-link-style tests can start on /auth/complete.
  final routerSubscription = container.listen(goRouterProvider, (_, _) {});
  addTearDown(routerSubscription.close);
  final router = routerSubscription.read()..go(initialLocation);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) =>
            FormFactorWidget(child: child ?? const SizedBox.shrink()),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void main() {
  testWidgets('in-app website root selects Home without stacking a page', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        testGuestBrowsingOverride,
        authSessionProvider.overrideWith(SignedOutAuthSession.new),
      ],
    );
    await _pumpRouter(
      tester,
      container,
      initialLocation: RouteLocations.search,
    );
    final router = container.read(goRouterProvider);
    for (final open in [
      confirmAndLaunchExternalLink,
      confirmAndLaunchExternalAction,
    ]) {
      unawaited(
        open(
          tester.element(find.byType(AppShell)),
          uri: Uri.parse('https://app.craftsky.social/'),
          launchUrl: (_) async => false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
      final homeNavigator = Navigator.of(tester.element(find.byType(HomePage)));
      expect(homeNavigator.widget.pages, hasLength(1));
      expect(
        router.routeInformationProvider.value.uri.path,
        RouteLocations.feed,
      );
    }

    await confirmAndLaunchExternalLink(
      tester.element(find.byType(AppShell)),
      uri: Uri.parse(
        'https://app.craftsky.social/feed?craft=knitting&source=extended-network',
      ),
      launchUrl: (_) async => false,
    );
    await tester.pumpAndSettle();
    final home = tester.widget<HomePage>(find.byType(HomePage));
    expect(home.craft, 'knitting');
    expect(home.source, 'extended-network');
  });

  testWidgets('the website root opens the feed for a guest', (tester) async {
    final container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        testGuestBrowsingOverride,
        authSessionProvider.overrideWith(SignedOutAuthSession.new),
      ],
    );
    await _pumpRouter(
      tester,
      container,
      initialLocation: 'https://app.craftsky.social/',
    );
    final router = container.read(goRouterProvider);
    expect(router.routeInformationProvider.value.uri.path, RouteLocations.feed);

    router.go(RouteLocations.search);
    await tester.pumpAndSettle();
    await router.routeInformationProvider.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('https://app.craftsky.social/')),
    );
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, RouteLocations.feed);
    expect(find.byType(HomePage), findsOneWidget);
  });

  // IT-004 / FR-010 / AC-014, AC-022: actual route parser and account gate.
  for (final state in [
    'uninitialized',
    'onboarding',
    'restricted',
    'initialized',
  ]) {
    testWidgets(
      'status destinations preserve $state account and policy gates',
      (tester) async {
        final pending = Completer<ActiveAccountInitialization?>();
        final initialized = _initialization(state != 'onboarding');
        final container = ProviderContainer.test(
          overrides: [
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(_activeTestRegistry()),
            ),
            activeAccountInitializationProvider.overrideWith(
              (ref) => state == 'uninitialized'
                  ? pending.future
                  : ActiveAccountInitialization(
                      lease: initialized.lease,
                      languagePreferences: initialized.languagePreferences,
                      onboardingComplete: initialized.onboardingComplete,
                      accountEligibility: AccountEligibilityStatus(
                        state: state == 'restricted'
                            ? AccountEligibilityState.restricted
                            : AccountEligibilityState.eligible,
                        appealable: false,
                      ),
                    ),
            ),
          ],
        );
        await container.read(sessionRegistryProvider.future);
        await container.read(authSessionProvider.future);
        late BuildContext parserContext;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) {
                  parserContext = context;
                  return const ActiveAccountInitializationGate(
                    child: Text('Initialized route fixture'),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        final subscription = container.listen(goRouterProvider, (_, _) {});
        addTearDown(subscription.close);
        final router = subscription.read();
        for (final name in [
          'feed',
          'projects',
          'search',
          'notifications',
          'profile',
          'settings',
        ]) {
          expect(activateStatusDestination(router, name), isTrue);
          final match = await router.routeInformationParser
              .parseRouteInformationWithDependencies(
                router.routeInformationProvider.value,
                parserContext,
              );
          expect(
            match.uri.path,
            state == 'restricted'
                ? const AccountEligibilityRoute().location
                : state == 'onboarding'
                ? const OnboardingRoute().location
                : statusDestinationLocation(name),
          );
        }
        expect(
          find.byType(InitializationLoadingScreen),
          state == 'uninitialized' ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Initialized route fixture'),
          state == 'uninitialized' ? findsNothing : findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  // IT-004 / FR-010 / AC-014, AC-022: typed status actions enter the real router.
  for (final name in [
    'feed',
    'projects',
    'search',
    'notifications',
    'profile',
    'settings',
  ]) {
    testWidgets('status destination $name preserves public browsing gates', (
      tester,
    ) async {
      final container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: [
          testGuestBrowsingOverride,
          authSessionProvider.overrideWith(SignedOutAuthSession.new),
        ],
      );
      await _pumpRouter(tester, container);
      expect(
        activateStatusDestination(container.read(goRouterProvider), name),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(
        container
            .read(goRouterProvider)
            .routeInformationProvider
            .value
            .uri
            .path,
        name == 'search' ? '/search' : '/feed',
      );
      await tester.ensureVisible(find.text('Explore CraftSky'));
      await tester.tap(find.text('Explore CraftSky'));
      await tester.pumpAndSettle();
      expect(find.text('Your craft. Your community.'), findsOneWidget);
      final join = find.widgetWithText(ChunkyButton, 'Join');
      expect(join, findsOneWidget);
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(find.byType(WelcomePage), findsOneWidget);
    });
  }
  test('status destinations map only to canonical typed top-level routes', () {
    expect(
      [
        'feed',
        'projects',
        'search',
        'notifications',
        'profile',
        'settings',
      ].map(statusDestinationLocation),
      [
        '/feed',
        '/feed',
        '/search',
        '/notifications',
        '/profile',
        '/settings',
      ],
    );
    expect(
      () => statusDestinationLocation('/settings/account'),
      throwsFormatException,
    );
  });

  group('router redirect', () {
    testWidgets(
      'SignedOut + /feed renders the welcome modal above public home',
      (tester) async {
        final container = ProviderContainer.test(
          retry: (_, _) => null,
          overrides: [
            testGuestBrowsingOverride,
            authSessionProvider.overrideWith(SignedOutAuthSession.new),
          ],
        );
        await _pumpRouter(
          tester,
          container,
          initialLocation: RouteLocations.feed,
        );
        expect(find.byType(WelcomePage), findsOneWidget);
      },
    );

    testWidgets(
      'SignedOut + legacy token callback stays on page but fails closed',
      (tester) async {
        final container = ProviderContainer.test(
          overrides: [
            testGuestBrowsingOverride,
            authSessionProvider.overrideWith(SignedOutAuthSession.new),
          ],
        );
        await _pumpRouter(
          tester,
          container,
          initialLocation:
              '${RouteLocations.authComplete}?token=not-a-credential',
        );
        expect(find.byType(AuthCompletePage), findsOneWidget);
        expect(
          find.textContaining('already been used or has expired'),
          findsOneWidget,
        );
      },
    );

    const registrationFailureMessages = {
      RegistrationFailure.canceled: 'Account creation was canceled.',
      RegistrationFailure.providerUnavailable:
          'Bluesky is temporarily unavailable. Please try again.',
      RegistrationFailure.registrationIncomplete:
          "We couldn't verify or complete account creation.",
    };

    test('AT-006 exposes exactly three bounded registration outcomes', () {
      expect(RegistrationFailure.values, hasLength(3));
      expect(registrationFailureMessages.keys, RegistrationFailure.values);
    });

    for (final MapEntry(key: failure, value: message)
        in registrationFailureMessages.entries) {
      testWidgets('AT-006 routes ${failure.name} to its safe outcome', (
        tester,
      ) async {
        final exchangedCodes = <String>[];
        var registrationStarts = 0;
        final container = ProviderContainer.test(
          overrides: [
            testGuestBrowsingOverride,
            authSessionProvider.overrideWith(SignedOutAuthSession.new),
            authControllerProvider.overrideWith(
              () => _CompletionAuthController(
                onComplete: (code) async => exchangedCodes.add(code),
                onStartRegistration: () async => registrationStarts++,
              ),
            ),
          ],
        );
        await _pumpRouter(
          tester,
          container,
          initialLocation: AuthCompleteRoute(
            code: 'must-not-exchange',
            error: failure.name,
          ).location,
        );

        expect(find.byType(AuthCompletePage), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        expect(find.textContaining('issuer'), findsNothing);
        expect(find.textContaining('DID'), findsNothing);
        expect(find.textContaining('token'), findsNothing);
        expect(find.textContaining('lifecycle'), findsNothing);
        expect(exchangedCodes, isEmpty);
        expect(registrationStarts, 0);

        await tester.tap(find.widgetWithText(TextButton, 'Retry'));
        await tester.pumpAndSettle();

        expect(registrationStarts, 1);
        expect(exchangedCodes, isEmpty);
        expect(find.byType(AuthCompletePage), findsOneWidget);
        expect(find.byType(FeedPage), findsNothing);
      });
    }

    testWidgets(
      'AT-007 unknown Flutter callback never exchanges or navigates to Feed',
      (tester) async {
        final exchangedCodes = <String>[];
        var registrationStarts = 0;
        final container = ProviderContainer.test(
          overrides: [
            testGuestBrowsingOverride,
            authSessionProvider.overrideWith(SignedOutAuthSession.new),
            authControllerProvider.overrideWith(
              () => _CompletionAuthController(
                onComplete: (code) async => exchangedCodes.add(code),
                onStartRegistration: () async => registrationStarts++,
              ),
            ),
          ],
        );
        await _pumpRouter(
          tester,
          container,
          initialLocation: const AuthCompleteRoute(
            code: 'must-not-exchange',
            error: 'issuer-did-token-lifecycle-detail',
          ).location,
        );

        expect(find.byType(AuthCompletePage), findsOneWidget);
        expect(
          find.text("Couldn't complete sign-in. Please sign in again."),
          findsOneWidget,
        );
        expect(find.textContaining('issuer-did-token-lifecycle'), findsNothing);
        expect(find.text('Retry'), findsNothing);
        expect(exchangedCodes, isEmpty);
        expect(registrationStarts, 0);
        expect(find.byType(FeedPage), findsNothing);
      },
    );

    testWidgets('SignedIn + not onboarded → OnboardingPage', (tester) async {
      final container = ProviderContainer.test(
        overrides: [
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(_activeTestRegistry()),
          ),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(false),
          ),
          onboardingFlowProvider.overrideWith2(
            (_) => _LoadingOnboardingFlow(),
          ),
        ],
      );
      await _pumpRouter(
        tester,
        container,
        initialLocation: RouteLocations.feed,
        settle: false,
      );
      expect(find.byType(OnboardingPage), findsOneWidget);
    });

    testWidgets('AT-015 stale initialization cannot redirect active lease', (
      tester,
    ) async {
      var registry = SessionRegistry.empty()
          .upsertAndActivate(
            token: 'token-a',
            did: 'did:plc:alice',
            handle: 'alice.test',
          )
          .upsertAndActivate(
            token: 'token-b',
            did: 'did:plc:bob',
            handle: 'bob.test',
          );
      final aliceSession = registry.leaseFor(AccountKey('did:plc:alice'))!;
      final bobSession = registry.leaseFor(AccountKey('did:plc:bob'))!;
      registry = registry.activate(aliceSession);
      final aliceLease = registry.activeLease!;
      registry = registry.activate(bobSession);
      final stale = ActiveAccountInitialization(
        lease: aliceLease,
        languagePreferences: const LanguagePreferences(
          primaryLanguage: 'en',
          contentLanguages: ['en'],
        ),
        onboardingComplete: false,
      );
      final container = ProviderContainer.test(
        overrides: [
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:bob'),
          ),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
          activeAccountInitializationProvider.overrideWith((ref) => stale),
          onboardingFlowProvider.overrideWith2(
            (_) => _LoadingOnboardingFlow(),
          ),
        ],
      );

      await _pumpRouter(
        tester,
        container,
        initialLocation: RouteLocations.addAccount,
        settle: false,
      );

      expect(find.byType(SignInPage), findsOneWidget);
      expect(find.byType(OnboardingPage), findsNothing);
    });

    testWidgets('SignedIn + onboarded + /welcome → FeedPage', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      const bottomInset = 34.0;
      tester.view.padding = FakeViewPadding(
        bottom: bottomInset * tester.view.devicePixelRatio,
      );
      addTearDown(tester.view.resetPadding);
      var saves = 0;
      var settings = <String, Object>{
        'feedOrder': <String>[],
        'hiddenFeedIds': <String>[],
        'revision': 0,
      };
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            if (request.path != '/v1/home/feed-preferences') {
              handler.reject(DioException(requestOptions: request));
              return;
            }
            if (request.method == 'PUT') {
              final draft = request.data! as Map<String, Object>;
              expectSync(draft['revision'], settings['revision']);
              settings = {...draft, 'revision': ++saves};
            } else {
              expectSync(request.method, 'GET');
            }
            handler.resolve(
              Response(
                requestOptions: request,
                data: settings,
              ),
            );
          },
        ),
      );
      final container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          accountDioProvider(AccountKey('did:plc:test'))
              .overrideWith((ref) async => dio),
          projectRepositoryProvider.overrideWithValue(
            FakeProjectRepository(
              onListProjects: ({required query, limit, cursor}) async =>
                  const PostPage(items: []),
            ),
          ),
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(_activeTestRegistry()),
          ),
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onListExtendedNetwork: ({cursor, limit}) async =>
                  const TimelinePage(items: []),
              onListTimeline: ({cursor, limit}) async =>
                  const TimelinePage(items: []),
            ),
          ),
        ],
      );
      await _pumpRouter(tester, container);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is FeedPage && !widget.extendedNetwork,
        ),
        findsOneWidget,
      );
      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
      expect(
        const FeedRoute(source: 'extended-network').location,
        '/feed?source=extended-network',
      );
      final router = container.read(goRouterProvider)
        ..go('/feed?source=extended-network');
      await tester.pumpAndSettle();
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
      expect(
        find.text(
          'Posts from people followed by accounts you follow will appear here.',
        ),
        findsOneWidget,
      );
      await router.routeInformationProvider.didPushRouteInformation(
        RouteInformation(uri: Uri.parse('https://app.craftsky.social/')),
      );
      await tester.pumpAndSettle();
      expect(router.state.matchedLocation, RouteLocations.home);
      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);

      router.go('/projects?craft=knitting');
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.toString(),
        '/feed?craft=knitting',
      );
      expect(find.byType(HomePage), findsOneWidget);
      expect(
        tester.widget<TabBar>(find.byType(TabBar)).controller!.index,
        greaterThan(0),
      );
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      await tester.tap(find.byTooltip('Manage feeds'));
      await tester.pumpAndSettle();
      expect(find.byType(ManageFeedsPage), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      final save = find.widgetWithText(TextButton, 'Save');
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      final list = find.byType(ReorderableListView);
      expect(
        tester.getBottomLeft(list).dy,
        tester.getBottomLeft(find.byType(ManageFeedsPage)).dy,
      );
      final visibleList = tester.widget<ReorderableListView>(list);
      final padding = visibleList.padding!.resolve(TextDirection.ltr);
      expect(padding.bottom - padding.top, bottomInset);
      visibleList.onReorderItem!(0, 1);
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(save).onPressed, isNotNull);
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .onReorderItem!(1, 0);
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      await tester.tap(find.byTooltip('Hide Following'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(save).onPressed, isNotNull);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(ManageFeedsPage), findsNothing);
      await tester.tap(find.byTooltip('Manage feeds'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Hide Following'), findsOneWidget);
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      expect(saves, 0);
      await tester.tap(find.byTooltip('Hide Knitting'));
      await tester.pumpAndSettle();
      expect(saves, 0);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(settings['hiddenFeedIds'], ['projects:knitting']);
      expect(find.byType(ManageFeedsPage), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);

      router.go(const SettingsRoute().location);
      await tester.pumpAndSettle();
      final manageFeeds = find.text('Manage feeds');
      await tester.ensureVisible(manageFeeds);
      await tester.pumpAndSettle();
      await tester.tap(manageFeeds);
      await tester.pumpAndSettle();
      expect(router.state.matchedLocation, const ManageFeedsRoute().location);
      expect(find.byType(ManageFeedsPage), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.tap(find.byTooltip('Hide Following'));
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saves, 2);
      expect(settings['hiddenFeedIds'], contains('following'));
      expect(router.state.matchedLocation, const SettingsRoute().location);
      expect(find.byType(SettingsPage), findsOneWidget);
    });

    testWidgets('SignedIn + onboarded can open Add account', (tester) async {
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
        ],
      );
      await _pumpRouter(
        tester,
        container,
        initialLocation: RouteLocations.addAccount,
      );

      expect(find.byType(SignInPage), findsOneWidget);
      expect(find.text('Add account'), findsOneWidget);
      expect(
        find.text(
          'Sign in to another account. '
          'Your current account stays signed in.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'SignedIn + onboarded keeps Add account callback on AuthCompletePage',
      (tester) async {
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            activeAccountInitializationProvider.overrideWith(
              (ref) => _initialization(true),
            ),
            postRepositoryProvider.overrideWithValue(
              FakePostRepository(
                onListTimeline: ({cursor, limit}) async =>
                    const TimelinePage(items: []),
              ),
            ),
          ],
        );
        await _pumpRouter(
          tester,
          container,
          initialLocation: RouteLocations.authComplete,
        );
        expect(find.byType(AuthCompletePage), findsOneWidget);
      },
    );

    testWidgets(
      'Add account callback retains A, activates B, and returns Home',
      (
        tester,
      ) async {
        final storage = _RegistryStorage(
          SessionRegistry.empty().upsertAndActivate(
            token: 'token-a',
            did: 'did:plc:alice',
            handle: 'alice.test',
          ),
        );
        final container = ProviderContainer.test(
          overrides: [
            // This handoff test isolates navigation from account background I/O.
            // Messaging ownership/resume is covered by chat_session_scope_test.
            preferredProjectCraftsProvider.overrideWithValue(
              ProjectOptionCatalogs.craftTypes,
            ),
            chatSessionRuntimeProvider.overrideWith((ref) => null),
            secureSessionRegistryStorageProvider.overrideWithValue(storage),
            subscriptionAccessProvider.overrideWith(
              (ref, lease) async => SubscriptionAccess(
                did: lease.account.did,
                effectiveTier: SubscriptionTier.free,
                givesAccess: false,
              ),
            ),
            sessionValidationLauncherProvider.overrideWithValue((_) async {}),
            handoffApiClientProvider.overrideWithValue(_HandoffApi()),
            deviceIdProvider.overrideWith((ref) async => 'test-device'),
            accountStateInvalidatorProvider.overrideWithValue(() async {}),
            accountNotificationNewnessRepositoryProvider.overrideWith(
              (ref, account) async => _ZeroCountRepository(),
            ),
            activeAccountInitializationProvider.overrideWith(
              (ref) => _initialization(true),
            ),
            postRepositoryProvider.overrideWithValue(
              FakePostRepository(
                onListTimeline: ({cursor, limit}) async =>
                    const TimelinePage(items: []),
              ),
            ),
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            profileRepositoryProvider.overrideWithValue(
              FakeProfileRepository(
                onFetch: (id) async => Profile(
                  did: 'did:plc:bob',
                  handle: 'bob.test',
                  crafts: const [],
                ),
                onFetchMe: () async => Profile(
                  did: 'did:plc:bob',
                  handle: 'bob.test',
                  crafts: const [],
                ),
              ),
            ),
          ],
        );
        await container.read(authSessionProvider.future);
        container.read(pendingAuthProvider.notifier).startSignIn('bob.test');

        await _pumpRouter(
          tester,
          container,
          initialLocation: '${RouteLocations.authComplete}?code=browser-code',
          settle: false,
        );
        for (var index = 0; index < 10; index++) {
          await tester.pump(const Duration(milliseconds: 10));
        }

        final registry = container.read(sessionRegistryProvider).requireValue;
        expect(registry.sessions.keys, {'did:plc:alice', 'did:plc:bob'});
        expect(registry.activeDid?.value, 'did:plc:bob');
        expect(
          find.byWidgetPredicate(
            (widget) => widget is FeedPage && !widget.extendedNetwork,
          ),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
      },
    );

    testWidgets('SignedIn + onboarded + /posts/:did/:rkey → PostThreadPage', (
      tester,
    ) async {
      final repo = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section(did, rkey),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
          postRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await _pumpRouter(
        tester,
        container,
        initialLocation: '/posts/did:plc:alice/root',
      );

      expect(find.byType(PostThreadPage), findsOneWidget);
      expect(find.text('did:plc:alice/root'), findsOneWidget);
    });

    testWidgets('large post details keep the navigation rail visible', (
      tester,
    ) async {
      final repo = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section(did, rkey),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
          postRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await _pumpRouter(
        tester,
        container,
        initialLocation: '/posts/did:plc:alice/root',
        size: const Size(1600, 800),
      );

      expect(find.byType(PostThreadPage), findsOneWidget);
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.selectedIndex, 0);
      expect(
        tester.getRect(find.byKey(const Key('large-shell-content'))).width,
        800,
      );
    });

    testWidgets('pushing post details does not cover the large rail', (
      tester,
    ) async {
      final repo = FakePostRepository(
        onListTimeline: ({cursor, limit}) async =>
            const TimelinePage(items: []),
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section(did, rkey),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          testDefaultHomeFeedPreferencesOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
          postRepositoryProvider.overrideWithValue(repo),
        ],
        retry: (_, _) => null,
      );
      final routerSubscription = container.listen(
        goRouterProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(routerSubscription.close);

      await _pumpRouter(
        tester,
        container,
        initialLocation: RouteLocations.feed,
        size: const Size(1200, 800),
      );

      final router = routerSubscription.read();
      router.push<void>('/posts/did:plc:alice/root').ignore();
      await tester.pumpAndSettle();

      expect(router.state.matchedLocation, '/posts/did:plc:alice/root');
      expect(router.state.error, isNull);
      expect(find.byType(PostThreadPage), findsOneWidget);
      expect(find.byType(NavigationRail), findsOneWidget);
    });

    testWidgets('compact post details remain full-screen', (tester) async {
      final repo = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section(did, rkey),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
          postRepositoryProvider.overrideWithValue(repo),
        ],
      );

      await _pumpRouter(
        tester,
        container,
        initialLocation: '/posts/did:plc:alice/root',
        size: const Size(500, 800),
      );

      expect(find.byType(PostThreadPage), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
    });

    testWidgets('large other-user profiles keep the navigation rail visible', (
      tester,
    ) async {
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
          profileRepositoryProvider.overrideWithValue(
            FakeProfileRepository(
              onFetch: (_) async => Profile(
                did: 'did:plc:alice',
                handle: 'alice.test',
                crafts: [],
              ),
            ),
          ),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onListByAuthor: (_, {cursor, limit}) async =>
                  const PostPage(items: []),
            ),
          ),
        ],
        retry: (_, _) => null,
      );

      await _pumpRouter(
        tester,
        container,
        initialLocation: '/profiles/did:plc:alice',
        size: const Size(1200, 800),
      );

      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.selectedIndex, 4);
    });

    testWidgets('post route decodes focus query parameter', (tester) async {
      const focus = 'at://did:plc:bob/social.craftsky.feed.post/reply1';
      final repo = FakePostRepository(
        onCommentSection: (did, rkey, {cursor, sort, focus, limit}) async =>
            _section(did, rkey),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          activeAccountInitializationProvider.overrideWith(
            (ref) => _initialization(true),
          ),
          postRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await _pumpRouter(
        tester,
        container,
        initialLocation:
            '/posts/did:plc:alice/root?focus=${Uri.encodeQueryComponent(focus)}',
      );

      final page = tester.widget<PostThreadPage>(find.byType(PostThreadPage));
      expect(page.focus, focus);
    });

    testWidgets('SignedOut + /posts/:did/:rkey reads the public thread', (
      tester,
    ) async {
      final container = ProviderContainer.test(
        retry: (_, _) => null,
        overrides: [
          testGuestBrowsingOverride,
          authSessionProvider.overrideWith(SignedOutAuthSession.new),
        ],
      );
      await _pumpRouter(
        tester,
        container,
        initialLocation: '/posts/did:plc:alice/root',
      );

      expect(find.byType(PostThreadPage), findsOneWidget);
      expect(find.byType(WelcomePage), findsNothing);
    });

    testWidgets(
      'SignedIn + !onboarded keeps callback on AuthCompletePage',
      (tester) async {
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            activeAccountInitializationProvider.overrideWith(
              (ref) => _initialization(false),
            ),
          ],
        );
        await _pumpRouter(
          tester,
          container,
          initialLocation: RouteLocations.authComplete,
        );
        expect(find.byType(AuthCompletePage), findsOneWidget);
      },
    );
  });
}
