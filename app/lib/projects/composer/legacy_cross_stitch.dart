import 'package:craftsky_app/projects/options/project_option_catalogs.dart';

const embroideryDetailsType = 'social.craftsky.project.embroidery#details';
const crossStitchDetailsType = 'social.craftsky.project.crossStitch#details';
const _legacyStyleToken = 'social.craftsky.project.embroidery.defs#crossstitch';
const _crossStitchNames = {'crossstitch', 'cross-stitch', 'cross stitch'};

bool isCrossStitchCraft(String value) {
  final token = value.trim().toLowerCase();
  return token == ProjectOptionCatalogs.crossStitchCraftToken.toLowerCase() ||
      _crossStitchNames.contains(token);
}

Map<String, dynamic>? promoteLegacyCrossStitchDetails(
  Object? craft,
  Object? details,
) {
  if (craft is! String ||
      !{
        ProjectOptionCatalogs.embroideryCraftToken,
        'embroidery',
      }.contains(craft.trim().toLowerCase()) ||
      details is! Map<Object?, Object?> ||
      details[r'$type'] != embroideryDetailsType ||
      !_isCrossStitch(details)) {
    return null;
  }
  return {
    r'$type': crossStitchDetailsType,
    if (details.containsKey('projectType'))
      'projectType': details['projectType'],
    if (details.containsKey('projectSubtype'))
      'projectSubtype': details['projectSubtype'],
    if (details.keys.any(
      (key) => !const {
        r'$type',
        'projectType',
        'projectSubtype',
        'style',
      }.contains(key),
    ))
      'legacyEmbroidery': Map<String, Object?>.from(details),
  };
}

bool _isCrossStitch(Map<Object?, Object?> details) {
  if (details.containsKey('style')) return _matchesStyle(details['style']);
  if (details['methods'] case final List<Object?> methods) {
    var hasStyle = false;
    for (final method in methods) {
      if (method is! Map<Object?, Object?>) return false;
      if (!method.containsKey('styles')) continue;
      if (method['styles'] case final List<Object?> styles) {
        for (final style in styles) {
          if (style is! Map<Object?, Object?> ||
              !_matchesStyle(style['style'])) {
            return false;
          }
          hasStyle = true;
        }
      } else {
        return false;
      }
    }
    return hasStyle;
  }
  return false;
}

bool _matchesStyle(Object? value) {
  if (value is! String) return false;
  final token = value.trim().toLowerCase();
  return token == _legacyStyleToken || _crossStitchNames.contains(token);
}
