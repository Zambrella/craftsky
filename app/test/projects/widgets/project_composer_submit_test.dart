import 'dart:async';
import 'dart:typed_data';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/drafts/composer/draft_composer_hydrator.dart';
import 'package:craftsky_app/drafts/data/local_post_draft_repository.dart';
import 'package:craftsky_app/drafts/models/draft_media_descriptor.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/drafts/providers/local_post_draft_repository_provider.dart';
import 'package:craftsky_app/feed/data/post_api_client.dart';
import 'package:craftsky_app/feed/models/bluesky_cross_post.dart';
import 'package:craftsky_app/feed/models/create_post_image.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/feed/providers/composer_images_provider.dart';
import 'package:craftsky_app/feed/providers/post_api_client_provider.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/projects/composer/project_composer_fields.dart';
import 'package:craftsky_app/projects/data/project_bluesky_api.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/widgets/project_bluesky_editor.dart';
import 'package:craftsky_app/projects/widgets/project_composer_detail_page.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/projects/widgets/project_pattern_editor.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/media/uploaded_image_blob.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/rich_text/data/facet_suggestion_repository.dart';
import 'package:craftsky_app/shared/rich_text/data/mock_facet_suggestion_repository.dart';
import 'package:craftsky_app/shared/rich_text/providers/facet_suggestion_providers.dart';
import 'package:craftsky_app/shared/rich_text/widgets/facet_autocomplete_editor.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../fakes/recording_messenger.dart';
import '../../feed/fakes/fake_post_repository.dart';

