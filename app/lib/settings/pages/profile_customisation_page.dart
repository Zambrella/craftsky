import 'dart:async';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/auth/providers/unsaved_work_guard_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/data/crafts_catalog.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/providers/profile_customisation_provider.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/profile/widgets/profile_customisation_theme.dart';
import 'package:craftsky_app/profile/widgets/profile_header_background.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_feature_lock.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/plus_tier_icon.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProfileCustomisationPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final editor = ref.watch(profileCustomisationEditorProvider);
    ref.listen(profileCustomisationEditorProvider, (previous, next) {
      if (previous?.isLoading != true || previous?.value == null) return;
      if (next.hasError) {
        context.showError(l10n.profileCustomisationSaveError);
      } else if (next.hasValue && !next.isLoading) {
        context.showInfo(l10n.profileCustomisationSaved);
      }
    });

    final value = editor.value;
    if (value == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.profileCustomisationTitle)),
        body: editor.hasError
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.profileCustomisationLoadError),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          ref.invalidate(profileCustomisationEditorProvider),
                      child: Text(l10n.profileCustomisationRetry),
                    ),
                  ],
                ),
              )
            : const Center(child: StitchProgressIndicator()),
      );
    }

    return _LoadedCustomisationPage(value: value, isSaving: editor.isLoading);
  }
}

class _LoadedCustomisationPage extends ConsumerStatefulWidget {
  const new({required this.value, required this.isSaving});

  final ProfileCustomisationEditorState value;
  final bool isSaving;

  @override
  ConsumerState<_LoadedCustomisationPage> createState() =>
      _LoadedCustomisationPageState();
}

