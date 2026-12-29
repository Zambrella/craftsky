import 'package:craftsky_app/feed/data/post_api_client.dart';
import 'package:craftsky_app/feed/data/post_repository.dart';
import 'package:craftsky_app/feed/models/bluesky_cross_post.dart';
import 'package:craftsky_app/feed/models/create_post_external.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/models/create_post_video.dart';
import 'package:craftsky_app/feed/models/instagram_import_publication.dart';
import 'package:craftsky_app/feed/models/instagram_post_import_source.dart';
import 'package:craftsky_app/feed/models/interaction_write_response.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_comment_section.dart';
import 'package:craftsky_app/feed/models/post_edit.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';

/// Production [PostRepository] backed by the AppView HTTP API.
class ApiPostRepository implements PostRepository {
  const new(this._api);

  final PostApiClient _api;

  @override
  Future<PostEditSeed> fetchEdit(Did did, RecordKey rkey) =>
      _api.getPostEdit(did, rkey);

  @override
  Future<PostEditResult> edit(
    Did did,
    RecordKey rkey, {
    required PostEditChanges changes,
    required String expectedCid,
    required String operationKey,
  }) => _api.editPost(
    did,
    rkey,
    changes: changes,
    expectedCid: expectedCid,
    operationKey: operationKey,
  );

  @override
  Future<Post> create({
    required String operationKey,
    required String text,
    required List<String> langs,
    required bool sponsored,
    List<Map<String, dynamic>> crafts = const [],
    PostReply? reply,
    PostRef? quote,
    String? quoteImageCid,
    Project? project,
    ProjectUpdateSource? projectUpdateSource,
    List<String> collectionKeys = const [],
    List<CreatePostImage>? images,
    CreatePostExternal? external,
    CreatePostVideo? video,
    List<Map<String, dynamic>>? facets,
    InstagramPostImportSource? instagramImport,
    BlueskyCrossPostRequest? blueskyCrossPost,
    void Function(BlueskyCrossPostOutcome)? onBlueskyOutcome,
  }) {
    assert(
      project == null || reply == null,
      'Project posts cannot be replies',
    );
    assert(
      quote == null || reply == null,
      'Quote posts cannot be replies',
    );
    assert(
      quote == null || project == null,
      'Project posts cannot be quote posts',
    );
    return _api.createPost(
      operationKey: operationKey,
      text: text,
      langs: langs,
      sponsored: sponsored,
      crafts: crafts,
      reply: reply,
      quote: quote,
      quoteImageCid: quoteImageCid,
      project: project,
      projectUpdateSource: projectUpdateSource,
      collectionKeys: collectionKeys,
      images: images,
      external: external,
      video: video,
      facets: facets,
      instagramImport: instagramImport,
      blueskyCrossPost: blueskyCrossPost,
      onBlueskyOutcome: onBlueskyOutcome,
    );
  }

  @override
  Future<Post> publishPreparedInstagramImport(
    InstagramImportPublication pending,
  ) => _api.publishPreparedInstagramImport(pending);

  @override
  Future<Post> fetch(Did did, RecordKey rkey) => _api.getPost(did, rkey);

  @override
  Future<void> delete(
    Did did,
    RecordKey rkey, {
    required String operationKey,
    required String expectedCid,
  }) => _api.deletePost(
    did,
    rkey,
    operationKey: operationKey,
    expectedCid: expectedCid,
  );

  @override
  Future<ProfilePinState> profilePins() => _api.getProfilePins();

  @override
  Future<ProfilePinState> pin(Did did, RecordKey rkey) =>
      _api.pinProfilePost(did, rkey);

  @override
  Future<ProfilePinState> unpin(Did did, RecordKey rkey) =>
      _api.unpinProfilePost(did, rkey);

  @override
  Future<ReportResult> report(
    Did did,
    RecordKey rkey,
    ReportSubmission submission,
  ) => _api.reportPost(did, rkey, submission);

  @override
  Future<ReplyPage> listCommentBranchReplies(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => _api.listCommentBranchReplies(did, rkey, cursor: cursor, limit: limit);

  @override
  Future<PostCommentSection> commentSection(
    Did did,
    RecordKey rkey, {
    String? cursor,
    CommentSort? sort,
    AtUri? focus,
    int? limit,
  }) => _api.getCommentSection(
    did,
    rkey,
    cursor: cursor,
    sort: sort,
    focus: focus,
    limit: limit,
  );

  @override
  Future<InteractionWriteResponse> like(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => _api.likePost(did, rkey, operationKey: operationKey);

  @override
  Future<void> unlike(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => _api.unlikePost(did, rkey, operationKey: operationKey);

  @override
  Future<InteractionWriteResponse> repost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => _api.repostPost(did, rkey, operationKey: operationKey);

  @override
  Future<void> unrepost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => _api.unrepostPost(did, rkey, operationKey: operationKey);

  @override
  Future<ProfileAccountPage> listLikes(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => _api.listLikes(did, rkey, cursor: cursor, limit: limit);

  @override
  Future<ProfileAccountPage> listReposts(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => _api.listReposts(did, rkey, cursor: cursor, limit: limit);

  @override
  Future<PostPage> listQuotes(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => _api.listQuotes(did, rkey, cursor: cursor, limit: limit);

  @override
  Future<PostPage> listByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => _api.listPostsByAuthor(handleOrDid, cursor: cursor, limit: limit);

  @override
  Future<PostPage> listProjectsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => _api.listProjectsByAuthor(handleOrDid, cursor: cursor, limit: limit);

  @override
  Future<TimelinePage> listTimeline({String? cursor, int? limit}) =>
      _api.listTimeline(cursor: cursor, limit: limit);

  @override
  Future<TimelinePage> listExtendedNetwork({String? cursor, int? limit}) =>
      _api.listExtendedNetwork(cursor: cursor, limit: limit);

  @override
  Future<PostPage> listCommentsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => _api.listCommentsByAuthor(handleOrDid, cursor: cursor, limit: limit);

  @override
  Future<PostPage> listRepostsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => _api.listRepostsByAuthor(handleOrDid, cursor: cursor, limit: limit);
}
