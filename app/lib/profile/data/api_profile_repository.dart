import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/data/profile_api_client.dart';
import 'package:craftsky_app/profile/data/profile_repository.dart';
import 'package:craftsky_app/profile/models/follower_growth.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';

/// Production [ProfileRepository] backed by the AppView HTTP API.
class ApiProfileRepository implements ProfileRepository {
  const new(this._api);

  final ProfileApiClient _api;

  @override
  Future<List<ProfileAccountSummary>> fetchRecentMembers() =>
      _api.getRecentMembers();

  @override
  Future<Profile> fetch(String handleOrDid) => _api.getProfile(handleOrDid);

  @override
  Future<Profile> fetchMe() => _api.getMyProfile();

  @override
  Future<FollowerGrowth> fetchFollowerGrowth(FollowerGrowthPeriod period) =>
      _api.getFollowerGrowth(period);

  @override
  Future<Profile> updateMe({
    required String operationKey,
    String? displayName,
    String? pronouns,
    String? description,
    List<String>? crafts,
    List<ProfileLink>? links,
    bool craftsOnly = false,
    bool? syncBluesky,
    String? blueskyCid,
    List<ProfileLink>? removedLinks,
    UploadedBlob? avatar,
    bool clearAvatar = false,
    UploadedBlob? banner,
    bool clearBanner = false,
  }) => _api.updateMyProfile(
    operationKey: operationKey,
    displayName: displayName,
    pronouns: pronouns,
    description: description,
    crafts: crafts,
    links: links,
    craftsOnly: craftsOnly,
    syncBluesky: syncBluesky,
    blueskyCid: blueskyCid,
    removedLinks: removedLinks,
    avatar: avatar,
    clearAvatar: clearAvatar,
    banner: banner,
    clearBanner: clearBanner,
  );

  @override
  Future<ProfileCustomisation> updateCustomisation(
    ProfileCustomisation customisation,
  ) => _api.updateMyCustomisation(customisation);

  @override
  Future<Profile> follow(
    String handleOrDid, {
    required String operationKey,
  }) => _api.followProfile(handleOrDid, operationKey: operationKey);

  @override
  Future<Profile> unfollow(
    String handleOrDid, {
    required String operationKey,
  }) => _api.unfollowProfile(handleOrDid, operationKey: operationKey);

  @override
  Future<ProfileRelationship> mute(String handleOrDid) =>
      _api.muteProfile(handleOrDid);

  @override
  Future<ProfileRelationship> unmute(String handleOrDid) =>
      _api.unmuteProfile(handleOrDid);

  @override
  Future<ProfileRelationship> block(
    String handleOrDid, {
    required String operationKey,
  }) => _api.blockProfile(handleOrDid, operationKey: operationKey);

  @override
  Future<void> unblock(
    String handleOrDid, {
    required String operationKey,
  }) => _api.unblockProfile(handleOrDid, operationKey: operationKey);

  @override
  Future<ReportResult> report(
    String handleOrDid,
    ReportSubmission submission,
  ) => _api.reportProfile(handleOrDid, submission);

  @override
  Future<ProfileAccountPage> listMutualFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) => _api.listMutualFollowers(handleOrDid, limit: limit, cursor: cursor);

  @override
  Future<ProfileAccountPage> listFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) => _api.listFollowers(handleOrDid, limit: limit, cursor: cursor);

  @override
  Future<ProfileAccountPage> listFollowing(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) => _api.listFollowing(handleOrDid, limit: limit, cursor: cursor);

  @override
  Future<ProfileAccountPage> listFollowersMe({int? limit, String? cursor}) =>
      _api.listFollowersMe(limit: limit, cursor: cursor);

  @override
  Future<ProfileAccountPage> listFollowingMe({int? limit, String? cursor}) =>
      _api.listFollowingMe(limit: limit, cursor: cursor);

  @override
  Future<ProfileAccountPage> listMutedProfiles({int? limit, String? cursor}) =>
      _api.listMutedProfiles(limit: limit, cursor: cursor);

  @override
  Future<ProfileAccountPage> listBlockedProfiles({
    int? limit,
    String? cursor,
  }) => _api.listBlockedProfiles(limit: limit, cursor: cursor);
}
