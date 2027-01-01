import 'dart:async';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/drafts/composer/draft_composer_hydrator.dart';
import 'package:craftsky_app/feed/media/bounded_image_file_reader.dart';
import 'package:craftsky_app/feed/media/composer_image_media_service.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/shared/image/basic_image_editor.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:craftsky_app/shared/pipeline/item_pipeline.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:logging/logging.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'composer_images_provider.g.dart';

final _log = Logger('ComposerImages');

final imagePickerProvider = Provider<ImagePicker>((ref) => ImagePicker());

final composerImageMediaServiceProvider = Provider<ComposerImageMediaService>(
  (ref) => const ComposerImageMediaService(),
);

@riverpod
class ComposerImages extends _$ComposerImages {
  final _operations = <String, _ImageOperation>{};
  Future<void> _pipelineTail = Future<void>.value();
  bool _pickerOpen = false;
  var _noticeId = 0;

  late ComposerImageMediaService _media;
  late ImagePicker _picker;
  late Uuid _uuid;
  late ErrorReporter _reporter;

  @override
  ComposerImagesState build(String composerId) {
    _media = ref.watch(composerImageMediaServiceProvider);
    _picker = ref.watch(imagePickerProvider);
    _uuid = const Uuid();
    _reporter = GuardedErrorReporter(ref.read(errorReporterProvider));
    ref.onDispose(_cancelAll);
    return const ComposerImagesState(images: []);
  }

  Future<void> addImages() async {
    if (_pickerOpen) return;
    final remaining = _media.maxImages - state.images.length;
    if (remaining <= 0) {
      _setNotice(
        ImageSelectionLimitNotice(
          id: _nextNoticeId(),
          maxImages: _media.maxImages,
          acceptedCount: 0,
        ),
      );
      return;
    }

    final accountDid = _existingOperationAccountDid();
    final List<XFile> files;
    _pickerOpen = true;
    try {
      files = await _picker.pickMultiImage(
        limit: remaining,
        maxWidth: _media.config.maxImageWidth.toDouble(),
        maxHeight: _media.config.maxImageHeight.toDouble(),
      );
    } on Object catch (error, stackTrace) {
      _logPickerFailure('picker', error, stackTrace, accountDid);
      if (ref.mounted) _setNotice(ImagePickerFailedNotice(id: _nextNoticeId()));
      return;
    } finally {
      _pickerOpen = false;
    }
    if (files.isEmpty) return;

    _addSelectedFiles(files);
  }

  Future<void> takePhoto() async {
    if (_pickerOpen) return;
    if (state.images.length >= _media.maxImages) {
      _setNotice(
        ImageSelectionLimitNotice(
          id: _nextNoticeId(),
          maxImages: _media.maxImages,
          acceptedCount: 0,
        ),
      );
      return;
    }

    final accountDid = _existingOperationAccountDid();
    final XFile? file;
    _pickerOpen = true;
    try {
      file = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: _media.config.maxImageWidth.toDouble(),
        maxHeight: _media.config.maxImageHeight.toDouble(),
      );
    } on Object catch (error, stackTrace) {
      _logPickerFailure('camera', error, stackTrace, accountDid);
      if (ref.mounted) _setNotice(ImagePickerFailedNotice(id: _nextNoticeId()));
      return;
    } finally {
      _pickerOpen = false;
    }
    if (file == null || !ref.mounted) return;

