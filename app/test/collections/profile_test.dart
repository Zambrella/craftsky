import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/gallery.dart';
import 'package:craftsky_app/collections/memberships.dart';
import 'package:craftsky_app/collections/strip.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/widgets/profile_bio.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/sharing/record_links.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MembershipApi extends CollectionApi {
  new() : super(Dio());
  int calls = 0;
  @override
  Future<Json> memberships(GalleryId id) async {
    if (++calls == 1) throw const FormatException();
    return {
      'project': {
        'makeUri': 'at://did:plc:alice/social.craftsky.feed.post/3kabcde234566',
      },
      'items': [
        {'name': 'Knits', 'rkey': '3kabcde234567', 'contains': true},
      ],
    };
  }
}

class _PendingApi extends CollectionApi {
  new() : super(Dio());
  final requests = <(String, String)>[];
  @override
  Future<Json> memberships(GalleryId id) async => {
    'items': <Json>[],
    'pending': [
      {'make': '3kabcde234566', 'rkey': '3kabcde234567', 'state': 'retry'},
    ],
  };
  @override
  Future<void> resolve(GalleryId id, String make, String action) async {
    requests.add((make, action));
  }
}

void main() {
  const did = 'did:plc:alice';
  const rkey = '3kabcde234567';
  testWidgets('pending additions recover from an update without media', (
    tester,
  ) async {
    final api = _PendingApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [collectionApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: ProjectCollections(did: did, rkey: '3kabcde234568'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Retry addition', 'Dismiss']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(api.requests, [
      ('3kabcde234566', 'retry'),
      ('3kabcde234566', 'dismiss'),
    ]);
  });
  testWidgets('project memberships recover from a failed load', (tester) async {
    final api = _MembershipApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [collectionApiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [
                Consumer(
                  builder: (context, ref, _) => IconButton(
                    onPressed: ProjectCollections.menuAction(context, ref, (
                      did: did,
                      rkey: rkey,
                    )),
                    icon: const Icon(CraftskyIconsBold.more),
                  ),
                ),
                const ProjectCollections(did: did, rkey: rkey),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry loading collections'));
    await tester.pumpAndSettle();
    expect(find.text('Knits'), findsOneWidget);
    expect(find.byIcon(CraftskyIcons.collections), findsOneWidget);
    expect(find.text('Add to collections'), findsNothing);
    await tester.tap(find.byIcon(CraftskyIconsBold.more));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('New collection'), findsNothing);
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Knits'), findsOneWidget);
  });
  test('share URL round trips the typed collection route', () {
    const route = CollectionRoute(did: did, rkey: rkey);
    final url = Uri.parse(RecordLinks.collection(did, rkey));
    expect(url.host, 'app.craftsky.social');
    expect(url.pathSegments, ['profiles', did, 'collections', rkey]);
    expect(url.path, route.location);
  });
  testWidgets('share image action sits between description and grid', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionProvider((did: did, rkey: rkey)).overrideWith(
            (_) async => <String, dynamic>{
              'name': 'Winter',
              'description': 'Warm layers',
              'record': <String, dynamic>{},
              'count': 1,
            },
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const CollectionGallery(did: did, rkey: rkey),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final action = tester.getRect(find.text('Create a share image'));
    expect(
      action.top,
      greaterThan(tester.getRect(find.byType(ProfileBio)).bottom),
    );
    expect(
      action.bottom,
      lessThan(tester.getRect(find.byType(CollectionGrid)).top),
    );
  });

  testWidgets('gallery taps use a clipped ink surface above the photo', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CollectionGrid(
            did: did,
            tiles: [
              {
                'title': 'Jumper',
                'media': {
                  'image': {'thumb': 'https://example.com/jumper'},
                },
              },
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final photo = find.byType(CollectionImage);
    final ink = find.descendant(of: photo, matching: find.byType(InkWell));
    expect(ink, findsOneWidget);
    expect(tester.getRect(ink), tester.getRect(photo));
    final surface = tester.widget<Material>(
      find.descendant(of: photo, matching: find.byType(Material)),
    );
    expect(surface.type, MaterialType.transparency);
    expect(
      find.ancestor(of: ink, matching: find.byType(ClipRRect)),
      findsOneWidget,
    );
  });

  testWidgets('a single profile collection starts at the left with body text', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionListProvider(did).overrideWith(
            (_) async => <Json>[
              {'name': 'Winter', 'rkey': rkey},
            ],
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: AppTheme.lightThemeData,
          home: const Scaffold(
            body: SizedBox(
              width: 400,
              child: CollectionStrip(did: did, owner: false),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = find.text('Winter');
    expect(tester.getCenter(title).dx, lessThan(100));
    final text = tester.widget<RichText>(
      find.descendant(of: title, matching: find.byType(RichText)),
    );
    final body = Theme.of(tester.element(title)).textTheme.bodyMedium!;
    expect(text.text.style?.color, body.color);
    expect(text.text.style?.fontWeight, body.fontWeight);
    expect(text.text.style?.height, 1.2);
    final ink = find.descendant(
      of: find.byType(CollectionStrip),
      matching: find.byType(InkWell),
    );
    expect(tester.widget<InkWell>(ink).borderRadius, BorderRadius.circular(16));
    final bounds = tester.getRect(ink);
    expect(bounds.contains(tester.getCenter(title)), isTrue);
    expect(bounds.contains(tester.getCenter(find.text('Empty'))), isTrue);
  });

  for (final owner in [true, false]) {
    testWidgets('empty strip creation affordance for owner=$owner', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionListProvider(did).overrideWith((_) async => <Json>[]),
          ],
          child: MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: CollectionStrip(did: did, owner: owner),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('New collection'),
        owner ? findsOneWidget : findsNothing,
      );
      if (!owner) {
        expect(tester.getSize(find.byType(CollectionStrip)).height, 0);
      }
    });
    testWidgets('collection actions respect owner=$owner', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionProvider((did: did, rkey: rkey)).overrideWith(
              (_) async => <String, dynamic>{
                'did': did,
                'rkey': rkey,
                'name': 'Winter',
                'count': owner ? 0 : 1,
                if (owner) 'record': <String, dynamic>{'items': <Object>[]},
              },
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const CollectionGallery(did: did, rkey: rkey),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Winter'), findsOneWidget);
      expect(find.text('View maker profile'), findsNothing);
      await tester.tap(find.byTooltip('More collection actions'));
      await tester.pumpAndSettle();
      expect(find.text('View maker profile'), findsOneWidget);
      expect(find.text('Share'), owner ? findsNothing : findsOneWidget);
      expect(
        find.text('Edit collection'),
        owner ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Report collection'),
        owner ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Copy link'),
        owner ? findsNothing : findsOneWidget,
      );
    });
  }
}
