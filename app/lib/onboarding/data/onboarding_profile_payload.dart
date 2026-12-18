import 'package:craftsky_app/onboarding/models/onboarding_flow_state.dart';
import 'package:craftsky_app/profile/data/crafts_catalog.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';

final class OnboardingProfilePayload {
  const new({
    required this.displayName,
    required this.pronouns,
    required this.description,
    required this.crafts,
    this.craftsOnly = false,
    this.sync = false,
    this.blueskyCid,
    this.links,
    this.removedLinks,
    this.avatar,
    this.clearAvatar = false,
    this.clearBanner = false,
  });

  factory fromState(
    OnboardingFlowState state, {
    UploadedBlob? avatar,
  }) {
    final savesIdentity = state.step == OnboardingStep.profile;
    final savesLinks =
        savesIdentity && !state.sync && (state.linksDirty || state.choiceMade);
    return OnboardingProfilePayload(
      craftsOnly: !savesIdentity,
      sync: state.sync,
      blueskyCid: state.scratch ? null : state.baseline.blueskyCid,
      clearAvatar: savesIdentity && state.scratch && avatar == null,
      clearBanner: savesIdentity && state.scratch,
      displayName: savesIdentity
          ? state.identity.displayName.trim()
          : (state.baseline.displayName ?? '').trim(),
      pronouns: state.sync
          ? null
          : _optionalTrimmed(
              savesIdentity ? state.identity.pronouns : state.baseline.pronouns,
            ),
      description: savesIdentity
          ? state.identity.bio.trim()
          : (state.baseline.description ?? '').trim(),
      crafts: savesIdentity
          ? List.of(state.baseline.crafts)
          : storedCraftSelection(
              state.baseline.crafts,
              state.selectedCraftIds.toList(),
            ),
      links: savesLinks ? List.unmodifiable(state.identity.links) : null,
      removedLinks: savesLinks
          ? List.unmodifiable(
              state.baseline.editingLinks.where(
                (old) =>
                    old.uri != null &&
                    !state.identity.links.any((link) => link.uri == old.uri),
              ),
            )
          : null,
      avatar: savesIdentity && !state.sync ? avatar : null,
    );
  }

  final bool craftsOnly;
  final bool sync;
  final String? blueskyCid;
  final String displayName;
  final String? pronouns;
  final String description;
  final List<String> crafts;
  final List<ProfileLink>? links;
  final List<ProfileLink>? removedLinks;
  final UploadedBlob? avatar;
  final bool clearAvatar;
  final bool clearBanner;
}

String? _optionalTrimmed(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}
