import 'dart:async';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/auth/providers/unsaved_work_guard_provider.dart';
import 'package:craftsky_app/business/models/business_drafts.dart';
import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/business/widgets/business_profile_fields.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/data/crafts_catalog.dart';
import 'package:craftsky_app/profile/data/profile_field_constraints.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_feature_access.dart';
import 'package:craftsky_app/profile/models/profile_image_failure.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/profile/models/profile_save_result.dart';
import 'package:craftsky_app/profile/providers/profile_image_picker_provider.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/providers/save_profile_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/profile/widgets/edit_profile_banner_avatar.dart';
import 'package:craftsky_app/profile/widgets/edit_profile_crafts_picker.dart';
import 'package:craftsky_app/profile/widgets/profile_links_editor.dart';
import 'package:craftsky_app/profile/widgets/profile_page_error.dart';
import 'package:craftsky_app/router/responsive_modal_navigation.dart';
import 'package:craftsky_app/settings/settings_links.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/image/basic_image_editor.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/media/image_pick_error_reporting.dart';
import 'package:craftsky_app/shared/media/image_source_menu.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:craftsky_app/shared/text/record_text_limits.dart';
import 'package:craftsky_app/shared/widgets/form_action_layout.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Field names used by the [FormBuilder] state. Centralised so the
/// build site, the validators, and the save-time reads can't drift
/// from one another.
const _fieldDisplayName = 'displayName';
const _fieldPronouns = 'pronouns';
const _fieldBio = 'bio';
const _fieldCrafts = 'crafts';

/// Opens the profile-edit screen as a full-screen Material dialog.
///
/// Uses a full-screen modal route for two reasons:
/// 1. The AppBar's auto-injected leading becomes a `CloseButton` (X)
///    instead of a back arrow — the "close button for free" that
///    matches Material's intent for temporary task screens.
/// 2. The transition slides up from the bottom rather than the
///    platform's default page-push, signalling "this is a modal task,
///    not a navigation step".
///
/// Profile editing isn't a core navigation surface, so it doesn't
/// live as a named route — callers reach it through this helper.
/// Discard semantics still flow through [PopScope] inside the dialog,
/// so the close button and system-back with unsaved changes prompt a
/// confirm dialog before the pop completes.
Future<void> showEditProfileDialog(
  BuildContext context, {
  ExternalLinkLauncher linkLauncher = launchExternalLink,
  ExternalLinkConfirmer confirmOpenLink = showOpenLinkDialog,
  bool businessDetails = false,
}) {
  return responsiveModalNavigator(context).push<void>(
    FullscreenModalRoute<void>(
      builder: (_) => EditProfileDialog(
        linkLauncher: linkLauncher,
        confirmOpenLink: confirmOpenLink,
        businessDetails: businessDetails,
      ),
    ),
  );
}

/// Full-screen profile-edit screen. Pushed as a `fullscreenDialog`
/// `MaterialPageRoute` (see [showEditProfileDialog]); not a named
/// route. Resolves the signed-in user's handle, loads their profile,
/// and hands a snapshot to [_EditProfileForm] which owns the form
/// state.
///
/// Loading and error states render a minimal Scaffold + AppBar so the
/// route's auto-injected `CloseButton` (the "free" close affordance
/// from `fullscreenDialog: true`) is reachable even before the profile
/// resolves.
class EditProfileDialog extends ConsumerStatefulWidget {
  const new({
    this.linkLauncher = launchExternalLink,
    this.confirmOpenLink = showOpenLinkDialog,
    this.businessDetails = false,
    super.key,
  });

  final bool businessDetails;
  final ExternalLinkLauncher linkLauncher;
  final ExternalLinkConfirmer confirmOpenLink;

  @override
  ConsumerState<EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends ConsumerState<EditProfileDialog> {
  final _businessReadScope = Object();
  Profile? _snapshot;
  Profile? _businessFormSnapshot;
  AccountSessionLease? _businessFormLease;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authSessionProvider);
    final myDid = switch (auth) {
      AsyncData(value: SignedIn(:final did)) => did,
      _ => null,
    };

    if (myDid == null) return const _EditProfileLoadingScaffold();

