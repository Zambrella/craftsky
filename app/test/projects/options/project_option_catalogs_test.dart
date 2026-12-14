import 'dart:convert';
import 'dart:io';

import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/options/project_taxonomy.g.dart';
import 'package:craftsky_app/projects/widgets/project_item_select_options.dart';
import 'package:flutter_test/flutter_test.dart';

Set<String> _knownSubtypeValues(String craft) {
  final schema = jsonDecode(
    File(
      '../lexicon/social/craftsky/project/$craft.json',
    ).readAsStringSync(),
  ) as Map<String, dynamic>;
  final defs = schema['defs'] as Map<String, dynamic>;
  final details = defs['details'] as Map<String, dynamic>;
  final properties = details['properties'] as Map<String, dynamic>;
  final projectSubtype = properties['projectSubtype'] as Map<String, dynamic>;
  return (projectSubtype['knownValues'] as List<dynamic>)
      .cast<String>()
      .toSet();
}

void main() {
  group('ProjectOptionCatalogs', () {
    test(
      'preferred crafts retain profile order and skip duplicates and unknowns',
      () {
        expect(
          ProjectOptionCatalogs.craftTypesForPreferences([
            'punch-needle',
            ProjectOptionCatalogs.quiltingCraftToken,
            'sewing',
            ProjectOptionCatalogs.sewingCraftToken,
            'pottery',
          ]).map((option) => option.label),
          [
            if (ProjectTaxonomy.releasePhase >= 2) 'Punch Needle',
            'Quilting',
            'Sewing',
            'Knitting',
            'Crochet',
            'Embroidery',
            if (ProjectTaxonomy.releasePhase >= 2) ...[
              'Cross-stitch',
              'Spinning',
              'Dyeing',
              'Macramé',
              'Weaving',
              'Felting',
            ],
          ],
        );
        expect(
          ProjectOptionCatalogs.craftTypesForPreferences([]),
          ProjectOptionCatalogs.craftTypes,
        );
      },
    );

    test('UT-006 exposes representative known labels and token values', () {
      expect(
        ProjectOptionCatalogs.finishedStatusToken,
        'social.craftsky.feed.defs#finished',
      );
      expect(
        ProjectOptionCatalogs.statuses
            .singleWhere((o) => o.label == 'Finished')
            .value,
        ProjectOptionCatalogs.finishedStatusToken,
      );
      expect(
        ProjectOptionCatalogs.craftTypes
            .singleWhere((o) => o.label == 'Knitting')
            .value,
        'social.craftsky.feed.defs#knitting',
      );
      expect(
        ProjectOptionCatalogs.patternDifficulties
            .singleWhere((o) => o.label == 'Intermediate')
            .value,
        'social.craftsky.feed.defs#intermediate',
      );
      expect(
        ProjectOptionCatalogs.yarnWeights
            .singleWhere((o) => o.label == 'DK')
            .value,
        'social.craftsky.project.defs#dk',
      );
      expect(
        ProjectOptionCatalogs.needleSizes
            .singleWhere((o) => o.value == '4.0mm')
            .label,
        contains('4.0'),
      );
      expect(
        ProjectOptionCatalogs.hookSizes
            .singleWhere((o) => o.value == '5.0mm')
            .label,
        contains('5.0'),
      );
      expect(
        ProjectOptionCatalogs.gaugeUnits
            .singleWhere((o) => o.label == 'in')
            .value,
        'in',
      );
      expect(
        ProjectOptionCatalogs.colours
            .singleWhere((o) => o.value == 'blue')
            .label,
        'Blue',
      );
      expect(
        ProjectOptionCatalogs.designTags
            .singleWhere((o) => o.label == 'Floral')
            .value,
        'social.craftsky.project.defs#floral',
      );
      expect(
        ProjectOptionCatalogs.quiltingPiecingTechniques
            .singleWhere((o) => o.label == 'Improv')
            .value,
        'social.craftsky.project.quilting.defs#improv',
      );
      expect(
        ProjectOptionCatalogs.quiltingMethods
            .singleWhere((o) => o.label == 'Machine quilted')
            .value,
        'social.craftsky.project.quilting.defs#machineQuilted',
      );
    });

    test('UT-006 keeps catalogs UI-only and DTO fields string-backed', () {
      const project = Project(
        common: ProjectCommon(
          craftType: ProjectOptionCatalogs.knittingCraftToken,
          status: ProjectOptionCatalogs.finishedStatusToken,
        ),
      );

      expect(project.common.craftType, isA<String>());
      expect(project.common.status, isA<String>());
      expect(project.common.craftType, 'social.craftsky.feed.defs#knitting');
    });

    test('Cross-stitch offers its curated items under the expected types', () {
      final options = projectItemSelectOptions(
        ProjectOptionCatalogs.crossStitchCraftToken,
      );
      final labels = {for (final option in options) option.label: option};
      for (final (type, subtype) in const [
        ('Decorative piece', 'Greeting card'),
        ('Home goods', 'Coaster'),
        ('Home goods', 'Biscornu'),
        ('Accessory', 'Scissor fob'),
        ('Garment', 'Top or shirt'),
        ('Garment', 'Jacket or coat'),
        ('Alteration and repair', 'Repair'),
      ]) {
        expect(labels[subtype]?.parentValue, labels[type]!.value);
      }
      for (final omitted in [
        'Christmas stocking',
        'Dress or skirt',
        'Toy or hobby',
        'Soft toy',
        'Puppet',
      ]) {
        expect(labels, isNot(contains(omitted)));
      }
    });

    test(
      'Cross-stitch keeps older item types and subtypes selectable when saved',
      () {
        const craft = ProjectOptionCatalogs.crossStitchCraftToken;
        for (final (type, subtype, label) in const [
          ('garment', 'dressSkirt', 'Garment · Dress or skirt'),
          ('toyHobby', 'puppet', 'Toy or hobby · Puppet'),
        ]) {
          final typeId = '${ProjectOptionCatalogs.projectDefsPrefix}#$type';
          final subtypeId = 'social.craftsky.project.embroidery.defs#$subtype';
          final options = projectItemSelectOptions(
            craft,
            retainedType: typeId,
            retainedSubtype: subtypeId,
          );
          final selected = options.singleWhere(
            (option) =>
                option.value == selectedProjectItem(options, typeId, subtypeId),
          );
          expect(selected.selectedLabel, label);
          expect(selected.parentValue, typeId);
        }
      },
    );

    test('UT-006 includes every craft subtype known by the lexicons', () {
      final craftTokens = <String, String>{
        'sewing': ProjectOptionCatalogs.sewingCraftToken,
        'knitting': ProjectOptionCatalogs.knittingCraftToken,
        'crochet': ProjectOptionCatalogs.crochetCraftToken,
        'quilting': ProjectOptionCatalogs.quiltingCraftToken,
        'embroidery': ProjectOptionCatalogs.embroideryCraftToken,
        'crossStitch': ProjectOptionCatalogs.crossStitchCraftToken,
        'felting': ProjectOptionCatalogs.feltingCraftToken,
        'weaving': ProjectOptionCatalogs.weavingCraftToken,
      };

      for (final MapEntry(key: craft, value: token) in craftTokens.entries) {
        final options = ProjectOptionCatalogs.projectSubtypesForCraft(token);
        final validParents = ProjectOptionCatalogs.projectTypesForCraft(token)
            .map((option) => option.value)
            .toSet();
        expect(
          options.map((option) => option.value).toSet(),
          _knownSubtypeValues(craft),
          reason: '$craft subtype catalog must match its lexicon',
        );
        expect(
          options.map((option) => option.value).toSet(),
          hasLength(options.length),
        );
        expect(options.every((option) => option.label.isNotEmpty), isTrue);
        expect(
          options.every((option) => validParents.contains(option.parentValue)),
          isTrue,
        );
      }
    });
  });
}
