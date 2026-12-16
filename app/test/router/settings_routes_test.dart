import 'dart:async';

import 'package:craftsky_app/app_dependencies.dart';
import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/chat/data/chat_repository.dart';
import 'package:craftsky_app/chat/models/chat_state.dart';
import 'package:craftsky_app/chat/pages/chat_settings_page.dart';
import 'package:craftsky_app/chat/providers/chat_providers.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/instagram_migration/data/instagram_migration_repository.dart';
import 'package:craftsky_app/instagram_migration/models/instagram_account.dart';
import 'package:craftsky_app/instagram_migration/models/instagram_suggestion.dart';
import 'package:craftsky_app/instagram_migration/pages/instagram_migration_page.dart';
import 'package:craftsky_app/instagram_migration/pages/instagram_post_import_page.dart';
import 'package:craftsky_app/instagram_migration/providers/instagram_migration_repository_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/data/language_preferences_repository.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/pages/languages_page.dart';
import 'package:craftsky_app/languages/providers/language_preferences_repository_provider.dart';
import 'package:craftsky_app/moderation/pages/account_standing_page.dart';
import 'package:craftsky_app/notifications/pages/notification_settings_page.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/profile/pages/profile_page.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/safety/safety_guide_page.dart';
import 'package:craftsky_app/settings/pages/about_page.dart';
import 'package:craftsky_app/settings/pages/account_page.dart';
import 'package:craftsky_app/settings/pages/appearance_page.dart';
import 'package:craftsky_app/settings/pages/follow_list_page.dart';
import 'package:craftsky_app/settings/pages/follower_growth_page.dart';
import 'package:craftsky_app/settings/pages/privacy_page.dart';
import 'package:craftsky_app/settings/pages/profile_customisation_page.dart';
import 'package:craftsky_app/settings/pages/relationship_list_page.dart';
import 'package:craftsky_app/settings/pages/settings_page.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/pages/subscription_page.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/auth_session_fakes.dart';
import '../fakes/recording_messenger.dart';
import '../feed/fakes/fake_post_repository.dart';
import '../profile/fakes/fake_profile_repository.dart';