    final audience = ref.watch(browsingContextProvider);
    if (audience is! MemberBrowsingContext ||
        audience.lease.session.account.did != myDid) {
      _snapshot = null;
      return const _EditProfileLoadingScaffold();
    }
    final profileProvider = userProfileProvider(
      myDid,
      audience: audience,
      readScope: widget.businessDetails ? _businessReadScope : null,
    );
    final profileAsync = ref.watch(profileProvider);
    if (_snapshot?.did != myDid) _snapshot = null;
    final lease = ref
        .watch(sessionRegistryProvider)
        .value
        ?.activeLease
        ?.session;
    if (_businessFormLease != lease) {
      _businessFormLease = lease;
      _businessFormSnapshot = null;
      if (widget.businessDetails) _snapshot = null;
    }
    final formKey = ValueKey((myDid, widget.businessDetails ? audience : null));
    SubscriptionAccess? confirmedAccess;
    var businessAccessConfirmed = false;
    VoidCallback? retryBusinessAccess;
    if (lease?.account.did == myDid) {
      final access = ref.watch(subscriptionAccessProvider(lease!));
      if (access.isLoading && _snapshot == null) {
        return const _EditProfileLoadingScaffold();
      }
      if (access case AsyncData(:final value)) {
        confirmedAccess = value;
        businessAccessConfirmed =
            !access.isLoading &&
            !access.hasError &&
            value.did == myDid &&
            value.allowsBusiness;
      }
      if (!access.isLoading) {
        retryBusinessAccess = () =>
            ref.invalidate(subscriptionAccessProvider(lease));
      }
    }
    Profile present(Profile profile) {
      final projected = projectOwnerFeatureAccess(profile, confirmedAccess);
      if (!widget.businessDetails) return projected;
      if (businessAccessConfirmed) _businessFormSnapshot = projected;
      // Keep a previously authorized form mounted while access is uncertain
      // or revoked, so refreshing cannot erase unsaved fields. Saving and
      // editing remain disabled until Business access is confirmed again.
      return _businessFormSnapshot ?? projected;
    }

    _snapshot = profileAsync.value ?? _snapshot;
    if (widget.businessDetails &&
        !businessAccessConfirmed &&
        _businessFormSnapshot == null) {
      final l10n = AppLocalizations.of(context);
      return Scaffold(
        appBar: AppBar(title: Text(l10n.editProfileBusinessHeading)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.plusFeatureAccessUnavailable(
                    l10n.editProfileBusinessHeading,
                  ),
                ),
                TextButton(
                  onPressed: retryBusinessAccess,
                  child: Text(l10n.subscriptionsRefresh),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (_snapshot case final value?) {
      return _EditProfileForm(
        key: formKey,
        businessDetails: widget.businessDetails,
        profile: present(value),
        businessAccessConfirmed: businessAccessConfirmed,
        retryBusinessAccess: retryBusinessAccess,
        linkLauncher: widget.linkLauncher,
        confirmOpenLink: widget.confirmOpenLink,
      );
    }
    return switch (profileAsync) {
      AsyncValue(:final value?) => _EditProfileForm(
        key: formKey,
        businessDetails: widget.businessDetails,
        profile: present(value),
        businessAccessConfirmed: businessAccessConfirmed,
        retryBusinessAccess: retryBusinessAccess,
        linkLauncher: widget.linkLauncher,
        confirmOpenLink: widget.confirmOpenLink,
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: ProfilePageError(
          error: error,
          onRetry: () => ref.invalidate(profileProvider),
        ),
      ),
      _ => const _EditProfileLoadingScaffold(),
    };
  }
}

class _EditProfileLoadingScaffold extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: const Center(child: StitchProgressIndicator()),
    );
  }
}

/// Stateful body of the edit sheet. Wires a [FormBuilder] over the
/// three editable fields (display name, bio, crafts) so validation,
/// dirty tracking, and read-time access all flow through a single
/// [GlobalKey<FormBuilderState>].
class _EditProfileForm extends ConsumerStatefulWidget {
  const new({
    required this.profile,
    required this.businessDetails,
    required this.businessAccessConfirmed,
    required this.retryBusinessAccess,
    required this.linkLauncher,
    required this.confirmOpenLink,
    super.key,
  });

