import 'dart:async';

import 'package:craftsky_app/account_eligibility/pages/account_eligibility_page.dart';
import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/pages/auth_complete_page.dart';
import 'package:craftsky_app/auth/pages/sign_in_page.dart';
import 'package:craftsky_app/auth/pages/welcome_page.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/business/pages/business_details_settings_page.dart';
import 'package:craftsky_app/business/pages/event_detail_page.dart';
import 'package:craftsky_app/business/pages/events_settings_page.dart';
import 'package:craftsky_app/business/pages/products_settings_page.dart';
import 'package:craftsky_app/chat/pages/messaging_route_page.dart';
import 'package:craftsky_app/chat/widgets/chat_session_scope.dart';
import 'package:craftsky_app/collections/gallery.dart';
import 'package:craftsky_app/design_playground/pages/design_playground_page.dart';
import 'package:craftsky_app/drafts/pages/drafts_page.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/pages/post_interaction_accounts_page.dart';
import 'package:craftsky_app/feed/pages/post_quotes_page.dart';
import 'package:craftsky_app/feed/pages/post_thread_page.dart';
import 'package:craftsky_app/feed/providers/post_interaction_lists_provider.dart';
import 'package:craftsky_app/home/pages/home_page.dart';
import 'package:craftsky_app/home/pages/manage_feeds_page.dart';
import 'package:craftsky_app/instagram_migration/pages/instagram_migration_page.dart';
import 'package:craftsky_app/instagram_migration/pages/instagram_post_import_page.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/pages/languages_page.dart';
import 'package:craftsky_app/moderation/pages/account_standing_page.dart';
import 'package:craftsky_app/notifications/pages/notification_settings_page.dart';
import 'package:craftsky_app/notifications/pages/notifications_page.dart';
import 'package:craftsky_app/onboarding/pages/onboarding_page.dart';
import 'package:craftsky_app/profile/models/profile_handle.dart';
import 'package:craftsky_app/profile/pages/profile_mutual_followers_page.dart';
import 'package:craftsky_app/profile/pages/profile_page.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar_hero.dart';
import 'package:craftsky_app/router/app_shell.dart';
import 'package:craftsky_app/router/error_screen.dart';
import 'package:craftsky_app/router/responsive_modal_navigation.dart';
import 'package:craftsky_app/router/route_locations.dart';
import 'package:craftsky_app/safety/safety_guide_page.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_folder.dart';
import 'package:craftsky_app/saved_posts/pages/saved_post_folder_page.dart';
import 'package:craftsky_app/saved_posts/pages/saved_posts_page.dart';
import 'package:craftsky_app/scheduled_posts/pages/scheduled_posts_page.dart';
import 'package:craftsky_app/search/models/search_results_tab.dart';
import 'package:craftsky_app/search/pages/advanced_search_page.dart';
import 'package:craftsky_app/search/pages/search_page.dart';
import 'package:craftsky_app/search/pages/tag_search_page.dart';
import 'package:craftsky_app/settings/pages/about_page.dart';
import 'package:craftsky_app/settings/pages/account_deletion_reauth_complete_page.dart';
import 'package:craftsky_app/settings/pages/account_page.dart';
import 'package:craftsky_app/settings/pages/appearance_page.dart';
import 'package:craftsky_app/settings/pages/follow_list_page.dart';
import 'package:craftsky_app/settings/pages/follower_growth_page.dart';
import 'package:craftsky_app/settings/pages/privacy_page.dart';
import 'package:craftsky_app/settings/pages/profile_customisation_page.dart';
import 'package:craftsky_app/settings/pages/relationship_list_page.dart';
import 'package:craftsky_app/settings/pages/settings_page.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/browsing/guest_frame.dart';
import 'package:craftsky_app/shared/browsing/guest_session.dart';
import 'package:craftsky_app/shared/observability/sentry_error_reporter.dart';
import 'package:craftsky_app/subscriptions/pages/subscription_page.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'router.g.dart';
part 'router.mapper.dart';

/// Singleton navigator keys. Globals that are recreated on hot reload cause
/// go_router to crash; holding them behind a class means hot reload keeps
/// the same instances.
class _NavigatorKeys {
  new _();

  static GlobalKey<NavigatorState>? _rootKey;
  static GlobalKey<NavigatorState>? _authenticatedShellKey;
  static GlobalKey<NavigatorState>? _feedKey;
  static GlobalKey<NavigatorState>? _searchKey;
  static GlobalKey<NavigatorState>? _notificationsKey;
  static GlobalKey<NavigatorState>? _savedPostsKey;
  static GlobalKey<NavigatorState>? _scheduledPostsKey;
  static GlobalKey<NavigatorState>? _draftsKey;
  static GlobalKey<NavigatorState>? _settingsKey;
  static GlobalKey<NavigatorState>? _profileKey;

