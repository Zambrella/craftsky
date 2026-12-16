import 'dart:async';

import 'package:craftsky_app/auth/models/account_switcher_state.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/account_activation_coordinator.dart';
import 'package:craftsky_app/auth/providers/account_boundary_provider.dart';
import 'package:craftsky_app/auth/providers/active_account_identity_provider.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/auth/providers/unsaved_work_guard_provider.dart';
import 'package:craftsky_app/auth/widgets/account_avatar.dart';
import 'package:craftsky_app/auth/widgets/account_switcher_launcher.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/feedback_page.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_handle.dart';
import 'package:craftsky_app/profile/widgets/compact_profile_identity.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/settings/models/settings_identity.dart';
import 'package:craftsky_app/settings/models/settings_row.dart';
import 'package:craftsky_app/settings/settings_links.dart';
import 'package:craftsky_app/settings/widgets/settings_row_tile.dart';
import 'package:craftsky_app/settings/widgets/sign_out_tile.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_feature_lock.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/plus_tier_icon.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:craftsky_app/theme/theme_notifier.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SettingsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final registry = ref.watch(sessionRegistryProvider).value;
    final activeLease = registry?.activeLease?.session;
    final activeSession = activeLease == null
        ? null
        : registry?.sessions[activeLease.account.did];
    final loadedIdentity = ref.watch(activeAccountIdentityProvider).value;
    final auth = ref.watch(authSessionProvider).value;
    final themeMode = ref.watch(themeModeProvider);
    final subscriptionAccess = activeLease == null
        ? null
        : ref.watch(subscriptionAccessProvider(activeLease));
    final hasPaidAccess = switch (subscriptionAccess) {
      AsyncData(:final value)
          when !subscriptionAccess.isLoading &&
              !subscriptionAccess.hasError &&
              value.did == activeLease?.account.did =>
        value.allowsPlus,
      _ => false,
    };

    SettingsIdentity? identity;
    if (activeLease != null && activeSession != null) {
      identity = projectSettingsIdentity(
        lease: activeLease,
        session: activeSession,
        unavailableHandleLabel: l10n.handleUnavailable,
        loaded: loadedIdentity,
      );
    } else if (auth is SignedIn) {
      final profile = loadedIdentity?.profile;
      final displayName = profile?.displayName?.trim();
      final handleLabel = ProfileHandle(
        profile?.handle ?? auth.handle,
      ).currentLabel(unavailableLabel: l10n.handleUnavailable);
      identity = SettingsIdentity(
        primaryLabel: displayName == null || displayName.isEmpty
            ? handleLabel
            : displayName,
        secondaryLabel: displayName == null || displayName.isEmpty
            ? null
            : handleLabel,
        handleLabel: handleLabel,
        crafts: profile?.crafts ?? const [],
        avatarUrl: profile?.avatar,
        avatarSeed: auth.did.value,
        customisation: profile?.customisation ?? ProfileCustomisation.defaults,
      );
    }

    final switcherState = registry == null
        ? null
        : AccountSwitcherState.fromRegistry(registry);
    return Scaffold(
      appBar: AppBar(
        leading: AppShellDrawerScope.maybeOf(context) == null
            ? null
            : const AppShellDrawerButton(),
        title: Text(l10n.settingsTitle),
      ),
      body: ListView(
        children: [
          if (identity != null) _SettingsIdentityHeader(identity: identity),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.switchAccount,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsSwitchAccount,
            leading: CraftskyIconsBold.switchAccount,
            onTap: switcherState == null
                ? null
                : () => unawaited(_openSwitcher(context, ref, switcherState)),
          ),
          if (subscriptionsEnabled)
            _SubscriptionCallout(hasPaidAccess: hasPaidAccess),
          _SectionLabel(l10n.settingsSectionPreferences),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.appearance,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.appearanceTitle,
            leading: CraftskyIcons.appearance,
            subtitle: switch (themeMode) {
              ThemeMode.system => l10n.appearanceUseDeviceSetting,
              ThemeMode.light => l10n.appearanceLight,
              ThemeMode.dark => l10n.appearanceDark,
            },
            onTap: () => const AppearanceRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.customisation,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.profileCustomisationTitle,
            leading: CraftskyIcons.palette,
            onTap: () => const ProfileCustomisationRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.languages,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsLanguages,
            leading: CraftskyIcons.language,
            onTap: () => const LanguagesRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.manageFeeds,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.homeManageFeedsTitle,
            leading: CraftskyIcons.adjustments,
            onTap: () =>
                unawaited(const ManageFeedsRoute().push<void>(context)),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.notifications,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsNotifications,
            leading: CraftskyIcons.notifications,
            onTap: () => unawaited(
              const NotificationSettingsRoute().push<void>(context),
            ),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.messaging,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.chatSettingsTitle,
            leading: CraftskyIcons.comment,
            onTap: () =>
                unawaited(const ChatSettingsRoute().push<void>(context)),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.privacy,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.privacyTitle,
            leading: CraftskyIcons.privacySettings,
            onTap: () => const PrivacyRoute().go(context),
          ),
          _SectionLabel(l10n.settingsSectionConnections),
          PlusFeatureLock(
            feature: l10n.settingsGrowth,
            access: subscriptionAccess,
            showPlusBadge: false,
            onUnlocked: () => const FollowerGrowthRoute().go(context),
            onRetry: activeLease == null
                ? null
                : () => ref.invalidate(subscriptionAccessProvider(activeLease)),
            child: SettingsRowTile(
              descriptor: const SettingsRowDescriptor(
                id: SettingsRowId.growth,
                kind: SettingsRowKind.disclosure,
              ),
              label: l10n.settingsGrowth,
              leading: CraftskyIcons.trending,
              locked: !subscriptionsEnabled || !hasPaidAccess,
              onTap: () => const FollowerGrowthRoute().go(context),
            ),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.followers,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsFollowers,
            leading: CraftskyIcons.people,
            onTap: () => const FollowersRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.following,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsFollowing,
            leading: CraftskyIcons.follow,
            onTap: () => const FollowingRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.mutedAccounts,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsMutedAccounts,
            leading: CraftskyIcons.muted,
            onTap: () => const MutedAccountsRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.blockedAccounts,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsBlockedAccounts,
            leading: CraftskyIconsBold.block,
            onTap: () => const BlockedAccountsRoute().go(context),
          ),
          _SectionLabel(l10n.settingsSectionDiscovery),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.findPeopleFromInstagram,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.instagramMigrationTitle,
            leading: CraftskyIcons.camera,
            onTap: () => const InstagramMigrationRoute().go(context),
            subtitle: l10n.instagramMigrationSettingsSubtitle,
          ),
          if (subscriptionsEnabled)
            if (subscriptionAccess
                case AsyncData(
                  :final value,
                )
                when !subscriptionAccess.isLoading &&
                    !subscriptionAccess.hasError &&
                    value.did == activeLease?.account.did &&
                    value.allowsBusiness) ...[
              _SectionLabel(l10n.settingsSectionBusiness),
              SettingsRowTile(
                descriptor: const SettingsRowDescriptor(
                  id: SettingsRowId.businessDetails,
                  kind: SettingsRowKind.disclosure,
                ),
                label: l10n.editProfileBusinessHeading,
                leading: CraftskyIcons.businessIdentity,
                onTap: () => const BusinessDetailsRoute().go(context),
              ),
              SettingsRowTile(
                descriptor: const SettingsRowDescriptor(
                  id: SettingsRowId.businessEvents,
                  kind: SettingsRowKind.disclosure,
                ),
                label: l10n.settingsBusinessEvents,
                leading: CraftskyIcons.events,
                onTap: () => const BusinessEventsRoute().go(context),
              ),
              SettingsRowTile(
                descriptor: const SettingsRowDescriptor(
                  id: SettingsRowId.businessProducts,
                  kind: SettingsRowKind.disclosure,
                ),
                label: l10n.settingsBusinessProducts,
                leading: CraftskyIcons.storefront,
                onTap: () => const BusinessProductsRoute().go(context),
              ),
            ],
          _SectionLabel(l10n.settingsSectionGeneral),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.helpCentre,
              kind: SettingsRowKind.externalLink,
            ),
            label: l10n.settingsHelpCentre,
            leading: CraftskyIcons.help,
            onTap: () => unawaited(_openLink(context, settingsHelpCentreUri)),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.safety,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.safetyTitle,
            leading: CraftskyIcons.info,
            onTap: () => const SafetyRoute().push<void>(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.accountStanding,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.accountStandingTitle,
            leading: CraftskyIcons.privacy,
            onTap: () => const AccountStandingRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.account,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsAccount,
            leading: CraftskyIcons.accountSettings,
            onTap: () => const AccountRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.about,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.settingsAbout,
            leading: CraftskyIcons.info,
            onTap: () => const AboutRoute().go(context),
          ),
          SettingsRowTile(
            descriptor: const SettingsRowDescriptor(
              id: SettingsRowId.feedback,
              kind: SettingsRowKind.disclosure,
            ),
            label: l10n.navigationFeedback,
            leading: CraftskyIcons.comment,
            onTap: () => unawaited(
              openFeedback(context, (uri) => _openLink(context, uri)),
            ),
          ),
          const Divider(),
          const SignOutTile(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _openLink(BuildContext context, Uri uri) async {
    final opened = await tryLaunchSettingsLink(uri, launchExternalLink);
    if (!opened && context.mounted) {
      context.showError(AppLocalizations.of(context).navigationLinkOpenError);
    }
  }

  Future<void> _openSwitcher(
    BuildContext context,
    WidgetRef ref,
    AccountSwitcherState state,
  ) async {
    final activation = AccountActivationCoordinator(
      readRegistry: () => ref.read(sessionRegistryProvider).requireValue,
      commitActivation: ref.read(sessionRegistryProvider.notifier).activate,
      invalidateAccountState: ref.read(accountStateInvalidatorProvider),
      resetToHome: () async => const FeedRoute().go(context),
      confirmLeave: ref.read(unsavedWorkGuardProvider).confirmLeave,
    );
    await showAccountSwitcherSheet(
      context: context,
      fallbackState: state,
      onSelect: activation.activate,
      onAddAccount: () {
        Navigator.pop(context);
        unawaited(const AddAccountRoute().push<void>(context));
      },
    );
  }
}

