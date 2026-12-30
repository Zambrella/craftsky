import 'dart:typed_data';

import 'package:craftsky_app/feed/media/video_source_validator.dart';
import 'package:craftsky_app/feed/models/video_thumbnail_frame.dart';
import 'package:craftsky_app/feed/providers/composer_video_controller.dart';
import 'package:craftsky_app/feed/widgets/local_video_preview_resource.dart';
import 'package:craftsky_app/scheduled_posts/services/scheduled_composer_media.dart';
import 'package:uuid/uuid.dart';

const _partBytes = 6000000;

/// Keep uploaded parts while the same editor changes a description.
final class ScheduledVideo {
  Stream<List<int>> Function()? _source;
  final _parts = <String>[];
  String? _coverId;
  VideoThumbnailFrame? _generatedFrame;
  Uint8List? _cover;
  bool _complete = false;

  Future<LocalVideoSelection> restore(
    Map<String, dynamic> video,
    ScheduledMediaBytesLoader load,
  ) async {
    final parts = (video['parts'] as List).cast<String>();
    Stream<List<int>> read() async* {
      for (final id in parts) {
        yield await load(id);
      }
    }

    _coverId = video['thumbMediaId'] as String?;
    // Preserve a missing cover on text edits without reading all remote parts.
    _generatedFrame = _coverId == null ? VideoThumbnailFrame.midpoint : null;
    _cover = _coverId == null ? null : await load(_coverId!);
    _parts
      ..clear()
      ..addAll(parts);
    _source = read;
    _complete = true;
    return LocalVideoSelection(
      displayName: video['mimeType'] == 'video/quicktime'
          ? 'video.mov'
          : 'video.mp4',
      mimeType: video['mimeType'] as String,
      byteLength: video['sizeBytes'] as int,
      duration: video['durationMs'] is int
          ? Duration(milliseconds: video['durationMs'] as int)
          : null,
      headerBytes: Uint8List(0),
      openRead: read,
      width: video['width'] as int? ?? 1,
      height: video['height'] as int? ?? 1,
      thumbnail: _cover,
      posterBytes: _cover,
      altText: video['alt'] as String? ?? '',
    );
  }

  Future<Map<String, dynamic>> stage(
    LocalVideoSelection video,
    ScheduledMediaStager upload, {
    void Function(int completed, int total)? onProgress,
  }) async {
    if (video.byteLength <= 0 || video.byteLength > maxVideoSourceBytes) {
      throw const VideoSourceException(VideoSourceRejection.tooLarge);
    }
    if (_source != video.openRead) {
      _source = video.openRead;
      _parts.clear();
      _coverId = null;
      _generatedFrame = null;
      _cover = null;
      _complete = false;
    }
    if (!_complete) {
      final total = (video.byteLength + _partBytes - 1) ~/ _partBytes;
      onProgress?.call(_parts.length, total);
      var index = 0;
      var read = 0;
      final buffer = BytesBuilder(copy: false);
      Future<void> flush() async {
        final bytes = buffer.takeBytes();
        if (index == _parts.length) {
          final id = const Uuid().v4();
          await stageScheduledMediaWithBudget(
            upload,
            id: id,
            bytes: bytes,
            mimeType: 'application/octet-stream',
          );
          _parts.add(id);
          onProgress?.call(_parts.length, total);
        }
        index++;
      }

      await for (final chunk in video.openRead()) {
        read += chunk.length;
        if (read > video.byteLength) {
          throw const FormatException('Video size changed');
        }
        var offset = 0;
        while (offset < chunk.length) {
          final end = (offset + _partBytes - buffer.length).clamp(
            offset,
            chunk.length,
          );
          buffer.add(chunk.sublist(offset, end));
          offset = end;
          if (buffer.length == _partBytes) await flush();
        }
      }
      if (read != video.byteLength) {
        throw const FormatException('Incomplete video');
      }
      if (buffer.isNotEmpty) await flush();
      _complete = true;
    }
    var cover = video.thumbnail;
    if (cover == null && video.duration != null) {
      if (_generatedFrame == video.thumbnailFrame) {
        cover = _cover;
      } else {
        final preview = await createLocalVideoPreviewResource(video);
        try {
          cover = await readLocalVideoThumbnailFrame(
            preview.uri,
            video.duration!,
            video.thumbnailFrame,
          );
        } finally {
          await preview.dispose();
        }
      }
    }
    if (cover != null && !identical(_cover, cover)) {
      final id = const Uuid().v4();
      await stageScheduledMediaWithBudget(
        upload,
        id: id,
        bytes: cover,
        mimeType: 'image/jpeg',
      );
      _generatedFrame = video.thumbnail == null ? video.thumbnailFrame : null;
      _coverId = id;
      _cover = cover;
    }
    return {
      'parts': List<String>.of(_parts),
      'sizeBytes': video.byteLength,
      'mimeType': video.mimeType,
      'durationMs': ?video.duration?.inMilliseconds,
      'alt': video.altText,
      'width': video.width,
      'height': video.height,
      if (cover != null) 'thumbMediaId': _coverId,
    };
  }
}
