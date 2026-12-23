import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Keeps the PNG available until the native sheet completes or is dismissed.
Future<ShareResult> shareCardImage(
  Uint8List bytes, {
  required Rect origin,
  required bool project,
}) async {
  final name = project ? 'CraftSky-project.png' : 'CraftSky-profile.png';
  final directory = await (await getTemporaryDirectory()).createTemp(
    'craftsky-share-card-',
  );
  try {
    final file = File('${directory.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    return await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        fileNameOverrides: [name],
        sharePositionOrigin: origin,
      ),
    );
  } finally {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // OS-managed temporary storage remains eligible for automatic cleanup.
    }
  }
}