  /// Snapshot of the signed-in user's profile at the time the sheet
  /// opened. Treated as the "original" against which the form's diff
  /// is computed — we don't re-seed the form if the underlying provider
  /// changes mid-edit, since that would clobber the user's typing.
  final Profile profile;
  final bool businessDetails;
  final bool businessAccessConfirmed;
  final VoidCallback? retryBusinessAccess;
  final ExternalLinkLauncher linkLauncher;
  final ExternalLinkConfirmer confirmOpenLink;

  @override
  ConsumerState<_EditProfileForm> createState() => _EditProfileFormState();
}

class _EditProfileFormState extends ConsumerState<_EditProfileForm> {
  final _formKey = GlobalKey<FormBuilderState>();

  /// Text controllers are kept in state because [BrandTextField] needs
  /// one to seed its initial display text — `TextField` doesn't expose
  /// an `initialValue` parameter. The form value is kept in sync via
  /// each field's `onChanged: field.didChange`.
  late final TextEditingController _displayNameController;
  late final TextEditingController _pronounsController;
  late final TextEditingController _bioController;

  /// Focus nodes are owned at the page level and handed to **both** the
  /// [FormBuilderField] and the [BrandTextField] for each text input.
  /// Sharing the node is critical: `FormBuilderFieldState.validate`
  /// auto-grabs focus when a field becomes invalid unless one of the
  /// form's registered fields already has focus, and it checks each
  /// field's own `effectiveFocusNode` for that. If we let the form
  /// allocate its own node and BrandTextField create its own internally,
  /// they're disjoint, and every keystroke that fails validation steals
  /// focus mid-typing.
  late final FocusNode _displayNameFocusNode;
  late final FocusNode _pronounsFocusNode;
  late final FocusNode _bioFocusNode;

  /// Initial set of selected crafts — captured once at mount and used
  /// by [_hasChanges] to decide whether the form is dirty. The current
  /// selection lives in the form's value under [_fieldCrafts].
  late final Set<Craft> _initialSelectedCrafts;

  /// Existing craft IDs that are not currently selectable. These include
  /// legacy enum values and unknown values from newer clients.
  late bool _sync;
  (String, String)? _independentText;
  late Profile _ordinaryBaseline;
  late List<ProfileLink> _links;
  late BusinessDeclarationDraft _businessBaseline;

  _ProfileImageDraft _avatarDraft = const _ProfileImageDraft();
  bool _refreshingBusiness = false;
  AccountSessionLease? _unsavedOwner;
  UnsavedWorkRegistration? _unsavedRegistration;
  late final UnsavedWorkGuard _unsavedGuard;

  @override
  void initState() {
    super.initState();
    _unsavedGuard = ref.read(unsavedWorkGuardProvider);
    _ordinaryBaseline = widget.profile;
    _sync = widget.profile.mirrorsBluesky;
    _links = List.of(widget.profile.editingLinks);
    _businessBaseline = BusinessDeclarationDraft.fromProfile(
      widget.profile.business,
    );
    _displayNameController = TextEditingController(
      text: widget.profile.displayName,
    );
    _pronounsController = TextEditingController(text: widget.profile.pronouns);
    _bioController = TextEditingController(text: widget.profile.description);
    _displayNameFocusNode = FocusNode(debugLabel: _fieldDisplayName);
    _pronounsFocusNode = FocusNode(debugLabel: _fieldPronouns);
    _bioFocusNode = FocusNode(debugLabel: _fieldBio);

    _initialSelectedCrafts = Set.unmodifiable([
      for (final id in selectableCraftIdsFrom(widget.profile.crafts))
        Craft.fromId(id)!,
    ]);
  }

  @override
  void dispose() {
    _unsavedGuard.unregister(_unsavedRegistration);
    _displayNameController.dispose();
    _pronounsController.dispose();
    _bioController.dispose();
    _displayNameFocusNode.dispose();
    _pronounsFocusNode.dispose();
    _bioFocusNode.dispose();
    super.dispose();
  }

  /// Currently-typed values, as the [FormBuilder] sees them. Returns an
  /// empty map before the form has built so callers can fall back to
  /// "no changes" without null-checking.
  Map<String, dynamic> get _formValues =>
      _formKey.currentState?.instantValue ?? const {};

