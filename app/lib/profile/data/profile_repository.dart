import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/models/follower_growth.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';

/// Read/write surface the profile providers depend on. The production
/// binding is `ApiProfileRepository`, and the test suite swaps in
/// `FakeProfileRepository` (under `test/`).
abstract interface class ProfileRepository {
  Future<List<ProfileAccountSummary>> fetchRecentMembers();

  /// Fetches any user's profile by handle or DID.
  Future<Profile> fetch(String handleOrDid);

  /// Fetches the authenticated user's profile via `/v1/profiles/me`.
  Future<Profile> fetchMe();

  Future<FollowerGrowth> fetchFollowerGrowth(FollowerGrowthPeriod period);

  /// Replaces the authenticated user's profile.
  ///
  /// Callers should pass the **full** desired field values, not a diff.
  /// `null` fields are stripped from the wire body, but atproto record
  /// semantics mean any field absent from the request is cleared on the
  /// PDS — see `ProfileApiClient.updateMyProfile` for the gory detail.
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
  });

  /// Replaces the authenticated user's AppView-owned customisation.
  Future<ProfileCustomisation> updateCustomisation(
    ProfileCustomisation customisation,
  );

  /// Follows the target profile and returns the updated target profile.
  Future<Profile> follow(
    String handleOrDid, {
    required String operationKey,
  });

  /// Unfollows the target profile and returns the updated target profile.
  Future<Profile> unfollow(
    String handleOrDid, {
    required String operationKey,
  });

  Future<ProfileRelationship> mute(String handleOrDid);

  Future<ProfileRelationship> unmute(String handleOrDid);

  Future<ProfileRelationship> block(
    String handleOrDid, {
    required String operationKey,
  });

  Future<void> unblock(
    String handleOrDid, {
    required String operationKey,
  });

  /// POST /v1/profiles/{handleOrDid}/reports.
  Future<ReportResult> report(String handleOrDid, ReportSubmission submission);

  Future<ProfileAccountPage> listMutualFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  });

  Future<ProfileAccountPage> listFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  });

  Future<ProfileAccountPage> listFollowing(
    String handleOrDid, {
    int? limit,
    String? cursor,
  });

  Future<ProfileAccountPage> listFollowersMe({int? limit, String? cursor});

  Future<ProfileAccountPage> listFollowingMe({int? limit, String? cursor});

  Future<ProfileAccountPage> listMutedProfiles({int? limit, String? cursor});

  Future<ProfileAccountPage> listBlockedProfiles({int? limit, String? cursor});
}
