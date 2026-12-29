import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/business/providers/profile_business_events_provider.dart';
import 'package:craftsky_app/chat/widgets/chat_recipient_picker.dart';
import 'package:craftsky_app/chat/widgets/profile_message_button.dart';
import 'package:craftsky_app/collections/strip.dart';
import 'package:craftsky_app/feed/providers/user_comments_provider.dart';
import 'package:craftsky_app/feed/providers/user_posts_provider.dart';
import 'package:craftsky_app/feed/providers/user_reposts_provider.dart';
import 'package:craftsky_app/feed/widgets/post_image_gallery.dart';
import 'package:craftsky_app/feed/widgets/post_type_chooser.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/report_flow.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_feature_access.dart';
import 'package:craftsky_app/profile/models/profile_handle.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/profile/pages/edit_profile_dialog.dart';
import 'package:craftsky_app/profile/providers/block_profile_overlay.dart';
import 'package:craftsky_app/profile/providers/profile_relationship_provider.dart';
import 'package:craftsky_app/profile/providers/profile_reselect_provider.dart';
import 'package:craftsky_app/profile/providers/toggle_block_profile_provider.dart';
import 'package:craftsky_app/profile/providers/toggle_follow_profile_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card_dialog.dart';
import 'package:craftsky_app/profile/widgets/follow_reaction.dart';
import 'package:craftsky_app/profile/widgets/profile_actions.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar_hero.dart';
import 'package:craftsky_app/profile/widgets/profile_customisation_theme.dart';
import 'package:craftsky_app/profile/widgets/profile_entrance.dart';
import 'package:craftsky_app/profile/widgets/profile_meta_section.dart';
import 'package:craftsky_app/profile/widgets/profile_sliver_app_bar.dart';
import 'package:craftsky_app/profile/widgets/profile_tab_bar.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_about_tab.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_comments_tab.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_events_tab.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_posts_tab.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_products_tab.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_projects_tab.dart';
import 'package:craftsky_app/profile/widgets/profile_tabs/profile_reposts_tab.dart';
import 'package:craftsky_app/projects/providers/user_projects_provider.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/browsing/guest_frame.dart';
import 'package:craftsky_app/shared/errors/notification_destination_error.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/sharing/copy_link_menu_item.dart';
import 'package:craftsky_app/shared/sharing/record_links.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/shared/widgets/notification_destination_error_state.dart';
import 'package:craftsky_app/shared/widgets/scroll_to_top_button.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/theme/chunky_icon_button.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_floating_action_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Unified profile screen. Used by the bottom-nav `Profile` branch
/// (no [did], resolves to the signed-in user) and by
/// `/profiles/:did` deep links. Self-vs-visitor differs only in the
/// action row and compose button — the rest of the chrome is shared.
class ProfilePage extends ConsumerWidget {
  const new({
    this.did,
    super.key,
  });

  /// DID of the profile to render. `null` resolves to the signed-in
  /// user from `authSessionProvider`.
  final Did? did;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authSessionProvider).value;
    final viewerAccount = switch (auth) {
      SignedIn(:final did) => AccountKey(did.toString()),
      _ => null,
    };
    final myDid = switch (auth) {
      SignedIn(:final did) => did,
      _ => null,
    };

    final targetDid = did ?? myDid;
    if (targetDid == null) {
      // Either auth is still loading or a visitor route somehow
      // landed here without a DID. Both are transient — show a
      // neutral progress state and let the router redirect resolve.
      return const Scaffold(
        body: Center(child: StitchProgressIndicator()),
      );
    }

    return _ProfileScaffold(
      did: targetDid,
      viewerDid: myDid,
      viewerAccount: viewerAccount,
    );
  }
}

class _ProfileScaffold extends ConsumerWidget {
  const new({
    required this.did,
    required this.viewerDid,
    required this.viewerAccount,
  });