  bool get _hasOrdinaryChanges {
    if (widget.businessDetails) return false;
    final values = _formValues;
    if (values.isEmpty) return false;

    if (_sync != _ordinaryBaseline.mirrorsBluesky) return true;
    final initialDisplayName = _ordinaryBaseline.displayName ?? '';
    final initialPronouns = _ordinaryBaseline.pronouns ?? '';
    final initialBio = _ordinaryBaseline.description ?? '';
    if ((values[_fieldDisplayName] as String? ?? '') != initialDisplayName) {
      return true;
    }
    if ((values[_fieldPronouns] as String? ?? '') != initialPronouns) {
      return true;
    }
    if ((values[_fieldBio] as String? ?? '') != initialBio) return true;

    final initialIds = selectableCraftIdsFrom(_ordinaryBaseline.crafts);
    final currentIds = (values[_fieldCrafts] as Set<Craft>? ?? const <Craft>{})
        .map((c) => c.id)
        .toList();
    if (!listEquals(currentIds, initialIds)) return true;
    if (!listEquals(_links, _ordinaryBaseline.editingLinks)) return true;
    if (_avatarDraft.changed) return true;
    return false;
  }

  bool get _hasBusinessChanges {
    if (!widget.businessDetails ||
        widget.profile.accountType != AccountType.business ||
        !_formValues.containsKey(BusinessProfileFieldNames.types)) {
      return false;
    }
    return _currentBusinessDraft != _businessBaseline;
  }

  bool get _hasChanges => _hasOrdinaryChanges || _hasBusinessChanges;

  BusinessDeclarationDraft get _currentBusinessDraft =>
      BusinessProfileFields.draftFrom(_formValues, _businessBaseline);

  bool get _imageUploadInFlight => _avatarDraft.isUploading;

  /// Validates the form and dispatches the save. Sends the **full**
  /// current form state, not a diff — atproto profile records are
  /// atomic, so any field absent from the PUT gets cleared on the PDS.
  /// See `ProfileApiClient.updateMyProfile` for the rationale.
  Future<void> _save() async {
    if (_imageUploadInFlight ||
        (widget.businessDetails && !widget.businessAccessConfirmed)) {
      return;
    }
    final form = _formKey.currentState;
    if (form == null) return;
    if (!form.saveAndValidate()) return;
    if (!_hasChanges) return;

    final values = form.value;
    final selectedCrafts =
        (values[_fieldCrafts] as Set<Craft>?) ?? const <Craft>{};
    final ordinaryChanged = _hasOrdinaryChanges;
    final businessChanged = _hasBusinessChanges;
    final businessDraft = _currentBusinessDraft;

    final craftsPayload = storedCraftSelection(
      _ordinaryBaseline.crafts,
      selectedCrafts.map((craft) => craft.id).toList(),
    );
    final description = (values[_fieldBio] as String? ?? '').trim();
    final pronounsValue = (values[_fieldPronouns] as String? ?? '').trim();

    unawaited(
      ref
          .read(saveProfileProvider.notifier)
          .save(
            currentProfile: _ordinaryBaseline,
            ordinaryChanged: ordinaryChanged,
            businessChanged: businessChanged,
            businessDraft: businessDraft,
            displayName: (values[_fieldDisplayName] as String? ?? '').trim(),
            pronouns: pronounsValue.isEmpty ? null : pronounsValue,
            description: description,
            crafts: craftsPayload,
            syncBluesky: _sync,
            blueskyCid: _ordinaryBaseline.blueskyCid,
            links: _sync ? null : _links,
            avatar: _sync ? null : _avatarDraft.uploaded?.blob,
          ),
    );
  }

  void _changeSync(bool enabled) {
    final source = widget.profile.blueskyPreview ?? widget.profile;
    if (enabled) {
      _independentText = (_displayNameController.text, _bioController.text);
      _displayNameController.text = source.displayName ?? '';
      _bioController.text = source.description ?? '';
    } else if (_independentText case final draft?) {
      _displayNameController.text = draft.$1;
      _bioController.text = draft.$2;
    }
    setState(() => _sync = enabled);
  }