  static GlobalKey<NavigatorState> get rootNavigatorKey =>
      _rootKey ??= GlobalKey<NavigatorState>(debugLabel: 'rootNavigator');
  static GlobalKey<NavigatorState> get authenticatedShellNavigatorKey =>
      _authenticatedShellKey ??= GlobalKey<NavigatorState>(
        debugLabel: 'authenticatedShellNavigator',
      );
  static GlobalKey<NavigatorState> get feedNavigatorKey =>
      _feedKey ??= GlobalKey<NavigatorState>(debugLabel: 'feedNavigator');
  static GlobalKey<NavigatorState> get searchNavigatorKey =>
      _searchKey ??= GlobalKey<NavigatorState>(debugLabel: 'searchNavigator');
  static GlobalKey<NavigatorState> get notificationsNavigatorKey =>
      _notificationsKey ??= GlobalKey<NavigatorState>(
        debugLabel: 'notificationsNavigator',
      );
  static GlobalKey<NavigatorState> get profileNavigatorKey =>
      _profileKey ??= GlobalKey<NavigatorState>(debugLabel: 'profileNavigator');
  static GlobalKey<NavigatorState> get savedPostsNavigatorKey =>
      _savedPostsKey ??= GlobalKey<NavigatorState>(
        debugLabel: 'savedPostsNavigator',
      );
  static GlobalKey<NavigatorState> get scheduledPostsNavigatorKey =>
      _scheduledPostsKey ??= GlobalKey<NavigatorState>(
        debugLabel: 'scheduledPostsNavigator',
      );
  static GlobalKey<NavigatorState> get draftsNavigatorKey =>
      _draftsKey ??= GlobalKey<NavigatorState>(debugLabel: 'draftsNavigator');
  static GlobalKey<NavigatorState> get settingsNavigatorKey => _settingsKey ??=
      GlobalKey<NavigatorState>(debugLabel: 'settingsNavigator');
}

/// Plain `ChangeNotifier` subclass so `notifyListeners` is publicly
/// callable — the go_router refresh-listenable pattern needs to fire
/// from outside the notifier class.
class _RouterRefresh extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// Convert only the verified website root to a local Home location.
/// Other platform links must keep their own destinations and auth gates.
String? websiteHomeLocation(Uri? uri) {
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'app.craftsky.social' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    return null;
  }
  return _homeLocation(uri);
}

String _homeLocation(Uri uri) => Uri(
  path: RouteLocations.home,
  query: uri.hasQuery ? uri.query : null,
  fragment: uri.hasFragment ? uri.fragment : null,
).toString();

@riverpod
Raw<GoRouter> goRouter(Ref ref) {
  final refresh = _RouterRefresh();
  void refreshRouter(Object? _, Object? _) => refresh.fire();

  ref
    ..onDispose(refresh.dispose)
    ..listen(authSessionProvider, refreshRouter)
    ..listen(sessionRegistryProvider, refreshRouter)
    ..listen(activeAccountInitializationProvider, refreshRouter);

  final initialHome = websiteHomeLocation(
    Uri.tryParse(WidgetsBinding.instance.platformDispatcher.defaultRouteName),
  );
  final router = GoRouter(
    initialLocation: initialHome ?? RouteLocations.home,
    overridePlatformDefaultLocation: initialHome != null,
    navigatorKey: _NavigatorKeys.rootNavigatorKey,
    observers: [diagnosticNavigationObserver()],
    refreshListenable: refresh,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      if (loc == '/') return null; // The root alias redirects to the feed.
      // Public safety help remains reachable during onboarding and restriction.
      if (loc == RouteLocations.safety) return null;
      const unauthenticatedRoutes = [
        RouteLocations.welcome,
        RouteLocations.signIn,
      ];

      if (loc == RouteLocations.authComplete) {
        final registry = ref.read(sessionRegistryProvider).value;
        final code = state.uri.queryParameters['code'];
        final failureAttempt = state.uri.queryParameters['mobileAttempt'];
        if (registry != null &&
            (code != null && !registry.acceptsCode(code) ||
                state.uri.queryParameters.containsKey('error') &&
                    failureAttempt != registry.mobileAttempt)) {
          return RouteLocations.home;
        }
      }
      final auth = ref.read(authSessionProvider).value;
      if (auth == null) return null; // transient AsyncLoading

      switch (auth) {
        case SignedOut():
          if (loc == RouteLocations.authComplete) return null;
          if (isPublicReadingLocation(loc)) return null;
          if (unauthenticatedRoutes.contains(loc)) {
            return '${RouteLocations.feed}?auth=1';
          }
          return RouteLocations.feed;
        case SignedIn():
          if (loc == RouteLocations.authComplete) return null;
          if (loc == RouteLocations.accountDeletionReauthComplete) {
            return null;
          }
          final initialization = ref
              .read(activeAccountInitializationProvider)
              .value;
          final activeLease = ref
              .read(sessionRegistryProvider)
              .value
              ?.activeLease;
          if (initialization == null || initialization.lease != activeLease) {
            return null;
          }
          if (!initialization.onboardingComplete &&
              loc != RouteLocations.onboarding) {
            return RouteLocations.onboarding;
          }
          if (initialization.onboardingComplete &&
              initialization.accountEligibility.restricted) {
            final retainedLocation = isRestrictedAccountRetainedLocation(loc);
            if (!retainedLocation) return RouteLocations.accountEligibility;
          }
          if (initialization.onboardingComplete &&
              (unauthenticatedRoutes.contains(loc) ||
                  loc == RouteLocations.onboarding)) {
            return ref.read(guestSessionProvider).consumeReturnTo();
          }
          final guestSession = ref.read(guestSessionProvider);
          if (initialization.onboardingComplete &&
              Uri.parse(guestSession.returnTo).path == loc) {
            guestSession.consumeReturnTo();
          }
          if (!subscriptionsEnabled && loc == RouteLocations.subscriptions) {
            return RouteLocations.settings;
          }
          return null;
      }
    },
    routes: [
      GoRoute(
        path: '/',
        redirect: (_, state) => _homeLocation(state.uri),
      ),
      ...$appRoutes,
    ],
    errorBuilder: (context, state) =>
        ErrorScreen(error: state.error ?? 'Unknown routing error'),
  );
  ref.onDispose(router.dispose);
  return router;
}

