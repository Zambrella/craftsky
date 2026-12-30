import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/drafts/composer/draft_media_write_adapter.dart';
import 'package:craftsky_app/drafts/data/local_post_draft_repository.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/projects/composer/legacy_cross_stitch.dart';
import 'package:craftsky_app/projects/composer/project_composer_fields.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/options/project_detail_fields.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';

/// Converts the project composer's partial form state to and from draft-safe
/// values. Only fields owned by the composer are persisted.
class ProjectDraftSnapshotAdapter {
  const new();

  DraftWriteRequest toWriteRequest({
    required String id,
    required AccountKey owner,
    required String body,
    required List<String> languages,
    required bool sponsored,
    required DraftScheduleIntent schedule,
    required Map<String, dynamic> formValues,
    required List<ComposerImageDraft> images,
    String? blueskyCaption,
    String? challengeSlug,
    List<String> collectionKeys = const [],
    ProjectUpdateSource? projectUpdateSource,
    Project? updateProjectSnapshot,
    DraftVideoWrite? video,
    int? existingRevision,
    DateTime? existingCreatedAt,
  }) {
    return DraftWriteRequest(
      id: id,
      owner: owner,
      kind: LocalPostDraftKind.project,
      createdAt: existingCreatedAt,
      expectedRevision: existingRevision,
      content: ProjectDraftContent(
        body: body,
        challengeSlug: challengeSlug,
        collectionKeys: List.unmodifiable(collectionKeys),
        languages: List.unmodifiable(languages),
        knownProjectFieldValues: encodeKnownFields(formValues),
        projectUpdateSource: projectUpdateSource,
        updateProjectSnapshot: updateProjectSnapshot,
        sponsored: sponsored,
        blueskyCaption: blueskyCaption,
      ),
      schedule: schedule,
      orderedMedia: draftMediaWritesFromComposer(images),
      video: video,
    );
  }

  Map<String, dynamic> encodeKnownFields(Map<String, dynamic> values) {
    return <String, dynamic>{
      for (final field in _knownFieldsFor(values))
        if (values.containsKey(field))
          field: _encodeValue(field, values[field]),
    };
  }

  Map<String, dynamic> decodeKnownFields(Map<String, dynamic> values) {
    final craft = switch (values[ProjectComposerFields.craftType]) {
      final String value => value,
      _ => null,
    };
    final oldDetails = craft == null
        ? null
        : values[ProjectDetailFields.formName(craft)];
    final decoded = <String, dynamic>{
      if (craft != null &&
          !values.containsKey(ProjectComposerFields.projectTypeFor(craft)))
        if (oldDetails case {'projectType': final String previousType})
          ProjectComposerFields.projectTypeFor(craft): previousType,
      if (!values.containsKey(ProjectComposerFields.knittingNeedleSizes) &&
          values[ProjectComposerFields.knittingNeedleSize] is String)
        ProjectComposerFields.knittingNeedleSizes: [
          values[ProjectComposerFields.knittingNeedleSize] as String,
        ],
      if (!values.containsKey(ProjectComposerFields.crochetHookSizes) &&
          values[ProjectComposerFields.crochetHookSize] is String)
        ProjectComposerFields.crochetHookSizes: [
          values[ProjectComposerFields.crochetHookSize] as String,
        ],
      for (final field in _knownFieldsFor(values))
        if (values.containsKey(field))
          field: _decodeValue(field, values[field]),
    };
    if (craft == null || oldDetails is! Map<String, Object?>) return decoded;

    final typeField = ProjectComposerFields.projectTypeFor(craft);
    final subtypeField = ProjectComposerFields.projectSubtypeFor(craft);
    final promoted = promoteLegacyCrossStitchDetails(craft, {
      r'$type': embroideryDetailsType,
      ...oldDetails,
      if (values.containsKey(typeField)) 'projectType': values[typeField],
      if (values.containsKey(subtypeField))
        'projectSubtype': values[subtypeField],
    });
    if (promoted == null) return decoded;
    decoded
      ..remove(typeField)
      ..remove(subtypeField)
      ..remove(ProjectDetailFields.formName(craft));
    const crossStitch = ProjectOptionCatalogs.crossStitchCraftToken;
    return {
      ...decoded,
      ProjectComposerFields.craftType: crossStitch,
      if (promoted.containsKey('projectType'))
        ProjectComposerFields.projectTypeFor(crossStitch):
            promoted['projectType'],
      if (promoted.containsKey('projectSubtype'))
        ProjectComposerFields.projectSubtypeFor(crossStitch):
            promoted['projectSubtype'],
      if (promoted.containsKey('legacyEmbroidery'))
        ProjectDetailFields.formName(crossStitch): <String, Object?>{
          'legacyEmbroidery': promoted['legacyEmbroidery'],
        },
      if (decoded[ProjectComposerFields.additionalCrafts]
          case final List<String> additionalCrafts)
        ProjectComposerFields.additionalCrafts: [
          for (final additionalCraft in additionalCrafts)
            if (!isCrossStitchCraft(additionalCraft)) additionalCraft,
        ],
    };
  }

