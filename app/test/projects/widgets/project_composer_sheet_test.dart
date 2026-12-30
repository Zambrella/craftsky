import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/challenges/challenge_icon.dart';
import 'package:craftsky_app/challenges/challenges.dart';
import 'package:craftsky_app/drafts/composer/draft_composer_hydrator.dart';
import 'package:craftsky_app/drafts/models/local_post_draft.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/feed/providers/composer_images_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/projects/composer/project_draft_snapshot_adapter.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/providers/preferred_project_crafts_provider.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_form_builder_select_fields.dart';
import 'package:craftsky_app/theme/publishing_progress_indicator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:rive/rive.dart' as rive;

import '../../fakes/recording_messenger.dart';

void main() {
  for (final position in [10, 11]) {
    testWidgets('restored challenge in material hashtag slot $position', (
      tester,
    ) async {
      final savedFields = jsonDecode(
        jsonEncode(
          const ProjectDraftSnapshotAdapter().encodeKnownFields({
            'craftType': 'social.craftsky.feed.defs#sewing',
            'materials': const [
              ProjectMaterial(text: '#cotton'),
              ProjectMaterial(text: '#Stitch2027'),
            ],
          }),
        ),
      ) as Map<String, dynamic>;
      final seed = LocalPostDraftSeed(
        draft: LocalPostDraft(
          id: 'challenge-draft',
          owner: AccountKey('did:plc:test'),
          kind: LocalPostDraftKind.project,
          createdAt: DateTime.utc(2026, 10, 23),
          updatedAt: DateTime.utc(2026, 10, 23),
          content: ProjectDraftContent(
            body: List.generate(position - 2, (i) => '#make$i').join(' '),
            challengeSlug: 'stitch',
            languages: const ['en'],
            knownProjectFieldValues: savedFields,
          ),
          schedule: const DraftScheduleIntent.now(),
          media: const [],
        ),
        media: const [],
      );

      await _pumpComposer(
        tester,
        'restored-challenge',
        challenge: true,
        draftSeed: seed,
      );
      expect(
        find.text('Entering Stitch'),
        position == 10 ? findsOneWidget : findsNothing,
      );
      await tester.enterText(_bodyTextField(), '#make0');
      await tester.pump();
      expect(find.text('Entering Stitch'), findsOneWidget);
    });
  }

  testWidgets('challenge entry seeds a new project and tracks accepted tags', (
    tester,
  ) async {
    await _pumpComposer(tester, 'challenge-compose', challenge: true);
    final editor = _bodyTextField();
    expect(tester.widget<TextField>(editor).controller!.text, '#Stitch2027');
    expect(find.text('Entering Stitch'), findsOneWidget);
    expect(
      tester.widget<ChallengeIcon>(find.byType(ChallengeIcon)).svg,
      contains('<circle'),
    );
    expect(find.text('Sewing'), findsWidgets);
    await tester.enterText(
      editor,
      '${List.generate(10, (i) => '#tag$i').join(' ')} #Stitch2027',
    );
    await tester.pump();
    expect(find.text('Entering Stitch'), findsNothing);
    await tester.enterText(editor, '#STITCH2027');
    await tester.pump();
    expect(find.text('Entering Stitch'), findsOneWidget);
  });

  testWidgets('Done dismisses project keyboard and restores Post', (
    tester,
  ) async {
    addTearDown(tester.view.resetViewInsets);
    await _pumpComposer(tester, 'keyboard-composer');
    final field = _bodyTextField();
    final text = List.filled(18, 'Another line').join('\n');
    await tester.enterText(field, text);
    final controller = tester.widget<TextField>(field).controller!;
    final selection = controller.selection;
    tester.view.viewInsets = FakeViewPadding(
      bottom: 300 * tester.view.devicePixelRatio,
    );
    await tester.pumpAndSettle();

    final done = find.byKey(const Key('project-composer-done'));
    expect(done, findsOneWidget);
    expect(
      find.byKey(const Key('project-composer-primary-action')),
      findsNothing,
    );
    expect(tester.getSize(done).width, lessThan(200));
    await tester.tap(done);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(controller.text, text);
    expect(controller.selection, selection);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(done, findsNothing);
    expect(
      find.byKey(const Key('project-composer-primary-action')),
      findsOneWidget,
    );
    expect(find.byType(ProjectComposerSheet), findsOneWidget);
  });

  for (final status in [
    for (final option in ProjectOptionCatalogs.statuses)
      CraftskySelectOption<String?>(value: option.value, label: option.label),
    const CraftskySelectOption<String?>(
      value: 'social.craftsky.feed.defs#planned',
      label: 'Planned',
    ),
    const CraftskySelectOption<String?>(value: null, label: 'Select Status'),
  ]) {
    testWidgets('restored drafts retain saved status (${status.value})', (
      tester,
    ) async {
      const adapter = ProjectDraftSnapshotAdapter();
      final savedFields = jsonDecode(
        jsonEncode(adapter.encodeKnownFields({'status': status.value})),
      ) as Map<String, dynamic>;
      final seed = LocalPostDraftSeed(
        draft: LocalPostDraft(
          id: 'status-draft',
          owner: AccountKey('did:plc:test'),
          kind: LocalPostDraftKind.project,
          createdAt: DateTime.utc(2026, 10, 23),
          updatedAt: DateTime.utc(2026, 10, 23),
          content: ProjectDraftContent(
            body: '',
            languages: const ['en'],
            knownProjectFieldValues: savedFields,
          ),
          schedule: const DraftScheduleIntent.now(),
          media: const [],
        ),
        media: const [],
      );
      await _pumpComposer(tester, 'restored-status-composer', draftSeed: seed);

      final statusButton = find.byKey(const Key('status-select-button'));
      expect(
        find.descendant(of: statusButton, matching: find.text(status.label)),
        findsOneWidget,
      );
      final form = tester.state<FormBuilderState>(find.byType(FormBuilder))
        ..save();
      expect(form.value['status'], status.value);
      expect(form.fields['status']!.validate(), status.value != null);
    });
  }

  testWidgets('project status can be changed but cannot be cleared', (
    tester,
  ) async {
    await _pumpComposer(tester, 'edit-status-composer');
    final status = find.byKey(const Key('status-select-button'));
    final clearStatus = find.byKey(const Key('status-clear'));
    expect(clearStatus, findsNothing);
    await tester.ensureVisible(status);
    await tester.pumpAndSettle();
    await tester.tap(status);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Work in progress'));
    await tester.pumpAndSettle();
    final form = tester.state<FormBuilderState>(find.byType(FormBuilder))
      ..save();
    expect(form.value['status'], ProjectOptionCatalogs.wipStatusToken);
    expect(clearStatus, findsNothing);
    expect(find.byKey(const Key('craftType-clear')), findsNothing);
  });

  testWidgets('new projects default to complete', (tester) async {
    await _pumpComposer(tester, 'default-status-composer');
    expect(
      tester
          .state<FormBuilderState>(find.byType(FormBuilder))
          .fields['status']!
          .value,
      ProjectOptionCatalogs.finishedStatusToken,
    );
  });

  for (final savedCraft in [ProjectOptionCatalogs.sewingCraftToken, null]) {
    testWidgets('restored drafts retain their saved selection ($savedCraft)', (
      tester,
    ) async {
      final seed = LocalPostDraftSeed(
        draft: LocalPostDraft(
          id: 'craft-draft',
          owner: AccountKey('did:plc:test'),
          kind: LocalPostDraftKind.project,
          createdAt: DateTime.utc(2026, 10, 22),
          updatedAt: DateTime.utc(2026, 10, 22),
          content: ProjectDraftContent(
            body: '',
            languages: const ['en'],
            knownProjectFieldValues: {'craftType': savedCraft},
          ),
          schedule: const DraftScheduleIntent.now(),
          media: const [],
        ),
        media: const [],
      );
      await _pumpComposer(
        tester,
        'restored-craft-composer',
        defaultCraft: ProjectOptionCatalogs.quiltingCraftToken,
        draftSeed: seed,
      );
      expect(
        tester
            .state<FormBuilderState>(find.byType(FormBuilder))
            .fields['craftType']!
            .value,
        savedCraft,
      );
    });
  }

  testWidgets('a restored Dyeing draft can edit a saved pattern credit', (
    tester,
  ) async {
    final seed = LocalPostDraftSeed(
      draft: LocalPostDraft(
        id: 'dyeing-draft',
        owner: AccountKey('did:plc:test'),
        kind: LocalPostDraftKind.project,
        createdAt: DateTime.utc(2026, 10, 22),
        updatedAt: DateTime.utc(2026, 10, 22),
        content: const ProjectDraftContent(
          body: '',
          languages: ['en'],
          knownProjectFieldValues: {
            'craftType': ProjectOptionCatalogs.dyeingCraftToken,
            'patternDesigner': 'A. Maker',
          },
        ),
        schedule: const DraftScheduleIntent.now(),
        media: const [],
      ),
      media: const [],
    );
    await _pumpComposer(tester, 'restored-dyeing-composer', draftSeed: seed);
    final pattern = find.byKey(
      const Key('project-composer-pattern-details-action'),
    );
    await tester.ensureVisible(pattern);
    await tester.tap(pattern);
    await tester.pumpAndSettle();
    expect(find.text('A. Maker'), findsOneWidget);
  });

  testWidgets('new projects preselect the default craft', (tester) async {
    await _pumpComposer(
      tester,
      'default-craft-composer',
      defaultCraft: ProjectOptionCatalogs.quiltingCraftToken,
    );
    expect(
      tester
          .state<FormBuilderState>(find.byType(FormBuilder))
          .fields['craftType']!
          .value,
      ProjectOptionCatalogs.quiltingCraftToken,
    );
    expect(
      find.byKey(const Key('project-composer-craft-details-action')),
      findsOneWidget,
    );
  });

  testWidgets('late preferences apply once and preserve a manual selection', (
    tester,
  ) async {
    final preference = ValueNotifier<String?>(null);
    addTearDown(preference.dispose);
    await _pumpComposer(tester, 'late-craft-composer', preference: preference);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectComposerSheet)),
    );
    preference.value = ProjectOptionCatalogs.quiltingCraftToken;
    container.invalidate(defaultProjectCraftProvider);
    await tester.pumpAndSettle();
    FormBuilderState form() =>
        tester.state<FormBuilderState>(find.byType(FormBuilder));
    expect(
      form().fields['craftType']!.value,
      ProjectOptionCatalogs.quiltingCraftToken,
    );
    await _selectCraft(tester, 'Sewing');
    preference.value = ProjectOptionCatalogs.knittingCraftToken;
    container.invalidate(defaultProjectCraftProvider);
    await tester.pumpAndSettle();
    expect(
      form().fields['craftType']!.value,
      ProjectOptionCatalogs.sewingCraftToken,
    );
  });

  testWidgets('a manual selection before preferences load is retained', (
    tester,
  ) async {
    final preference = ValueNotifier<String?>(null);
    addTearDown(preference.dispose);
    await _pumpComposer(
      tester,
      'manual-craft-composer',
      preference: preference,
    );
    await _selectCraft(tester, 'Sewing');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectComposerSheet)),
    );
    preference.value = ProjectOptionCatalogs.knittingCraftToken;
    container.invalidate(defaultProjectCraftProvider);
    await tester.pumpAndSettle();
    expect(
      tester
          .state<FormBuilderState>(find.byType(FormBuilder))
          .fields['craftType']!
          .value,
      ProjectOptionCatalogs.sewingCraftToken,
    );
  });

  testWidgets('custom project subtype respects the UTF-8 byte limit', (
    tester,
  ) async {
    await _pumpComposer(tester, 'custom-subtype-composer');
    await _selectCraft(tester, 'Sewing');
    final action = find.byKey(
      const Key('project-composer-craft-details-action'),
    );
    await tester.ensureVisible(action);
    await tester.tap(action);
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
    final field = find.byKey(const Key('project-custom-subtype'));
    await tester.enterText(field, 'é' * 60);
    await tester.pump();
    expect(find.text('é' * 50), findsOneWidget);
  });

  testWidgets('AT-003 project composer primary fields render on one page', (
    tester,
  ) async {
    await _pumpComposer(tester, 'sheet-composer');

    expect(find.text('Project post'), findsOneWidget);
    expect(
      tester
          .widget<CraftskyFormBuilderDropdownField<String>>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is CraftskyFormBuilderDropdownField<String> &&
                  widget.name == 'craftType',
            ),
          )
          .label,
      'Primary craft',
    );
    expect(find.text('Additional crafts'), findsNothing);
    expect(find.text('Project name'), findsOneWidget);
    expect(find.text('Pattern name'), findsNothing);
    expect(find.text('Duration'), findsNothing);
    expect(find.text('Materials and style'), findsNothing);
    expect(
      find.byKey(const Key('project-composer-body-editor')),
      findsOneWidget,
    );
    expect(find.widgetWithText(ChunkyButton, 'Post'), findsOneWidget);
    expect(find.text('Next'), findsNothing);
  });

  testWidgets('Post button clears the three-button navigation inset', (
    tester,
  ) async {
    const bottomInset = 24.0;
    const buttonGap = 16.0;
    await _pumpComposer(
      tester,
      'nav-inset-composer',
      bottomInset: bottomInset,
    );

    final buttonBottom = tester
        .getBottomLeft(
          find.byKey(const Key('project-composer-primary-action')),
        )
        .dy;
    final screenBottom =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(
      buttonBottom,
      lessThanOrEqualTo(screenBottom - bottomInset - buttonGap),
    );
  });

  testWidgets('AT-003 tapping scaffold space clears focused field', (
    tester,
  ) async {
    await _pumpComposer(tester, 'focus-composer');

    final bodyField = _bodyTextField();
    await tester.ensureVisible(bodyField);
    await tester.pumpAndSettle();
    await tester.tap(bodyField);
    await tester.pump();
    expect(tester.widget<TextField>(bodyField).focusNode?.hasFocus, isTrue);

    final bodyRect = tester.getRect(find.byType(SafeArea).first);
    await tester.tapAt(Offset(bodyRect.left + 8, bodyRect.top + 8));
    await tester.pump();

    expect(tester.widget<TextField>(bodyField).focusNode?.hasFocus, isFalse);
  });

  testWidgets('primary craft follows the Home tab order with branded icons', (
    tester,
  ) async {
    await _pumpComposer(
      tester,
      'craft-icon-composer',
      crafts: ['quilting', 'sewing'],
    );

    final craft = find.byKey(const Key('craftType-select-button'));
    await tester.ensureVisible(craft);
    await tester.pumpAndSettle();
    await tester.tap(craft);
    await tester.pumpAndSettle();

    final picker = tester.widget<CraftskyFormBuilderDropdownField<String>>(
      find.byWidgetPredicate(
        (widget) =>
            widget is CraftskyFormBuilderDropdownField<String> &&
            widget.name == 'craftType',
      ),
    );
    expect(
      picker.options.map((option) => option.value),
      ProjectOptionCatalogs.craftTypesForPreferences([
        'quilting',
        'sewing',
      ]).map((option) => option.value),
    );
    final labels = tester
        .widgetList<CraftIcon>(find.byType(CraftIcon))
        .map((widget) => widget.craft.split('#').last)
        .toList();
    expect(labels.take(3), ['quilting', 'sewing', 'knitting']);

    await tester.tap(find.text('Knitting').last);
    await tester.pumpAndSettle();

    expect(find.byType(CraftIcon), findsOneWidget);
  });

  testWidgets('AT-003 primary fields use normal widget-order tab traversal', (
    tester,
  ) async {
    await _pumpComposer(tester, 'tab-composer');
    await _selectCraft(tester, 'Embroidery');

    final bodyField = _bodyTextField();
    final languageAction = find.byKey(
      const Key('composer-language-control'),
    );
    await tester.ensureVisible(bodyField);
    await tester.pumpAndSettle();
    await tester.tap(bodyField);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    expect(tester.widget<TextField>(bodyField).focusNode?.hasFocus, isFalse);
    final focusedWidget = FocusManager.instance.primaryFocus?.context?.widget;
    expect(focusedWidget, isNotNull);
    expect(
      find.ancestor(
        of: find.byWidget(focusedWidget!),
        matching: languageAction,
      ),
      findsOneWidget,
    );
  });
}