@visibleForTesting
bool isRestrictedAccountRetainedLocation(String location) =>
    location == RouteLocations.safety ||
    location == RouteLocations.accountEligibility ||
    location == const AccountStandingRoute().location ||
    location == const AccountRoute().location ||
    location == const MutedAccountsRoute().location ||
    location == const BlockedAccountsRoute().location ||
    location == const AboutRoute().location;

@TypedGoRoute<AccountDeletionReauthCompleteRoute>(
  path: RouteLocations.accountDeletionReauthComplete,
  name: 'account-deletion-reauth-complete',
)
class AccountDeletionReauthCompleteRoute extends GoRouteData
    with $AccountDeletionReauthCompleteRoute {
  const new({
    required this.jobId,
    required this.proof,
  });

  final String jobId;
  final String proof;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      AccountDeletionReauthCompletePage(jobId: jobId, proof: proof);
}

@TypedGoRoute<AccountEligibilityRoute>(
  path: RouteLocations.accountEligibility,
  name: 'account-eligibility',
)
class AccountEligibilityRoute extends GoRouteData
    with $AccountEligibilityRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) {
    final initialization = ProviderScope.containerOf(context)
        .read(
          activeAccountInitializationProvider,
        )
        .value;
    return AccountEligibilityPage(
      appealGuidance: initialization?.accountEligibility.appealGuidance,
    );
  }
}

// --- Shell route -----------------------------------------------------------

