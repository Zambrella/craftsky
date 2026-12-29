import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/editor.dart';
import 'package:craftsky_app/collections/gallery.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/widgets/form_action_layout.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test_support/member_browsing_context.dart';

class _RetryApi extends CollectionApi {
  new() : super(Dio());
  final saving = Completer<void>();
  final attempts = <(String, String)>[];
  @override
  Future<Json> choices(String q, String? cursor) async => {
    'items': <Json>[
      for (final title in ['Scarf', 'Jumper'])
        if (title.toLowerCase().contains(q.toLowerCase()))
          {
            'makeUri': 'at://did:plc:test/social.craftsky.feed.post/$title',
            'displayName': title,
            'craftType': title == 'Jumper'
                ? 'social.craftsky.feed.defs#knitting'
                : 'social.craftsky.feed.defs#crochet',
            'choices': <Json>[
              if (title == 'Scarf')
                {
                  'source': 'at://did:plc:test/social.craftsky.feed.post/Scarf',
                  'image': <String, dynamic>{
                    'thumb': 'https://example.com/first',
                    'cid': 'first',
                  },
                },
              {
                'source': 'at://did:plc:test/social.craftsky.feed.post/$title',
                'image': <String, dynamic>{
                  'thumb': 'https://example.com/photo',
                  'cid': title,
                },
              },
            ],
          },
    ],
  };
  @override
  Future<Json?> write({
    required String operation,
    Json? old,
    Json? record,
  }) async {
    attempts.add((operation, jsonEncode(record)));
    await saving.future;
    if (attempts.length == 1) {
      throw const PdsMutationAmbiguousException(retryAfterSeconds: 1);
    }
    throw const ApiBadRequest(
      'pds_record_conflict',
      details: ApiFailureDetails(statusCode: 409),
    );
  }
}

class _SuccessApi extends CollectionApi {
  new() : super(Dio());

  int lists = 0;
  int details = 0;

  @override
  Future<List<Json>> list(String did) async {
    lists++;
    return [];
  }

  @override
  Future<Json> get(GalleryId id) async {
    details++;
    return {};
  }

  @override
  Future<Json?> write({
    required String operation,
    Json? old,
    Json? record,
  }) async => record;
}

