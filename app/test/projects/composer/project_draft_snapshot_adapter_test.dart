import 'dart:convert';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/projects/composer/project_composer_fields.dart';
import 'package:craftsky_app/projects/composer/project_draft_snapshot_adapter.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/options/project_detail_fields.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final selfDrafted in [true, false]) {
    test('round-trips self-drafted pattern $selfDrafted', () {
      const adapter = ProjectDraftSnapshotAdapter();
      final encoded = adapter.encodeKnownFields({
        ProjectComposerFields.patternSelfDrafted: selfDrafted,
      });

      expect(encoded[ProjectComposerFields.patternSelfDrafted], selfDrafted);
      expect(
        adapter.decodeKnownFields(
          jsonDecode(jsonEncode(encoded)) as Map<String, dynamic>,
        )[ProjectComposerFields.patternSelfDrafted],
        selfDrafted,
      );
    });
  }

  test('whitelists partial project fields and adapts materials explicitly', () {
    const adapter = ProjectDraftSnapshotAdapter();
    final encoded = adapter.encodeKnownFields({
      ProjectComposerFields.craftType: 'knitting',
      ProjectComposerFields.title: 'Half-finished cardigan',
      ProjectComposerFields.duration: '4 weeks',
      ProjectComposerFields.materials: const [
        ProjectMaterial(
          text: 'Wool',
          facets: [
            {'type': 'mention'},
          ],
        ),
      ],
      ProjectComposerFields.knittingGaugeRows: null,
      ProjectComposerFields.colours: <dynamic>['blue', 'cream'],
      ProjectComposerFields.designTags: <dynamic>['cables'],
      ProjectComposerFields.additionalCrafts: <dynamic>[
        'social.craftsky.feed.defs#sewing',
      ],
      'unknownRuntimeField': Object(),
    });

    expect(encoded, isNot(contains('unknownRuntimeField')));
    expect(encoded[ProjectComposerFields.duration], '4 weeks');
    expect(encoded[ProjectComposerFields.knittingGaugeRows], isNull);
    expect(encoded[ProjectComposerFields.materials], [
      {
        'text': 'Wool',
        'facets': [
          {'type': 'mention'},
        ],
      },
    ]);

    final decoded = adapter.decodeKnownFields(encoded);
    expect(decoded[ProjectComposerFields.title], 'Half-finished cardigan');
    expect(decoded[ProjectComposerFields.duration], '4 weeks');
    expect(
      decoded[ProjectComposerFields.materials],
      isA<List<ProjectMaterial>>(),
    );
    expect(
      (decoded[ProjectComposerFields.materials]! as List<ProjectMaterial>)
          .single
          .text,
      'Wool',
    );
    expect(
      decoded[ProjectComposerFields.colours],
      isA<List<String>>().having((values) => values, 'values', [
        'blue',
        'cream',
      ]),
    );
    expect(
      decoded[ProjectComposerFields.designTags],
      isA<List<String>>().having((values) => values, 'values', ['cables']),
    );
    expect(
      decoded[ProjectComposerFields.additionalCrafts],
      isA<List<String>>().having((values) => values, 'values', [
        'social.craftsky.feed.defs#sewing',
      ]),
    );
  });

  test('builds an incomplete project draft without publication validation', () {
    const adapter = ProjectDraftSnapshotAdapter();

    final request = adapter.toWriteRequest(
      sponsored: false,
      id: '96ad7199-292f-4388-a6cd-b4f74230116b',
      owner: AccountKey('did:plc:alice'),
      body: '',
      languages: const ['en'],
      schedule: const DraftScheduleIntent.now(),
      formValues: const {ProjectComposerFields.title: 'Only a title'},
      images: const [],
    );

    expect(request.kind, LocalPostDraftKind.project);
    final content = request.content as ProjectDraftContent;
    expect(content.body, isEmpty);
    expect(
      content.knownProjectFieldValues[ProjectComposerFields.title],
      'Only a title',
    );
  });

  test('restores grouped Cross-stitch drafts without losing saved choices', () {
    const adapter = ProjectDraftSnapshotAdapter();
    const embroidery = ProjectOptionCatalogs.embroideryCraftToken;
    const crossStitch = ProjectOptionCatalogs.crossStitchCraftToken;
    const projectType = 'social.craftsky.project.defs#decorativePiece';
    const projectSubtype = 'social.craftsky.project.embroidery.defs#sampler';
    const methods = [
      {'method': 'machine', 'styles': <Object?>[]},
      {
        'method': 'hand',
        'styles': [
          {'style': 'Cross-Stitch', 'future': true},
        ],
      },
    ];
    final restored = adapter.decodeKnownFields({
      ProjectComposerFields.craftType: embroidery,
      ProjectComposerFields.additionalCrafts: ['cross-stitch', 'quilting'],
      ProjectComposerFields.projectTypeFor(embroidery): projectType,
      ProjectDetailFields.formName(embroidery): {
        'projectSubtype': projectSubtype,
        'methods': methods,
      },
    });
    expect(restored, {
      ProjectComposerFields.craftType: crossStitch,
      ProjectComposerFields.additionalCrafts: ['quilting'],
      ProjectComposerFields.projectTypeFor(crossStitch): projectType,
      ProjectComposerFields.projectSubtypeFor(crossStitch): projectSubtype,
      ProjectDetailFields.formName(crossStitch): {
        'legacyEmbroidery': {
          r'$type': 'social.craftsky.project.embroidery#details',
          'methods': methods,
          'projectType': projectType,
          'projectSubtype': projectSubtype,
        },
      },
    });
    expect(
      adapter.decodeKnownFields(adapter.encodeKnownFields(restored)),
      restored,
    );
  });
}
