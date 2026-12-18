import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/moderation/models/moderation_metadata.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:dart_mappable/dart_mappable.dart';

part 'profile.mapper.dart';

/// Wire shape for `/v1/profiles/*` responses on the AppView.
///
/// `displayName`, `description`, `avatar`, `banner`, and `createdAt` may
/// be absent from the JSON; `crafts` is always present (empty list when
/// the user has none). `avatar` and `banner` are CDN URLs synthesised
/// server-side from blob CIDs — clients never see the raw blob.
@MappableClass(
  includeCustomMappers: [
    DidMapper(),
    HandleMapper(),
    ProfileCustomisationMapper(),
  ],
)
class Profile with ProfileMappable {
  new({
    required String did,
    required String handle,
    required this.crafts,
    this.syncBluesky,
    this.blueskyCid,
    this.blueskyPreview,
    this.links = const [],
    this.editableLinks,
    this.displayName,
    this.pronouns,
    this.description,
    this.avatar,
    this.banner,
    this.createdAt,
    this.viewerIsFollowing = false,
    this.muted = false,
    this.blocking = false,
    this.blockedBy = false,
    this.isCraftskyProfile = true,
    this.followerCount,
    this.followingCount,
    this.mutualFollowerCount,
    this.postCount,
    this.postsLast7Days,
    this.projectCount,
    this.moderation,
    this.customisation = ProfileCustomisation.defaults,
    this.accountType,
    this.business,
    this.hasUpcomingEvents = false,
  }) : did = Did.parse(did),
       handle = Handle.parse(handle);

  final bool? syncBluesky;
  final String? blueskyCid;
  final Profile? blueskyPreview;
  bool get mirrorsBluesky => syncBluesky ?? blueskyCid != null;
  final Did did;
  final Handle handle;
  final String? displayName;
  final String? pronouns;
  final String? description;
  final String? avatar;
  final String? banner;
  final List<String> crafts;
  final List<ProfileLink> links;
  final List<ProfileLink>? editableLinks;
  List<ProfileLink> get editingLinks => editableLinks ?? links;
  final DateTime? createdAt;
  final bool viewerIsFollowing;
  final bool muted;
  final bool blocking;
  final bool blockedBy;
  final bool isCraftskyProfile;
  final int? followerCount;
  final int? followingCount;
  final int? mutualFollowerCount;
  final int? postCount;
  final int? postsLast7Days;
  final int? projectCount;
  final ModerationMetadata? moderation;
  final ProfileCustomisation customisation;
  final AccountType? accountType;

  bool get isBusiness => accountType == AccountType.business;
  final BusinessProfile? business;
  final bool hasUpcomingEvents;
}