  final Did did;
  final Did? viewerDid;
  final AccountKey? viewerAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(
      userProfileProvider(did, audience: ref.read(browsingContextProvider)),
    );
    final l10n = AppLocalizations.of(context);
    final isCompact = FormFactor.fromWidth(
      MediaQuery.sizeOf(context).width,
    ).isSmall;
    ref.listen(
      userProfileProvider(did, audience: ref.read(browsingContextProvider)),
      (previous, next) {
        final profile = next.value;
        final lease = ref
            .read(sessionRegistryProvider)
            .value
            ?.activeLease
            ?.session;
        if (profile == null || profile.did != viewerDid || lease == null) {
          return;
        }
        unawaited(
          ref
              .read(sessionRegistryProvider.notifier)
              .updateCachedIdentity(
                lease,
                displayName: profile.displayName,
                avatarUrl: profile.avatar,
                customisation: profile.customisation,
              ),
        );
      },
    );
    final destinationError = profileAsync.error;
    if (destinationError != null &&
        classifyNotificationDestinationError(destinationError) ==
            NotificationDestinationErrorKind.permanentUnavailable) {
      return Scaffold(
        appBar: _profileNavigationAppBar(context),
        body: _destinationErrorState(context, ref, destinationError),
      );
    }

    return switch (profileAsync) {
      AsyncValue(:final value?) => Scaffold(
        floatingActionButton: value.did == viewerDid && isCompact
            ? Builder(
                builder: (buttonContext) =>
                    CraftskyFloatingActionButton.extended(
                      tooltip: l10n.postComposeAction,
                      onPressed: () => unawaited(
                        showTopLevelPostComposerChooser(
                          buttonContext,
                          position: craftskyContextMenuAnchorPosition(
                            buttonContext,
                          ),
                        ),
                      ),
                      icon: const Icon(CraftskyIconsBold.add),
                      label: Text(l10n.postComposeAction),
                    ),
              )
            : null,
        body: switch (destinationError) {
          final error? => Column(
            children: [
              _destinationErrorState(context, ref, error),
              Expanded(
                child: _ProfileBody(
                  profile: value,
                  isOwnProfile: value.did == viewerDid,
                  viewerAccount: viewerAccount,
                ),
              ),
            ],
          ),
          null => _ProfileBody(
            profile: value,
            isOwnProfile: value.did == viewerDid,
            viewerAccount: viewerAccount,
          ),
        },
      ),
      AsyncError(:final error) => Scaffold(
        appBar: _profileNavigationAppBar(context),
        body: _destinationErrorState(context, ref, error),
      ),
      _ => Scaffold(
        appBar: ProfileAvatarHeroDestination.maybeOf(context) == null
            ? _profileNavigationAppBar(context)
            : null,
        body: const _ProfileShellSkeleton(),
      ),
    };
  }

  Widget _destinationErrorState(
    BuildContext context,
    WidgetRef ref,
    Object error,
  ) => NotificationDestinationErrorState(
    error: error,
    onRetry: () => ref.invalidate(
      userProfileProvider(did, audience: ref.read(browsingContextProvider)),
    ),
    onBack: () {
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
      } else {
        const FeedRoute().go(context);
      }
    },
    onViewNotifications: () => const NotificationsRoute().go(context),
  );
}

class _ProfileShellSkeleton extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final transition = ProfileAvatarHeroDestination.maybeOf(context);
    if (transition != null) {
      return _ProfileAvatarLoadingShell(transition: transition);
    }
    final textTheme = Theme.of(context).textTheme;
    return CraftskySkeleton(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        children: [
          const Bone(height: 128),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Bone.circle(size: 88),
                    Spacer(),
                    Bone(width: 112, height: 40, uniRadius: 20),
                  ],
                ),
                const SizedBox(height: 12),
                Bone.text(width: 176, style: textTheme.headlineSmall),
                const SizedBox(height: 6),
                Bone.text(width: 128, style: textTheme.bodyMedium),
                const SizedBox(height: 16),
                Bone.multiText(style: textTheme.bodyMedium),
                const SizedBox(height: 16),
                const Row(
                  children: [
                    Bone(width: 84, height: 24, uniRadius: 12),
                    SizedBox(width: 8),
                    Bone(width: 96, height: 24, uniRadius: 12),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Bone(width: 64, height: 20, uniRadius: 10),
                Bone(width: 72, height: 20, uniRadius: 10),
                Bone(width: 68, height: 20, uniRadius: 10),
              ],
            ),
          ),
          const Divider(height: 1),
          const PostCardSkeleton(showMedia: true),
        ],
      ),
    );
  }
}

