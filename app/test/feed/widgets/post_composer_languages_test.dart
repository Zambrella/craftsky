import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/widgets/composer_image_attachment_section.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/projects/providers/preferred_project_crafts_provider.dart';
import 'package:craftsky_app/scheduled_posts/models/schedule_time.dart';
import 'package:craftsky_app/scheduled_posts/models/scheduled_post.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/rich_text/widgets/facet_autocomplete_editor.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_select_inputs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/recording_messenger.dart';

final _primaryProvider = NotifierProvider<_Primary, String>(_Primary.new);

final class _Primary extends Notifier<String> {
  @override
  String build() => 'en';

  @visibleForTesting
  String get value => state;

  set value(String value) => state = value;
}

void main() {
  testWidgets(
    'regular posts use a searchable craft picker with a three craft limit',
    (tester) async {
      final container = ProviderContainer.test(
        overrides: [
          profileCraftsProvider.overrideWithValue(const [
            'sewing',
            'social.craftsky.feed.defs#knitting',
            'sewing',
            'unknown',
          ]),
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        _testApp(container, key: const ValueKey('crafts')),
      );
      expect(find.text('Crafts'), findsOneWidget);
      await tester.pumpAndSettle();
      final picker = find.byType(CraftskySearchableMultiSelectInput<String>);
      final field = find.descendant(
        of: picker,
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CraftskySearchableMultiSelectInput<String>>(picker)
            .maxSelected,
        3,
      );
      final labels = tester
          .widget<CraftskySearchableMultiSelectInput<String>>(picker)
          .options
          .map((option) => option.label)
          .toList();
      expect(labels.take(2), ['Sewing', 'Knitting']);
      expect(labels.skip(2), labels.skip(2).toList()..sort());
      expect(labels.toSet(), hasLength(labels.length));
      await tester.enterText(field, 'knit');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Knitting'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CraftskySearchableMultiSelectInput<String>>(picker)
            .values
            .single,
        endsWith('#knitting'),
      );
    },
  );

  testWidgets('IT-019 reads initialized preferences synchronously', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'fr',
            contentLanguages: ['fr'],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      _testApp(container, key: const ValueKey('ready')),
    );
    await tester.pumpAndSettle();
    await _openLanguages(tester);
    expect(find.text('French'), findsOneWidget);
  });

  testWidgets('composer survives losing active language preferences', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      retry: (_, _) => null,
      overrides: [
        activeLanguagePreferencesProvider.overrideWith((ref) {
          final primary = ref.watch(_primaryProvider);
          if (primary.isEmpty) throw const ApiCanceled();
          return LanguagePreferences(
            primaryLanguage: primary,
            contentLanguages: [primary],
          );
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_testApp(container, key: const ValueKey('post')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(FacetAutocompleteEditor),
      'Unsubmitted reply',
    );

    container.read(_primaryProvider.notifier).value = '';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(FacetAutocompleteEditor), findsNothing);

    container.read(_primaryProvider.notifier).value = 'en';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Unsubmitted reply'), findsOneWidget);
  });

  testWidgets('AT-001 scheduling defaults to Now for top-level posts', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(_testApp(container, key: const ValueKey('top')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('composer-language-control')), findsOneWidget);
    expect(find.byKey(const Key('composer-sponsored-control')), findsOneWidget);
    expect(find.byKey(const Key('composer-schedule-control')), findsOneWidget);
    expect(find.text('When'), findsNothing);
    expect(find.text('Now'), findsNothing);
    expect(find.text('Sponsored'), findsNothing);
    expect(find.text('Schedule'), findsNothing);
    final controls = tester.getRect(
      find.byKey(const Key('composer-metadata-controls')),
    );
    expect(
      controls.top,
      tester.getBottomLeft(find.byType(FacetAutocompleteEditor)).dy,
    );
    for (final field in [
      find.byType(CraftskySearchableMultiSelectInput<String>),
      find.byType(ComposerImageAttachmentSection),
    ]) {
      expect(controls.bottom, lessThanOrEqualTo(tester.getTopLeft(field).dy));
    }
  });

  testWidgets('AT-001 scheduling is absent for replies and quotes', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      _testApp(
        container,
        key: const ValueKey('reply-scheduling'),
        replyTarget: _post(langs: const ['en']),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('composer-language-control')), findsOneWidget);
    expect(find.byKey(const Key('composer-schedule-control')), findsNothing);
    expect(find.text('Save draft'), findsNothing);
    expect(find.byKey(const Key('composer-sponsored-control')), findsNothing);

    await tester.pumpWidget(
      _testApp(
        container,
        key: const ValueKey('quote-scheduling'),
        quoteTarget: _post(langs: const ['en']),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('composer-language-control')), findsOneWidget);
    expect(find.byKey(const Key('composer-schedule-control')), findsNothing);
    expect(find.text('Save draft'), findsNothing);
    expect(find.byKey(const Key('composer-sponsored-control')), findsOneWidget);
  });

  testWidgets('AT-007 Needs attention edit shows recovery and delete actions', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      _testApp(
        container,
        key: const ValueKey('needs-attention'),
        scheduledPost: ScheduledPostDetail(
          id: 'schedule-id',
          operationId: 'operation-id',
          status: ScheduledPostStatus.needsAttention,
          scheduledAt: ScheduledInstant(DateTime.utc(2026, 8, 2, 12)),
          payload: const {
            'kind': 'standard',
            'text': 'retained text',
            'langs': ['en'],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('composer-schedule-control')), findsOneWidget);
    expect(find.text('Now'), findsNothing);
    expect(find.textContaining('Missed schedule:'), findsOneWidget);
    expect(find.text('Delete scheduled post'), findsOneWidget);
    expect(find.text('Save draft'), findsNothing);
  });

  testWidgets(
    'UT-017 open composer keeps its selection and the next uses new Primary',
    (tester) async {
      final container = ProviderContainer.test(
        overrides: [
          activeLanguagePreferencesProvider.overrideWith(
            (ref) {
              final primary = ref.watch(_primaryProvider);
              return LanguagePreferences(
                primaryLanguage: primary,
                contentLanguages: [primary],
              );
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_testApp(container, key: const ValueKey('en')));
      await tester.pumpAndSettle();
      await _openLanguages(tester);
      expect(find.text('English'), findsOneWidget);
      await _dismissContext(tester);

      container.read(_primaryProvider.notifier).value = 'fr';
      await tester.pumpAndSettle();
      await _openLanguages(tester);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('French'), findsNothing);
      await _dismissContext(tester);

      await tester.pumpWidget(_testApp(container, key: const ValueKey('fr')));
      await tester.pumpAndSettle();
      await _openLanguages(tester);
      expect(find.text('French'), findsOneWidget);
      expect(find.text('English'), findsNothing);
    },
  );

  testWidgets('UT-017 reply does not inherit the parent languages', (
    tester,
  ) async {
    final container = ProviderContainer.test(
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      _testApp(
        container,
        key: const ValueKey('reply'),
        replyTarget: _post(langs: const ['fr', 'cy']),
      ),
    );
    await tester.pumpAndSettle();

    await _openLanguages(tester);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('French'), findsNothing);
    expect(find.text('Welsh'), findsNothing);
  });
}

