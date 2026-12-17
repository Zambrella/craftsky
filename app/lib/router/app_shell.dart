import 'dart:async';

import 'package:craftsky_app/app_dependencies.dart';
import 'package:craftsky_app/auth/models/account_switcher_state.dart';
import 'package:craftsky_app/auth/providers/account_activation_coordinator.dart';
import 'package:craftsky_app/auth/providers/account_boundary_provider.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/auth/providers/active_account_identity_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/auth/providers/unsaved_work_guard_provider.dart';
import 'package:craftsky_app/auth/widgets/account_avatar.dart';
import 'package:craftsky_app/auth/widgets/account_switcher_launcher.dart';
import 'package:craftsky_app/chat/widgets/chat_unread_icon.dart';
import 'package:craftsky_app/drafts/composer/draft_composer_hydrator.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/drafts/providers/local_post_draft_repository_provider.dart';
import 'package:craftsky_app/feed/providers/feed_reselect_provider.dart';
import 'package:craftsky_app/feed/providers/profile_pins_provider.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/feed/widgets/post_type_chooser.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/feedback_page.dart';
import 'package:craftsky_app/notifications/models/notification_badge.dart';
import 'package:craftsky_app/notifications/providers/notification_new_count_provider.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/providers/follower_growth_provider.dart';
import 'package:craftsky_app/profile/providers/profile_reselect_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/projects/providers/project_bluesky_consent_provider.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/route_locations.dart';
import 'package:craftsky_app/router/widgets/desktop_discovery_sidebar.dart';
import 'package:craftsky_app/saved_posts/providers/saved_post_folders_provider.dart';
import 'package:craftsky_app/saved_posts/providers/saved_posts_provider.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/root_overlay_scope.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_floating_action_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

export 'package:craftsky_app/router/app_shell_drawer.dart';

/// Paired icon + label spec for a shell branch destination.
class _DestinationSpec {
  const new({
    required this.icon,
    required this.selectedIcon,
  });

  final IconData icon;
  final IconData selectedIcon;
}

const _primaryDestinations = <_DestinationSpec>[
  _DestinationSpec(
    icon: CraftskyIcons.home,
    selectedIcon: CraftskyIcons.homeSelected,
  ),
  _DestinationSpec(
    icon: CraftskyIcons.search,
    selectedIcon: CraftskyIcons.searchSelected,
  ),
  _DestinationSpec(
    icon: CraftskyIcons.comment,
    selectedIcon: CraftskyIconsFill.comment,
  ),
  _DestinationSpec(
    icon: CraftskyIcons.notifications,
    selectedIcon: CraftskyIcons.notificationsSelected,
  ),
  _DestinationSpec(
    icon: CraftskyIcons.profile,
    selectedIcon: CraftskyIcons.profileSelected,
  ),
];

const _secondaryDestinations = <_DestinationSpec>[
  _DestinationSpec(
    icon: CraftskyIcons.savedSection,
    selectedIcon: CraftskyIcons.savedSectionSelected,
  ),
  _DestinationSpec(
    icon: CraftskyIcons.schedule,
    selectedIcon: CraftskyIcons.scheduleSelected,
  ),
  _DestinationSpec(
    icon: CraftskyIcons.drafts,
    selectedIcon: CraftskyIcons.draftsSelected,
  ),
  _DestinationSpec(
    icon: CraftskyIcons.settings,
    selectedIcon: CraftskyIcons.settingsSelected,
  ),
];

const List<_DestinationSpec> _menuDestinations = [
  ..._primaryDestinations,
  ..._secondaryDestinations,
];

const _largeScreenContentMaxWidth = 800.0;
const _utilityLinkHeight = 40.0;
const _profileRailLabelWidth = 168.0;

// Keep the complete route list visible before reserving space for the optional
// legal/feedback footer. NavigationRail's extended destinations and ListTiles
// both have a 56px minimum height; allow for scaled labels as well.
bool _hasRoomForNavigationFooter(
  BuildContext context,
  double availableHeight, {
  required bool rail,
  required bool hasVersion,
  int? destinationCount,
  bool hasCompose = true,
}) {
  final spacing = Theme.of(context).extension<SpacingTheme>()!;
  final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
  final routeHeight = 56 * (textScale > 1 ? textScale : 1);
  final routeListHeight =
      (destinationCount ?? _menuDestinations.length) * routeHeight +
      spacing.sp4;
  final footerHeight =
      2 * _utilityLinkHeight +
      56 +
      (hasVersion ? spacing.sp5 * (textScale > 1 ? textScale : 1) : 0) +
      (rail ? spacing.sp3 + spacing.sp2 : spacing.sp4);
  final composeHeight = rail && hasCompose ? spacing.sp8 : 0;
  return availableHeight >= routeListHeight + composeHeight + footerHeight;
}

RoundedRectangleBorder _navigationDrawerShape(ThemeData theme) {
  final radii = theme.extension<RadiusTheme>()!;
  return RoundedRectangleBorder(
    borderRadius: BorderRadiusDirectional.horizontal(
      end: Radius.circular(radii.r4),
    ),
    side: theme.brightness == Brightness.dark
        ? BorderSide.none
        : BorderSide(color: theme.colorScheme.onSurface, width: 1.5),
  );
}

BorderDirectional _navigationRailBorder(ThemeData theme) => BorderDirectional(
  end: BorderSide(color: theme.colorScheme.onSurface, width: 1.5),
);

/// Keeps signed-in detail routes beside the navigation rail on large screens.
/// Compact routes remain full-screen because their navigator is returned
/// unchanged.
class AuthenticatedShell extends ConsumerStatefulWidget {
  const new({
    required this.child,
    this.navigatorKey,
    super.key,
  });

  final Widget child;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  ConsumerState<AuthenticatedShell> createState() => _AuthenticatedShellState();
}

class _AuthenticatedShellState extends ConsumerState<AuthenticatedShell> {
  BuildContext? _composerContext;
  bool Function(int)? _selectBranch;