@TypedShellRoute<AuthenticatedShellRoute>(
  routes: [
    TypedStatefulShellRoute<AppShellRoute>(
      branches: [
        TypedStatefulShellBranch<FeedBranch>(
          routes: [
            TypedGoRoute<FeedRoute>(
              path: RouteLocations.feed,
              name: 'feed',
              routes: [
                TypedGoRoute<ManageFeedsRoute>(
                  path: RouteLocations.manageFeedsChild,
                  name: 'manage-feeds',
                ),
              ],
            ),
            TypedGoRoute<ProjectsRoute>(
              path: RouteLocations.projects,
              name: 'projects',
            ),
          ],
        ),
        TypedStatefulShellBranch<SearchBranch>(
          routes: [
            TypedGoRoute<SearchRoute>(
              path: RouteLocations.search,
              name: 'search',
              routes: [
                TypedGoRoute<AdvancedSearchRoute>(
                  path: 'advanced',
                  name: 'advanced-search',
                ),
                TypedGoRoute<TagSearchRoute>(
                  path: RouteLocations.searchTagsChild,
                  name: 'search-tag',
                ),
              ],
            ),
          ],
        ),
        TypedStatefulShellBranch<MessagesBranch>(
          routes: [
            TypedGoRoute<ChatInboxRoute>(
              path: RouteLocations.messages,
              name: 'messages',
              routes: [
                TypedGoRoute<ChatRequestsRoute>(
                  path: RouteLocations.messageRequestsChild,
                  name: 'message-requests',
                ),
                TypedGoRoute<NewMessageRoute>(
                  path: RouteLocations.newMessageChild,
                  name: 'new-message',
                ),
                TypedGoRoute<ChatConversationRoute>(
                  path: RouteLocations.messageConversationChild,
                  name: 'message-conversation',
                ),
              ],
            ),
          ],
        ),
        TypedStatefulShellBranch<NotificationsBranch>(
          routes: [
            TypedGoRoute<NotificationsRoute>(
              path: RouteLocations.notifications,
              name: 'notifications',
              routes: [
                TypedGoRoute<NotificationSettingsRoute>(
                  path: RouteLocations.notificationSettingsChild,
                  name: 'notification-settings',
                ),
              ],
            ),
          ],
        ),
        TypedStatefulShellBranch<ProfileBranch>(
          routes: [
            TypedGoRoute<ProfileRoute>(
              path: RouteLocations.profile,
              name: 'profile',
              routes: [
                TypedGoRoute<PlaygroundRoute>(
                  path: RouteLocations.playgroundChild,
                  name: 'playground',
                ),
              ],
            ),
          ],
        ),
        TypedStatefulShellBranch<SavedPostsBranch>(
          routes: [
            TypedGoRoute<SavedPostsRoute>(
              path: RouteLocations.savedPosts,
              name: 'saved-posts',
              routes: [
                TypedGoRoute<SavedPostFolderRoute>(
                  path: RouteLocations.savedPostFolderChild,
                  name: 'saved-post-folder',
                ),
              ],
            ),
          ],
        ),
        TypedStatefulShellBranch<ScheduledPostsBranch>(
          routes: [
            TypedGoRoute<ScheduledPostsRoute>(
              path: RouteLocations.scheduledPosts,
              name: 'scheduled-posts',
            ),
          ],
        ),
        TypedStatefulShellBranch<DraftsBranch>(
          routes: [
            TypedGoRoute<DraftsRoute>(
              path: RouteLocations.drafts,
              name: 'drafts',
            ),
          ],
        ),
        TypedStatefulShellBranch<SettingsBranch>(
          routes: [
            TypedGoRoute<SettingsRoute>(
              path: RouteLocations.settings,
              name: 'settings',
              routes: [
                TypedGoRoute<ChatSettingsRoute>(
                  path: 'messaging',
                  name: 'messaging-settings',
                ),
                TypedGoRoute<AppearanceRoute>(
                  path: RouteLocations.appearanceChild,
                  name: 'appearance',
                ),
                TypedGoRoute<PrivacyRoute>(
                  path: RouteLocations.privacyChild,
                  name: 'settings-privacy',
                ),
                TypedGoRoute<FollowerGrowthRoute>(
                  path: RouteLocations.growthChild,
                  name: 'follower-growth',
                ),
                TypedGoRoute<ProfileCustomisationRoute>(
                  path: RouteLocations.customisationChild,
                  name: 'profile-customisation',
                ),
                TypedGoRoute<AccountRoute>(
                  path: RouteLocations.accountChild,
                  name: 'settings-account',
                ),
                TypedGoRoute<SubscriptionsRoute>(
                  path: RouteLocations.subscriptionsChild,
                  name: 'settings-subscriptions',
                ),
                TypedGoRoute<AccountStandingRoute>(
                  path: RouteLocations.moderationChild,
                  name: 'account-standing',
                ),
                TypedGoRoute<AboutRoute>(
                  path: RouteLocations.aboutChild,
                  name: 'settings-about',
                ),
                TypedGoRoute<BusinessDetailsRoute>(
                  path: RouteLocations.businessChild,
                  name: 'settings-business-details',
                ),
                TypedGoRoute<BusinessProductsRoute>(
                  path: RouteLocations.productsChild,
                  name: 'settings-business-products',
                ),
                TypedGoRoute<BusinessEventsRoute>(
                  path: RouteLocations.eventsChild,
                  name: 'settings-business-events',
                ),
                TypedGoRoute<LanguagesRoute>(
                  path: RouteLocations.languagesChild,
                  name: 'languages',
                ),
                TypedGoRoute<InstagramMigrationRoute>(
                  path: RouteLocations.instagramMigrationChild,
                  name: 'instagram-migration',
                  routes: [
                    TypedGoRoute<InstagramPostImportRoute>(
                      path: RouteLocations.instagramPostImportChild,
                      name: 'instagram-post-import',
                    ),
                    TypedGoRoute<InstagramFollowingImportRoute>(
                      path: RouteLocations.instagramFollowingImportChild,
                      name: 'instagram-following-import',
                    ),
                    TypedGoRoute<InstagramSuggestionsRoute>(
                      path: RouteLocations.instagramSuggestionsChild,
                      name: 'instagram-suggestions',
                    ),
                    TypedGoRoute<InstagramAccountRoute>(
                      path: RouteLocations.instagramAccountChild,
                      name: 'instagram-account',
                    ),
                  ],
                ),
                TypedGoRoute<FollowersRoute>(
                  path: RouteLocations.followersChild,
                  name: 'settings-followers',
                ),
                TypedGoRoute<FollowingRoute>(
                  path: RouteLocations.followingChild,
                  name: 'settings-following',
                ),
                TypedGoRoute<MutedAccountsRoute>(
                  path: RouteLocations.mutedAccountsChild,
                  name: 'settings-muted-accounts',
                ),
                TypedGoRoute<BlockedAccountsRoute>(
                  path: RouteLocations.blockedAccountsChild,
                  name: 'settings-blocked-accounts',
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    TypedGoRoute<CollectionRoute>(
      path: RouteLocations.collection,
      name: 'collection',
    ),
    TypedGoRoute<PostThreadRoute>(
      path: RouteLocations.postThread,
      name: 'post-thread',
      routes: [
        TypedGoRoute<PostLikesRoute>(
          path: RouteLocations.postLikesChild,
          name: 'post-likes',
        ),
        TypedGoRoute<PostRepostsRoute>(
          path: RouteLocations.postRepostsChild,
          name: 'post-reposts',
        ),
        TypedGoRoute<PostQuotesRoute>(
          path: RouteLocations.postQuotesChild,
          name: 'post-quotes',
        ),
      ],
    ),
    TypedGoRoute<BusinessEventRoute>(
      path: RouteLocations.businessEvent,
      name: 'business-event',
    ),
    TypedGoRoute<ProfileAliasRoute>(
      path: '${RouteLocations.profiles}/@:handle',
      name: 'profile-alias',
    ),
    TypedGoRoute<UserProfileRoute>(
      path: '${RouteLocations.profiles}/:did',
      name: 'user-profile',
      routes: [
        TypedGoRoute<ProfileFollowersRoute>(
          path: RouteLocations.followersChild,
          name: 'profile-followers',
        ),
        TypedGoRoute<ProfileFollowingRoute>(
          path: RouteLocations.followingChild,
          name: 'profile-following',
        ),
        TypedGoRoute<ProfileMutualFollowersRoute>(
          path: RouteLocations.mutualFollowersChild,
          name: 'profile-mutual-followers',
        ),
      ],
    ),
  ],
)
class AuthenticatedShellRoute extends ShellRouteData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];

  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.authenticatedShellNavigatorKey;

  @override
  Widget builder(BuildContext context, GoRouterState state, Widget navigator) {
    return Consumer(
      builder: (context, ref, _) {
        if (ref.watch(isGuestBrowsingProvider)) {
          return GuestFrame(child: navigator);
        }
        return ChatSessionScope(
          child: AuthenticatedShell(
            navigatorKey: $navigatorKey,
            child: navigator,
          ),
        );
      },
    );
  }
}

class AppShellRoute extends StatefulShellRouteData {
  const new();

  static Widget Function(BuildContext, StatefulNavigationShell, List<Widget>)
  get $navigatorContainerBuilder =>
      (context, shell, children) => Consumer(
        builder: (context, ref, _) {
          if (ref.watch(isGuestBrowsingProvider)) {
            return children[shell.currentIndex];
          }
          return IndexedStack(
            index: shell.currentIndex,
            children: [
              for (var i = 0; i < children.length; i++)
                TickerMode(
                  enabled: i == shell.currentIndex,
                  child: children[i],
                ),
            ],
          );
        },
      );

  @override
  Widget builder(
    BuildContext context,
    GoRouterState state,
    StatefulNavigationShell navigationShell,
  ) {
    return AppShell(navigationShell: navigationShell);
  }
}

class FeedBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.feedNavigatorKey;
}

class SearchBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.searchNavigatorKey;
}

class NotificationsBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.notificationsNavigatorKey;
}

class ProfileBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.profileNavigatorKey;
}

class MessagesBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'messagesNavigator');
}

class SavedPostsBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.savedPostsNavigatorKey;
}

class ScheduledPostsBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.scheduledPostsNavigatorKey;
}

class DraftsBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.draftsNavigatorKey;
}

class SettingsBranch extends StatefulShellBranchData {
  const new();
  static List<NavigatorObserver> get $observers => [
    diagnosticNavigationObserver(),
  ];
  static final GlobalKey<NavigatorState> $navigatorKey =
      _NavigatorKeys.settingsNavigatorKey;
}

class FeedRoute extends GoRouteData with $FeedRoute {
  const new({this.craft, this.source, this.challenge});
  final String? challenge;
  final String? craft;
  final String? source;
  @override
  Widget build(BuildContext context, GoRouterState state) => Consumer(
    builder: (context, ref, _) => HomePage(
      key: ValueKey(switch (ref.watch(authSessionProvider).value) {
        SignedIn(:final did) => did.toString(),
        _ => null,
      }),
      craft: craft,
      challenge: state.uri.queryParametersAll['challenge']?.length == 1
          ? challenge
          : state.uri.queryParameters.containsKey('challenge')
          ? ''
          : null,
      source: source,
    ),
  );
}

class ProjectsRoute extends GoRouteData with $ProjectsRoute {
  const new({this.craft});

  final String? craft;
  @override
  String redirect(BuildContext context, GoRouterState state) =>
      FeedRoute(craft: craft).location;
}

class ManageFeedsRoute extends GoRouteData with $ManageFeedsRoute {
  const new({this.craft, this.source});

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.authenticatedShellNavigatorKey;

  final String? craft;
  final String? source;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ManageFeedsPage();
}

class SearchRoute extends GoRouteData with $SearchRoute {
  const new({this.q, this.tab});

  final String? q;
  final SearchResultsTab? tab;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      SearchPage(q: q, tab: tab);
}

class AdvancedSearchRoute extends GoRouteData with $AdvancedSearchRoute {
  const new({this.criteria, this.craft, this.words, this.challengeTag});
  final String? challengeTag;
  final String? criteria;
  final String? craft;
  final String? words;
  @override
  Widget build(BuildContext context, GoRouterState state) => AdvancedSearchPage(
    challengeTag: challengeTag,
    criteria:
        state.uri.queryParametersAll.containsKey('criteria') &&
            (state.uri.queryParametersAll.length != 1 ||
                state.uri.queryParametersAll['criteria']!.length != 1)
        ? ''
        : criteria,
    craft: craft,
    words: words,
  );
}

class TagSearchRoute extends GoRouteData with $TagSearchRoute {
  const new({required this.tag});

  // Hashtags can be opened from detail routes outside the tab navigators.
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.authenticatedShellNavigatorKey;

  final String tag;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      TagSearchPage(tag: tag);
}