late SharedPreferences _preferences;

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    _preferences = await SharedPreferences.getInstance();
  });

  test('Settings list routes use canonical typed locations', () {
    expect(
      const AppearanceRoute().location,
      '/settings/appearance',
    );
    expect(
      const ProfileCustomisationRoute().location,
      '/settings/customisation',
    );
    expect(
      const FollowerGrowthRoute().location,
      '/settings/growth',
    );
    expect(
      const FollowersRoute().location,
      '/settings/followers',
    );
    expect(
      const FollowingRoute().location,
      '/settings/following',
    );
    expect(
      const MutedAccountsRoute().location,
      '/settings/muted',
    );
    expect(
      const BlockedAccountsRoute().location,
      '/settings/blocked',
    );
    expect(const AccountRoute().location, '/settings/account');
    expect(
      const SubscriptionsRoute().location,
      '/settings/subscriptions',
    );
    expect(
      const AccountStandingRoute().location,
      '/settings/moderation',
    );
    expect(const AboutRoute().location, '/settings/about');
    expect(const PrivacyRoute().location, '/settings/privacy');
  });

  testWidgets('Instagram tasks keep the route that opened Instagram', (
    tester,
  ) async {
    final container = _container(verified: true);
    addTearDown(container.dispose);
    final subscription = container.listen(
      goRouterProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final router = subscription.read()..go(const ProfileRoute().location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => MessengerScope(
            messenger: RecordingMessenger(),
            child: FormFactorWidget(child: child!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(router.push<void>(const InstagramMigrationRoute().location));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('instagram-post-import-open')));
    await tester.pumpAndSettle();
    expect(
      router.state.matchedLocation,
      const InstagramPostImportRoute().location,
    );
    expect(find.byType(InstagramPostImportPage), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(
      router.state.matchedLocation,
      const InstagramMigrationRoute().location,
    );
    router.pop();
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, const ProfileRoute().location);
  });

  testWidgets('Profile Settings action keeps one large navigation rail', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 800);

    final container = _container();
    addTearDown(container.dispose);
    final routerSubscription = container.listen(
      goRouterProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(routerSubscription.close);
    final router = routerSubscription.read()..go(const ProfileRoute().location);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MessengerScope(
            messenger: RecordingMessenger(),
            child: FormFactorWidget(child: child!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings').hitTestable().first);
    await tester.pumpAndSettle();

    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      8,
    );
    expect(find.byType(NavigationBar), findsNothing);

    expect(find.byType(BackButton), findsNothing);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Profile'),
      ),
    );
    await tester.pumpAndSettle();

    expect(router.state.matchedLocation, const ProfileRoute().location);
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      4,
    );
  });

  for (final (option, composerType) in [
    ('Regular post', PostComposerSheet),
    ('Project post', ProjectComposerSheet),
  ]) {
    testWidgets(
      'wide Settings profile detail presents $option '
      'above the production route',
      (tester) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1200, 800);

        final container = _container();
        addTearDown(container.dispose);
        final subscription = container.listen(
          goRouterProvider,
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final router = subscription.read()
          ..go(const AppearanceRoute().location);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MessengerScope(
                messenger: RecordingMessenger(),
                child: FormFactorWidget(child: child!),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppearancePage), findsOneWidget);
        unawaited(
          router.push(
            UserProfileRoute(did: Did.parse('did:plc:detail')).location,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byType(ProfilePage).hitTestable(),
          findsOneWidget,
        );

        await tester.tap(find.text('New post'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(option));
        await tester.pumpAndSettle();

        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(composerType).hitTestable(), findsOneWidget);
        expect(
          find.byType(ProfilePage).hitTestable(),
          findsNothing,
        );
      },
    );
  }

  testWidgets('Settings is a peer destination in the compact drawer', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);

    final container = _container();
    addTearDown(container.dispose);
    final routerSubscription = container.listen(
      goRouterProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(routerSubscription.close);
    final router = routerSubscription.read()..go(const ProfileRoute().location);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MessengerScope(
            messenger: RecordingMessenger(),
            child: FormFactorWidget(child: child!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);

    expect(find.byType(BackButton), findsNothing);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    final drawer = find.byType(Drawer);
    final profileTile = find.ancestor(
      of: find.descendant(of: drawer, matching: find.text('Profile')),
      matching: find.byType(ListTile),
    );
    final settingsTile = find.ancestor(
      of: find.descendant(of: drawer, matching: find.text('Settings')),
      matching: find.byType(ListTile),
    );

    expect(tester.widget<ListTile>(profileTile).selected, isFalse);
    expect(tester.widget<ListTile>(settingsTile).selected, isTrue);
    await tester.tap(profileTile);
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, const ProfileRoute().location);
  });

  testWidgets('Messages root uses the real shell drawer', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 800);
    final container = _container();
    addTearDown(container.dispose);
    final subscription = container.listen(
      goRouterProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final router = subscription.read()..go(const ChatInboxRoute().location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightThemeData.copyWith(platform: TargetPlatform.iOS),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => MessengerScope(
            messenger: RecordingMessenger(),
            child: FormFactorWidget(child: child!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing);
    await tester.tap(find.byType(AppShellDrawerButton));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    final messagesTile = find.ancestor(
      of: find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Messages'),
      ),
      matching: find.byType(ListTile),
    );
    expect(tester.widget<ListTile>(messagesTile).selected, true);
    expect(router.state.matchedLocation, const ChatInboxRoute().location);
  });
  testWidgets(
    'iOS Settings child edge swipe goes back instead of opening the drawer',
    (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 800);
      final container = _container();
      addTearDown(container.dispose);
      final subscription = container.listen(
        goRouterProvider,
        (_, _) {},
        fireImmediately: true,
      );
      addTearDown(subscription.close);
      final router = subscription.read()..go(const SettingsRoute().location);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            theme: AppTheme.lightThemeData.copyWith(
              platform: TargetPlatform.iOS,
            ),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MessengerScope(
              messenger: RecordingMessenger(),
              child: FormFactorWidget(child: child!),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();
      expect(find.byType(AppearancePage), findsOneWidget);

      await tester.dragFrom(const Offset(1, 300), const Offset(450, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsNothing);
      expect(router.state.matchedLocation, const SettingsRoute().location);
      expect(find.byType(SettingsPage), findsOneWidget);

      // The edge gesture still opens the drawer at the section root.
      await tester.dragFrom(const Offset(1, 300), const Offset(450, 0));
      await tester.pumpAndSettle();
      expect(find.byType(Drawer), findsOneWidget);
    },
  );

  for (final layout in <(String, Size, bool)>[
    ('compact', const Size(500, 800), false),
    ('large', const Size(1200, 800), true),
  ]) {
    testWidgets(
      'Growth preserves ${layout.$1} Settings shell and back stack',
      (
        tester,
      ) async {
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = layout.$2;
        final container = _container();
        addTearDown(container.dispose);
        final subscription = container.listen(
          goRouterProvider,
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final router = subscription.read()..go(const SettingsRoute().location);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MessengerScope(
                messenger: RecordingMessenger(),
                child: FormFactorWidget(child: child!),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Growth'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pump();
        await tester.tap(find.text('Growth'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(
          router.state.matchedLocation,
          const FollowerGrowthRoute().location,
        );
        expect(find.byType(FollowerGrowthPage), findsOneWidget);
        expect(
          find.byType(NavigationRail),
          layout.$3 ? findsOneWidget : findsNothing,
        );
        expect(find.byType(NavigationBar), findsNothing);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(router.state.matchedLocation, const SettingsRoute().location);
        expect(find.byType(SettingsPage), findsOneWidget);
        if (layout.$3) {
          expect(
            tester
                .widget<NavigationRail>(find.byType(NavigationRail))
                .selectedIndex,
            8,
          );
        }
      },
      skip: !subscriptionsEnabled,
    );
  }

  testWidgets('Settings shows identity, sectioned disclosures, and actions', (
    tester,
  ) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 2000);
    final container = _container();
    addTearDown(container.dispose);
    final subscription = container.listen(
      goRouterProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final router = subscription.read()..go(const SettingsRoute().location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MessengerScope(
            messenger: RecordingMessenger(),
            child: FormFactorWidget(child: child!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in [
      '@test.bsky.social',
      'Switch account',
      'Preferences',
      'Appearance',
      'Customisation',
      'Languages',
      'Manage feeds',
      'Notifications',
      'Direct messages',
      'Privacy',
      'Connections',
      'Growth',
      'Followers',
      'Following',
      'Muted accounts',
      'Blocked accounts',
      'Discovery',
      'Instagram',
      'General',
      if (subscriptionsEnabled) 'Your CraftSky subscription',
      'Account standing',
      'Account',
      'About',
      'Feedback',
      'Sign out',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Clear image cache'), findsNothing);
    expect(
      find.byIcon(CraftskyIconsBold.next),
      findsNWidgets(19),
    );
    final signOut = tester.widget<Text>(find.text('Sign out'));
    expect(
      signOut.style?.color,
      Theme.of(tester.element(find.text('Sign out'))).colorScheme.error,
    );
  });

  for (final routeCase in _routeCases) {
    testWidgets(
      'Settings opens ${routeCase.label} through the production router',
      (tester) async {
        final container = _container();
        addTearDown(container.dispose);
        final routerSubscription = container.listen(
          goRouterProvider,
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(routerSubscription.close);
        final router = routerSubscription.read()
          ..go(const SettingsRoute().location);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MessengerScope(
                messenger: RecordingMessenger(),
                child: FormFactorWidget(child: child!),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text(routeCase.label),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.ensureVisible(find.text(routeCase.label));
        await tester.pump();
        await tester.tap(find.text(routeCase.label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(router.state.matchedLocation, routeCase.location);
        expect(
          find.byWidgetPredicate(routeCase.matchesPage),
          findsOneWidget,
        );
        expect(find.byType(SettingsPage), findsNothing);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(SettingsPage), findsOneWidget);
      },
      skip:
          !subscriptionsEnabled &&
          (routeCase.location == const FollowerGrowthRoute().location ||
              routeCase.location == const SubscriptionsRoute().location),
    );
  }

  testWidgets('beta subscription deep link returns to Settings', (
    tester,
  ) async {
    final container = _container();
    addTearDown(container.dispose);
    final subscription = container.listen(
      goRouterProvider,
      (_, _) {},
      fireImmediately: true,
    );
    addTearDown(subscription.close);
    final router = subscription.read()..go(const SubscriptionsRoute().location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => FormFactorWidget(child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, const SettingsRoute().location);
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(SubscriptionPage), findsNothing);
  }, skip: subscriptionsEnabled);
}

ProviderContainer _container({bool verified = false}) => ProviderContainer.test(
  overrides: [
    if (verified)
      instagramMigrationRepositoryProvider.overrideWith(
        (ref, _) => _VerifiedInstagramRepository(),
      ),
    accountChatRepositoryProvider(AccountKey('did:plc:test'))
        .overrideWith((ref) async => _ChatRepository()),
    secureSessionRegistryStorageProvider.overrideWithValue(
      _SettingsRouteRegistryStorage(
        SessionRegistry.empty().upsertAndActivate(
          token: 'token',
          did: 'did:plc:test',
          handle: 'test.bsky.social',
        ),
      ),
    ),
    subscriptionAccessProvider.overrideWith(
      (ref, lease) async => SubscriptionAccess(
        did: lease.account.did,
        effectiveTier: SubscriptionTier.plus,
        givesAccess: true,
        assignedTier: SubscriptionTier.plus,
      ),
    ),
    sharedPreferencesProvider.overrideWithValue(_preferences),
    activeAccountInitializationProvider.overrideWith(
      (ref) => ActiveAccountInitialization(
        lease: ActiveAccountLease(
          session: AccountSessionLease(
            account: AccountKey('did:plc:test'),
            sessionGeneration: 1,
          ),
          activationGeneration: 1,
        ),
        languagePreferences: _LanguageRepository.value,
        onboardingComplete: true,
      ),
    ),
    authSessionProvider.overrideWith(SignedInAuthSession.new),
    profileRepositoryProvider.overrideWithValue(
      FakeProfileRepository(
        onFetch: (_) async => Profile(
          did: 'did:plc:test',
          handle: 'test.bsky.social',
          crafts: const [],
        ),
        onFetchMe: () async => Profile(
          did: 'did:plc:test',
          handle: 'test.bsky.social',
          crafts: const [],
        ),
        onListFollowersMe: ({limit, cursor}) async => _emptyAccountPage,
        onListFollowingMe: ({limit, cursor}) async => _emptyAccountPage,
        onListMutedProfiles: ({limit, cursor}) async => _emptyAccountPage,
        onListBlockedProfiles: ({limit, cursor}) async => _emptyAccountPage,
      ),
    ),
    postRepositoryProvider.overrideWithValue(
      FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async => const PostPage(items: []),
      ),
    ),
    languagePreferencesRepositoryProvider.overrideWith(
      (ref, account) async => const _LanguageRepository(),
    ),
  ],
);

class _VerifiedInstagramRepository implements InstagramMigrationRepository {
  @override
  Future<InstagramAccountStatus> getAccount() async => InstagramAccountStatus(
    integrationAvailable: true,
    account: InstagramAccountLink(
      state: InstagramAccountLinkState.active,
      username: 'verified_maker',
      discoverable: false,
      conflictPending: false,
      reactivationRequired: false,
      verifiedAt: DateTime.utc(2026, 11),
    ),
  );

  @override
  Future<InstagramSuggestionPage> listSuggestions({
    int? limit,
    String? cursor,
  }) async => InstagramSuggestionPage(items: const [], cursor: null);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _SettingsRouteRegistryStorage implements SessionRegistryStorage {
  new(this.registry);
  SessionRegistry registry;
  @override
  Future<SessionRegistry> read() async => registry;
  @override
  Future<void> write(SessionRegistry registry) async =>
      this.registry = registry;
}

final class _LanguageRepository implements LanguagePreferencesRepository {
  const new();

  static const value = LanguagePreferences(
    primaryLanguage: 'en',
    contentLanguages: ['en'],
  );

  @override
  Future<LanguagePreferences> initialize(
    LanguagePreferences proposal,
  ) async => value;

  @override
  Future<LanguagePreferences> load() async => value;

  @override
  Future<LanguagePreferences> replace(
    LanguagePreferences preferences,
  ) async => preferences;
}

const _emptyAccountPage = ProfileAccountPage(
  items: [],
  totalCount: 0,
);

final _routeCases = <_SettingsRouteCase>[
  _SettingsRouteCase(
    label: 'Direct messages',
    location: '/settings/messaging',
    matchesPage: (widget) => widget is MessagingSettingsView,
  ),
  _SettingsRouteCase(
    label: 'Privacy',
    location: '/settings/privacy',
    matchesPage: (widget) => widget is PrivacyPage,
  ),
  _SettingsRouteCase(
    label: 'Appearance',
    location: '/settings/appearance',
    matchesPage: (widget) => widget is AppearancePage,
  ),
  _SettingsRouteCase(
    label: 'Growth',
    location: '/settings/growth',
    matchesPage: (widget) => widget is FollowerGrowthPage,
  ),
  _SettingsRouteCase(
    label: 'Customisation',
    location: '/settings/customisation',
    matchesPage: (widget) => widget is ProfileCustomisationPage,
  ),
  _SettingsRouteCase(
    label: 'Notifications',
    location: '/notifications/settings',
    matchesPage: (widget) => widget is NotificationSettingsPage,
  ),
  _SettingsRouteCase(
    label: 'Your CraftSky subscription',
    location: '/settings/subscriptions',
    matchesPage: (widget) => widget is SubscriptionPage,
  ),
  _SettingsRouteCase(
    label: 'Account standing',
    location: '/settings/moderation',
    matchesPage: (widget) => widget is AccountStandingPage,
  ),
  _SettingsRouteCase(
    label: 'Account',
    location: '/settings/account',
    matchesPage: (widget) => widget is AccountPage,
  ),
  _SettingsRouteCase(
    label: 'Safety and support',
    location: '/safety',
    matchesPage: (widget) => widget is SafetyGuidePage,
  ),
  _SettingsRouteCase(
    label: 'About',
    location: '/settings/about',
    matchesPage: (widget) => widget is AboutPage,
  ),
  _SettingsRouteCase(
    label: 'Languages',
    location: '/settings/languages',
    matchesPage: (widget) => widget is LanguagesPage,
  ),
  _SettingsRouteCase(
    label: 'Instagram',
    location: '/settings/instagram',
    matchesPage: (widget) => widget is InstagramMigrationPage,
  ),
  _SettingsRouteCase(
    label: 'Followers',
    location: '/settings/followers',
    matchesPage: (widget) =>
        widget is FollowListPage && widget.kind == FollowListKind.followers,
  ),
  _SettingsRouteCase(
    label: 'Following',
    location: '/settings/following',
    matchesPage: (widget) =>
        widget is FollowListPage && widget.kind == FollowListKind.following,
  ),
  _SettingsRouteCase(
    label: 'Muted accounts',
    location: '/settings/muted',
    matchesPage: (widget) =>
        widget is RelationshipListPage &&
        widget.kind == RelationshipListKind.muted,
  ),
  _SettingsRouteCase(
    label: 'Blocked accounts',
    location: '/settings/blocked',
    matchesPage: (widget) =>
        widget is RelationshipListPage &&
        widget.kind == RelationshipListKind.blocked,
  ),
];

final class _SettingsRouteCase {
  const new({
    required this.label,
    required this.location,
    required this.matchesPage,
  });

  final String label;
  final String location;
  final bool Function(Widget widget) matchesPage;
}

class _ChatRepository implements ChatRepository {
  @override
  Future<ChatStatus> status() async => ChatStatus.fromMap(const {
    'generation': 1,
    'enabled': true,
    'pushEnabled': true,
    'state': 'ready',
    'capabilities': {
      'canRead': true,
      'canSend': true,
      'canReport': true,
      'canSetPolicy': true,
    },
  });
  @override
  Future<ChatNotificationPreferences> notificationPreferences() async =>
      const ChatNotificationPreferences(
        chat: ChatNotificationRule(
          include: ChatNotificationAudience.all,
          push: true,
        ),
        chatRequest: ChatNotificationRule(
          include: ChatNotificationAudience.all,
          push: true,
        ),
      );

  @override
  Future<bool> pushPreference() async => true;
  @override
  Future<ChatPolicySetting> incomingPolicy() async => ChatPolicySetting.fromMap(
    const {'allowIncoming': 'following', 'persisted': true},
  );
  @override
  Future<ChatUnreadCounts> unreadCounts() async =>
      ChatUnreadCounts.fromMap(const {'accepted': 0, 'requests': 0});
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