  @override
  Widget build(BuildContext context) {
    if (ref.watch(projectBlueskyConsentProvider) case final ready?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ref.read(projectBlueskyConsentProvider) != ready) {
          return;
        }
        ref.read(projectBlueskyConsentProvider.notifier).clearReturn();
        unawaited(_resumeBlueskyProject(ready));
      });
    }
    if (!FormFactorWidget.of(context).isLarge) {
      return RootOverlayScope(
        overlayContext: context,
        child: widget.child,
      );
    }
    final router = GoRouter.of(context);
    return RootOverlayScope(
      overlayContext: context,
      child: ListenableBuilder(
        listenable: router.routerDelegate,
        builder: (context, _) => _AuthenticatedShellNavigationScope(
          registerComposerContext: (branchContext) {
            _composerContext = branchContext;
          },
          registerBranchSelection: (selectBranch) {
            _selectBranch = selectBranch;
          },
          child: _LargeShellNavigationFrame(
            selectedIndex: _destinationIndexForLocation(
              router.state.matchedLocation,
            ),
            onDestinationSelected: (index) => _goDestination(context, index),
            composerContext: () =>
                widget.navigatorKey?.currentContext ??
                _composerContext ??
                context,
            child: widget.child,
          ),
        ),
      ),
    );
  }

  Future<void> _resumeBlueskyProject(ProjectBlueskyConsentReturn ready) async {
    final operation = ActiveAccountOperation.fromWidget(ref, ready.lease);
    if (!operation.isCurrent) return;
    try {
      final owner = ready.lease.session.account;
      final repository = await operation.step(
        () => ref.read(accountLocalPostDraftRepositoryProvider(owner).future),
      );
      final draft = await operation.step(() => repository.get(ready.draftId));
      if (draft.owner != owner ||
          draft.kind != LocalPostDraftKind.project ||
          draft.revision != ready.revision) {
        return;
      }
      final seed = await operation.step(
        () => const DraftComposerHydrator().hydrate(
          repository: repository,
          draft: draft,
        ),
      );
      if (!operation.isCurrent) return;
      final modalContext =
          widget.navigatorKey?.currentContext ?? _composerContext ?? context;
      if (!modalContext.mounted) return;
      if (!ready.authorized) {
        modalContext.showInfo(
          AppLocalizations.of(modalContext).projectBlueskyConsentUnavailable,
        );
      }
      await showProjectComposerSheet(
        modalContext,
        draftSeed: seed,
        draftOwner: ready.lease,
        resumeBlueskySelection: ready.authorized,
      );
    } on AccountOperationDiscarded {
      return;
    } on Object {
      if (mounted && operation.isCurrent) {
        context.showError(
          AppLocalizations.of(context).projectBlueskyConsentRestoreFailed,
        );
      }
    }
  }

  void _goDestination(BuildContext context, int index) {
    if (_selectBranch?.call(index) ?? false) return;
    if (index == 4 &&
        GoRouter.of(context).state.matchedLocation == RouteLocations.profile) {
      ref.read(profileReselectProvider.notifier).reselect();
      return;
    }
    if (index == 0 &&
        GoRouter.of(context).state.matchedLocation == RouteLocations.feed) {
      ref.read(feedReselectProvider.notifier).reselect();
      return;
    }
    final location = switch (index) {
      0 => RouteLocations.feed,
      1 => RouteLocations.search,
      2 => RouteLocations.messages,
      3 => RouteLocations.notifications,
      4 => RouteLocations.profile,
      5 => RouteLocations.savedPosts,
      6 => RouteLocations.scheduledPosts,
      7 => RouteLocations.drafts,
      8 => RouteLocations.settings,
      _ => throw RangeError.index(index, _menuDestinations),
    };
    context.go(location);
  }
}

class _AuthenticatedShellNavigationScope extends InheritedWidget {
  const new({
    required this.registerComposerContext,
    required this.registerBranchSelection,
    required super.child,
  });

  final ValueChanged<BuildContext> registerComposerContext;
  final ValueChanged<bool Function(int)> registerBranchSelection;

  static _AuthenticatedShellNavigationScope? maybeOf(
    BuildContext context,
  ) => context
      .dependOnInheritedWidgetOfExactType<_AuthenticatedShellNavigationScope>();

  @override
  bool updateShouldNotify(_AuthenticatedShellNavigationScope oldWidget) =>
      false;
}

class _ShellContent extends StatelessWidget {
  const new({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        key: const Key('large-shell-content'),
        constraints: const BoxConstraints(
          maxWidth: _largeScreenContentMaxWidth,
        ),
        child: SizedBox.expand(child: child),
      ),
    ),
  );
}

/// Public browsing shares member content sizing and navigation widgets.
class GuestNavigationFrame extends ConsumerStatefulWidget {
  const new({
    required this.child,
    required this.selectedIndex,
    required this.onDestinationSelected,
    super.key,
  });
  final Widget child;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  @override
  ConsumerState<GuestNavigationFrame> createState() =>
      _GuestNavigationFrameState();
}

class _GuestNavigationFrameState extends ConsumerState<GuestNavigationFrame> {
  final FocusNode _profileFocus = FocusNode();
  final GlobalKey _profileAnchor = GlobalKey();
  final GlobalKey<ScaffoldState> _scaffold = GlobalKey();
  final FocusNode _menuFocus = FocusNode();
  bool _drawerOpen = false;

  Future<void> _openLink(Uri uri) async {
    var opened = false;
    try {
      opened = await launchExternalLink(uri);
    } on Object {
      // Platform link handlers can fail by returning false or by throwing.
    }
    if (mounted && !opened) {
      context.showError(AppLocalizations.of(context).navigationLinkOpenError);
    }
  }

  @override
  void dispose() {
    _profileFocus.dispose();
    _menuFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badge = NotificationBadge.fromCount(0);
    final info = ref.read(appDependenciesProvider.exists)
        ? ref.watch(packageInfoProvider)
        : null;
    final version = info == null
        ? null
        : AppLocalizations.of(context)
              .navigationBuildVersion(info.version, info.buildNumber);
    if (FormFactorWidget.of(context).isLarge) {
      return Row(
        children: [
          _ShellNavigationRail(
            guest: true,
            selectedIndex: widget.selectedIndex,
            onDestinationSelected: widget.onDestinationSelected,
            notificationBadge: badge,
            buildVersionLabel: version,
            profileAnchorKey: _profileAnchor,
            profileFocusNode: _profileFocus,
            onOpenAccountSwitcher: null,
            onOpenTerms: () =>
                _openLink(Uri.parse('https://craftsky.social/terms')),
            onOpenPrivacy: () =>
                _openLink(Uri.parse('https://craftsky.social/privacy')),
            onOpenFeedback: () => openFeedback(context, _openLink),
            onCompose: (_) {},
          ),
          _ShellContent(child: widget.child),
        ],
      );
    }
    return Scaffold(
      key: _scaffold,
      onDrawerChanged: (open) => setState(() => _drawerOpen = open),
      drawer: _ShellDrawer(
        guest: true,
        selectedIndex: widget.selectedIndex,
        onDestinationSelected: widget.onDestinationSelected,
        notificationBadge: badge,
        buildVersionLabel: version,
        profileFocusNode: _profileFocus,
        onOpenAccountSwitcher: null,
        onOpenTerms: () =>
            _openLink(Uri.parse('https://craftsky.social/terms')),
        onOpenPrivacy: () =>
            _openLink(Uri.parse('https://craftsky.social/privacy')),
        onOpenFeedback: () => openFeedback(context, _openLink),
      ),
      body: AppShellDrawerScope(
        openDrawer: () => _scaffold.currentState?.openDrawer(),
        isDrawerOpen: _drawerOpen,
        menuButtonFocusNode: _menuFocus,
        child: widget.child,
      ),
      bottomNavigationBar: _ShellNavigationBar(
        guest: true,
        selectedIndex: widget.selectedIndex,
        onDestinationSelected: widget.onDestinationSelected,
        notificationBadge: badge,
        profileAvatarUrl: null,
        profileSeed: '',
        profileCustomisation: ProfileCustomisation.defaults,
        profileFocusNode: _profileFocus,
        onOpenAccountSwitcher: null,
      ),
    );
  }
}

