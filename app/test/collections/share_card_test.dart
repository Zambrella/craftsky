import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/share_card.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/recording_messenger.dart';
import '../test_support/member_browsing_context.dart';

void main() {
  testWidgets(
    'Spotlight reorders photos without changing the collection',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const did = 'did:plc:test';
      final client = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) => handler.resolve(
              Response<Json>(
                requestOptions: request,
                statusCode: 200,
                data: {
                  'did': did,
                  'handle': 'maker.test',
                  'crafts': <String>[],
                },
              ),
            ),
          ),
        );
      final items = <Json>[
        for (var i = 1; i <= 5; i++)
          {
            'title': 'Make $i',
            'media': <String, dynamic>{
              'image': <String, dynamic>{
                'fullsize': 'https://example.com/$i.jpg',
              },
            },
          },
      ];
      final feedback = RecordingMessenger();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            collectionApiProvider.overrideWithValue(CollectionApi(client)),
          ],
          child: MaterialApp(
            builder: (_, child) =>
                MessengerScope(messenger: feedback, child: child!),
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CollectionCard(
              view: {
                'did': did,
                'rkey': '3kabcde234567',
                'name': 'My handmade wardrobe',
                'items': items,
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Projects · 4 of 4'), findsOneWidget);
      expect(find.byTooltip('Change projects'), findsNothing);
      await tester.tap(find.text('My handmade wardrobe'));
      await tester.pumpAndSettle();
      expect(find.text('My handmade wardrobe'), findsOneWidget);
      expect(find.bySemanticsLabel('Enlarge preview'), findsNothing);
      expect(find.text('Share image').hitTestable(), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      expect(find.text('CraftSky'), findsOneWidget);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger
        ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(feedback.calls.single, ('info', 'Link copied', null));
      expect(Uri.parse(copied!).pathSegments, [
        'profiles',
        did,
        'collections',
        '3kabcde234567',
      ]);
      expect(find.text('Copy link').hitTestable(), findsOneWidget);
      expect(tester.getCenter(find.text('Copy link')).dy, greaterThan(750));
      tester.view.physicalSize = const Size(375, 400);
      await tester.pumpAndSettle();
      final copy = tester.getCenter(find.text('Copy link'));
      expect(copy.dy, greaterThan(340));
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit projects').hitTestable(), findsOneWidget);
      expect(tester.getCenter(find.text('Copy link')), copy);
      expect(find.text('Share image').hitTestable(), findsOneWidget);
      tester.view.physicalSize = const Size(375, 812);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Story · 9:16'));
      await tester.pumpAndSettle();
      expect(
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.text('My handmade wardrobe'),
                    matching: find.byType(ColoredBox),
                  )
                  .first,
            )
            .height,
        640,
      );
      await tester.tap(find.text('Edit projects'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(tester.getSize(sheet).height, lessThan(812 * .75));
      tester.view.physicalSize = const Size(375, 480);
      await tester.pumpAndSettle();
      expect(tester.getSize(sheet).height, closeTo(480 * .9, 1));
      expect(find.text('Done').hitTestable(), findsOneWidget);
      tester.view.physicalSize = const Size(375, 812);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Move later').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Projects · 3 of 4'), findsOneWidget);
      expect(find.bySemanticsLabel('Edit project 1, Make 2'), findsOneWidget);
      expect(items.first['title'], 'Make 1');
    },
  );
}
