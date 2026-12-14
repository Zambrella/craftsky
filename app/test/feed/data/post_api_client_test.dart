import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/feed/data/api_post_repository.dart';
import 'package:craftsky_app/feed/data/post_api_client.dart';
import 'package:craftsky_app/feed/models/bluesky_cross_post.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/models/instagram_post_import_source.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_edit.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/moderation/models/report_result.dart';
import 'package:craftsky_app/moderation/models/report_submission.dart';
import 'package:craftsky_app/profile/models/profile_account_page.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/api/providers/error_mapping_interceptor.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

void main() {
  setUpAll(initializeMappers);

  final aliceDid = Did.parse('did:plc:alice');
  final bobDid = Did.parse('did:plc:bob');
  final postRkey = RecordKey.parse('3lf2abc');
  final missingRkey = RecordKey.parse('missing');
  const createLangs = ['en'];
  const createOperationKey = '018f4d5c-7a61-7d40-a1a2-555555555555';

  Dio buildDio() {
    return Dio(BaseOptions(baseUrl: 'https://appview.example.com'))
      ..interceptors.add(const ErrorMappingInterceptor());
  }

  Map<String, dynamic> samplePost({
    String text = 'hello',
    List<String> langs = createLangs,
  }) {
    return {
      'uri': 'at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
      'cid': 'bafy123',
      'rkey': '3lf2abc',
      'text': text,
      'langs': langs,
      'tags': <String>[],
      'likeCount': 2,
      'repostCount': 1,
      'replyCount': 3,
      'viewerHasLiked': true,
      'viewerHasReposted': false,
      'viewerHasSaved': false,
      'sponsored': false,
      'viewerHasReplied': true,
      'createdAt': '2026-05-04T18:23:45.000Z',
      'indexedAt': '2026-05-04T18:23:47.000Z',
      'author': {'did': 'did:plc:alice', 'handle': 'alice.craftsky.social'},
    };
  }

  Project commonOnlyProject() {
    return const Project(
      common: ProjectCommon(craftType: 'social.craftsky.feed.defs#embroidery'),
    );
  }

  test('UT-009 accepted pending edit preserves concrete precondition and '
      'operation key', () async {
    final dio = buildDio();
    DioAdapter(dio: dio).onPatch(
      '/v1/posts/did:plc:alice/3lf2abc',
      (server) => server.reply(200, {
        'post': null,
        'changed': true,
        'acceptedCid': 'bafyaccepted',
        'editedAt': '2026-10-26T12:00:00Z',
        'observationCid': 'bafyobservedhead',
        'observationRevision': '3aaaaaaaaaaa3',
      }),
      data: {
        'changes': {'text': 'Updated caption'},
      },
      headers: {'If-Match': 'bafybase', 'Idempotency-Key': createOperationKey},
    );
    final result = await ApiPostRepository(PostApiClient(dio)).edit(
      aliceDid,
      postRkey,
      changes: PostEditChanges({'text': 'Updated caption'}),
      expectedCid: 'bafybase',
      operationKey: createOperationKey,
    );
    expect(result.post, isNull);
    expect(result.changed, isTrue);
    expect(result.acceptedCid.toString(), 'bafyaccepted');
    expect(result.recordRevision, isNull);
    expect(result.observationRevision, '3aaaaaaaaaaa3');
  });

  test(
    'UT-009 owner edit seed keeps base version and editable values',
    () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/posts/did:plc:alice/3lf2abc/edit',
        (server) => server.reply(200, {
          'post': samplePost(),
          'baseCid': 'bafy123',
          'recordRevision': '3aaaaaaaaaaa2',
          'editable': {
            'text': 'hello',
            'sponsored': false,
            'langs': ['en'],
          },
        }),
      );
      final seed = await PostApiClient(dio).getPostEdit(aliceDid, postRkey);
      expect(seed.baseCid.toString(), 'bafy123');
      expect(seed.recordRevision, '3aaaaaaaaaaa2');
      expect(seed.editable['text'], 'hello');
      expect(seed.post.likeCount, 2);
      expect(() => seed.editable['text'] = 'mutated', throwsUnsupportedError);
    },
  );

  group('PostApiClient.createPost', () {
    test('only known failure reasons change the Bluesky outcome', () {
      for (final (status, reason, expected) in [
        (
          'failed',
          'permission_required',
          BlueskyCrossPostOutcome.permissionRequired,
        ),
        (
          'failed',
          'project_restricted',
          BlueskyCrossPostOutcome.projectRestricted,
        ),
        ('failed', 'unknown', BlueskyCrossPostOutcome.failed),
        (
          'unconfirmed',
          'project_restricted',
          BlueskyCrossPostOutcome.unconfirmed,
        ),
      ]) {
        expect(
          BlueskyCrossPostOutcome.fromResponse({
            'status': status,
            'reason': reason,
          }),
          expected,
        );
      }
    });

    test('accepts CraftSky and decodes a separate Bluesky failure', () async {
      final dio = buildDio();
      final project = commonOnlyProject();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, {
          ...samplePost(),
          'blueskyCrossPost': {'status': 'failed'},
        }),
        data: {
          'text': 'hello',
          'langs': createLangs,
          'sponsored': false,
          'project': project.toCreateMap(),
          'blueskyCrossPost': {'text': ''},
        },
      );
      BlueskyCrossPostOutcome? outcome;
      final post = await PostApiClient(dio).createPost(
        text: 'hello',
        langs: createLangs,
        sponsored: false,
        operationKey: createOperationKey,
        project: project,
        blueskyCrossPost: const BlueskyCrossPostRequest(text: ''),
        onBlueskyOutcome: (value) => outcome = value,
      );
      expect(post.text, 'hello');
      expect(outcome, BlueskyCrossPostOutcome.failed);
    });

    test('keeps an undecodable accepted create response unresolved', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, null),
        data: {'text': 'hi', 'langs': createLangs, 'sponsored': false},
      );
      await expectLater(
        PostApiClient(dio).createPost(
          operationKey: createOperationKey,
          text: 'hi',
          langs: createLangs,
          sponsored: false,
        ),
        throwsA(isA<PdsMutationAmbiguousException>()),
      );
    });

    test(
      'keeps a dropped create response unresolved for same-key retry',
      () async {
        final dio = buildDio();
        final sentKeys = <Object?>[];
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              sentKeys.add(options.headers['Idempotency-Key']);
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.receiveTimeout,
                ),
              );
            },
          ),
        );
        final client = PostApiClient(dio);
        for (var attempt = 0; attempt < 2; attempt++) {
          await expectLater(
            client.createPost(
              operationKey: createOperationKey,
              text: 'hi',
              langs: createLangs,
              sponsored: false,
            ),
            throwsA(isA<PdsMutationAmbiguousException>()),
          );
        }
        expect(sentKeys, [createOperationKey, createOperationKey]);
      },
    );

    test('sends operation key and surfaces exact ambiguity response', () async {
      final dio = buildDio();
      RequestOptions? captured;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            captured = options;
            handler.next(options);
          },
        ),
      );
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(
          202,
          {'status': 'ambiguous'},
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'Retry-After': ['2'],
          },
        ),
        data: {'text': 'hi', 'langs': createLangs, 'sponsored': false},
      );

      await expectLater(
        () => PostApiClient(dio).createPost(
          operationKey: createOperationKey,
          text: 'hi',
          langs: createLangs,
          sponsored: false,
        ),
        throwsA(
          isA<PdsMutationAmbiguousException>().having(
            (error) => error.retryAfterSeconds,
            'retryAfterSeconds',
            2,
          ),
        ),
      );
      expect(
        captured?.headers['Idempotency-Key'],
        createOperationKey,
      );
    });

    test('POSTs /v1/posts with text body and parses response', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'hi')),
        data: {'text': 'hi', 'langs': createLangs, 'sponsored': true},
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'hi',
            langs: createLangs,
            sponsored: true,
          );
      expect(post.text, 'hi');
      expect(post.rkey, '3lf2abc');
      expect(post.viewerHasReplied, isTrue);
    });

    test(
      'sends the private Instagram source with the original timestamp',
      () async {
        final dio = buildDio();
        const fingerprint = 'abcdef0123456789abcdef0123456789';
        const createdAt = '2021-08-04T12:00:00.000Z';
        DioAdapter(dio: dio).onPost(
          '/v1/posts',
          (server) => server.reply(201, {
            ...samplePost(text: 'Imported caption'),
            'createdAt': createdAt,
            'externalImport': {'source': 'instagram'},
          }),
          data: {
            'text': 'Imported caption',
            'langs': createLangs,
            'sponsored': false,
            'instagramImport': {
              'sourceKey': fingerprint,
              'createdAt': createdAt,
            },
          },
        );

        final post = await PostApiClient(dio).createPost(
          operationKey: createOperationKey,
          text: 'Imported caption',
          langs: createLangs,
          sponsored: false,
          instagramImport: InstagramPostImportSource(
            sourceKey: fingerprint,
            createdAt: DateTime.parse(createdAt),
          ),
        );
        expect(post.createdAt, DateTime.parse(createdAt));
        expect(post.externalImport?.source, 'instagram');
      },
    );

    test('omits reply for top-level posts', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'top-level')),
        data: {'text': 'top-level', 'langs': createLangs, 'sponsored': false},
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'top-level',
            langs: createLangs,
            sponsored: false,
          );
      expect(post.text, 'top-level');
    });

    test('includes facets in create body when provided', () async {
      final dio = buildDio();
      final facets = [
        {
          'index': {'byteStart': 0, 'byteEnd': 6},
          'features': [
            {r'$type': 'app.bsky.richtext.facet#tag', 'tag': 'Mending'},
          ],
        },
      ];
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: '#Mending')),
        data: {
          'text': '#Mending',
          'langs': createLangs,
          'sponsored': false,
          'facets': facets,
        },
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: '#Mending',
            langs: createLangs,
            sponsored: false,
            facets: facets,
          );

      expect(post.text, '#Mending');
    });

    test('includes quote embed in create body when provided', () async {
      final dio = buildDio();
      final quote = PostRef(
        uri: 'at://did:plc:bob/social.craftsky.feed.post/target',
        cid: 'bafy_target',
      );
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'quote commentary')),
        data: {
          'text': 'quote commentary',
          'langs': createLangs,
          'sponsored': false,
          'embed': {
            'quote': {
              'uri': 'at://did:plc:bob/social.craftsky.feed.post/target',
              'cid': 'bafy_target',
            },
          },
        },
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'quote commentary',
            langs: createLangs,
            sponsored: false,
            quote: quote,
          );

      expect(post.text, 'quote commentary');
    });

    test('includes chosen quote image CID in create body', () async {
      final dio = buildDio();
      final quote = PostRef(
        uri: 'at://did:plc:bob/social.craftsky.feed.post/target',
        cid: 'bafy_target',
      );
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'quote commentary')),
        data: {
          'text': 'quote commentary',
          'langs': createLangs,
          'sponsored': false,
          'embed': {
            'imageCid': 'selected-image',
            'quote': {
              'uri': 'at://did:plc:bob/social.craftsky.feed.post/target',
              'cid': 'bafy_target',
            },
          },
        },
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'quote commentary',
            langs: createLangs,
            sponsored: false,
            quote: quote,
            quoteImageCid: 'selected-image',
          );

      expect(post.text, 'quote commentary');
    });

    test('sends nested root and parent refs when reply is provided', () async {
      final dio = buildDio();
      final reply = PostReply(
        root: PostRef(
          uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
          cid: 'bafy_root',
        ),
        parent: PostRef(
          uri: 'at://did:plc:bob/social.craftsky.feed.post/parent',
          cid: 'bafy_parent',
        ),
      );
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'reply')),
        data: {
          'text': 'reply',
          'langs': createLangs,
          'sponsored': false,
          'reply': {
            'root': {
              'uri': 'at://did:plc:alice/social.craftsky.feed.post/root',
              'cid': 'bafy_root',
            },
            'parent': {
              'uri': 'at://did:plc:bob/social.craftsky.feed.post/parent',
              'cid': 'bafy_parent',
            },
          },
        },
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'reply',
            langs: createLangs,
            sponsored: false,
            reply: reply,
          );
      expect(post.text, 'reply');
    });

    test(
      'serializes top-level images[] with image, alt, and aspectRatio',
      () async {
        final dio = buildDio();
        DioAdapter(dio: dio).onPost(
          '/v1/posts',
          (server) => server.reply(201, samplePost(text: 'with images')),
          data: {
            'text': 'with images',
            'langs': createLangs,
            'sponsored': false,
            'images': [
              {
                'image': {
                  r'$type': 'blob',
                  'ref': {r'$link': 'bafkimage1'},
                  'mimeType': 'image/jpeg',
                  'size': 253496,
                },
                'alt': 'Blue shawl on a blocking mat',
                'aspectRatio': {'width': 4, 'height': 5},
              },
              {
                'image': {
                  r'$type': 'blob',
                  'ref': {r'$link': 'bafkimage2'},
                  'mimeType': 'image/png',
                  'size': 183122,
                },
                'alt': 'Close-up of the stitch texture',
              },
            ],
          },
        );

        final post = await PostApiClient(dio).createPost(
          operationKey: createOperationKey,
          text: 'with images',
          langs: createLangs,
          sponsored: false,
          images: [
            const CreatePostImage(
              blob: CreatePostBlob(
                ref: CreatePostBlobRef(link: 'bafkimage1'),
                mimeType: 'image/jpeg',
                size: 253496,
              ),
              alt: 'Blue shawl on a blocking mat',
              aspectRatio: CreatePostImageAspectRatio(
                width: 4,
                height: 5,
              ),
            ),
            const CreatePostImage(
              blob: CreatePostBlob(
                ref: CreatePostBlobRef(link: 'bafkimage2'),
                mimeType: 'image/png',
                size: 183122,
              ),
              alt: 'Close-up of the stitch texture',
            ),
          ],
        );

        expect(post.text, 'with images');
      },
    );

    test('omits empty image alt from create payload', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'with image')),
        data: {
          'text': 'with image',
          'langs': createLangs,
          'sponsored': false,
          'images': [
            {
              'image': {
                r'$type': 'blob',
                'ref': {r'$link': 'bafkimage1'},
                'mimeType': 'image/jpeg',
                'size': 253496,
              },
            },
          ],
        },
      );

      final post = await PostApiClient(dio).createPost(
        operationKey: createOperationKey,
        text: 'with image',
        langs: createLangs,
        sponsored: false,
        images: [
          const CreatePostImage(
            blob: CreatePostBlob(
              ref: CreatePostBlobRef(link: 'bafkimage1'),
              mimeType: 'image/jpeg',
              size: 253496,
            ),
          ),
        ],
      );

      expect(post.text, 'with image');
    });

    test('422 validation_failed surfaces as ApiBadRequest', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(422, {'error': 'validation_failed'}),
        data: {'text': '', 'langs': createLangs, 'sponsored': false},
      );

      await expectLater(
        () =>
            PostApiClient(
              dio,
            ).createPost(
              operationKey: createOperationKey,
              text: '',
              langs: createLangs,
              sponsored: false,
            ),
        throwsA(
          isA<ApiBadRequest>().having(
            (e) => e.code,
            'code',
            'validation_failed',
          ),
        ),
      );
    });

    test('preserves provided image order in create payload', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'ordered images')),
        data: {
          'text': 'ordered images',
          'langs': createLangs,
          'sponsored': false,
          'images': [
            {
              'image': {
                r'$type': 'blob',
                'ref': {r'$link': 'bafkimageB'},
                'mimeType': 'image/png',
                'size': 444,
              },
              'alt': 'second selected, first in composer now',
            },
            {
              'image': {
                r'$type': 'blob',
                'ref': {r'$link': 'bafkimageA'},
                'mimeType': 'image/jpeg',
                'size': 333,
              },
              'alt': 'first selected, moved second',
              'aspectRatio': {'width': 1, 'height': 1},
            },
          ],
        },
      );

      final post = await PostApiClient(dio).createPost(
        operationKey: createOperationKey,
        text: 'ordered images',
        langs: createLangs,
        sponsored: false,
        images: [
          const CreatePostImage(
            blob: CreatePostBlob(
              ref: CreatePostBlobRef(link: 'bafkimageB'),
              mimeType: 'image/png',
              size: 444,
            ),
            alt: 'second selected, first in composer now',
          ),
          const CreatePostImage(
            blob: CreatePostBlob(
              ref: CreatePostBlobRef(link: 'bafkimageA'),
              mimeType: 'image/jpeg',
              size: 333,
            ),
            alt: 'first selected, moved second',
            aspectRatio: CreatePostImageAspectRatio(width: 1, height: 1),
          ),
        ],
      );

      expect(post.text, 'ordered images');
    });

    test('IT-001 sends project JSON for top-level project creates', () async {
      final dio = buildDio();
      final project = commonOnlyProject();
      final response = samplePost(text: 'project')
        ..['project'] = project.toMap();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, response),
        data: {
          'text': 'project',
          'langs': createLangs,
          'sponsored': false,
          'project': project.toCreateMap(),
        },
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'project',
            langs: createLangs,
            sponsored: false,
            project: project,
          );

      expect(post.text, 'project');
      expect(
        post.project?.common.craftType,
        'social.craftsky.feed.defs#embroidery',
      );
    });

    test('REG-002 omits project from general create bodies', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(201, samplePost(text: 'plain')),
        data: {'text': 'plain', 'langs': createLangs, 'sponsored': false},
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'plain',
            langs: createLangs,
            sponsored: false,
          );

      expect(post.project, isNull);
    });

    test('IT-002 fails fast for project-plus-reply before HTTP', () async {
      final dio = buildDio();
      final reply = PostReply(
        root: PostRef(
          uri: 'at://did:plc:alice/social.craftsky.feed.post/root',
          cid: 'bafy_root',
        ),
        parent: PostRef(
          uri: 'at://did:plc:alice/social.craftsky.feed.post/parent',
          cid: 'bafy_parent',
        ),
      );

      await expectLater(
        () =>
            PostApiClient(
              dio,
            ).createPost(
              operationKey: createOperationKey,
              text: 'invalid',
              langs: createLangs,
              sponsored: false,
              project: commonOnlyProject(),
              reply: reply,
            ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('UT-015 sends ordered language tags in the create envelope', () async {
      final dio = buildDio();
      const langs = ['fr', 'en-GB', 'cy'];
      DioAdapter(dio: dio).onPost(
        '/v1/posts',
        (server) => server.reply(
          201,
          samplePost(text: 'bonjour', langs: langs),
        ),
        data: {'text': 'bonjour', 'langs': langs, 'sponsored': false},
      );

      final post =
          await PostApiClient(
            dio,
          ).createPost(
            operationKey: createOperationKey,
            text: 'bonjour',
            langs: langs,
            sponsored: false,
          );

      expect(post.langs, langs);
    });
  });

  group('PostApiClient.getPost', () {
    test('GETs /v1/posts/{did}/{rkey} and parses', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/posts/did:plc:alice/3lf2abc',
        (server) => server.reply(200, samplePost()),
      );

      final post = await PostApiClient(dio).getPost(aliceDid, postRkey);
      expect(post.rkey, '3lf2abc');
    });

    test('404 surfaces as ApiBadRequest(post_not_found)', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/posts/did:plc:alice/missing',
        (server) => server.reply(404, {'error': 'post_not_found'}),
      );

      await expectLater(
        () => PostApiClient(dio).getPost(aliceDid, missingRkey),
        throwsA(
          isA<ApiBadRequest>().having((e) => e.code, 'code', 'post_not_found'),
        ),
      );
    });
  });

  group('PostApiClient.deletePost', () {
    test('sends operation key and exact CID guard', () async {
      final dio = buildDio();
      RequestOptions? captured;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            captured = options;
            handler.next(options);
          },
        ),
      );
      DioAdapter(dio: dio).onDelete(
        '/v1/posts/did:plc:alice/3lf2abc',
        (server) => server.reply(204, null),
      );

      await PostApiClient(dio).deletePost(
        aliceDid,
        postRkey,
        operationKey: '018f4d5c-7a61-7d40-a1a2-555555555555',
        expectedCid: 'bafy-current',
      );

      expect(
        captured?.headers,
        containsPair(
          'Idempotency-Key',
          '018f4d5c-7a61-7d40-a1a2-555555555555',
        ),
      );
      expect(captured?.headers, containsPair('If-Match', 'bafy-current'));
    });

    test('surfaces exact ambiguity response', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onDelete(
        '/v1/posts/did:plc:alice/3lf2abc',
        (server) => server.reply(
          202,
          {'status': 'ambiguous'},
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'Retry-After': ['3'],
          },
        ),
      );

      await expectLater(
        () => PostApiClient(dio).deletePost(
          aliceDid,
          postRkey,
          operationKey: '018f4d5c-7a61-7d40-a1a2-555555555555',
          expectedCid: 'bafy-current',
        ),
        throwsA(
          isA<PdsMutationAmbiguousException>().having(
            (error) => error.retryAfterSeconds,
            'retryAfterSeconds',
            3,
          ),
        ),
      );
    });

    test('DELETEs /v1/posts/{did}/{rkey} and returns on 204', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onDelete(
        '/v1/posts/did:plc:alice/3lf2abc',
        (server) => server.reply(204, null),
      );

      await PostApiClient(dio).deletePost(
        aliceDid,
        postRkey,
        operationKey: '018f4d5c-7a61-7d40-a1a2-555555555555',
        expectedCid:
            'bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq',
      );
    });

    test('403 forbidden surfaces as ApiBadRequest', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onDelete(
        '/v1/posts/did:plc:bob/3lf2abc',
        (server) => server.reply(403, {'error': 'forbidden'}),
      );

      await expectLater(
        () => PostApiClient(dio).deletePost(
          bobDid,
          postRkey,
          operationKey: '018f4d5c-7a61-7d40-a1a2-555555555555',
          expectedCid:
              'bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq',
        ),
        throwsA(
          isA<ApiBadRequest>().having((e) => e.code, 'code', 'forbidden'),
        ),
      );
    });
  });

  group('PostApiClient profile pins', () {
    test(
      'IT-015 uses exact bodyless paths and decodes every 200 state',
      () async {
        final dio = buildDio();
        final requests = <RequestOptions>[];
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              handler.next(options);
            },
          ),
        );
        final adapter = DioAdapter(dio: dio);
        const postA = 'at://did:plc:alice/social.craftsky.feed.post/standard-a';
        const postB = 'at://did:plc:alice/social.craftsky.feed.post/standard-b';
        const project =
            'at://did:plc:alice/social.craftsky.feed.post/project-a';
        adapter
          ..onGet(
            '/v1/profiles/me/pins',
            (server) => server.reply(200, {
              'standardPostUri': null,
              'projectPostUri': null,
            }),
          )
          ..onPut(
            '/v1/posts/did:plc:alice/standard-a/pin',
            (server) => server.reply(200, {
              'standardPostUri': postA,
              'projectPostUri': project,
            }),
          )
          ..onPut(
            '/v1/posts/did:plc:alice/standard-b/pin',
            (server) => server.reply(200, {
              'standardPostUri': postB,
              'projectPostUri': project,
            }),
          )
          ..onDelete(
            '/v1/posts/did:plc:alice/standard-a/pin',
            (server) => server.reply(200, {
              'standardPostUri': postB,
              'projectPostUri': project,
            }),
          )
          ..onDelete(
            '/v1/posts/did:plc:alice/standard-b/pin',
            (server) => server.reply(200, {
              'standardPostUri': null,
              'projectPostUri': project,
            }),
          );
        final client = PostApiClient(dio);

        final empty = await client.getProfilePins();
        final first = await client.pinProfilePost(
          aliceDid,
          RecordKey.parse('standard-a'),
        );
        final replacement = await client.pinProfilePost(
          aliceDid,
          RecordKey.parse('standard-b'),
        );
        final staleDelete = await client.unpinProfilePost(
          aliceDid,
          RecordKey.parse('standard-a'),
        );
        final currentDelete = await client.unpinProfilePost(
          aliceDid,
          RecordKey.parse('standard-b'),
        );

        expect(empty, const ProfilePinState());
        expect(first.standardPostUri, postA);
        expect(first.projectPostUri, project);
        expect(replacement.standardPostUri, postB);
        expect(staleDelete.standardPostUri, postB);
        expect(currentDelete.standardPostUri, isNull);
        expect(currentDelete.projectPostUri, project);
        expect(
          requests.map((request) => '${request.method} ${request.path}'),
          [
            'GET /v1/profiles/me/pins',
            'PUT /v1/posts/did:plc:alice/standard-a/pin',
            'PUT /v1/posts/did:plc:alice/standard-b/pin',
            'DELETE /v1/posts/did:plc:alice/standard-a/pin',
            'DELETE /v1/posts/did:plc:alice/standard-b/pin',
          ],
        );
        expect(
          requests.where((request) => request.method != 'GET'),
          everyElement(
            isA<RequestOptions>().having(
              (request) => request.data,
              'body',
              isNull,
            ),
          ),
        );
      },
    );

    test('IT-015 maps pin failures through the shared API path', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPut(
        '/v1/posts/did:plc:alice/missing/pin',
        (server) => server.reply(404, {
          'error': 'post_not_found',
          'message': 'Post not found',
          'requestId': 'f0000000-0000-4000-8000-000000000005',
        }),
      );

      await expectLater(
        () => PostApiClient(dio).pinProfilePost(
          aliceDid,
          RecordKey.parse('missing'),
        ),
        throwsA(
          isA<ApiBadRequest>()
              .having((error) => error.code, 'code', 'post_not_found')
              .having(
                (error) => error.details.requestId,
                'requestId',
                'f0000000-0000-4000-8000-000000000005',
              ),
        ),
      );
    });

    test('UT-009 preserves pin error diagnostics with safe 5xx text', () async {
      final cases =
          <
            ({
              int status,
              String code,
              String serverMessage,
              String rkey,
            })
          >[
            (
              status: 403,
              code: 'forbidden',
              serverMessage: "cannot pin another member's post",
              rkey: 'forbidden',
            ),
            (
              status: 404,
              code: 'post_not_found',
              serverMessage: 'post not found',
              rkey: 'missing',
            ),
            (
              status: 422,
              code: 'pin_not_allowed',
              serverMessage: 'post cannot be pinned',
              rkey: 'reply',
            ),
          ];

      for (final testCase in cases) {
        final dio = buildDio();
        DioAdapter(dio: dio).onPut(
          '/v1/posts/did:plc:alice/${testCase.rkey}/pin',
          (server) => server.reply(testCase.status, {
            'error': testCase.code,
            'message': testCase.serverMessage,
            'requestId': 'f0000000-0000-4000-8000-000000000009',
          }),
        );

        final error = await _captureApiException(
          () => PostApiClient(dio).pinProfilePost(
            aliceDid,
            RecordKey.parse(testCase.rkey),
          ),
        );

        expect(error, isA<ApiBadRequest>());
        expect((error as ApiBadRequest).code, testCase.code);
        expect(error.message, testCase.code);
        expect(error.details.statusCode, testCase.status);
        expect(error.details.appViewError, testCase.code);

        expect(error.details.requestId, 'f0000000-0000-4000-8000-000000000009');
        expect(error.details.method, 'PUT');
      }

      final cursorDio = buildDio();
      DioAdapter(dio: cursorDio).onGet(
        '/v1/profiles/@alice.craftsky.social/posts',
        (server) => server.reply(400, {
          'error': 'invalid_cursor',
          'message': 'cursor could not be decoded',
          'requestId': 'f0000000-0000-4000-8000-000000000007',
        }),
        queryParameters: {'cursor': 'stale'},
      );
      final cursorError = await _captureApiException(
        () => PostApiClient(
          cursorDio,
        ).listPostsByAuthor('alice.craftsky.social', cursor: 'stale'),
      );
      expect(cursorError, isA<ApiBadRequest>());
      expect((cursorError as ApiBadRequest).code, 'invalid_cursor');
      expect(cursorError.message, 'invalid_cursor');
      expect(cursorError.details.appViewError, 'invalid_cursor');
      expect(cursorError.details.method, 'GET');

      final internalDio = buildDio();
      DioAdapter(dio: internalDio).onPut(
        '/v1/posts/did:plc:alice/internal/pin',
        (server) => server.reply(500, {
          'error': 'internal_error',
          'message': 'database failed for did:plc:alice',
          'requestId': 'f0000000-0000-4000-8000-000000000006',
        }),
      );
      final internalError = await _captureApiException(
        () => PostApiClient(
          internalDio,
        ).pinProfilePost(aliceDid, RecordKey.parse('internal')),
      );
      expect(internalError, isA<ApiServerError>());
      expect(internalError.message, 'http_500');
      expect(internalError.details.statusCode, 500);
      expect(internalError.details.appViewError, 'internal_error');

      expect(
        internalError.details.requestId,
        'f0000000-0000-4000-8000-000000000006',
      );

      expect(internalError.toString(), isNot(contains('did:plc:alice')));
    });
  });

  group('PostApiClient.listPostsByAuthor', () {
    test('GETs /v1/profiles/@{handleOrDid}/posts (no cursor)', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/profiles/@alice.craftsky.social/posts',
        (server) => server.reply(200, {
          'items': [samplePost()],
          'cursor': 'next-cursor',
        }),
      );

      final page = await PostApiClient(
        dio,
      ).listPostsByAuthor('alice.craftsky.social');
      expect(page.items, hasLength(1));
      expect(page.cursor, 'next-cursor');
    });

    test('passes cursor and limit as query params', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/profiles/@alice.craftsky.social/posts',
        (server) => server.reply(200, {'items': <Map<String, dynamic>>[]}),
        queryParameters: {'cursor': 'c1', 'limit': '50'},
      );

      final page = await PostApiClient(
        dio,
      ).listPostsByAuthor('alice.craftsky.social', cursor: 'c1', limit: 50);
      expect(page.items, isEmpty);
      expect(page.cursor, isNull);
    });
  });

  group('PostApiClient.listProjectsByAuthor', () {
    test('requests the latest pinned project update', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/profiles/@alice.craftsky.social/projects',
        (server) => server.reply(200, {
          'items': [samplePost()..['project'] = commonOnlyProject().toMap()],
          'cursor': 'next-cursor',
        }),
        queryParameters: {'projectPin': 'latest'},
      );

      final page = await PostApiClient(
        dio,
      ).listProjectsByAuthor('alice.craftsky.social');

      expect(page.items, hasLength(1));
      expect(page.items.single.project, isNotNull);
      expect(page.cursor, 'next-cursor');
    });

    test('keeps the project pin opt-in when requesting another page', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/profiles/@alice.craftsky.social/projects',
        (server) => server.reply(200, {'items': <Map<String, dynamic>>[]}),
        queryParameters: {
          'cursor': 'c1',
          'limit': '50',
          'projectPin': 'latest',
        },
      );

      final page = await PostApiClient(dio).listProjectsByAuthor(
        'alice.craftsky.social',
        cursor: 'c1',
        limit: 50,
      );

      expect(page.items, isEmpty);
      expect(page.cursor, isNull);
    });
  });

  test(
    'extended network uses its endpoint, cursor and connection attribution',
    () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/feed/extended-network',
        (server) => server.reply(200, {
          'items': [
            {
              'itemKey': 'post:network',
              'post': samplePost(),
              'followedBy': {
                'did': 'did:plc:bob',
                'handle': 'bob.craftsky.social',
                'displayName': 'Bob',
              },
            },
          ],
          'cursor': 'network-next',
        }),
        queryParameters: {'cursor': 'network-current', 'limit': '20'},
      );
      final page = await ApiPostRepository(PostApiClient(dio))
          .listExtendedNetwork(
            cursor: 'network-current',
            limit: 20,
          );
      expect(page.cursor, 'network-next');
      expect(page.items.single.followedBy?.displayName, 'Bob');
      expect(page.items.single.reason, isNull);
      expect(
        TimelinePageMapper.fromMap(page.toMap()).items.single.followedBy?.did,
        bobDid,
      );
    },
  );

  group('PostApiClient.listTimeline', () {
    test(
      'GETs /v1/feed/timeline with no cursor and parses TimelinePage',
      () async {
        final dio = buildDio();
        DioAdapter(dio: dio).onGet(
          '/v1/feed/timeline',
          (server) => server.reply(200, {
            'items': [
              {
                'itemKey':
                    'post:at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
                'post': samplePost(),
              },
            ],
            'cursor': 'next-cursor',
          }),
        );

        final page = await PostApiClient(dio).listTimeline();

        expect(page.items, hasLength(1));
        expect(page.items.single.itemKey, contains('3lf2abc'));
        expect(page.items.single.post.text, 'hello');
        expect(page.cursor, 'next-cursor');
      },
    );

    test('preserves feed item wrappers and repost reasons', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/feed/timeline',
        (server) => server.reply(200, {
          'items': [
            {
              'itemKey':
                  'post:at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
              'post': samplePost(text: 'wrapped post'),
              'reason': {
                'type': 'repost',
                'by': {
                  'did': 'did:plc:bob',
                  'handle': 'bob.craftsky.social',
                },
                'uri': 'at://did:plc:bob/social.craftsky.feed.repost/r1',
                'cid': 'bafyRepost',
                'createdAt': '2026-05-04T18:22:45.000Z',
                'indexedAt': '2026-05-04T18:22:47.000Z',
              },
            },
          ],
        }),
      );

      final page = await PostApiClient(dio).listTimeline();

      expect(page.items, hasLength(1));
      final item = page.items.single;
      expect(
        item.itemKey,
        'post:at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
      );
      expect(item.post.text, 'wrapped post');
      expect(item.reason?.type, RepostReasonType.repost);
      expect(item.reason?.by.handle, 'bob.craftsky.social');
      expect(
        item.reason?.uri,
        'at://did:plc:bob/social.craftsky.feed.repost/r1',
      );
    });

    test('passes cursor and limit as query params', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/feed/timeline',
        (server) => server.reply(200, {'items': <Map<String, dynamic>>[]}),
        queryParameters: {'cursor': 'opaque:abc', 'limit': '20'},
      );

      final page = await PostApiClient(
        dio,
      ).listTimeline(cursor: 'opaque:abc', limit: 20);

      expect(page.items, isEmpty);
      expect(page.cursor, isNull);
    });

    test('parses an empty page without a cursor', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/feed/timeline',
        (server) => server.reply(200, {'items': <Map<String, dynamic>>[]}),
      );

      final page = await PostApiClient(dio).listTimeline();

      expect(page.items, isEmpty);
      expect(page.cursor, isNull);
    });

    test('maps error envelopes through the shared ApiException path', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/feed/timeline',
        (server) => server.reply(500, {'error': 'timeline_unavailable'}),
      );

      await expectLater(
        () => PostApiClient(dio).listTimeline(),
        throwsA(
          isA<ApiServerError>().having(
            (e) => e.message,
            'message',
            'http_500',
          ),
        ),
      );
    });
  });

  group('PostApiClient.listCommentsByAuthor', () {
    test('GETs /v1/profiles/@{handleOrDid}/comments', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/profiles/@alice.craftsky.social/comments',
        (server) => server.reply(200, {
          'items': [samplePost()],
          'cursor': 'next-cursor',
        }),
      );

      final page = await PostApiClient(
        dio,
      ).listCommentsByAuthor('alice.craftsky.social');
      expect(page.items, hasLength(1));
      expect(page.cursor, 'next-cursor');
    });

    test('passes cursor and limit as query params', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/profiles/@alice.craftsky.social/comments',
        (server) => server.reply(200, {'items': <Map<String, dynamic>>[]}),
        queryParameters: {'cursor': 'c1', 'limit': '50'},
      );

      final page = await PostApiClient(dio).listCommentsByAuthor(
        'alice.craftsky.social',
        cursor: 'c1',
        limit: 50,
      );
      expect(page.items, isEmpty);
      expect(page.cursor, isNull);
    });
  });

  group('PostApiClient.listRepostsByAuthor', () {
    test('GETs /v1/profiles/@{handleOrDid}/reposts with pagination', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/profiles/@alice.craftsky.social/reposts',
        (server) => server.reply(200, {
          'items': [samplePost()],
          'cursor': 'next-cursor',
        }),
        queryParameters: {'cursor': 'c1', 'limit': '25'},
      );

      final page = await PostApiClient(dio).listRepostsByAuthor(
        'alice.craftsky.social',
        cursor: 'c1',
        limit: 25,
      );

      expect(page.items, hasLength(1));
      expect(page.cursor, 'next-cursor');
    });
  });

  group('PostApiClient.listCommentBranchReplies', () {
    test('GETs /v1/posts/{did}/{rkey}/replies with pagination', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onGet(
        '/v1/posts/did:plc:alice/3lf2abc/replies',
        (server) => server.reply(200, {
          'loaded': true,
          'items': [
            {'post': samplePost(text: 'reply'), 'flattened': false},
            {
              'post': samplePost(text: 'nested reply'),
              'flattened': true,
              'replyingTo': {
                'uri': 'at://did:plc:bob/social.craftsky.feed.post/reply',
                'did': 'did:plc:bob',
                'handle': 'bob.craftsky.social',
                'displayName': 'Bob',
              },
            },
          ],
          'cursor': 'next-replies',
        }),
        queryParameters: {'cursor': 'c1', 'limit': '25'},
      );

      final page =
          await PostApiClient(
            dio,
          ).listCommentBranchReplies(
            aliceDid,
            postRkey,
            cursor: 'c1',
            limit: 25,
          );
      expect(page.loaded, isTrue);
      expect(page.items.first.post.text, 'reply');
      expect(page.items.first.flattened, isFalse);
      expect(page.items.last.post.text, 'nested reply');
      expect(page.items.last.flattened, isTrue);
      expect(page.items.last.replyingTo?.handle, 'bob.craftsky.social');
      expect(page.cursor, 'next-replies');
    });
  });

  group('PostApiClient likes and reposts', () {
    final interaction = {
      'uri': 'at://did:plc:viewer/social.craftsky.feed.like/like1',
      'cid': 'bafy_like',
      'rkey': 'like1',
      'subject': {
        'uri': 'at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
        'cid': 'bafy123',
      },
      'createdAt': '2026-05-04T18:25:00.000Z',
    };

    test('POSTs and DELETEs like endpoint', () async {
      final dio = buildDio();
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.next(options);
          },
        ),
      );
      final adapter = DioAdapter(dio: dio)
        ..onPost(
          '/v1/posts/did:plc:alice/3lf2abc/likes',
          (server) => server.reply(201, interaction),
        )
        ..onDelete(
          '/v1/posts/did:plc:alice/3lf2abc/likes',
          (server) => server.reply(204, null),
        );

      final client = PostApiClient(dio);
      const operationKey = '018f47a5-1837-7ad1-8f6d-8e8d2a89c950';
      final like = await client.likePost(
        aliceDid,
        postRkey,
        operationKey: operationKey,
      );
      await client.unlikePost(
        aliceDid,
        postRkey,
        operationKey: operationKey,
      );

      expect(like.rkey, 'like1');
      expect(requests, hasLength(2));
      expect(
        requests.map((request) => request.headers['Idempotency-Key']),
        everyElement(operationKey),
      );
      expect(adapter, isNotNull);
    });

    test('surfaces the exact ambiguous like contract with retry guidance', () {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts/did:plc:alice/3lf2abc/likes',
        (server) => server.reply(
          202,
          {'status': 'ambiguous'},
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'Retry-After': ['4'],
          },
        ),
      );

      expect(
        PostApiClient(dio).likePost(
          aliceDid,
          postRkey,
          operationKey: '018f47a5-1837-7ad1-8f6d-8e8d2a89c950',
        ),
        throwsA(
          isA<PdsMutationAmbiguousException>().having(
            (error) => error.retryAfterSeconds,
            'retryAfterSeconds',
            4,
          ),
        ),
      );
    });

    test('POSTs and DELETEs repost endpoint', () async {
      final dio = buildDio();
      final requests = <RequestOptions>[];
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.next(options);
          },
        ),
      );
      DioAdapter(dio: dio)
        ..onPost(
          '/v1/posts/did:plc:alice/3lf2abc/reposts',
          (server) => server.reply(201, interaction),
        )
        ..onDelete(
          '/v1/posts/did:plc:alice/3lf2abc/reposts',
          (server) => server.reply(204, null),
        );

      final client = PostApiClient(dio);
      const operationKey = '018f47a5-1837-7ad1-8f6d-8e8d2a89c950';
      final repost = await client.repostPost(
        aliceDid,
        postRkey,
        operationKey: operationKey,
      );
      await client.unrepostPost(
        aliceDid,
        postRkey,
        operationKey: operationKey,
      );

      expect(repost.subject.cid, 'bafy123');
      expect(
        requests.map((request) => request.headers['Idempotency-Key']),
        everyElement(operationKey),
      );
    });

    test('surfaces the exact ambiguous repost contract', () {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts/did:plc:alice/3lf2abc/reposts',
        (server) => server.reply(
          202,
          {'status': 'ambiguous'},
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
            'Retry-After': ['3'],
          },
        ),
      );

      expect(
        PostApiClient(dio).repostPost(
          aliceDid,
          postRkey,
          operationKey: '018f47a5-1837-7ad1-8f6d-8e8d2a89c950',
        ),
        throwsA(
          isA<PdsMutationAmbiguousException>().having(
            (error) => error.retryAfterSeconds,
            'retryAfterSeconds',
            3,
          ),
        ),
      );
    });
  });

  group('PostApiClient interaction lists', () {
    Map<String, dynamic> accountPage({String? cursor}) => {
      'items': [
        {
          'did': 'did:plc:bob',
          'handle': 'bob.craftsky.social',
          'displayName': 'Bob',
          'isCraftskyProfile': true,
        },
      ],
      'totalCount': 1,
      'cursor': ?cursor,
    };

    test(
      'UT-005 REG-004 GETs exact encoded /v1 paths and omits optional query '
      'parameters',
      () async {
        final dio = buildDio();
        final requests = <RequestOptions>[];
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              handler.next(options);
            },
          ),
        );
        DioAdapter(dio: dio)
          ..onGet(
            '/v1/posts/did%3Aweb%3Aexample.com%3Aalice/post%3A1/likes',
            (server) => server.reply(200, accountPage(cursor: 'likes-next')),
          )
          ..onGet(
            '/v1/posts/did%3Aweb%3Aexample.com%3Aalice/post%3A1/reposts',
            (server) => server.reply(200, accountPage()),
          )
          ..onGet(
            '/v1/posts/did%3Aweb%3Aexample.com%3Aalice/post%3A1/quotes',
            (server) => server.reply(200, {
              'items': [samplePost(text: 'quoted')],
              'cursor': 'quotes-next',
            }),
          );
        final client = PostApiClient(dio);
        final did = Did.parse('did:web:example.com:alice');
        final rkey = RecordKey.parse('post:1');

        final likes = await client.listLikes(did, rkey);
        final reposts = await client.listReposts(did, rkey);
        final quotes = await client.listQuotes(did, rkey);

        expect(likes, isA<ProfileAccountPage>());
        expect(likes.items.single.displayName, 'Bob');
        expect(likes.totalCount, 1);
        expect(likes.cursor, 'likes-next');
        expect(reposts.cursor, isNull);
        expect(quotes.items.single.text, 'quoted');
        expect(quotes.cursor, 'quotes-next');
        expect(requests, hasLength(3));
        expect(
          requests,
          everyElement(
            isA<RequestOptions>().having(
              (request) => request.method,
              'method',
              'GET',
            ),
          ),
        );
        expect(
          requests.map((request) => request.path),
          [
            '/v1/posts/did%3Aweb%3Aexample.com%3Aalice/post%3A1/likes',
            '/v1/posts/did%3Aweb%3Aexample.com%3Aalice/post%3A1/reposts',
            '/v1/posts/did%3Aweb%3Aexample.com%3Aalice/post%3A1/quotes',
          ],
        );
        expect(
          requests,
          everyElement(
            isA<RequestOptions>()
                .having((request) => request.path, 'path', startsWith('/v1/'))
                .having(
                  (request) => request.queryParameters,
                  'query parameters',
                  isEmpty,
                ),
          ),
        );
      },
    );

    test(
      'IT-009 sends cursor and limit for every list and keeps selected '
      'response identity',
      () async {
        final dio = buildDio();
        final responseDid = Did.parse('did:plc:bob');
        final responseRkey = RecordKey.parse('response:1');
        final query = {'cursor': 'opaque:next', 'limit': '25'};
        DioAdapter(dio: dio)
          ..onGet(
            '/v1/posts/did%3Aplc%3Abob/response%3A1/likes',
            (server) => server.reply(200, accountPage()),
            queryParameters: query,
          )
          ..onGet(
            '/v1/posts/did%3Aplc%3Abob/response%3A1/reposts',
            (server) => server.reply(200, accountPage()),
            queryParameters: query,
          )
          ..onGet(
            '/v1/posts/did%3Aplc%3Abob/response%3A1/quotes',
            (server) => server.reply(200, {'items': <Map<String, dynamic>>[]}),
            queryParameters: query,
          );
        final client = PostApiClient(dio);

        await client.listLikes(
          responseDid,
          responseRkey,
          cursor: 'opaque:next',
          limit: 25,
        );
        await client.listReposts(
          responseDid,
          responseRkey,
          cursor: 'opaque:next',
          limit: 25,
        );
        final quotes = await client.listQuotes(
          responseDid,
          responseRkey,
          cursor: 'opaque:next',
          limit: 25,
        );

        expect(quotes.cursor, isNull);
      },
    );

    test('UT-005 maps invalid_cursor and post_not_found envelopes', () async {
      final invalidCursorDio = buildDio();
      DioAdapter(dio: invalidCursorDio).onGet(
        '/v1/posts/did%3Aplc%3Aalice/3lf2abc/likes',
        (server) => server.reply(400, {
          'error': 'invalid_cursor',
          'message': 'Invalid interaction cursor.',
          'requestId': 'f0000000-0000-4000-8000-000000000007',
        }),
        queryParameters: {'cursor': 'wrong-target'},
      );
      final invalidCursor = await _captureApiException(
        () => PostApiClient(invalidCursorDio).listLikes(
          aliceDid,
          postRkey,
          cursor: 'wrong-target',
        ),
      );

      expect(invalidCursor, isA<ApiBadRequest>());
      expect((invalidCursor as ApiBadRequest).code, 'invalid_cursor');
      expect(invalidCursor.details.statusCode, 400);
      expect(
        invalidCursor.details.requestId,
        'f0000000-0000-4000-8000-000000000007',
      );

      final missingDio = buildDio();
      DioAdapter(dio: missingDio).onGet(
        '/v1/posts/did%3Aplc%3Aalice/missing/quotes',
        (server) => server.reply(404, {
          'error': 'post_not_found',
          'message': 'post not found',
          'requestId': 'f0000000-0000-4000-8000-000000000008',
        }),
      );
      final missing = await _captureApiException(
        () => PostApiClient(missingDio).listQuotes(aliceDid, missingRkey),
      );

      expect(missing, isA<ApiBadRequest>());
      expect((missing as ApiBadRequest).code, 'post_not_found');
      expect(missing.details.statusCode, 404);
      expect(missing.details.requestId, 'f0000000-0000-4000-8000-000000000008');
    });
  });

  group('PostApiClient.reportPost', () {
    test('report wire models use dart mappable serialization', () {
      expect(
        const ReportSubmission(
          reasonType: 'spam',
          details: 'private details',
        ).toMap(),
        {'reasonType': 'spam', 'details': 'private details'},
      );
      expect(
        const ReportSubmission(reasonType: 'other').toMap(),
        {'reasonType': 'other'},
      );

      final result = ReportResultMapper.fromMap({
        'reportId': 'report-post-1',
        'status': 'accepted',
      });
      expect(result.reportId, 'report-post-1');
      expect(result.status, 'accepted');
    });

    test('POSTs report body and parses accepted response', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts/did:plc:alice/3lf2abc/reports',
        (server) => server.reply(201, {
          'reportId': 'report-post-1',
          'status': 'accepted',
        }),
        data: {'reasonType': 'spam', 'details': 'private details'},
      );

      final result = await PostApiClient(dio).reportPost(
        aliceDid,
        postRkey,
        const ReportSubmission(
          reasonType: 'spam',
          details: 'private details',
        ),
      );

      expect(result.reportId, 'report-post-1');
      expect(result.status, 'accepted');
    });

    test('omits details when report details are absent', () async {
      final dio = buildDio();
      DioAdapter(dio: dio).onPost(
        '/v1/posts/did:plc:alice/3lf2abc/reports',
        (server) => server.reply(201, {
          'reportId': 'report-post-2',
          'status': 'accepted',
        }),
        data: {'reasonType': 'other'},
      );

      final result = await PostApiClient(dio).reportPost(
        aliceDid,
        postRkey,
        const ReportSubmission(reasonType: 'other'),
      );

      expect(result.status, 'accepted');
    });
  });
}

Future<ApiException> _captureApiException(
  Future<Object?> Function() action,
) async {
  try {
    await action();
  } on ApiException catch (error) {
    return error;
  }
  throw TestFailure('Expected ApiException');
}
