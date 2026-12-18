import 'dart:async';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/keys.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/onboarding/models/onboarding_action_state.dart';
import 'package:craftsky_app/onboarding/models/onboarding_flow_state.dart';
import 'package:craftsky_app/onboarding/providers/onboarding_flow_provider.dart';
import 'package:craftsky_app/onboarding/widgets/onboarding_bottom_action.dart';
import 'package:craftsky_app/onboarding/widgets/onboarding_crafts_step.dart';
import 'package:craftsky_app/onboarding/widgets/onboarding_guidelines_step.dart';
import 'package:craftsky_app/onboarding/widgets/onboarding_profile_step.dart';
import 'package:craftsky_app/onboarding/widgets/onboarding_progress.dart';
import 'package:craftsky_app/settings/settings_links.dart';
import 'package:craftsky_app/shared/image/basic_image_editor.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/media/image_source_menu.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/observability/error_reporting_consent_tile.dart';
import 'package:craftsky_app/shared/text/record_text_limits.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

class OnboardingPage extends ConsumerWidget {
  const new({this.linkLauncher = launchExternalLink, super.key});

  final ExternalLinkLauncher linkLauncher;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final lease = ref.watch(activeAccountInitializationProvider).value?.lease;
    if (lease == null) {
      return const Scaffold(body: Center(child: StitchProgressIndicator()));
    }
    final provider = onboardingFlowProvider(lease);
    final flow = ref.watch(provider);
    final prefillAppBar = AppBar(title: Text(l10n.onboardingTitle));
    return switch (flow) {
      AsyncData(:final value) => _OnboardingFlowScaffold(
        lease: lease,
        state: value,
        linkLauncher: linkLauncher,
      ),
      AsyncError() => Scaffold(
        appBar: prefillAppBar,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.onboardingLoadError),
              TextButton(
                onPressed: () => ref.invalidate(onboardingFlowProvider(lease)),
                child: Text(l10n.onboardingRetry),
              ),
            ],
          ),
        ),
      ),
      _ => Scaffold(
        appBar: prefillAppBar,
        body: const Center(child: StitchProgressIndicator()),
      ),
    };
  }
}

class _OnboardingFlowScaffold extends ConsumerWidget {
  const new({
    required this.lease,
    required this.state,
    required this.linkLauncher,
  });

  final ActiveAccountLease lease;
  final OnboardingFlowState state;
  final ExternalLinkLauncher linkLauncher;