class NotificationsRoute extends GoRouteData with $NotificationsRoute {
  const new();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const NotificationsPage();
}

class NotificationSettingsRoute extends GoRouteData
    with $NotificationSettingsRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.authenticatedShellNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const NotificationSettingsPage();
}

class ProfileRoute extends GoRouteData with $ProfileRoute {
  const new();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ProfilePage();
}

/// Peer destination with its own retained settings navigation stack.
class SettingsRoute extends GoRouteData with $SettingsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsPage();
}

class LanguagesRoute extends GoRouteData with $LanguagesRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const LanguagesPage();
}

class AppearanceRoute extends GoRouteData with $AppearanceRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AppearancePage();
}

class PrivacyRoute extends GoRouteData with $PrivacyRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const PrivacyPage();
}

class FollowerGrowthRoute extends GoRouteData with $FollowerGrowthRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const FollowerGrowthPage();
}

class ProfileCustomisationRoute extends GoRouteData
    with $ProfileCustomisationRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ProfileCustomisationPage();
}

class AccountRoute extends GoRouteData with $AccountRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AccountPage();
}

class SubscriptionsRoute extends GoRouteData with $SubscriptionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SubscriptionPage();
}

class AccountStandingRoute extends GoRouteData with $AccountStandingRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AccountStandingPage();
}

class AboutRoute extends GoRouteData with $AboutRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const AboutPage();
}

class BusinessDetailsRoute extends GoRouteData with $BusinessDetailsRoute {
  const new();

  @override
  FutureOr<String?> redirect(BuildContext context, GoRouterState state) =>
      _businessOwnerRouteRedirect(context);

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const BusinessDetailsSettingsPage();
}

class BusinessProductsRoute extends GoRouteData with $BusinessProductsRoute {
  const new();

  @override
  FutureOr<String?> redirect(BuildContext context, GoRouterState state) =>
      _businessOwnerRouteRedirect(context);

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ProductsSettingsPage();
}

class BusinessEventsRoute extends GoRouteData with $BusinessEventsRoute {
  const new();

  @override
  FutureOr<String?> redirect(BuildContext context, GoRouterState state) =>
      _businessOwnerRouteRedirect(context);

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EventsSettingsPage();
}

Future<String?> _businessOwnerRouteRedirect(BuildContext context) async {
  try {
    final container = ProviderScope.containerOf(context);
    final registry = await container.read(sessionRegistryProvider.future);
    final lease = registry.activeLease?.session;
    if (lease == null) return const SettingsRoute().location;
    final provider = subscriptionAccessProvider(lease);
    // The destination cannot watch access until this redirect finishes. Own
    // the auto-dispose lookup across frames while its request is pending.
    final subscription = container.listen(provider, (_, _) {});
    try {
      final access = await container.read(provider.future);
      return access.did == lease.account.did && access.allowsBusiness
          ? null
          : const SettingsRoute().location;
    } finally {
      subscription.close();
    }
  } on Object {
    return const SettingsRoute().location;
  }
}

class ScheduledPostsRoute extends GoRouteData with $ScheduledPostsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ScheduledPostsPage();
}

class DraftsRoute extends GoRouteData with $DraftsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => const DraftsPage();
}

class InstagramMigrationRoute extends GoRouteData
    with $InstagramMigrationRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const InstagramMigrationPage();
}

class InstagramPostImportRoute extends GoRouteData
    with $InstagramPostImportRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) => Consumer(
    builder: (context, ref, _) {
      final registry = ref.watch(sessionRegistryProvider);
      final lease = registry.value?.activeLease;
      if (lease != null && !registry.hasError) {
        return InstagramPostImportPage(key: ValueKey(lease), lease: lease);
      }
      final l10n = AppLocalizations.of(context);
      return Scaffold(
        appBar: AppBar(title: Text(l10n.instagramPostImportTitle)),
        body: Center(
          child: registry.isLoading
              ? const StitchProgressIndicator()
              : Text(
                  registry.hasError
                      ? l10n.instagramMigrationLoadError
                      : l10n.instagramMigrationNoActiveAccount,
                  textAlign: TextAlign.center,
                ),
        ),
      );
    },
  );
}

class InstagramFollowingImportRoute extends GoRouteData
    with $InstagramFollowingImportRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const InstagramMigrationPage(view: InstagramMigrationView.following);
}

class InstagramSuggestionsRoute extends GoRouteData
    with $InstagramSuggestionsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const InstagramMigrationPage(view: InstagramMigrationView.suggestions);
}

class InstagramAccountRoute extends GoRouteData with $InstagramAccountRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const InstagramMigrationPage(view: InstagramMigrationView.account);
}

class FollowersRoute extends GoRouteData with $FollowersRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const FollowListPage(kind: FollowListKind.followers);
}

class FollowingRoute extends GoRouteData with $FollowingRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const FollowListPage(kind: FollowListKind.following);
}

class MutedAccountsRoute extends GoRouteData with $MutedAccountsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const RelationshipListPage(kind: RelationshipListKind.muted);
}

class BlockedAccountsRoute extends GoRouteData with $BlockedAccountsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const RelationshipListPage(kind: RelationshipListKind.blocked);
}

