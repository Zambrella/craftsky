import 'dart:convert';

import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/shared/rich_text/faceted_text_model.dart';
import 'package:flutter/services.dart';

typedef ProjectNamedLink = ({int start, int end, String url});

List<ProjectNamedLink> namedProjectLinksFromFacets(
  String text,
  List<Map<String, dynamic>>? facets,
) => [
  for (final range in FacetedTextModel.fromRaw(text: text, rawFacets: facets))
    if (range.feature case LinkFacetFeature(:final uri))
      if (projectPostAddressFromPermalink(uri) != null &&
          projectPostAddressFromPermalink(
                text.substring(range.charStart, range.charEnd),
              ) ==
              null)
        (start: range.charStart, end: range.charEnd, url: uri),
];

List<ProjectNamedLink> rebaseProjectLinks(
  List<ProjectNamedLink> links,
  TextEditingValue previous,
  TextEditingValue next, {
  TextRange? replacedRange,
}) {
  final oldText = previous.text;
  final newText = next.text;
  if (links.isEmpty || oldText == newText) return links;
  final delta = newText.length - oldText.length;

  bool matchesReplacement(TextRange range) {
    final newEnd = range.end + delta;
    return range.isValid &&
        range.isNormalized &&
        range.end <= oldText.length &&
        newEnd >= range.start &&
        newEnd <= newText.length &&
        oldText.substring(0, range.start) ==
            newText.substring(0, range.start) &&
        oldText.substring(range.end) == newText.substring(newEnd);
  }

  // Selection disambiguates edits next to identical characters in a link.
  final selection = previous.selection;
  final caret = next.selection;
  final preferred = [
    ?replacedRange,
    selection,
    previous.composing,
    if (delta < 0 && selection.isCollapsed && caret.isCollapsed)
      TextRange(start: caret.start, end: caret.start - delta),
  ].where(matchesReplacement).firstOrNull;
  var prefix = 0;
  final min = oldText.length < newText.length ? oldText.length : newText.length;
  while (prefix < min &&
      oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
    prefix++;
  }
  var suffix = 0;
  while (suffix < min - prefix &&
      oldText.codeUnitAt(oldText.length - suffix - 1) ==
          newText.codeUnitAt(newText.length - suffix - 1)) {
    suffix++;
  }
  final start = preferred?.start ?? prefix;
  final end = preferred?.end ?? oldText.length - suffix;
  return [
    for (final link in links)
      if (link.end <= start)
        link
      else if (link.start >= end)
        (
          start: link.start + delta,
          end: link.end + delta,
          url: link.url,
        ),
  ];
}

List<Map<String, dynamic>> rawNamedProjectFacets({
  required List<ProjectNamedLink> links,
  required String text,
  int leadingTrim = 0,
}) => [
  for (final link in links)
    if (link.start >= leadingTrim && link.end - leadingTrim <= text.length)
      {
        'index': {
          'byteStart': utf8
              .encode(text.substring(0, link.start - leadingTrim))
              .length,
          'byteEnd': utf8
              .encode(text.substring(0, link.end - leadingTrim))
              .length,
        },
        'features': [FacetFeature.link(link.url).toRawFeature()],
      },
];

List<Map<String, dynamic>> mergeNamedProjectFacets(
  List<Map<String, dynamic>> facets,
  List<Map<String, dynamic>> named,
) {
  if (named.isEmpty) return facets;
  int start(Map<String, dynamic> facet) =>
      (facet['index'] as Map)['byteStart'] as int;
  int end(Map<String, dynamic> facet) =>
      (facet['index'] as Map)['byteEnd'] as int;
  final merged = [...named];
  for (final facet in facets) {
    if (!named.any(
      (link) => start(link) < end(facet) && end(link) > start(facet),
    )) {
      merged.add(facet);
      continue;
    }
    final features = ((facet['features'] as List?) ?? const [])
        .where(
          (feature) => feature is! Map || FacetFeature.fromRaw(feature) == null,
        )
        .toList();
    if (features.isNotEmpty) merged.add({...facet, 'features': features});
  }
  return merged..sort((left, right) => start(left).compareTo(start(right)));
}

List<Map<String, dynamic>> updateNamedProjectFacets({
  required String text,
  required List<Map<String, dynamic>> stored,
  required List<ProjectNamedLink> links,
}) {
  final previous = namedProjectLinksFromFacets(text, stored).toSet();
  final current = links.toSet();
  final removed = rawNamedProjectFacets(
    links: previous.difference(current).toList(),
    text: text,
  );
  final added = rawNamedProjectFacets(
    links: current.difference(previous).toList(),
    text: text,
  );

  bool sameRange(Map<String, dynamic> left, Map<String, dynamic> right) {
    final a = left['index'];
    final b = right['index'];
    return a is Map &&
        b is Map &&
        a['byteStart'] == b['byteStart'] &&
        a['byteEnd'] == b['byteEnd'];
  }

  final retained = <Map<String, dynamic>>[];
  for (final facet in stored) {
    final existing = facet['features'];
    final removedLink = removed
        .where((link) => sameRange(link, facet))
        .firstOrNull;
    if (existing is! List || removedLink == null) {
      retained.add(facet);
      continue;
    }
    final feature = (removedLink['features'] as List).first as Map;
    final uri = feature['uri'];
    final features = existing.where((feature) {
      final parsed = feature is Map ? FacetFeature.fromRaw(feature) : null;
      return parsed is! LinkFacetFeature || parsed.uri != uri;
    }).toList();
    if (features.isNotEmpty) retained.add({...facet, 'features': features});
  }
  return mergeNamedProjectFacets(retained, added);
}