  Iterable<String> _knownFieldsFor(Map<String, dynamic> values) sync* {
    yield* _knownFields;
    if (values[ProjectComposerFields.craftType] case final String craft) {
      final type = ProjectComposerFields.projectTypeFor(craft);
      final subtype = ProjectComposerFields.projectSubtypeFor(craft);
      if (!_knownFields.contains(type)) yield type;
      if (!_knownFields.contains(subtype)) yield subtype;
      if (ProjectDetailFields.forCraft(craft).isNotEmpty) {
        yield ProjectDetailFields.formName(craft);
      }
    }
  }

  Object? _encodeValue(String field, Object? value) {
    if (field.startsWith('craftDetails:')) return value;

    if (field == ProjectComposerFields.patterns) {
      return [
        for (final pattern
            in (value as List?)?.whereType<ProjectPattern>() ??
                const <ProjectPattern>[])
          pattern.toMap(),
      ];
    }
    if (field == ProjectComposerFields.materials) {
      if (value is! List<ProjectMaterial>) return const <Object?>[];
      return [
        for (final material in value)
          <String, dynamic>{
            'text': material.text,
            if (material.facets != null)
              'facets': [
                for (final facet in material.facets!)
                  Map<String, dynamic>.from(facet),
              ],
          },
      ];
    }
    if (value == null || value is String || value is num || value is bool) {
      return value;
    }
    if (value is List) {
      return [
        for (final item in value)
          if (item == null || item is String || item is num || item is bool)
            item,
      ];
    }
    return null;
  }

  Object? _decodeValue(String field, Object? value) {
    if (field == ProjectComposerFields.patterns) {
      return [
        for (final pattern in value as List? ?? const [])
          if (pattern is Map)
            ProjectPatternMapper.fromMap(Map<String, dynamic>.from(pattern)),
      ];
    }
    if (_stringListFields.contains(field)) {
      if (value == null) return null;
      if (value is! List) return const <String>[];
      return List<String>.unmodifiable(value.whereType<String>());
    }
    if (field != ProjectComposerFields.materials) return value;
    if (value is! List) return const <ProjectMaterial>[];
    return <ProjectMaterial>[
      for (final item in value)
        if (item is Map && item['text'] is String)
          ProjectMaterial(
            text: item['text']! as String,
            facets: _decodeFacets(item['facets']),
          ),
    ];
  }

  List<Map<String, dynamic>>? _decodeFacets(Object? value) {
    if (value is! List) return null;
    final facets = <Map<String, dynamic>>[
      for (final item in value)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
    return facets.isEmpty ? null : facets;
  }

  static const _knownFields = <String>{
    ProjectComposerFields.craftType,
    ProjectComposerFields.additionalCrafts,
    ProjectComposerFields.status,
    ProjectComposerFields.title,
    ProjectComposerFields.duration,
    ProjectComposerFields.materials,
    ProjectComposerFields.colours,
    ProjectComposerFields.designTags,
    ProjectComposerFields.patternUrl,
    ProjectComposerFields.patterns,
    ProjectComposerFields.patternName,
    ProjectComposerFields.patternDifficulty,
    ProjectComposerFields.patternSelfDrafted,
    ProjectComposerFields.patternDesigner,
    ProjectComposerFields.patternPublisher,
    ProjectComposerFields.sewingProjectType,
    ProjectComposerFields.sewingProjectSubtype,
    ProjectComposerFields.sewingSizeMade,
    ProjectComposerFields.sewingFitNotes,
    ProjectComposerFields.knittingProjectType,
    ProjectComposerFields.knittingProjectSubtype,
    ProjectComposerFields.knittingYarnWeight,
    ProjectComposerFields.knittingNeedleSize,
    ProjectComposerFields.knittingNeedleSizes,
    ProjectComposerFields.knittingGaugeStitches,
    ProjectComposerFields.knittingGaugeRows,
    ProjectComposerFields.knittingGaugeMeasurement,
    ProjectComposerFields.knittingGaugeUnit,
    ProjectComposerFields.knittingFinishedSize,
    ProjectComposerFields.crochetProjectType,
    ProjectComposerFields.crochetProjectSubtype,
    ProjectComposerFields.crochetYarnWeight,
    ProjectComposerFields.crochetHookSize,
    ProjectComposerFields.crochetHookSizes,
    ProjectComposerFields.crochetGaugeStitches,
    ProjectComposerFields.crochetGaugeRows,
    ProjectComposerFields.crochetGaugeMeasurement,
    ProjectComposerFields.crochetGaugeUnit,
    ProjectComposerFields.crochetFinishedSize,
    ProjectComposerFields.quiltingProjectType,
    ProjectComposerFields.quiltingProjectSubtype,
    ProjectComposerFields.quiltingSize,
    ProjectComposerFields.quiltingPiecingTechnique,
    ProjectComposerFields.quiltingMethod,
  };

  static const _stringListFields = <String>{
    ProjectComposerFields.crochetHookSizes,
    ProjectComposerFields.knittingNeedleSizes,
    ProjectComposerFields.additionalCrafts,
    ProjectComposerFields.colours,
    ProjectComposerFields.designTags,
  };
}
