import 'dart:async';
import 'dart:typed_data';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/auth/providers/unsaved_work_guard_provider.dart';
import 'package:craftsky_app/drafts/composer/draft_composer_hydrator.dart';
import 'package:craftsky_app/drafts/composer/instagram_post_composer.dart';
import 'package:craftsky_app/drafts/data/local_post_draft_repository.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/drafts/providers/local_post_draft_repository_provider.dart';
import 'package:craftsky_app/feed/data/post_api_client.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/models/instagram_import_publication.dart';
import 'package:craftsky_app/feed/models/instagram_post_import_source.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/feed/providers/composer_images_provider.dart';
import 'package:craftsky_app/feed/providers/post_api_client_provider.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/service_status/models/service_status_document.dart';
import 'package:craftsky_app/service_status/providers/service_status_controller.dart';
import 'package:craftsky_app/service_status/widgets/service_status_host.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/theme/brand_colors.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../fakes/recording_messenger.dart';
import '../../service_status/announcement_dismissal_test.dart'
    show FakeDismissalStore;
import '../../service_status/service_status_controller_test.dart'
    show FakeStatusRepository, maintenance;
import '../fakes/fake_post_repository.dart';

void main() {
  group('PostComposerSheet discard confirmation', () {
    testWidgets(
      'draft save listener keeps an asynchronous save alive until completion',
      (tester) async {
        final registry = SessionRegistry.empty().upsertAndActivate(
          token: 'alice-token',
          did: 'did:plc:alice',
          handle: 'alice.test',
        );
        final account = registry.activeLease!.session.account;
        final drafts = _GatedDraftSaveRepository();
        final status = FakeStatusRepository();
        final messenger = RecordingMessenger();

        await _openComposer(
          tester,
          composerId: '96ad7199-292f-4388-a6cd-b4f74230116b',
          status: status,
          registry: registry,
          messenger: messenger,
          overrides: [
            accountLocalPostDraftRepositoryProvider(
              account,
            ).overrideWith((ref) async => drafts),
          ],
        );
        await tester.enterText(
          find.byType(TextField).first,
          'A cardigan WIP',
        );
        await tester.pump();

        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Save draft'))
            .onPressed!();
        await tester.pump(const Duration(milliseconds: 20));
        expect(drafts.request, isNotNull);

        // Cross an additional frame so an unlistened auto-dispose mutation
        // provider is released before its repository future completes.
        await tester.pump(const Duration(milliseconds: 20));
        // REG-003 / FR-009, RULE-004 / AC-008, AC-012.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        );
        final controller = container.read(
          serviceStatusControllerProvider.notifier,
        );
        final covered = controller.refresh();
        status.requests.last.complete(maintenance);
        await tester.pump();
        await covered;
        expect(find.text('Maintenance'), findsOneWidget);
        drafts.complete();
        await tester.pumpAndSettle();

        expect(find.text('Maintenance'), findsOneWidget);
        expect(drafts.saveCalls, 1);
        final clear = controller.refresh();
        status.requests.last.complete(
          const ServiceStatusDocument(
            revision: 'B',
          ),
        );
        await tester.pump();
        await clear;
        expect(find.text('Host'), findsOneWidget);
        expect(drafts.saveCalls, 1);
        expect(
          messenger.calls,
          contains(('info', 'Draft saved', null)),
        );
        expect(
          messenger.calls.where((call) => call.$1 == 'error'),
          isEmpty,
        );
      },
    );

    testWidgets('IT-012 shared account guard cancels or closes dirty compose', (
      tester,
    ) async {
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
      await _openComposer(tester, registry: registry);
      await tester.enterText(find.byType(TextField).first, 'A cardigan WIP');
      await tester.pump();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PostComposerSheet)),
      );
      final owner = registry.activeLease!.session;

      final cancelled = container
          .read(unsavedWorkGuardProvider)
          .confirmLeave(owner);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(await cancelled, isFalse);
      expect(find.text('New post'), findsOneWidget);

      final confirmed = container
          .read(unsavedWorkGuardProvider)
          .confirmLeave(owner);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(await confirmed, isTrue);
      expect(find.text('Host'), findsOneWidget);
    });

    testWidgets('closes immediately when the composer is unchanged', (
      tester,
    ) async {
      await _openComposer(tester);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.text('Host'), findsOneWidget);
      expect(find.text('Discard draft?'), findsNothing);
    });

    testWidgets('close button confirms before discarding edits', (
      tester,
    ) async {
      await _openComposer(tester);
      await tester.enterText(find.byType(TextField).first, 'A cardigan WIP');
      await tester.pump();

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      expect(find.text('Save your draft?'), findsOneWidget);
      expect(
        find.text('You can save this work on this device before closing.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();

      expect(find.text('Save your draft?'), findsNothing);
      expect(find.text('New post'), findsOneWidget);

      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(find.text('Host'), findsOneWidget);
    });

    testWidgets('system back confirms before discarding edits', (tester) async {
      await _openComposer(tester);
      await tester.enterText(find.byType(TextField).first, 'A cardigan WIP');
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Save your draft?'), findsOneWidget);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();

      expect(find.text('Host'), findsOneWidget);
    });
  });

  group('PostComposerSheet alt text warning', () {
    testWidgets('confirms before submitting images without alt text', (
      tester,
    ) async {
      var createCalls = 0;
      List<CreatePostImage>? submittedImages;
      final messenger = RecordingMessenger();
      final repo = FakePostRepository(
        onCreate: ({required text, reply, images}) async {
          createCalls += 1;
          submittedImages = images;
          return _post(text);
        },
      );

      await _openComposer(
        tester,
        composerId: 'composer',
        registry: SessionRegistry.empty().upsertAndActivate(
          token: 'alice-token',
          did: 'did:plc:alice',
          handle: 'alice.test',
        ),
        messenger: messenger,
        overrides: [
          composerImagesProvider('composer').overrideWithValue(
            const ComposerImagesState(
              images: [
                ComposerImageDraft(
                  id: 'image-1',
                  fileName: 'project.jpg',
                  mimeType: 'image/jpeg',
                  altText: '',
                  phase: ImageUploaded(
                    UploadedDraftImage(
                      cid: 'bafkimage',
                      mime: 'image/jpeg',
                      size: 123,
                    ),
                  ),
                ),
              ],
            ),
          ),
          postRepositoryProvider.overrideWithValue(repo),
        ],
      );
      await tester.enterText(find.byType(TextField).first, 'A cardigan WIP');
      await _pumpUntilPostEnabled(tester);

      await tester.tap(find.widgetWithText(ChunkyButton, 'Post'));
      await tester.pumpAndSettle();

      expect(find.text('Some images do not have alt text'), findsOneWidget);
      expect(find.text('Do you wish to post anyway?'), findsOneWidget);
      expect(createCalls, 0);

      await tester.tap(find.text('Post anyway'));
      await tester.pumpAndSettle();

      expect(messenger.calls.where((call) => call.$1 == 'error'), isEmpty);
      expect(createCalls, 1);
      expect(submittedImages, hasLength(1));
      expect(submittedImages!.single.alt, isEmpty);
    });
  });

  for (final label in ['Comment', 'Reply']) {
    testWidgets('$label publishes a selected photo in the correct branch', (
      tester,
    ) async {
      const composerId = 'response-photo';
      final root = _post('Original post');
      final rootRef = PostRef(uri: root.uri, cid: root.cid);
      final isNested = label == 'Reply';
      final target = isNested
          ? _post('First comment').copyWith(
              uri: 'at://did:plc:alice/social.craftsky.feed.post/comment',
              cid: 'bafycomment',
              rkey: 'comment',
              reply: PostReply(root: rootRef, parent: rootRef),
            )
          : root;
      final upload = _GatedPostApiClient()..complete();
      String? submittedText;
      PostReply? submittedReply;
      List<CreatePostImage>? submittedImages;
      final repo = FakePostRepository(
        onCreate: ({required text, reply, images}) async {
          submittedText = text;
          submittedReply = reply;
          submittedImages = images;
          return _post(text);
        },
      );

      await _openComposer(
        tester,
        composerId: composerId,
        replyTarget: target,
        registry: SessionRegistry.empty().upsertAndActivate(
          token: 'alice-token',
          did: 'did:plc:alice',
          handle: 'alice.test',
        ),
        overrides: [
          composerImagesProvider(composerId)
              .overrideWith(_ResponsePhotoPicker.new),
          postApiClientProvider.overrideWithValue(upload),
          postRepositoryProvider.overrideWithValue(repo),
        ],
      );

      final addPhoto = find.byKey(const Key('composer-add-image'));
      await tester.ensureVisible(addPhoto);
      await tester.tap(addPhoto);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('composer-choose-video')), findsNothing);
      await tester.tap(find.byKey(const Key('composer-choose-photos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('composer-photo-details')), findsOneWidget);

      const description = 'A picture of the cable stitch';
      if (!isNested) {
        await tester.enterText(
          find.byKey(const Key('composer-alt-response-photo')),
          description,
        );
      }
      await tester.tap(find.byKey(const Key('composer-details-done')));
      await tester.pumpAndSettle();

      final submit = find.widgetWithText(ChunkyButton, label);
      final body = find.byType(TextField).first;
      await tester.enterText(body, ' ');
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Add something to your post.'), findsOneWidget);
      expect(upload.uploadCalls, 0);

      const text = 'Here is how I made it.';
      await tester.enterText(body, text);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      if (isNested) {
        expect(find.text('Some images do not have alt text'), findsOneWidget);
        expect(upload.uploadCalls, 0);
        expect(submittedText, isNull);
        await tester.tap(find.text('Post anyway'));
        await tester.pumpAndSettle();
      }

      expect(upload.uploadCalls, 1);
      expect(submittedText, text);
      expect(submittedReply?.root, rootRef);
      expect(submittedReply?.parent, PostRef(uri: target.uri, cid: target.cid));
      expect(submittedImages, hasLength(1));
      final photo = submittedImages!.single;
      expect(photo.blob.ref.link, 'bafkimage');
      expect(photo.alt, isNested ? '' : description);
      expect(photo.aspectRatio?.width, 2);
      expect(photo.aspectRatio?.height, 3);
      expect(find.byType(PostComposerSheet), findsNothing);
    });
  }

  testWidgets(
    'IT-015 account switch during standard upload prevents create',
    (tester) async {
      var createCalls = 0;
      final upload = _GatedPostApiClient();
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
      final bytes = Uint8List.fromList([1, 2, 3]);
      await _openComposer(
        tester,
        composerId: 'account-switch-composer',
        registry: registry,
        overrides: [
          composerImagesProvider(
            'account-switch-composer',
          ).overrideWithValue(
            ComposerImagesState(
              images: [
                ComposerImageDraft(
                  id: 'image-1',
                  fileName: 'work.jpg',
                  mimeType: 'image/jpeg',
                  altText: 'Work in progress',
                  phase: ImageReady(
                    bytes: bytes,
                    mimeType: 'image/jpeg',
                    width: 1,
                    height: 1,
                    sha256: sha256.convert(bytes).toString(),
                  ),
                ),
              ],
            ),
          ),
          postApiClientProvider.overrideWith((ref) => upload),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onCreate: ({required text, reply, images}) async {
                createCalls += 1;
                return _post(text);
              },
            ),
          ),
        ],
      );
      await tester.enterText(find.byType(TextField).first, 'Alice work');
      await _pumpUntilPostEnabled(tester);

      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await _pumpUntil(tester, () => upload.uploadCalls == 1);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PostComposerSheet)),
      );
      final bob = container
          .read(sessionRegistryProvider)
          .requireValue
          .leaseFor(AccountKey('did:plc:bob'))!;
      await container.read(sessionRegistryProvider.notifier).activate(bob);
      upload.complete();
      await tester.pumpAndSettle();

      expect(createCalls, 0);
      expect(upload.uploadCalls, 1);
    },
  );

  testWidgets(
    'origin draft revision advances before retrying a standard submission',
    (tester) async {
      final registry = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final lease = registry.activeLease!;
      final origin = _originDraft(lease.session.account);
      final drafts = _RevisionDraftRepository(origin);
      var createCalls = 0;
      await _openComposer(
        tester,
        registry: registry,
        draftSeed: LocalPostDraftSeed(draft: origin, media: const []),
        draftOwner: lease,
        overrides: [
          accountLocalPostDraftRepositoryProvider(
            lease.session.account,
          ).overrideWith((ref) async => drafts),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onCreate: ({required text, reply, images}) async {
                createCalls += 1;
                if (createCalls == 1) throw StateError('network unavailable');
                return _post(text);
              },
            ),
          ),
        ],
      );
      await _pumpUntilPostEnabled(tester);

      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await tester.pumpAndSettle();

      expect(createCalls, 1);
      expect(drafts.expectedRevisions, [1]);
      expect(drafts.deletedIds, isEmpty);
      expect(find.byType(PostComposerSheet), findsOneWidget);

      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await tester.pumpAndSettle();

      expect(createCalls, 2);
      expect(drafts.expectedRevisions, [1, 2]);
      expect(drafts.deletedIds, [origin.id]);
      expect(find.byType(PostComposerSheet), findsNothing);
    },
  );

  testWidgets(
    'Instagram handoff reuses a saved draft and returns its confirmed post',
    (tester) async {
      final registry = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final lease = registry.activeLease!;
      final source = InstagramPostImportSource(
        sourceKey: 'abcdef0123456789abcdef0123456789',
        createdAt: DateTime.utc(2021, 8, 4, 12),
      );
      final origin = _originDraft(
        lease.session.account,
        instagramImport: source,
      );
      final drafts = _RevisionDraftRepository(origin);
      final accepted = _post('Retry this post').copyWith(
        createdAt: source.createdAt,
        externalImport: const ExternalImport(source: 'instagram'),
      );
      InstagramImportPublication? submitted;
      final posts = FakePostRepository(
        onPublishPreparedInstagramImport: (pending) async {
          submitted = pending;
          return accepted;
        },
      );
      Post? result;
      final messenger = RecordingMessenger();
      await _openComposer(
        tester,
        registry: registry,
        messenger: messenger,
        openComposer: (context, ref) async {
          result = await openInstagramPostComposer(
            context,
            ref,
            owner: lease,
            source: source,
            caption: 'The unedited archive caption',
            kind: LocalPostDraftKind.standard,
            loadMedia: () async => fail('Saved draft media should be reused'),
          );
        },
        overrides: [
          accountLocalPostDraftRepositoryProvider(
            lease.session.account,
          ).overrideWith((ref) async => drafts),
          postRepositoryProvider.overrideWithValue(posts),
        ],
      );
      expect(find.text(accepted.text), findsOneWidget);
      expect(
        find.text(
          'This post keeps its original Instagram date and appears '
          'on your profile and in search.',
        ),
        findsOneWidget,
      );
      await _pumpUntilPostEnabled(tester);
      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await tester.pumpAndSettle();

      expect(submitted?.request['text'], accepted.text);
      expect(submitted?.source.toMap(), source.toMap());
      expect(messenger.calls, contains(('info', 'Posted.', null)));
      expect(drafts.deletedIds, [origin.id]);
      expect(result?.uri, accepted.uri);
      expect(result?.createdAt, source.createdAt);
      expect(find.byType(PostComposerSheet), findsNothing);
    },
  );

  testWidgets(
    'an unconfirmed Instagram submission locks the editor and retries the '
    'original publication',
    (tester) async {
      final registry = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final lease = registry.activeLease!;
      final source = InstagramPostImportSource(
        sourceKey: 'abcdef0123456789abcdef0123456789',
        createdAt: DateTime.utc(2021, 8, 4, 12),
      );
      final origin = _originDraft(
        lease.session.account,
        instagramImport: source,
      );
      final drafts = _RevisionDraftRepository(origin);
      final accepted = _post(
        (origin.content as StandardDraftContent).text,
      ).copyWith(createdAt: source.createdAt);
      final submissions = <InstagramImportPublication>[];
      final posts = FakePostRepository(
        onPublishPreparedInstagramImport: (pending) async {
          submissions.add(pending);
          if (submissions.length == 1) {
            throw const PdsMutationAmbiguousException(
              retryAfterSeconds: 120,
              rateLimited: true,
            );
          }
          return accepted;
        },
      );
      await _openComposer(
        tester,
        registry: registry,
        messenger: RecordingMessenger(),
        openComposer: (context, ref) => openInstagramPostComposer(
          context,
          ref,
          owner: lease,
          source: source,
          caption: 'Unedited archive caption',
          kind: LocalPostDraftKind.standard,
          loadMedia: () async => fail('Saved draft media should be reused'),
        ),
        overrides: [
          accountLocalPostDraftRepositoryProvider(
            lease.session.account,
          ).overrideWith((ref) async => drafts),
          postRepositoryProvider.overrideWithValue(posts),
        ],
      );
      await _pumpUntilPostEnabled(tester);
      await tester.tap(find.widgetWithText(ChunkyButton, 'Post'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      final pending = drafts.current.instagramPublication!;
      expect(submissions.single, same(pending));
      expect(pending.request['text'], accepted.text);
      expect(drafts.expectedRevisions, [1]);
      await tester.tap(
        find.widgetWithText(ChunkyButton, 'Retry publication'),
      );
      await tester.pumpAndSettle();

      expect(submissions, [same(pending), same(pending)]);
      expect(drafts.expectedRevisions, [1]);
      expect(drafts.deletedIds, [origin.id]);
      expect(find.byType(PostComposerSheet), findsNothing);
    },
  );
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (condition()) return;
  }
  fail('Condition did not become true');
}

