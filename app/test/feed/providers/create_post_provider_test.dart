import 'dart:async';
import 'dart:io';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/drafts/data/file_local_post_draft_repository.dart';
import 'package:craftsky_app/drafts/data/local_post_draft_repository.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/feed/data/api_post_repository.dart';
import 'package:craftsky_app/feed/data/post_api_client.dart';
import 'package:craftsky_app/feed/models/create_post_external.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/models/create_post_video.dart';
import 'package:craftsky_app/feed/models/instagram_import_publication.dart';
import 'package:craftsky_app/feed/models/instagram_post_import_source.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/providers/create_post_provider.dart';
import 'package:craftsky_app/feed/providers/post_provider.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/providers/timeline_provider.dart';
import 'package:craftsky_app/feed/providers/user_posts_provider.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/providers/user_projects_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/mutations/pds_record_operation_controller.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

import '../../profile/fakes/fake_profile_repository.dart';
import '../../test_support/member_browsing_context.dart';
import '../fakes/fake_post_repository.dart';

final _aliceDid = Did.parse('did:plc:alice');

Map<String, dynamic> _postMap({
  required String rkey,
  String did = 'did:plc:alice',
  String handle = 'alice.craftsky.social',
  PostReply? reply,
  Project? project,
  List<Map<String, dynamic>>? images,
}) => {
  'uri': 'at://$did/social.craftsky.feed.post/$rkey',
  'cid': 'bafy_$rkey',
  'rkey': rkey,
  'text': 'post $rkey',
  'tags': <String>[],
  'likeCount': 0,
  'repostCount': 0,
  'replyCount': 0,
  'viewerHasLiked': false,
  'viewerHasReposted': false,
  'viewerHasSaved': false,
  'sponsored': false,
  'createdAt': '2026-05-04T18:23:45.000Z',
  'indexedAt': '2026-05-04T18:23:47.000Z',
  'author': {'did': did, 'handle': handle},
  if (reply != null) 'reply': reply.toMap(),
  if (project != null) 'project': project.toMap(),
  'images': ?images,
};

Post _post({
  required String rkey,
  String did = 'did:plc:alice',
  String handle = 'alice.craftsky.social',
  PostReply? reply,
  Project? project,
  List<Map<String, dynamic>>? images,
}) => PostMapper.fromMap(
  _postMap(
    rkey: rkey,
    did: did,
    handle: handle,
    reply: reply,
    project: project,
    images: images,
  ),
);

TimelinePage _timelinePage(List<Post> posts, {String? cursor}) => TimelinePage(
  items: [
    for (final post in posts)
      TimelineItem(itemKey: 'post:${post.uri}', post: post),
  ],
  cursor: cursor,
);

const _project = Project(
  common: ProjectCommon(craftType: 'social.craftsky.feed.defs#embroidery'),
);
const _langs = ['en'];