  Future<void> _pickProfileImage(ImageSource source) async {
    if (_imageUploadInFlight) return;
    final l10n = AppLocalizations.of(context);
    final reporter = ref.read(errorReporterProvider);
    final initiatingAccountDid = _ordinaryBaseline.did.value;
    final ownership = ref.read(sessionRegistryProvider).value?.activeLease;
    final operation = ActiveAccountOperation.fromWidget(ref, ownership);
    final previousDraft = _avatarDraft;
    final pendingDraft = _ProfileImageDraft(
      previewBytes: previousDraft.previewBytes,
      isUploading: true,
    );
    setState(() => _avatarDraft = pendingDraft);
    try {
      final result = await ref
          .read(profileImagePickerProvider)
          .pickAndUpload(
            source: source,
            isCurrent: () => mounted && operation.isCurrent,
            editImage: (request) =>
                showBasicImageEditor(context, request, ownership: ownership),
            // Keep the accepted avatar until this upload succeeds.
            onPreviewReady: (_) {},
          );
      if (!mounted || !operation.isCurrent) return;
      if (result == null) {
        setState(() => _avatarDraft = previousDraft);
        return;
      }
      setState(
        () => _avatarDraft = _ProfileImageDraft.uploaded(
          result.previewBytes,
          result.uploaded,
        ),
      );
    } on Object catch (error, stack) {
      unawaited(
        reportImagePickFailure(
          reporter: reporter,
          error: error,
          stackTrace: stack,
          operation: ImagePickOperation.editor,
          accountDid: initiatingAccountDid,
        ),
      );
      if (!mounted || !operation.isCurrent) return;
      setState(() => _avatarDraft = previousDraft);
      context.showError(switch (error) {
        ProfileImagePickException(reason: ProfileImageFailure.tooManyPixels) =>
          l10n.profilePhotoTooManyPixels,
        ProfileImagePickException(reason: ProfileImageFailure.fileTooLarge) =>
          l10n.profilePhotoFileTooLarge,
        _ => l10n.editProfilePhotoUploadError,
      });
    } finally {
      // A superseded operation must release its own busy UI even when the
      // form survives an account activation change. Never replace a newer
      // accepted selection or touch a disposed form.
      if (mounted && identical(_avatarDraft, pendingDraft)) {
        setState(() => _avatarDraft = previousDraft);
      }
    }
  }

  Future<void> _chooseProfileImageSource() => showImageSourceMenu(
    context,
    keyPrefix: 'profile-avatar',
    onChoosePhotos: () => _pickProfileImage(ImageSource.gallery),
    onTakePhoto: () => _pickProfileImage(ImageSource.camera),
  );

  Future<bool> _confirmDiscard() async {
    final l10n = AppLocalizations.of(context);
    return await showCraftskyConfirmDialog(
      context,
      title: l10n.editProfileDiscardTitle,
      message: l10n.editProfileDiscardMessage,
      confirmLabel: l10n.editProfileDiscardConfirm,
      cancelLabel: l10n.editProfileDiscardCancel,
    );
  }