class _SubscriptionCallout extends StatelessWidget {
  const new({required this.hasPaidAccess});

  final bool hasPaidAccess;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = hasPaidAccess
        ? l10n.settingsSubscriptionCalloutActiveTitle
        : l10n.settingsSubscriptionCalloutTitle;
    final description = hasPaidAccess
        ? l10n.settingsSubscriptionCalloutActiveDescription
        : l10n.settingsSubscriptionCalloutDescription;
    final tierNames = RegExp(
      [
        l10n.subscriptionsTierPlus,
        l10n.subscriptionsTierBusiness,
      ].map(RegExp.escape).join('|'),
    );
    final descriptionSpans = <InlineSpan>[];
    var offset = 0;
    for (final match in tierNames.allMatches(description)) {
      descriptionSpans
        ..add(TextSpan(text: description.substring(offset, match.start)))
        ..add(
          TextSpan(
            text: match.group(0),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      offset = match.end;
    }
    descriptionSpans.add(TextSpan(text: description.substring(offset)));
    final action = hasPaidAccess
        ? l10n.settingsSubscriptionCalloutView
        : l10n.settingsSubscriptionCalloutExplore;
    final radius = theme.extension<RadiusTheme>()?.r3 ?? const RadiusTheme().r3;
    final shadow =
        theme.extension<BrandShadowTheme>()?.dropSm ??
        const BrandShadowTheme().dropSm;
    return Semantics(
      button: true,
      label: '$title. $description. $action',
      excludeSemantics: true,
      child: Container(
        key: const Key('settings-subscription-callout'),
        margin: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
        decoration: BoxDecoration(
          color: Color.alphaBlend(
            colors.primary.withValues(alpha: 0.1),
            colors.surface,
          ),
          border: Border.all(color: colors.onSurface, width: 1.5),
          borderRadius: BorderRadius.circular(radius),
          boxShadow: shadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => const SubscriptionsRoute().go(context),
            excludeFromSemantics: true,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      PlusTierIcon(
                        color: colors.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(title, style: theme.textTheme.titleMedium),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text.rich(
                    TextSpan(children: descriptionSpans),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsIdentityHeader extends StatelessWidget {
  const new({required this.identity});

  final SettingsIdentity identity;

  @override
  Widget build(BuildContext context) => ListTile(
    horizontalTitleGap: 12,
    minLeadingWidth: 0,
    contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 8),
    leading: AccountAvatar(
      avatarUrl: identity.avatarUrl,
      seed: identity.avatarSeed,
      customisation: identity.customisation,
    ),
    title: CompactProfileIdentity(
      handle: identity.handleLabel.startsWith('@')
          ? identity.handleLabel.substring(1)
          : identity.handleLabel,
      displayName: identity.secondaryLabel == null
          ? null
          : identity.primaryLabel,
      crafts: identity.crafts,
      isBusiness: identity.isBusiness,
      customisation: identity.customisation,
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const new(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 20, 16, 4),
    child: Text(
      label,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}
