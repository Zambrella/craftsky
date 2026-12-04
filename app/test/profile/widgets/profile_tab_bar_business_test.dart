import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/business/data/business_repository.dart';
import 'package:craftsky_app/business/models/business_event.dart';
import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/business/providers/business_repository_provider.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/pages/profile_page.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/auth_session_fakes.dart';
import '../../feed/fakes/fake_post_repository.dart';
import '../../test_support/member_browsing_context.dart';
import '../fakes/fake_profile_repository.dart';

const _cid = 'bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq';

void main() {
  testWidgets('AT-008 lapsed owner does not see cached Business tabs', (
    tester,
  ) async {
    await _pumpProfile(
      tester,
      Profile(
        did: 'did:plc:test',
        handle: 'test.bsky.social',
        crafts: const [],
        accountType: AccountType.business,
        business: BusinessProfile(cid: _cid),
      ),
      isOwnProfile: true,
      accessTier: SubscriptionTier.plus,
    );
    expect(find.text('Products'), findsNothing);
    expect(find.text('Upcoming Events'), findsNothing);
    expect(find.text('Projects'), findsOneWidget);
  });
  testWidgets(
    'account type changes replace the tab composition with semantics enabled',
    (tester) async {
      final semantics = tester.ensureSemantics();
      var profile = Profile(
        did: 'did:plc:maker',
        handle: 'maker.test',
        crafts: const [],
        accountType: AccountType.regular,
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          profileRepositoryProvider.overrideWithValue(
            FakeProfileRepository(onFetch: (_) async => profile),
          ),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onListByAuthor: (_, {cursor, limit}) async =>
                  const PostPage(items: []),
              onListCommentsByAuthor: (_, {cursor, limit}) async =>
                  const PostPage(items: []),
            ),
          ),
          businessRepositoryProvider.overrideWithValue(
            _EmptyBusinessRepository(),
          ),
        ],
        retry: (_, _) => null,
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:maker')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_tabLabels(tester), hasLength(4));
      await tester.tap(find.widgetWithText(Tab, 'Comments & replies'));
      await tester.pumpAndSettle();

      profile = Profile(
        did: 'did:plc:maker',
        handle: 'maker.test',
        crafts: const [],
        accountType: AccountType.business,
        business: BusinessProfile(
          cid: _cid,
          products: const [BusinessProductView(title: 'Pattern')],
        ),
        hasUpcomingEvents: true,
      );
      container.invalidate(
        userProfileProvider(
          Did.parse('did:plc:maker'),
          audience: container.read(browsingContextProvider),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(_tabLabels(tester), hasLength(7));
      expect(_selectedTab(tester), 'Comments & replies');
      await tester.ensureVisible(find.text('Products'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Products'));
      await tester.pumpAndSettle();

      profile = profile.copyWith(
        accountType: AccountType.regular,
        business: null,
      );
      container.invalidate(
        userProfileProvider(
          Did.parse('did:plc:maker'),
          audience: container.read(browsingContextProvider),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(_tabLabels(tester), hasLength(4));
      expect(_selectedTab(tester), 'Posts');
      semantics.dispose();
    },
  );

  testWidgets('AT-003 visitor hides empty product and event tabs', (
    tester,
  ) async {
    await _pumpProfile(
      tester,
      Profile(
        did: 'did:plc:maker',
        handle: 'maker.test',
        crafts: const [],
        accountType: AccountType.business,
        business: BusinessProfile(cid: _cid),
      ),
    );

    expect(_tabLabels(tester), [
      'Posts',
      'About',
      'Projects',
      'Comments & replies',
      'Reposts',
    ]);
    expect(_selectedTab(tester), 'Posts');
    expect(find.text('Products'), findsNothing);
    expect(find.text('Upcoming Events'), findsNothing);
  });

  testWidgets('AT-003 visitor sees events when products are absent', (
    tester,
  ) async {
    await _pumpProfile(
      tester,
      Profile(
        did: 'did:plc:maker',
        handle: 'maker.test',
        crafts: const [],
        accountType: AccountType.business,
        business: BusinessProfile(cid: _cid),
        hasUpcomingEvents: true,
      ),
    );

    expect(_tabLabels(tester), [
      'Posts',
      'About',
      'Upcoming Events',
      'Projects',
      'Comments & replies',
      'Reposts',
    ]);
    expect(_selectedTab(tester), 'Posts');
  });

  testWidgets('AT-003 owner always sees product and event tabs', (
    tester,
  ) async {
    await _pumpProfile(
      tester,
      Profile(
        did: 'did:plc:test',
        handle: 'test.bsky.social',
        crafts: const [],
        accountType: AccountType.business,
        business: BusinessProfile(cid: _cid),
      ),
      isOwnProfile: true,
    );

    expect(_tabLabels(tester), [
      'Posts',
      'About',
      'Products',
      'Upcoming Events',
      'Projects',
      'Comments & replies',
      'Reposts',
    ]);
    expect(_selectedTab(tester), 'Posts');

    await tester.tap(find.widgetWithText(Tab, 'Products'));
    await tester.pumpAndSettle();
    expect(
      find.text('Add featured products to help visitors find your work.'),
      findsOneWidget,
    );
    expect(find.text('Manage products'), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(Tab, 'Upcoming Events'));
    await tester.tap(find.widgetWithText(Tab, 'Upcoming Events'));
    await tester.pumpAndSettle();
    expect(
      find.text('Add an event appearance to share what’s coming up.'),
      findsOneWidget,
    );
    expect(find.text('Manage events'), findsOneWidget);
  });

  testWidgets('REG-004 blocked business profile stays a reduced shell', (
    tester,
  ) async {
    final repository = _EmptyBusinessRepository();
    await _pumpProfile(
      tester,
      Profile(
        did: 'did:plc:maker',
        handle: 'maker.test',
        crafts: const [],
        blocking: true,
        accountType: AccountType.business,
        business: BusinessProfile(
          cid: _cid,
          tagline: 'Must stay hidden',
          businessTypes: const [
            BusinessOpenValue(value: 'teacher', known: true),
          ],
          products: const [
            BusinessProductView(title: 'Hidden product'),
          ],
        ),
      ),
      businessRepository: repository,
    );

    expect(find.text('Blocked by you'), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Business'), findsNothing);
    expect(find.text('Must stay hidden'), findsNothing);
    expect(find.text('Business types'), findsNothing);
    expect(find.text('Hidden product'), findsNothing);
    expect(find.text('Products'), findsNothing);
    expect(find.text('Upcoming Events'), findsNothing);
    expect(repository.profileEventListCalls, 0);
  });

  testWidgets('REG-001 regular profile omits the About tab', (
    tester,
  ) async {
    await _pumpProfile(
      tester,
      Profile(
        did: 'did:plc:maker',
        handle: 'maker.test',
        crafts: const [],
        accountType: AccountType.regular,
      ),
    );

    expect(_tabLabels(tester), [
      'Posts',
      'Projects',
      'Comments & replies',
      'Reposts',
    ]);
    expect(_selectedTab(tester), 'Posts');
    expect(find.text('About'), findsNothing);
    expect(find.text('Products'), findsNothing);
    expect(find.text('Upcoming Events'), findsNothing);
  });

  testWidgets('REG-005 business tabs keep customization boundary and keys', (
    tester,
  ) async {
    final repository = _EmptyBusinessRepository();
    var profileFetches = 0;
    final profile = Profile(
      did: 'did:plc:maker',
      handle: 'maker.test',
      crafts: const [],
      accountType: AccountType.business,
      customisation: const ProfileCustomisation(colour: 'orchid'),
      business: BusinessProfile(
        cid: _cid,
        products: const [BusinessProductView(title: 'Pattern')],
      ),
      hasUpcomingEvents: true,
    );
    await _pumpProfile(
      tester,
      profile,
      profileRepository: FakeProfileRepository(
        onFetch: (_) async {
          profileFetches++;
          return profile;
        },
      ),
      businessRepository: repository,
    );

    expect(
      Theme.of(tester.element(find.byType(TabBar))).colorScheme.primary,
      AppTheme.lightThemeData.colorScheme.primary,
    );
    for (final entry in const {
      'Projects': ('projects', true),
      'Posts': ('posts', true),
      'Comments & replies': ('comments', true),
      'Reposts': ('reposts', true),
      'Products': ('products', true),
      'Upcoming Events': ('upcomingEvents', true),
      'About': ('about', false),
    }.entries) {
      await tester.ensureVisible(find.text(entry.key));
      await tester.tap(find.widgetWithText(Tab, entry.key));
      await tester.pumpAndSettle();
      final scrollViewFinder = find.byKey(
        PageStorageKey<String>('profile_tab_${entry.value.$1}'),
      );
      expect(
        scrollViewFinder,
        findsOneWidget,
      );
      expect(
        find.byType(YarnRefreshScrollView),
        entry.value.$2 ? findsOneWidget : findsNothing,
      );
      if (entry.value.$2) {
        expect(
          tester.widget<CustomScrollView>(scrollViewFinder).physics,
          isA<BouncingScrollPhysics>(),
        );
      }
      if (entry.key == 'Products') {
        final callsBeforeRefresh = profileFetches;
        await tester
            .widget<YarnRefreshScrollView>(find.byType(YarnRefreshScrollView))
            .onRefresh();
        await tester.pumpAndSettle();
        expect(profileFetches, callsBeforeRefresh + 1);
      }
      if (entry.key == 'Upcoming Events') {
        final callsBeforeRefresh = repository.profileEventListCalls;
        await tester
            .widget<YarnRefreshScrollView>(find.byType(YarnRefreshScrollView))
            .onRefresh();
        await tester.pumpAndSettle();
        expect(repository.profileEventListCalls, callsBeforeRefresh + 1);
      }
    }
  });
}

List<String?> _tabLabels(WidgetTester tester) => tester
    .widgetList<Tab>(
      find.descendant(of: find.byType(TabBar), matching: find.byType(Tab)),
    )
    .map((tab) => tab.text)
    .toList();

String? _selectedTab(WidgetTester tester) {
  final tabBar = tester.widget<TabBar>(find.byType(TabBar));
  return _tabLabels(tester)[tabBar.controller!.index];
}

Future<void> _pumpProfile(
  WidgetTester tester,
  Profile profile, {
  BusinessRepository? businessRepository,
  FakeProfileRepository? profileRepository,
  bool isOwnProfile = false,
  SubscriptionTier? accessTier,
}) async {
  final repo =
      (profileRepository ??
            FakeProfileRepository(onFetch: (_) async => profile))
        ..fallbackFetchMeToFetch = true;
  final posts = FakePostRepository(
    onListByAuthor: (_, {cursor, limit}) async => const PostPage(items: []),
    onListCommentsByAuthor: (_, {cursor, limit}) async =>
        const PostPage(items: []),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (!isOwnProfile) testMemberBrowsingOverride,
        if (isOwnProfile) ...[
          secureSessionRegistryStorageProvider.overrideWithValue(
            _BusinessProfileRegistryStorage(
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
              effectiveTier:
                  accessTier ??
                  (profile.accountType == AccountType.business
                      ? SubscriptionTier.business
                      : SubscriptionTier.free),
              givesAccess:
                  (accessTier ??
                      (profile.accountType == AccountType.business
                          ? SubscriptionTier.business
                          : SubscriptionTier.free)) !=
                  SubscriptionTier.free,
              assignedTier:
                  accessTier ??
                  (profile.accountType == AccountType.business
                      ? SubscriptionTier.business
                      : null),
            ),
          ),
        ],
        authSessionProvider.overrideWith(SignedInAuthSession.new),
        profileRepositoryProvider.overrideWithValue(repo),
        postRepositoryProvider.overrideWithValue(posts),
        businessRepositoryProvider.overrideWithValue(
          businessRepository ?? _EmptyBusinessRepository(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ProfilePage(
          did: isOwnProfile ? null : Did.parse('did:plc:maker'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final class _BusinessProfileRegistryStorage implements SessionRegistryStorage {
  new(this.registry);
  SessionRegistry registry;
  @override
  Future<SessionRegistry> read() async => registry;
  @override
  Future<void> write(SessionRegistry registry) async =>
      this.registry = registry;
}

final class _EmptyBusinessRepository extends Fake
    implements BusinessRepository {
  int profileEventListCalls = 0;

  @override
  Future<BusinessEventPage> listProfileEvents(
    AtIdentifier owner, {
    String? cursor,
    int limit = 10,
  }) async {
    profileEventListCalls++;
    return const BusinessEventPage(items: []);
  }
}
