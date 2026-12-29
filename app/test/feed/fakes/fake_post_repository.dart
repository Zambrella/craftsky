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

/// Programmable [PostRepository] for unit tests. Each method delegates
/// to an optional callback the test sets up; unstubbed methods complete
/// with `UnimplementedError` so a test that misses a dependency fails
/// loudly instead of silently no-op'ing.
///
/// Mirrors `FakeProfileRepository`.
///
/// Usage:
///
/// ```dart
/// final repo = FakePostRepository(
///   onListByAuthor: (id, {cursor, limit}) async => PostPage(items: [...]),
/// );
/// final container = ProviderContainer.test(
///   overrides: [postRepositoryProvider.overrideWithValue(repo)],
/// );
/// ```
class FakePostRepository implements PostRepository {
  new({
    this.onFetchEdit,
    this.onEdit,
    this.onCreate,
    this.onCreateWithFacets,
    this.onPublishPreparedInstagramImport,
    this.onFetch,
    this.onDelete,
    this.onProfilePins,
    this.onPin,
    this.onUnpin,
    this.onReport,
    this.onListCommentBranchReplies,
    this.onCommentSection,
    this.onLike,
    this.onUnlike,
    this.onRepost,
    this.onUnrepost,
    this.onListLikes,
    this.onListReposts,
    this.onListQuotes,
    this.onListByAuthor,
    this.onListProjectsByAuthor,
    this.onListTimeline,
    this.onListExtendedNetwork,
    this.onListCommentsByAuthor,
    this.onListRepostsByAuthor,
  });

  final Future<PostEditSeed> Function(Did, RecordKey)? onFetchEdit;
  final Future<Post> Function(InstagramImportPublication)?
  onPublishPreparedInstagramImport;

  @override
  Future<Post> publishPreparedInstagramImport(
    InstagramImportPublication pending,
  ) =>
      onPublishPreparedInstagramImport?.call(pending) ??
      (throw UnimplementedError('publishPreparedInstagramImport'));
  final Future<PostEditResult> Function(
    Did,
    RecordKey, {
    required PostEditChanges changes,
    required String expectedCid,
    required String operationKey,
  })?
  onEdit;

  @override
  Future<PostEditSeed> fetchEdit(Did did, RecordKey rkey) =>
      onFetchEdit?.call(did, rkey) ?? (throw UnimplementedError('fetchEdit'));

  @override
  Future<PostEditResult> edit(
    Did did,
    RecordKey rkey, {
    required PostEditChanges changes,
    required String expectedCid,
    required String operationKey,
  }) =>
      onEdit?.call(
        did,
        rkey,
        changes: changes,
        expectedCid: expectedCid,
        operationKey: operationKey,
      ) ??
      (throw UnimplementedError('edit'));

