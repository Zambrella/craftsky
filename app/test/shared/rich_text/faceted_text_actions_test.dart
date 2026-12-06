import 'dart:ui' show SemanticsAction;

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/rich_text/providers/facet_action_providers.dart';
import 'package:craftsky_app/shared/rich_text/widgets/faceted_text.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('FacetedText actions', () {
    testWidgets('UT-009 tapping a mention navigates by its facet DID', (
      tester,
    ) async {
      final router = _router(
        FacetedText(
          text: '@old.example',
          facets: [
            _facet(0, 12, {
              r'$type': 'app.bsky.richtext.facet#mention',
              'did': 'did:plc:alice',
            }),
          ],
        ),
      );

      await _pump(tester, router: router);
      expect(find.text('@old.example'), findsOneWidget);
      await tester.tap(find.text('@old.example'));
      await tester.pumpAndSettle();

      expect(find.text('profile:did:plc:alice'), findsOneWidget);
    });

    testWidgets('AT-006 tapping a link confirms before launching', (
      tester,
    ) async {
      Uri? launched;
      final router = _router(
        FacetedText(
          text: 'https://craftsky.social',
          facets: [
            _facet(0, 23, {
              r'$type': 'app.bsky.richtext.facet#link',
              'uri': 'https://craftsky.social',
            }),
          ],
        ),
      );

      await _pump(
        tester,
        router: router,
        overrides: [
          facetUrlLauncherProvider.overrideWithValue((uri) async {
            launched = uri;
            return true;
          }),
        ],
      );

      expect(find.text('craftsky.social'), findsOneWidget);
      expect(find.text('https://craftsky.social'), findsNothing);

      await tester.tap(find.text('craftsky.social'));
      await tester.pumpAndSettle();

      expect(find.text('Open link?'), findsOneWidget);
      expect(find.text('This will open outside CraftSky.'), findsOneWidget);
      expect(find.text('https://craftsky.social'), findsOneWidget);
      expect(launched, isNull);

      await tester.tap(find.text('Open link'));
      await tester.pumpAndSettle();

      expect(launched, Uri.parse('https://craftsky.social'));
    });

    testWidgets('AT-006 tapping a hashtag navigates with tag context', (
      tester,
    ) async {
      final router = _router(
        FacetedText(
          text: '#SockKAL',
          facets: [
            _facet(0, 8, {
              r'$type': 'app.bsky.richtext.facet#tag',
              'tag': 'SockKAL',
            }),
          ],
        ),
      );

      await _pump(tester, router: router);
      await tester.tap(find.text('#SockKAL'));
      await tester.pumpAndSettle();

      expect(find.text('search:SockKAL'), findsOneWidget);
    });

    testWidgets('only the named project link has a clickable Notebook icon', (
      tester,
    ) async {
      const rawUrl = 'https://app.craftsky.social/posts/did:plc:alice/regular';
      final router = _router(
        FacetedText(
          text: 'Birch socks $rawUrl',
          showProjectLinkIcon: true,
          facets: [
            _facet(0, 11, {
              r'$type': 'app.bsky.richtext.facet#link',
              'uri': 'https://app.craftsky.social/posts/did:plc:alice/earlier',
            }),
            _facet(12, 12 + rawUrl.length, {
              r'$type': 'app.bsky.richtext.facet#link',
              'uri': rawUrl,
            }),
          ],
        ),
      );

      await _pump(tester, router: router);
      final icon = find.byIcon(CraftskyIcons.projectPost);
      expect(icon, findsOneWidget);
      final link = find.bySemanticsLabel('Birch socks');
      expect(link, findsOneWidget);
      expect(
        tester
            .getSemantics(link)
            .getSemanticsData()
            .hasAction(
              SemanticsAction.tap,
            ),
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(find.text('post:did:plc:alice/earlier'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text('post:did:plc:alice/earlier'), findsOneWidget);
    });

    testWidgets('AT-006 destination failures do not crash', (tester) async {
      final router = _router(
        FacetedText(
          text: 'https://craftsky.social',
          facets: [
            _facet(0, 23, {
              r'$type': 'app.bsky.richtext.facet#link',
              'uri': 'https://craftsky.social',
            }),
          ],
        ),
      );

      await _pump(
        tester,
        router: router,
        overrides: [
          facetUrlLauncherProvider.overrideWithValue((_) async {
            throw Exception('launcher failed');
          }),
        ],
      );
      await tester.tap(find.text('craftsky.social'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open link'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required GoRouter router,
  List<dynamic> overrides = const [],
}) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: List.from(overrides),
      child: MaterialApp.router(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
}

GoRouter _router(Widget home) {
  return GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(body: home),
      ),
      GoRoute(
        path: '/profiles/:did',
        builder: (context, state) => Scaffold(
          body: Text('profile:${state.pathParameters['did']}'),
        ),
      ),
      GoRoute(
        path: '/search/tags',
        builder: (context, state) => Scaffold(
          body: Text('search:${state.uri.queryParameters['tag']}'),
        ),
      ),
      GoRoute(
        path: '/posts/:did/:rkey',
        builder: (context, state) => Scaffold(
          body: Text(
            'post:${state.pathParameters['did']}/${state.pathParameters['rkey']}',
          ),
        ),
      ),
    ],
  );
}

Map<String, dynamic> _facet(
  int byteStart,
  int byteEnd,
  Map<String, dynamic> feature,
) {
  return {
    'index': {'byteStart': byteStart, 'byteEnd': byteEnd},
    'features': [feature],
  };
}