  @override
  Widget build(BuildContext context) {
    _ensureUnsavedWorkRegistration();
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final l10n = AppLocalizations.of(context);
    final saveState = ref.watch(saveProfileProvider);
    final isSaving = saveState is AsyncLoading || _refreshingBusiness;

    // Reconcile each independently versioned record before deciding whether
    // the dialog can close. A successful half becomes the new baseline even
    // when the other half failed.
    ref.listen<AsyncValue<CombinedProfileSaveResult?>>(saveProfileProvider, (
      prev,
      next,
    ) {
      switch ((prev, next)) {
        case (AsyncLoading(), AsyncData(value: final result?))
            when result.isFullSuccess:
          _applySaveResult(result);
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
        case (AsyncLoading(), AsyncData(value: final result?))
            when result.failedPortions.isNotEmpty:
          _applySaveResult(result);
          if (result.business.failureKind == ProfileSaveFailureKind.conflict) {
            unawaited(_refreshBusinessAfterConflict(result, l10n));
          } else {
            context.showError(_saveFailureMessage(result, l10n));
          }
        case (AsyncLoading(), AsyncError()):
          context.showError(l10n.editProfileSaveError);
        case _:
          break;
      }
    });

    final canSave =
        _hasChanges &&
        !isSaving &&
        !_imageUploadInFlight &&
        (!widget.businessDetails || widget.businessAccessConfirmed);

    return PopScope<Object?>(
      canPop: !_hasChanges || isSaving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (!discard) return;
        if (!context.mounted) return;
        Navigator.of(context).pop();
      },
      child: Scaffold(
        backgroundColor: swatches.paper,
        // Inside a `fullscreenDialog: true` route, the AppBar's
        // automatically-implied leading resolves to a `CloseButton`
        // (X) instead of a back arrow — that's the "close button for
        // free" Material gives us for temporary task screens.
        appBar: AppBar(
          title: Text(
            widget.businessDetails
                ? l10n.editProfileBusinessHeading
                : l10n.editProfileTitle,
          ),
        ),
        body: FormActionLayout(
          keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
          label: l10n.editProfileSave,
          actionKey: const Key('profile-save'),
          onPressed: canSave ? () => unawaited(_save()) : null,
          actionChild: isSaving
              ? const StitchProgressIndicator(size: 18)
              : null,
          contentBuilder: (_, clearance) => FormBuilder(
            key: _formKey,
            // Re-render on any field change so the save button picks up
            // the dirty/valid state without us hand-rolling listeners
            // per controller.
            onChanged: () {
              if (mounted) setState(() {});
            },
            // Validate as the user types so length errors surface
            // beneath the field they refer to, not only on save.
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.businessDetails && !widget.businessAccessConfirmed)
                    MaterialBanner(
                      content: Text(
                        l10n.plusFeatureAccessUnavailable(
                          l10n.editProfileBusinessHeading,
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: widget.retryBusinessAccess,
                          child: Text(l10n.subscriptionsRefresh),
                        ),
                      ],
                    ),
                  if (!widget.businessDetails)
                    EditProfileBannerAvatar(
                      profile: _sync
                          ? widget.profile.blueskyPreview ?? widget.profile
                          : widget.profile,
                      avatarPreviewBytes: _sync
                          ? null
                          : _avatarDraft.previewBytes,
                      avatarUploading: _avatarDraft.isUploading,
                      onPickAvatar: _sync || isSaving
                          ? null
                          : () => unawaited(_chooseProfileImageSource()),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      spacing.sp4,
                      spacing.sp4,
                      spacing.sp4,
                      spacing.sp6 + clearance,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!widget.businessDetails) ...[
                          if (widget.profile.blueskyCid != null ||
                              widget.profile.mirrorsBluesky)
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Keep in sync with Bluesky'),
                              subtitle: Text(
                                _sync
                                    ? 'Your name, bio, images and links '
                                          'come from Bluesky. Turn this off '
                                          'to edit them here.'
                                    : 'Turning this on replaces your '
                                          'CraftSky details when you save.',
                              ),
                              value: _sync,
                              onChanged: isSaving || _imageUploadInFlight
                                  ? null
                                  : _changeSync,
                            ),
                          FormBuilderField<String>(
                            name: _fieldDisplayName,
                            // Shared node — see _displayNameFocusNode docstring
                            // for why this matters.
                            focusNode: _displayNameFocusNode,
                            initialValue: widget.profile.displayName ?? '',
                            validator: (value) =>
                                RecordTextLimits.displayName.accepts(
                                  value ?? '',
                                )
                                ? null
                                : l10n.editProfileDisplayNameTooLong,
                            builder: (field) => BrandTextField(
                              label: l10n.editProfileDisplayNameLabel,
                              controller: _displayNameController,
                              maxLength: RecordTextLimits.displayName.graphemes,
                              maxBytes: RecordTextLimits.displayName.bytes,
                              focusNode: _displayNameFocusNode,
                              hintText: l10n.editProfileDisplayNameHint,
                              textInputAction: TextInputAction.next,
                              textCapitalization: TextCapitalization.words,
                              enabled: !_sync && !isSaving,
                              onChanged: field.didChange,
                              errorText: field.errorText,
                            ),
                          ),
                          SizedBox(height: spacing.sp5),
                          FormBuilderField<String>(
                            name: _fieldPronouns,
                            focusNode: _pronounsFocusNode,
                            initialValue: widget.profile.pronouns ?? '',
                            validator: (value) =>
                                !RecordTextLimits.pronouns.accepts(value ?? '')
                                ? l10n.editProfilePronounsTooLong
                                : null,
                            builder: (field) => BrandTextField(
                              label: l10n.editProfilePronounsLabel,
                              controller: _pronounsController,
                              focusNode: _pronounsFocusNode,
                              hintText: l10n.editProfilePronounsHint,
                              maxLength: profilePronounsMaxLength,
                              maxBytes: RecordTextLimits.pronouns.bytes,
                              textInputAction: TextInputAction.next,
                              enabled: !isSaving,
                              onChanged: field.didChange,
                              errorText: field.errorText,
                            ),
                          ),
                          SizedBox(height: spacing.sp5),
                          FormBuilderField<String>(
                            name: _fieldBio,
                            focusNode: _bioFocusNode,
                            initialValue: widget.profile.description ?? '',
                            validator: (value) =>
                                RecordTextLimits.bio.accepts(value ?? '')
                                ? null
                                : l10n.editProfileBioTooLong,
                            builder: (field) => BrandTextField(
                              label: l10n.editProfileBioLabel,
                              controller: _bioController,
                              maxLength: RecordTextLimits.bio.graphemes,
                              maxBytes: RecordTextLimits.bio.bytes,
                              focusNode: _bioFocusNode,
                              hintText: l10n.editProfileBioHint,
                              minLines: 3,
                              maxLines: 6,
                              keyboardType: TextInputType.multiline,
                              textInputAction: TextInputAction.newline,
                              textCapitalization: TextCapitalization.sentences,
                              enabled: !_sync && !isSaving,
                              onChanged: field.didChange,
                              errorText: field.errorText,
                            ),
                          ),
                          SizedBox(height: spacing.sp5),
                          ProfileLinksEditor(
                            links: _sync
                                ? (widget.profile.blueskyPreview ??
                                          widget.profile)
                                      .editingLinks
                                : _links,
                            enabled: !_sync && !isSaving,
                            onChanged: (links) =>
                                setState(() => _links = links),
                          ),
                          SizedBox(height: spacing.sp5),
                          Text(
                            l10n.editProfileCraftsLabel,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: spacing.sp1),
                          Text(
                            l10n.editProfileCraftsHelper,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          SizedBox(height: spacing.sp3),
                          FormBuilderField<Set<Craft>>(
                            name: _fieldCrafts,
                            initialValue: _initialSelectedCrafts.toSet(),
                            builder: (field) {
                              final selected = field.value ?? const <Craft>{};
                              return EditProfileCraftsPicker(
                                selected: selected,
                                enabled: !isSaving,
                                onReorder: (crafts) =>
                                    field.didChange(crafts.toSet()),
                                onToggle: isSaving
                                    ? (_) {}
                                    : (craft) {
                                        final next = selected.toSet();
                                        if (next.contains(craft)) {
                                          next.remove(craft);
                                        } else {
                                          next.add(craft);
                                        }
                                        field.didChange(next);
                                      },
                                onRequestMore: isSaving
                                    ? null
                                    : () => unawaited(_openSupport()),
                              );
                            },
                          ),
                        ],
                        if (widget.businessDetails &&
                            widget.profile.accountType == AccountType.business)
                          BusinessProfileFields(
                            initial: _businessBaseline,
                            enabled:
                                !isSaving && widget.businessAccessConfirmed,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSupport() async {
    final opened = await tryLaunchSettingsLink(
      settingsSupportUri,
      widget.linkLauncher,
    );
    if (!mounted || opened) return;
    context.showError(AppLocalizations.of(context).navigationLinkOpenError);
  }

  void _ensureUnsavedWorkRegistration() {
    final owner = ref.read(sessionRegistryProvider).value?.activeLease?.session;
    if (owner == null || owner == _unsavedOwner) return;
    _unsavedOwner = owner;
    _unsavedRegistration = _unsavedGuard.replace(
      _unsavedRegistration,
      owner: owner,
      isDirty: () => mounted && _hasChanges,
      confirmAndClose: () async {
        if (!mounted) return true;
        final discard = await _confirmDiscard();
        if (!discard || !mounted) return false;
        Navigator.of(context).pop();
        await Future<void>.delayed(Duration.zero);
        return true;
      },
    );
  }

  void _applySaveResult(CombinedProfileSaveResult result) {
    if (result.ordinary.value case final Profile saved?) {
      _ordinaryBaseline = saved;
      _links = List.of(saved.editingLinks);
      _avatarDraft = const _ProfileImageDraft();
    }
    if (result.business.value case final BusinessProfile saved?) {
      _businessBaseline = BusinessDeclarationDraft.fromProfile(saved);
      _ordinaryBaseline = _ordinaryBaseline.copyWith(business: saved);
    }
    if (mounted) setState(() {});
  }

  Future<void> _refreshBusinessAfterConflict(
    CombinedProfileSaveResult result,
    AppLocalizations l10n,
  ) async {
    final ownership = ref.read(sessionRegistryProvider).value?.activeLease;
    final operation = ActiveAccountOperation.fromWidget(ref, ownership);
    final before = BusinessProfileFields.valuesFrom(_businessBaseline);
    final edited = BusinessProfileFields.valuesFrom(_currentBusinessDraft);
    setState(() => _refreshingBusiness = true);
    var refreshed = false;
    try {
      final profile = await ref.read(profileRepositoryProvider).fetchMe();
      if (!mounted ||
          !operation.isCurrent ||
          profile.did != _ordinaryBaseline.did) {
        return;
      }
      final baseline = BusinessDeclarationDraft.fromProfile(profile.business);
      // A projection may still lag the PDS. Never claim recovery until its
      // version differs from the one rejected by the save.
      if (baseline.expectedCid != _businessBaseline.expectedCid) {
        final latest = BusinessProfileFields.valuesFrom(baseline);
        final patch = <String, dynamic>{};
        for (final field in latest.keys) {
          final old = before[field];
          final local = edited[field];
          final unchanged = old is List && local is List
              ? listEquals(old, local)
              : old == local;
          patch[field] = unchanged ? latest[field] : local;
        }
        _businessBaseline = baseline;
        _ordinaryBaseline = _ordinaryBaseline.copyWith(
          business: profile.business,
        );
        _formKey.currentState?.patchValue(patch);
        refreshed = true;
      }
    } on Object {
      // Keep the draft and its original version when refresh is unavailable.
    } finally {
      if (mounted) setState(() => _refreshingBusiness = false);
    }
    if (!mounted || !operation.isCurrent) {
      return;
    }
    context.showError(
      refreshed && result.failedPortions.length == 1
          ? l10n.editProfileBusinessRefreshedError
          : _saveFailureMessage(result, l10n),
    );
  }

  String _saveFailureMessage(
    CombinedProfileSaveResult result,
    AppLocalizations l10n,
  ) {
    if (result.business.error case final ApiBadRequest error
        when result.failedPortions.length == 1 &&
            error.details.fields.keys.any(
              (field) => field == 'products' || field.startsWith('products['),
            )) {
      return l10n.editProfileBusinessProductsInvalidError;
    }
    if (result.business.error case final ApiBadRequest error
        when result.failedPortions.length == 1) {
      final labels = {
        'businessTypes': l10n.editProfileBusinessTypesLabel,
        'offerings': l10n.editProfileBusinessOfferingsLabel,
        'tagline': l10n.editProfileBusinessTaglineLabel,
        'hoursNote': l10n.editProfileBusinessHoursLabel,
        'serviceArea': l10n.editProfileBusinessServiceAreaLabel,
        'location.country': l10n.editProfileBusinessCountryLabel,
        'location.locality': l10n.editProfileBusinessLocalityLabel,
        'primaryAction.type': l10n.editProfileBusinessActionLabel,
        'primaryAction.destination':
            l10n.editProfileBusinessActionDestinationLabel,
      };
      for (final entry in error.details.fields.entries) {
        final label = labels[entry.key];
        if (label != null) return '$label: ${entry.value}';
      }
    }
    if (result.failedPortions.length == 2) {
      return l10n.editProfileBothSaveError;
    }
    if (result.failedPortions.contains(ProfileSavePortion.business)) {
      return result.business.failureKind == ProfileSaveFailureKind.conflict
          ? l10n.editProfileBusinessConflictError
          : l10n.editProfileBusinessSaveError;
    }
    return l10n.editProfileSaveError;
  }
}

class _ProfileImageDraft {
  const new({
    this.previewBytes,
    this.uploaded,
    this.isUploading = false,
  });

  factory uploaded(Uint8List previewBytes, UploadedImageBlob uploaded) {
    return _ProfileImageDraft(previewBytes: previewBytes, uploaded: uploaded);
  }

  final Uint8List? previewBytes;
  final UploadedImageBlob? uploaded;
  final bool isUploading;

  bool get changed => previewBytes != null || uploaded != null;
}
