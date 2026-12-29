import 'dart:async';

import 'package:craftsky_app/app_dependencies.dart';
import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/widgets/post_image_gallery.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/moderation/models/moderation_metadata.dart';
import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/profile/pages/profile_mutual_followers_page.dart';
import 'package:craftsky_app/profile/pages/profile_page.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/providers/profile_reselect_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card.dart';
import 'package:craftsky_app/profile/widgets/profile_actions.dart';
import 'package:craftsky_app/profile/widgets/profile_craft_chips.dart';
import 'package:craftsky_app/profile/widgets/profile_customisation_theme.dart';
import 'package:craftsky_app/profile/widgets/profile_identity.dart';
import 'package:craftsky_app/profile/widgets/profile_meta_section.dart';
import 'package:craftsky_app/profile/widgets/profile_sliver_app_bar.dart';
import 'package:craftsky_app/profile/widgets/profile_stats.dart';
import 'package:craftsky_app/profile/widgets/profile_tab_bar.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/safety/guide_data.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/image/image_cache_providers.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/mutations/pds_record_operation_controller.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/shared/widgets/notification_destination_error_state.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/auth_session_fakes.dart';
import '../fakes/image_cache_fakes.dart';
import '../fakes/recording_messenger.dart';
import '../feed/fakes/fake_post_repository.dart';
import '../test_support/deterministic_pump.dart';
import '../test_support/member_browsing_context.dart';
import '../test_support/post_fixtures.dart';
import 'fakes/fake_profile_repository.dart';

final _emptyPostRepository = FakePostRepository(
  onListByAuthor: (_, {cursor, limit}) async => const PostPage(items: []),
  onListCommentsByAuthor: (_, {cursor, limit}) async =>
      const PostPage(items: []),
);