  final Future<Post> Function({
    required String text,
    PostReply? reply,
    List<CreatePostImage>? images,
  })?
  onCreate;
  final Future<Post> Function({
    required String text,
    PostReply? reply,
    Project? project,
    List<CreatePostImage>? images,
    List<Map<String, dynamic>>? facets,
  })?
  onCreateWithFacets;
  final Future<Post> Function(Did did, RecordKey rkey)? onFetch;
  final Future<void> Function(Did did, RecordKey rkey)? onDelete;
  final Future<ProfilePinState> Function()? onProfilePins;
  final Future<ProfilePinState> Function(Did did, RecordKey rkey)? onPin;
  final Future<ProfilePinState> Function(Did did, RecordKey rkey)? onUnpin;
  final Future<ReportResult> Function(
    Did did,
    RecordKey rkey,
    ReportSubmission submission,
  )?
  onReport;
  final Future<ReplyPage> Function(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  })?
  onListCommentBranchReplies;
  final Future<PostCommentSection> Function(
    Did did,
    RecordKey rkey, {
    String? cursor,
    CommentSort? sort,
    AtUri? focus,
    int? limit,
  })?
  onCommentSection;
  final Future<InteractionWriteResponse> Function(Did did, RecordKey rkey)?
  onLike;
  final Future<void> Function(Did did, RecordKey rkey)? onUnlike;
  final Future<InteractionWriteResponse> Function(Did did, RecordKey rkey)?
  onRepost;
  final Future<void> Function(Did did, RecordKey rkey)? onUnrepost;
  final Future<ProfileAccountPage> Function(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  })?
  onListLikes;
  final Future<ProfileAccountPage> Function(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  })?
  onListReposts;
  final Future<PostPage> Function(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  })?
  onListQuotes;
  final Future<PostPage> Function(
    String handleOrDid, {
    String? cursor,
    int? limit,
  })?
  onListByAuthor;
  final Future<PostPage> Function(
    String handleOrDid, {
    String? cursor,
    int? limit,
  })?
  onListProjectsByAuthor;
  final Future<TimelinePage> Function({String? cursor, int? limit})?
  onListTimeline;
  final Future<TimelinePage> Function({String? cursor, int? limit})?
  onListExtendedNetwork;
  final Future<PostPage> Function(
    String handleOrDid, {
    String? cursor,
    int? limit,
  })?
  onListCommentsByAuthor;
  final Future<PostPage> Function(
    String handleOrDid, {
    String? cursor,
    int? limit,
  })?
  onListRepostsByAuthor;

  PostRef? lastCreateQuote;
  String? lastCreateQuoteImageCid;
  CreatePostExternal? lastCreateExternal;
  List<String> lastCollectionKeys = const [];
  CreatePostVideo? lastCreateVideo;
  List<String>? lastCreateLangs;
  bool? lastCreateSponsored;
  InstagramPostImportSource? lastCreateInstagramImport;
  BlueskyCrossPostRequest? lastCreateBlueskyCrossPost;
  BlueskyCrossPostOutcome? createBlueskyOutcome;
  String? lastCreateOperationKey;
  String? lastDeleteOperationKey;
  String? lastDeleteExpectedCid;
  final createOperationKeys = <String>[];
  final deleteOperationKeys = <String>[];
  final deleteExpectedCids = <String>[];
  String? lastLikeOperationKey;
  String? lastUnlikeOperationKey;
  String? lastRepostOperationKey;
  String? lastUnrepostOperationKey;
  final likeOperationKeys = <String>[];
  final unlikeOperationKeys = <String>[];
  final repostOperationKeys = <String>[];
  final unrepostOperationKeys = <String>[];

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
    lastCreateOperationKey = operationKey;
    createOperationKeys.add(operationKey);
    lastCreateQuote = quote;
    lastCreateQuoteImageCid = quoteImageCid;
    lastCreateExternal = external;
    lastCollectionKeys = collectionKeys;
    lastCreateVideo = video;
    lastCreateLangs = List.unmodifiable(langs);
    lastCreateSponsored = sponsored;
    lastCreateInstagramImport = instagramImport;
    lastCreateBlueskyCrossPost = blueskyCrossPost;
    if (createBlueskyOutcome case final outcome?) {
      onBlueskyOutcome?.call(outcome);
    }
    return onCreateWithFacets?.call(
          text: text,
          reply: reply,
          project: project,
          images: images,
          facets: facets,
        ) ??
        onCreate?.call(
          text: text,
          reply: reply,
          images: images,
        ) ??
        Future<Post>.error(UnimplementedError('create not stubbed'));
  }

  @override
  Future<Post> fetch(Did did, RecordKey rkey) =>
      onFetch?.call(did, rkey) ??
      Future<Post>.error(UnimplementedError('fetch not stubbed'));

  @override
  Future<void> delete(
    Did did,
    RecordKey rkey, {
    required String operationKey,
    required String expectedCid,
  }) {
    lastDeleteOperationKey = operationKey;
    lastDeleteExpectedCid = expectedCid;
    deleteOperationKeys.add(operationKey);
    deleteExpectedCids.add(expectedCid);
    return onDelete?.call(did, rkey) ??
        Future<void>.error(UnimplementedError('delete not stubbed'));
  }

  @override
  Future<ProfilePinState> profilePins() =>
      onProfilePins?.call() ??
      Future<ProfilePinState>.error(
        UnimplementedError('profilePins not stubbed'),
      );

  @override
  Future<ProfilePinState> pin(Did did, RecordKey rkey) =>
      onPin?.call(did, rkey) ??
      Future<ProfilePinState>.error(UnimplementedError('pin not stubbed'));

  @override
  Future<ProfilePinState> unpin(Did did, RecordKey rkey) =>
      onUnpin?.call(did, rkey) ??
      Future<ProfilePinState>.error(UnimplementedError('unpin not stubbed'));

  @override
  Future<ReportResult> report(
    Did did,
    RecordKey rkey,
    ReportSubmission submission,
  ) =>
      onReport?.call(did, rkey, submission) ??
      Future<ReportResult>.error(UnimplementedError('report not stubbed'));

  @override
  Future<ReplyPage> listCommentBranchReplies(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) =>
      onListCommentBranchReplies?.call(
        did,
        rkey,
        cursor: cursor,
        limit: limit,
      ) ??
      Future<ReplyPage>.error(
        UnimplementedError('listCommentBranchReplies not stubbed'),
      );

  @override
  Future<PostCommentSection> commentSection(
    Did did,
    RecordKey rkey, {
    String? cursor,
    CommentSort? sort,
    AtUri? focus,
    int? limit,
  }) =>
      onCommentSection?.call(
        did,
        rkey,
        cursor: cursor,
        sort: sort,
        focus: focus,
        limit: limit,
      ) ??
      Future<PostCommentSection>.error(
        UnimplementedError('commentSection not stubbed'),
      );

  @override
  Future<InteractionWriteResponse> like(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) {
    lastLikeOperationKey = operationKey;
    likeOperationKeys.add(operationKey);
    return onLike?.call(did, rkey) ??
        Future<InteractionWriteResponse>.error(
          UnimplementedError('like not stubbed'),
        );
  }

  @override
  Future<void> unlike(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) {
    lastUnlikeOperationKey = operationKey;
    unlikeOperationKeys.add(operationKey);
    return onUnlike?.call(did, rkey) ??
        Future<void>.error(UnimplementedError('unlike not stubbed'));
  }

  @override
  Future<InteractionWriteResponse> repost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) {
    lastRepostOperationKey = operationKey;
    repostOperationKeys.add(operationKey);
    return onRepost?.call(did, rkey) ??
        Future<InteractionWriteResponse>.error(
          UnimplementedError('repost not stubbed'),
        );
  }

  @override
  Future<void> unrepost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) {
    lastUnrepostOperationKey = operationKey;
    unrepostOperationKeys.add(operationKey);
    return onUnrepost?.call(did, rkey) ??
        Future<void>.error(UnimplementedError('unrepost not stubbed'));
  }

  @override
  Future<ProfileAccountPage> listLikes(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) =>
      onListLikes?.call(did, rkey, cursor: cursor, limit: limit) ??
      Future<ProfileAccountPage>.error(
        UnimplementedError('listLikes not stubbed'),
      );

  @override
  Future<ProfileAccountPage> listReposts(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) =>
      onListReposts?.call(did, rkey, cursor: cursor, limit: limit) ??
      Future<ProfileAccountPage>.error(
        UnimplementedError('listReposts not stubbed'),
      );

  @override
  Future<PostPage> listQuotes(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) =>
      onListQuotes?.call(did, rkey, cursor: cursor, limit: limit) ??
      Future<PostPage>.error(UnimplementedError('listQuotes not stubbed'));

  @override
  Future<PostPage> listByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) =>
      onListByAuthor?.call(handleOrDid, cursor: cursor, limit: limit) ??
      Future<PostPage>.error(UnimplementedError('listByAuthor not stubbed'));

  @override
  Future<PostPage> listProjectsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) =>
      onListProjectsByAuthor?.call(handleOrDid, cursor: cursor, limit: limit) ??
      Future<PostPage>.error(
        UnimplementedError('listProjectsByAuthor not stubbed'),
      );

  @override
  Future<TimelinePage> listTimeline({String? cursor, int? limit}) =>
      onListTimeline?.call(cursor: cursor, limit: limit) ??
      Future<TimelinePage>.error(
        UnimplementedError('listTimeline not stubbed'),
      );

  @override
  Future<TimelinePage> listExtendedNetwork({String? cursor, int? limit}) =>
      onListExtendedNetwork?.call(cursor: cursor, limit: limit) ??
      Future<TimelinePage>.error(
        UnimplementedError('listExtendedNetwork not stubbed'),
      );

  @override
  Future<PostPage> listCommentsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) =>
      onListCommentsByAuthor?.call(handleOrDid, cursor: cursor, limit: limit) ??
      Future<PostPage>.error(
        UnimplementedError('listCommentsByAuthor not stubbed'),
      );

  @override
  Future<PostPage> listRepostsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) =>
      onListRepostsByAuthor?.call(
        handleOrDid,
        cursor: cursor,
        limit: limit,
      ) ??
      Future<PostPage>.error(
        UnimplementedError('listRepostsByAuthor not stubbed'),
      );
}
