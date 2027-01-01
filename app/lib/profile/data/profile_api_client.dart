import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/models/follower_growth.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_link.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:dio/dio.dart';

/// Profile-related AppView endpoints. Assumes the attached [Dio] has
/// the auth + error interceptors installed (see `dioProvider`); each
/// call is wrapped in `unwrapApi` so consumers see sealed
/// `ApiException` subtypes instead of raw `DioException`s.
class ProfileApiClient {
  const new(this._dio);

  final Dio _dio;

  Future<List<ProfileAccountSummary>> getRecentMembers() => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>('/v1/profiles/recent');
    return (res.data!['items'] as List<dynamic>)
        .map(
          (item) =>
              ProfileAccountSummaryMapper.fromMap(item as Map<String, dynamic>),
        )
        .toList(growable: false);
  });

  /// GET /v1/profiles/@{handleOrDid} — fetches any user's profile.
  /// `handleOrDid` is interpolated raw; the AppView accepts either an
  /// atproto handle (`alice.test`) or a DID (`did:plc:...`).
  Future<Profile> getProfile(String handleOrDid) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid',
    );
    final data = res.data!;
    // AppView deliberately omits crafts from both blocked profile shells.
    if (data['blocking'] == true || data['blockedBy'] == true) {
      return ProfileMapper.fromMap({...data, 'crafts': const <String>[]});
    }
    return ProfileMapper.fromMap(data);
  });

  /// GET /v1/profiles/me — fetches the authenticated user's profile.
  /// Equivalent to `getProfile(myDid)` but doesn't require the client
  /// to know its own DID up front.
  Future<Profile> getMyProfile() => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>('/v1/profiles/me');
    return ProfileMapper.fromMap(res.data!);
  });

  Future<FollowerGrowth> getFollowerGrowth(FollowerGrowthPeriod period) =>
      unwrapApi(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/v1/profiles/me/follower-growth',
          queryParameters: {'period': period.wireValue},
        );
        final growth = FollowerGrowth.fromMap(res.data!);
        if (growth.period != period) {
          throw const FormatException(
            'Follower growth response period does not match request',
          );
        }
        return growth;
      });

  /// PUT /v1/profiles/me — updates the authenticated user's profile.
  ///
  /// **Callers should send the full desired field values, not a diff.**
  /// This method strips `null` fields from the body, but the AppView's
  /// PDS write path treats absent keys as cleared — atproto records
  /// are atomic, so a partial body produces a partial profile record.
  /// To leave a field unchanged, send its current value.
  ///
  /// Replaces the controlled personal-profile fields as one keyed command.
  Future<Profile> updateMyProfile({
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
  }) => unwrapPdsMutationApi(() async {
    _requireCanonicalOperationKey(operationKey);
    final body = <String, dynamic>{
      if (craftsOnly) 'craftsOnly': true,
      'syncBluesky': ?syncBluesky,
      'blueskyCid': ?blueskyCid,
      'displayName': ?displayName,
      'pronouns': ?pronouns,
      'description': ?description,
      'crafts': ?crafts,
      if (links != null) 'links': links.map((link) => link.toInput()).toList(),
      if (syncBluesky == null && removedLinks != null)
        'removedLinks': removedLinks
            .map((link) => {'uri': link.uri, 'cid': link.cid})
            .toList(),
    };
    if (clearAvatar) {
      body['avatar'] = null;
    } else if (avatar != null) {
      body['avatar'] = _blobToMap(avatar);
    }
    if (clearBanner) {
      body['banner'] = null;
    } else if (banner != null) {
      body['banner'] = _blobToMap(banner);
    }
    final res = await _dio.put<Object?>(
      '/v1/profiles/me',
      data: body,
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return await parsePdsMutationResponse(
      res,
      accepted: (data) => ProfileMapper.fromMap(
        Map<String, dynamic>.from(data! as Map),
      ),
    );
  });

  /// PUT /v1/profiles/me/customisation — replaces the authenticated user's
  /// AppView-owned customisation and returns the authoritative saved value.
  Future<ProfileCustomisation> updateMyCustomisation(
    ProfileCustomisation customisation,
  ) => unwrapApi(() async {
    final res = await _dio.put<Map<String, dynamic>>(
      '/v1/profiles/me/customisation',
      data: customisation.toMap(),
    );
    return ProfileCustomisation.fromMap(res.data);
  });

  /// POST /v1/profiles/@{handleOrDid}/follows — follow a profile.
  Future<Profile> followProfile(
    String handleOrDid, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    _requireCanonicalOperationKey(operationKey);
    final res = await _dio.post<Object?>(
      '/v1/profiles/@$handleOrDid/follows',
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return await parsePdsMutationResponse(
      res,
      accepted: (data) => ProfileMapper.fromMap(
        Map<String, dynamic>.from(data! as Map),
      ),
    );
  });

  /// DELETE /v1/profiles/@{handleOrDid}/follows — unfollow a profile.
  Future<Profile> unfollowProfile(
    String handleOrDid, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    _requireCanonicalOperationKey(operationKey);
    final res = await _dio.delete<Object?>(
      '/v1/profiles/@$handleOrDid/follows',
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return await parsePdsMutationResponse(
      res,
      accepted: (data) => ProfileMapper.fromMap(
        Map<String, dynamic>.from(data! as Map),
      ),
    );
  });

  Future<ProfileRelationship> muteProfile(String handleOrDid) =>
      _mutateRelationship(handleOrDid, 'mutes', delete: false);

  Future<ProfileRelationship> unmuteProfile(String handleOrDid) =>
      _mutateRelationship(handleOrDid, 'mutes', delete: true);

  Future<ProfileRelationship> blockProfile(
    String handleOrDid, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    _requireCanonicalOperationKey(operationKey);
    final res = await _dio.post<Object?>(
      '/v1/profiles/@$handleOrDid/blocks',
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return await parsePdsMutationResponse(
      res,
      accepted: (data) => ProfileRelationshipMapper.fromMap(
        Map<String, dynamic>.from(data! as Map),
      ),
    );
  });

  Future<void> unblockProfile(
    String handleOrDid, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    _requireCanonicalOperationKey(operationKey);
    final res = await _dio.delete<Object?>(
      '/v1/profiles/@$handleOrDid/blocks',
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    parsePdsMutationResponse<void>(
      res,
      accepted: (_) {},
      requireEmptyNoContent: true,
    );
  });

  Future<ProfileAccountPage> listMutedProfiles({int? limit, String? cursor}) =>
      _listRelationships('mutes', limit: limit, cursor: cursor);

  Future<ProfileAccountPage> listBlockedProfiles({
    int? limit,
    String? cursor,
  }) => _listRelationships('blocks', limit: limit, cursor: cursor);

  /// POST /v1/profiles/@{handleOrDid}/reports — private AppView report intake.
  Future<ReportResult> reportProfile(
    String handleOrDid,
    ReportSubmission submission,
  ) => unwrapApi(() async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/reports',
      data: submission.toMap(),
    );
    return _reportResultFromMap(res.data!);
  });

  Future<ReportResult> reportLink(String uri, ReportSubmission submission) =>
      unwrapApi(() async {
        final record = uri.split('/');
        final res = await _dio.post<Map<String, dynamic>>(
          '/v1/profile-links/${record[2]}/${record.last}/reports',
          data: submission.toMap(),
        );
        return _reportResultFromMap(res.data!);
      });

  Future<ProfileAccountPage> listMutualFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/mutual-followers',
      queryParameters: _pageQuery(limit: limit, cursor: cursor),
    );
    return ProfileAccountPageMapper.fromMap(res.data!);
  });

  Future<ProfileAccountPage> listFollowers(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/followers',
      queryParameters: _pageQuery(limit: limit, cursor: cursor),
    );
    return ProfileAccountPageMapper.fromMap(res.data!);
  });

  Future<ProfileAccountPage> listFollowing(
    String handleOrDid, {
    int? limit,
    String? cursor,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/following',
      queryParameters: _pageQuery(limit: limit, cursor: cursor),
    );
    return ProfileAccountPageMapper.fromMap(res.data!);
  });

  Future<ProfileAccountPage> listFollowersMe({int? limit, String? cursor}) =>
      unwrapApi(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/v1/profiles/me/followers',
          queryParameters: _pageQuery(limit: limit, cursor: cursor),
        );
        return ProfileAccountPageMapper.fromMap(res.data!);
      });

  Future<ProfileAccountPage> listFollowingMe({int? limit, String? cursor}) =>
      unwrapApi(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/v1/profiles/me/following',
          queryParameters: _pageQuery(limit: limit, cursor: cursor),
        );
        return ProfileAccountPageMapper.fromMap(res.data!);
      });

  Map<String, dynamic> _pageQuery({int? limit, String? cursor}) => {
    'limit': ?limit,
    'cursor': ?cursor,
  };

  Future<ProfileRelationship> _mutateRelationship(
    String handleOrDid,
    String collection, {
    required bool delete,
  }) => unwrapApi(() async {
    final path = '/v1/profiles/@$handleOrDid/$collection';
    final res = delete
        ? await _dio.delete<Map<String, dynamic>>(path)
        : await _dio.post<Map<String, dynamic>>(path);
    return ProfileRelationshipMapper.fromMap(res.data!);
  });

  Future<ProfileAccountPage> _listRelationships(
    String collection, {
    int? limit,
    String? cursor,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/me/$collection',
      queryParameters: _pageQuery(limit: limit, cursor: cursor),
    );
    final data = res.data!..putIfAbsent('totalCount', () => 0);
    return ProfileAccountPageMapper.fromMap(data);
  });

  Map<String, dynamic> _blobToMap(UploadedBlob blob) => {
    r'$type': blob.type,
    'ref': {r'$link': blob.ref.link},
    'mimeType': blob.mimeType,
    'size': blob.size,
  };

  ReportResult _reportResultFromMap(Map<String, dynamic> data) {
    return ReportResult(
      reportId: data['reportId'] as String,
      status: data['status'] as String,
    );
  }

  void _requireCanonicalOperationKey(String operationKey) {
    if (!isCanonicalPdsMutationOperationKey(operationKey)) {
      throw ArgumentError.value(
        operationKey,
        'operationKey',
        'must be a canonical UUID',
      );
    }
  }
}
