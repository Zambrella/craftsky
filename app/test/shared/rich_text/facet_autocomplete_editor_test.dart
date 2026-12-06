import 'package:cached_network_image/cached_network_image.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/image/image_cache_providers.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/rich_text/data/facet_suggestion_repository.dart';
import 'package:craftsky_app/shared/rich_text/data/mock_facet_suggestion_repository.dart';
import 'package:craftsky_app/shared/rich_text/providers/facet_suggestion_providers.dart';
import 'package:craftsky_app/shared/rich_text/widgets/facet_autocomplete_editor.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/image_cache_fakes.dart';
import '../../fakes/recording_messenger.dart';

void main() {
  testWidgets(
    'AT-002 a lost exact target frees a slot without removing its link',
    (
      tester,
    ) async {
      const base = 'https://app.craftsky.social/posts/did:plc:alice/';
      final dio = _projectDio(
        unavailable: {'make0'},
        suggestions: ['replacement'],
      );
      addTearDown(dio.close);
      final labelText = List.generate(10, (index) => 'make$index').join(' ');
      final controller = FacetTextEditingController(text: labelText);
      addTearDown(controller.dispose);
      for (var index = 0; index < 10; index++) {
        controller.addProjectLink((
          start: index * 6,
          end: index * 6 + 5,
          url: '${base}make$index',
        ));
      }
      await tester.pumpWidget(
        _wrap(
          overrides: [
            projectRelationshipsApiProvider.overrideWithValue(
              ProjectRelationshipsApi(dio),
            ),
            facetAutocompleteDebounceProvider.overrideWithValue(Duration.zero),
          ],
          child: MessengerScope(
            messenger: RecordingMessenger(),
            child: FacetAutocompleteEditor(
              label: 'Caption',
              controller: controller,
              enableProjectLinks: true,
            ),
          ),
        ),
      );
      controller.openProjectSuggestions();
      await tester.pumpAndSettle();
      expect(
        find.ancestor(
          of: find.text('replacement'),
          matching: find.byType(Card),
        ),
        findsOneWidget,
      );
      expect(find.byIcon(CraftskyIcons.projectPost), findsOneWidget);
      await tester.tap(find.text('replacement'));
      await tester.pumpAndSettle();
      expect(controller.projectLinks.map((link) => link.url), [
        for (var index = 0; index < 10; index++) '${base}make$index',
        '${base}replacement',
      ]);
    },
  );

  testWidgets('AT-003 offers conversion after an unrelated post URL', (
    tester,
  ) async {
    const base = 'https://app.craftsky.social/posts/did:plc:alice/';
    const ordinary = '${base}ordinary';
    const project = '${base}project';
    final dio = _projectDio(unavailable: {'ordinary'});
    addTearDown(dio.close);
    final controller = FacetTextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _wrap(
        overrides: [
          projectRelationshipsApiProvider.overrideWithValue(
            ProjectRelationshipsApi(dio),
          ),
        ],
        child: FacetAutocompleteEditor(
          label: 'Caption',
          controller: controller,
          enableProjectLinks: true,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '$ordinary $project');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Link to project'));
    await tester.pumpAndSettle();
    expect(controller.text, '$ordinary project');
    expect(controller.projectLinks.single.url, project);
  });

  testWidgets(
    'shared budget paints excess tags as prose and frees deleted slots',
    (tester) async {
      final controller = FacetTextEditingController(
        text: '#tenth #overflow #TAG0',
      );
      addTearDown(controller.dispose);
      var prefix = List.generate(9, (index) => 'tag$index');
      Future<void> render() => tester.pumpWidget(
        _wrap(
          overrides: [],
          child: FacetAutocompleteEditor(
            label: 'Pattern',
            controller: controller,
            precedingHashtags: () => prefix,
          ),
        ),
      );
      await render();
      final context = tester.element(find.byType(TextField));
      List<String?> colored() => controller
          .buildTextSpan(context: context, withComposing: false)
          .children!
          .whereType<TextSpan>()
          .where((span) => span.style?.color != null)
          .map((span) => span.text)
          .toList();
      expect(colored(), ['#tenth', '#TAG0']);
      prefix = [];
      await render();
      expect(colored(), ['#tenth', '#overflow', '#TAG0']);
    },
  );

  testWidgets('autocomplete cannot bypass text limits', (tester) async {
    final controller = FacetTextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _wrap(
        overrides: [
          facetAutocompleteDebounceProvider.overrideWithValue(Duration.zero),
          hashtagSuggestionRepositoryProvider.overrideWithValue(
            const MockHashtagSuggestionRepository(
              hashtags: [
                HashtagSuggestion(tag: 'MeMadeMay', postCount: 9),
              ],
            ),
          ),
        ],
        child: FacetAutocompleteEditor(
          label: 'Pattern',
          controller: controller,
          maxLength: 5,
          maxBytes: 5,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '#me');
    await tester.pumpAndSettle();
    await tester.tap(find.text('#MeMadeMay'));
    await tester.pump();
    expect(controller.text, '#me');
  });

  group('FacetAutocompleteEditor', () {
    testWidgets(
      'AT-003 shows mention suggestions and inserts selected handle',
      (tester) async {
        final controller = FacetTextEditingController();
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          _wrap(
            overrides: [
              profileImageCacheManagerProvider.overrideWithValue(
                FakeBaseCacheManager(),
              ),
              facetAutocompleteDebounceProvider.overrideWithValue(
                Duration.zero,
              ),
              accountSuggestionRepositoryProvider.overrideWithValue(
                const MockAccountSuggestionRepository(
                  accounts: [
                    AccountSuggestion(
                      did: 'did:plc:alicia',
                      handle: 'alicia.craftsky.social',
                      displayName: 'Alicia',
                      avatar: 'https://example.com/alicia.jpg',
                      isCraftskyProfile: true,
                    ),
                    AccountSuggestion(
                      did: 'did:plc:mallory',
                      handle: 'alice.elsewhere.example',
                      displayName: 'Mallory',
                      avatar: 'https://example.com/mallory.jpg',
                      viewerIsFollowing: true,
                    ),
                    AccountSuggestion(
                      did: 'did:plc:alice',
                      handle: 'alice.craftsky.social',
                      displayName: 'Alice',
                      avatar: 'https://example.com/alice.jpg',
                      isCraftskyProfile: true,
                      viewerIsFollowing: true,
                    ),
                  ],
                ),
              ),
            ],
            child: FacetAutocompleteEditor(
              label: 'Body',
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), '@ali');
        await tester.pumpAndSettle();

        expect(find.text('Alice'), findsOneWidget);
        expect(find.text('@alice.craftsky.social'), findsOneWidget);
        expect(find.text('Alicia'), findsOneWidget);
        expect(find.text('@alicia.craftsky.social'), findsOneWidget);
        expect(find.text('Mallory'), findsNothing);
        expect(find.text('@alice.elsewhere.example'), findsNothing);
        expect(
          tester
              .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
              .map((image) => image.imageUrl),
          orderedEquals([
            'https://example.com/alice.jpg',
            'https://example.com/alicia.jpg',
          ]),
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.label == 'Avatar for Alice',
          ),
          findsOneWidget,
        );

        final aliceTop = tester.getTopLeft(find.text('Alice')).dy;
        final aliciaTop = tester.getTopLeft(find.text('Alicia')).dy;
        expect(aliceTop, lessThan(aliciaTop));

        await tester.tap(find.text('@alice.craftsky.social'));
        await tester.pump();

        expect(controller.text, '@alice.craftsky.social ');
        expect(controller.selection.baseOffset, controller.text.length);
        expect(focusNode.hasFocus, isTrue);
      },
    );

    testWidgets(
      'AT-004 shows hashtag suggestions with counts '
      'and inserts representative spelling',
      (tester) async {
        final controller = FacetTextEditingController();
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          _wrap(
            overrides: [
              facetAutocompleteDebounceProvider.overrideWithValue(
                Duration.zero,
              ),
              hashtagSuggestionRepositoryProvider.overrideWithValue(
                const MockHashtagSuggestionRepository(
                  hashtags: [
                    HashtagSuggestion(tag: 'MeMadeMay', postCount: 9),
                    HashtagSuggestion(tag: 'MeMadeJune', postCount: 12),
                  ],
                ),
              ),
            ],
            child: FacetAutocompleteEditor(
              label: 'Body',
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), 'Before #mema');
        await tester.pumpAndSettle();

        expect(find.text('#MeMadeMay'), findsOneWidget);
        expect(find.text('9 posts'), findsOneWidget);
        expect(find.text('#MeMadeJune'), findsOneWidget);
        expect(find.text('12 posts'), findsOneWidget);
        expect(find.textContaining('in the last 28 days'), findsNothing);
        expect(find.byIcon(CraftskyIcons.trending), findsNWidgets(2));

        await tester.tap(find.text('#MeMadeMay'));
        await tester.pump();

        expect(controller.text, 'Before #MeMadeMay ');
        expect(controller.selection.baseOffset, controller.text.length);
        expect(focusNode.hasFocus, isTrue);
      },
    );

    for (final count in [0, 1]) {
      testWidgets('REG-004 retains existing composer count label for $count', (
        tester,
      ) async {
        final controller = FacetTextEditingController();
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);
        await tester.pumpWidget(
          _wrap(
            overrides: [
              facetAutocompleteDebounceProvider.overrideWithValue(
                Duration.zero,
              ),
              hashtagSuggestionRepositoryProvider.overrideWithValue(
                MockHashtagSuggestionRepository(
                  hashtags: [
                    HashtagSuggestion(tag: 'MeMadeMay', postCount: count),
                  ],
                ),
              ),
            ],
            child: FacetAutocompleteEditor(
              label: 'Body',
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), '#mema');
        await tester.pumpAndSettle();
        expect(find.text('#MeMadeMay'), findsOneWidget);
        expect(find.text('$count posts'), findsOneWidget);
        expect(find.textContaining('28 days'), findsNothing);
      });
    }

    testWidgets(
      'IR-001 styles active mention and hashtag tokens with theme primary '
      'color',
      (tester) async {
        final controller = FacetTextEditingController();
        final focusNode = FocusNode();
        addTearDown(controller.dispose);
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          _wrap(
            overrides: const [],
            child: FacetAutocompleteEditor(
              label: 'Body',
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        );

        await tester.enterText(find.byType(TextField), 'Hello @ali');
        final context = tester.element(find.byType(TextField));
        final theme = Theme.of(context);
        final mentionSpan = controller.buildTextSpan(
          context: context,
          style: theme.textTheme.bodyLarge,
          withComposing: false,
        );

        expect(
          _spanForText(mentionSpan, '@ali')?.style?.color,
          theme.colorScheme.primary,
        );

        await tester.enterText(find.byType(TextField), 'Casting on #sock');
        final hashtagSpan = controller.buildTextSpan(
          context: context,
          style: theme.textTheme.bodyLarge,
          withComposing: false,
        );

        expect(
          _spanForText(hashtagSpan, '#sock')?.style?.color,
          theme.colorScheme.primary,
        );

        await tester.enterText(
          find.byType(TextField),
          'Hello @ali and #sock done',
        );
        final persistentSpan = controller.buildTextSpan(
          context: context,
          style: theme.textTheme.bodyLarge,
          withComposing: false,
        );

        expect(
          _spanForText(persistentSpan, '@ali')?.style?.color,
          theme.colorScheme.primary,
        );
        expect(
          _spanForText(persistentSpan, '#sock')?.style?.color,
          theme.colorScheme.primary,
        );
      },
    );

    testWidgets('styles valid web URLs with theme primary color', (
      tester,
    ) async {
      final controller = FacetTextEditingController();
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        _wrap(
          overrides: const [],
          child: FacetAutocompleteEditor(
            label: 'Body',
            controller: controller,
            focusNode: focusNode,
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'See craftsky.social');
      final context = tester.element(find.byType(TextField));
      final theme = Theme.of(context);
      final validUrlSpan = controller.buildTextSpan(
        context: context,
        style: theme.textTheme.bodyLarge,
        withComposing: false,
      );

      expect(
        _spanForText(validUrlSpan, 'craftsky.social')?.style?.color,
        theme.colorScheme.primary,
      );

      await tester.enterText(find.byType(TextField), 'See craftsky');
      final partialUrlSpan = controller.buildTextSpan(
        context: context,
        style: theme.textTheme.bodyLarge,
        withComposing: false,
      );

      expect(_spanForText(partialUrlSpan, 'craftsky')?.style?.color, isNull);
    });

    testWidgets('positions suggestions below the active token start', (
      tester,
    ) async {
      final controller = FacetTextEditingController();
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        _wrap(
          overrides: [
            facetAutocompleteDebounceProvider.overrideWithValue(Duration.zero),
            accountSuggestionRepositoryProvider.overrideWithValue(
              const MockAccountSuggestionRepository(
                accounts: [
                  AccountSuggestion(
                    did: 'did:plc:alice',
                    handle: 'alice.craftsky.social',
                    displayName: 'Alice',
                    avatar: null,
                    isCraftskyProfile: true,
                  ),
                ],
              ),
            ),
          ],
          child: SizedBox(
            width: 480,
            child: FacetAutocompleteEditor(
              label: 'Body',
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        ),
      );

      const text = 'Leading words @ali';
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();

      final tokenStart = _tokenStartGlobalOffset(tester, text.indexOf('@'));
      expect(find.text('A'), findsOneWidget);
      expect(find.byType(CachedNetworkImage), findsNothing);
      final cardTopLeft = tester.getTopLeft(find.byType(Card));

      expect(cardTopLeft.dx, closeTo(tokenStart.dx, 1));
      expect(cardTopLeft.dy, greaterThan(tokenStart.dy));
      expect(tester.getRect(find.byType(Card)).width, closeTo(300, 1));
    });

    for (final mention in [false, true]) {
      testWidgets(
        '${mention ? 'profile' : 'hashtag'} suggestions avoid the keyboard '
        'and reposition',
        (tester) async {
          await _withSurfaceSize(tester, const Size(400, 800), () async {
            addTearDown(tester.view.resetViewInsets);
            final controller = FacetTextEditingController();
            addTearDown(controller.dispose);
            await tester.pumpWidget(
              _wrap(
                overrides: [
                  facetAutocompleteDebounceProvider.overrideWithValue(
                    Duration.zero,
                  ),
                  accountSuggestionRepositoryProvider.overrideWithValue(
                    const MockAccountSuggestionRepository(
                      accounts: [
                        AccountSuggestion(
                          did: 'did:plc:alice',
                          handle: 'alice.craftsky.social',
                          displayName: 'Alice',
                          avatar: null,
                          isCraftskyProfile: true,
                        ),
                      ],
                    ),
                  ),
                  hashtagSuggestionRepositoryProvider.overrideWithValue(
                    MockHashtagSuggestionRepository(
                      hashtags: [
                        for (var i = 0; i < 5; i++)
                          HashtagSuggestion(tag: 'example$i', postCount: i),
                      ],
                    ),
                  ),
                ],
                child: Padding(
                  padding: const EdgeInsets.only(top: 240),
                  child: FacetAutocompleteEditor(
                    label: 'Body',
                    controller: controller,
                  ),
                ),
              ),
            );
            await tester.enterText(
              find.byType(TextField),
              mention ? '@ali' : '#example',
            );
            await tester.pumpAndSettle();
            final token = _tokenStartGlobalOffset(tester, 0);
            expect(
              tester.getTopLeft(find.byType(Card)).dy,
              greaterThan(token.dy),
            );

            tester.view.viewInsets = const FakeViewPadding(bottom: 200);
            await tester.pumpAndSettle();
            expect(
              tester.getTopLeft(find.byType(Card)).dy,
              greaterThan(token.dy),
            );
            expect(
              tester.getBottomRight(find.byType(Card)).dy,
              lessThanOrEqualTo(600),
            );

            // The full-height overlay extends behind the keyboard.
            tester.view.viewInsets = const FakeViewPadding(bottom: 420);
            await tester.pumpAndSettle();
            final card = tester.getRect(find.byType(Card));
            expect(card.bottom, lessThan(token.dy - 8));
            expect(card.top, greaterThanOrEqualTo(8));
            expect(card.bottom, lessThanOrEqualTo(380));
            await tester.tap(find.text(mention ? 'Alice' : '#example0'));
            await tester.pumpAndSettle();
            expect(
              controller.text,
              mention ? '@alice.craftsky.social ' : '#example0 ',
            );
            expect(find.byType(Card), findsNothing);

            // A fresh query also uses the already-open keyboard's bounds.
            await tester.enterText(
              find.byType(TextField),
              mention ? '@ali' : '#example',
            );
            await tester.pumpAndSettle();
            expect(
              tester.getBottomRight(find.byType(Card)).dy,
              lessThan(token.dy - 8),
            );
            tester.view.resetViewInsets();
            await tester.pumpAndSettle();
            expect(
              tester.getTopLeft(find.byType(Card)).dy,
              greaterThan(token.dy),
            );
          });
        },
      );
    }

    testWidgets('scales suggestion width with the current text scaler', (
      tester,
    ) async {
      final controller = FacetTextEditingController();
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        _wrap(
          textScaler: const TextScaler.linear(1.5),
          overrides: [
            facetAutocompleteDebounceProvider.overrideWithValue(Duration.zero),
            accountSuggestionRepositoryProvider.overrideWithValue(
              const MockAccountSuggestionRepository(
                accounts: [
                  AccountSuggestion(
                    did: 'did:plc:alice',
                    handle: 'alice.craftsky.social',
                    displayName: 'Alice',
                    avatar: null,
                    isCraftskyProfile: true,
                  ),
                ],
              ),
            ),
          ],
          child: SizedBox(
            width: 560,
            child: FacetAutocompleteEditor(
              label: 'Body',
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), '@ali');
      await tester.pumpAndSettle();

      expect(tester.getRect(find.byType(Card)).width, closeTo(450, 1));
    });

    testWidgets('shows only the first five suggestions for long result sets', (
      tester,
    ) async {
      final controller = FacetTextEditingController();
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        _wrap(
          overrides: [
            facetAutocompleteDebounceProvider.overrideWithValue(Duration.zero),
            hashtagSuggestionRepositoryProvider.overrideWithValue(
              MockHashtagSuggestionRepository(
                hashtags: [
                  for (var index = 1; index <= 10; index += 1)
                    HashtagSuggestion(
                      tag: 'example$index',
                      postCount: index,
                    ),
                ],
              ),
            ),
          ],
          child: FacetAutocompleteEditor(
            label: 'Body',
            controller: controller,
            focusNode: focusNode,
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), '#example');
      await tester.pumpAndSettle();

      for (var index = 1; index <= 5; index += 1) {
        expect(find.text('#example$index'), findsOneWidget);
      }
      expect(find.text('#example6'), findsNothing);
    });

    testWidgets('shifts suggestions left when needed to avoid overflow', (
      tester,
    ) async {
      await _withSurfaceSize(
        tester,
        const Size(400, 600),
        () async {
          final controller = FacetTextEditingController();
          final focusNode = FocusNode();
          addTearDown(controller.dispose);
          addTearDown(focusNode.dispose);

          await tester.pumpWidget(
            _wrap(
              overrides: [
                facetAutocompleteDebounceProvider.overrideWithValue(
                  Duration.zero,
                ),
                accountSuggestionRepositoryProvider.overrideWithValue(
                  const MockAccountSuggestionRepository(
                    accounts: [
                      AccountSuggestion(
                        did: 'did:plc:alice',
                        handle: 'alice.craftsky.social',
                        displayName: 'Alice',
                        avatar: null,
                        isCraftskyProfile: true,
                      ),
                    ],
                  ),
                ),
              ],
              child: SizedBox(
                width: 352,
                child: FacetAutocompleteEditor(
                  label: 'Body',
                  controller: controller,
                  focusNode: focusNode,
                ),
              ),
            ),
          );

          const text = 'Long leading words before @ali';
          await tester.enterText(find.byType(TextField), text);
          await tester.pumpAndSettle();

          final tokenStart = _tokenStartGlobalOffset(tester, text.indexOf('@'));
          final cardRect = tester.getRect(find.byType(Card));

          expect(cardRect.left, lessThan(tokenStart.dx));
          expect(cardRect.right, lessThanOrEqualTo(392));
          expect(cardRect.left, closeTo(392 - cardRect.width, 1));
        },
      );
    });

    testWidgets('closes suggestions when the text field loses focus', (
      tester,
    ) async {
      final controller = FacetTextEditingController();
      final focusNode = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focusNode.dispose);

      await tester.pumpWidget(
        _wrap(
          overrides: [
            facetAutocompleteDebounceProvider.overrideWithValue(Duration.zero),
            accountSuggestionRepositoryProvider.overrideWithValue(
              const MockAccountSuggestionRepository(
                accounts: [
                  AccountSuggestion(
                    did: 'did:plc:alice',
                    handle: 'alice.craftsky.social',
                    displayName: 'Alice',
                    avatar: null,
                    isCraftskyProfile: true,
                  ),
                ],
              ),
            ),
          ],
          child: FacetAutocompleteEditor(
            label: 'Body',
            controller: controller,
            focusNode: focusNode,
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), '@ali');
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsOneWidget);

      focusNode.unfocus();
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsNothing);
    });
  });
}

Dio _projectDio({
  Set<String> unavailable = const {},
  List<String> suggestions = const [],
}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
  Map<String, dynamic> target(String key) {
    final uri = 'at://did:plc:alice/social.craftsky.feed.post/$key';
    return {
      'postRef': {'did': 'did:plc:alice', 'rkey': key, 'uri': uri},
      'makeUri': uri,
      'displayName': key,
    };
  }

  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        final isSuggestions = options.path.endsWith('/project-suggestions');
        final key = isSuggestions ? '' : options.path.split('/')[4];
        if (unavailable.contains(key)) {
          handler.reject(
            DioException(
              requestOptions: options,
              error: const ApiBadRequest('not_found'),
            ),
          );
          return;
        }
        handler.resolve(
          Response<Map<String, dynamic>>(
            requestOptions: options,
            data: isSuggestions
                ? {'items': suggestions.map(target).toList()}
                : target(key),
          ),
        );
      },
    ),
  );
  return dio;
}

