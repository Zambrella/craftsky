import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/data/profile_repository.dart';
import 'package:craftsky_app/profile/models/follower_growth.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';

/// Programmable [ProfileRepository] for unit tests. Each method
/// delegates to an optional callback the test sets up; unstubbed
/// methods complete with `UnimplementedError` so a test that misses a
/// dependency fails loudly instead of silently no-op'ing.
///
/// Usage:
///
/// ```dart
/// final repo = FakeProfileRepository(
///   onFetch: (id) async => somePlaceholder.copyWith(handle: id),
///   onUpdateMe: ({displayName, pronouns, description, crafts}) async {...},
/// );
/// final container = ProviderContainer.test(
///   overrides: [profileRepositoryProvider.overrideWithValue(repo)],
/// );
/// ```
class FakeProfileRepository implements ProfileRepository {
  new({
    this.onFetch,
    this.onFetchRecentMembers,
    this.onFetchMe,
    this.onFetchFollowerGrowth,
    this.onUpdateMe,
    this.onUpdateCustomisation,
    this.onFollow,
    this.onUnfollow,
    this.onMute,
    this.onUnmute,
    this.onBlock,
    this.onUnblock,
    this.onReport,
    this.onListMutualFollowers,
    this.onListFollowers,
    this.onListFollowing,
    this.onListFollowersMe,
    this.onListFollowingMe,
    this.onListMutedProfiles,
    this.onListBlockedProfiles,
  });
  bool fallbackFetchMeToFetch = false;

  final Future<Profile> Function(String handleOrDid)? onFetch;
  final Future<Profile> Function()? onFetchMe;
  final Future<FollowerGrowth> Function(FollowerGrowthPeriod period)?
  onFetchFollowerGrowth;
  final Future<Profile> Function({
    String? displayName,
    String? pronouns,
    String? description,
    List<String>? crafts,
    UploadedBlob? avatar,
    bool clearAvatar,
    UploadedBlob? banner,
    bool clearBanner,
  })?
  onUpdateMe;
  final Future<ProfileCustomisation> Function(ProfileCustomisation value)?
  onUpdateCustomisation;
  final Future<Profile> Function(String handleOrDid)? onFollow;
  final Future<Profile> Function(String handleOrDid)? onUnfollow;
  final Future<ProfileRelationship> Function(String handleOrDid)? onMute;
  final Future<ProfileRelationship> Function(String handleOrDid)? onUnmute;
  final Future<ProfileRelationship> Function(
    String handleOrDid,
    String operationKey,
  )?
  onBlock;
  final Future<void> Function(String handleOrDid, String operationKey)?
  onUnblock;
  final Future<ReportResult> Function(
    String handleOrDid,
    ReportSubmission submission,
  )?
  onReport;
  final Future<ProfileAccountPage> Function(
    String handleOrDid, {
    int? limit,
    String? cursor,
  })?
  onListMutualFollowers;
  final Future<ProfileAccountPage> Function(
    String handleOrDid, {
    int? limit,
    String? cursor,
  })?
  onListFollowers;
  final Future<ProfileAccountPage> Function(
    String handleOrDid, {
    int? limit,
    String? cursor,
  })?
  onListFollowing;
  final Future<ProfileAccountPage> Function({int? limit, String? cursor})?
  onListFollowersMe;
  final Future<ProfileAccountPage> Function({int? limit, String? cursor})?
  onListFollowingMe;
  final Future<ProfileAccountPage> Function({int? limit, String? cursor})?
  onListMutedProfiles;
  final Future<ProfileAccountPage> Function({int? limit, String? cursor})?
  onListBlockedProfiles;

  final followOperationKeys = <String>[];
  final unfollowOperationKeys = <String>[];
  final updateOperationKeys = <String>[];
  List<ProfileLink>? lastUpdatedLinks;
  List<ProfileLink>? lastRemovedLinks;
  final blockOperationKeys = <String>[];
  final unblockOperationKeys = <String>[];

  final Future<List<ProfileAccountSummary>> Function()? onFetchRecentMembers;

  @override
  Future<List<ProfileAccountSummary>> fetchRecentMembers() =>
      onFetchRecentMembers?.call() ??
      Future.error(UnimplementedError('fetchRecentMembers not stubbed'));

  @override
  Future<Profile> fetch(String handleOrDid) =>
      onFetch?.call(handleOrDid) ??
      Future<Profile>.error(UnimplementedError('fetch not stubbed'));

  @override
  Future<Profile> fetchMe() =>
      onFetchMe?.call() ??
      (fallbackFetchMeToFetch ? onFetch?.call('did:plc:test') : null) ??
      Future<Profile>.error(UnimplementedError('fetchMe not stubbed'));

