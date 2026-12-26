import 'dart:async';
import 'dart:io';

import 'package:craftsky_app/feed/composer/composer_ownership.dart';
import 'package:craftsky_app/feed/composer/composer_submission_failure.dart';
import 'package:craftsky_app/feed/composer/link_preview_controller.dart';
import 'package:craftsky_app/feed/composer/prepared_media_validation.dart';
import 'package:craftsky_app/feed/media/composer_image_media_service.dart';
import 'package:craftsky_app/feed/models/create_post_external.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

export 'composer_submission_failure.dart' show ComposerImageUploadTimeout;

typedef PreparedImageUpload = Future<UploadedImageBlob> Function({
  required List<int> bytes,
  required String mimeType,
  required CancelToken cancelToken,
});

final class ComposerMediaUploader {
  new({
    this.wait = Future<void>.delayed,
    this.transferBudget = const Duration(minutes: 2),
    this.mediaService = const ComposerImageMediaService(),
  });

  final Future<void> Function(Duration) wait;
  static final _log = Logger('ComposerPhotoUpload');
  final Duration transferBudget;
  final ComposerImageMediaService mediaService;
  final Map<_UploadKey, UploadedImageBlob> _successfulUploads = {};
  final Map<_ExternalUploadKey, UploadedImageBlob> _successfulExternalUploads =
      {};

  Future<List<Map<String, Object?>>> materializePostEdit({
    required String composerId,
    required List<ComposerImageDraft> images,
    required bool Function() ownershipIsCurrent,
    required PreparedImageUpload upload,
  }) async {
    requireComposerOwnership(ownershipIsCurrent);

    final uploaded = await materializeImmediate(
      composerId: composerId,
      images: images,
      editing: true,
      ownershipIsCurrent: ownershipIsCurrent,
      upload: upload,
    );
    requireComposerOwnership(ownershipIsCurrent);
    var index = 0;
    return [
      for (final image in images)
        if (image.phase case PublishedImageReady(:final existingIndex))
          {'existingIndex': existingIndex, 'alt': image.altText}
        else
          uploaded![index++].toMap(),
    ];
  }

  Future<List<CreatePostImage>?> materializeImmediate({
    required String composerId,
    required List<ComposerImageDraft> images,
    required bool Function() ownershipIsCurrent,
    required PreparedImageUpload upload,
    bool editing = false,
  }) async {
    if (images.isEmpty) return null;
    final currentKeys = <_UploadKey>{};
    final materialized = <CreatePostImage>[];
    for (final (index, image) in images.indexed) {
      requireComposerOwnership(ownershipIsCurrent);
      final phase = image.phase;
      if (editing && phase is PublishedImageReady) continue;
      if (phase case ImageUploaded(:final uploaded)) {
        materialized.add(
          CreatePostImage(
            blob: CreatePostBlob(
              ref: CreatePostBlobRef(link: uploaded.cid),
              mimeType: uploaded.mime,
              size: uploaded.size,
            ),
            alt: image.altText.trim(),
            aspectRatio: uploaded.aspectRatio,
          ),
        );
        continue;
      }
      if (phase is! ImageReady) {
        throw DiagnosticStateError('composer image is not ready');
      }
      final verifiedDigest = verifyPreparedMediaBytes(
        bytes: phase.bytes,
        mimeType: phase.mimeType,
        width: phase.width,
        height: phase.height,
        altText: image.altText,
        mediaService: mediaService,
        expectedSha256: phase.sha256,
      );
      final key = (
        composerId: composerId,
        mediaId: image.id,
        digest: verifiedDigest,
      );
      currentKeys.add(key);
      var uploaded = _successfulUploads[key];
      if (uploaded == null) {
        uploaded = await _uploadPhoto(
          photoNumber: index + 1,
          phase: phase,
          upload: upload,
          ownershipIsCurrent: ownershipIsCurrent,
        );
        requireComposerOwnership(ownershipIsCurrent);
        _successfulUploads[key] = uploaded;
      }
      materialized.add(
        CreatePostImage(
          blob: CreatePostBlob(
            ref: CreatePostBlobRef(link: uploaded.cid),
            mimeType: uploaded.mime,
            size: uploaded.size,
          ),
          alt: image.altText.trim(),
          aspectRatio: CreatePostImageAspectRatio(
            width: phase.width,
            height: phase.height,
          ),
        ),
      );
    }
    _successfulUploads.removeWhere(
      (key, _) => key.composerId == composerId && !currentKeys.contains(key),
    );
    return materialized;
  }