void main() {
  testWidgets(
    'AT-003, AT-006 and AT-008 publish the reviewed Bluesky caption',
    (
      tester,
    ) async {
      final registry = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final messenger = RecordingMessenger();
      final repo = FakePostRepository(
        onCreateWithFacets: ({
          required text,
          reply,
          project,
          images,
          facets,
        }) async => _post(text: text, project: project),
      )..createBlueskyOutcome = BlueskyCrossPostOutcome.projectRestricted;
      final dio = Dio();
      addTearDown(dio.close);
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.path, '/v1/projects/bluesky/status');
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {'authorized': true},
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(registry),
            ),
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            facetAutocompleteDebounceProvider.overrideWithValue(Duration.zero),
            accountSuggestionRepositoryProvider.overrideWithValue(
              const MockAccountSuggestionRepository(
                accounts: [
                  AccountSuggestion(
                    did: 'did:plc:bob',
                    handle: 'bob.craftsky.social',
                    displayName: 'Bob',
                    avatar: null,
                    isCraftskyProfile: true,
                  ),
                ],
              ),
            ),
            hashtagSuggestionRepositoryProvider.overrideWithValue(
              const MockHashtagSuggestionRepository(
                hashtags: [HashtagSuggestion(tag: 'Knitting', postCount: 7)],
              ),
            ),
            projectBlueskyApiProvider.overrideWithValue(ProjectBlueskyApi(dio)),
            composerImagesProvider('bluesky-composer').overrideWithValue(
              ComposerImagesState(
                images: [
                  ComposerImageDraft(
                    id: 'image-1',
                    fileName: 'hoop.jpg',
                    mimeType: 'image/jpeg',
                    altText: 'Finished embroidery hoop',
                    previewBytes: img.encodeJpg(img.Image(width: 1, height: 1)),
                    phase: const ImageUploaded(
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
          child: MessengerScope(
            messenger: messenger,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const ProjectComposerSheet(composerId: 'bluesky-composer'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _selectCraft(tester, 'Embroidery');
      await _goNext(tester);
      await tester.enterText(_bodyTextField(), 'Finished my hoop');
      final share = find.byKey(const Key('composer-bluesky-control'));
      final sharingCheck = find.descendant(
        of: share,
        matching: find.byIcon(CraftskyIconsBold.check),
      );
      expect(sharingCheck, findsNothing);
      await tester.ensureVisible(share);
      await tester.tap(share);
      await tester.pumpAndSettle();

      final caption = find.byKey(const Key('project-bluesky-caption'));
      final detail = find.byType(ProjectComposerDetailPage);
      expect(
        ModalRoute.of(tester.element(detail)),
        isA<MaterialPageRoute<ProjectBlueskyEdit>>(),
      );
      expect(find.byType(BackButton), findsOneWidget);
      expect(
        find.ancestor(of: caption, matching: find.byType(BrandTextField)),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(caption).controller!.text,
        'Finished my hoop',
      );
      expect(find.text('Project card preview'), findsOneWidget);
      expect(find.text('16 of 300 characters'), findsOneWidget);
      final cover = find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.semanticLabel == 'Finished embroidery hoop',
      );
      expect(cover, findsOneWidget);
      expect(
        tester
            .widget<AspectRatio>(
              find
                  .ancestor(of: cover, matching: find.byType(AspectRatio))
                  .first,
            )
            .aspectRatio,
        2,
      );
      await tester.enterText(caption, '  A 🧶 @bo');
      await tester.pumpAndSettle();
      await tester.tap(find.text('@bob.craftsky.social'));
      await tester.pumpAndSettle();
      final controller =
          tester.widget<TextField>(caption).controller!
              as FacetTextEditingController;
      expect(controller.text, '  A 🧶 @bob.craftsky.social ');

      await tester.enterText(caption, '${controller.text}#knit');
      await tester.pumpAndSettle();
      await tester.tap(find.text('#Knitting'));
      await tester.pumpAndSettle();
      expect(controller.text, '  A 🧶 @bob.craftsky.social #Knitting ');
      final captionContext = tester.element(caption);
      final theme = Theme.of(captionContext);
      final spans = controller.buildTextSpan(
        context: captionContext,
        withComposing: false,
        style: theme.textTheme.bodyLarge,
      );
      expect(
        spans.children!
            .whereType<TextSpan>()
            .where((span) => span.style?.color == theme.colorScheme.primary)
            .map((span) => span.text),
        ['@bob.craftsky.social', '#Knitting'],
      );

      const blueskyCaption =
          'A 🧶 @bob.craftsky.social #Knitting https://a.test/%ZZ https://b.test';
      await tester.enterText(
        caption,
        '${controller.text}https://a.test/%ZZ https://b.test  ',
      );
      await tester.tap(find.byKey(const Key('project-bluesky-confirm')));
      await tester.pumpAndSettle();
      await _pumpUntilPostEnabled(tester);
      expect(sharingCheck, findsOneWidget);
      final sponsor = find.byKey(const Key('composer-sponsored-control'));
      await tester.ensureVisible(sponsor);
      await tester.tap(sponsor);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sponsored'));
      await tester.pumpAndSettle();
      expect(caption, findsNothing);

      final postButton = find.widgetWithText(ChunkyButton, 'Post');
      await tester.tap(postButton);
      await tester.pumpAndSettle();
      expect(repo.lastCreateBlueskyCrossPost, isNull);
      expect(
        tester.widget<TextField>(caption).controller!.text,
        '  $blueskyCaption  ',
      );
      expect(find.text('Sponsored'), findsOneWidget);
      await tester.tap(find.byKey(const Key('project-bluesky-confirm')));
      await tester.pumpAndSettle();
      await _pumpUntilPostEnabled(tester);
      await tester.tap(postButton);
      await tester.pumpAndSettle();

      expect(
        repo.lastCreateBlueskyCrossPost?.text,
        'Sponsored\n\n$blueskyCaption',
      );
      final facets = repo.lastCreateBlueskyCrossPost!.facets!;
      expect(facets, [
        {
          'index': {'byteStart': 18, 'byteEnd': 38},
          'features': [
            {r'$type': 'app.bsky.richtext.facet#mention', 'did': 'did:plc:bob'},
          ],
        },
        {
          'index': {'byteStart': 39, 'byteEnd': 48},
          'features': [
            {r'$type': 'app.bsky.richtext.facet#tag', 'tag': 'Knitting'},
          ],
        },
        {
          'index': {'byteStart': 68, 'byteEnd': 82},
          'features': [
            {r'$type': 'app.bsky.richtext.facet#link', 'uri': 'https://b.test'},
          ],
        },
      ]);
      expect(
        messenger.calls,
        contains((
          'info',
          'Posted to CraftSky. The Bluesky post failed because this project '
              'cannot be shared publicly.',
          null,
        )),
      );
    },
  );

  testWidgets('Bluesky detail keeps the count and keyboard Done visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ProjectBlueskyEditor(
            caption: '  Hello  ',
            selected: false,
            sponsored: true,
            title: 'Woven scarf',
            description: 'My first weaving project',
          ),
        ),
      ),
    );
    expect(find.text('16 of 300 characters'), findsOneWidget);
    final field = find.byKey(const Key('project-bluesky-caption'));
    expect(
      tester.widget<TextField>(field).textInputAction,
      TextInputAction.newline,
    );

    final preview = find.byType(Card);
    expect(
      find.descendant(of: preview, matching: find.byType(Image)),
      findsNothing,
    );
    final card = tester.widget<Card>(preview);
    final swatches = Theme.of(tester.element(preview))
        .extension<BrandSwatchTheme>()!;
    expect(card.margin, EdgeInsets.zero);
    expect(card.color, swatches.paper2);
    expect(
      card.shape,
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: swatches.borderHair),
      ),
    );

    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(field, 'x' * 300);
    tester.view.viewInsets = FakeViewPadding(
      bottom: 300 * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();
    expect(find.text('311 of 300 characters'), findsOneWidget);
    expect(
      find.text('Use at most 300 characters and 3,000 UTF-8 bytes.'),
      findsOneWidget,
    );
    final done = find.byKey(const Key('form-keyboard-done'));
    final confirm = find.byKey(const Key('project-bluesky-confirm'));
    expect(done.hitTestable(), findsOneWidget);
    expect(confirm, findsNothing);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isFalse);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChunkyButton>(
            find.descendant(of: confirm, matching: find.byType(ChunkyButton)),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('AT-012 saves and reopens refreshed project details and source', (
    tester,
  ) async {
    final registry = SessionRegistry.empty().upsertAndActivate(
      token: 'alice-token',
      did: 'did:plc:alice',
      handle: 'alice.test',
    );
    final lease = registry.activeLease!;
    const makeUri = 'at://did:plc:alice/social.craftsky.feed.post/earlier';
    const latestUri = 'at://did:plc:alice/social.craftsky.feed.post/latest';
    const craft = ProjectOptionCatalogs.embroideryCraftToken;
    const latest = Project(
      common: ProjectCommon(craftType: craft, title: 'Latest hoop'),
    );
    final now = DateTime.utc(2026, 8, 4);
    final draft = LocalPostDraft(
      id: 'refresh-draft',
      owner: lease.session.account,
      kind: LocalPostDraftKind.project,
      createdAt: now,
      updatedAt: now,
      content: ProjectDraftContent(
        body: 'Keep this caption',
        languages: const ['en'],
        knownProjectFieldValues: const {
          ProjectComposerFields.craftType: craft,
          ProjectComposerFields.title: 'Earlier hoop',
        },
        projectUpdateSource: ProjectUpdateSource.fromMap(
          const {'makeUri': makeUri, 'previousUri': makeUri},
        ),
      ),
      schedule: const DraftScheduleIntent.now(),
      media: const [],
    );
    final drafts = _RevisionDraftRepository(draft);
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
    addTearDown(dio.close);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: {
                'source': {
                  'postRef': {
                    'uri': latestUri,
                    'did': 'did:plc:alice',
                    'rkey': 'latest',
                  },
                  'makeUri': makeUri,
                  'displayName': 'Latest hoop',
                },
                'update': {'makeUri': makeUri, 'previousUri': latestUri},
                'project': latest.toMap(),
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(
            _RegistryStorage(registry),
          ),
          accountLocalPostDraftRepositoryProvider(lease.session.account)
              .overrideWith((ref) async => drafts),
          projectRelationshipsApiProvider.overrideWithValue(
            ProjectRelationshipsApi(dio),
          ),
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
        ],
        child: MessengerScope(
          messenger: RecordingMessenger(),
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Consumer(
              builder: (context, ref, _) {
                final session = ref.watch(sessionRegistryProvider);
                return Scaffold(
                  body: TextButton(
                    onPressed: !session.hasValue
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ProjectComposerSheet(
                                draftSeed: LocalPostDraftSeed(
                                  draft: drafts.current,
                                  media: const [],
                                ),
                                draftOwner: lease,
                              ),
                            ),
                          ),
                    child: const Text('Open saved update'),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open saved update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Load latest details'));
    await tester.pumpAndSettle();
    final save = find.widgetWithText(TextButton, 'Save changes');
    expect(tester.widget<TextButton>(save).onPressed, isNotNull);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(drafts.expectedRevisions, [draft.revision]);
    final saved = drafts.current.content as ProjectDraftContent;
    expect(saved.body, 'Keep this caption');
    expect(saved.updateProjectSnapshot?.common.title, 'Latest hoop');
    expect(saved.projectUpdateSource?.previousUri.value, latestUri);
    await tester.tap(find.text('Open saved update'));
    await tester.pumpAndSettle();
    expect(find.text('Load latest details'), findsNothing);
    expect(find.text('Keep this caption'), findsOneWidget);
  });

  testWidgets('AT-004 submits a valid common-only embroidery project', (
    tester,
  ) async {
    String? capturedText;
    PostReply? capturedReply;
    Project? capturedProject;
    List<CreatePostImage>? capturedImages;
    List<Map<String, dynamic>>? capturedFacets;
    final repo = FakePostRepository(
      onCreateWithFacets:
          ({required text, reply, project, images, facets}) async {
            capturedText = text;
            capturedReply = reply;
            capturedProject = project;
            capturedImages = images;
            capturedFacets = facets;
            return _post(text: text, project: project);
          },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          composerImagesProvider('project-composer').overrideWithValue(
            const ComposerImagesState(
              images: [
                ComposerImageDraft(
                  id: 'image-1',
                  fileName: 'hoop.jpg',
                  mimeType: 'image/jpeg',
                  altText: 'Finished embroidery hoop on a table',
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
        child: MessengerScope(
          messenger: RecordingMessenger(),
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ProjectComposerSheet(composerId: 'project-composer'),
          ),
        ),
      ),
    );

    await _selectCraft(tester, 'Embroidery');
    await _goNext(tester);
    await _goNext(tester);
    await tester.enterText(
      _bodyTextField(),
      'Finished my hoop #embroidery',
    );
    await _pumpUntilPostEnabled(tester);
    await tester.ensureVisible(
      find.byKey(const Key('composer-sponsored-control')),
    );
    await tester.tap(
      find.byKey(const Key('composer-sponsored-control')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sponsored'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChunkyButton, 'Post'));
    await tester.pumpAndSettle();

    expect(capturedText, 'Finished my hoop #embroidery');
    expect(repo.lastCreateSponsored, isTrue);
    expect(capturedReply, isNull);
    expect(capturedImages, hasLength(1));
    expect(capturedImages!.single.alt, 'Finished embroidery hoop on a table');
    expect(capturedProject, isNotNull);
    expect(
      capturedProject!.common.craftType,
      ProjectOptionCatalogs.embroideryCraftToken,
    );
    expect(capturedProject!.common.duration, isNull);
    expect(capturedProject!.details, isNull);
    expect(capturedProject!.common.title, isNull);
    expect(capturedProject!.common.materials, isNull);
    expect(capturedProject!.common.colors, isNull);
    expect(capturedProject!.common.designTags, isNull);
    expect(capturedFacets, isNotNull);
    expect(
      capturedFacets!.expand((facet) => facet['features']! as List<dynamic>),
      contains(
        predicate<Object?>(
          (feature) =>
              feature is Map<String, dynamic> &&
              feature[r'$type'] == 'app.bsky.richtext.facet#tag' &&
              feature['tag'] == 'embroidery',
          'tag facet for #embroidery',
        ),
      ),
    );
  });

  testWidgets('AT-007 submits non-empty metadata and pattern fields', (
    tester,
  ) async {
    Project? capturedProject;
    final repo = FakePostRepository(
      onCreateWithFacets:
          ({required text, reply, project, images, facets}) async {
            capturedProject = project;
            return _post(text: text, project: project);
          },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          composerImagesProvider('metadata-composer').overrideWithValue(
            const ComposerImagesState(
              images: [
                ComposerImageDraft(
                  id: 'image-1',
                  fileName: 'dress.jpg',
                  mimeType: 'image/jpeg',
                  altText: 'Blue handmade dress',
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
        child: MessengerScope(
          messenger: RecordingMessenger(),
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ProjectComposerSheet(composerId: 'metadata-composer'),
          ),
        ),
      ),
    );

    await _selectCraft(tester, 'Sewing');
    await _openDetail(
      tester,
      const Key('project-composer-pattern-details-action'),
    );
    await tester.enterText(_patternNameTextField(), 'Garden dress');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('pattern-url-input')),
      'https://patterns.example/garden-dress',
    );
    final selfDrafted = find.byKey(
      const Key('project-composer-self-drafted-switch'),
    );
    await tester.ensureVisible(selfDrafted);
    await tester.pumpAndSettle();
    await tester.tap(selfDrafted);
    final addPattern = find.text('Add another pattern');
    await tester.ensureVisible(addPattern);
    await tester.tap(addPattern);
    await tester.pumpAndSettle();
    final secondPattern = find.byType(ProjectPatternEditor);
    final secondName = find
        .descendant(of: secondPattern, matching: find.byType(TextField))
        .first;
    final secondLink = find.descendant(
      of: secondPattern,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.keyboardType == TextInputType.url,
      ),
    );
    await tester.ensureVisible(secondName);
    await tester.enterText(secondName, '#Sleeves');
    await tester.enterText(secondName, '');
    await tester.ensureVisible(secondLink);
    await tester.enterText(secondLink, 'patterns.example/sleeves');
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a full link'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await _openDetail(
      tester,
      const Key('project-composer-craft-details-action'),
    );
    await tester.tap(find.byKey(const Key('additionalCrafts-select-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('additionalCrafts-search-input')),
      'Knitting',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Knitting'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sewingProjectType-select-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('sewingProjectType-search-input')),
      'other',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('project-custom-subtype')),
      '  Drafting weights  ',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await tester.enterText(_bodyTextField(), 'Finished a dress');
    await _pumpUntilPostEnabled(tester);

    await tester.tap(find.widgetWithText(ChunkyButton, 'Post'));
    await tester.pumpAndSettle();

    expect(capturedProject, isNull);
    expect(find.textContaining('Enter a full link'), findsOneWidget);
    await tester.ensureVisible(secondLink);
    await tester.enterText(secondLink, 'https://patterns.example/sleeves');
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a full link'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    await _pumpUntilPostEnabled(tester);
    await tester.tap(find.widgetWithText(ChunkyButton, 'Post'));
    await tester.pumpAndSettle();

    expect(capturedProject, isNotNull);
    final common = capturedProject!.common;
    expect(common.materials, isNull);
    expect(common.colors, isNull);
    expect(common.designTags, isNull);
    expect(
      common.additionalCrafts?.single.craftType,
      ProjectOptionCatalogs.knittingCraftToken,
    );
    final details = capturedProject!.details! as SewingProjectDetails;
    expect(details.projectType, 'social.craftsky.project.defs#other');
    expect(details.projectSubtype, 'Drafting weights');
    expect(common.patterns, hasLength(2));
    expect(common.patterns!.first.name, 'Garden dress');
    expect(
      common.patterns!.first.url,
      'https://patterns.example/garden-dress',
    );
    expect(common.patterns!.first.selfDrafted, isTrue);
    expect(common.patterns!.last.name, isNull);
    expect(common.patterns!.last.url, 'https://patterns.example/sleeves');
  });

  testWidgets(
    'IT-015 account switch during project upload prevents create',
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
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(registry),
            ),
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            composerImagesProvider(
              'project-account-switch',
            ).overrideWithValue(
              ComposerImagesState(
                images: [
                  ComposerImageDraft(
                    id: 'image-1',
                    fileName: 'work.jpg',
                    mimeType: 'image/jpeg',
                    altText: 'Project work',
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
                onCreateWithFacets:
                    ({required text, reply, project, images, facets}) async {
                      createCalls += 1;
                      return _post(text: text, project: project);
                    },
              ),
            ),
          ],
          child: MessengerScope(
            messenger: RecordingMessenger(),
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const ProjectComposerSheet(
                composerId: 'project-account-switch',
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProjectComposerSheet)),
      );
      await container.read(sessionRegistryProvider.future);
      await tester.pumpAndSettle();
      await _selectCraft(tester, 'Embroidery');
      await _goNext(tester);
      await _goNext(tester);
      await tester.enterText(_bodyTextField(), 'Alice project');
      await _pumpUntilPostEnabled(tester);

      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await _pumpUntil(tester, () => upload.uploadCalls == 1);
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
    'eight-photo draft snapshots and retries a project submission',
    (tester) async {
      final registry = SessionRegistry.empty().upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
      );
      final lease = registry.activeLease!;
      final projectBytes = Uint8List.fromList(
        img.encodePng(img.Image(width: 1, height: 1)),
      );
      final origin = _projectOriginDraft(
        lease.session.account,
        projectBytes,
      );
      final drafts = _RevisionDraftRepository(origin);
      final finishDeletion = Completer<void>();
      drafts.deleteGate = finishDeletion.future;
      final upload = _ImmediatePostApiClient();
      final messenger = RecordingMessenger();
      var createCalls = 0;
      final submittedImageCounts = <int>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(registry),
            ),
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            accountLocalPostDraftRepositoryProvider(
              lease.session.account,
            ).overrideWith((ref) async => drafts),
            postApiClientProvider.overrideWith((ref) => upload),
            postRepositoryProvider.overrideWithValue(
              FakePostRepository(
                onCreateWithFacets:
                    ({required text, reply, project, images, facets}) async {
                      submittedImageCounts.add(images?.length ?? 0);
                      createCalls += 1;
                      if (createCalls == 1) {
                        throw StateError('network unavailable');
                      }
                      return _post(text: text, project: project);
                    },
              ),
            ),
          ],
          child: MessengerScope(
            messenger: messenger,
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<Post?>(
                        builder: (_) => ProjectComposerSheet(
                          composerId: 'project-retry',
                          draftSeed: LocalPostDraftSeed(
                            draft: origin,
                            media: [
                              for (final descriptor in origin.media)
                                HydratedDraftMedia(
                                  descriptor: descriptor,
                                  bytes: projectBytes,
                                ),
                            ],
                          ),
                          draftOwner: lease,
                        ),
                      ),
                    ),
                    child: const Text('Open project draft'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open project draft'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ProjectComposerSheet)),
      );
      await container.read(sessionRegistryProvider.future);
      await tester.pumpAndSettle();
      await _goNext(tester);
      await _goNext(tester);
      await _pumpUntilPostEnabled(tester);

      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await _pumpUntil(
        tester,
        () => messenger.calls.any((call) => call.$1 == 'error'),
      );
      expect(
        messenger.calls.last.$2,
        'Couldn’t upload photo 2. Try posting again or replace this photo.',
      );
      expect(createCalls, 0);
      expect(drafts.deletedIds, isEmpty);
      await tester.pumpAndSettle();
      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await _pumpUntil(tester, () => createCalls == 1);
      await tester.pumpAndSettle();

      expect(createCalls, 1);
      expect(drafts.expectedRevisions, [1, 2]);
      expect(drafts.deletedIds, isEmpty);
      expect(find.byType(ProjectComposerSheet), findsOneWidget);

      tester
          .widget<ChunkyButton>(find.widgetWithText(ChunkyButton, 'Post'))
          .onPressed!();
      await _pumpUntil(tester, () => drafts.deletedIds.isNotEmpty);

      expect(find.byType(ProjectComposerSheet), findsOneWidget);
      finishDeletion.complete();
      await tester.pumpAndSettle();

      expect(createCalls, 2);
      expect(submittedImageCounts, [8, 8]);
      expect(upload.uploadCalls, 9);
      expect(drafts.expectedRevisions, [1, 2, 3]);
      expect(drafts.deletedIds, [origin.id]);
      expect(find.byType(ProjectComposerSheet), findsNothing);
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
    return const UploadedImageBlob(
      blob: UploadedBlob(
        type: 'blob',
        ref: UploadedBlobRef(link: 'bafkimage'),
        mimeType: 'image/jpeg',
        size: 3,
      ),
      cid: 'bafkimage',
      mime: 'image/jpeg',
      size: 3,
    );
  }
}

final class _ImmediatePostApiClient extends PostApiClient {
  new() : super(Dio());

  int uploadCalls = 0;

  @override
  Future<UploadedImageBlob> uploadImage({
    required List<int> bytes,
    required String mimeType,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    uploadCalls += 1;
    if (uploadCalls == 2) {
      throw const ApiBadRequest(
        'image_upload_failed',
        details: ApiFailureDetails(statusCode: 413),
      );
    }
    return UploadedImageBlob(
      blob: UploadedBlob(
        type: 'blob',
        ref: const UploadedBlobRef(link: 'bafkproject'),
        mimeType: mimeType,
        size: bytes.length,
      ),
      cid: 'bafkproject',
      mime: mimeType,
      size: bytes.length,
    );
  }
}

final class _RevisionDraftRepository implements LocalPostDraftRepository {
  new(this.current);

  LocalPostDraft current;
  final List<int?> expectedRevisions = [];
  final List<String> deletedIds = [];
  Future<void>? deleteGate;

  @override
  Future<List<LocalPostDraft>> list() async => [current];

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
      media: current.media,
      revision: current.revision + 1,
    );
  }

  @override
  Future<void> delete(String draftId) async {
    deletedIds.add(draftId);
    await deleteGate;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LocalPostDraft _projectOriginDraft(AccountKey owner, Uint8List bytes) {
  return LocalPostDraft(
    id: '00000000-0000-4000-8000-000000000020',
    owner: owner,
    kind: LocalPostDraftKind.project,
    createdAt: DateTime.utc(2026, 8, 4, 10),
    updatedAt: DateTime.utc(2026, 8, 4, 11),
    content: const ProjectDraftContent(
      body: 'Retry this project',
      languages: ['en'],
      knownProjectFieldValues: {
        ProjectComposerFields.craftType:
            ProjectOptionCatalogs.embroideryCraftToken,
        ProjectComposerFields.status: 'finished',
      },
    ),
    schedule: const DraftScheduleIntent.now(),
    media: [
      for (var index = 0; index < 8; index++)
        DraftMediaDescriptor(
          mediaId:
              '00000000-0000-4000-8000-'
              '${(index + 21).toString().padLeft(12, '0')}',
          storageRevision: '00000000-0000-4000-8000-000000000022',
          storageFileName: 'project-$index.png',
          displayFileName: 'project.png',
          mimeType: 'image/png',
          byteLength: bytes.length,
          sha256: sha256.convert(bytes).toString(),
          width: 1,
          height: 1,
          altText: 'Project image $index',
          order: index,
        ),
    ],
  );
}

Future<void> _pumpUntilPostEnabled(WidgetTester tester) async {
  for (var i = 0; i < 200; i += 1) {
    await tester.pump(const Duration(milliseconds: 20));
    final button = tester.widget<ChunkyButton>(
      find.widgetWithText(ChunkyButton, 'Post'),
    );
    if (button.onPressed != null) return;
  }
  fail('Timed out waiting for Post button to be enabled');
}

Finder _bodyTextField() {
  return find.descendant(
    of: find.byKey(const Key('project-composer-body-editor')),
    matching: find.byType(TextField),
  );
}

Finder _patternNameTextField() {
  return find.descendant(
    of: find.byKey(const Key('project-composer-pattern-name-editor')),
    matching: find.byType(TextField),
  );
}

Future<void> _goNext(WidgetTester tester) async {
  await tester.ensureVisible(
    find.byKey(const Key('project-composer-body-editor')),
  );
  await tester.pumpAndSettle();
}

Future<void> _openDetail(WidgetTester tester, Key key) async {
  final action = find.byKey(key);
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
}

Future<void> _selectCraft(WidgetTester tester, String craftLabel) async {
  final craftDropdown = find.byKey(const Key('craftType-select-button'));
  await tester.ensureVisible(craftDropdown);
  await tester.pumpAndSettle();
  await tester.tap(craftDropdown);
  await tester.pumpAndSettle();
  final search = find.byKey(const Key('craftType-search-input'));
  if (search.evaluate().isNotEmpty) {
    await tester.enterText(search, craftLabel);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.widgetWithText(ListTile, craftLabel));
  await tester.pumpAndSettle();
}

Post _post({required String text, Project? project}) {
  final now = DateTime.utc(2026, 6, 11);
  return Post(
    uri: 'at://did:plc:alice/social.craftsky.feed.post/3lf2abc',
    cid: 'bafyreibazjzrzibga2jwt5co2yus7j2w6p3n3cb6nn4njvkzcxwrlfvula',
    rkey: '3lf2abc',
    text: text,
    tags: const [],
    createdAt: now,
    indexedAt: now,
    author: PostAuthor(did: 'did:plc:alice', handle: 'alice.example'),
    likeCount: 0,
    repostCount: 0,
    replyCount: 0,
    viewerHasLiked: false,
    viewerHasReposted: false,
    viewerHasSaved: false,
    sponsored: false,
    project: project,
  );
}
