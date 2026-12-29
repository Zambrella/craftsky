import 'dart:convert';
import 'dart:typed_data';

import 'package:craftsky_app/feed/data/video_service_client.dart';
import 'package:craftsky_app/feed/models/bluesky_cross_post.dart';
import 'package:craftsky_app/feed/models/create_post_external.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/models/create_post_video.dart';
import 'package:craftsky_app/feed/models/instagram_import_publication.dart';
import 'package:craftsky_app/feed/models/instagram_post_import_source.dart';
import 'package:craftsky_app/feed/models/interaction_write_response.dart';
import 'package:craftsky_app/feed/models/link_preview.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_comment_section.dart';
import 'package:craftsky_app/feed/models/post_edit.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/models/video_service_result.dart';
import 'package:craftsky_app/feed/models/video_upload_limits.dart';
import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/media/blob_api_client.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:dio/dio.dart';

/// Post-related AppView endpoints. Assumes the attached [Dio] has the
/// auth + error interceptors installed (see `dioProvider`); each call
/// is wrapped in `unwrapApi` so consumers see sealed `ApiException`
/// subtypes instead of raw `DioException`s.
class PostApiClient {
  const new(this._dio, {this.blobClient});

  final BlobApiClient? blobClient;

  final Dio _dio;

  Future<VideoUploadLimits> getVideoUploadLimits() => unwrapApi(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v1/blobs/videos/limits',
    );
    return VideoUploadLimits.fromMap(response.data!);
  });

  Future<VideoUploadAuthorization> authorizeVideoUpload() =>
      unwrapApi(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/v1/blobs/videos/authorization',
        );
        return VideoUploadAuthorization.fromMap(response.data!);
      });

  Future<VideoUploadAuthorization> authorizeVideoUploadWithThumbnail(
    Uint8List thumbnail,
  ) => unwrapApi(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/v1/blobs/videos/authorization',
      data: thumbnail,
      options: Options(contentType: 'image/jpeg'),
    );
    return VideoUploadAuthorization.fromMap(response.data!);
  });

  Future<void> cancelBunnyVideo(String jobId) => unwrapApi(() async {
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(jobId)) {
      throw ArgumentError('Invalid video job');
    }
    await _dio.post<void>(
      '/v1/blobs/videos/$jobId/cancel',
      options: Options(receiveTimeout: const Duration(seconds: 15)),
    );
  });

  Future<VideoServiceResult> getBunnyVideoStatus(
    String jobId, {
    CancelToken? cancelToken,
  }) => unwrapApi(() async {
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(jobId)) {
      throw ArgumentError('Invalid video job');
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/v1/blobs/videos/$jobId/status',
        cancelToken: cancelToken,
        options: Options(receiveTimeout: const Duration(minutes: 7)),
      );
      return VideoServiceResult.fromJson(
        response.data!['jobStatus'] as Map<String, dynamic>,
      );
    } on DioException catch (error, stackTrace) {
      if (CancelToken.isCancel(error) ||
          error.response?.statusCode == 401 ||
          error.response?.statusCode == 403) {
        rethrow;
      }
      if (error.response?.statusCode == 404) {
        return VideoServiceResult(
          outcome: VideoServiceOutcome.processingFailed,
          jobId: jobId,
        );
      }
      throw VideoTransportException(
        VideoTransportFailure.unavailable,
        diagnosticCause: error,
        diagnosticStack: stackTrace,
        httpStatus: error.response?.statusCode,
      );
    }
  });

  Future<String> downloadVideoCaption(String route) {
    final uri = Uri.tryParse(route);
    if (uri == null ||
        uri.hasScheme ||
        uri.hasAuthority ||
        uri.hasQuery ||
        uri.hasFragment ||
        !_videoCaptionRoute.hasMatch(uri.path)) {
      throw ArgumentError('Invalid AppView caption route');
    }
    return unwrapApi(() async {
      final response = await _dio.get<Object?>(
        uri.path,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = switch (response.data) {
        final List<int> value => value,
        final String value => utf8.encode(value),
        _ => throw const FormatException('Invalid video caption'),
      };
      if (bytes.length > 20000) {
        throw const FormatException('Video caption exceeds limit');
      }
      final value = utf8.decode(bytes);
      if (!value.startsWith('WEBVTT')) {
        throw const FormatException('Invalid WebVTT caption');
      }
      return value;
    });
  }

  Future<LinkPreview> fetchLinkPreview(
    String url, {
    CancelToken? cancelToken,
  }) => unwrapApi(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/v1/link-previews',
      data: {'url': url},
      cancelToken: cancelToken,
    );
    return LinkPreview.fromMap(response.data!);
  });

  /// Authorizes with AppView, then uploads prepared image bytes to the PDS.
  Future<UploadedImageBlob> uploadImage({
    required List<int> bytes,
    required String mimeType,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) => (blobClient ?? BlobApiClient(_dio)).uploadImage(
    bytes: bytes,
    mimeType: mimeType,
    onSendProgress: onSendProgress,
    onReceiveProgress: onReceiveProgress,
    cancelToken: cancelToken,
  );

  /// POST /v1/posts — create a post or reply, with optional attachments.
  ///
  /// AppView returns a synthetic [Post] populated from the PDS write
  /// response; the firehose-driven indexer hasn't necessarily caught
  /// up yet by the time this returns.
  Future<Post> createPost({
    required String text,
    required List<String> langs,
    required bool sponsored,
    required String operationKey,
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
  }) async {
    assertProjectCreateIsTopLevel(project: project, reply: reply);
    assert(
      quote == null || reply == null,
      'Quote posts cannot be replies',
    );
    assert(
      quote == null || project == null,
      'Project posts cannot be quote posts',
    );
    assert(quote == null || external == null, 'Quote and external conflict');
    assert(
      project == null || external == null,
      'Project and external conflict',
    );
    assert(
      images == null || images.isEmpty || external == null,
      'Images and external conflict',
    );
    assert(
      video == null ||
          ((images == null || images.isEmpty) &&
              quote == null &&
              external == null &&
              reply == null),
      'Video conflicts with other media and replies',
    );
    return await _sendPostCreate(
      operationKey,
      createRequestBody(
        text: text,
        langs: langs,
        sponsored: sponsored,
        crafts: crafts,
        project: project,
        projectUpdateSource: projectUpdateSource,
        collectionKeys: collectionKeys,
        reply: reply,
        quote: quote,
        quoteImageCid: quoteImageCid,
        external: external,
        video: video,
        images: images,
        facets: facets,
        instagramImport: instagramImport,
        blueskyCrossPost: blueskyCrossPost,
      ),
      onBlueskyOutcome: blueskyCrossPost == null ? null : onBlueskyOutcome,
    );
  }

  static Map<String, Object?> createRequestBody({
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
  }) => {
    'text': text,
    'langs': langs,
    'sponsored': sponsored,
    if (crafts.isNotEmpty) 'crafts': crafts,
    'project': ?project?.toCreateMap(),
    'projectUpdateSource': ?projectUpdateSource?.toMap(),
    if (collectionKeys.isNotEmpty &&
        project != null &&
        projectUpdateSource == null)
      'collectionKeys': collectionKeys,
    'reply': ?reply?.toMap(),
    'embed': ?switch ((quote, external, video)) {
      (final quote?, _, _) => {
        'quote': quote.toMap(),
        'imageCid': ?quoteImageCid,
      },
      (_, final external?, _) => {'external': external.toMap()},
      (_, _, final video?) => {'video': video.toMap()},
      _ => null,
    },
    'images': ?images?.map((image) => image.toMap()).toList(),
    'facets': ?facets,
    'instagramImport': ?instagramImport?.toMap(),
    'blueskyCrossPost': ?blueskyCrossPost?.toMap(),
  };

  Future<Post> publishPreparedInstagramImport(
    InstagramImportPublication pending,
  ) => _sendPostCreate(pending.operationKey, pending.request);

  Future<Post> _sendPostCreate(
    String operationKey,
    Map<String, Object?> body, {
    void Function(BlueskyCrossPostOutcome)? onBlueskyOutcome,
  }) => unwrapPdsMutationApi(() async {
    final res = await _dio.post<Object?>(
      '/v1/posts',
      data: body,
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return await parsePdsMutationResponse(
      res,
      accepted: (data) {
        final body = Map<String, dynamic>.from(data! as Map);
        final post = PostMapper.fromMap(body);
        onBlueskyOutcome?.call(
          BlueskyCrossPostOutcome.fromResponse(body['blueskyCrossPost']),
        );
        return post;
      },
    );
  });

  /// GET /v1/posts/{did}/{rkey}
  Future<Post> getPost(Did did, RecordKey rkey) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>('/v1/posts/$did/$rkey');
    return PostMapper.fromMap(res.data!);
  });

  Future<PostEditSeed> getPostEdit(Did did, RecordKey rkey) =>
      unwrapApi(() async {
        final response = await _dio.get<Map<String, dynamic>>(
          '/v1/posts/$did/$rkey/edit',
        );
        return PostEditSeed.fromMap(response.data!);
      });

  Future<PostEditResult> editPost(
    Did did,
    RecordKey rkey, {
    required PostEditChanges changes,
    required String expectedCid,
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    final response = await _dio.patch<Object?>(
      '/v1/posts/$did/$rkey',
      data: {'changes': changes.toMap()},
      options: Options(
        headers: {
          'If-Match': expectedCid,
          'Idempotency-Key': operationKey,
        },
      ),
    );
    return parsePdsMutationResponse<PostEditResult>(
      response,
      accepted: (data) => PostEditResult.fromMap(data! as Map<String, dynamic>),
    );
  });

  /// DELETE /v1/posts/{did}/{rkey} — idempotent per AppView spec.
  Future<void> deletePost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
    required String expectedCid,
  }) => unwrapPdsMutationApi(() async {
    final res = await _dio.delete<Object?>(
      '/v1/posts/$did/$rkey',
      options: Options(
        headers: {
          'Idempotency-Key': operationKey,
          'If-Match': expectedCid,
        },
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

  /// GET /v1/profiles/me/pins — private authoritative two-slot state.
  Future<ProfilePinState> getProfilePins() => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>('/v1/profiles/me/pins');
    return ProfilePinStateMapper.fromMap(res.data!);
  });

  /// PUT /v1/posts/{did}/{rkey}/pin — bodyless, target-specific pin.
  Future<ProfilePinState> pinProfilePost(Did did, RecordKey rkey) =>
      unwrapApi(() async {
        final res = await _dio.put<Map<String, dynamic>>(
          '/v1/posts/$did/$rkey/pin',
        );
        return ProfilePinStateMapper.fromMap(res.data!);
      });

  /// DELETE /v1/posts/{did}/{rkey}/pin — bodyless, target-specific unpin.
  Future<ProfilePinState> unpinProfilePost(Did did, RecordKey rkey) =>
      unwrapApi(() async {
        final res = await _dio.delete<Map<String, dynamic>>(
          '/v1/posts/$did/$rkey/pin',
        );
        return ProfilePinStateMapper.fromMap(res.data!);
      });

  /// POST /v1/posts/{did}/{rkey}/reports — private AppView report intake.
  Future<ReportResult> reportPost(
    Did did,
    RecordKey rkey,
    ReportSubmission submission,
  ) => unwrapApi(() async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/v1/posts/$did/$rkey/reports',
      data: submission.toMap(),
    );
    return _reportResultFromMap(res.data!);
  });

  /// GET /v1/posts/{did}/{rkey}/replies — flattened comment branch replies.
  Future<ReplyPage> listCommentBranchReplies(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/posts/$did/$rkey/replies',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
      },
    );
    return ReplyPageMapper.fromMap(res.data!);
  });

  /// GET /v1/posts/{did}/{rkey}/comments — root comment section.
  Future<PostCommentSection> getCommentSection(
    Did did,
    RecordKey rkey, {
    String? cursor,
    CommentSort? sort,
    AtUri? focus,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/posts/$did/$rkey/comments',
      queryParameters: {
        'cursor': ?cursor,
        'sort': ?sort?.name,
        'focus': ?focus,
        'limit': ?limit?.toString(),
      },
    );
    return PostCommentSectionMapper.fromMap(res.data!);
  });

  /// POST /v1/posts/{did}/{rkey}/likes.
  Future<InteractionWriteResponse> likePost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    final res = await _dio.post<Object?>(
      '/v1/posts/$did/$rkey/likes',
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return await parsePdsMutationResponse(
      res,
      accepted: (data) => InteractionWriteResponseMapper.fromMap(
        Map<String, dynamic>.from(data! as Map),
      ),
    );
  });

  /// DELETE /v1/posts/{did}/{rkey}/likes.
  Future<void> unlikePost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    final res = await _dio.delete<Object?>(
      '/v1/posts/$did/$rkey/likes',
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

  /// POST /v1/posts/{did}/{rkey}/reposts.
  Future<InteractionWriteResponse> repostPost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    final res = await _dio.post<Object?>(
      '/v1/posts/$did/$rkey/reposts',
      options: Options(
        headers: {'Idempotency-Key': operationKey},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
    return await parsePdsMutationResponse(
      res,
      accepted: (data) => InteractionWriteResponseMapper.fromMap(
        Map<String, dynamic>.from(data! as Map),
      ),
    );
  });

  /// DELETE /v1/posts/{did}/{rkey}/reposts.
  Future<void> unrepostPost(
    Did did,
    RecordKey rkey, {
    required String operationKey,
  }) => unwrapPdsMutationApi(() async {
    final res = await _dio.delete<Object?>(
      '/v1/posts/$did/$rkey/reposts',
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

  /// GET /v1/posts/{did}/{rkey}/likes.
  Future<ProfileAccountPage> listLikes(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/posts/${Uri.encodeComponent(did)}/${Uri.encodeComponent(rkey)}/likes',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
      },
    );
    return ProfileAccountPageMapper.fromMap(res.data!);
  });

  /// GET /v1/posts/{did}/{rkey}/reposts.
  Future<ProfileAccountPage> listReposts(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/posts/${Uri.encodeComponent(did)}/${Uri.encodeComponent(rkey)}/reposts',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
      },
    );
    return ProfileAccountPageMapper.fromMap(res.data!);
  });

  /// GET /v1/posts/{did}/{rkey}/quotes.
  Future<PostPage> listQuotes(
    Did did,
    RecordKey rkey, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/posts/${Uri.encodeComponent(did)}/${Uri.encodeComponent(rkey)}/quotes',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
      },
    );
    return PostPageMapper.fromMap(res.data!);
  });

  /// GET /v1/profiles/@{handleOrDid}/posts — newest-first.
  ///
  /// The `@`-prefix matches the existing convention used by
  /// `ProfileApiClient.getProfile`; the AppView strips it before
  /// resolving. [limit] caps server-side at 100.
  Future<PostPage> listPostsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/posts',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
      },
    );
    return PostPageMapper.fromMap(res.data!);
  });

  /// GET /v1/profiles/@{handleOrDid}/projects — newest-first projects.
  Future<PostPage> listProjectsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/projects',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
        'projectPin': 'latest',
      },
    );
    return PostPageMapper.fromMap(res.data!);
  });

  /// GET /v1/feed/timeline — authenticated home timeline.
  Future<TimelinePage> listTimeline({String? cursor, int? limit}) =>
      unwrapApi(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/v1/feed/timeline',
          queryParameters: {
            'cursor': ?cursor,
            'limit': ?limit?.toString(),
          },
        );
        return TimelinePageMapper.fromMap(res.data!);
      });

  /// GET /v1/feed/extended-network — chronological discovery feed.
  Future<TimelinePage> listExtendedNetwork({String? cursor, int? limit}) =>
      unwrapApi(() async {
        final res = await _dio.get<Map<String, dynamic>>(
          '/v1/feed/extended-network',
          queryParameters: {
            'cursor': ?cursor,
            'limit': ?limit?.toString(),
          },
        );
        return TimelinePageMapper.fromMap(res.data!);
      });

  /// GET /v1/profiles/@{handleOrDid}/comments — newest-first.
  Future<PostPage> listCommentsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/comments',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
      },
    );
    return PostPageMapper.fromMap(res.data!);
  });

  /// GET /v1/profiles/@{handleOrDid}/reposts — newest-first.
  Future<PostPage> listRepostsByAuthor(
    String handleOrDid, {
    String? cursor,
    int? limit,
  }) => unwrapApi(() async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/@$handleOrDid/reposts',
      queryParameters: {
        'cursor': ?cursor,
        'limit': ?limit?.toString(),
      },
    );
    return PostPageMapper.fromMap(res.data!);
  });

  ReportResult _reportResultFromMap(Map<String, dynamic> data) {
    return ReportResult(
      reportId: data['reportId'] as String,
      status: data['status'] as String,
    );
  }
}

final _videoCaptionRoute = RegExp(
  r'^/v1/posts/[^/]+/[^/]+/video-captions/[^/]+$',
);

void assertProjectCreateIsTopLevel({Project? project, PostReply? reply}) {
  if (project != null && reply != null) {
    throw ArgumentError('Project posts cannot be replies');
  }
}