  Future<UploadedImageBlob> _uploadPhoto({
    required int photoNumber,
    required ImageReady phase,
    required PreparedImageUpload upload,
    required bool Function() ownershipIsCurrent,
  }) async {
    for (var attempt = 1; ; attempt++) {
      requireComposerOwnership(ownershipIsCurrent);
      final token = CancelToken();
      try {
        // Repeat authorization too. Never reuse a capability across attempts.
        return await upload(
          bytes: phase.bytes,
          mimeType: phase.mimeType,
          cancelToken: token,
        ).timeout(
          transferBudget,
          onTimeout: () {
            token.cancel('image transfer timed out');
            throw ComposerImageUploadTimeout(
              'image transfer timed out',
              transferBudget,
            );
          },
        );
      } on Object catch (error, stack) {
        requireComposerOwnership(ownershipIsCurrent);
        final details = error is ApiException ? error.details : null;
        final kind = switch (error) {
          TimeoutException() ||
          ApiNetworkError(
            message: 'image_upload_timeout',
          ) => PhotoFailure.timeout,
          ApiNetworkError()
              when details?.transportFailure?.endsWith('Timeout') ?? false =>
            PhotoFailure.timeout,
          ApiNetworkError() ||
          SocketException() ||
          HttpException() => PhotoFailure.connection,
          ApiBadRequest(code: 'image_upload_failed') => PhotoFailure.pds,
          ApiBadRequest(code: 'invalid_image_upload_destination') ||
          FormatException() => PhotoFailure.invalid,
          ApiBadRequest() ||
          ApiServerError() ||
          ApiUnauthorized() => PhotoFailure.authorization,
          _ => null,
        };
        if (kind == null) rethrow;
        final transient =
            kind == PhotoFailure.timeout ||
            (kind == PhotoFailure.connection &&
                details?.transportFailure != 'badCertificate') ||
            const {408, 500, 502, 503, 504}.contains(details?.statusCode);
        final delay = details?.retryAfterSeconds ?? attempt;
        if (!transient || attempt >= 3 || delay > 5) {
          throw ComposerSubmissionFailure(
            diagnosticCause: error,
            diagnosticStack: stack,
            photoNumber: photoNumber,
            photoFailure: kind,
            exhausted: transient && attempt >= 3,
          );
        }
        _log.warning(kind.logMessage, error, stack);
        await wait(Duration(seconds: delay.clamp(attempt, 5)));
      }
    }
  }

  Future<CreatePostExternal> materializeImmediateExternal({
    required String composerId,
    required SelectedLinkPreview selection,
    required bool Function() ownershipIsCurrent,
    required PreparedImageUpload upload,
  }) async {
    requireComposerOwnership(ownershipIsCurrent);
    final thumbnail = selection.preview.thumbnail;
    UploadedImageBlob? uploaded;
    if (thumbnail != null) {
      final key = (
        composerId: composerId,
        identity: selection.candidate.identity.toString(),
        digest: sha256.convert(thumbnail.bytes).toString(),
      );
      uploaded = _successfulExternalUploads[key];
      if (uploaded == null) {
        final cancelToken = CancelToken();
        uploaded =
            await upload(
              bytes: thumbnail.bytes,
              mimeType: thumbnail.mimeType,
              cancelToken: cancelToken,
            ).timeout(
              transferBudget,
              onTimeout: () {
                cancelToken.cancel('preview thumbnail transfer timed out');
                throw ComposerImageUploadTimeout(
                  'preview thumbnail transfer timed out',
                  transferBudget,
                );
              },
            );
        requireComposerOwnership(ownershipIsCurrent);
        _successfulExternalUploads[key] = uploaded;
      }
    }
    return CreatePostExternal(
      uri: selection.navigationUri.toString(),
      title: selection.preview.title,
      description: selection.preview.description,
      thumb: uploaded == null
          ? null
          : CreatePostBlob(
              ref: CreatePostBlobRef(link: uploaded.cid),
              mimeType: uploaded.mime,
              size: uploaded.size,
            ),
    );
  }

  void disposeComposer(String composerId) {
    _successfulUploads.removeWhere((key, _) => key.composerId == composerId);
    _successfulExternalUploads.removeWhere(
      (key, _) => key.composerId == composerId,
    );
  }
}

typedef _UploadKey = ({String composerId, String mediaId, String digest});
typedef _ExternalUploadKey = ({
  String composerId,
  String identity,
  String digest,
});
