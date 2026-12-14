import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:craftsky_app/shared/text/record_text_limits.dart';

const projectBlueskyCaptionLimit = RecordTextLimit(300, 3000);
const projectBlueskySponsorshipLine = 'Sponsored';
const _seedGraphemeLimit = 240;
final _space = RegExp(r'\s', unicode: true);
final _invalidLinkCharacter = RegExp(r'\\|%(?![0-9a-fA-F]{2})');
final _linkHostPattern = RegExp(r'^[A-Za-z0-9._-]+$');

String seedProjectBlueskyCaption(
  String description, {
  bool sponsored = false,
}) {
  final text = description.trim();
  var end = 0;
  var count = 0;
  var bytes = sponsored ? projectBlueskySponsorshipLine.length + 2 : 0;
  var lastSpace = 0;
  for (final grapheme in text.characters) {
    final size = utf8.encode(grapheme).length;
    if (count == _seedGraphemeLimit ||
        bytes + size > projectBlueskyCaptionLimit.bytes) {
      if (!_space.hasMatch(grapheme) && lastSpace > 0) end = lastSpace;
      break;
    }
    if (_space.hasMatch(grapheme)) lastSpace = end;
    bytes += size;
    count++;
    end += grapheme.length;
  }
  return text.substring(0, end).trimRight();
}

String finalProjectBlueskyCaption(String text, {required bool sponsored}) {
  final authored = text.trim();
  if (!sponsored) return authored;
  return authored.isEmpty
      ? projectBlueskySponsorshipLine
      : '$projectBlueskySponsorshipLine\n\n$authored';
}

List<Map<String, dynamic>> blueskyCaptionFacets(
  List<Map<String, dynamic>> facets,
) {
  final result = <Map<String, dynamic>>[];
  for (final facet in facets) {
    final features = (facet['features'] as List).cast<Map<String, dynamic>>();
    final canonicalFeatures = <Map<String, dynamic>>[];
    for (final feature in features) {
      if (feature case {
        r'$type': 'app.bsky.richtext.facet#link',
        'uri': final String uri,
      }) {
        final target = _blueskyLinkTarget(uri);
        if (target != null) canonicalFeatures.add({...feature, 'uri': target});
      } else {
        canonicalFeatures.add(feature);
      }
    }
    if (canonicalFeatures.isNotEmpty) {
      result.add({...facet, 'features': canonicalFeatures});
    }
  }
  return result;
}

String? _blueskyLinkTarget(String text) {
  // Keep malformed link candidates as plain caption text.
  if (_invalidLinkCharacter.hasMatch(text)) return null;
  final uri = Uri.tryParse(text);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      (!_linkHostPattern.hasMatch(uri.host) && !uri.host.contains(':'))) {
    return null;
  }
  return uri.toString();
}

String projectBlueskyCardTitle(String title) =>
    _projectBlueskyCardText(title, const RecordTextLimit(200, 2000));

String projectBlueskyCardDescription(String description) =>
    _projectBlueskyCardText(description, projectBlueskyCaptionLimit);

String _projectBlueskyCardText(String value, RecordTextLimit limit) {
  final text = value.trim();
  var end = 0;
  var bytes = 0;
  for (final cluster in text.characters.take(limit.graphemes)) {
    bytes += utf8.encode(cluster).length;
    if (bytes > limit.bytes) break;
    end += cluster.length;
  }
  return text.substring(0, end);
}