Future<void> _openLanguages(WidgetTester tester) async {
  final language = find.byKey(const Key('composer-language-control'));
  await tester.ensureVisible(language);
  await tester.pumpAndSettle();
  await tester.tap(language);
  await tester.pumpAndSettle();
}

Future<void> _dismissContext(WidgetTester tester) async {
  await tester.tapAt(const Offset(1, 1));
  await tester.pumpAndSettle();
}

Widget _testApp(
  ProviderContainer container, {
  required Key key,
  Post? replyTarget,
  Post? quoteTarget,
  ScheduledPostDetail? scheduledPost,
}) => UncontrolledProviderScope(
  container: container,
  child: MessengerScope(
    messenger: RecordingMessenger(),
    child: MaterialApp(
      key: key,
      theme: AppTheme.lightThemeData,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PostComposerSheet(
        key: key,
        composerId: key.toString(),
        replyTarget: replyTarget,
        quoteTarget: quoteTarget,
        scheduledPost: scheduledPost,
      ),
    ),
  ),
);

Post _post({required List<String> langs}) => Post(
  uri: 'at://did:plc:alice/social.craftsky.feed.post/parent',
  cid: 'bafy-parent',
  rkey: 'parent',
  text: 'parent',
  langs: langs,
  tags: const [],
  likeCount: 0,
  repostCount: 0,
  replyCount: 0,
  viewerHasLiked: false,
  viewerHasReposted: false,
  viewerHasSaved: false,
  sponsored: false,
  createdAt: DateTime(2026),
  indexedAt: DateTime(2026),
  author: PostAuthor(did: 'did:plc:alice', handle: 'alice.test'),
);
