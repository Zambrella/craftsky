import 'package:animated_list_plus/animated_list_plus.dart';
import 'package:craftsky_app/feed/providers/composer_image_state.dart';
import 'package:craftsky_app/feed/providers/composer_images_provider.dart';
import 'package:craftsky_app/feed/widgets/composer_image_attachment_section.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../fakes/recording_messenger.dart';

void main() {
  for (final project in [true, false]) {
    testWidgets(
      '${project ? 'project' : 'post'} photo details receives provider updates '
      'while composer is hidden',
      (
        tester,
      ) async {
        // Keep the photo controls above the fixed submit bar in both composers.
        await tester.binding.setSurfaceSize(const Size(800, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const composerId = 'live-photo-details';
        final imagesNotifier = _PreparingComposerImages();
        final container = ProviderContainer.test(
          overrides: [
            activeLanguagePreferencesProvider.overrideWithValue(
              const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            composerImagesProvider(
              composerId,
            ).overrideWith(() => imagesNotifier),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MessengerScope(
              messenger: RecordingMessenger(),
              child: MaterialApp(
                theme: AppTheme.lightThemeData,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: project
                    ? const ProjectComposerSheet(composerId: composerId)
                    : const PostComposerSheet(composerId: composerId),
              ),
            ),
          ),
        );
        // Image editing AT-001: both owning composer surfaces opt in.
        expect(
          tester
              .widget<ComposerImageAttachmentSection>(
                find.byType(ComposerImageAttachmentSection),
              )
              .onEditImage,
          isNotNull,
        );
        await tester.tap(find.byKey(const Key('composer-edit-images')));
        // Let the opaque route deactivate the underlying Riverpod consumer.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Preparing image'), findsWidgets);

        final alt = find.byKey(const Key('composer-alt-first'));
        await tester.ensureVisible(alt);
        await tester.enterText(
          alt,
          'The corner increase. The perspective is askew.',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final editable = find.descendant(
          of: alt,
          matching: find.byType(EditableText),
        );
        var text = 'The corner increase. The perspective is askew.';
        const insertion = ', not folded in half';
        for (var i = 0; i < insertion.length; i++) {
          final offset = 19 + i;
          text = text.replaceRange(offset, offset, insertion[i]);
          final edit = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: offset + 1),
            composing: TextRange(start: 19, end: offset + 1),
          );
          tester.testTextInput.updateEditingValue(edit);
          await tester.pump();
          expect(
            tester.widget<EditableText>(editable).controller.value,
            edit,
            reason: 'After keystroke $i',
          );
        }
        final expectedEdit = tester
            .widget<EditableText>(editable)
            .controller
            .value;

        imagesNotifier.finishPreparing();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Preparing image'), findsNothing);
        expect(
          tester.widget<EditableText>(editable).controller.value,
          expectedEdit,
        );
        expect(
          container
              .read(composerImagesProvider(composerId))
              .images
              .first
              .altText,
          text,
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('composer-preview-overlay-first')),
          findsNothing,
        );

        await tester.ensureVisible(
          find.byKey(const Key('composer-move-down-first')),
        );
        await tester.tap(find.byKey(const Key('composer-move-down-first')));
        await tester.pumpAndSettle();
        final list = tester
            .widget<ImplicitlyAnimatedReorderableList<ComposerImageDraft>>(
              find.byType(
                ImplicitlyAnimatedReorderableList<ComposerImageDraft>,
              ),
            );
        expect(list.items.first.id, 'second');
        expect(find.text(text), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('composer-remove-second')),
        );
        await tester.tap(find.byKey(const Key('composer-remove-second')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('composer-alt-second')), findsNothing);
        expect(find.byKey(const Key('composer-alt-first')), findsOneWidget);
      },
    );
  }

  testWidgets(
    'AT-003/IT-005 add photo action uses provider and exposes alt text',
    (tester) async {
      const composerId = 'real-image-composer';
      final imagesNotifier = _FakeComposerImages();
      final container = ProviderContainer.test(
        overrides: [
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          composerImagesProvider(
            composerId,
          ).overrideWith(() => imagesNotifier),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MessengerScope(
            messenger: RecordingMessenger(),
            child: MaterialApp(
              theme: AppTheme.lightThemeData,
              localizationsDelegates: appLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const ProjectComposerSheet(composerId: composerId),
            ),
          ),
        ),
      );

      final addPhoto = find.byKey(const Key('composer-add-image'));
      expect(addPhoto, findsOneWidget);
      expect(tester.widget<InkWell>(addPhoto).onTap, isNotNull);

      await tester.tap(addPhoto);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('composer-choose-photos')));
      await tester.pump();
      final uploaded = await _waitForImageState(
        tester,
        container,
        composerId,
        (state) => state.images.singleOrNull?.phase is ImageUploaded,
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(imagesNotifier.addImagesCalls, 1);
      final image = uploaded.images.single;
      final altTextField = find.byKey(Key('composer-alt-${image.id}'));
      expect(altTextField, findsOneWidget);
      expect(find.text('Help screen readers'), findsOneWidget);

      await tester.enterText(altTextField, 'Finished project photo');
      await tester.pump();

      expect(
        container
            .read(composerImagesProvider(composerId))
            .images
            .single
            .altText,
        'Finished project photo',
      );
    },
  );

  testWidgets('camera action uses the composer camera provider path', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const composerId = 'camera-image-composer';
    final imagesNotifier = _FakeComposerImages();
    final container = ProviderContainer.test(
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
        composerImagesProvider(
          composerId,
        ).overrideWith(() => imagesNotifier),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MessengerScope(
          messenger: RecordingMessenger(),
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const ProjectComposerSheet(composerId: composerId),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('composer-add-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('composer-take-photo')));
    await tester.pumpAndSettle();
    debugDefaultTargetPlatformOverride = null;

    expect(imagesNotifier.takePhotoCalls, 1);
  });

  testWidgets('IT-005 shows image selection limit notices', (tester) async {
    final messenger = RecordingMessenger();

    await _pumpComposerWithNotice(
      tester,
      messenger: messenger,
      notice: const ImageSelectionLimitNotice(
        id: 1,
        maxImages: 4,
        acceptedCount: 0,
      ),
    );

    expect(
      messenger.calls,
      contains(('error', 'You can add up to 4 images', null)),
    );
  });

  testWidgets('IT-005 shows unsupported image notices', (tester) async {
    final messenger = RecordingMessenger();

    await _pumpComposerWithNotice(
      tester,
      messenger: messenger,
      notice: const UnsupportedImagesNotice(id: 2, count: 2),
    );

    expect(
      messenger.calls,
      contains(('error', '2 unsupported images', null)),
    );
  });

  testWidgets('IT-005 shows image picker failure notices', (tester) async {
    final messenger = RecordingMessenger();

    await _pumpComposerWithNotice(
      tester,
      messenger: messenger,
      notice: const ImagePickerFailedNotice(id: 3),
    );

    expect(
      messenger.calls,
      contains(('error', 'Could not open image picker', null)),
    );
  });
}

Future<ComposerImagesState> _waitForImageState(
  WidgetTester tester,
  ProviderContainer container,
  String composerId,
  bool Function(ComposerImagesState state) predicate,
) async {
  final provider = composerImagesProvider(composerId);
  for (var i = 0; i < 100; i += 1) {
    await tester.pump(const Duration(milliseconds: 20));
    final state = container.read(provider);
    if (predicate(state)) return state;
  }
  fail(
    'Timed out waiting for composer image state: ${container.read(provider)}',
  );
}

class _FakeComposerImages extends ComposerImages {
  @visibleForTesting
  int addImagesCalls = 0;
  @visibleForTesting
  int takePhotoCalls = 0;

  @override
  ComposerImagesState build(String composerId) {
    return const ComposerImagesState(images: []);
  }

  @override
  Future<void> addImages() async {
    addImagesCalls += 1;
    state = const ComposerImagesState(
      images: [
        ComposerImageDraft(
          id: 'project-image-1',
          fileName: 'project.png',
          mimeType: 'image/png',
          altText: '',
          phase: ImageUploaded(
            UploadedDraftImage(
              cid: 'bafkreiprojectimage',
              mime: 'image/png',
              size: 123,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Future<void> takePhoto() async {
    takePhotoCalls += 1;
  }

  @override
  void setAltText(String imageId, String value) {
    state = state.copyWith(
      images: [
        for (final image in state.images)
          if (image.id == imageId) image.copyWith(altText: value) else image,
      ],
    );
  }

  @override
  void remove(String imageId) {
    state = state.copyWith(
      images: state.images.where((image) => image.id != imageId).toList(),
    );
  }

  @override
  void reorder({required int fromIndex, required int toIndex}) {
    final images = [...state.images];
    final image = images.removeAt(fromIndex);
    images.insert(toIndex, image);
    state = state.copyWith(images: images);
  }
}

Future<void> _pumpComposerWithNotice(
  WidgetTester tester, {
  required RecordingMessenger messenger,
  required ComposerImageNotice notice,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
        composerImagesProvider('notice-composer').overrideWithValue(
          ComposerImagesState(images: const [], notice: notice),
        ),
      ],
      child: MessengerScope(
        messenger: messenger,
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ProjectComposerSheet(composerId: 'notice-composer'),
        ),
      ),
    ),
  );
  await tester.pump();
}

class _PreparingComposerImages extends _FakeComposerImages {
  @override
  ComposerImagesState build(String composerId) => ComposerImagesState(
    images: [
      for (final id in ['first', 'second'])
        ComposerImageDraft(
          id: id,
          fileName: '$id.png',
          mimeType: 'image/png',
          altText: '',
          phase: const ImagePreparing(),
        ),
    ],
  );

  void finishPreparing() {
    state = state.copyWith(
      images: [
        for (final image in state.images)
          image.copyWith(
            phase: const ImageUploaded(
              UploadedDraftImage(
                cid: 'bafkimage',
                mime: 'image/png',
                size: 123,
              ),
            ),
          ),
      ],
    );
  }
}
