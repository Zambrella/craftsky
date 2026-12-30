import 'dart:convert';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/drafts/models/draft_manifest_codec.dart';
import 'package:craftsky_app/drafts/models/draft_media_descriptor.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('regular draft preserves public craft selections', () {
    final data = jsonDecode(
      DraftManifestCodec.encode(_emptyDraft()),
    ) as Map<String, dynamic>;
    final content = data['content'] as Map<String, dynamic>;
    content['crafts'] = [
      {'craftType': 'social.craftsky.feed.defs#knitting'},
      {'craftType': 'social.craftsky.feed.defs#crochet'},
    ];
    final decoded = DraftManifestCodec.decode(jsonEncode(data));
    final restored =
        jsonDecode(DraftManifestCodec.encode(decoded)) as Map<String, dynamic>;
    expect((restored['content'] as Map)['crafts'], content['crafts']);
  });

  test('restores both source references and the project snapshot', () {
    final draft = LocalPostDraft(
      id: '00000000-0000-4000-8000-000000000001',
      owner: AccountKey('did:plc:alice'),
      kind: LocalPostDraftKind.project,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      content: ProjectDraftContent(
        body: 'The current working draft',
        languages: const ['en'],
        blueskyCaption: '',
        knownProjectFieldValues: const {'title': 'Working name'},
        projectUpdateSource: ProjectUpdateSource.fromMap(const {
          'makeUri': 'at://did:plc:alice/social.craftsky.feed.post/root',
          'previousUri': 'at://did:plc:alice/social.craftsky.feed.post/earlier',
        }),
        updateProjectSnapshot: const Project(
          common: ProjectCommon(
            craftType: 'social.craftsky.feed.defs#knitting',
            title: 'Original name',
            extraFields: {'futureOption': 'kept'},
          ),
        ),
      ),
      schedule: const DraftScheduleIntent.now(),
      media: const [],
    );

    final restored =
        DraftManifestCodec.decode(DraftManifestCodec.encode(draft)).content
            as ProjectDraftContent;
    expect(restored.projectUpdateSource!.previousPost.rkey.value, 'earlier');
    expect(restored.projectUpdateSource!.makeUri.value, endsWith('/root'));
    expect(restored.knownProjectFieldValues['title'], 'Working name');
    expect(restored.blueskyCaption, '');
    expect(restored.updateProjectSnapshot!.common.title, 'Original name');
    expect(restored.updateProjectSnapshot!.common.extraFields, {
      'futureOption': 'kept',
    });
  });

  test('rejects manifests with nine images', () {
    final manifest = jsonDecode(
      DraftManifestCodec.encode(_emptyDraft()),
    ) as Map<String, Object?>;
    manifest['media'] = [
      for (var index = 0; index < 9; index++)
        {
          ..._validMediaMap(order: index),
          'mediaId':
              '00000000-0000-4000-8000-'
              '${(index + 1).toString().padLeft(12, '0')}',
          'storageFileName': 'image-$index.jpg',
        },
    ];
    expect(
      () => DraftManifestCodec.decode(jsonEncode(manifest)),
      throwsA(
        isA<DraftManifestException>().having(
          (error) => error.reason,
          'reason',
          DraftManifestFailureReason.invalidMedia,
        ),
      ),
    );
  });

  test('UT-019 draft manifest excludes preview and video session state', () {
    final draft = LocalPostDraft(
      id: '00000000-0000-4000-8000-000000000001',
      owner: AccountKey('did:plc:alice'),
      kind: LocalPostDraftKind.standard,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      content: const StandardDraftContent(
        text: 'Keep https://source.example/pattern in ordinary text',
        languages: ['en'],
      ),
      schedule: const DraftScheduleIntent.now(),
      media: const [],
    );

    final encoded = DraftManifestCodec.encode(draft);
    final map = jsonDecode(encoded) as Map<String, dynamic>;
    final keys = _allKeys(map).toSet();

    for (final forbidden in {
      'external',
      'preview',
      'previewCache',
      'selectedIdentity',
      'dismissed',
      'suppressed',
      'authorization',
      'authorizationHeader',
      'serviceToken',
      'token',
      'jobId',
    }) {
      expect(keys, isNot(contains(forbidden)));
    }
    expect(encoded, contains('https://source.example/pattern'));
  });

  test('round-trips every version 1 standard draft field', () {
    final draft = LocalPostDraft(
      id: '00000000-0000-4000-8000-000000000001',
      owner: AccountKey('did:plc:alice'),
      kind: LocalPostDraftKind.standard,
      createdAt: DateTime.utc(2026, 8, 1, 10),
      updatedAt: DateTime.utc(2026, 8, 2, 11, 30),
      content: const StandardDraftContent(
        text: 'A private draft',
        languages: ['en', 'cy'],
        sponsored: true,
      ),
      schedule: DraftScheduleIntent.later(
        scheduledAtUtc: DateTime.utc(2026, 8, 4, 18),
        savedOffsetMinutes: 60,
      ),
      media: const [
        DraftMediaDescriptor(
          mediaId: '00000000-0000-4000-8000-000000000002',
          storageRevision: '00000000-0000-4000-8000-000000000003',
          storageFileName:
              '00000000-0000-4000-8000-000000000002-'
              '00000000-0000-4000-8000-000000000003.jpg',
          displayFileName: 'swatch.jpg',
          mimeType: 'image/jpeg',
          byteLength: 1234,
          sha256:
              '0123456789abcdef0123456789abcdef'
              '0123456789abcdef0123456789abcdef',
          width: 800,
          height: 600,
          altText: 'Blue knitted swatch',
          order: 0,
        ),
      ],
    );

    final encoded = DraftManifestCodec.encode(draft);
    final decoded = DraftManifestCodec.decode(encoded);

    expect(decoded.id, draft.id);
    expect(decoded.owner, draft.owner);
    expect(decoded.kind, LocalPostDraftKind.standard);
    expect(decoded.createdAt, draft.createdAt);
    expect(decoded.updatedAt, draft.updatedAt);
    expect(decoded.content, isA<StandardDraftContent>());
    expect((decoded.content as StandardDraftContent).text, 'A private draft');
    expect(
      (decoded.content as StandardDraftContent).languages,
      ['en', 'cy'],
    );
    expect((decoded.content as StandardDraftContent).sponsored, isTrue);
    expect(decoded.schedule.choice, DraftScheduleChoice.later);
    expect(decoded.schedule.scheduledAtUtc, DateTime.utc(2026, 8, 4, 18));
    expect(decoded.schedule.savedOffsetMinutes, 60);
    expect(decoded.media, hasLength(1));
    expect(decoded.media.single.mediaId, draft.media.single.mediaId);
    expect(
      decoded.media.single.storageFileName,
      draft.media.single.storageFileName,
    );
    expect(decoded.media.single.altText, 'Blue knitted swatch');
  });

  test('round-trips whitelisted incomplete project fields', () {
    final draft = LocalPostDraft(
      id: '00000000-0000-4000-8000-000000000011',
      owner: AccountKey('did:plc:alice'),
      kind: LocalPostDraftKind.project,
      createdAt: DateTime.utc(2026, 8),
      updatedAt: DateTime.utc(2026, 8, 2),
      content: const ProjectDraftContent(
        body: 'Work in progress',
        challengeSlug: 'stitch-2027',
        collectionKeys: ['3kabcde234567'],
        languages: ['en'],
        knownProjectFieldValues: {
          'title': 'Blue jumper',
          'materials': [
            {'text': 'Wool'},
          ],
          'unfinishedOptionalValue': null,
        },
        sponsored: true,
      ),
      schedule: const DraftScheduleIntent.now(),
      media: const [],
    );

    final decoded = DraftManifestCodec.decode(DraftManifestCodec.encode(draft));

    expect(decoded.kind, LocalPostDraftKind.project);
    final content = decoded.content as ProjectDraftContent;
    expect(content.body, 'Work in progress');
    expect(content.languages, ['en']);
    expect(content.sponsored, isTrue);
    expect(content.challengeSlug, 'stitch-2027');
    expect(content.collectionKeys, ['3kabcde234567']);
    expect(content.knownProjectFieldValues['title'], 'Blue jumper');
    expect(content.knownProjectFieldValues['materials'], [
      {'text': 'Wool'},
    ]);
    expect(
      content.knownProjectFieldValues,
      contains('unfinishedOptionalValue'),
    );
  });

  test('defaults sponsorship to false when reading an older draft', () {
    final manifest = jsonDecode(
      DraftManifestCodec.encode(_emptyDraft()),
    ) as Map<String, Object?>;
    (manifest['content']! as Map<String, Object?>).remove('sponsored');

    final decoded = DraftManifestCodec.decode(jsonEncode(manifest));

    expect((decoded.content as StandardDraftContent).sponsored, isFalse);
  });

  test('rejects a future schema with a content-free typed error', () {
    final source = jsonEncode({
      'schemaVersion': 2,
      'id': '00000000-0000-4000-8000-000000000001',
      'owner': 'did:plc:private-owner-canary',
      'privateCanary': 'do-not-report-this-content',
    });

    expect(
      () => DraftManifestCodec.decode(source),
      throwsA(
        isA<DraftManifestException>()
            .having(
              (error) => error.reason,
              'reason',
              DraftManifestFailureReason.unsupportedVersion,
            )
            .having(
              (error) => error.toString(),
              'safe output',
              'DraftManifestException(unsupportedVersion)',
            ),
      ),
    );
  });

  test('validates persisted media before returning a draft', () {
    final manifest = jsonDecode(
      DraftManifestCodec.encode(_emptyDraft()),
    ) as Map<String, Object?>;
    manifest['media'] = [
      {
        'mediaId': '00000000-0000-4000-8000-000000000002',
        'storageRevision': '00000000-0000-4000-8000-000000000003',
        'storageFileName': '../private-canary.jpg',
        'displayFileName': 'swatch.jpg',
        'mimeType': 'image/jpeg',
        'byteLength': 1234,
        'sha256':
            '0123456789abcdef0123456789abcdef'
            '0123456789abcdef0123456789abcdef',
        'width': 800,
        'height': 600,
        'altText': 'private alt canary',
        'order': 0,
      },
    ];

    expect(
      () => DraftManifestCodec.decode(jsonEncode(manifest)),
      throwsA(
        isA<DraftManifestException>().having(
          (error) => error.reason,
          'reason',
          DraftManifestFailureReason.invalidMedia,
        ),
      ),
    );
  });

  test('rejects duplicate media identities in a manifest', () {
    final manifest = jsonDecode(
      DraftManifestCodec.encode(_emptyDraft()),
    ) as Map<String, Object?>;
    manifest['media'] = [
      _validMediaMap(order: 0),
      _validMediaMap(order: 1),
    ];

    expect(
      () => DraftManifestCodec.decode(jsonEncode(manifest)),
      throwsA(
        isA<DraftManifestException>().having(
          (error) => error.reason,
          'reason',
          DraftManifestFailureReason.invalidMedia,
        ),
      ),
    );
  });

  test('validates media before writing a manifest', () {
    final draft = LocalPostDraft(
      id: '00000000-0000-4000-8000-000000000001',
      owner: AccountKey('did:plc:alice'),
      kind: LocalPostDraftKind.standard,
      createdAt: DateTime.utc(2026, 8),
      updatedAt: DateTime.utc(2026, 8, 2),
      content: const StandardDraftContent(text: '', languages: ['en']),
      schedule: const DraftScheduleIntent.now(),
      media: const [
        DraftMediaDescriptor(
          mediaId: '00000000-0000-4000-8000-000000000002',
          storageRevision: '00000000-0000-4000-8000-000000000003',
          storageFileName: '../outside.jpg',
          displayFileName: 'swatch.jpg',
          mimeType: 'image/jpeg',
          byteLength: 1234,
          sha256:
              '0123456789abcdef0123456789abcdef'
              '0123456789abcdef0123456789abcdef',
          width: 800,
          height: 600,
          altText: '',
          order: 0,
        ),
      ],
    );

    expect(
      () => DraftManifestCodec.encode(draft),
      throwsA(isA<DraftManifestException>()),
    );
  });
}