Future<void> _pumpComposer(
  WidgetTester tester,
  String composerId, {
  bool challenge = false,
  double bottomInset = 0,
  String? defaultCraft,
  LocalPostDraftSeed? draftSeed,
  ValueNotifier<String?>? preference,
  List<String> crafts = const [],
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (challenge)
          challengeDetailProvider('stitch').overrideWith(
            (ref) async => {
              'slug': 'stitch',
              'status': 'active',
              'hashtag': 'Stitch2027',
              'name': 'Stitch',
              'iconSvg': '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="8"/></svg>',
              'crafts': ['sewing'],
            },
          ),
        defaultProjectCraftProvider.overrideWith(
          (ref) => preference?.value ?? defaultCraft,
        ),
        publishingAnimationFileProvider.overrideWith(
          (ref) => Completer<rive.File>().future,
        ),
        preferredProjectCraftsProvider.overrideWithValue(
          ProjectOptionCatalogs.craftTypesForPreferences(crafts),
        ),
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
        if (draftSeed == null)
          composerImagesProvider(composerId)
              .overrideWithValue(_readyImagesState),
      ],
      child: MessengerScope(
        messenger: RecordingMessenger(),
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.only(bottom: bottomInset),
                viewPadding: EdgeInsets.only(bottom: bottomInset),
              ),
              child: ProjectComposerSheet(
                challenge: challenge
                    ? const {
                        'slug': 'stitch',
                        'status': 'active',
                        'hashtag': 'Stitch2027',
                        'name': 'Stitch',
                        'crafts': ['sewing'],
                      }
                    : null,
                composerId: composerId,
                draftSeed: draftSeed,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _selectCraft(WidgetTester tester, String craftLabel) async {
  final craft = find.byKey(const Key('craftType-select-button'));
  await tester.ensureVisible(craft);
  await tester.pumpAndSettle();
  await tester.tap(craft);
  await tester.pumpAndSettle();
  final search = find.byKey(const Key('craftType-search-input'));
  if (search.evaluate().isNotEmpty) {
    await tester.enterText(search, craftLabel);
    await tester.pumpAndSettle();
  }
  await tester.tap(find.widgetWithText(ListTile, craftLabel));
  await tester.pumpAndSettle();
}

Finder _bodyTextField() => find.descendant(
  of: find.byKey(const Key('project-composer-body-editor')),
  matching: find.byType(TextField),
);

const _readyImagesState = ComposerImagesState(
  images: [
    ComposerImageDraft(
      id: 'image-1',
      fileName: 'project.jpg',
      mimeType: 'image/jpeg',
      altText: 'Finished project photo',
      phase: ImageUploaded(
        UploadedDraftImage(cid: 'bafkimage', mime: 'image/jpeg', size: 123),
      ),
    ),
  ],
);