    _addSelectedFiles([file]);
  }

  void _logPickerFailure(
    String stage,
    Object error,
    StackTrace stackTrace,
    String? accountDid,
  ) {
    final expected =
        error is PlatformException &&
        const {
          'camera_access_denied',
          'camera_access_restricted',
          'photo_access_denied',
          'photo_access_restricted',
          'camera_access_denied_without_prompt',
          'photo_access_denied_without_prompt',
        }.contains(error.code);
    final message = DiagnosticMessage(
      'composer image pipeline failed',
      context: ReportContext(
        feature: 'ComposerImages',
        operation: 'media.image.$stage',
        classification: 'media.image.failed',
        outcome: expected
            ? DiagnosticOutcome.expected
            : DiagnosticOutcome.automatic,
        safeDiagnostics: {
          'failureStage': stage,
          'outcome': expected ? 'expected' : 'failed',
        },
        workflow: accountDid == null
            ? null
            : PublicRecordContext(actorDid: accountDid),
      ),
    );
    if (expected) {
      _log.warning(message, error, stackTrace);
    } else {
      _log.severe(message, error, stackTrace);
      unawaited(
        _reporter.captureException(
          error,
          stackTrace: stackTrace,
          context: message.context,
        ),
      );
    }
  }

  void _addSelectedFiles(List<XFile> files) {
    if (!ref.mounted) return;

    final incoming = [
      for (final file in files)
        _SelectedComposerImage(
          id: _uuid.v4(),
          file: file,
          fileName: file.name,
          mimeType: file.mimeType ?? _media.mimeTypeForFileName(file.name),
        ),
    ];
    final pairs = [
      for (final image in incoming)
        _SelectionPair(
          image,
          LocalImageSelection(name: image.fileName, mimeType: image.mimeType),
        ),
    ];

    final selection = _media.validateSelection(
      existing: [
        for (final image in state.images)
          LocalImageSelection(name: image.fileName, mimeType: image.mimeType),
      ],
      incoming: pairs.map((pair) => pair.selection).toList(),
    );

    _handleRejectedSelections(pairs: pairs, rejected: selection.rejected);

    final accepted = [
      for (final item in selection.accepted)
        pairs.firstWhere((pair) => pair.selection == item).image,
    ];
    if (accepted.isEmpty) return;

    state = state.copyWith(
      images: [
        ...state.images,
        for (final image in accepted)
          ComposerImageDraft(
            id: image.id,
            fileName: image.fileName,
            mimeType: image.mimeType,
            altText: '',
            phase: const ImageQueued(),
          ),
      ],
    );

    final jobs = <_ComposerImagePipelineItem>[];
    for (final image in accepted) {
      final operation = _ImageOperation(_existingOperationAccountDid());
      _operations[image.id] = operation;
      jobs.add(
        _ComposerImagePipelineItem(
          id: image.id,
          file: image.file,
          fileName: image.fileName,
          mimeType: image.mimeType,
          operation: operation,
        ),
      );
    }
    _startPipeline(jobs);
  }

  Future<void> replaceUnavailable(
    String imageId, {
    ImageSource source = ImageSource.gallery,
  }) async {
    if (_pickerOpen) return;
    final index = state.images.indexWhere((image) => image.id == imageId);
    if (index < 0 || state.images[index].phase is! ImageUnavailable) return;

    final accountDid = _existingOperationAccountDid();
    final XFile? file;
    _pickerOpen = true;
    try {
      file = await _picker.pickImage(
        source: source,
        maxWidth: _media.config.maxImageWidth.toDouble(),
        maxHeight: _media.config.maxImageHeight.toDouble(),
      );
    } on Object catch (error, stackTrace) {
      _logPickerFailure(
        source == ImageSource.camera ? 'camera' : 'picker',
        error,
        stackTrace,
        accountDid,
      );
      if (ref.mounted) _setNotice(ImagePickerFailedNotice(id: _nextNoticeId()));
      return;
    } finally {
      _pickerOpen = false;
    }
    if (file == null || !ref.mounted) return;

    final selected = _SelectedComposerImage(
      id: imageId,
      file: file,
      fileName: file.name,
      mimeType: file.mimeType ?? _media.mimeTypeForFileName(file.name),
    );
    final selection = LocalImageSelection(
      name: selected.fileName,
      mimeType: selected.mimeType,
    );
    final validation = _media.validateSelection(
      existing: [
        for (final image in state.images)
          if (image.id != imageId)
            LocalImageSelection(name: image.fileName, mimeType: image.mimeType),
      ],
      incoming: [selection],
    );
    if (validation.accepted.isEmpty) {
      _handleRejectedSelections(
        pairs: [_SelectionPair(selected, selection)],
        rejected: validation.rejected,
      );
      return;
    }

    final operation = _ImageOperation(_existingOperationAccountDid());
    _operations.remove(imageId)?.cancel();
    _operations[imageId] = operation;
    _updateImage(
      imageId,
      (image) => image.copyWith(
        fileName: selected.fileName,
        mimeType: selected.mimeType,
        previewBytes: null,
        previewAspectRatio: null,
        phase: const ImageQueued(),
      ),
    );
    _startPipeline([
      _ComposerImagePipelineItem(
        id: imageId,
        file: selected.file,
        fileName: selected.fileName,
        mimeType: selected.mimeType,
        operation: operation,
      ),
    ]);
  }

  void seedPublishedImages(List<ComposerImageDraft> images) {
    if (state.images.isNotEmpty) return;
    state = state.copyWith(images: List.unmodifiable(images));
  }

  void seedScheduledImages(List<ComposerImageDraft> images) {
    if (state.images.isNotEmpty) return;
    state = state.copyWith(images: List.unmodifiable(images));
  }

  void seedLocalDraft(LocalPostDraftSeed seed) {
    if (state.images.isNotEmpty) return;
    state = state.copyWith(
      images: [
        for (final item in seed.media)
          ComposerImageDraft(
            id: item.descriptor.mediaId,
            fileName: item.descriptor.displayFileName,
            mimeType: item.descriptor.mimeType,
            altText: item.descriptor.altText,
            previewBytes: item.bytes,
            previewAspectRatio: CreatePostImageAspectRatio(
              width: item.descriptor.width,
              height: item.descriptor.height,
            ),
            phase: item.bytes == null
                ? ImageUnavailable(
                    width: item.descriptor.width,
                    height: item.descriptor.height,
                  )
                : ImageReady(
                    bytes: item.bytes!,
                    mimeType: item.descriptor.mimeType,
                    width: item.descriptor.width,
                    height: item.descriptor.height,
                    sha256: item.descriptor.sha256,
                    storedOrigin: StoredDraftMediaOrigin(
                      mediaId: item.descriptor.mediaId,
                      storageRevision: item.descriptor.storageRevision,
                      sha256: item.descriptor.sha256,
                      byteLength: item.descriptor.byteLength,
                    ),
                  ),
          ),
      ],
    );
  }

  Object? _activeEdit;

  Future<void> editImage(
    String imageId, {
    required BasicImageEditor editor,
    ActiveAccountLease? initiatingLease,
  }) async {
    if (_activeEdit != null) return;
    final index = state.images.indexWhere((image) => image.id == imageId);
    if (index < 0) return;
    final phase = state.images[index].phase;
    if (phase is! ImageReady) return;
    final operation = ActiveAccountOperation.fromLease(ref, initiatingLease);
    if (!operation.isCurrent) return;
    final token = Object();
    _activeEdit = token;
    bool current() =>
        ref.mounted &&
        identical(_activeEdit, token) &&
        operation.isCurrent &&
        state.images.any(
          (image) => image.id == imageId && identical(image.phase, phase),
        );
    state = state.copyWith(hasImageEditsInFlight: true);
    try {
      final output = await editor(
        BasicImageEditRequest(
          bytes: phase.bytes,
          mimeType: phase.mimeType,
          mode: BasicImageEditMode.composer,
        ),
      );
      if (output == null || !current()) return;
      final prepared = await _media
          .prepareImage(
            bytes: output.bytes,
            fileName: output.mimeType == 'image/png'
                ? 'edited.png'
                : 'edited.jpg',
            mimeType: output.mimeType,
          )
          .future;
      if (!current()) return;
      final validation = _media.validatePreparedUploadBytes(
        originalBytes: output.bytes.length,
        preparedBytes: prepared.bytes.length,
        width: prepared.width,
        height: prepared.height,
      );
      if (!validation.canUpload) {
        throw const FormatException('Edited image rejected');
      }
      _updateImage(
        imageId,
        (latest) => latest.copyWith(
          fileName: prepared.mimeType == 'image/png'
              ? 'edited.png'
              : 'edited.jpg',
          mimeType: prepared.mimeType,
          previewBytes: prepared.bytes,
          previewAspectRatio: CreatePostImageAspectRatio(
            width: prepared.width,
            height: prepared.height,
          ),
          phase: ImageReady(
            bytes: prepared.bytes,
            mimeType: prepared.mimeType,
            width: prepared.width,
            height: prepared.height,
            sha256: sha256.convert(prepared.bytes).toString(),
          ),
        ),
      );
    } on Object catch (error, stack) {
      if (!current()) return;
      final expected =
          error is FormatException ||
          error is ImageSourceDimensionsTooLargeException ||
          error is ImageSourceTooLargeException;
      final message = DiagnosticMessage(
        'composer image edit failed',
        context: ReportContext(
          feature: 'ComposerImages',
          operation: 'media.image.edit',
          classification: 'media.image.failed',
          outcome: expected
              ? DiagnosticOutcome.expected
              : DiagnosticOutcome.automatic,
          safeDiagnostics: {'failureStage': 'edit'},
          workflow: initiatingLease == null
              ? null
              : PrivateOperationalFailureContext(
                  accountDid: initiatingLease.session.account.did.value,
                ),
        ),
      );
      if (expected) {
        _log.warning(message, error, stack);
      } else {
        _log.severe(message, error, stack);
        await _reporter.captureException(
          error,
          stackTrace: stack,
          context: message.context,
        );
      }
      Error.throwWithStackTrace(error, stack);
    } finally {
      if (ref.mounted && identical(_activeEdit, token)) {
        _activeEdit = null;
        state = state.copyWith(hasImageEditsInFlight: false);
      }
    }
  }

  void remove(String imageId) {
    _operations.remove(imageId)?.cancel();
    state = state.copyWith(
      images: state.images.where((image) => image.id != imageId).toList(),
    );
  }

  void setAltText(String imageId, String value) {
    _updateImage(imageId, (image) => image.copyWith(altText: value));
  }

  void reorder({required int fromIndex, required int toIndex}) {
    if (fromIndex < 0 || fromIndex >= state.images.length) return;
    if (toIndex < 0 || toIndex >= state.images.length) return;
    if (fromIndex == toIndex) return;

    final images = [...state.images];
    final image = images.removeAt(fromIndex);
    images.insert(toIndex, image);
    state = state.copyWith(images: images);
  }

  void retry(String imageId) {
    final image = state.images.firstWhere((image) => image.id == imageId);
    if (image.phase
        case ImageFailed(
          :final failure,
        )
        when failure.canRetry && image.previewBytes != null) {
      final operation = _ImageOperation(_existingOperationAccountDid());
      _operations[image.id] = operation;
      _updateImage(
        imageId,
        (image) => image.copyWith(phase: const ImageQueued()),
      );
      final job = _ComposerImagePipelineItem(
        id: image.id,
        file: null,
        fileName: image.fileName,
        mimeType: image.mimeType,
        operation: operation,
        originalBytes: image.previewBytes,
      );
      _startPipeline([job]);
    }
  }

  void clearNotice(int noticeId) {
    if (state.notice?.id != noticeId) return;
    state = state.copyWith(notice: null);
  }

  void _startPipeline(List<_ComposerImagePipelineItem> jobs) {
    _pipelineTail = _pipelineTail.then((_) async {
      if (!ref.mounted) return;
      await _consumePipeline(
        runPipeline<_ComposerImagePipelineItem>(
          items: jobs,
          steps: _imagePipelineSteps(),
          concurrency: 1,
        ),
      );
    });
    unawaited(_pipelineTail);
  }

  List<PipelineStep<_ComposerImagePipelineItem>> _imagePipelineSteps() {
    return [
      PipelineStep(name: _ImagePipelineStepNames.read, run: _readImageBytes),
      PipelineStep(name: _ImagePipelineStepNames.prepare, run: _prepareImage),
      PipelineStep(
        name: _ImagePipelineStepNames.validatePrepared,
        run: _validatePreparedImage,
      ),
    ];
  }

  Future<void> _consumePipeline(
    Stream<PipelineEvent<_ComposerImagePipelineItem>> events,
  ) async {
    await for (final event in events) {
      if (!ref.mounted) return;
      _handlePipelineEvent(event);
    }
  }

  void _handlePipelineEvent(PipelineEvent<_ComposerImagePipelineItem> event) {
    if (!_isActive(event.item.id, event.item.operation)) return;
    switch (event) {
      case StepStarted(:final stepName):
        _handleStepStarted(event.item.id, stepName);
      case StepProgress():
        break;
      case StepCompleted(:final stepName, :final result):
        _handleStepCompleted(event.item.id, stepName, result);
      case StepFailed(:final stepName, :final error, :final stackTrace):
        _handleStepFailed(event.item.id, stepName, error, stackTrace);
      case ItemCompleted(:final result):
        _handleItemCompleted(result);
    }
  }

  void _handleStepStarted(String imageId, String stepName) {
    switch (stepName) {
      case _ImagePipelineStepNames.read:
        _setPhase(imageId, const ImageReading());
      case _ImagePipelineStepNames.prepare:
        _setPhase(imageId, const ImagePreparing());
      case _ImagePipelineStepNames.validatePrepared:
        break;
    }
  }

  void _handleStepCompleted(
    String imageId,
    String stepName,
    _ComposerImagePipelineItem result,
  ) {
    switch (stepName) {
      case _ImagePipelineStepNames.read:
        final bytes = result.originalBytes;
        if (bytes == null) return;
        // Render only prepared JPEG/PNG bytes. Flutter preview decoding need
        // not understand HEIC or allocate a second full-resolution bitmap.
        _updateImage(
          imageId,
          (draft) => draft.copyWith(
            previewAspectRatio: result.previewAspectRatio,
          ),
        );
      case _ImagePipelineStepNames.prepare:
        final prepared = result.prepared;
        if (prepared == null) return;
        _updateImage(
          imageId,
          (draft) => draft.copyWith(
            previewBytes: prepared.bytes,
            previewAspectRatio: _media.aspectRatioFor(
              width: prepared.width,
              height: prepared.height,
            ),
          ),
        );
      case _ImagePipelineStepNames.validatePrepared:
        break;
    }
  }

  void _handleStepFailed(
    String imageId,
    String stepName,
    Object error,
    StackTrace stackTrace,
  ) {
    if (error case ImageSourceDimensionsTooLargeException(
      :final width,
      :final height,
      :final maxSide,
      :final maxPixels,
    )) {
      _log.fine(
        'composer image rejected: '
        'step=$stepName, classification=source_dimensions_too_large, '
        'width=$width, height=$height, maxSide=$maxSide, '
        'maxPixels=$maxPixels',
      );
      _fail(imageId, const ImageSourceDimensionsTooLarge());
      return;
    }
    if (error is _OriginalImageTooLarge ||
        error is ImageSourceTooLargeException) {
      _log.fine(
        'composer image rejected: '
        'step=$stepName, classification=source_bytes_too_large',
      );
      _fail(
        imageId,
        ImageTooLarge(_media.config.maxSourceImageBytes, source: true),
      );
      return;
    }
    if (error is _PreparedImageTooLarge) {
      _log.fine(
        'composer image rejected: '
        'step=$stepName, classification=prepared_image_too_large',
      );
      _fail(imageId, ImageTooLarge(_media.maxImageBytes));
      return;
    }
    if (error is _UnsupportedOriginalImage) {
      _log.fine(
        'composer image rejected: '
        'step=$stepName, classification=unsupported_image_type',
      );
      _fail(imageId, const UnsupportedImageType());
      return;
    }

    final message = DiagnosticMessage(
      'composer image pipeline failed',
      context: ReportContext(
        feature: 'ComposerImages',
        operation: 'media.image.$stepName',
        classification: 'media.image.failed',
        safeDiagnostics: {
          'failureStage': stepName,
          'retryable': stepName == _ImagePipelineStepNames.prepare,
        },
        workflow: _operations[imageId]?.accountDid == null
            ? null
            : PublicRecordContext(actorDid: _operations[imageId]!.accountDid),
      ),
    );
    _log.severe(message, error, stackTrace);
    unawaited(
      _reporter.captureException(
        error,
        stackTrace: stackTrace,
        context: message.context,
      ),
    );

    switch (stepName) {
      case _ImagePipelineStepNames.read:
        _fail(imageId, const ImagePreparationFailed());
      case _ImagePipelineStepNames.prepare:
        _fail(imageId, const ImagePreparationFailed(retryable: true));
      case _ImagePipelineStepNames.validatePrepared:
        _fail(imageId, ImageTooLarge(_media.maxImageBytes));
    }
  }

  void _handleItemCompleted(_ComposerImagePipelineItem result) {
    final prepared = result.prepared;
    if (prepared == null) return;

    _operations.remove(result.id);
    _updateImage(
      result.id,
      (draft) => draft.copyWith(
        previewBytes: prepared.bytes,
        previewAspectRatio: _media.aspectRatioFor(
          width: prepared.width,
          height: prepared.height,
        ),
        phase: ImageReady(
          bytes: prepared.bytes,
          mimeType: prepared.mimeType,
          width: prepared.width,
          height: prepared.height,
          sha256: sha256.convert(prepared.bytes).toString(),
        ),
      ),
    );
  }

  Future<_ComposerImagePipelineItem> _readImageBytes(
    _ComposerImagePipelineItem item,
    PipelineStepContext<_ComposerImagePipelineItem> context,
  ) async {
    final bytes = item.originalBytes ?? await _readValidatedFileBytes(item);
    if (item.originalBytes != null) {
      _throwIfInvalidOriginal(
        item: item,
        sizeBytes: bytes.length,
        headerBytes: _headerFromBytes(bytes),
      );
    }
    final job = _media.inspectImage(
      bytes: bytes,
      fileName: item.fileName,
      mimeType: item.mimeType,
    );
    item.operation.inspectionJob = job;
    final inspected = await job.future;
    item.operation.inspectionJob = null;
    return item.copyWith(
      originalBytes: bytes,
      previewAspectRatio: _media.aspectRatioFor(
        width: inspected.width,
        height: inspected.height,
      ),
    );
  }

  Future<Uint8List> _readValidatedFileBytes(
    _ComposerImagePipelineItem item,
  ) async {
    final file = item.file!;
    final sizeBytes = await file.length();
    _throwIfInvalidOriginal(
      item: item,
      sizeBytes: sizeBytes,
      headerBytes: Uint8List(0),
    );

    final headerBytes = await _readHeaderBytes(file);
    _throwIfInvalidOriginal(
      item: item,
      sizeBytes: sizeBytes,
      headerBytes: headerBytes,
    );

    final bytes = await readBoundedImageFile(
      file,
      maxBytes: _media.config.maxSourceImageBytes,
    );
    _throwIfInvalidOriginal(
      item: item,
      sizeBytes: bytes.length,
      headerBytes: _headerFromBytes(bytes),
    );
    return bytes;
  }

  Future<Uint8List> _readHeaderBytes(XFile file) async {
    final header = <int>[];
    final length = await file.length();
    await for (final chunk in file.openRead(0, length < 64 ? length : 64)) {
      header.addAll(chunk);
      if (header.length >= 64) break;
    }
    return Uint8List.fromList(
      header.length <= 64 ? header : header.sublist(0, 64),
    );
  }

  Uint8List _headerFromBytes(Uint8List bytes) {
    return Uint8List.sublistView(
      bytes,
      0,
      bytes.length < 64 ? bytes.length : 64,
    );
  }

  void _throwIfInvalidOriginal({
    required _ComposerImagePipelineItem item,
    required int sizeBytes,
    required Uint8List headerBytes,
  }) {
    final validation = _media.validateOriginalImage(
      sizeBytes: sizeBytes,
      fileName: item.fileName,
      mimeType: item.mimeType,
      headerBytes: headerBytes,
    );
    if (validation.canPrepare) return;

    switch (validation.rejectedReason) {
      case OriginalImageRejection.tooLarge:
        throw const _OriginalImageTooLarge();
      case OriginalImageRejection.unsupportedType:
        throw const _UnsupportedOriginalImage();
      case null:
        throw const _UnsupportedOriginalImage();
    }
  }

  Future<_ComposerImagePipelineItem> _prepareImage(
    _ComposerImagePipelineItem item,
    PipelineStepContext<_ComposerImagePipelineItem> context,
  ) async {
    final bytes = item.originalBytes!;
    final job = _media.prepareImage(
      bytes: bytes,
      fileName: item.fileName,
      mimeType: item.mimeType,
    );
    item.operation.preparationJob = job;
    final prepared = await job.future;
    item.operation.preparationJob = null;
    return item.copyWith(prepared: prepared);
  }

  Future<_ComposerImagePipelineItem> _validatePreparedImage(
    _ComposerImagePipelineItem item,
    PipelineStepContext<_ComposerImagePipelineItem> context,
  ) async {
    final sizeCheck = _media.validatePreparedUploadBytes(
      originalBytes: item.originalBytes!.length,
      preparedBytes: item.prepared!.bytes.length,
      width: item.prepared!.width,
      height: item.prepared!.height,
    );
    if (!sizeCheck.canUpload) throw const _PreparedImageTooLarge();
    return item;
  }

  void _handleRejectedSelections({
    required List<_SelectionPair> pairs,
    required List<RejectedImageSelection> rejected,
  }) {
    var unsupported = 0;
    var limitExceeded = false;
    for (final item in rejected) {
      switch (item.reason) {
        case ImageSelectionRejection.imageLimitExceeded:
          limitExceeded = true;
        case ImageSelectionRejection.unsupportedType:
          unsupported += 1;
      }
    }

    if (limitExceeded) {
      _setNotice(
        ImageSelectionLimitNotice(
          id: _nextNoticeId(),
          maxImages: _media.maxImages,
          acceptedCount: pairs.length - rejected.length,
        ),
      );
    } else if (unsupported > 0) {
      _setNotice(
        UnsupportedImagesNotice(id: _nextNoticeId(), count: unsupported),
      );
    }
  }

  void _setNotice(ComposerImageNotice notice) {
    state = state.copyWith(notice: notice);
  }

  int _nextNoticeId() => ++_noticeId;

  void _setPhase(String imageId, ComposerImagePhase phase) {
    _updateImage(imageId, (image) => image.copyWith(phase: phase));
  }

  void _fail(String imageId, ComposerImageFailure failure) {
    _operations.remove(imageId);
    _setPhase(imageId, ImageFailed(failure));
  }

  void _updateImage(
    String imageId,
    ComposerImageDraft Function(ComposerImageDraft image) update,
  ) {
    final index = state.images.indexWhere((image) => image.id == imageId);
    if (index < 0) return;
    final images = [...state.images];
    images[index] = update(images[index]);
    state = state.copyWith(images: images);
  }

  // Diagnostics never initialize a dependency just to obtain attribution.
  String? _existingOperationAccountDid() =>
      ref.read(sessionRegistryProvider.exists)
      ? ref
            .read(sessionRegistryProvider)
            .value
            ?.activeLease
            ?.session
            .account
            .did
            .value
      : null;

  bool _isActive(String imageId, _ImageOperation operation) {
    return !operation.canceled && _operations[imageId] == operation;
  }

  void _cancelAll() {
    for (final operation in _operations.values) {
      operation.cancel();
    }
    _operations.clear();
  }
}

