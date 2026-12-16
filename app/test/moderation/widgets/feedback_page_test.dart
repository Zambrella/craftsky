import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/feedback_page.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'standalone child safety concerns can be retried without losing details',
    (tester) async {
      var attempts = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: FeedbackPage(
              reason: 'childSafety',
              send: (reason, message) async {
                expect(reason, 'childSafety');
                expect(message, 'Location');
                return ++attempts == 2;
              },
            ),
          ),
        ),
      );
      expect(find.text('Report a child safety concern'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.textContaining('Never download'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '  Location  ');
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.scrollUntilVisible(
          find.text('Submit'),
          100,
          scrollable: find
              .descendant(
                of: find.byType(SingleChildScrollView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Submit'));
        await tester.pumpAndSettle();
        if (i == 0) expect(find.textContaining('try again'), findsOneWidget);
      }
      expect(find.textContaining('received your message'), findsOneWidget);
    },
  );
}