class _LargeShellNavigationFrame extends ConsumerStatefulWidget {
  const new({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.composerContext,
    required this.child,
    this.linkLauncher = launchExternalLink,
    this.confirmOpenLink = showOpenLinkDialog,
    this.buildVersionLabel,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final BuildContext Function() composerContext;
  final Widget child;
  final ExternalLinkLauncher linkLauncher;
  final ExternalLinkConfirmer confirmOpenLink;
  final String? buildVersionLabel;

  @override
  ConsumerState<_LargeShellNavigationFrame> createState() =>
      _LargeShellNavigationFrameState();
}

class _LargeShellNavigationFrameState
    extends ConsumerState<_LargeShellNavigationFrame> {
  late final AccountActivationCoordinator _activation;
  final GlobalKey _profileAnchorKey = GlobalKey();
  final FocusNode _profileSwitcherFocusNode = FocusNode(
    debugLabel: 'Large navigation Profile account switcher',
  );

  @override
  void initState() {
    super.initState();
    _activation = AccountActivationCoordinator(
      readRegistry: () => ref.read(sessionRegistryProvider).requireValue,
      commitActivation: ref.read(sessionRegistryProvider.notifier).activate,
      invalidateAccountState: ref.read(accountStateInvalidatorProvider),
      resetToHome: () async => context.go(RouteLocations.home),
      confirmLeave: ref.read(unsavedWorkGuardProvider).confirmLeave,
    );
  }

  @override
  void dispose() {
    _profileSwitcherFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final formFactor = FormFactorWidget.of(context);
    final registry = ref.watch(sessionRegistryProvider).value;
    final activeAccount = registry?.activeLease?.session.account;
    final switcherState = registry == null
        ? null
        : AccountSwitcherState.fromRegistry(registry);
    final packageInfo =
        widget.buildVersionLabel == null &&
            ref.read(appDependenciesProvider.exists)
        ? ref.watch(packageInfoProvider)
        : null;
    final buildVersionLabel =
        widget.buildVersionLabel ??
        (packageInfo == null
            ? null
            : AppLocalizations.of(context).navigationBuildVersion(
                packageInfo.version,
                packageInfo.buildNumber,
              ));
    final notificationBadge = NotificationBadge.fromCount(
      activeAccount == null
          ? ref.watch(notificationNewCountProvider).value ?? 0
          : ref
                    .watch(accountNotificationNewCountProvider(activeAccount))
                    .value ??
                0,
    );
    final textDirection = Directionality.of(context);
    return Scaffold(
      body: Row(
        textDirection: switch (textDirection) {
          TextDirection.ltr => TextDirection.rtl,
          TextDirection.rtl => TextDirection.ltr,
        },
        children: [
          Expanded(
            child: Directionality(
              textDirection: textDirection,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ShellContent(child: widget.child),
                  if (formFactor == FormFactor.desktop) ...[
                    SizedBox(
                      key: const Key('desktop-sidebar-divider'),
                      width: 1.5,
                      child: ColoredBox(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    const DesktopDiscoverySidebar(),
                  ],
                ],
              ),
            ),
          ),
          Directionality(
            textDirection: textDirection,
            child: _ShellNavigationRail(
              selectedIndex: widget.selectedIndex,
              onDestinationSelected: widget.onDestinationSelected,
              notificationBadge: notificationBadge,
              buildVersionLabel: buildVersionLabel,
              profileAnchorKey: _profileAnchorKey,
              profileFocusNode: _profileSwitcherFocusNode,
              onOpenAccountSwitcher: switcherState == null
                  ? null
                  : () => _showLargeSwitcher(switcherState),
              onOpenTerms: () => _openExternalLink(
                Uri.parse('https://craftsky.social/terms'),
              ),
              onOpenPrivacy: () => _openExternalLink(
                Uri.parse('https://craftsky.social/privacy'),
              ),
              onOpenFeedback: _openFeedback,
              onCompose: _openComposer,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openExternalLink(Uri uri) async {
    var opened = false;
    try {
      opened = await widget.linkLauncher(uri);
    } on Object {
      // Platform link handlers can fail by returning false or by throwing.
    }
    if (!mounted || opened) return;
    context.showError(AppLocalizations.of(context).navigationLinkOpenError);
  }

  Future<void> _openFeedback() => openFeedback(context, _openExternalLink);

  void _openComposer(BuildContext anchorContext) {
    unawaited(
      showTopLevelPostComposerChooser(
        anchorContext,
        position: craftskyContextMenuAnchorPosition(anchorContext),
        showRegularComposer: (_) =>
            showPostComposerSheet(widget.composerContext()),
        showProjectComposer: (_) =>
            showProjectComposerSheet(widget.composerContext()),
      ),
    );
  }

  Future<void> _showLargeSwitcher(AccountSwitcherState state) async {
    final box =
        _profileAnchorKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final origin = box.localToGlobal(Offset.zero, ancestor: overlay);
    final position = RelativeRect.fromLTRB(
      origin.dx + box.size.width,
      origin.dy,
      overlay.size.width - origin.dx - box.size.width,
      overlay.size.height - origin.dy - box.size.height,
    );
    await showCraftskyContextPopover(
      context,
      position: position,
      estimatedHeight: _estimateAccountSwitcherHeight(state),
      child: SizedBox(
        width: 320,
        child: LiveAccountSwitcherContent(
          fallbackState: state,
          onSelect: _activation.activate,
          onAddAccount: () {
            Navigator.pop(context);
            unawaited(context.push(RouteLocations.addAccount));
          },
        ),
      ),
    );
  }

  double _estimateAccountSwitcherHeight(AccountSwitcherState state) {
    const verticalPadding = 16.0;
    const singleLineTileHeight = 56.0;
    const twoLineTileHeight = 72.0;
    const dividerHeight = 16.0;

    return verticalPadding +
        state.rows.length * twoLineTileHeight +
        dividerHeight +
        (state.canAddAccount ? singleLineTileHeight : twoLineTileHeight);
  }
}

class AppShell extends ConsumerStatefulWidget {
  const new({
    required this.navigationShell,
    this.linkLauncher = launchExternalLink,
    this.confirmOpenLink = showOpenLinkDialog,
    this.buildVersionLabel,
    super.key,
  });

  final StatefulNavigationShell navigationShell;
  final ExternalLinkLauncher linkLauncher;
  final ExternalLinkConfirmer confirmOpenLink;
  final String? buildVersionLabel;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

/// Declares whether the shell handles Back before Android starts the gesture.
class _AndroidBackToHome extends StatelessWidget {
  const new({required this.navigationShell, required this.child});

  final StatefulNavigationShell navigationShell;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return child;

    final router = GoRouter.of(context);
    final branch = navigationShell.route.branches[navigationShell.currentIndex];
    final state = router.state;
    // The guest drawer lives on the parent route. The member drawer uses this
    // route's local history.
    final backToHome =
        state.matchedLocation != RouteLocations.home &&
        branch.routes.contains(state.topRoute) &&
        ModalRoute.canPopOf(context) == false &&
        AppShellDrawerScope.maybeOf(context)?.isDrawerOpen != true;
    return PopScope<Object?>(
      canPop: !backToHome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && backToHome) router.go(RouteLocations.home);
      },
      child: child,
    );
  }
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  late final AccountActivationCoordinator _activation;
  final GlobalKey<ScaffoldState> _compactScaffoldKey = GlobalKey();
  final FocusNode _drawerProfileSwitcherFocusNode = FocusNode(
    debugLabel: 'Drawer Profile account switcher',
  );
  final FocusNode _drawerButtonFocusNode = FocusNode(
    debugLabel: 'Navigation drawer button',
  );
  final FocusNode _profileSwitcherFocusNode = FocusNode(
    debugLabel: 'Profile account switcher',
  );
  bool _isDrawerOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _activation = AccountActivationCoordinator(
      readRegistry: () => ref.read(sessionRegistryProvider).requireValue,
      commitActivation: ref.read(sessionRegistryProvider.notifier).activate,
      invalidateAccountState: ref.read(accountStateInvalidatorProvider),
      resetToHome: () async => context.go(RouteLocations.home),
      confirmLeave: ref.read(unsavedWorkGuardProvider).confirmLeave,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _drawerButtonFocusNode.dispose();
    _drawerProfileSwitcherFocusNode.dispose();
    _profileSwitcherFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    final lease = ref.read(sessionRegistryProvider).value?.activeLease?.session;
    if (lease != null) ref.invalidate(subscriptionAccessProvider(lease));
  }

  @override
  Widget build(BuildContext context) => _AndroidBackToHome(
    navigationShell: widget.navigationShell,
    child: _buildShell(context),
  );

  Widget _buildShell(BuildContext context) {
    if (ref.watch(isGuestBrowsingProvider)) {
      return widget.navigationShell;
    }
    final formFactor = FormFactorWidget.of(context);
    final registry = ref.watch(sessionRegistryProvider).value;
    final activeIdentity = ref.watch(activeAccountIdentityProvider).value;
    final activeLease = registry?.activeLease?.session;
    final activeAccount = activeLease?.account;
    if (activeLease != null) {
      ref.listen(subscriptionAccessProvider(activeLease), (previous, next) {
        final prior = previous?.value?.effectiveTier;
        if (next case AsyncData(:final value)
            when prior != null &&
                prior != value.effectiveTier &&
                value.did == activeLease.account.did) {
          ref
            ..invalidate(activeAccountIdentityProvider)
            ..invalidate(
              userProfileProvider(
                activeLease.account.did,
                audience: ref.read(browsingContextProvider),
              ),
            )
            ..invalidate(savedPostFoldersProvider(activeLease.account))
            ..invalidate(savedPostsProvider)
            ..invalidate(followerGrowthProvider);
          if (registry?.activeLease case final ownerLease?) {
            ref.invalidate(profilePinsProvider(ownerLease));
          }
          if (!value.allowsBusiness) {
            final path = GoRouter.of(
              context,
            ).routeInformationProvider.value.uri.path;
            if (path ==
                    '${RouteLocations.settings}/${RouteLocations.businessChild}' ||
                path ==
                    '${RouteLocations.settings}/${RouteLocations.productsChild}' ||
                path ==
                    '${RouteLocations.settings}/${RouteLocations.eventsChild}') {
              context.go(RouteLocations.settings);
            }
          }
        }
      });
    }
    final switcherState = registry == null
        ? null
        : AccountSwitcherState.fromRegistry(registry);
    final packageInfo =
        widget.buildVersionLabel == null &&
            ref.read(appDependenciesProvider.exists)
        ? ref.watch(packageInfoProvider)
        : null;
    final buildVersionLabel =
        widget.buildVersionLabel ??
        (packageInfo == null
            ? null
            : AppLocalizations.of(context).navigationBuildVersion(
                packageInfo.version,
                packageInfo.buildNumber,
              ));
    final activeAvatarUrl =
        (activeIdentity?.lease == activeLease
            ? activeIdentity?.profile.avatar
            : null) ??
        (activeAccount == null
            ? null
            : registry?.sessions[activeAccount.did]?.cachedAvatarUrl);
    final activeProfile = activeIdentity?.lease == activeLease
        ? activeIdentity?.profile
        : null;
    final access = activeLease == null
        ? null
        : ref.watch(subscriptionAccessProvider(activeLease));
    final hasPlus = switch (access) {
      AsyncData(:final value) => value.allowsPlus,
      _ => false,
    };
    final activeCustomisation = hasPlus
        ? (activeProfile?.customisation ??
              (activeAccount == null
                  ? ProfileCustomisation.defaults
                  : registry
                            ?.sessions[activeAccount.did]
                            ?.cachedCustomisation ??
                        ProfileCustomisation.defaults))
        : ProfileCustomisation.defaults;
    final notificationBadge = NotificationBadge.fromCount(
      activeAccount == null
          ? ref.watch(notificationNewCountProvider).value ?? 0
          : ref
                    .watch(accountNotificationNewCountProvider(activeAccount))
                    .value ??
                0,
    );
    final selectedDestinationIndex = _selectedDestinationIndex(
      GoRouterState.of(context).matchedLocation,
      widget.navigationShell.currentIndex,
    );
    if (formFactor.isLarge) {
      if (_AuthenticatedShellNavigationScope.maybeOf(context)
          case final scope?) {
        scope.registerComposerContext(
          widget
                  .navigationShell
                  .route
                  .branches[widget.navigationShell.currentIndex]
                  .navigatorKey
                  .currentContext ??
              context,
        );
        scope.registerBranchSelection((index) {
          if (!mounted) return false;
          _goDestination(index);
          return true;
        });
        return widget.navigationShell;
      }
      return _LargeShellNavigationFrame(
        selectedIndex: selectedDestinationIndex,
        onDestinationSelected: _goDestination,
        composerContext: () =>
            widget
                .navigationShell
                .route
                .branches[widget.navigationShell.currentIndex]
                .navigatorKey
                .currentContext ??
            context,
        linkLauncher: widget.linkLauncher,
        confirmOpenLink: widget.confirmOpenLink,
        buildVersionLabel: widget.buildVersionLabel,
        child: widget.navigationShell,
      );
    }

    final router = GoRouter.of(context);
    return Scaffold(
      key: _compactScaffoldKey,
      // Child pages own the edge gesture for platform Back navigation.
      drawerEnableOpenDragGesture:
          router.routerDelegate.currentConfiguration.isNotEmpty &&
          router.state.topRoute ==
              widget
                  .navigationShell
                  .route
                  .branches[widget.navigationShell.currentIndex]
                  .defaultRoute,
      body: AppShellDrawerScope(
        openDrawer: () => _compactScaffoldKey.currentState?.openDrawer(),
        isDrawerOpen: _isDrawerOpen,
        menuButtonFocusNode: _drawerButtonFocusNode,
        child: widget.navigationShell,
      ),
      onDrawerChanged: (isOpen) {
        if (_isDrawerOpen != isOpen) {
          final shouldRestoreMenuFocus = _isDrawerOpen && !isOpen;
          setState(() => _isDrawerOpen = isOpen);
          if (shouldRestoreMenuFocus) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _drawerButtonFocusNode.requestFocus();
            });
          }
        }
      },
      drawer: ListenableBuilder(
        listenable: router.routerDelegate,
        builder: (context, _) => _ShellDrawer(
          selectedIndex: _selectedDestinationIndex(
            router.state.matchedLocation,
            widget.navigationShell.currentIndex,
          ),
          onDestinationSelected: _goDestination,
          notificationBadge: notificationBadge,
          buildVersionLabel: buildVersionLabel,
          profileFocusNode: _drawerProfileSwitcherFocusNode,
          onOpenAccountSwitcher: switcherState == null
              ? null
              : () => _showCompactSwitcher(switcherState),
          onOpenTerms: () => _openExternalLink(
            Uri.parse('https://craftsky.social/terms'),
          ),
          onOpenPrivacy: () => _openExternalLink(
            Uri.parse('https://craftsky.social/privacy'),
          ),
          onOpenFeedback: _openFeedback,
        ),
      ),
      bottomNavigationBar:
          widget.navigationShell.currentIndex < _primaryDestinations.length
          ? _ShellNavigationBar(
              selectedIndex: widget.navigationShell.currentIndex,
              onDestinationSelected: _goBranch,
              notificationBadge: notificationBadge,
              profileAvatarUrl: activeAvatarUrl,
              profileSeed:
                  activeProfile?.displayName ?? activeProfile?.handle ?? '',
              profileCustomisation: activeCustomisation,
              profileFocusNode: _profileSwitcherFocusNode,
              onOpenAccountSwitcher: switcherState == null
                  ? null
                  : () => _showCompactSwitcher(switcherState),
            )
          : null,
    );
  }

  void _goBranch(int index) {
    if (index == 4 &&
        GoRouter.of(context).state.matchedLocation == RouteLocations.profile) {
      ref.read(profileReselectProvider.notifier).reselect();
      return;
    }
    if (index == 0 &&
        GoRouter.of(context).state.matchedLocation == RouteLocations.feed) {
      ref.read(feedReselectProvider.notifier).reselect();
      return;
    }
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  void _goDestination(int index) {
    _goBranch(index);
  }

  Future<void> _openExternalLink(Uri uri) async {
    var opened = false;
    try {
      opened = await widget.linkLauncher(uri);
    } on Object {
      // Platform link handlers can fail by returning false or by throwing.
    }
    if (!mounted || opened) return;
    context.showError(AppLocalizations.of(context).navigationLinkOpenError);
  }

  Future<void> _openFeedback() => openFeedback(context, _openExternalLink);

  Future<void> _showCompactSwitcher(AccountSwitcherState state) =>
      showAccountSwitcherSheet(
        context: context,
        fallbackState: state,
        onSelect: _activation.activate,
        onAddAccount: () {
          Navigator.pop(context);
          unawaited(context.push(RouteLocations.addAccount));
        },
      );
}

class _ShellDrawer extends StatefulWidget {
  const new({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.notificationBadge,
    required this.buildVersionLabel,
    required this.profileFocusNode,
    required this.onOpenAccountSwitcher,
    required this.onOpenTerms,
    required this.onOpenPrivacy,
    required this.onOpenFeedback,
    this.guest = false,
  });

  final bool guest;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final NotificationBadge notificationBadge;
  final String? buildVersionLabel;
  final FocusNode profileFocusNode;
  final VoidCallback? onOpenAccountSwitcher;
  final Future<void> Function() onOpenTerms;
  final Future<void> Function() onOpenPrivacy;
  final Future<void> Function() onOpenFeedback;

  @override
  State<_ShellDrawer> createState() => _ShellDrawerState();
}

class _ShellDrawerState extends State<_ShellDrawer> {
  var _actionClaimed = false;

  int get selectedIndex => widget.selectedIndex;
  ValueChanged<int> get onDestinationSelected => widget.onDestinationSelected;
  NotificationBadge get notificationBadge => widget.notificationBadge;
  String? get buildVersionLabel => widget.buildVersionLabel;
  FocusNode get profileFocusNode => widget.profileFocusNode;
  VoidCallback? get onOpenAccountSwitcher => widget.onOpenAccountSwitcher;
  Future<void> Function() get onOpenTerms => widget.onOpenTerms;
  Future<void> Function() get onOpenPrivacy => widget.onOpenPrivacy;
  Future<void> Function() get onOpenFeedback => widget.onOpenFeedback;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final spacing = theme.extension<SpacingTheme>()!;
    return Drawer(
      backgroundColor: swatches.paper3,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: _navigationDrawerShape(theme),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showFooter = _hasRoomForNavigationFooter(
              context,
              constraints.maxHeight,
              rail: false,
              hasVersion: buildVersionLabel != null,
              destinationCount: widget.guest ? 2 : null,
              hasCompose: !widget.guest,
            );
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.symmetric(vertical: spacing.sp2),
                    children: [
                      for (final (index, destination)
                          in (widget.guest
                                  ? _primaryDestinations.take(2)
                                  : _primaryDestinations)
                              .indexed)
                        ListTile(
                          selected: selectedIndex == index,
                          leading: index == 4
                              ? _DestinationIcon(
                                  icon: selectedIndex == index
                                      ? destination.selectedIcon
                                      : destination.icon,
                                  profileMenuItem: true,
                                  profileSelected: selectedIndex == index,
                                  onTapDestination: () =>
                                      _selectAndClose(context, index),
                                  onOpenAccountSwitcher:
                                      onOpenAccountSwitcher == null
                                      ? null
                                      : () => _openAccountSwitcher(context),
                                )
                              : ExcludeSemantics(
                                  excluding: index != 2,
                                  child: _DestinationIcon(
                                    messaging: index == 2,
                                    icon: selectedIndex == index
                                        ? destination.selectedIcon
                                        : destination.icon,
                                    badge: index == 3
                                        ? notificationBadge
                                        : null,
                                  ),
                                ),
                          title: Semantics(
                            label: _destinationSemanticsLabel(
                              context,
                              index: index,
                              notificationBadge: notificationBadge,
                            ),
                            excludeSemantics: true,
                            child: Text(_destinationLabel(l10n, index)),
                          ),
                          trailing: index == 4 && onOpenAccountSwitcher != null
                              ? _AccountSwitcherButton(
                                  focusNode: profileFocusNode,
                                  onPressed: () =>
                                      _openAccountSwitcher(context),
                                )
                              : null,
                          onTap: () => _selectAndClose(context, index),
                        ),
                      if (!widget.guest)
                        for (final (offset, destination)
                            in _secondaryDestinations.indexed)
                          ListTile(
                            selected:
                                selectedIndex ==
                                _primaryDestinations.length + offset,
                            leading: _DestinationIcon(
                              icon:
                                  selectedIndex ==
                                      _primaryDestinations.length + offset
                                  ? destination.selectedIcon
                                  : destination.icon,
                            ),
                            title: Text(
                              _destinationLabel(
                                l10n,
                                _primaryDestinations.length + offset,
                              ),
                            ),
                            onTap: () => _selectAndClose(
                              context,
                              _primaryDestinations.length + offset,
                            ),
                          ),
                    ],
                  ),
                ),
                if (!showFooter)
                  TextButton(
                    onPressed: () => _openExternalLink(context, onOpenFeedback),
                    child: Text(l10n.navigationFeedback),
                  ),
                if (showFooter) ...[
                  ListTile(
                    dense: true,
                    minTileHeight: _utilityLinkHeight,
                    title: Text(l10n.navigationTerms),
                    onTap: () => _openExternalLink(context, onOpenTerms),
                  ),
                  ListTile(
                    dense: true,
                    minTileHeight: _utilityLinkHeight,
                    title: Text(l10n.navigationPrivacy),
                    onTap: () => _openExternalLink(context, onOpenPrivacy),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      spacing.sp4,
                      spacing.sp1,
                      spacing.sp4,
                      spacing.sp3,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _openExternalLink(
                            context,
                            onOpenFeedback,
                          ),
                          icon: const Icon(CraftskyIconsBold.comment),
                          label: Text(l10n.navigationFeedback),
                        ),
                        if (buildVersionLabel case final label?) ...[
                          SizedBox(height: spacing.sp1),
                          _BuildVersionText(label),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  void _selectAndClose(BuildContext context, int index) {
    if (!_claimAction()) return;
    Navigator.pop(context);
    onDestinationSelected(index);
  }

  void _openAccountSwitcher(BuildContext context) {
    if (!_claimAction()) return;
    Navigator.pop(context);
    onOpenAccountSwitcher?.call();
  }

  void _openExternalLink(
    BuildContext context,
    Future<void> Function() open,
  ) {
    if (!_claimAction()) return;
    Navigator.pop(context);
    unawaited(open());
  }

  bool _claimAction() {
    if (_actionClaimed) return false;
    _actionClaimed = true;
    return true;
  }
}

class _ShellNavigationBar extends StatelessWidget {
  const new({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.notificationBadge,
    required this.profileAvatarUrl,
    required this.profileSeed,
    required this.profileCustomisation,
    required this.profileFocusNode,
    required this.onOpenAccountSwitcher,
    this.guest = false,
  });

  final bool guest;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final NotificationBadge notificationBadge;
  final String? profileAvatarUrl;
  final String profileSeed;
  final ProfileCustomisation profileCustomisation;
  final FocusNode profileFocusNode;
  final VoidCallback? onOpenAccountSwitcher;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    // Column sits above the safe-area inset as the Scaffold's
    // bottomNavigationBar, so the ink rule paints on top of the
    // NavigationBar's fill rather than being clipped behind it.
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(height: 1.5, color: onSurface),
        NavigationBar(
          selectedIndex: selectedIndex,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
          onDestinationSelected: onDestinationSelected,
          destinations: [
            for (final (index, d)
                in (guest ? _primaryDestinations.take(2) : _primaryDestinations)
                    .indexed)
              NavigationDestination(
                icon: _DestinationIcon(
                  messaging: index == 2,
                  icon: d.icon,
                  badge: index == 3 ? notificationBadge : null,
                  profileAvatarUrl: index == 4 ? profileAvatarUrl : null,
                  profileSeed: index == 4 ? profileSeed : '',
                  profileCustomisation: index == 4
                      ? profileCustomisation
                      : ProfileCustomisation.defaults,
                  onTapDestination: index == 4
                      ? () => onDestinationSelected(index)
                      : null,
                  profileFocusNode: index == 4 ? profileFocusNode : null,
                  onOpenAccountSwitcher: index == 4
                      ? onOpenAccountSwitcher
                      : null,
                ),
                selectedIcon: _DestinationIcon(
                  messaging: index == 2,
                  icon: d.selectedIcon,
                  badge: index == 3 ? notificationBadge : null,
                  profileAvatarUrl: index == 4 ? profileAvatarUrl : null,
                  profileSeed: index == 4 ? profileSeed : '',
                  profileCustomisation: index == 4
                      ? profileCustomisation
                      : ProfileCustomisation.defaults,
                  profileSelected: index == 4,
                  onTapDestination: index == 4
                      ? () => onDestinationSelected(index)
                      : null,
                  profileFocusNode: index == 4 ? profileFocusNode : null,
                  onOpenAccountSwitcher: index == 4
                      ? onOpenAccountSwitcher
                      : null,
                ),
                label: _destinationSemanticsLabel(
                  context,
                  index: index,
                  notificationBadge: notificationBadge,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ShellNavigationRail extends StatelessWidget {
  const new({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.notificationBadge,
    required this.buildVersionLabel,
    required this.profileAnchorKey,
    required this.profileFocusNode,
    required this.onOpenAccountSwitcher,
    required this.onOpenTerms,
    required this.onOpenPrivacy,
    required this.onOpenFeedback,
    required this.onCompose,
    this.guest = false,
  });

  final bool guest;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final NotificationBadge notificationBadge;
  final String? buildVersionLabel;
  final GlobalKey profileAnchorKey;
  final FocusNode profileFocusNode;
  final VoidCallback? onOpenAccountSwitcher;
  final Future<void> Function() onOpenTerms;
  final Future<void> Function() onOpenPrivacy;
  final Future<void> Function() onOpenFeedback;
  final ValueChanged<BuildContext> onCompose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    return Material(
      color: theme.scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: _navigationRailBorder(theme),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showFooter = _hasRoomForNavigationFooter(
            context,
            constraints.maxHeight,
            rail: true,
            hasVersion: buildVersionLabel != null,
            destinationCount: guest ? 2 : null,
            hasCompose: !guest,
          );
          return Column(
            children: [
              Expanded(
                child: NavigationRail(
                  backgroundColor: Colors.transparent,
                  selectedIndex: selectedIndex,
                  onDestinationSelected: onDestinationSelected,
                  extended: true,
                  scrollable: true,
                  trailing: guest
                      ? null
                      : Padding(
                          padding: EdgeInsets.fromLTRB(
                            spacing.sp3,
                            spacing.sp2,
                            spacing.sp3,
                            spacing.sp3,
                          ),
                          child: SizedBox(
                            width: 200,
                            child: Builder(
                              builder: (buttonContext) =>
                                  CraftskyFloatingActionButton.extended(
                                    tooltip: l10n.postComposeAction,
                                    minimumHeight: 44,
                                    onPressed: () => onCompose(buttonContext),
                                    icon: const Icon(CraftskyIconsBold.add),
                                    label: Text(l10n.postComposeAction),
                                  ),
                            ),
                          ),
                        ),
                  destinations: [
                    for (final (index, d)
                        in (guest
                                ? _primaryDestinations.take(2)
                                : _menuDestinations)
                            .indexed)
                      NavigationRailDestination(
                        icon: _DestinationIcon(
                          icon: d.icon,
                          messaging: index == 2,
                          badge: index == 3 ? notificationBadge : null,
                          profileMenuItem: index == 4,
                          profileSelected: index == 4 && selectedIndex == index,
                          onTapDestination: index == 4
                              ? () => onDestinationSelected(index)
                              : null,
                          onOpenAccountSwitcher: index == 4
                              ? onOpenAccountSwitcher
                              : null,
                        ),
                        selectedIcon: _DestinationIcon(
                          icon: d.selectedIcon,
                          messaging: index == 2,
                          badge: index == 3 ? notificationBadge : null,
                          profileMenuItem: index == 4,
                          profileSelected: index == 4 && selectedIndex == index,
                          onTapDestination: index == 4
                              ? () => onDestinationSelected(index)
                              : null,
                          onOpenAccountSwitcher: index == 4
                              ? onOpenAccountSwitcher
                              : null,
                        ),
                        label: index == 4
                            ? _ProfileRailLabel(
                                anchorKey: profileAnchorKey,
                                label: _destinationSemanticsLabel(
                                  context,
                                  index: index,
                                  notificationBadge: notificationBadge,
                                ),
                                focusNode: profileFocusNode,
                                onOpenAccountSwitcher: onOpenAccountSwitcher,
                              )
                            : Semantics(
                                label: _destinationSemanticsLabel(
                                  context,
                                  index: index,
                                  notificationBadge: notificationBadge,
                                ),
                                excludeSemantics: true,
                                child: Text(_destinationLabel(l10n, index)),
                              ),
                      ),
                  ],
                ),
              ),
              if (!showFooter)
                TextButton(
                  onPressed: () => unawaited(onOpenFeedback()),
                  child: Text(l10n.navigationFeedback),
                ),
              if (showFooter)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    spacing.sp3,
                    spacing.sp2,
                    spacing.sp3,
                    spacing.sp3,
                  ),
                  child: SizedBox(
                    width: 200,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextButton(
                          style: _utilityLinkButtonStyle(),
                          onPressed: () => unawaited(onOpenTerms()),
                          child: Text(l10n.navigationTerms),
                        ),
                        TextButton(
                          style: _utilityLinkButtonStyle(),
                          onPressed: () => unawaited(onOpenPrivacy()),
                          child: Text(l10n.navigationPrivacy),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => unawaited(onOpenFeedback()),
                          icon: const Icon(CraftskyIconsBold.comment),
                          label: Text(l10n.navigationFeedback),
                        ),
                        if (buildVersionLabel case final label?) ...[
                          SizedBox(height: spacing.sp1),
                          _BuildVersionText(label),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _BuildVersionText extends StatelessWidget {
  const new(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      label,
      textAlign: TextAlign.center,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _ProfileRailLabel extends StatelessWidget {
  const new({
    required this.anchorKey,
    required this.label,
    required this.focusNode,
    required this.onOpenAccountSwitcher,
  });

  final GlobalKey anchorKey;
  final String label;
  final FocusNode focusNode;
  final VoidCallback? onOpenAccountSwitcher;

  @override
  Widget build(BuildContext context) {
    final open = onOpenAccountSwitcher;
    return SizedBox(
      width: _profileRailLabelWidth,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: label,
              excludeSemantics: true,
              child: Text(label),
            ),
          ),
          if (open != null)
            _AccountSwitcherButton(
              key: anchorKey,
              focusNode: focusNode,
              onPressed: open,
            ),
        ],
      ),
    );
  }
}

class _AccountSwitcherButton extends StatelessWidget {
  const new({
    required this.focusNode,
    required this.onPressed,
    super.key,
  });

  final FocusNode focusNode;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    focusNode: focusNode,
    tooltip: AppLocalizations.of(context).accountSwitcherTooltip,
    onPressed: onPressed,
    icon: const Icon(CraftskyIconsBold.switchAccount),
  );
}

ButtonStyle _utilityLinkButtonStyle() => TextButton.styleFrom(
  minimumSize: const Size(64, _utilityLinkHeight),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

String _destinationLabel(AppLocalizations l10n, int index) => switch (index) {
  0 => l10n.homeTitle,
  1 => l10n.searchTitle,
  2 => l10n.chatInboxTitle,
  3 => l10n.notificationsTitle,
  4 => l10n.navigationProfile,
  5 => l10n.navigationSaved,
  6 => l10n.navigationScheduled,
  7 => l10n.draftsTitle,
  8 => l10n.profileSettingsAction,
  _ => throw RangeError.index(index, _menuDestinations),
};

int _selectedDestinationIndex(String matchedLocation, int branchIndex) {
  if (matchedLocation.startsWith(RouteLocations.messages)) return 2;
  if (matchedLocation == RouteLocations.messagingSettings) return 8;
  if (matchedLocation.startsWith(RouteLocations.savedPosts)) return 5;
  if (matchedLocation.startsWith(RouteLocations.scheduledPosts)) return 6;
  if (matchedLocation.startsWith(RouteLocations.drafts)) return 7;
  if (matchedLocation.startsWith(RouteLocations.settings)) return 8;
  return branchIndex;
}

int _destinationIndexForLocation(String matchedLocation) {
  final personalDestination = _selectedDestinationIndex(matchedLocation, 4);
  if (personalDestination != 4) return personalDestination;
  if (matchedLocation.startsWith(RouteLocations.projects)) return 0;
  if (matchedLocation.startsWith(RouteLocations.search)) return 1;
  if (matchedLocation.startsWith(RouteLocations.notifications)) return 3;
  if (matchedLocation.startsWith(RouteLocations.profile)) return 4;
  return 0;
}

String _destinationSemanticsLabel(
  BuildContext context, {
  required int index,
  required NotificationBadge notificationBadge,
}) {
  final l10n = AppLocalizations.of(context);
  final label = _destinationLabel(l10n, index);
  if (index != 3 || !notificationBadge.visible) return label;
  final countLabel = l10n.notificationNewActivityCount(notificationBadge.count);
  return '$label, $countLabel';
}

/// Uses the same active, lease-fenced identity as the bottom navigation.
class _ActiveAccountAvatar extends ConsumerWidget {
  const new({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registry = ref.watch(sessionRegistryProvider).value;
    final lease = registry?.activeLease?.session;
    final identity = ref.watch(activeAccountIdentityProvider).value;
    final profile = identity?.lease == lease ? identity?.profile : null;
    final cached = lease == null ? null : registry?.sessions[lease.account.did];
    final access = lease == null
        ? null
        : ref.watch(subscriptionAccessProvider(lease)).value;
    return SizedBox.square(
      dimension: 24,
      child: OverflowBox(
        minWidth: 32,
        maxWidth: 32,
        minHeight: 32,
        maxHeight: 32,
        child: FittedBox(
          child: AccountAvatar(
            avatarUrl: profile?.avatar ?? cached?.cachedAvatarUrl,
            seed:
                profile?.displayName ??
                profile?.handle ??
                cached?.cachedDisplayName ??
                cached?.handle.value ??
                '',
            customisation: access?.allowsPlus == true
                ? profile?.customisation ??
                      cached?.cachedCustomisation ??
                      ProfileCustomisation.defaults
                : ProfileCustomisation.defaults,
            selected: selected,
          ),
        ),
      ),
    );
  }
}

class _DestinationIcon extends StatelessWidget {
  const new({
    required this.icon,
    this.badge,
    this.messaging = false,
    this.profileAvatarUrl,
    this.profileSeed = '',
    this.profileCustomisation = ProfileCustomisation.defaults,
    this.profileSelected = false,
    this.profileMenuItem = false,
    this.onTapDestination,
    this.profileFocusNode,
    this.onOpenAccountSwitcher,
  });

  final IconData icon;
  final NotificationBadge? badge;
  final bool messaging;
  final String? profileAvatarUrl;
  final String profileSeed;
  final ProfileCustomisation profileCustomisation;
  final bool profileSelected;
  final bool profileMenuItem;
  final VoidCallback? onTapDestination;
  final FocusNode? profileFocusNode;
  final VoidCallback? onOpenAccountSwitcher;

  @override
  Widget build(BuildContext context) {
    if (messaging) return ChatUnreadIcon(icon: icon);
    final value = badge;
    var child = profileMenuItem
        ? _ActiveAccountAvatar(selected: profileSelected)
        : onOpenAccountSwitcher == null
        ? Icon(icon)
        : AccountAvatar(
            avatarUrl: profileAvatarUrl,
            seed: profileSeed,
            customisation: profileCustomisation,
            selected: profileSelected,
          );
    if (value != null && value.visible) {
      child = Badge(label: Text(value.label), child: child);
    }
    final open = onOpenAccountSwitcher;
    if (open == null) return child;
    final detector = FocusableActionDetector(
      focusNode: profileFocusNode,
      shortcuts: {
        LogicalKeySet(LogicalKeyboardKey.alt, LogicalKeyboardKey.arrowDown):
            const ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            open();
            return null;
          },
        ),
      },
      child: Semantics(
        onLongPress: open,
        hint: AppLocalizations.of(context).accountSwitcherLongPressHint,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            profileFocusNode?.requestFocus();
            onTapDestination?.call();
          },
          onLongPress: open,
          child: child,
        ),
      ),
    );
    if (profileMenuItem) return detector;
    return Tooltip(
      message: AppLocalizations.of(context).accountSwitcherTooltip,
      child: detector,
    );
  }
}