Iterable<String> _allKeys(Object? value) sync* {
  if (value is Map<String, dynamic>) {
    for (final entry in value.entries) {
      yield entry.key;
      yield* _allKeys(entry.value);
    }
  } else if (value is List<dynamic>) {
    for (final item in value) {
      yield* _allKeys(item);
    }
  }
}

LocalPostDraft _emptyDraft() => LocalPostDraft(
  id: '00000000-0000-4000-8000-000000000001',
  owner: AccountKey('did:plc:alice'),
  kind: LocalPostDraftKind.standard,
  createdAt: DateTime.utc(2026, 8, 1, 10),
  updatedAt: DateTime.utc(2026, 8, 2, 11, 30),
  content: const StandardDraftContent(text: '', languages: ['en']),
  schedule: const DraftScheduleIntent.now(),
  media: const [],
);

Map<String, Object?> _validMediaMap({required int order}) => {
  'mediaId': '00000000-0000-4000-8000-000000000002',
  'storageRevision': '00000000-0000-4000-8000-000000000003',
  'storageFileName':
      '00000000-0000-4000-8000-000000000002-'
      '00000000-0000-4000-8000-000000000003.jpg',
  'displayFileName': 'swatch.jpg',
  'mimeType': 'image/jpeg',
  'byteLength': 1234,
  'sha256':
      '0123456789abcdef0123456789abcdef'
      '0123456789abcdef0123456789abcdef',
  'width': 800,
  'height': 600,
  'altText': 'Blue knitted swatch',
  'order': order,
};