class SavedPostsRoute extends GoRouteData with $SavedPostsRoute {
  const new();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SavedPostsPage();
}

@immutable
@MappableClass(generateMethods: GenerateMethods.copy | GenerateMethods.equals)
final class SavedPostFolderRouteData with SavedPostFolderRouteDataMappable {
  const new({required this.folder});

  final SavedPostFolder folder;

  @override
  String toString() => 'SavedPostFolderRouteData(<redacted>)';
}

class SavedPostFolderRoute extends GoRouteData with $SavedPostFolderRoute {
  const new({this.$extra});

  final SavedPostFolderRouteData? $extra;

  @override
  Widget build(BuildContext context, GoRouterState state) {
    final auth = ProviderScope.containerOf(
      context,
    ).read(authSessionProvider).value;
    final extra = $extra;
    if (auth is! SignedIn || extra == null) {
      return const Scaffold(body: SizedBox.shrink());
    }
    return SavedPostFolderScreen(
      account: AccountKey(auth.did.toString()),
      folder: extra.folder,
    );
  }
}

/// Dev-only design playground, nested under
/// profile for back-button semantics and pushed on the authenticated shell
/// navigator for responsive navigation presentation.
class PlaygroundRoute extends GoRouteData with $PlaygroundRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.authenticatedShellNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const DesignPlaygroundPage();
}

// --- Routes outside the authenticated shell -------------------------------

@TypedGoRoute<WelcomeRoute>(path: RouteLocations.welcome, name: 'welcome')
class WelcomeRoute extends GoRouteData with $WelcomeRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const WelcomePage();
}

@TypedGoRoute<SignInRoute>(path: RouteLocations.signIn, name: 'sign-in')
class SignInRoute extends GoRouteData with $SignInRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) => const SignInPage();
}

@TypedGoRoute<AddAccountRoute>(
  path: RouteLocations.addAccount,
  name: 'add-account',
)
class AddAccountRoute extends GoRouteData with $AddAccountRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SignInPage(mode: SignInMode.addAccount);
}

@TypedGoRoute<AuthCompleteRoute>(
  path: RouteLocations.authComplete,
  name: 'auth-complete',
)
class AuthCompleteRoute extends GoRouteData with $AuthCompleteRoute {
  const new({this.code, this.error});

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.rootNavigatorKey;

  final String? code;
  final String? error;

  @override
  Widget build(BuildContext context, GoRouterState state) => AuthCompletePage(
    code: code,
    error: error,
    attemptId: state.uri.queryParameters['attemptId'],
  );
}

@TypedGoRoute<OnboardingRoute>(
  path: RouteLocations.onboarding,
  name: 'onboarding',
)
class OnboardingRoute extends GoRouteData with $OnboardingRoute {
  const new();

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.rootNavigatorKey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const OnboardingPage();
}

// --- Authenticated detail routes ------------------------------------------

class CollectionRoute extends GoRouteData with $CollectionRoute {
  const new({required this.did, required this.rkey});
  final String did;
  final String rkey;
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      CollectionGallery(did: did, rkey: rkey);
}

class PostThreadRoute extends GoRouteData with $PostThreadRoute {
  const new({
    required this.did,
    required this.rkey,
    this.focus,
    this.imageCid,
    this.showComments = false,
    this.$extra,
  });

  final String did;
  final String rkey;
  final String? focus;
  final String? imageCid;
  final bool showComments;
  // go_router restores JSON-encoded extras. Post.toJson returns a string,
  // so a typed Post cast in the generated route fails on restoration.
  final Object? $extra;

  Post? get _initialCreatedPost {
    final extra = $extra;
    if (extra is Post) return extra;
    if (extra is! String) return null;
    try {
      final post = PostMapper.fromJson(extra);
      return post.author.did.value == did && post.rkey.value == rkey
          ? post
          : null;
    } on MapperException {
      return null;
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, GoRouterState state) => PostThreadPage(
    did: Did.parse(did),
    rkey: RecordKey.parse(rkey),
    focus: focus == null ? null : AtUri.parse(focus!),
    initialCreatedPost: _initialCreatedPost,
    showComments: showComments,
    initialImageCid: imageCid,
  );
}

class PostLikesRoute extends GoRouteData with $PostLikesRoute {
  const new({required this.did, required this.rkey});

  final String did;
  final String rkey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PostInteractionAccountsPage(
        did: Did.parse(did),
        rkey: RecordKey.parse(rkey),
        kind: PostInteractionAccountKind.likes,
      );
}

class PostRepostsRoute extends GoRouteData with $PostRepostsRoute {
  const new({required this.did, required this.rkey});

  final String did;
  final String rkey;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PostInteractionAccountsPage(
        did: Did.parse(did),
        rkey: RecordKey.parse(rkey),
        kind: PostInteractionAccountKind.reposts,
      );
}

class PostQuotesRoute extends GoRouteData with $PostQuotesRoute {
  const new({required this.did, required this.rkey});

  final String did;
  final String rkey;