class _LoadedCustomisationPageState
    extends ConsumerState<_LoadedCustomisationPage> {
  AccountSessionLease? _unsavedOwner;
  UnsavedWorkRegistration? _unsavedRegistration;
  late final UnsavedWorkGuard _unsavedGuard;

  @override
  void initState() {
    super.initState();
    _unsavedGuard = ref.read(unsavedWorkGuardProvider);
  }

  @override
  void dispose() {
    _unsavedGuard.unregister(_unsavedRegistration);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ensureUnsavedWorkRegistration();
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(profileCustomisationEditorProvider.notifier);
    final draft = widget.value.draft;
    final lease = ref.watch(
      sessionRegistryProvider.select(
        (state) => state.value?.activeLease?.session,
      ),
    );
    final access = subscriptionsEnabled && lease != null
        ? ref.watch(subscriptionAccessProvider(lease))
        : null;
    final confirmedAccess = switch (access) {
      AsyncData(:final value, isLoading: false, hasError: false)
          when value.did == widget.value.profileDid =>
        value,
      _ => null,
    };
    final canSave = confirmedAccess?.allowsPlus == true;
    final saveLabel = l10n.profileCustomisationSave;
    final saveText = Text(
      saveLabel,
      semanticsLabel: canSave
          ? null
          : subscriptionsEnabled
          ? l10n.plusFeatureRequired(saveLabel)
          : l10n.plusFeatureComingSoon(saveLabel),
    );

    void saveOrShowPlus() {
      if (canSave) {
        unawaited(notifier.save());
        return;
      }
      unawaited(
        showPlusFeaturePrompt(
          context,
          l10n.profileCustomisationTitle,
          free: confirmedAccess != null,
          onRetry: lease == null
              ? null
              : () => ref.invalidate(subscriptionAccessProvider(lease)),
        ),
      );
    }

    return PopScope<Object?>(
      canPop: !widget.value.isDirty || widget.isSaving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _confirmDiscardAndClose();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.profileCustomisationTitle)),
        body: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Semantics(
                  label: l10n.profileCustomisationPreview,
                  container: true,
                  child: ProfileCustomisationTheme(
                    customisation: draft,
                    child: SizedBox(
                      height: 160,
                      child: Stack(
                        fit: StackFit.expand,
                        alignment: Alignment.center,
                        children: [
                          ProfileHeaderBackground(customisation: draft),
                          Center(
                            child: ProfileAvatar(
                              seed: widget.value.previewSeed,
                              avatarUrl: widget.value.previewAvatarUrl,
                              size: ProfileAvatarSize.large,
                              customisation: draft,
                              showShadow: false,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
                  children: [
                    _ChoiceGroup(
                      label: l10n.profileCustomisationColour,
                      values: profileColourCatalogue,
                      selected: draft.colour,
                      labels: _colourLabels(l10n),
                      selectedColourBundles: profileColourBundles,
                      orderStart: 10,
                      onSelected: notifier.selectColour,
                    ),
                    const SizedBox(height: 20),
                    _ChoiceGroup(
                      label: l10n.profileCustomisationBackground,
                      values: profileBackgroundCatalogue,
                      selected: draft.background,
                      labels: _backgroundLabels(l10n),
                      orderStart: 30,
                      onSelected: notifier.selectBackground,
                    ),
                    const SizedBox(height: 28),
                    FocusTraversalOrder(
                      order: const NumericFocusOrder(80),
                      child: ChunkyButton(
                        onPressed: widget.value.isDirty && !widget.isSaving
                            ? saveOrShowPlus
                            : null,
                        child: widget.isSaving
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : canSave
                            ? saveText
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const PlusTierIcon(size: 18),
                                  const SizedBox(width: 8),
                                  saveText,
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _ensureUnsavedWorkRegistration() {
    final owner = ref.read(sessionRegistryProvider).value?.activeLease?.session;
    if (owner == null || owner == _unsavedOwner) return;
    _unsavedOwner = owner;
    _unsavedRegistration = _unsavedGuard.replace(
      _unsavedRegistration,
      owner: owner,
      isDirty: () => mounted && widget.value.isDirty,
      confirmAndClose: _confirmDiscardAndClose,
    );
  }

  Future<bool> _confirmDiscardAndClose() async {
    if (!mounted) return true;
    final l10n = AppLocalizations.of(context);
    final discard = await showCraftskyConfirmDialog(
      context,
      title: l10n.profileCustomisationDiscardTitle,
      message: l10n.profileCustomisationDiscardMessage,
      confirmLabel: l10n.editProfileDiscardConfirm,
      cancelLabel: l10n.editProfileDiscardCancel,
    );
    if (!discard || !mounted) return false;
    ref.read(profileCustomisationEditorProvider.notifier).discard();
    Navigator.of(context).pop();
    await Future<void>.delayed(Duration.zero);
    return true;
  }
}

class _ChoiceGroup extends StatelessWidget {
  const new({
    required this.label,
    required this.values,
    required this.selected,
    required this.onSelected,
    required this.orderStart,
    this.labels = const {},
    this.selectedColourBundles,
  });

  final String label;
  final List<String> values;
  final String selected;
  final ValueChanged<String> onSelected;
  final double orderStart;
  final Map<String, String> labels;
  final Map<String, ProfileColourBundle>? selectedColourBundles;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    container: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (index, value) in values.indexed)
              FocusTraversalOrder(
                order: NumericFocusOrder(orderStart + index),
                child: ChoiceChip(
                  label: Text(labels[value] ?? value),
                  selected: selected == value,
                  color: _colour(context, value),
                  onSelected: (_) => onSelected(value),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  WidgetStateProperty<Color?>? _colour(BuildContext context, String value) {
    final bundle = selectedColourBundles?[value];
    if (bundle == null) return null;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final base = profileColour(dark ? bundle.darkAccent : bundle.base);
    final hover = profileColour(dark ? bundle.darkHover : bundle.hover);
    final pressed = profileColour(dark ? bundle.darkPressed : bundle.pressed);
    return WidgetStateProperty.resolveWith((states) {
      if (!states.contains(WidgetState.selected)) {
        return theme.chipTheme.color?.resolve(states);
      }
      if (states.contains(WidgetState.disabled)) {
        return base.withValues(alpha: 0.38);
      }
      if (states.contains(WidgetState.pressed)) return pressed;
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return hover;
      }
      return base;
    });
  }
}

Map<String, String> _colourLabels(AppLocalizations l10n) => {
  'cobalt': l10n.profileCustomisationColourCobalt,
  'orchid': l10n.profileCustomisationColourOrchid,
  'rose': l10n.profileCustomisationColourRose,
  'amber': l10n.profileCustomisationColourAmber,
  'lime': l10n.profileCustomisationColourGreen,
  'ink': l10n.profileCustomisationColourInk,
  'terracotta': l10n.profileCustomisationColourTerracotta,
  'denim': l10n.profileCustomisationColourDenim,
  'forest': l10n.profileCustomisationColourForest,
  'plum': l10n.profileCustomisationColourPlum,
  'seafoam': l10n.profileCustomisationColourSeafoam,
  'dusty-pink': l10n.profileCustomisationColourDustyPink,
  'chocolate': l10n.profileCustomisationColourChocolate,
};

Map<String, String> _backgroundLabels(AppLocalizations l10n) => {
  'none': l10n.profileCustomisationNone,
  'animated-flow': l10n.profileCustomisationBackgroundFlow,
  'animated-waves': l10n.profileCustomisationBackgroundWaves,
  'animated-weave': l10n.profileCustomisationBackgroundWeave,
  'animated-grain': l10n.profileCustomisationBackgroundGrain,
  'animated-marble': l10n.profileCustomisationBackgroundMarble,
  'animated-textile': l10n.profileCustomisationBackgroundTextile,
  'animated-ribbons': l10n.profileCustomisationBackgroundRibbons,
  'animated-silk': l10n.profileCustomisationBackgroundSilk,
  'animated-bloom': l10n.profileCustomisationBackgroundBloom,
  'animated-sunbeams': l10n.profileCustomisationBackgroundSunbeams,
  'animated-lagoon': l10n.profileCustomisationBackgroundLagoon,
  'animated-nebula': l10n.profileCustomisationBackgroundNebula,
  'animated-prism': l10n.profileCustomisationBackgroundPrism,
  for (final entry in profileCraftBackgrounds.entries)
    if (Craft.fromId(entry.value) case final craft?)
      entry.key: craftLabel(craft, l10n),
};