void main() {
  Future<void> openEditor(
    WidgetTester tester,
    CollectionApi api, {
    required bool create,
  }) async {
    const did = 'did:plc:test';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testMemberBrowsingOverride,
          collectionApiProvider.overrideWithValue(api),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => editCollection(
                  context,
                  did,
                  old: create
                      ? null
                      : <String, dynamic>{
                          'did': did,
                          'rkey': '3kabcde234567',
                          'cid': 'c',
                          'record': <String, dynamic>{
                            'name': 'Knits',
                            'position': 1,
                            'items': <Json>[],
                          },
                        },
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  for (final deleting in [true, false]) {
    testWidgets(
      deleting
          ? 'deletion refreshes only the profile list'
          : 'editing refreshes both profile and gallery',
      (tester) async {
        final api = _SuccessApi();
        await openEditor(tester, api, create: false);
        final container = ProviderScope.containerOf(
          tester.element(find.text('Save')),
          listen: false,
        );
        const did = 'did:plc:test';
        final list = container.listen(collectionListProvider(did), (_, _) {});
        final detail = container.listen(
          collectionProvider((did: did, rkey: '3kabcde234567')),
          (_, _) {},
        );
        addTearDown(list.close);
        addTearDown(detail.close);
        await tester.pumpAndSettle();
        expect((api.lists, api.details), (1, 1));
        if (deleting) {
          await tester.ensureVisible(find.text('Delete collection'));
          await tester.tap(find.text('Delete collection'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Delete'));
        } else {
          await tester.enterText(find.byType(TextField).first, 'Winter');
          await tester.tap(find.text('Save'));
        }
        await tester.pumpAndSettle();
        expect(api.lists, 2);
        expect(api.details, deleting ? 1 : 2);
      },
    );
  }

  testWidgets(
    'back protects description edits and keeps the draft until discarded',
    (tester) async {
      final api = _RetryApi();
      await openEditor(tester, api, create: true);
      await tester.enterText(find.byType(TextField).at(1), 'Handmade');
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Handmade'), findsOneWidget);
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(api.attempts, isEmpty);
    },
  );

  testWidgets('reverting an edit allows immediate exit', (tester) async {
    await openEditor(tester, _RetryApi(), create: false);
    await tester.enterText(find.byType(TextField).first, 'Changed');
    await tester.enterText(find.byType(TextField).first, 'Knits');
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('projects are selected on a separate page and kept on Back', (
    tester,
  ) async {
    final api = _RetryApi();
    await openEditor(tester, api, create: true);
    await tester.enterText(find.byType(TextField).first, 'Winter');
    expect(find.byType(Checkbox), findsNothing);
    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsNothing);
    await tester.tap(find.text('Jumper'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Winter'), findsOneWidget);
    expect(find.text('1 project selected'), findsOneWidget);
    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Checkbox>(find.byType(Checkbox).first).value,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('composer-details-done')));
    await tester.pumpAndSettle();
    expect(find.text('1 project selected'), findsOneWidget);
    expect(find.byType(CollectionImage), findsNothing);
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.byType(CollectionImage), findsOneWidget);
    expect(api.attempts, isEmpty);
  });

  testWidgets('one list pins selected projects and supports inline ordering', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 750));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await openEditor(tester, _RetryApi(), create: true);
    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('Scarf'), lessThan(y('Jumper')));
    expect(find.text('Knitting'), findsOneWidget);
    await tester.tap(find.text('Knitting'));
    await tester.pumpAndSettle();
    expect(find.text('Scarf'), findsNothing);
    await tester.tap(find.text('Knitting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jumper'));
    await tester.pumpAndSettle();
    expect(find.text('Jumper'), findsOneWidget);
    expect(y('Jumper'), lessThan(y('Scarf')));
    await tester.tap(find.text('Scarf'));
    await tester.pumpAndSettle();
    final handles = find.byType(ReorderableDragStartListener);
    expect(handles, findsNWidgets(2));
    final target = tester.getCenter(handles.first);
    final drag = await tester.startGesture(tester.getCenter(handles.last));
    await tester.pump();
    await drag.moveBy(const Offset(0, -22));
    await tester.pump();
    await drag.moveTo(target + const Offset(0, 8));
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect(y('Scarf'), lessThan(y('Jumper')));
    await tester.tap(find.text('Scarf'));
    await tester.pumpAndSettle();
    expect(find.text('Use for cover'), findsNothing);
    expect(find.text('Choose photo'), findsOneWidget);
    final second = find.bySemanticsLabel('Photo 2 of 2');
    await tester.ensureVisible(second);
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(find.text('Use automatic photo'), findsNothing);
    expect(
      (tester
              .widget<CollectionImage>(find.byType(CollectionImage).first)
              .media['image']
          as Json)['cid'],
      'Scarf',
    );
    await tester.tap(find.bySemanticsLabel('Photo 1 of 2'));
    await tester.pumpAndSettle();
    expect(
      (tester
              .widget<CollectionImage>(find.byType(CollectionImage).first)
              .media['image']
          as Json)['cid'],
      'first',
    );
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(y('Jumper'), lessThan(y('Scarf')));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.prefixIcon, isNotNull);
    expect(field.decoration?.hintText, 'Find your projects');
    await tester.enterText(find.byType(TextField), 'Scarf');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Jumper'), findsNothing);
    expect(find.text('1 of 200 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search text'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear search text'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    expect(field.focusNode!.hasFocus, isTrue);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(field.focusNode!.hasFocus, isFalse);
    expect(y('Jumper'), lessThan(y('Scarf')));
  });

  final explanation = find.textContaining('A collection groups your projects');
  testWidgets('only the new collection form explains collections', (
    tester,
  ) async {
    await openEditor(tester, _RetryApi(), create: true);
    expect(explanation, findsOneWidget);
    expect(
      tester.getTopLeft(explanation).dy,
      lessThan(tester.getTopLeft(find.byType(BrandTextField).first).dy),
    );
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(explanation, findsNothing);
  });

  testWidgets('uncertain save retries exactly and conflict offers reload', (
    tester,
  ) async {
    final api = _RetryApi();
    await openEditor(tester, api, create: false);
    expect(explanation, findsNothing);
    expect(find.byType(FormActionLayout), findsOneWidget);
    expect(find.byType(BrandTextField), findsNWidgets(2));
    expect(find.text('5/50'), findsOneWidget);
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('0/500'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Winter knits');
    tester.view.viewInsets = FakeViewPadding(
      bottom: 200 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.text('12/50'), findsOneWidget);
    await tester.tap(find.byKey(const Key('form-keyboard-done')));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(api.attempts, isEmpty);
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.text('Winter knits'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('collection-save')),
        matching: find.text('Saving…'),
      ),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    api.saving.complete();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Retry same save'));
    await tester.pumpAndSettle();
    expect(api.attempts, hasLength(2));
    expect(api.attempts.last, api.attempts.first);
    await tester.tap(find.text('Discard edits and reload'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });
}