/// Keeps the hero at the final header position even during a cold fetch.
class _ProfileAvatarLoadingShell extends StatelessWidget {
  const new({required this.transition});

  final ProfileAvatarTransition transition;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    physics: const NeverScrollableScrollPhysics(),
    slivers: [
      ProfileCustomisationTheme(
        customisation: transition.avatar.customisation,
        child: ProfileSliverAppBar(
          handle: transition.handle,
          displayName: transition.displayName,
          crafts: transition.crafts,
          isBusiness: transition.isBusiness,
          avatarUrl: transition.avatar.avatarUrl,
          customisation: transition.avatar.customisation,
        ),
      ),
      const SliverToBoxAdapter(
        child: CraftskySkeleton(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: PostCardSkeleton(showMedia: true),
          ),
        ),
      ),
    ],
  );
}

PreferredSizeWidget? _profileNavigationAppBar(BuildContext context) {
  if (AppShellDrawerScope.maybeOf(context) != null) {
    return AppBar(leading: const AppShellDrawerButton());
  }
  return Navigator.of(context).canPop() ? AppBar() : null;
}

class _ProfileBody extends ConsumerWidget {
  const new({
    required this.profile,
    required this.isOwnProfile,
    required this.viewerAccount,
  });

  final Profile profile;
  final bool isOwnProfile;
  final AccountKey? viewerAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(isGuestBrowsingProvider)
      ? ProfileEntrance(
          key: ValueKey(profile.did),
          child: _ProfileTabbedBody(
            key: ValueKey(profile.did),
            profile: profile,
            actions: VisitorProfileActionSet(
              isFollowing: false,
              isBusy: false,
              onFollowToggle: () => unawaited(showGuestSignIn(context, ref)),
              onShare: () =>
                  shareRecordLink(context, RecordLinks.profile(profile.did)),
              onReport: () =>
                  unawaited(showProfileReportSheet(context, ref, profile.did)),
              onMuteToggle: () => unawaited(showGuestSignIn(context, ref)),
              onBlockToggle: () => unawaited(showGuestSignIn(context, ref)),
              onSendViaChat: () => showGuestSignIn(context, ref),
              messagingAction: ChunkyIconButton(
                tooltip: AppLocalizations.of(context).chatComposeLabel,
                icon: CraftskyIconsBold.comment,
                onPressed: () => unawaited(showGuestSignIn(context, ref)),
              ),
              onCopyLink: () =>
                  copyRecordLink(context, RecordLinks.profile(profile.did)),
            ),
            isOwnProfile: false,
            relationship: const ProfileRelationship(initialized: true),
            viewerAccount: null,
          ),
        )
      : FollowReactionScope(
          identity: profile.did,
          builder: (context) => Consumer(
            builder: (context, ref, _) => _build(context, ref),
          ),
        );

  Widget _build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final activeLease = ref
        .watch(sessionRegistryProvider)
        .value
        ?.activeLease
        ?.session;
    SubscriptionAccess? confirmedAccess;
    if (isOwnProfile && activeLease?.account.did.value == profile.did) {
      final access = ref.watch(subscriptionAccessProvider(activeLease!));
      if (access.isLoading) return const _ProfileShellSkeleton();
      if (access case AsyncData(:final value)) {
        confirmedAccess = value;
      }
    }
    final presented = isOwnProfile
        ? projectOwnerFeatureAccess(profile, confirmedAccess)
        : profile;
    ref.listen(toggleFollowProfileProvider, (previous, next) {
      switch ((previous, next)) {
        case (AsyncLoading(), AsyncError()):
          context.showError(l10n.profileFollowToggleError);
          ref.read(toggleFollowProfileProvider.notifier).reset();
        case _:
          break;
      }
    });

    final serverRelationship = applyBlockRelationshipOverlay(
      ref.read,
      ProfileRelationship.fromProfileFlags(
        muted: profile.muted,
        blocking: profile.blocking,
        blockedBy: profile.blockedBy,
      ),
      profile.did,
    );
    final account = viewerAccount;
    final provider = account == null || isOwnProfile
        ? null
        : profileRelationshipProvider(account, profile.did);
    final cached = provider == null ? null : ref.watch(provider);
    final relationship = applyBlockRelationshipOverlay(
      ref.read,
      cached?.initialized ?? false ? cached! : serverRelationship,
      profile.did,
    );
    final actions = _actionsFor(context, ref, relationship);

