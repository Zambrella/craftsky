import 'dart:convert';

import 'package:craftsky_app/challenges/challenge_feed.dart';
import 'package:craftsky_app/challenges/challenge_info.dart';
import 'package:craftsky_app/challenges/challenges.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/search/models/search_post_page.dart';
import 'package:craftsky_app/search/providers/search_repository_provider.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../search/fakes/fake_search_repository.dart';
import '../test_support/member_browsing_context.dart';

void main() {
  testWidgets(
    'guest direct link uses the project search and rechecks withdrawal',
    (
      tester,
    ) async {
      var published = true;
      final calls = <Map<String, String>>[];
      final search = FakeSearchRepository()
        ..onAdvanced = (params) async {
          calls.add(params);
          return SearchPostPage(
            items: const [],
            cursor: calls.length == 1 ? 'next' : null,
          );
        };
      const slug = 'stitch';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testGuestBrowsingOverride,
            searchRepositoryProvider.overrideWithValue(search),
            challengeDetailProvider(slug).overrideWith(
              (ref) async => published
                  ? {
                      'name': 'Stitch',
                      'crafts': <String>[],
                      'startsAt': '2026-01-01T00:00:00Z',
                      'endsAt': '2027-01-01T00:00:00Z',
                      'slug': slug,
                      'status': 'active',
                      'hashtag': 'Stitch2027',
                    }
                  : null,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            home: Scaffold(
              appBar: AppBar(actions: const [ChallengeActions(slug: slug)]),
              body: const ChallengeFeed(slug: slug),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final encoded = calls.single['criteria']!;
      expect(
        jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(encoded)))),
        challengeCriteria('stitch2027'),
      );
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(calls.last['cursor'], 'next');
      expect(find.text('No projects yet.'), findsOneWidget);
      expect(find.byTooltip('Search challenge projects'), findsOneWidget);
      expect(find.textContaining('#Stitch2027'), findsOneWidget);
      await tester.tap(find.text('View challenge'));
      await tester.pumpAndSettle();
      expect(find.byType(CraftskyDialog), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      published = false;
      ProviderScope.containerOf(tester.element(find.byType(ChallengeFeed)))
          .invalidate(challengeDetailProvider(slug));
      await tester.pumpAndSettle();
      expect(find.text('This challenge is unavailable.'), findsOneWidget);
      expect(find.byTooltip('Challenge info'), findsNothing);
      expect(find.byTooltip('Search challenge projects'), findsNothing);
      expect(calls, hasLength(2));
    },
  );
}
