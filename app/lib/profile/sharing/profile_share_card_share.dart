import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Keep the title readable while reserving space for the PNG extension.
String collectionImageName(String title) {
  final clean = title
      .replaceAll(
        RegExp(r'[<>:"/\\|?*\p{Cc}\u202a-\u202e\u2066-\u2069]', unicode: true),
        '',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'\.png$', caseSensitive: false), '');
  final stem = StringBuffer();
  var remaining = 240;
  for (final rune in clean.runes) {
    final character = String.fromCharCode(rune);
    remaining -= utf8.encode(character).length;
    if (remaining < 0) break;
    stem.write(character);
  }
  final name = stem.toString().replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
  if (name.isEmpty) return 'CraftSky-collection.png';
  final reserved = RegExp(
    r'^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³]) *(\.|$)',
    caseSensitive: false,
  );
  return reserved.hasMatch(name) ? '_$name.png' : '$name.png';
}

/// Keeps the PNG available until the native sheet completes or is dismissed.
Future<ShareResult> shareCardImage(
  Uint8List bytes, {
  required Rect origin,
  required bool project,
  String? collectionName,
  Future<bool> Function()? checkDelivery,
}) async {
  final name = collectionName != null
      ? collectionImageName(collectionName)
      : project
      ? 'CraftSky-project.png'
      : 'CraftSky-profile.png';
  final directory = await (await getTemporaryDirectory()).createTemp(
    'craftsky-share-card-',
  );
  try {
    final file = File('${directory.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    if (checkDelivery != null && !await checkDelivery()) {
      throw StateError('Share no longer available');
    }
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