    return ProfileEntrance(
      key: ValueKey(profile.did),
      child: relationship.hasBlock
          ? _BlockedProfileView(
              profile: presented,
              actions: actions,
              relationship: relationship,
            )
          : _ProfileTabbedBody(
              key: ValueKey(profile.did),
              profile: presented,
              actions: actions,
              isOwnProfile: isOwnProfile,
              relationship: relationship,
              viewerAccount: viewerAccount,
            ),
    );
  }

  ProfileActionSet _actionsFor(
    BuildContext context,
    WidgetRef ref,
    ProfileRelationship relationship,
  ) {
    if (isOwnProfile) {
      return SelfProfileActionSet(
        onShareCard: () => showProfileShareCard(context, profile),
        onShare: () =>
            shareRecordLink(context, RecordLinks.profile(profile.did)),
        onCopyLink: () =>
            copyRecordLink(context, RecordLinks.profile(profile.did)),
        onSendViaChat: () =>
            showSendViaChat(context, RecordLinks.profile(profile.did)),
        onEdit: () => showEditProfileDialog(context),
        onSettings: () => const SettingsRoute().go(context),
      );
    }

    final toggleState = ref.watch(toggleFollowProfileProvider);
    final blockState = ref.watch(toggleBlockProfileProvider);
    return VisitorProfileActionSet(
      onViewFollowers: relationship.hasBlock
          ? null
          : () => unawaited(
              ProfileFollowersRoute(did: profile.did).push<void>(context),
            ),
      onViewFollowing: relationship.hasBlock
          ? null
          : () => unawaited(
              ProfileFollowingRoute(did: profile.did).push<void>(context),
            ),
      messagingAction: relationship.hasBlock
          ? null
          : ProfileMessageButton(
              recipient: profile.did,
              disabled:
                  toggleState.isLoading ||
                  blockState.isLoading ||
                  relationship.pendingAction != null,
              onOpen: (id) =>
                  ChatConversationRoute(conversationId: id.value).go(context),
              onEnable: () =>
                  unawaited(const ChatInboxRoute().push<void>(context)),
            ),
      onCopyLink: () =>
          copyRecordLink(context, RecordLinks.profile(profile.did)),
      onSendViaChat: () =>
          showSendViaChat(context, RecordLinks.profile(profile.did)),
      isFollowing: profile.viewerIsFollowing,
      isFollowingBusy: toggleState.isLoading,
      isBlockingBusy: blockState.isLoading,
      isBusy:
          toggleState.isLoading ||
          blockState.isLoading ||
          relationship.pendingAction != null,
      isMuted: relationship.muted,
      isBlocking: relationship.blocking,
      canFollow: !relationship.hasBlock,
      canToggleMute: !relationship.hasBlock || relationship.muted,
      onFollowToggle: () {
        unawaited(
          FollowReactionScope.run(context, () async {
            await ref
                .read(toggleFollowProfileProvider.notifier)
                .toggle(
                  cacheKey: profile.did,
                  profile: profile,
                );
            if (!context.mounted) return false;
            final result = ref.read(toggleFollowProfileProvider).asData?.value;
            return !profile.viewerIsFollowing &&
                result?.did == profile.did &&
                result?.viewerIsFollowing == true;
          }),
        );
      },
      onShare: () => shareRecordLink(context, RecordLinks.profile(profile.did)),
      onReport: () => showProfileReportSheet(context, ref, profile.did),
      onMuteToggle: () => unawaited(
        _mutateRelationship(
          context,
          ref,
          relationship,
          relationship.muted
              ? ProfileRelationshipAction.unmute
              : ProfileRelationshipAction.mute,
        ),
      ),
      onBlockToggle: () => unawaited(
        _confirmAndMutateBlock(context, ref, relationship.blocking),
      ),
    );
  }

  Future<void> _confirmAndMutateBlock(
    BuildContext context,
    WidgetRef ref,
    bool isBlocking,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isBlocking
              ? l10n.profileUnblockConfirmTitle
              : l10n.profileBlockConfirmTitle,
        ),
        content: Text(
          isBlocking
              ? l10n.profileUnblockConfirmBody
              : l10n.profileBlockConfirmBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              isBlocking ? l10n.profileUnblockAction : l10n.profileBlockAction,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref
        .read(toggleBlockProfileProvider.notifier)
        .toggle(targetDid: profile.did, isBlocking: isBlocking);
    if (!context.mounted) return;
    final result = ref.read(toggleBlockProfileProvider);
    if (result.hasError || result.value == isBlocking) {
      context.showError(l10n.profileRelationshipError);
      return;
    }
    context.showInfo(
      isBlocking ? l10n.profileUnblockSuccess : l10n.profileBlockSuccess,
    );
  }

  Future<void> _mutateRelationship(
    BuildContext context,
    WidgetRef ref,
    ProfileRelationship baseline,
    ProfileRelationshipAction action,
  ) async {
    final account = viewerAccount;
    if (account == null) return;
    final provider = profileRelationshipProvider(
      account,
      profile.did,
    );
    await ref.read(provider.notifier).mutate(action, baseline: baseline);
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);
    final result = ref.read(provider);
    if (result.lastError != null) {
      context.showError(l10n.profileRelationshipError);
      return;
    }
    context.showInfo(switch (action) {
      ProfileRelationshipAction.mute => l10n.profileMuteSuccess,
      ProfileRelationshipAction.unmute => l10n.profileUnmuteSuccess,
      ProfileRelationshipAction.block ||
      ProfileRelationshipAction.unblock => l10n.profileRelationshipError,
    });
  }
}