void main() {
  group('ProfilePage', () {
    testWidgets(
      'guest profile opens Posts and shows summary stats and account prompts',
      (tester) async {
        var follows = 0;
        final profile = Profile(
          did: 'did:plc:alice',
          handle: 'alice.test',
          displayName: 'Alice',
          crafts: const [],
          createdAt: DateTime.utc(2026),
          postsLast7Days: 3,
          projectCount: 2,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              testGuestBrowsingOverride,
              authSessionProvider.overrideWith(SignedOutAuthSession.new),
              profileRepositoryProvider.overrideWithValue(
                FakeProfileRepository(
                  onFetch: (_) async => profile,
                  onFollow: (_) async {
                    follows++;
                    return profile;
                  },
                ),
              ),
              postRepositoryProvider.overrideWithValue(_emptyPostRepository),
              activeLanguagePreferencesProvider.overrideWithValue(
                const LanguagePreferences(
                  primaryLanguage: 'en',
                  contentLanguages: ['en'],
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: profile.did),
            ),
          ),
        );
        await pumpUntilFound(
          tester,
          find.byType(ProfileTabBar),
          description: 'guest profile tabs',
        );
        await tester.pumpAndSettle();
        final tabBar = tester.widget<TabBar>(find.byType(TabBar));
        expect(tabBar.controller!.index, 0);
        expect(
          tester.widget<ProfileTabBar>(find.byType(ProfileTabBar)).tabs.first,
          ProfileTab.posts,
        );
        expect(find.text('Joined'), findsOneWidget);
        expect(find.text('Last 7 days'), findsOneWidget);
        await tester.ensureVisible(find.text('Follow').last);
        await tester.tap(find.text('Follow').last);
        await tester.pumpAndSettle();
        expect(find.text('Join CraftSky'), findsOneWidget);
        expect(follows, 0);
        await tester.ensureVisible(find.text('Explore CraftSky'));
        await tester.tap(find.text('Explore CraftSky'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byTooltip('More profile actions').hitTestable().last,
        );
        await tester.pumpAndSettle();
        expect(find.text('Share card'), findsNothing);
        await tester.ensureVisible(find.text('Report profile'));
        await tester.tap(find.text('Report profile'));
        await tester.pumpAndSettle();
        expect(find.text('Report profile'), findsOneWidget);
        expect(find.text('Join CraftSky'), findsNothing);
        await tester.tap(find.text('Spam, misleading or off-topic content'));
        await tester.pump();
        expect(find.text('Contact email (optional)'), findsOneWidget);
      },
    );

    for (final ownProfile in [false, true]) {
      for (final disableAnimations in [false, true]) {
        testWidgets(
          'profile back-to-top resets nested scrolling '
          '(own: $ownProfile, reduced motion: $disableAnimations)',
          (tester) async {
            final profile = Profile(
              did: ownProfile ? 'did:plc:test' : 'did:plc:other',
              handle: 'alice.bsky.social',
              displayName: 'Alice',
              crafts: const [],
            );
            final page = PostPage(
              items: List.generate(
                30,
                (index) => postFixture(rkey: 'post$index', text: 'Post $index'),
              ),
            );
            await tester.pumpWidget(
              ProviderScope(
                overrides: [
                  testMemberBrowsingOverride,
                  authSessionProvider.overrideWith(SignedInAuthSession.new),
                  profileRepositoryProvider.overrideWithValue(
                    FakeProfileRepository(onFetch: (_) async => profile),
                  ),
                  postRepositoryProvider.overrideWithValue(
                    FakePostRepository(
                      onListByAuthor: (_, {cursor, limit}) async => page,
                      onListProjectsByAuthor: (_, {cursor, limit}) async =>
                          page,
                      onListCommentsByAuthor: (_, {cursor, limit}) async =>
                          page,
                      onListRepostsByAuthor: (_, {cursor, limit}) async => page,
                    ),
                  ),
                  activeLanguagePreferencesProvider.overrideWithValue(
                    const LanguagePreferences(
                      primaryLanguage: 'en',
                      contentLanguages: ['en'],
                    ),
                  ),
                ],
                child: MaterialApp(
                  theme: AppTheme.lightThemeData,
                  localizationsDelegates: appLocalizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: disableAnimations),
                    child: child!,
                  ),
                  home: ownProfile
                      ? const ProfilePage()
                      : ProfilePage(did: profile.did),
                ),
              ),
            );
            await pumpUntilFound(
              tester,
              find.byType(ProfileTabBar),
              description: 'profile tabs',
            );
            await tester.pumpAndSettle();
            expect(find.byTooltip('Back to top'), findsNothing);
            final nested = tester.state<NestedScrollViewState>(
              find.byType(NestedScrollView),
            );
            for (final tab in [
              'Projects',
              'Posts',
              'Comments & replies',
              'Reposts',
            ]) {
              await tester.tap(find.widgetWithText(Tab, tab));
              await tester.pumpAndSettle();
              await tester.drag(
                find.byType(CustomScrollView).last,
                const Offset(0, -1400),
              );
              await tester.pumpAndSettle();
              expect(nested.outerController.offset, greaterThan(0));
              expect(nested.innerController.offset, greaterThan(0));
              expect(find.byTooltip('Back to top'), findsOneWidget);
              await tester.tap(find.byTooltip('Back to top'));
              await tester.pumpAndSettle();
              expect(nested.outerController.offset, 0);
              expect(nested.innerController.offset, 0);
              expect(find.byTooltip('Back to top'), findsNothing);
            }
            if (ownProfile) {
              await tester.drag(
                find.byType(CustomScrollView).last,
                const Offset(0, -1400),
              );
              await tester.pumpAndSettle();
              ProviderScope.containerOf(
                tester.element(find.byType(ProfilePage)),
              ).read(profileReselectProvider.notifier).reselect();
              await tester.pumpAndSettle();
              expect(nested.outerController.offset, 0);
              expect(nested.innerController.offset, 0);
            }
          },
        );
      }
    }

    testWidgets('shows a profile shell skeleton during the initial fetch', (
      tester,
    ) async {
      final pending = Completer<Profile>();
      final repo = FakeProfileRepository(onFetch: (_) => pending.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            profileRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:alice')),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CraftskySkeleton), findsOneWidget);
      expect(find.byType(PostCardSkeleton), findsOneWidget);
    });

    testWidgets('remote collection tabs refresh their posts', (
      tester,
    ) async {
      var profileFetches = 0;
      var postFetches = 0;
      var projectFetches = 0;
      var commentFetches = 0;
      var repostFetches = 0;
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: const [],
      );
      final repo = FakeProfileRepository(
        onFetch: (_) async {
          profileFetches++;
          return profile;
        },
      );
      final posts = FakePostRepository(
        onListByAuthor: (_, {cursor, limit}) async {
          postFetches++;
          return const PostPage(items: []);
        },
        onListProjectsByAuthor: (_, {cursor, limit}) async {
          projectFetches++;
          return const PostPage(items: []);
        },
        onListCommentsByAuthor: (_, {cursor, limit}) async {
          commentFetches++;
          return const PostPage(items: []);
        },
        onListRepostsByAuthor: (_, {cursor, limit}) async {
          repostFetches++;
          return const PostPage(items: []);
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(posts),
            activeLanguagePreferencesProvider.overrideWithValue(
              const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:alice')),
          ),
        ),
      );
      await pumpUntilFound(
        tester,
        find.byType(ProfileTabBar),
        description: 'the profile collection tabs',
      );

      for (final entry in const {
        'Projects': 'projects',
        'Posts': 'posts',
        'Comments & replies': 'comments',
        'Reposts': 'reposts',
      }.entries) {
        await tester.tap(find.widgetWithText(Tab, entry.key));
        await tester.pumpAndSettle();

        final scrollView = tester.widget<CustomScrollView>(
          find.byKey(PageStorageKey<String>('profile_tab_${entry.value}')),
        );
        expect(scrollView.physics, isA<BouncingScrollPhysics>());
        await tester
            .widget<YarnRefreshScrollView>(find.byType(YarnRefreshScrollView))
            .onRefresh();
        await tester.pumpAndSettle();
      }

      expect(profileFetches, 1);
      expect(postFetches, greaterThanOrEqualTo(2));
      expect(projectFetches, greaterThanOrEqualTo(2));
      expect(commentFetches, greaterThanOrEqualTo(2));
      expect(repostFetches, greaterThanOrEqualTo(2));
    });

    testWidgets('signed-in self profile renders identity + edit actions', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:test',
        handle: 'test.bsky.social',
        displayName: 'Test User',
        pronouns: 'they/them',
        description: 'Sewist in Bristol',
        crafts: ['sewing', 'quilting'],
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);

      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            sharedPreferencesProvider.overrideWithValue(preferences),
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            activeLanguagePreferencesProvider.overrideWithValue(
              const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('they/them'), findsOneWidget);

      // 'Test User' appears in the (faded) collapsed app-bar title
      // as well as the identity block — both are in the tree at all
      // times, with opacity tied to scroll.
      expect(find.text('Test User'), findsWidgets);
      expect(find.text('Sewist in Bristol'), findsOneWidget);
      expect(find.text('Edit profile'), findsOneWidget);
      // Settings is icon-only in the action row plus the cog in the
      // collapsed-state trailing slot — assert by icon, not text.
      expect(find.byIcon(CraftskyIconsBold.settings), findsWidgets);

      expect(find.text('New post'), findsOneWidget);
      await tester.tap(find.text('New post'));
      await tester.pumpAndSettle();

      expect(find.text('Regular post'), findsOneWidget);
      expect(find.text('Project post'), findsOneWidget);
      await tester.tap(find.text('Project post'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('craftType-select-button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'UT-010 equal handles with different DIDs render visitor actions',
      (tester) async {
        final profile = Profile(
          did: 'did:plc:other',
          handle: 'test.bsky.social',
          displayName: 'Other Test User',
          crafts: const [],
        );
        final repo = FakeProfileRepository(onFetch: (_) async => profile);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              collectionListProvider(profile.did)
                  .overrideWith((_) async => <Json>[]),
              testMemberBrowsingOverride,
              authSessionProvider.overrideWith(SignedInAuthSession.new),
              profileRepositoryProvider.overrideWithValue(repo),
              postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            ],
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:test')),
            ),
          ),
        );
        await pumpUntilFound(
          tester,
          find.text('Follow'),
          description: 'the visitor profile actions',
        );

        expect(find.text('Follow'), findsOneWidget);
        expect(find.text('Edit profile'), findsNothing);
        expect(find.text('New post'), findsNothing);
      },
    );

    testWidgets('UT-010 same DID with changed handle renders self actions', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:test',
        handle: 'test.changed.example',
        displayName: 'Test User',
        crafts: const [],
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:other')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Edit profile'), findsOneWidget);
      expect(find.text('Follow'), findsNothing);
      expect(find.text('New post'), findsOneWidget);
    });

    testWidgets(
      'visitor profile renders Follow and keeps Mute in More actions',
      (
        tester,
      ) async {
        final profile = Profile(
          did: 'did:plc:other',
          handle: 'alice.bsky.social',
          displayName: 'Alice',
          crafts: [],
          followingCount: 7,
          followerCount: 9,
          mutualFollowerCount: 12,
          postsLast7Days: 2,
          postCount: 5,
          projectCount: 0,
          createdAt: DateTime.now().subtract(const Duration(days: 30)),
        );
        final repo = FakeProfileRepository(onFetch: (_) async => profile);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              testMemberBrowsingOverride,
              authSessionProvider.overrideWith(SignedInAuthSession.new),
              profileRepositoryProvider.overrideWithValue(repo),
              postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            ],
            child: MessengerScope(
              messenger: RecordingMessenger(),
              child: MaterialApp(
                theme: AppTheme.lightThemeData,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: ProfilePage(did: Did.parse('did:plc:alice')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Follow'), findsOneWidget);
        expect(find.text('Unfollow'), findsNothing);
        expect(find.byTooltip('Mute account'), findsNothing);
        expect(find.byTooltip('Share'), findsNothing);
        expect(find.text('Edit profile'), findsNothing);
        expect(find.text('following'), findsNothing);
        expect(find.text('followers'), findsNothing);
        await tester.ensureVisible(find.text('2 posts'));
        expect(find.text('2 posts'), findsOneWidget);
        expect(find.text('Last 7 days'), findsOneWidget);
        expect(find.text('0'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ProfileStats),
            matching: find.text('Projects'),
          ),
          findsOneWidget,
        );
        expect(find.text('12 mutual followers'), findsOneWidget);
        expect(find.text('Non CraftSky profile'), findsNothing);
      },
    );

    testWidgets('applies the profile colour only above the tab bar', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: const [],
        postsLast7Days: 2,
        customisation: const ProfileCustomisation(colour: 'orchid'),
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:other')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final statsContext = tester.element(find.byType(ProfileStats));
      final header = tester.widget<ColoredBox>(
        find.byKey(const Key('profile-header-background')),
      );
      final avatar = tester.widget<Container>(
        find.byKey(const Key('profile-avatar-border')),
      );
      final avatarBorder =
          (avatar.decoration! as BoxDecoration).border! as Border;
      expect(
        Theme.of(statsContext).colorScheme.primary,
        const Color(0xFFB615D6),
      );
      expect(header.color, const Color(0xFFB615D6));
      expect(avatarBorder.top.color, const Color(0xFFB615D6));
      expect(
        find.byKey(const Key('profile-header-background-illustration')),
        findsNothing,
      );
      expect(
        Theme.of(
          tester.element(find.byType(ProfileTabBar)),
        ).colorScheme.primary,
        AppTheme.lightThemeData.colorScheme.primary,
      );
    });

    testWidgets('expanded header grows with the system text scale', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                ProfileSliverAppBar(
                  handle: 'alice.bsky.social',
                  displayName: 'Alice',
                  actions: SelfProfileActionSet(
                    onEdit: () {},
                    onSettings: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final sliverAppBar = tester.widget<SliverAppBar>(
        find.byType(SliverAppBar),
      );
      expect(
        sliverAppBar.expandedHeight,
        greaterThan(ProfileSliverAppBar.expandedHeight),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('expanded header reserves space for wrapped craft chips', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                ProfileSliverAppBar(
                  handle: 'craftsky.social',
                  displayName: 'Craftsky',
                  crafts: const ['sewing', 'sewing', 'sewing', 'sewing'],
                  actions: VisitorProfileActionSet(
                    isFollowing: true,
                    isBusy: false,
                    onFollowToggle: () {},
                    onShare: () {},
                    onReport: () {},
                    onMuteToggle: () {},
                    onBlockToggle: () {},
                  ),
                ),
                const SliverToBoxAdapter(
                  child: SizedBox(key: Key('profile-content-start'), height: 1),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final sewingLabels = find.text('Sewing');
      final firstCraftTop = tester.getTopLeft(sewingLabels.at(0)).dy;
      final lastCraftTop = tester.getTopLeft(sewingLabels.at(3)).dy;
      final craftsBottom = tester
          .getBottomLeft(find.byType(ProfileCraftChips))
          .dy;
      final contentTop = tester
          .getTopLeft(find.byKey(const Key('profile-content-start')))
          .dy;
      expect(lastCraftTop, greaterThan(firstCraftTop));
      expect(craftsBottom, lessThanOrEqualTo(contentTop));
      expect(tester.takeException(), isNull);
    });

    testWidgets('rail profile header does not reserve a drawer-button gap', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                ProfileSliverAppBar(
                  handle: 'alice.bsky.social',
                  displayName: 'Alice',
                  actions: SelfProfileActionSet(
                    onEdit: () {},
                    onSettings: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final appBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      final title = tester.widget<Positioned>(
        find.byKey(const Key('profile-sliver-collapsed-title')),
      );
      final context = tester.element(find.byType(ProfileSliverAppBar));
      expect(appBar.automaticallyImplyLeading, isFalse);
      expect(appBar.leading, isNull);
      expect(title.left, Theme.of(context).extension<SpacingTheme>()!.sp4);
    });

    testWidgets('collapsed business app bar omits the business label', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                ProfileSliverAppBar(
                  handle: 'craftsky.social',
                  displayName: 'Craftsky',
                  isBusiness: true,
                  actions: VisitorProfileActionSet(
                    isFollowing: true,
                    isBusy: false,
                    onFollowToggle: () {},
                    onShare: () {},
                    onReport: () {},
                    onMuteToggle: () {},
                    onBlockToggle: () {},
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 1200)),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final collapsedTitle = find.byKey(
        const Key('profile-sliver-collapsed-title'),
      );
      expect(
        find.descendant(of: collapsedTitle, matching: find.text('Business')),
        findsNothing,
      );
      expect(find.byIcon(CraftskyIcons.storefront), findsOneWidget);

      final appBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      controller.jumpTo(appBar.expandedHeight! - kToolbarHeight);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('profile divider fades in as the header collapses', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                ProfileSliverAppBar(
                  handle: 'alice.bsky.social',
                  displayName: 'Alice',
                  crafts: const ['quilting'],
                  actions: SelfProfileActionSet(
                    onEdit: () {},
                    onSettings: () {},
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 1200)),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      final appBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      final divider = find.byKey(const Key('profile-sliver-divider'));
      expect(appBar.shape, const Border());
      expect(tester.widget<Opacity>(divider).opacity, 0);

      final collapseRange = appBar.expandedHeight! - kToolbarHeight;
      controller.jumpTo(collapseRange / 2);
      await tester.pump();
      expect(
        tester.widget<Opacity>(divider).opacity,
        inInclusiveRange(0.45, 0.55),
      );

      controller.jumpTo(collapseRange);
      await tester.pump();
      expect(tester.widget<Opacity>(divider).opacity, 1);
    });

    for (final visitor in [false, true]) {
      for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
        testWidgets(
          'profile menu has no surface: visitor=$visitor, $themeMode',
          (tester) async {
            final controller = ScrollController();
            addTearDown(controller.dispose);
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.lightThemeData,
                darkTheme: AppTheme.darkThemeData,
                themeMode: themeMode,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: AppShellDrawerScope(
                  openDrawer: () {},
                  isDrawerOpen: false,
                  child: Scaffold(
                    body: CustomScrollView(
                      controller: controller,
                      slivers: [
                        ProfileCustomisationTheme(
                          customisation: const ProfileCustomisation(
                            colour: 'orchid',
                          ),
                          child: ProfileSliverAppBar(
                            handle: 'alice.bsky.social',
                            actions: visitor
                                ? VisitorProfileActionSet(
                                    isFollowing: false,
                                    isBusy: false,
                                    onFollowToggle: () {},
                                    onShare: () {},
                                    onReport: () {},
                                    onMuteToggle: () {},
                                    onBlockToggle: () {},
                                  )
                                : SelfProfileActionSet(
                                    onEdit: () {},
                                    onSettings: () {},
                                  ),
                          ),
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 1200)),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();

            final appBar = tester.widget<SliverAppBar>(
              find.byType(SliverAppBar),
            );
            final title = tester.widget<Positioned>(
              find.byKey(const Key('profile-sliver-collapsed-title')),
            );
            final scheme =
                (themeMode == ThemeMode.dark
                        ? AppTheme.darkThemeData
                        : AppTheme.lightThemeData)
                    .colorScheme;
            IconButton menuButton() => tester.widget<IconButton>(
              find.widgetWithIcon(IconButton, CraftskyIconsBold.menu),
            );

            expect(
              menuButton().style?.backgroundColor?.resolve({}),
              Colors.transparent,
            );
            expect(
              menuButton().style?.foregroundColor?.resolve({}),
              Colors.white,
            );
            expect(title.left, 56);

            controller.jumpTo(appBar.expandedHeight! - kToolbarHeight);
            await tester.pump();

            expect(
              menuButton().style?.backgroundColor?.resolve({}),
              Colors.transparent,
            );
            expect(
              menuButton().style?.foregroundColor?.resolve({}),
              scheme.onSurface,
            );
            final trailingButton = tester.widget<IconButton>(
              find.widgetWithIcon(
                IconButton,
                visitor ? CraftskyIconsBold.more : CraftskyIconsBold.settings,
              ),
            );
            expect(
              trailingButton.style?.backgroundColor?.resolve({}),
              Colors.transparent,
            );
            expect(
              trailingButton.style?.foregroundColor?.resolve({}),
              scheme.onSurface,
            );
          },
        );
      }
    }

    testWidgets('profile back button follows expanded header contrast', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: CustomScrollView(
                        controller: controller,
                        slivers: [
                          ProfileCustomisationTheme(
                            customisation: const ProfileCustomisation(
                              colour: 'orchid',
                            ),
                            child: ProfileSliverAppBar(
                              handle: 'alice.bsky.social',
                              actions: SelfProfileActionSet(
                                onEdit: () {},
                                onSettings: () {},
                              ),
                            ),
                          ),
                          const SliverToBoxAdapter(
                            child: SizedBox(height: 1200),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                child: const Text('Open profile'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();

      final appBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      final onSurface = AppTheme.lightThemeData.colorScheme.onSurface;
      final expandedForeground = profileColour(
        profileColourBundles['orchid']!.foreground,
      );
      BackButton backButton() =>
          tester.widget<BackButton>(find.byType(BackButton));

      expect(
        backButton().style?.backgroundColor?.resolve({}),
        Colors.transparent,
      );
      expect(
        backButton().style?.foregroundColor?.resolve({}),
        expandedForeground,
      );

      controller.jumpTo(appBar.expandedHeight! - kToolbarHeight);
      await tester.pump();

      expect(
        backButton().style?.backgroundColor?.resolve({}),
        Colors.transparent,
      );
      expect(backButton().style?.foregroundColor?.resolve({}), onSurface);
    });

    testWidgets('replaces the banner image with the configured local texture', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        banner: 'https://example.test/old-banner.jpg',
        crafts: const [],
        customisation: const ProfileCustomisation(background: 'craft-sewing'),
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:other')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('profile-header-background')),
        findsOneWidget,
      );
      expect(
        tester
            .getSize(find.byKey(const Key('profile-header-background')))
            .height,
        128,
      );
      expect(
        find.byKey(const Key('profile-header-background-texture')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('profile-avatar-frame')), findsNothing);
      expect(
        find.byKey(const Key('profile-banner-viewer-target')),
        findsNothing,
      );
    });

    testWidgets(
      'places crafts below the handle and bio after the profile actions',
      (tester) async {
        final profile = Profile(
          did: 'did:plc:other',
          handle: 'alice.bsky.social',
          displayName: 'Alice',
          description: 'A patient patchworker.',
          crafts: const ['quilting'],
          postsLast7Days: 2,
        );
        final repo = FakeProfileRepository(onFetch: (_) async => profile);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              collectionListProvider(profile.did)
                  .overrideWith((_) async => <Json>[]),
              testMemberBrowsingOverride,
              authSessionProvider.overrideWith(SignedInAuthSession.new),
              profileRepositoryProvider.overrideWithValue(repo),
              postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            ],
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:alice')),
            ),
          ),
        );
        await pumpUntilFound(
          tester,
          find.text('Follow'),
          description: 'the visitor profile actions',
        );

        final identity = tester.widget<ProfileIdentity>(
          find.byType(ProfileIdentity),
        );
        final handleY = tester
            .getTopLeft(
              find.descendant(
                of: find.byType(ProfileIdentity),
                matching: find.text('@alice.bsky.social'),
              ),
            )
            .dy;
        final bioY = tester.getTopLeft(find.text('A patient patchworker.')).dy;
        final craftY = tester.getTopLeft(find.text('Quilting')).dy;
        final statsY = tester.getTopLeft(find.text('2 posts')).dy;
        final actionsY = tester.getTopLeft(find.text('Follow')).dy;
        final tabBarY = tester.getTopLeft(find.byType(TabBar)).dy;

        expect(identity.centered, isTrue);
        expect(
          find.descendant(
            of: find.byType(ProfileSliverAppBar),
            matching: find.text('Quilting'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(ProfileMetaSection),
            matching: find.text('Quilting'),
          ),
          findsNothing,
        );
        expect(handleY, lessThan(craftY));
        expect(craftY, lessThan(statsY));
        expect(statsY, lessThan(actionsY));
        expect(actionsY, lessThan(bioY));
        expect(bioY, lessThan(tabBarY));
      },
    );

    testWidgets(
      'blocked profile renders only identity, annotation, and actions',
      (tester) async {
        final profile = Profile(
          did: 'did:plc:other',
          handle: 'alice.bsky.social',
          displayName: 'Alice',
          description: 'must not render',
          crafts: const ['quilting'],
          followerCount: 99,
          blocking: true,
        );
        final repo = FakeProfileRepository(onFetch: (_) async => profile);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              testMemberBrowsingOverride,
              authSessionProvider.overrideWith(SignedInAuthSession.new),
              profileRepositoryProvider.overrideWithValue(repo),
              postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            ],
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:alice')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Blocked by you'), findsOneWidget);
        expect(find.text('must not render'), findsNothing);
        expect(find.text('quilting'), findsNothing);
        expect(find.text('99'), findsNothing);
        expect(find.text('Follow'), findsNothing);
        expect(find.text('Posts'), findsNothing);

        await tester.tap(find.byTooltip('More profile actions'));
        await tester.pumpAndSettle();
        expect(find.text('Unblock account'), findsOneWidget);
        expect(find.text('Mute account'), findsNothing);
        expect(find.text('Report profile'), findsOneWidget);
      },
    );

    testWidgets('block action confirms public consequence before mutation', (
      tester,
    ) async {
      var blockCalls = 0;
      String? blockTarget;
      final account = AccountKey('did:plc:test');
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: const [],
      );
      final repo = FakeProfileRepository(
        onFetch: (_) async => profile,
        onBlock: (target, operationKey) async {
          blockCalls++;
          blockTarget = target;
          expect(operationKey, isNotEmpty);
          return const ProfileRelationship(blocking: true);
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            accountRelationshipRepositoryProvider(
              account,
            ).overrideWith((ref) async => repo),
            pdsRecordOperationControllerProvider.overrideWithValue(
              PdsRecordOperationController(schedule: (_, _) {}),
            ),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MessengerScope(
            messenger: RecordingMessenger(),
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:alice')),
            ),
          ),
        ),
      );
      await pumpUntilFound(
        tester,
        find.text('Follow'),
        description: 'the blockable visitor profile',
      );

      await tester.tap(find.byTooltip('More profile actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Block account'));
      await tester.tap(find.text('Block account'));
      await tester.pumpAndSettle();
      expect(find.text('Block this account?'), findsOneWidget);
      expect(find.textContaining('public on the AT Protocol'), findsOneWidget);
      expect(blockCalls, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Block account'));
      await tester.pumpAndSettle();
      expect(blockCalls, 1);
      expect(blockTarget, 'did:plc:other');
      expect(find.text('Blocked by you'), findsOneWidget);
    });

    testWidgets(
      'More menu mutes in expanded and collapsed profiles',
      (
        tester,
      ) async {
        var muteCalls = 0;
        final account = AccountKey('did:plc:test');
        final profile = Profile(
          did: 'did:plc:other',
          handle: 'alice.bsky.social',
          displayName: 'Alice',
          crafts: const [],
        );
        final repo = FakeProfileRepository(
          onFetch: (_) async => profile,
          onMute: (target) async {
            expect(target, 'did:plc:other');
            muteCalls++;
            return const ProfileRelationship(muted: true);
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              testMemberBrowsingOverride,
              authSessionProvider.overrideWith(SignedInAuthSession.new),
              profileRepositoryProvider.overrideWithValue(repo),
              accountRelationshipRepositoryProvider(
                account,
              ).overrideWith((ref) async => repo),
              postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            ],
            child: MessengerScope(
              messenger: RecordingMessenger(),
              child: MaterialApp(
                theme: AppTheme.lightThemeData,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: ProfilePage(did: Did.parse('did:plc:alice')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byTooltip('Mute account'), findsNothing);
        await tester.tap(
          find.byTooltip('More profile actions').hitTestable().first,
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Mute account'));
        await tester.tap(find.text('Mute account'));
        await tester.pumpAndSettle();

        expect(muteCalls, 1);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('Muted account'), findsOneWidget);
        expect(find.byTooltip('Unmute account'), findsNothing);
        await tester.tap(
          find.byTooltip('More profile actions').hitTestable().first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Unmute account'), findsOneWidget);
        Navigator.of(tester.element(find.text('Unmute account'))).pop();
        await tester.pumpAndSettle();
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -600),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byTooltip('More profile actions').hitTestable().first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Unmute account'), findsOneWidget);
      },
    );

    testWidgets('warned profile shows generic warning copy', (tester) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
        moderation: const ModerationMetadata(warningKind: 'profile'),
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:alice')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('This profile may not follow CraftSky community guidelines.'),
        findsOneWidget,
      );
      expect(find.textContaining('raw unsafe reason fixture'), findsNothing);
    });

    testWidgets('profile load failure hides raw exception diagnostics', (
      tester,
    ) async {
      final repo = FakeProfileRepository(
        onFetch: (_) async =>
            throw StateError('profile fetch failed for did:plc:alice'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:alice')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text("That didn't load"), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.textContaining('profile fetch failed'), findsNothing);
      expect(find.textContaining('did:plc:alice'), findsNothing);
    });

    testWidgets('profile 404 shows permanent notification recovery actions', (
      tester,
    ) async {
      final repo = FakeProfileRepository(
        onFetch: (_) async => throw const ApiBadRequest(
          'profile_not_found',
          details: ApiFailureDetails(statusCode: 404),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:missing')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('This is no longer available'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Back'), findsOneWidget);
      expect(
        find.widgetWithText(TextButton, 'View notifications'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('permanent refresh error hides previously loaded profile', (
      tester,
    ) async {
      var calls = 0;
      final repo = FakeProfileRepository(
        onFetch: (_) async {
          if (calls++ == 0) {
            return Profile(
              did: 'did:plc:alice',
              handle: 'alice.bsky.social',
              displayName: 'Previously loaded private profile',
              crafts: const [],
            );
          }
          throw const ApiBadRequest(
            'profile_not_found',
            details: ApiFailureDetails(statusCode: 404),
          );
        },
      );
      final container = ProviderContainer(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          profileRepositoryProvider.overrideWithValue(repo),
          postRepositoryProvider.overrideWithValue(_emptyPostRepository),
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
            home: ProfilePage(did: Did.parse('did:plc:alice')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Previously loaded private profile'), findsWidgets);

      container.invalidate(
        userProfileProvider(
          Did.parse('did:plc:alice'),
          audience: testMemberBrowsingAudience,
        ),
      );
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('This is no longer available'), findsOneWidget);
      expect(find.text('Previously loaded private profile'), findsNothing);
    });

    testWidgets('transient profile failure retries only the destination load', (
      tester,
    ) async {
      var calls = 0;
      final repo = FakeProfileRepository(
        onFetch: (_) async {
          if (calls++ == 0) throw const ApiServerError('http_500');
          return Profile(
            did: 'did:plc:alice',
            handle: 'alice.bsky.social',
            displayName: 'Loaded after retry',
            crafts: const [],
          );
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          retry: (_, _) => null,
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:alice')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
      expect(calls, 1);

      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('Loaded after retry'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(NotificationDestinationErrorState),
          matching: find.text('Retry'),
        ),
        findsNothing,
      );
    });

    testWidgets('transient profile refresh keeps destination Retry available', (
      tester,
    ) async {
      var calls = 0;
      final repo = FakeProfileRepository(
        onFetch: (_) async {
          if (calls++ == 0) {
            return Profile(
              did: 'did:plc:alice',
              handle: 'alice.bsky.social',
              displayName: 'Authenticated cached profile',
              crafts: const [],
            );
          }
          throw const ApiServerError('http_500');
        },
      );
      final container = ProviderContainer(
        overrides: [
          testMemberBrowsingOverride,
          authSessionProvider.overrideWith(SignedInAuthSession.new),
          profileRepositoryProvider.overrideWithValue(repo),
          postRepositoryProvider.overrideWithValue(_emptyPostRepository),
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
            home: ProfilePage(did: Did.parse('did:plc:alice')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Authenticated cached profile'), findsWidgets);

      container.invalidate(
        userProfileProvider(
          Did.parse('did:plc:alice'),
          audience: testMemberBrowsingAudience,
        ),
      );
      await tester.pumpAndSettle();

      expect(calls, 2);
      expect(find.text('Authenticated cached profile'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(NotificationDestinationErrorState),
          matching: find.widgetWithText(TextButton, 'Retry'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('profile load failure on pushed route can navigate back', (
      tester,
    ) async {
      final repo = FakeProfileRepository(
        onFetch: (_) async => throw StateError('profile fetch failed'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              ProfilePage(did: Did.parse('did:plc:missing')),
                        ),
                      );
                    },
                    child: const Text('Open profile'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open profile'));
      await tester.pumpAndSettle();

      expect(find.text("That didn't load"), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);

      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();

      expect(find.text('Open profile'), findsOneWidget);
      expect(find.text("That didn't load"), findsNothing);
    });

    testWidgets('visitor profile report action submits through report sheet', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
      );
      String? submittedTarget;
      ReportSubmission? submitted;
      final messenger = RecordingMessenger();
      final repo = FakeProfileRepository(
        onFetch: (_) async => profile,
        onReport: (handleOrDid, submission) async {
          submittedTarget = handleOrDid;
          submitted = submission;
          return const ReportResult(reportId: 'report-1', status: 'accepted');
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MessengerScope(
            messenger: messenger,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:alice')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More profile actions'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Report profile'));
      await tester.tap(find.text('Report profile'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Spam, misleading or off-topic content'));
      await tester.pump();
      await tester.tap(find.text('Spam'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChunkyButton, 'Submit'));
      await tester.pumpAndSettle();

      expect(submittedTarget, 'did:plc:other');
      expect(submitted?.reasonType, 'spam');
      expect(find.text('Report profile'), findsNothing);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProfilePage)),
      );
      final acknowledgement = messenger.calls.single;
      expect(acknowledgement.$1, 'info');
      expect(
        acknowledgement.$2,
        '${l10n.reportSubmitSuccess} ${safetyGuide['reportSupport']}',
      );
      expect(acknowledgement.$3?.label, l10n.safetyFindSupport);
    });

    testWidgets(
      'mutual followers opens a full page and returns to the profile',
      (
        tester,
      ) async {
        final cursors = <String?>[];
        String? mutualFollowersTarget;
        final profile = Profile(
          did: 'did:plc:other',
          handle: 'bob.bsky.social',
          displayName: 'Bob',
          crafts: [],
          mutualFollowerCount: 12,
        );
        final repo = FakeProfileRepository(
          onFetch: (_) async => profile,
          onListMutualFollowers: (target, {cursor, limit}) async {
            mutualFollowersTarget = target;
            cursors.add(cursor);
            if (cursor == 'next-mutuals') {
              return ProfileAccountPage(
                totalCount: 12,
                items: [
                  ProfileAccountSummary(
                    did: 'did:plc:dana',
                    handle: 'dana.craftsky.social',
                    displayName: 'Dana',
                    isCraftskyProfile: true,
                  ),
                ],
              );
            }
            return ProfileAccountPage(
              totalCount: 12,
              cursor: 'next-mutuals',
              items: [
                ProfileAccountSummary(
                  did: 'did:plc:carol',
                  handle: 'carol.craftsky.social',
                  displayName: 'Carol',
                  isCraftskyProfile: true,
                ),
              ],
            );
          },
        );

        final router = GoRouter(
          initialLocation: '/profiles/did%3Aplc%3Aother',
          routes: [
            GoRoute(
              path: '/profiles/:did',
              builder: (_, state) => ProfilePage(
                did: Did.parse(state.pathParameters['did']!),
              ),
              routes: [
                GoRoute(
                  path: 'mutual-followers',
                  builder: (context, state) => ProfileMutualFollowersRoute(
                    did: Did.parse(state.pathParameters['did']!),
                  ).build(context, state),
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              testMemberBrowsingOverride,
              authSessionProvider.overrideWith(SignedInAuthSession.new),
              profileRepositoryProvider.overrideWithValue(repo),
              postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            ],
            child: MaterialApp.router(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('12 mutual followers'));
        await tester.pumpAndSettle();

        expect(
          router.state.uri.path,
          ProfileMutualFollowersRoute(did: Did.parse('did:plc:other')).location,
        );
        expect(find.byType(ProfileMutualFollowersPage), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(BackButton), findsOneWidget);
        expect(find.text('Mutual followers'), findsOneWidget);
        expect(find.text('Carol'), findsOneWidget);
        expect(find.text('@carol.craftsky.social'), findsOneWidget);
        expect(mutualFollowersTarget, 'did:plc:other');
        expect(cursors, [isNull]);
        expect(find.text('Load more'), findsOneWidget);

        await tester.tap(find.text('Load more'));
        await tester.pumpAndSettle();

        expect(cursors, [isNull, 'next-mutuals']);
        expect(find.text('Dana'), findsOneWidget);
        expect(find.text('@dana.craftsky.social'), findsOneWidget);
        expect(find.text('Load more'), findsNothing);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byType(ProfileMutualFollowersPage), findsNothing);
        expect(find.text('12 mutual followers'), findsOneWidget);
        expect(router.canPop(), isFalse);
      },
    );

    testWidgets('visitor profile renders Unfollow when already following', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
        viewerIsFollowing: true,
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:other')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unfollow'), findsOneWidget);
      expect(find.text('Follow'), findsNothing);
    });

    testWidgets('non-CraftSky profile shows marker and unknown counts', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'carol.bsky.social',
        displayName: 'Carol',
        crafts: [],
        isCraftskyProfile: false,
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:carol')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Non CraftSky profile'), findsOneWidget);
      expect(find.text('342'), findsNothing);
      expect(find.text('1200'), findsNothing);
      expect(find.textContaining('Joined'), findsNothing);
      expect(find.text('followers'), findsNothing);
      expect(find.text('following'), findsNothing);
    });

    testWidgets('tapping Follow updates profile from repository response', (
      tester,
    ) async {
      var followCalls = 0;
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
      );
      final repo = FakeProfileRepository(
        onFetch: (_) async => profile,
        onFollow: (_) async {
          followCalls++;
          return profile.copyWith(viewerIsFollowing: true);
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:other')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();

      expect(followCalls, 1);
      expect(find.text('Unfollow'), findsOneWidget);
      expect(find.text('Follow'), findsNothing);
      await tester.pump(const Duration(seconds: 31));
    });

    testWidgets('tapping Unfollow updates profile from repository response', (
      tester,
    ) async {
      var unfollowCalls = 0;
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
        viewerIsFollowing: true,
      );
      final repo = FakeProfileRepository(
        onFetch: (_) async => profile,
        onUnfollow: (_) async {
          unfollowCalls++;
          return profile.copyWith(viewerIsFollowing: false);
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:other')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unfollow'));
      await tester.pumpAndSettle();

      expect(unfollowCalls, 1);
      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Unfollow'), findsNothing);
      await tester.pump(const Duration(seconds: 31));
    });

    testWidgets('follow button is not re-entrant while request is in flight', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
      );
      var followCalls = 0;
      final completer = Completer<Profile>();
      final repo = FakeProfileRepository(
        onFetch: (_) async => profile,
        onFollow: (_) {
          followCalls++;
          return completer.future;
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ProfilePage(did: Did.parse('did:plc:other')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Follow'));
      await tester.pump();
      final followButton = find.widgetWithText(ChunkyButton, 'Follow');
      expect(tester.widget<ChunkyButton>(followButton).onPressed, isNull);
      await tester.tap(followButton);
      await tester.pump();

      expect(followCalls, 1);

      completer.complete(profile.copyWith(viewerIsFollowing: true));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 31));
    });

    testWidgets('failed follow restores previous state and shows error', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
      );
      final repo = FakeProfileRepository(
        onFetch: (_) async => profile,
        onFollow: (_) async => throw Exception('boom'),
      );
      final messenger = RecordingMessenger();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MessengerScope(
            messenger: messenger,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:other')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Follow'));
      await tester.pumpAndSettle();

      expect(find.text('Follow'), findsOneWidget);
      expect(find.text('Unfollow'), findsNothing);
      expect(messenger.calls.length, 1);
      expect(messenger.calls.first.$1, 'error');
      expect(messenger.calls.first.$2, 'Could not update follow state.');
    });

    testWidgets('tapping Share card opens the profile artwork', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final profile = Profile(
        did: 'did:plc:alice',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);
      final messenger = RecordingMessenger();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(
              () => SignedInAuthSession(did: 'did:plc:alice'),
            ),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MessengerScope(
            messenger: messenger,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:alice')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More profile actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share card'));
      await tester.pumpAndSettle();
      expect(find.text('Your share card'), findsOneWidget);
      expect(find.text('Meet me on CraftSky'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ProfileShareCard),
          matching: find.text('@alice.bsky.social'),
        ),
        findsOneWidget,
      );
      expect(messenger.calls, isEmpty);
    });

    testWidgets('tapping Share opens native sharing with the profile link', (
      tester,
    ) async {
      const channel = MethodChannel('dev.fluttercommunity.plus/share');
      MethodCall? share;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        share = call;
        return 'dev.fluttercommunity.plus/share/dismissed';
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      final profile = Profile(
        did: 'did:plc:other',
        handle: 'alice.bsky.social',
        displayName: 'Alice',
        crafts: [],
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);
      final messenger = RecordingMessenger();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
          ],
          child: MessengerScope(
            messenger: messenger,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: ProfilePage(did: Did.parse('did:plc:alice')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More profile actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(share?.method, 'share');
      expect(
        (share?.arguments as Map)['uri'],
        'https://app.craftsky.social/profiles/did%3Aplc%3Aother',
      );
      expect(messenger.calls, isEmpty);
    });

    testWidgets('tapping profile avatar opens the fullscreen image gallery', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:test',
        handle: 'test.bsky.social',
        displayName: 'Test User',
        avatar: 'https://example.test/avatar.jpg',
        crafts: [],
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);
      final fakeCache = FakeBaseCacheManager();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            profileImageCacheManagerProvider.overrideWith((ref) => fakeCache),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('profile-avatar-viewer-target')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(PostImageGallery), findsOneWidget);
      expect(find.text('Test User profile picture'), findsOneWidget);
      expect(find.byType(CloseButton), findsOneWidget);
    });

    testWidgets('stored profile banner is not rendered or interactive', (
      tester,
    ) async {
      final profile = Profile(
        did: 'did:plc:test',
        handle: 'test.bsky.social',
        displayName: 'Test User',
        banner: 'https://example.test/banner.jpg',
        crafts: [],
      );
      final repo = FakeProfileRepository(onFetch: (_) async => profile);
      final fakeCache = FakeBaseCacheManager();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedInAuthSession.new),
            profileRepositoryProvider.overrideWithValue(repo),
            postRepositoryProvider.overrideWithValue(_emptyPostRepository),
            profileImageCacheManagerProvider.overrideWith((ref) => fakeCache),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ProfilePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('profile-banner-viewer-target')),
        findsNothing,
      );
      expect(find.byType(PostImageGallery), findsNothing);
    });
  });
}