final class _SelectedComposerImage {
  const new({
    required this.id,
    required this.file,
    required this.fileName,
    required this.mimeType,
  });

  final String id;
  final XFile? file;
  final String fileName;
  final String mimeType;
}

final class _ComposerImagePipelineItem {
  const new({
    required this.id,
    required this.file,
    required this.fileName,
    required this.mimeType,
    required this.operation,
    this.originalBytes,
    this.previewAspectRatio,
    this.prepared,
  });

  final String id;
  final XFile? file;
  final String fileName;
  final String mimeType;
  final _ImageOperation operation;
  final Uint8List? originalBytes;
  final CreatePostImageAspectRatio? previewAspectRatio;
  final PreparedImagePayload? prepared;

  _ComposerImagePipelineItem copyWith({
    Uint8List? originalBytes,
    CreatePostImageAspectRatio? previewAspectRatio,
    PreparedImagePayload? prepared,
  }) {
    return _ComposerImagePipelineItem(
      id: id,
      file: file,
      fileName: fileName,
      mimeType: mimeType,
      operation: operation,
      originalBytes: originalBytes ?? this.originalBytes,
      previewAspectRatio: previewAspectRatio ?? this.previewAspectRatio,
      prepared: prepared ?? this.prepared,
    );
  }
}

abstract final class _ImagePipelineStepNames {
  static const read = 'read';
  static const prepare = 'prepare';
  static const validatePrepared = 'validatePrepared';
}

final class _PreparedImageTooLarge implements Exception {
  const new();
}

final class _OriginalImageTooLarge implements Exception {
  const new();
}

final class _UnsupportedOriginalImage implements Exception {
  const new();
}

final class _SelectionPair {
  const new(this.image, this.selection);

  final _SelectedComposerImage image;
  final LocalImageSelection selection;
}

final class _ImageOperation {
  new(this.accountDid);
  final String? accountDid;
  ImageInspectionJob? inspectionJob;
  ImagePreparationJob? preparationJob;
  bool canceled = false;

  void cancel() {
    canceled = true;
    inspectionJob?.cancel();
    preparationJob?.cancel();
  }
}