void main() {
  setUpAll(initializeMappers);

  group('CreatePost', () {
    for (final kind in ['standard', 'project', 'reply', 'failure']) {
      test('$kind publication updates only eligible profile stats', () async {
        final baseline = Profile(
          did: _aliceDid.value,
          handle: 'alice.test',
          crafts: const [],
          postCount: 4,
          postsLast7Days: 2,
          projectCount: 3,
        );
        var serverProfile = baseline;
        Completer<Profile>? delayedRead;
        final registry = _RegistryStorage(
          SessionRegistry.empty().upsertAndActivate(
            token: 'token-alice',
            did: _aliceDid,
            handle: 'alice.test',
          ),
        );
        final container = ProviderContainer.test(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(registry),
            profileRepositoryProvider.overrideWithValue(
              FakeProfileRepository(
                onFetchMe: () =>
                    delayedRead?.future ?? Future.syncValue(serverProfile),
              ),
            ),
            postRepositoryProvider.overrideWithValue(
              FakePostRepository(
                onCreate: ({required text, reply, images}) async {
                  if (kind == 'failure') throw const ApiServerError('failed');
                  return _post(rkey: text);
                },
              ),
            ),
          ],
        );
        await container.read(sessionRegistryProvider.future);
        final audience = container.read(browsingContextProvider);
        final provider = userProfileProvider(_aliceDid, audience: audience);
        container
          ..listen(provider, (_, _) {})
          ..listen(createPostProvider, (_, _) {});
        await container.read(provider.future);

        // An already-running read must not overwrite the accepted counts.
        delayedRead = Completer<Profile>();
        container.invalidate(provider);
        final refresh = container.read(provider.future);
        await Future<void>.delayed(Duration.zero);
        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'new',
              langs: _langs,
              sponsored: false,
              project: kind == 'project' ? _project : null,
              reply: kind == 'reply'
                  ? PostReply(
                      root: PostRef(
                        uri:
                            'at://did:plc:alice/social.craftsky.feed.post/root',
                        cid: 'bafy_root',
                      ),
                      parent: PostRef(
                        uri:
                            'at://did:plc:alice/social.craftsky.feed.post/root',
                        cid: 'bafy_root',
                      ),
                    )
                  : null,
            );
        final eligible = kind == 'standard' || kind == 'project';
        void expectCounts(Profile profile) {
          expect(profile.postCount, kind == 'standard' ? 5 : 4);
          expect(profile.postsLast7Days, eligible ? 3 : 2);
          expect(profile.projectCount, kind == 'project' ? 4 : 3);
        }

        expectCounts(container.read(provider).requireValue);
        delayedRead.complete(baseline);
        await refresh;
        expectCounts(container.read(provider).requireValue);
        delayedRead = null;

        // Once indexing catches up, reloading must not count it twice.
        serverProfile = container.read(provider).requireValue;
        container.invalidate(provider);
        expectCounts(await container.read(provider.future));
      });
    }

    test('imports resolve with no optimistic new-post overlay', () async {
      final source = InstagramPostImportSource(
        sourceKey: 'abcdef0123456789abcdef0123456789',
        createdAt: DateTime.utc(2021, 8, 4, 12),
      );
      final accepted = _post(rkey: 'imported').copyWith(
        createdAt: source.createdAt,
        externalImport: const ExternalImport(source: 'instagram'),
      );
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async => accepted,
      );
      final container = ProviderContainer.test(
        overrides: [postRepositoryProvider.overrideWithValue(fake)],
      )..listen(createPostProvider, (_, _) {});
      final result = await container
          .read(createPostProvider.notifier)
          .create(
            text: 'Imported caption',
            langs: _langs,
            sponsored: false,
            project: _project,
            instagramImport: source,
          );
      expect(result?.externalImport?.source, 'instagram');
      expect(result?.project, _project);
      expect(fake.lastCreateInstagramImport, same(source));
      expect(
        container.read(pdsRecordOperationControllerProvider).activeOverlays,
        isEmpty,
      );
    });

    test(
      'a definitive PDS rejection releases the import for editing',
      () async {
        final source = InstagramPostImportSource(
          sourceKey: 'abcdef0123456789abcdef0123456789',
          createdAt: DateTime.utc(2021, 8, 4, 12),
        );
        final checkpoints = <InstagramImportPublication?>[];
        const rejection = ApiServerError(
          'http_502',
          details: ApiFailureDetails(
            statusCode: 502,
            appViewError: 'pds_write_rejected',
          ),
        );
        final fake = FakePostRepository(
          onPublishPreparedInstagramImport: (pending) async {
            expect(checkpoints.single, same(pending));
            throw rejection;
          },
        );
        final container = ProviderContainer.test(
          overrides: [postRepositoryProvider.overrideWithValue(fake)],
        )..listen(createPostProvider, (_, _) {});

        final result = await container
            .read(createPostProvider.notifier)
            .create(
              text: 'Imported caption',
              langs: _langs,
              sponsored: false,
              instagramImport: source,
              checkpointInstagramPublication: (pending) async {
                checkpoints.add(pending);
              },
            );

        expect(result, isNull);
        expect(checkpoints, [isA<InstagramImportPublication>(), isNull]);
        expect(container.read(createPostProvider).error, same(rejection));
      },
    );

    test('restarts and replays an imported video with its exact request and '
        'operation key', () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final registry = SessionRegistry.empty().upsertAndActivate(
        token: 'token-alice',
        did: _aliceDid,
        handle: 'alice.test',
      );
      final lease = registry.activeLease!;
      final owner = lease.session.account;
      final source = InstagramPostImportSource(
        sourceKey: 'abcdef0123456789abcdef0123456789',
        createdAt: DateTime.utc(2021, 8, 4, 12),
      );
      const draftId = '00000000-0000-4000-8000-000000000001';
      DraftWriteRequest draftWrite([int? revision]) => DraftWriteRequest(
        id: draftId,
        owner: owner,
        kind: LocalPostDraftKind.project,
        content: const ProjectDraftContent(
          body: 'Original imported caption',
          languages: _langs,
          knownProjectFieldValues: {},
        ),
        schedule: const DraftScheduleIntent.now(),
        orderedMedia: const [],
        expectedRevision: revision,
        instagramImport: revision == null ? source : null,
      );
      FileLocalPostDraftRepository store() => FileLocalPostDraftRepository(
        documentsRoot: directory.path,
        owner: owner,
      );
      final requests = <RequestOptions>[];
      ProviderContainer openApp({required bool accepted}) {
        final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) {
              requests.add(request);
              handler.resolve(
                Response<Object?>(
                  requestOptions: request,
                  statusCode: accepted ? 201 : 202,
                  headers: Headers.fromMap({
                    'retry-after': ['1'],
                  }),
                  data: accepted
                      ? {
                          ..._postMap(rkey: 'imported', project: _project),
                          'createdAt': source.createdAt.toIso8601String(),
                          'externalImport': {'source': 'instagram'},
                        }
                      : {'status': 'ambiguous'},
                ),
              );
            },
          ),
        );
        return ProviderContainer.test(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(registry),
            ),
            postRepositoryProvider.overrideWithValue(
              ApiPostRepository(PostApiClient(dio)),
            ),
            pdsMutationDelayProvider.overrideWithValue((_) async {}),
            pdsMutationJitterProvider.overrideWithValue((_) => 0),
          ],
        )..listen(createPostProvider, (_, _) {});
      }

      final firstStore = store();
      var draft = await firstStore.save(draftWrite());
      final firstApp = openApp(accepted: false);
      await firstApp.read(sessionRegistryProvider.future);
      var checkpointed = false;
      expect(
        await firstApp
            .read(createPostProvider.notifier)
            .create(
              text: 'Original imported caption',
              langs: _langs,
              sponsored: false,
              project: _project,
              instagramImport: source,
              ownership: lease,
              video: const CreatePostVideo(
                jobId: 'video-job',
                blob: CreatePostVideoBlob(
                  cid: 'bafy-video',
                  mimeType: 'video/mp4',
                  size: 1409,
                ),
                alt: 'A spinning wheel',
              ),
              checkpointInstagramPublication: (publication) async {
                expect(requests, isEmpty);
                draft = await firstStore.setInstagramPublication(
                  draftId: draftId,
                  expectedRevision: draft.revision,
                  publication: publication,
                );
                checkpointed = true;
              },
            ),
        isNull,
      );
      expect(checkpointed, isTrue);
      expect(
        firstApp.read(createPostProvider).error,
        isA<PdsMutationUnresolvedException>(),
      );
      final original = requests.first;
      expect(requests.length, greaterThan(1));
      for (final request in requests) {
        expect(request.path, '/v1/posts');
        expect(request.data, original.data);
        expect(
          request.headers['Idempotency-Key'],
          original.headers['Idempotency-Key'],
        );
      }
      firstApp.dispose();

      final restartedStore = store();
      final reopened = await restartedStore.get(draftId);
      await expectLater(
        restartedStore.save(draftWrite(reopened.revision)),
        throwsA(isA<DraftRepositoryException>()),
      );
      final pending = reopened.instagramPublication!;
      final restartedApp = openApp(accepted: true);
      await restartedApp.read(sessionRegistryProvider.future);
      final accepted = await restartedApp
          .read(createPostProvider.notifier)
          .retryInstagramPublication(
            pending,
            ownership: lease,
            clearCheckpoint: () async => fail('The command was accepted'),
          );
      expect(accepted?.externalImport?.source, 'instagram');
      expect(accepted?.project, _project);
      expect(requests.last.path, '/v1/posts');
      expect(requests.last.data, original.data);
      expect(
        requests.last.headers['Idempotency-Key'],
        original.headers['Idempotency-Key'],
      );
      expect(
        restartedApp.read(pdsRecordOperationControllerProvider).activeOverlays,
        isEmpty,
      );
    });

    test('retries ambiguity with one immutable operation key', () async {
      var calls = 0;
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async {
          calls++;
          if (calls < 3) {
            throw const PdsMutationAmbiguousException(retryAfterSeconds: 1);
          }
          return _post(rkey: 'selected');
        },
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
          pdsMutationDelayProvider.overrideWithValue((_) async {}),
          pdsMutationJitterProvider.overrideWithValue((_) => 0),
        ],
      );

      final post = await container
          .read(createPostProvider.notifier)
          .create(
            text: 'frozen',
            langs: _langs,
            sponsored: false,
          );

      expect(post?.rkey, RecordKey.parse('selected'));
      expect(fake.createOperationKeys, hasLength(3));
      expect(fake.createOperationKeys.toSet(), hasLength(1));
      expect(
        isCanonicalPdsMutationOperationKey(fake.createOperationKeys.first),
        isTrue,
      );
    });

    test(
      'exhausted publication retains the original cause and caught stack',
      () async {
        const original = PdsMutationAmbiguousException(
          retryAfterSeconds: 120,
          rateLimited: true,
          diagnosticCause: ApiServerError('private-provider-canary'),
        );
        final stack = StackTrace.fromString('original-publication-stack');
        final repository = FakePostRepository(
          onCreate: ({required text, reply, images}) async {
            Error.throwWithStackTrace(original, stack);
          },
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            postRepositoryProvider.overrideWithValue(repository),
            pdsMutationJitterProvider.overrideWithValue((_) => 0),
          ],
        );
        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'private-draft-canary',
              langs: _langs,
              sponsored: false,
            );
        final result = container.read(createPostProvider);
        final failure = result.error! as PdsMutationUnresolvedException;
        expect(failure.diagnosticCause, same(original));
        expect(
          failure.diagnosticStack.toString(),
          contains('original-publication-stack'),
        );
        expect(
          result.stackTrace.toString(),
          contains('original-publication-stack'),
        );
        expect(repository.createOperationKeys, hasLength(1));
      },
    );

    test('idle build returns null', () async {
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(FakePostRepository()),
        ],
      );

      final state = container.read(createPostProvider);
      expect(state.value, isNull);
      expect(state.isLoading, isFalse);
    });

    test('successful create transitions loading -> data(post)', () async {
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async => _post(rkey: 'new'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      final transitions = <AsyncValue<Post?>>[];
      container.listen(createPostProvider, (_, next) => transitions.add(next));

      await container
          .read(createPostProvider.notifier)
          .create(text: 'hi', langs: _langs, sponsored: true);

      expect(transitions.first, isA<AsyncLoading<Post?>>());
      expect(transitions.last.value?.rkey, 'new');
      expect(fake.lastCreateSponsored, isTrue);
    });

    test(
      'IT-005 forwards only the verified video proof to repository',
      () async {
        final fake = FakePostRepository(
          onCreate: ({required text, reply, images}) async =>
              _post(rkey: 'video'),
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );
        const proof = CreatePostVideo(
          jobId: 'job-one',
          blob: CreatePostVideoBlob(
            cid: 'bafyvideo',
            mimeType: 'video/mp4',
            size: 8,
          ),
        );

        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'video',
              langs: _langs,
              sponsored: false,
              video: proof,
            );

        expect(fake.lastCreateVideo, same(proof));
      },
    );

    test(
      'recoverable missing video blob remains loading and rethrows',
      () async {
        const failure = ApiServerError(
          'http_502',
          details: ApiFailureDetails(appViewError: 'video_blob_missing'),
        );
        final fake = FakePostRepository(
          onCreate: ({required text, reply, images}) async => throw failure,
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );
        final transitions = <AsyncValue<Post?>>[];
        container.listen(
          createPostProvider,
          (_, next) => transitions.add(next),
        );

        await expectLater(
          container
              .read(createPostProvider.notifier)
              .create(
                text: 'video',
                langs: _langs,
                sponsored: false,
                video: const CreatePostVideo(
                  jobId: 'job-one',
                  blob: CreatePostVideoBlob(
                    cid: 'bafyvideo',
                    mimeType: 'video/mp4',
                    size: 8,
                  ),
                ),
                allowVideoBlobRecovery: true,
              ),
          throwsA(same(failure)),
        );

        expect(container.read(createPostProvider).isLoading, isTrue);
        expect(transitions.whereType<AsyncError<Post?>>(), isEmpty);
      },
    );

    test(
      'rejects submission work captured by a no-longer-active account',
      () async {
        var createCalls = 0;
        final fake = FakePostRepository(
          onCreate: ({required text, reply, images}) async {
            createCalls += 1;
            return _post(rkey: 'new');
          },
        );
        final registry = SessionRegistry.empty()
            .upsertAndActivate(
              token: 'bob-token',
              did: 'did:plc:bob',
              handle: 'bob.test',
            )
            .upsertAndActivate(
              token: 'alice-token',
              did: 'did:plc:alice',
              handle: 'alice.test',
            );
        final container = ProviderContainer.test(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(registry),
            ),
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );
        await container.read(sessionRegistryProvider.future);
        final aliceOwnership = container
            .read(sessionRegistryProvider)
            .requireValue
            .activeLease!;
        final bobLease = container
            .read(sessionRegistryProvider)
            .requireValue
            .leaseFor(AccountKey('did:plc:bob'))!;
        await container
            .read(sessionRegistryProvider.notifier)
            .activate(bobLease);

        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'must remain Alice-owned',
              langs: _langs,
              sponsored: false,
              ownership: aliceOwnership,
            );

        expect(createCalls, 0);
        expect(container.read(createPostProvider).value, isNull);
      },
    );

    test('UT-016 forwards the selected languages unchanged', () async {
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async => _post(rkey: 'new'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );
      const selected = ['fr', 'en-GB', 'cy'];

      await container
          .read(createPostProvider.notifier)
          .create(text: 'bonjour', langs: selected, sponsored: false);

      expect(fake.lastCreateLangs, selected);
      expect(container.read(createPostProvider).value?.langs, selected);
    });

    test('AT-003 forwards the snapshotted external embed unchanged', () async {
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async => _post(rkey: 'new'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );
      const external = CreatePostExternal(
        uri: 'https://final.example/pattern#section',
        title: 'Pattern',
        description: 'Description',
      );

      await container
          .read(createPostProvider.notifier)
          .create(
            text: 'Pattern link',
            langs: _langs,
            sponsored: false,
            external: external,
          );

      expect(fake.lastCreateExternal, same(external));
    });

    test('IT-003 passes facets to the post repository', () async {
      List<Map<String, dynamic>>? capturedFacets;
      final facets = [
        {
          'index': {'byteStart': 0, 'byteEnd': 6},
          'features': [
            {r'$type': 'app.bsky.richtext.facet#tag', 'tag': 'Mending'},
          ],
        },
      ];
      final fake = FakePostRepository(
        onCreateWithFacets:
            ({required text, reply, project, images, facets}) async {
              capturedFacets = facets;
              return _post(rkey: 'new');
            },
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container
          .read(createPostProvider.notifier)
          .create(
            text: '#Mending',
            langs: _langs,
            sponsored: false,
            facets: facets,
          );

      expect(capturedFacets, facets);
    });

    test('root post reply uses target uri/cid for root and parent', () async {
      final target = _post(rkey: 'target');
      PostReply? capturedReply;
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async {
          capturedReply = reply;
          return _post(rkey: 'reply');
        },
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container
          .read(createPostProvider.notifier)
          .create(
            text: 'hi',
            langs: _langs,
            sponsored: false,
            reply: PostReply(
              root: PostRef(uri: target.uri, cid: target.cid),
              parent: PostRef(uri: target.uri, cid: target.cid),
            ),
          );

      expect(capturedReply, isNotNull);
      expect(capturedReply!.root.uri, target.uri);
      expect(capturedReply!.root.cid, target.cid);
      expect(capturedReply!.parent.uri, target.uri);
      expect(capturedReply!.parent.cid, target.cid);
    });

    test('reply-to-reply preserves the target thread root', () async {
      final target = _post(
        rkey: 'target',
        reply: PostReply(
          root: PostRef(
            uri: 'at://did:plc:root/social.craftsky.feed.post/root',
            cid: 'bafy_root',
          ),
          parent: PostRef(
            uri: 'at://did:plc:parent/social.craftsky.feed.post/parent',
            cid: 'bafy_parent',
          ),
        ),
      );
      PostReply? capturedReply;
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async {
          capturedReply = reply;
          return _post(rkey: 'reply');
        },
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container
          .read(createPostProvider.notifier)
          .create(
            text: 'hi',
            langs: _langs,
            sponsored: false,
            reply: PostReply(
              root: target.reply!.root,
              parent: PostRef(uri: target.uri, cid: target.cid),
            ),
          );

      expect(capturedReply, isNotNull);
      expect(capturedReply!.root.uri, target.reply!.root.uri);
      expect(capturedReply!.root.cid, target.reply!.root.cid);
      expect(capturedReply!.parent.uri, target.uri);
      expect(capturedReply!.parent.cid, target.cid);
    });

    test(
      'success prepends into the live DID userPostsProvider entry',
      () async {
        final fake = FakePostRepository(
          onListByAuthor: (id, {cursor, limit}) async =>
              PostPage(items: [_post(rkey: 'old')]),
          onCreate: ({required text, reply, images}) async =>
              _post(rkey: 'new'),
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );

        // Pre-instantiate both family entries so they are "live".
        await container.read(
          userPostsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        );

        await container
            .read(createPostProvider.notifier)
            .create(text: 'hi', langs: _langs, sponsored: false);
        await container.read(
          userPostsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        );

        final didEntry = container
            .read(
              userPostsProvider(
                _aliceDid,
                audience: container.read(browsingContextProvider),
              ),
            )
            .value!;
        final handleEntry = container
            .read(
              userPostsProvider(
                _aliceDid,
                audience: container.read(browsingContextProvider),
              ),
            )
            .value!;
        expect(didEntry.items.map((p) => p.rkey), ['new', 'old']);
        expect(handleEntry.items.map((p) => p.rkey), ['new', 'old']);

        container.invalidate(
          userPostsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ),
        );
        final staleRefresh = await container.read(
          userPostsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        );
        expect(staleRefresh.items.map((post) => post.rkey), ['new', 'old']);
      },
    );

    test('does not instantiate a non-live family entry', () async {
      final calls = <String>[];
      final fake = FakePostRepository(
        onListByAuthor: (id, {cursor, limit}) async {
          calls.add(id);
          return PostPage(items: [_post(rkey: 'x')]);
        },
        onCreate: ({required text, reply, images}) async => _post(rkey: 'new'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container
          .read(createPostProvider.notifier)
          .create(text: 'hi', langs: _langs, sponsored: false);

      expect(
        calls,
        isEmpty,
        reason:
            'CreatePost must not call ref.exists() in a way that '
            'auto-instantiates the family entry',
      );
    });

    test('top-level success prepends into live timeline provider', () async {
      final fake = FakePostRepository(
        onListTimeline: ({cursor, limit}) async =>
            _timelinePage([_post(rkey: 'old')]),
        onCreate: ({required text, reply, images}) async => _post(rkey: 'new'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container.read(timelineProvider.future);

      await container
          .read(createPostProvider.notifier)
          .create(text: 'hi', langs: _langs, sponsored: false);
      await container.read(timelineProvider.future);

      final timeline = container.read(timelineProvider).value!;
      expect(timeline.items.map((item) => item.post.rkey), ['new', 'old']);
    });

    test(
      'REG-001 synthetic image post stays local until AppView serves it',
      () async {
        const imageCid =
            'bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe';
        final synthetic = _post(
          rkey: 'pending-image',
          images: const [
            {
              'cid': imageCid,
              'mime': 'image/jpeg',
              'size': 42,
              'alt': 'Benign test swatch',
            },
          ],
        );
        var servesImagePost = false;
        final fake = FakePostRepository(
          onListTimeline: ({cursor, limit}) async =>
              _timelinePage(servesImagePost ? [synthetic] : []),
          onCreate: ({required text, reply, images}) async => synthetic,
          onFetch: (did, rkey) async =>
              throw const ApiBadRequest('post_not_found'),
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );
        await container.read(timelineProvider.future);

        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'pending image',
              langs: _langs,
              sponsored: false,
              images: const [
                CreatePostImage(
                  blob: CreatePostBlob(
                    ref: CreatePostBlobRef(link: imageCid),
                    mimeType: 'image/jpeg',
                    size: 42,
                  ),
                  alt: 'Benign test swatch',
                ),
              ],
            );

        await container.read(timelineProvider.future);
        final localPost = container
            .read(timelineProvider)
            .requireValue
            .items
            .single
            .post;
        expect(localPost.rkey.value, 'pending-image');
        expect(localPost.images!.single.cid.value, imageCid);

        final directRead = container.listen(
          postProvider(
            _aliceDid,
            localPost.rkey,
            audience: container.read(browsingContextProvider),
          ),
          (_, _) {},
          fireImmediately: true,
        );
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        expect(
          directRead.read().error,
          isA<ApiBadRequest>().having(
            (error) => error.code,
            'code',
            'post_not_found',
          ),
        );
        directRead.close();

        await container.refresh(timelineProvider.future);
        expect(
          container.read(timelineProvider).requireValue.items.single.post.rkey,
          localPost.rkey,
        );
        servesImagePost = true;
        await container.refresh(timelineProvider.future);
        expect(
          container.read(timelineProvider).requireValue.items.single.post.rkey,
          localPost.rkey,
        );
      },
    );

    test('quote create uses normal top-level cache path', () async {
      final target = _post(rkey: 'target');
      final quote = PostRef(uri: target.uri, cid: target.cid);
      final fake = FakePostRepository(
        onListTimeline: ({cursor, limit}) async =>
            _timelinePage([_post(rkey: 'old-timeline')]),
        onListByAuthor: (id, {cursor, limit}) async =>
            PostPage(items: [_post(rkey: 'old-profile')]),
        onCreate: ({required text, reply, images}) async =>
            _post(rkey: 'quote-post'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container.read(timelineProvider.future);
      await container.read(
        userPostsProvider(
          _aliceDid,
          audience: container.read(browsingContextProvider),
        ).future,
      );

      await container
          .read(createPostProvider.notifier)
          .create(
            text: 'quote commentary',
            langs: _langs,
            sponsored: false,
            quote: quote,
          );
      await Future.wait([
        container.read(timelineProvider.future),
        container.read(
          userPostsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        ),
      ]);

      expect(fake.lastCreateQuote?.uri, quote.uri);
      expect(fake.lastCreateQuote?.cid, quote.cid);
      expect(container.read(createPostProvider).value?.quote?.uri, quote.uri);
      expect(
        container
            .read(timelineProvider)
            .value!
            .items
            .map((item) => item.post.rkey),
        ['quote-post', 'old-timeline'],
      );
      expect(
        container
            .read(
              userPostsProvider(
                _aliceDid,
                audience: container.read(browsingContextProvider),
              ),
            )
            .value!
            .items
            .map((p) => p.rkey),
        ['quote-post', 'old-profile'],
      );
      expect(
        container
            .read(
              userPostsProvider(
                _aliceDid,
                audience: container.read(browsingContextProvider),
              ),
            )
            .value!
            .items
            .map((p) => p.rkey),
        ['quote-post', 'old-profile'],
      );
    });

    test('reply success does not insert reply as timeline row', () async {
      final target = _post(rkey: 'target');
      final replyRef = PostReply(
        root: PostRef(uri: target.uri, cid: target.cid),
        parent: PostRef(uri: target.uri, cid: target.cid),
      );
      final fake = FakePostRepository(
        onListTimeline: ({cursor, limit}) async => _timelinePage([target]),
        onCreate: ({required text, reply, images}) async =>
            _post(rkey: 'reply', reply: replyRef),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container.read(timelineProvider.future);

      await container
          .read(createPostProvider.notifier)
          .create(
            text: 'reply',
            langs: _langs,
            sponsored: false,
            reply: replyRef,
          );

      final timeline = container.read(timelineProvider).value!;
      expect(timeline.items.map((item) => item.post.rkey), ['target']);
    });

    test('reset() returns to AsyncData(null)', () async {
      final fake = FakePostRepository(
        onCreate: ({required text, reply, images}) async => _post(rkey: 'new'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container
          .read(createPostProvider.notifier)
          .create(text: 'hi', langs: _langs, sponsored: false);
      expect(container.read(createPostProvider).value?.rkey, 'new');

      container.read(createPostProvider.notifier).reset();
      expect(container.read(createPostProvider).value, isNull);
    });

    test(
      'IT-010 mutation retains initiating account and one owner before/after switch',
      () async {
        for (final switchAccount in [false, true]) {
          final reporter = _MutationDiagnosticReporter();
          final records = <LogRecord>[];
          final subscription = Logger.root.onRecord.listen(records.add);
          addTearDown(subscription.cancel);
          final failed = Completer<Post>();
          final entered = Completer<void>();
          final registry = SessionRegistry.empty()
              .upsertAndActivate(
                token: 'private-token-b',
                did: 'did:plc:bob',
                handle: 'bob.test',
              )
              .upsertAndActivate(
                token: 'private-token-a',
                did: 'did:plc:alice',
                handle: 'alice.test',
              );
          final container = ProviderContainer.test(
            retry: appProviderRetry,
            observers: [ProviderLogger(reporter: reporter)],
            overrides: [
              errorReporterProvider.overrideWithValue(reporter),
              secureSessionRegistryStorageProvider.overrideWithValue(
                _RegistryStorage(registry),
              ),
              postRepositoryProvider.overrideWithValue(
                FakePostRepository(
                  onCreate: ({required text, reply, images}) {
                    entered.complete();
                    return failed.future;
                  },
                ),
              ),
            ],
          );
          addTearDown(container.dispose);
          await container.read(sessionRegistryProvider.future);
          await container.read(createPostProvider.future);
          final pending = container
              .read(createPostProvider.notifier)
              .create(
                text: 'private unpublished text',
                langs: _langs,
                sponsored: false,
              );
          await entered.future;
          if (switchAccount) {
            final bob = container
                .read(sessionRegistryProvider)
                .requireValue
                .leaseFor(AccountKey('did:plc:bob'))!;
            await container
                .read(sessionRegistryProvider.notifier)
                .activate(bob);
          }
          failed.completeError(StateError('private operation canary'));
          expect(await pending, isNull);
          expect(reporter.contexts, hasLength(1));
          expect(
            reporter.contexts.single.workflow?.selectedFields,
            containsPair('actorDid', 'did:plc:alice'),
          );
          expect(reporter.contexts.single.operation, 'post.create');
          final selected = records
              .map(selectDiagnosticRecord)
              .toList()
              .toString();
          expect(selected, contains('StateError'));
          expect(selected, contains('did:plc:alice'));
          expect(selected, isNot(contains('private operation canary')));
          expect(selected, isNot(contains('private unpublished text')));
          await subscription.cancel();
        }
      },
    );

    test('failure surfaces as AsyncError, no cache mutation', () async {
      final fake = FakePostRepository(
        onListByAuthor: (id, {cursor, limit}) async =>
            PostPage(items: [_post(rkey: 'old')]),
        onCreate: ({required text, reply, images}) async =>
            throw Exception('boom'),
      );
      final container = ProviderContainer.test(
        overrides: [
          testMemberBrowsingOverride,
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          postRepositoryProvider.overrideWithValue(fake),
        ],
      );

      await container.read(
        userPostsProvider(
          _aliceDid,
          audience: container.read(browsingContextProvider),
        ).future,
      );

      await container
          .read(createPostProvider.notifier)
          .create(text: 'hi', langs: _langs, sponsored: false);

      expect(container.read(createPostProvider).hasError, isTrue);
      final list = container
          .read(
            userPostsProvider(
              _aliceDid,
              audience: container.read(browsingContextProvider),
            ),
          )
          .value!;
      expect(list.items.map((p) => p.rkey), ['old']);
    });

    test(
      'UT-012 rejects project-plus-reply without calling repository',
      () async {
        var calls = 0;
        final target = _post(rkey: 'target');
        final reply = PostReply(
          root: PostRef(uri: target.uri, cid: target.cid),
          parent: PostRef(uri: target.uri, cid: target.cid),
        );
        final fake = FakePostRepository(
          onCreateWithFacets:
              ({required text, reply, project, images, facets}) async {
                calls++;
                return _post(rkey: 'should-not-call');
              },
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );

        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'invalid',
              langs: _langs,
              sponsored: false,
              project: _project,
              reply: reply,
            );

        expect(container.read(createPostProvider).hasError, isTrue);
        expect(calls, 0);
      },
    );

    test(
      'IT-007 project create updates timeline and the DID project cache only',
      () async {
        final fake = FakePostRepository(
          onListTimeline: ({cursor, limit}) async =>
              _timelinePage([_post(rkey: 'old')]),
          onListByAuthor: (id, {cursor, limit}) async =>
              PostPage(items: [_post(rkey: 'old-post')]),
          onListProjectsByAuthor: (id, {cursor, limit}) async => PostPage(
            items: [_post(rkey: 'old-project', project: _project)],
          ),
          onCreateWithFacets: ({
            required text,
            reply,
            project,
            images,
            facets,
          }) async => _post(rkey: 'new-project', project: project),
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );
        await container.read(timelineProvider.future);
        await container.read(
          userPostsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        );
        await container.read(
          userProjectsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        );

        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'project',
              langs: _langs,
              sponsored: false,
              project: _project,
            );
        await Future.wait([
          container.read(timelineProvider.future),
          container.read(
            userProjectsProvider(
              _aliceDid,
              audience: container.read(browsingContextProvider),
            ).future,
          ),
        ]);

        expect(
          container
              .read(timelineProvider)
              .value!
              .items
              .map((item) => item.post.rkey),
          [
            'new-project',
            'old',
          ],
        );
        expect(
          container
              .read(
                userProjectsProvider(
                  _aliceDid,
                  audience: container.read(browsingContextProvider),
                ),
              )
              .value!
              .items
              .map((p) => p.rkey),
          [
            'new-project',
            'old-project',
          ],
        );
        expect(
          container
              .read(
                userProjectsProvider(
                  _aliceDid,
                  audience: container.read(browsingContextProvider),
                ),
              )
              .value!
              .items
              .map((p) => p.rkey),
          [
            'new-project',
            'old-project',
          ],
        );
        expect(
          container
              .read(
                userPostsProvider(
                  _aliceDid,
                  audience: container.read(browsingContextProvider),
                ),
              )
              .value!
              .items
              .map((p) => p.rkey),
          [
            'old-post',
          ],
        );
        expect(
          container
              .read(
                userPostsProvider(
                  _aliceDid,
                  audience: container.read(browsingContextProvider),
                ),
              )
              .value!
              .items
              .map((p) => p.rkey),
          [
            'old-post',
          ],
        );
      },
    );

    test(
      'UT-019 patches omitted project in synthetic create response',
      () async {
        final fake = FakePostRepository(
          onCreateWithFacets: ({
            required text,
            reply,
            project,
            images,
            facets,
          }) async => _post(rkey: 'new-project'),
          onListProjectsByAuthor: (id, {cursor, limit}) async =>
              const PostPage(items: []),
        );
        final container = ProviderContainer.test(
          overrides: [
            testMemberBrowsingOverride,
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            postRepositoryProvider.overrideWithValue(fake),
          ],
        );
        await container.read(
          userProjectsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        );

        await container
            .read(createPostProvider.notifier)
            .create(
              text: 'project',
              langs: _langs,
              sponsored: false,
              project: _project,
            );
        await container.read(
          userProjectsProvider(
            _aliceDid,
            audience: container.read(browsingContextProvider),
          ).future,
        );

        expect(container.read(createPostProvider).value?.project, _project);
        expect(
          container
              .read(
                userProjectsProvider(
                  _aliceDid,
                  audience: container.read(browsingContextProvider),
                ),
              )
              .value!
              .items
              .single
              .project,
          _project,
        );
      },
    );
  });
}

final class _RegistryStorage implements SessionRegistryStorage {
  new(this.registry);

  SessionRegistry registry;

  @override
  Future<SessionRegistry> read() async => registry;

  @override
  Future<void> write(SessionRegistry registry) async {
    this.registry = registry;
  }
}

final class _MutationDiagnosticReporter implements ErrorReporter {
  final contexts = <ReportContext>[];
  @override
  bool get enabled => true;

  @override
  Future<String?> captureException(
    Object error, {
    required ReportContext context,
    StackTrace? stackTrace,
  }) async {
    contexts.add(context);
    return null;
  }
}