class _ProfileTabbedBody extends StatefulWidget {
  const new({
    required this.profile,
    required this.actions,
    required this.isOwnProfile,
    required this.relationship,
    required this.viewerAccount,
    super.key,
  });

  final Profile profile;
  final ProfileActionSet actions;
  final bool isOwnProfile;
  final ProfileRelationship relationship;
  final AccountKey? viewerAccount;

  @override
  State<_ProfileTabbedBody> createState() => _ProfileTabbedBodyState();
}

class _ProfileTabbedBodyState extends State<_ProfileTabbedBody> {
  late ProfileTab _selected;

  @override
  void initState() {
    super.initState();
    _selected = _tabsFor(widget.profile).first;
  }

  @override
  void didUpdateWidget(covariant _ProfileTabbedBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selected = ProfileTabPolicy.selectionAfterChange(
      selected: _selected,
      tabs: _tabsFor(widget.profile),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabsFor(widget.profile);
    final tabNames = tabs.map((tab) => tab.name).join(',');
    return _ProfileTabControllerBody(
      key: ValueKey('${widget.profile.accountType}:$tabNames'),
      profile: widget.profile,
      actions: widget.actions,
      isOwnProfile: widget.isOwnProfile,
      relationship: widget.relationship,
      viewerAccount: widget.viewerAccount,
      tabs: tabs,
      initialSelection: _selected,
      onSelectionChanged: (tab) => _selected = tab,
    );
  }

  List<ProfileTab> _tabsFor(Profile profile) => ProfileTabPolicy.forProfile(
    accountType: profile.accountType,
    isBlocked: false,
    isOwnProfile: widget.isOwnProfile,
    hasProducts: profile.business?.products.isNotEmpty ?? false,
    hasUpcomingEvents: profile.hasUpcomingEvents,
  );
}

class _ProfileTabControllerBody extends StatefulWidget {
  const new({
    required this.profile,
    required this.actions,
    required this.isOwnProfile,
    required this.relationship,
    required this.viewerAccount,
    required this.tabs,
    required this.initialSelection,
    required this.onSelectionChanged,
    super.key,
  });

  final Profile profile;
  final ProfileActionSet actions;
  final bool isOwnProfile;
  final ProfileRelationship relationship;
  final AccountKey? viewerAccount;
  final List<ProfileTab> tabs;
  final ProfileTab initialSelection;
  final ValueChanged<ProfileTab> onSelectionChanged;