TextSpan? _spanForText(TextSpan root, String text) {
  if (root.text == text) {
    return root;
  }
  final children = root.children;
  if (children == null) {
    return null;
  }
  for (final child in children) {
    if (child is TextSpan) {
      final match = _spanForText(child, text);
      if (match != null) {
        return match;
      }
    }
  }
  return null;
}

Offset _tokenStartGlobalOffset(WidgetTester tester, int tokenStart) {
  final editableRoot = tester.renderObject<RenderObject>(
    find.byType(EditableText),
  );
  final renderEditable = _findRenderEditable(editableRoot)!;
  final caret = renderEditable.getLocalRectForCaret(
    TextPosition(offset: tokenStart),
  );
  return renderEditable.localToGlobal(caret.bottomLeft);
}

RenderEditable? _findRenderEditable(RenderObject root) {
  if (root is RenderEditable) {
    return root;
  }
  RenderEditable? match;
  root.visitChildren((child) {
    match ??= _findRenderEditable(child);
  });
  return match;
}

Future<void> _withSurfaceSize(
  WidgetTester tester,
  Size size,
  Future<void> Function() body,
) async {
  final previousSize = tester.view.physicalSize;
  final previousDevicePixelRatio = tester.view.devicePixelRatio;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.physicalSize = previousSize;
    tester.view.devicePixelRatio = previousDevicePixelRatio;
  });
  await body();
}

Widget _wrap({
  required Widget child,
  required List<dynamic> overrides,
  TextScaler? textScaler,
}) {
  return ProviderScope(
    overrides: List.from(overrides),
    child: MaterialApp(
      theme: AppTheme.lightThemeData,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: textScaler ?? TextScaler.noScaling,
            ),
            child: Padding(padding: const EdgeInsets.all(24), child: child),
          ),
        ),
      ),
    ),
  );
}
