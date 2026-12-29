import 'package:craftsky_app/collections/collection_api.dart';

Json? exactPhoto(List<Json> choices, Json? photo) {
  if (photo == null) return null;
  return choices
      .where(
        (m) =>
            m['video'] != true &&
            (m['image'] as Json)['cid'] == photo['image'] &&
            recordKey(m['source'] as String) == photo['source'],
      )
      .firstOrNull;
}

/// Source-space origin for one axis of a fill crop, in image pixels.
double coverOffset(double source, double visible, int focus) =>
    source <= visible
    ? 0
    : (source * focus / 10000 - visible / 2).clamp(0.0, source - visible);