final class _GatedPostApiClient extends PostApiClient {
  new() : super(Dio());

  final _gate = Completer<void>();
  int uploadCalls = 0;

  void complete() => _gate.complete();

  @override
  Future<UploadedImageBlob> uploadImage({
    required List<int> bytes,
    required String mimeType,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    uploadCalls += 1;
    await _gate.future;
    return UploadedImageBlob(
      blob: UploadedBlob(
        type: 'blob',
        ref: const UploadedBlobRef(link: 'bafkimage'),
        mimeType: mimeType,
        size: bytes.length,
      ),
      cid: 'bafkimage',
      mime: mimeType,
      size: bytes.length,
    );
  }
}

final class _ResponsePhotoPicker extends ComposerImages {
  @override
  Future<void> addImages() async {
    final bytes = img.encodeJpg(img.Image(width: 2, height: 3));
    state = ComposerImagesState(
      images: [
        ComposerImageDraft(
          id: 'response-photo',
          fileName: 'stitch.jpg',
          mimeType: 'image/jpeg',
          altText: '',
          previewBytes: bytes,
          phase: ImageReady(
            bytes: bytes,
            mimeType: 'image/jpeg',
            width: 2,
            height: 3,
            sha256: sha256.convert(bytes).toString(),
          ),
        ),
      ],
    );
  }
}

Future<void> _openComposer(
  WidgetTester tester, {
  List<dynamic> overrides = const [],
  String? composerId,
  Post? replyTarget,
  SessionRegistry? registry,
  RecordingMessenger? messenger,
  LocalPostDraftSeed? draftSeed,
  ActiveAccountLease? draftOwner,
  FakeStatusRepository? status,
  Future<void> Function(BuildContext, WidgetRef)? openComposer,
}) async {
  final providerOverrides = <dynamic>[
    if (status != null) ...[
      serviceStatusRepositoryProvider.overrideWithValue(status),
      announcementDismissalStoreProvider.overrideWithValue(
        FakeDismissalStore(),
      ),
    ],
    activeLanguagePreferencesProvider.overrideWith(
      (ref) => const LanguagePreferences(
        primaryLanguage: 'en',
        contentLanguages: ['en'],
      ),
    ),
    ...overrides,
  ];
  if (registry != null) {
    providerOverrides.add(
      secureSessionRegistryStorageProvider.overrideWithValue(
        _RegistryStorage(registry),
      ),
    );
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: List.from(providerOverrides),
      child: MessengerScope(
        messenger: messenger ?? RecordingMessenger(),
        child: MaterialApp(
          theme: _testTheme,
          builder: status == null
              ? null
              : (context, child) => ServiceStatusHost(child: child!),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) {
              return Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Host'),
                      ElevatedButton(
                        onPressed: () {
                          if (openComposer != null) {
                            unawaited(openComposer(context, ref));
                            return;
                          }
                          Navigator.of(context).push<Post?>(
                            MaterialPageRoute<Post?>(
                              fullscreenDialog: true,
                              builder: (_) => PostComposerSheet(
                                composerId: composerId,
                                replyTarget: replyTarget,
                                draftSeed: draftSeed,
                                draftOwner: draftOwner,
                              ),
                            ),
                          );
                        },
                        child: const Text('Open composer'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );

  if (registry != null) {
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container.read(sessionRegistryProvider.future);
  }

  await tester.tap(find.text('Open composer'));
  await tester.pumpAndSettle();
}

final class _RevisionDraftRepository
    implements LocalPostDraftRepository, InstagramPublicationDraftRepository {
  new(this.current);

  LocalPostDraft current;
  final List<int?> expectedRevisions = [];
  final List<String> deletedIds = [];

  @override
  Future<List<LocalPostDraft>> list() async => [current];

  @override
  Future<LocalPostDraft> get(String draftId) async => current;

  @override
  Future<Uint8List> readMedia(String draftId, String mediaId) async =>
      throw UnimplementedError();

  @override
  Future<LocalPostDraft> save(DraftWriteRequest request) async {
    expectedRevisions.add(request.expectedRevision);
    if (request.expectedRevision != current.revision) {
      throw const DraftRepositoryException(
        DraftRepositoryFailureReason.conflict,
      );
    }
    return current = LocalPostDraft(
      id: current.id,
      owner: current.owner,
      kind: request.kind,
      createdAt: current.createdAt,
      updatedAt: current.updatedAt.add(const Duration(seconds: 1)),
      content: request.content,
      schedule: request.schedule,
      media: const [],
      instagramImport: current.instagramImport,
      revision: current.revision + 1,
    );
  }

  @override
  Future<LocalPostDraft> setInstagramPublication({
    required String draftId,
    required int expectedRevision,
    required InstagramImportPublication? publication,
  }) async {
    if (expectedRevision != current.revision) {
      throw const DraftRepositoryException(
        DraftRepositoryFailureReason.conflict,
      );
    }
    return current = current.withInstagramPublication(
      publication,
      updatedAt: current.updatedAt.add(const Duration(seconds: 1)),
    );
  }

  @override
  Future<void> delete(String draftId) async {
    deletedIds.add(draftId);
  }
}

final class _GatedDraftSaveRepository implements LocalPostDraftRepository {
  final _gate = Completer<void>();
  DraftWriteRequest? request;
  int saveCalls = 0;
  LocalPostDraft? saved;

  void complete() => _gate.complete();

  @override
  Future<LocalPostDraft> save(DraftWriteRequest request) async {
    saveCalls++;
    this.request = request;
    await _gate.future;
    return saved = LocalPostDraft(
      id: request.id,
      owner: request.owner,
      kind: request.kind,
      createdAt: DateTime.utc(2026, 8, 4),
      updatedAt: DateTime.utc(2026, 8, 4),
      content: request.content,
      schedule: request.schedule,
      media: const [],
    );
  }

  @override
  Future<List<LocalPostDraft>> list() async => [?saved];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LocalPostDraft _originDraft(
  AccountKey owner, {
  InstagramPostImportSource? instagramImport,
}) => LocalPostDraft(
  id: '00000000-0000-4000-8000-000000000010',
  owner: owner,
  kind: LocalPostDraftKind.standard,
  createdAt: DateTime.utc(2026, 8, 4, 10),
  updatedAt: DateTime.utc(2026, 8, 4, 11),
  content: const StandardDraftContent(
    text: 'Retry this post',
    languages: ['en'],
  ),
  schedule: const DraftScheduleIntent.now(),
  media: const [],
  instagramImport: instagramImport,
);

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

Future<void> _pumpUntilPostEnabled(WidgetTester tester) async {
  for (var i = 0; i < 200; i += 1) {
    await tester.pump(const Duration(milliseconds: 20));
    final buttons = find.widgetWithText(ChunkyButton, 'Post').evaluate();
    if (buttons.isEmpty) continue;
    final button = tester.widget<ChunkyButton>(
      find.widgetWithText(ChunkyButton, 'Post'),
    );
    if (button.onPressed != null) return;
  }
  fail('Timed out waiting for Post button to be enabled');
}

Post _post(String text) {
  return Post(
    uri: 'at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
    cid: 'bafy123',
    rkey: '3lf2abc',
    text: text,
    tags: const [],
    likeCount: 0,
    repostCount: 0,
    replyCount: 0,
    viewerHasLiked: false,
    viewerHasReposted: false,
    viewerHasSaved: false,
    sponsored: false,
    createdAt: DateTime(2026, 5, 22, 12),
    indexedAt: DateTime(2026, 5, 22, 12, 1),
    author: PostAuthor(did: 'did:plc:alice', handle: 'alice.example'),
  );
}

final ThemeData _testTheme =
    ThemeData.from(
      colorScheme: const ColorScheme.light(
        primary: BrandColors.cobalt,
        onSurface: BrandColors.ink,
        onSurfaceVariant: BrandColors.ink2,
        outline: BrandColors.ink3,
        outlineVariant: BrandColors.ink4,
        error: BrandColors.red,
      ),
    ).copyWith(
      scaffoldBackgroundColor: BrandColors.paper,
      extensions: const [
        SpacingTheme(),
        RadiusTheme(),
        DurationTheme(),
        BrandShadowTheme(),
        BrandSwatchTheme(),
        SemanticColorsTheme(
          error: BrandColors.red,
          warning: BrandColors.butter,
          success: BrandColors.moss,
          info: BrandColors.cobalt,
          errorSurface: BrandColors.redSoft,
          warningSurface: BrandColors.butter,
          successSurface: BrandColors.moss,
          infoSurface: BrandColors.cobaltSoft,
        ),
      ],
    );
