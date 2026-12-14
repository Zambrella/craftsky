import 'package:craftsky_app/projects/composer/project_composer_fields.dart';
import 'package:craftsky_app/projects/composer/project_composer_hydrator.dart';
import 'package:craftsky_app/projects/composer/project_composer_payload.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('restoring a project preserves an omitted optional status', () {
    final values = hydrateScheduledProjectComposer({
      'common': {'craftType': ProjectOptionCatalogs.knittingCraftToken},
    });
    expect(values.containsKey(ProjectComposerFields.status), isTrue);
    expect(values[ProjectComposerFields.status], isNull);
    expect(
      hydrateScheduledProjectComposer(null)[ProjectComposerFields.status],
      ProjectOptionCatalogs.finishedStatusToken,
    );
  });

  test('restored colours and design tags have typed multi-select values', () {
    for (final source in [
      null,
      <dynamic>[],
      <dynamic>['blue'],
    ]) {
      final values = hydrateScheduledProjectComposer({
        'common': {'colors': source, 'designTags': source},
      });
      for (final field in [
        ProjectComposerFields.colours,
        ProjectComposerFields.designTags,
      ]) {
        final value = values[field];
        if (source == null) {
          expect(value, isNull);
        } else {
          expect(value, isA<List<String>>());
          expect(value, source);
        }
      }
    }
  });

  test('restored additional crafts retain the multi-select list type', () {
    for (final additionalCrafts in [
      null,
      <dynamic>[],
      <dynamic>[
        {'craftType': ProjectOptionCatalogs.sewingCraftToken},
        {'craftType': ProjectOptionCatalogs.embroideryCraftToken},
      ],
    ]) {
      final values = hydrateScheduledProjectComposer({
        'common': {
          'craftType': ProjectOptionCatalogs.knittingCraftToken,
          'additionalCrafts': ?additionalCrafts,
        },
      });
      expect(
        values[ProjectComposerFields.additionalCrafts],
        isA<List<String>>().having(
          (values) => values,
          'values',
          additionalCrafts == null || additionalCrafts.isEmpty
              ? <String>[]
              : [
                  ProjectOptionCatalogs.sewingCraftToken,
                  ProjectOptionCatalogs.embroideryCraftToken,
                ],
        ),
      );
    }
  });

  test('a saved Cross-stitch style carries the item and older details', () {
    const crossStitch = ProjectOptionCatalogs.crossStitchCraftToken;
    const oldDetails = {
      r'$type': 'social.craftsky.project.embroidery#details',
      'style': ' Cross stitch ',
      'method': 'hand',
      'projectType': 'social.craftsky.project.defs#decorativePiece',
      'projectSubtype': 'social.craftsky.project.embroidery.defs#sampler',
      'futureField': {'kept': true},
    };
    final restored = buildProjectComposerPayload(
      formValues: hydrateScheduledProjectComposer({
        'common': {
          'craftType': ProjectOptionCatalogs.embroideryCraftToken,
          'additionalCrafts': [
            {'craftType': 'cross-stitch'},
            {'craftType': ProjectOptionCatalogs.sewingCraftToken},
          ],
        },
        'details': oldDetails,
      }),
    ).project!;
    expect(restored.common.craftType, crossStitch);
    expect(
      restored.common.additionalCrafts?.single.craftType,
      ProjectOptionCatalogs.sewingCraftToken,
    );
    expect(restored.toCreateMap()['details'], {
      r'$type': 'social.craftsky.project.crossStitch#details',
      'projectType': oldDetails['projectType'],
      'projectSubtype': oldDetails['projectSubtype'],
      'legacyEmbroidery': oldDetails,
    });
  });

  test('scheduled craft restore respects flat precedence and mixed styles', () {
    final groupedCrossStitch = [
      {
        'method': 'hand',
        'styles': [
          {'style': 'social.craftsky.project.embroidery.defs#crossStitch'},
        ],
      },
    ];
    for (final details in <Map<String, Object?>>[
      {'style': 'needlepoint', 'methods': groupedCrossStitch},
      {
        'methods': [
          ...groupedCrossStitch,
          {
            'method': 'machine',
            'styles': [
              {'style': 'needlepoint'},
            ],
          },
        ],
      },
    ]) {
      final restored = hydrateScheduledProjectComposer({
        'common': {'craftType': ProjectOptionCatalogs.embroideryCraftToken},
        'details': {
          r'$type': 'social.craftsky.project.embroidery#details',
          ...details,
        },
      });
      expect(
        restored[ProjectComposerFields.craftType],
        ProjectOptionCatalogs.embroideryCraftToken,
      );
    }
  });

  test('AT-007 hydrates every nested knitting project field', () {
    final values = hydrateScheduledProjectComposer({
      'common': {
        'craftType': ProjectOptionCatalogs.knittingCraftToken,
        'status': ProjectOptionCatalogs.finishedStatusToken,
        'title': 'Cardigan',
        'duration': '4 weeks',
        'colors': ['blue'],
        'designTags': ['cables'],
        'materials': [
          {'text': 'Wool'},
        ],
        'pattern': {
          'url': 'https://example.com/pattern',
          'name': 'Warm cardigan',
          'difficulty': 'intermediate',
          'designer': 'A. Maker',
          'publisher': 'Patterns Ltd',
        },
      },
      'details': {
        r'$type': 'social.craftsky.project.knitting#details',
        'projectType': 'garment',
        'projectSubtype': 'cardigan',
        'yarnWeight': 'dk',
        'needleSizeMm': '4',
        'gauge': {
          'stitches': 20,
          'rows': 28,
          'measurement': 10,
          'unit': 'cm',
        },
        'finishedSize': 'M',
      },
    });

    expect(values[ProjectComposerFields.title], 'Cardigan');
    expect(values[ProjectComposerFields.duration], '4 weeks');
    expect(values[ProjectComposerFields.materials], [
      const ProjectMaterial(text: 'Wool'),
    ]);
    expect(values[ProjectComposerFields.patternDesigner], 'A. Maker');
    expect(values[ProjectComposerFields.knittingProjectType], 'garment');
    expect(values[ProjectComposerFields.knittingNeedleSize], '4');
    expect(values[ProjectComposerFields.knittingGaugeStitches], 20);
    expect(values[ProjectComposerFields.knittingGaugeRows], 28);
    expect(values[ProjectComposerFields.knittingGaugeMeasurement], 10);
    expect(values[ProjectComposerFields.knittingGaugeUnit], 'cm');
    expect(values[ProjectComposerFields.knittingFinishedSize], 'M');
  });
}