  @override
  Future<FollowerGrowth> fetchFollowerGrowth(FollowerGrowthPeriod period) =>
      onFetchFollowerGrowth?.call(period) ??
      Future<FollowerGrowth>.error(
        UnimplementedError('fetchFollowerGrowth not stubbed'),
      );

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
  }) {
    updateOperationKeys.add(operationKey);
    lastUpdatedLinks = links;
    lastRemovedLinks = removedLinks;
    return onUpdateMe?.call(
          displayName: displayName,
          pronouns: pronouns,
          description: description,
          crafts: crafts,
          avatar: avatar,
          clearAvatar: clearAvatar,
          banner: banner,
          clearBanner: clearBanner,
        ) ??
        Future<Profile>.error(UnimplementedError('updateMe not stubbed'));
  }

  @override
  Future<ProfileCustomisation> updateCustomisation(
    ProfileCustomisation customisation,
  ) =>
      onUpdateCustomisation?.call(customisation) ??
      Future<ProfileCustomisation>.error(
        UnimplementedError('updateCustomisation not stubbed'),
      );

  @override
  Future<Profile> follow(
    String handleOrDid, {
    required String operationKey,
  }) {
    followOperationKeys.add(operationKey);
    return onFollow?.call(handleOrDid) ??
        Future<Profile>.error(UnimplementedError('follow not stubbed'));
  }

  @override
  Future<Profile> unfollow(
    String handleOrDid, {
    required String operationKey,
  }) {
    unfollowOperationKeys.add(operationKey);
    return onUnfollow?.call(handleOrDid) ??
        Future<Profile>.error(UnimplementedError('unfollow not stubbed'));
  }

  @override
  Future<ProfileRelationship> mute(String handleOrDid) =>
      onMute?.call(handleOrDid) ??
      Future<ProfileRelationship>.error(UnimplementedError('mute not stubbed'));

  @override
  Future<ProfileRelationship> unmute(String handleOrDid) =>
      onUnmute?.call(handleOrDid) ??
      Future<ProfileRelationship>.error(
        UnimplementedError('unmute not stubbed'),
      );

  @override
  Future<ProfileRelationship> block(
    String handleOrDid, {
    required String operationKey,
  }) {
    blockOperationKeys.add(operationKey);
    return onBlock?.call(handleOrDid, operationKey) ??
        Future<ProfileRelationship>.error(
          UnimplementedError('block not stubbed'),
        );
  }

  @override
  Future<void> unblock(
    String handleOrDid, {
    required String operationKey,
  }) {
    unblockOperationKeys.add(operationKey);
    return onUnblock?.call(handleOrDid, operationKey) ??
        Future<void>.error(UnimplementedError('unblock not stubbed'));
  }

  @override
  Future<ReportResult> report(
    String handleOrDid,
    ReportSubmission submission,
  ) =>
      onReport?.call(handleOrDid, submission) ??
      Future<ReportResult>.error(UnimplementedError('report not stubbed'));

  @override
  Future<ProfileAccountPage> listMutualFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) =>
      onListMutualFollowers?.call(handleOrDid, limit: limit, cursor: cursor) ??
      Future<ProfileAccountPage>.error(
        UnimplementedError('listMutualFollowers not stubbed'),
      );

  @override
  Future<ProfileAccountPage> listFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) =>
      onListFollowers?.call(handleOrDid, limit: limit, cursor: cursor) ??
      Future.error(UnimplementedError('listFollowers not stubbed'));

  @override
  Future<ProfileAccountPage> listFollowing(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) =>
      onListFollowing?.call(handleOrDid, limit: limit, cursor: cursor) ??
      Future.error(UnimplementedError('listFollowing not stubbed'));

  @override
  Future<ProfileAccountPage> listFollowersMe({int? limit, String? cursor}) =>
      onListFollowersMe?.call(limit: limit, cursor: cursor) ??
      Future<ProfileAccountPage>.error(
        UnimplementedError('listFollowersMe not stubbed'),
      );

  @override
  Future<ProfileAccountPage> listFollowingMe({int? limit, String? cursor}) =>
      onListFollowingMe?.call(limit: limit, cursor: cursor) ??
      Future<ProfileAccountPage>.error(
        UnimplementedError('listFollowingMe not stubbed'),
      );

  @override
  Future<ProfileAccountPage> listMutedProfiles({int? limit, String? cursor}) =>
      onListMutedProfiles?.call(limit: limit, cursor: cursor) ??
      Future<ProfileAccountPage>.error(
        UnimplementedError('listMutedProfiles not stubbed'),
      );

  @override
  Future<ProfileAccountPage> listBlockedProfiles({
    int? limit,
    String? cursor,
  }) =>
      onListBlockedProfiles?.call(limit: limit, cursor: cursor) ??
      Future<ProfileAccountPage>.error(
        UnimplementedError('listBlockedProfiles not stubbed'),
      );
}