  @override
  State<_ProfileTabControllerBody> createState() =>
      _ProfileTabControllerBodyState();
}

class _ProfileTabControllerBodyState extends State<_ProfileTabControllerBody>
    with SingleTickerProviderStateMixin {
  late final TabController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TabController(
      length: widget.tabs.length,
      initialIndex: widget.tabs.indexOf(widget.initialSelection),
      vsync: this,
    )..addListener(_trackSelection);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_trackSelection)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ProfileScrollView(
    profile: widget.profile,
    actions: widget.actions,
    isOwnProfile: widget.isOwnProfile,
    relationship: widget.relationship,
    viewerAccount: widget.viewerAccount,
    tabs: widget.tabs,
    controller: _controller,
  );

  void _trackSelection() {
    widget.onSelectionChanged(widget.tabs[_controller.index]);
  }
}

/// The profile screen's scroll structure. A [NestedScrollView]
/// coordinates the outer collapsing header (illustration / avatar / meta /
/// pinned tab bar) with each tab's own inner [CustomScrollView]. Each
/// tab gets its own [PageStorageKey] so its scroll position is
/// preserved across tab switches — switching tabs no longer jumps to
/// the top, and the outer [ProfileSliverAppBar] keeps whatever
/// collapse state the user established.
class _ProfileScrollView extends ConsumerStatefulWidget {
  const new({
    required this.profile,
    required this.actions,
    required this.isOwnProfile,
    required this.relationship,
    required this.tabs,
    required this.controller,
    required this.viewerAccount,
  });

  final Profile profile;
  final ProfileActionSet actions;
  final bool isOwnProfile;
  final ProfileRelationship relationship;
  final List<ProfileTab> tabs;
  final TabController controller;
  final AccountKey? viewerAccount;

  @override
  ConsumerState<_ProfileScrollView> createState() => _ProfileScrollViewState();
}

class _ProfileScrollViewState extends ConsumerState<_ProfileScrollView> {
  final _nestedScrollKey = GlobalKey<NestedScrollViewState>();
  final _outerController = ScrollController();
  final _innerOffsets = <ProfileTab, double>{};
  bool _pastThreshold = false;

  @override
  void initState() {
    super.initState();
    _outerController.addListener(_updateThreshold);
    widget.controller.addListener(_handleTabChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleTabChanged);
    _outerController.dispose();
    super.dispose();
  }

