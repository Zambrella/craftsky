import 'package:craftsky_app/profile/data/crafts_catalog.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_image_failure.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:flutter/foundation.dart';

enum OnboardingStep { profile, crafts, guidelines }

extension OnboardingStepProgress on OnboardingStep {
  int get number => index + 1;
  double get progress => number / OnboardingStep.values.length;
}

final class OnboardingIdentityDraft {
  const new({
    required this.displayName,
    required this.pronouns,
    required this.bio,
    this.links = const [],
  });

  final String displayName;
  final String pronouns;
  final String bio;
  final List<ProfileLink> links;

  OnboardingIdentityDraft copyWith({
    String? displayName,
    String? pronouns,
    String? bio,
    List<ProfileLink>? links,
  }) => OnboardingIdentityDraft(
    displayName: displayName ?? this.displayName,
    pronouns: pronouns ?? this.pronouns,
    bio: bio ?? this.bio,
    links: links == null ? this.links : List.unmodifiable(links),
  );
}

final class OnboardingFlowState {
  new({
    required this.step,
    required this.baseline,
    required this.identity,
    required Set<String> selectedCraftIds,
    required List<String> unknownCraftIds,
    this.choiceMade = false,
    this.sync = false,
    this.scratch = false,
    this.saving = false,
    this.uploadingAvatar = false,
    this.avatarUploadFailed = false,
    this.avatarFailure = ProfileImageFailure.unknown,
    this.saveError,
    this.avatarPreview,
    this.avatarBlob,
    this.meetsMinimumAge = false,
  }) : selectedCraftIds = Set.unmodifiable(selectedCraftIds),
       unknownCraftIds = List.unmodifiable(unknownCraftIds);

  factory fromProfile(Profile profile) {
    return OnboardingFlowState(
      step: OnboardingStep.profile,
      baseline: profile,
      sync: profile.mirrorsBluesky,
      choiceMade: profile.syncBluesky != null,
      identity: OnboardingIdentityDraft(
        displayName: profile.displayName ?? '',
        pronouns: profile.pronouns ?? '',
        bio: profile.description ?? '',
        links: List.unmodifiable(profile.editingLinks),
      ),
      selectedCraftIds: selectableCraftIdsFrom(profile.crafts).toSet(),
      unknownCraftIds: profile.crafts
          .where((id) => !isCanonicalSelectableCraft(id))
          .toList(),
    );
  }

  final OnboardingStep step;
  final Profile baseline;
  final OnboardingIdentityDraft identity;
  final Set<String> selectedCraftIds;
  final List<String> unknownCraftIds;
  final bool choiceMade;
  final bool sync;
  final bool scratch;
  bool get needsChoice => !choiceMade && baseline.blueskyCid != null;
  final bool saving;
  final bool uploadingAvatar;
  final bool avatarUploadFailed;
  final ProfileImageFailure avatarFailure;
  final Object? saveError;
  final Uint8List? avatarPreview;
  final UploadedBlob? avatarBlob;
  final bool meetsMinimumAge;

  bool get linksDirty => !listEquals(identity.links, baseline.editingLinks);

  bool get identityDirty =>
      choiceMade && sync != baseline.syncBluesky ||
      identity.displayName != (baseline.displayName ?? '') ||
      identity.pronouns != (baseline.pronouns ?? '') ||
      identity.bio != (baseline.description ?? '') ||
      linksDirty ||
      avatarBlob != null;

  bool get craftsDirty => !listEquals(
    selectableCraftIdsFrom(baseline.crafts),
    selectedCraftIds.toList(),
  );

  OnboardingFlowState copyWith({
    OnboardingStep? step,
    Profile? baseline,
    OnboardingIdentityDraft? identity,
    Set<String>? selectedCraftIds,
    List<String>? unknownCraftIds,
    bool? choiceMade,
    bool? sync,
    bool? scratch,
    bool? saving,
    bool? uploadingAvatar,
    bool? avatarUploadFailed,
    ProfileImageFailure? avatarFailure,
    Object? saveError,
    Uint8List? avatarPreview,
    UploadedBlob? avatarBlob,
    bool? meetsMinimumAge,
  }) => OnboardingFlowState(
    step: step ?? this.step,
    baseline: baseline ?? this.baseline,
    identity: identity ?? this.identity,
    selectedCraftIds: selectedCraftIds ?? this.selectedCraftIds,
    unknownCraftIds: unknownCraftIds ?? this.unknownCraftIds,
    sync: sync ?? this.sync,
    scratch: scratch ?? this.scratch,
    choiceMade: choiceMade ?? this.choiceMade,
    saving: saving ?? this.saving,
    uploadingAvatar: uploadingAvatar ?? this.uploadingAvatar,
    avatarUploadFailed: avatarUploadFailed ?? this.avatarUploadFailed,
    avatarFailure: avatarFailure ?? this.avatarFailure,
    saveError: saveError,
    avatarPreview: avatarPreview ?? this.avatarPreview,
    avatarBlob: avatarBlob ?? this.avatarBlob,
    meetsMinimumAge: meetsMinimumAge ?? this.meetsMinimumAge,
  );
}
