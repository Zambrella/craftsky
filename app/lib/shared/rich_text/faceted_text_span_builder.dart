import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/rich_text/faceted_text_model.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Builds styled spans for normalized facet ranges.
class FacetedTextSpanBuilder {
  /// Returns a [TextSpan] whose facet ranges use [facetColor].
  static TextSpan build({
    required String text,
    required List<NormalizedFacetRange> ranges,
    required TextStyle baseStyle,
    required Color facetColor,
    TextStyle? linkStyle,
    GestureRecognizer? Function(NormalizedFacetRange range)? recognizerForRange,
    Widget? Function(NormalizedFacetRange range, String label, TextStyle style)?
    projectLinkForRange,
  }) {
    if (text.isEmpty) {
      return TextSpan(text: text, style: baseStyle);
    }

    final children = <InlineSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      if (range.charStart > cursor) {
        children.add(
          TextSpan(
            text: text.substring(cursor, range.charStart),
            style: baseStyle,
          ),
        );
      }
      final visibleText = text.substring(range.charStart, range.charEnd);
      final facetStyle = baseStyle.copyWith(color: facetColor);
      final displayText = _displayTextForRange(range, visibleText);
      final style = switch (range.feature) {
        LinkFacetFeature() => facetStyle.merge(linkStyle),
        _ => facetStyle,
      };
      final projectLink = switch (range.feature) {
        LinkFacetFeature(:final uri)
            when projectPostAddressFromPermalink(uri) != null =>
          projectLinkForRange?.call(range, displayText, style),
        _ => null,
      };
      children.add(
        projectLink == null
            ? TextSpan(
                text: displayText,
                style: style,
                recognizer: recognizerForRange?.call(range),
              )
            : WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: projectLink,
              ),
      );
      cursor = range.charEnd;
    }
    if (cursor < text.length) {
      children.add(TextSpan(text: text.substring(cursor), style: baseStyle));
    }

    return TextSpan(style: baseStyle, children: children);
  }
}

String _displayTextForRange(NormalizedFacetRange range, String visibleText) {
  return switch (range.feature) {
    LinkFacetFeature(:final uri)
        when visibleText != uri &&
            projectPostAddressFromPermalink(uri) != null =>
      visibleText,
    LinkFacetFeature(uri: final uriText) => switch (normalizeExternalLinkUri(
      uriText,
    )) {
      final Uri uri => displayExternalLink(uri),
      null => visibleText,
    },
    _ => visibleText,
  };
}