  void _handleTabChanged() {
    _updateThreshold();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateThreshold();
    });
  }

  void _updateThreshold() {
    final outer = _outerController.hasClients ? _outerController.offset : 0.0;
    final inner = _innerOffsets[widget.tabs[widget.controller.index]] ?? 0.0;
    final pastThreshold = outer + inner >= 200;
    if (mounted && pastThreshold != _pastThreshold) {
      setState(() => _pastThreshold = pastThreshold);
    }
  }

  void _scrollToTop() {
    final inner = _nestedScrollKey.currentState?.innerController;
    final durations = Theme.of(context).extension<DurationTheme>()!;
    for (final controller in [?inner, _outerController]) {
      if (!controller.hasClients) continue;
      if (MediaQuery.disableAnimationsOf(context)) {
        controller.jumpTo(0);
      } else {
        controller.animateTo(
          0,
          duration: durations.medium,
          curve: durations.ease,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final spacing = Theme.of(context).extension<SpacingTheme>()!;
    ref.listen(profileReselectProvider, (_, _) {
      if (widget.isOwnProfile && (ModalRoute.of(context)?.isCurrent ?? true)) {
        _scrollToTop();
      }
    });
    return Stack(
      children: [
        NestedScrollView(
          key: _nestedScrollKey,
          controller: _outerController,
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            ProfileCustomisationTheme(
              customisation: widget.profile.customisation,
              child: ProfileSliverAppBar(
                handle: widget.profile.handle,
                crafts: widget.profile.crafts,
                displayName: widget.profile.displayName,
                pronouns: widget.profile.pronouns,
                avatarUrl: widget.profile.avatar,
                isBusiness: widget.profile.accountType == AccountType.business,
                customisation: widget.profile.customisation,
                actions: widget.actions,
                onAvatarTap: widget.profile.avatar == null
                    ? null
                    : () => _openProfileImage(
                        context,
                        url: widget.profile.avatar!,
                        alt: _profileImageAlt(
                          context,
                          widget.profile,
                          'profile picture',
                        ),
                      ),
              ),
            ),
            SliverToBoxAdapter(
              child: ProfileCustomisationTheme(
                customisation: widget.profile.customisation,
                child: ProfileMetaSection(
                  profile: widget.profile,
                  isOwnProfile: widget.isOwnProfile,
                  actions: widget.actions,
                ),
              ),
            ),
            if (widget.relationship.kind != ProfileRelationshipKind.none)
              SliverToBoxAdapter(
                child: ProfileCustomisationTheme(
                  customisation: widget.profile.customisation,
                  child: ProfileEntranceFade(
                    stage: ProfileEntranceStage.bio,
                    child: _RelationshipAnnotation(
                      relationship: widget.relationship,
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: ProfileEntranceFade(
                stage: ProfileEntranceStage.bio,
                child: CollectionStrip(
                  key: ValueKey(widget.profile.did),
                  did: widget.profile.did,
                  owner: widget.isOwnProfile,
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: ProfileTabBarDelegate(
                tabs: widget.tabs,
                controller: widget.controller,
              ),
            ),
          ],
          body: ProfileEntranceFade(
            stage: ProfileEntranceStage.content,
            child: TabBarView(
              controller: widget.controller,
              children: [
                for (final tab in widget.tabs)
                  NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.metrics.axis == Axis.vertical &&
                          notification.depth == 0) {
                        _innerOffsets[tab] = notification.metrics.pixels;
                        _updateThreshold();
                      }
                      return false;
                    },
                    child: _ProfileTabScrollView(
                      tab: tab,
                      profile: widget.profile,
                      isOwnProfile: widget.isOwnProfile,
                      viewerAccount: widget.viewerAccount,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Positioned(
          left: spacing.sp4,
          bottom: spacing.sp4,
          child: ScrollToTopButton(
            visible: _pastThreshold,
            tooltip: AppLocalizations.of(context).scrollToTopAction,
            onPressed: _scrollToTop,
          ),
        ),
      ],
    );
  }

  void _openProfileImage(
    BuildContext context, {
    required String url,
    required String alt,
  }) {
    unawaited(
      showImageGallery(
        context,
        images: [GalleryImage(alt: alt, thumb: url, fullsize: url)],
      ),
    );
  }

  String _profileImageAlt(
    BuildContext context,
    Profile profile,
    String imageLabel,
  ) {
    final name = ProfileHandle(profile.handle).displayLabel(
      displayName: profile.displayName,
      unavailableLabel: AppLocalizations.of(context).handleUnavailable,
    );
    return '$name $imageLabel';
  }
}

class _BlockedProfileView extends StatelessWidget {
  const new({
    required this.profile,
    required this.actions,
    required this.relationship,
  });

  final Profile profile;
  final ProfileActionSet actions;
  final ProfileRelationship relationship;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      ProfileCustomisationTheme(
        customisation: profile.customisation,
        child: ProfileSliverAppBar(
          handle: profile.handle,
          displayName: profile.displayName,
          avatarUrl: profile.avatar,
          customisation: profile.customisation,
          actions: actions,
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ProfileEntranceFade(
            stage: ProfileEntranceStage.actions,
            child: ProfileActionSection(actions: actions),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: ProfileEntranceFade(
          stage: ProfileEntranceStage.bio,
          child: _RelationshipAnnotation(relationship: relationship),
        ),
      ),
    ],
  );
}

class _RelationshipAnnotation extends StatelessWidget {
  const new({required this.relationship});

  final ProfileRelationship relationship;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final label = switch (relationship.kind) {
      ProfileRelationshipKind.none => '',
      ProfileRelationshipKind.muted => l10n.profileMuteAnnotation,
      ProfileRelationshipKind.blocking => l10n.profileBlockingAnnotation,
      ProfileRelationshipKind.blockedBy => l10n.profileBlockedByAnnotation,
      ProfileRelationshipKind.mutualBlock => l10n.profileMutualBlockAnnotation,
    };
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          label,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }
}

/// Inner scrollable for one tab. Wraps the tab's slivers in a
/// [CustomScrollView] keyed by tab name so [PageStorage] retains the
/// scroll offset when the user swipes back to it.
class _ProfileTabScrollView extends ConsumerWidget {
  const new({
    required this.tab,
    required this.profile,
    required this.isOwnProfile,
    required this.viewerAccount,
  });

  final ProfileTab tab;
  final Profile profile;
  final bool isOwnProfile;
  final AccountKey? viewerAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final onRefresh = switch (tab) {
      ProfileTab.posts => () async {
        final _ = await ref.refresh(
          userPostsProvider(
            profile.did,
            audience: ref.read(browsingContextProvider),
          ).future,
        );
      },
      ProfileTab.projects => () async {
        final _ = await ref.refresh(
          userProjectsProvider(
            profile.did,
            audience: ref.read(browsingContextProvider),
          ).future,
        );
      },
      ProfileTab.comments => () async {
        final _ = await ref.refresh(
          userCommentsProvider(
            profile.did,
            audience: ref.read(browsingContextProvider),
          ).future,
        );
      },
      ProfileTab.reposts => () async {
        final _ = await ref.refresh(
          userRepostsProvider(
            profile.did,
            audience: ref.read(browsingContextProvider),
          ).future,
        );
      },
      ProfileTab.products => () async {
        final _ = await ref.refresh(
          userProfileProvider(
            profile.did,
            audience: ref.read(browsingContextProvider),
          ).future,
        );
      },
      ProfileTab.upcomingEvents when viewerAccount != null =>
        () => ref
            .read(
              profileBusinessEventsProvider(
                ProfileBusinessEventsTarget(
                  account: viewerAccount,
                  owner: AtIdentifier.parse(profile.did.toString()),
                ),
                audience: ref.read(browsingContextProvider),
              ).notifier,
            )
            .refresh(),
      _ => null,
    };
    final scrollView = CustomScrollView(
      key: PageStorageKey<String>(tab.storageKey),
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.only(
            bottom:
                MediaQuery.paddingOf(context).bottom +
                (isOwnProfile &&
                        FormFactor.fromWidth(MediaQuery.sizeOf(context).width)
                            .isSmall
                    ? 88
                    : 0),
          ),
          sliver: _sliverForTab(context, tab, profile, l10n),
        ),
      ],
    );
    return onRefresh == null
        ? scrollView
        : YarnRefreshScrollView(
            showSuccess: tab != ProfileTab.upcomingEvents,
            onRefresh: onRefresh,
            scrollViewKey: scrollView.key,
            slivers: scrollView.slivers,
          );
  }

  Widget _sliverForTab(
    BuildContext context,
    ProfileTab tab,
    Profile profile,
    AppLocalizations l10n,
  ) {
    return switch (tab) {
      ProfileTab.posts => ProfilePostsTab(
        did: profile.did,
        isOwnProfile: isOwnProfile,
      ),
      ProfileTab.comments => ProfileCommentsTab(
        did: profile.did,
        isOwnProfile: isOwnProfile,
      ),
      ProfileTab.projects => ProfileProjectsTab(
        did: profile.did,
        isOwnProfile: isOwnProfile,
      ),
      ProfileTab.reposts => ProfileRepostsTab(did: profile.did),
      ProfileTab.products => ProfileProductsTab(
        products: profile.business?.products ?? const [],
        isOwnProfile: isOwnProfile,
        onManage: isOwnProfile
            ? () => const BusinessProductsRoute().go(context)
            : null,
      ),
      ProfileTab.upcomingEvents => ProfileEventsTab(
        target: ProfileBusinessEventsTarget(
          account: viewerAccount,
          owner: AtIdentifier.parse(profile.did.toString()),
        ),
        isOwnProfile: isOwnProfile,
        onOpen: (did, rkey) => BusinessEventRoute(
          did: did.toString(),
          rkey: rkey.toString(),
        ).push<void>(context),
        onManage: isOwnProfile
            ? () => const BusinessEventsRoute().go(context)
            : null,
      ),
      ProfileTab.about => ProfileAboutTab(profile: profile),
    };
  }
}
