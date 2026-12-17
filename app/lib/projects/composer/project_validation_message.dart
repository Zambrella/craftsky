import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/options/project_detail_fields.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';

// Match the Lexicon URI syntax, including its ASCII and length limits.
final _patternLinkSyntax = RegExp(r'^[a-z][a-z.-]{0,80}:[!-~]+$');

String? patternLinkError(AppLocalizations l10n, String? value) {
  if (value == null || value.isEmpty) return null;
  final match = _patternLinkSyntax.matchAsPrefix(value);
  return value.length <= 8192 && match?.end == value.length
      ? null
      : l10n.projectComposerPatternLinkInvalid;
}

String? projectValidationMessage(
  AppLocalizations l10n,
  Object? error, {
  required String? craft,
}) {
  if (error is! ApiBadRequest ||
      (error.code != 'validation_failed' &&
          error.code != 'scheduled_post_invalid')) {
    return null;
  }
  final patternLinkPath = RegExp(
    r'^project\.common\.pattern(?:s\[(\d+)\])?\.url$',
  );
  final labels = <String>{};
  for (final path in error.details.fields.keys) {
    if (patternLinkPath.firstMatch(path) case final match?) {
      return l10n.projectComposerPatternLinkInvalidAt(
        (int.tryParse(match.group(1) ?? '') ?? 0) + 1,
      );
    }
    if (path != 'project' && !path.startsWith('project.')) continue;
    final parts = path.replaceAll(RegExp(r'\[\d+\]'), '').split('.');
    final field = parts.length > 2 ? parts[2] : '';
    labels.add(switch (parts.length > 1 ? parts[1] : '') {
      'common' => switch (field) {
        'title' => l10n.projectComposerProjectTitleLabel,
        'craftType' => l10n.projectComposerCraftTypeLabel,
        'status' => l10n.projectComposerStatusLabel,
        'materials' => l10n.projectComposerMaterialsLabel,
        'colors' => l10n.projectComposerColoursLabel,
        'designTags' => l10n.projectComposerDesignTagsLabel,
        'additionalCrafts' => l10n.projectComposerAdditionalCraftsLabel,
        'pattern' || 'patterns' => switch (parts.length > 3 ? parts[3] : '') {
          'name' => l10n.projectComposerPatternNameLabel,
          'url' => l10n.projectComposerPatternUrlLabel,
          'designer' => l10n.projectComposerPatternDesignerLabel,
          'publisher' => l10n.projectComposerPatternPublisherLabel,
          'difficulty' => l10n.projectComposerPatternDifficultyLabel,
          _ => l10n.projectComposerPatternDetailsTitle,
        },
        _ => l10n.projectComposerCommonDetailsTitle,
      },
      'details' => switch (field) {
        'projectType' => l10n.projectComposerSewingProjectTypeLabel,
        'projectSubtype' => l10n.projectComposerProjectSubtypeLabel,
        _ =>
          (craft == null
                  ? null
                  : ProjectDetailFields.forCraft(craft)
                        .where((detail) => detail.key == field)
                        .firstOrNull
                        ?.label) ??
              l10n.projectComposerGenericCraftDetailsTitle,
      },
      _ => l10n.projectComposerMoreDetailsLabel,
    });
  }
  return labels.isEmpty
      ? null
      : l10n.postEditValidationFields(labels.join(', '));
}