  @override
  Widget build(BuildContext context, GoRouterState state) => PostQuotesPage(
    did: Did.parse(did),
    rkey: RecordKey.parse(rkey),
  );
}

class BusinessEventRoute extends GoRouteData with $BusinessEventRoute {
  new({required String did, required String rkey})
    : did = Did.parse(did).toString(),
      rkey = _validatedEventRecordKey(rkey);

  final String did;
  final String rkey;

  @override
  Widget build(BuildContext context, GoRouterState state) {
    final auth = ProviderScope.containerOf(
      context,
    ).read(authSessionProvider).value;
    return EventDetailPage(
      account: auth is SignedIn ? AccountKey(auth.did.toString()) : null,
      owner: Did.parse(did),
      rkey: RecordKey.parse(rkey),
    );
  }
}

String _validatedEventRecordKey(String value) {
  if (value == '.' ||
      value == '..' ||
      !RegExp(r'^[A-Za-z0-9._~:-]{1,512}$').hasMatch(value)) {
    throw FormatException('Invalid ATProto record key', value);
  }
  return RecordKey.parse(value).toString();
}

class UserProfileRoute extends GoRouteData with $UserProfileRoute {
  const new({
    @TypedQueryParameter<Did>(
      encoder: _encodeDidRouteParameter,
      decoder: _decodeDidRouteParameter,
    )
    required this.did,
    this.$extra,
  });

  final Did did;
  final ProfileAvatarTransition? $extra;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ProfileAvatarHeroDestination(
        transition: $extra,
        child: ProfilePage(did: did),
      );
}

class ProfileFollowersRoute extends GoRouteData with $ProfileFollowersRoute {
  const new({
    @TypedQueryParameter<Did>(
      encoder: _encodeDidRouteParameter,
      decoder: _decodeDidRouteParameter,
    )
    required this.did,
  });
  final Did did;
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      FollowListPage(kind: FollowListKind.followers, targetDid: did);
}

class ProfileFollowingRoute extends GoRouteData with $ProfileFollowingRoute {
  const new({
    @TypedQueryParameter<Did>(
      encoder: _encodeDidRouteParameter,
      decoder: _decodeDidRouteParameter,
    )
    required this.did,
  });
  final Did did;
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      FollowListPage(kind: FollowListKind.following, targetDid: did);
}

class ProfileMutualFollowersRoute extends GoRouteData
    with $ProfileMutualFollowersRoute {
  const new({
    @TypedQueryParameter<Did>(
      encoder: _encodeDidRouteParameter,
      decoder: _decodeDidRouteParameter,
    )
    required this.did,
  });

  final Did did;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ProfileMutualFollowersPage(targetDid: did);
}

class ProfileAliasRoute extends GoRouteData with $ProfileAliasRoute {
  const new({
    @TypedQueryParameter<Handle>(
      encoder: _encodeHandleRouteParameter,
      decoder: _decodeHandleRouteParameter,
    )
    required this.handle,
  });

  final Handle handle;

  @override
  Future<String> redirect(BuildContext context, GoRouterState state) async {
    final alias = ProfileHandle(handle).aliasInput;
    if (alias == null) {
      throw const FormatException('Unavailable handle is not a profile alias');
    }
    final profile = await ProviderScope.containerOf(
      context,
    ).read(profileRepositoryProvider).fetch(alias);
    return UserProfileRoute(did: profile.did).location;
  }
}

Did _decodeDidRouteParameter(String value) => Did.parse(value);

String _encodeDidRouteParameter(Did value) => value.toString();

Handle _decodeHandleRouteParameter(String value) => Handle.parse(value);

String _encodeHandleRouteParameter(Handle value) => value.toString();

class ChatInboxRoute extends GoRouteData with $ChatInboxRoute {
  const new();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MessagingRoutePage(destination: MessagingDestination.inbox);
}

class ChatRequestsRoute extends GoRouteData with $ChatRequestsRoute {
  const new();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MessagingRoutePage(destination: MessagingDestination.requests);
}

class NewMessageRoute extends GoRouteData with $NewMessageRoute {
  const new({this.recipientDid});
  final String? recipientDid;
  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      FullscreenModalPage<void>(
        key: state.pageKey,
        child: build(context, state),
      );
  @override
  Widget build(BuildContext context, GoRouterState state) => MessagingRoutePage(
    destination: MessagingDestination.newMessage,
    recipientDid: recipientDid,
  );
}

class ChatSettingsRoute extends GoRouteData with $ChatSettingsRoute {
  const new();
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MessagingRoutePage(destination: MessagingDestination.settings);
}

class ChatConversationRoute extends GoRouteData with $ChatConversationRoute {
  const new({required this.conversationId, this.$extra});
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.authenticatedShellNavigatorKey;
  final String conversationId;
  final ChatLinkPrefill? $extra;
  @override
  Widget build(BuildContext context, GoRouterState state) => MessagingRoutePage(
    destination: MessagingDestination.conversation,
    conversationId: conversationId,
    linkPrefill: $extra,
  );
}

@TypedGoRoute<SafetyRoute>(path: RouteLocations.safety, name: 'safety')
class SafetyRoute extends GoRouteData with $SafetyRoute {
  const new();
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      _NavigatorKeys.rootNavigatorKey;
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SafetyGuidePage();
}
