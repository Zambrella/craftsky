import 'package:craftsky_app/challenges/challenge_info.dart';
import 'package:craftsky_app/challenges/challenges.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/browsing/guest_session.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('loading an account cannot consume confirmed entry', (
    tester,
  ) async {
    final session = GuestSession()
      ..prepareSignIn('/feed?challenge=stitch', enter: 'stitch')
      ..confirmEntry();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          guestSessionProvider.overrideWithValue(session),
          browsingContextProvider.overrideWithBuild(
            (ref, notifier) => const BrowsingLoading(epoch: 1),
          ),
          challengeDetailProvider('stitch').overrideWith((ref) async => null),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          home: ChallengeActions(slug: 'stitch'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(session.consumeEntry('stitch'), isTrue);
  });
  for (final status in ['active', 'ended']) {
    testWidgets('$status shows readable craft and appropriate actions', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            challengeDetailProvider('stitch').overrideWith(
              (ref) async => {
                'name': 'Pocket Party Sew-Along',
                'terms': [
                  {'text': 'One entry per maker.'},
                ],
                'rules': [
                  {'text': 'Share a photo.\n' * 40},
                ],
                'hashtag': 'Stitch2027',
                'crafts': ['sewing'],
                'startsAt': '2027-01-01T00:00:00Z',
                'endsAt': '2027-02-01T00:00:00Z',
                'status': status,
              },
            ),
          ],
          child: MaterialApp(
            theme: status == 'active'
                ? AppTheme.lightThemeData
                : AppTheme.darkThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            home: const ChallengeInfo(slug: 'stitch'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (status == 'active') {
        expect(find.text('Enter challenge').hitTestable(), findsOneWidget);
      }
      for (final expanded in [true, false, true, false]) {
        final terms = find.text('Terms');
        await tester.ensureVisible(terms);
        await tester.pumpAndSettle();
        await tester.tap(terms);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.text('One entry per maker.', findRichText: true),
          expanded ? findsOneWidget : findsNothing,
        );
      }
      expect(find.text('Sewing'), findsOneWidget);
      expect(find.byTooltip('Share'), findsOneWidget);
      expect(find.byType(CraftskyDialog), findsOneWidget);
      expect(
        find.text('Enter challenge'),
        status == 'active' ? findsOneWidget : findsNothing,
      );
    });
  }
}