  Future<void> _openTrustedLink(BuildContext context, Uri uri) async {
    final opened = await tryLaunchSettingsLink(uri, linkLauncher);
    if (!context.mounted || opened) return;
    context.showError(AppLocalizations.of(context).navigationLinkOpenError);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = onboardingFlowProvider(lease);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final notifier = ref.read(provider.notifier);
    final dirty = switch (state.step) {
      OnboardingStep.profile => state.identityDirty,
      OnboardingStep.crafts => state.craftsDirty,
      OnboardingStep.guidelines => false,
    };
    final valid =
        RecordTextLimits.displayName.accepts(state.identity.displayName) &&
        RecordTextLimits.pronouns.accepts(state.identity.pronouns) &&
        RecordTextLimits.bio.accepts(state.identity.bio) &&
        !state.uploadingAvatar &&
        !state.avatarUploadFailed;
    if (state.needsChoice) {
      return Scaffold(
        appBar: AppBar(title: const Text('Set up your profile')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Use your Bluesky profile?',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 20),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          key: keys.onboarding.importBluesky,
                          child: _ProfileSourceCard(
                            icon: SvgPicture.asset(
                              'assets/atmosphere/bluesky.svg',
                              width: 36,
                              height: 36,
                              colorFilter: ColorFilter.mode(
                                Theme.of(context).colorScheme.primary,
                                BlendMode.srcIn,
                              ),
                              excludeFromSemantics: true,
                            ),
                            label: 'Import from Bluesky',
                            onTap: () => notifier.chooseSource(true),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _ProfileSourceCard(
                            icon: const Icon(CraftskyIcons.drafts, size: 36),
                            label: 'Start from scratch',
                            onTap: () => notifier.chooseSource(false),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'You can choose whether to keep imported details '
                    'in sync with Bluesky.',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final stepValid =
        valid &&
        (state.step != OnboardingStep.guidelines || state.meetsMinimumAge);
    final action = deriveOnboardingActionState(
      step: state.step,
      dirty: dirty,
      valid: stepValid,
      saving: state.saving,
    );

    void previous() {
      if (action.canGoBack) notifier.previous();
    }

    Future<void> chooseAvatarSource() => showImageSourceMenu(
      context,
      keyPrefix: 'onboarding-avatar',
      onChoosePhotos: () => notifier.pickAvatar(
        ImageSource.gallery,
        editImage: (request) =>
            showBasicImageEditor(context, request, ownership: lease),
      ),
      onTakePhoto: () => notifier.pickAvatar(
        ImageSource.camera,
        editImage: (request) =>
            showBasicImageEditor(context, request, ownership: lease),
      ),
    );

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) previous();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: state.step == OnboardingStep.profile
              ? null
              : IconButton(
                  onPressed: action.canGoBack ? previous : null,
                  icon: const Icon(CraftskyIconsBold.back),
                ),
          title: Text(l10n.onboardingTitle),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              key: const Key('onboarding-flow-content'),
              constraints: BoxConstraints(
                maxWidth: FormFactor.tablet.breakpoint,
              ),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                      child: OnboardingProgress(step: state.step),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        key: ValueKey(state.step),
                        padding: EdgeInsets.fromLTRB(
                          24,
                          24,
                          24,
                          24 + MediaQuery.viewInsetsOf(context).bottom,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 720),
                            child: switch (state.step) {
                              OnboardingStep.profile => OnboardingProfileStep(
                                state: state,
                                onSyncChanged: notifier.setSync,
                                onDisplayNameChanged: (value) =>
                                    notifier.updateIdentity(displayName: value),
                                onPronounsChanged: (value) =>
                                    notifier.updateIdentity(pronouns: value),
                                onBioChanged: (value) =>
                                    notifier.updateIdentity(bio: value),
                                onLinksChanged: (links) =>
                                    notifier.updateIdentity(links: links),
                                onPickAvatar: () =>
                                    unawaited(chooseAvatarSource()),
                              ),
                              OnboardingStep.crafts => OnboardingCraftsStep(
                                state: state,
                                onToggle: (craft) =>
                                    notifier.toggleCraft(craft.id),
                                onReorder: (crafts) => notifier.reorderCrafts(
                                  crafts.map((craft) => craft.id).toList(),
                                ),
                                onRequestMore: () => unawaited(
                                  _openTrustedLink(context, settingsSupportUri),
                                ),
                              ),
                              OnboardingStep.guidelines =>
                                OnboardingGuidelinesStep(
                                  errorReportingConsent:
                                      const ErrorReportingConsentTile(
                                        onboarding: true,
                                      ),
                                  meetsMinimumAge: state.meetsMinimumAge,
                                  onMeetsMinimumAgeChanged:
                                      notifier.setMeetsMinimumAge,
                                  onViewFullGuidelines: () => unawaited(
                                    _openTrustedLink(
                                      context,
                                      communityGuidelinesUri,
                                    ),
                                  ),
                                ),
                            },
                          ),
                        ),
                      ),
                    ),
                    if (state.saveError != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          l10n.onboardingSaveError,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    OnboardingBottomAction(
                      state: action,
                      keyboardVisible: keyboardVisible,
                      onPressed: () {
                        switch (action.kind) {
                          case OnboardingActionKind.next:
                            notifier.next();
                          case OnboardingActionKind.saveAndNext:
                            unawaited(notifier.saveAndNext());
                          case OnboardingActionKind.finish:
                            unawaited(notifier.complete());
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileSourceCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final highlight = Theme.of(context).extension<BrandSwatchTheme>()!.butter;
    return CraftskyCard(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          hoverColor: highlight,
          focusColor: highlight,
          highlightColor: highlight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon,
                const SizedBox(height: 12),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
