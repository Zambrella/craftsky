import 'dart:ui' show SemanticsAction, Tristate;

import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart'
    show sessionRegistryProvider;
import 'package:craftsky_app/feed/widgets/composer_metadata_controls.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/post_language_selection.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/pages/subscription_page.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_page_model_provider.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_feature_lock.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_support/session_registry_storage.dart';

void main() {
  testWidgets('Bluesky shows and announces selection without resizing', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var presses = 0;
    Widget appWithSelection({bool selected = false}) => _app(
      ComposerMetadataControls(
        languages: PostLanguageSelection.fromPrimary('en'),
        onLanguagesChanged: (_) {},
        sponsored: false,
        onSponsoredChanged: (_) {},
        scheduledAtLocal: null,
        onSchedulePressed: (_) {},
        showBluesky: true,
        blueskySelected: selected,
        onBlueskyPressed: () => presses++,
      ),
    );
    final control = find.byKey(const Key('composer-bluesky-control'));
    final check = find.descendant(
      of: control,
      matching: find.byIcon(CraftskyIconsBold.check),
    );
    await tester.pumpWidget(appWithSelection());
    final inactiveSize = tester.getSize(control);
    expect(check, findsNothing);

    await tester.pumpWidget(appWithSelection(selected: true));
    final bluesky = tester.getSemantics(
      find.bySemanticsLabel('Share to Bluesky'),
    );
    final icon = tester.widget<SvgPicture>(
      find.descendant(of: control, matching: find.byType(SvgPicture)),
    );
    expect(
      (icon.bytesLoader as SvgAssetLoader).assetName,
      'assets/atmosphere/bluesky-outline.svg',
    );
    expect(check, findsOneWidget);
    expect(tester.getSize(control), inactiveSize);
    expect(bluesky.flagsCollection.isSelected, Tristate.isTrue);
    expect(bluesky.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    bluesky.owner!.performAction(bluesky.id, SemanticsAction.tap);
    expect(presses, 1);

    await tester.pumpWidget(appWithSelection());
    expect(check, findsNothing);
    semantics.dispose();
  });

  testWidgets(
    'AT-007 Free composer schedule prompts for Plus and stays locked',
    (tester) async {
      var opened = 0;
      final access = SubscriptionAccess(
        did: Did.parse('did:plc:test'),
        effectiveTier: SubscriptionTier.free,
        givesAccess: false,
      );
      final container = ProviderContainer.test(
        overrides: [
          secureSessionRegistryStorageProvider.overrideWithValue(
            InMemorySessionRegistryStorage(
              SessionRegistry.empty().upsertAndActivate(
                token: 'test-token',
                did: access.did.value,
                handle: 'test.bsky.social',
              ),
            ),
          ),
          subscriptionPageModelProvider.overrideWith(
            (ref) => SubscriptionPageModel(
              access: access,
              billingAvailability: BillingAvailability.unavailable,
            ),
          ),
        ],
      );
      await container.read(sessionRegistryProvider.future);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: _app(
            ComposerMetadataControls(
              languages: PostLanguageSelection.fromPrimary('en'),
              onLanguagesChanged: (_) {},
              sponsored: false,
              onSponsoredChanged: (_) {},
              scheduledAtLocal: null,
              onSchedulePressed: (_) => opened++,
              scheduleAccess: AsyncData(access),
            ),
          ),
        ),
      );
      const label = subscriptionsEnabled
          ? 'Scheduled posts requires Plus'
          : 'Scheduled posts is coming soon';
      expect(find.bySemanticsLabel(label), findsOneWidget);
      await tester.tap(find.byType(PlusFeatureLock));
      await tester.pumpAndSettle();
      if (subscriptionsEnabled) {
        final page = tester.widget<SubscriptionPage>(
          find.byType(SubscriptionPage),
        );
        expect(page.featureTier, SubscriptionTier.plus);
      } else {
        expect(find.text(label), findsOneWidget);
      }
      expect(opened, 0);
    },
  );
  testWidgets('collapses inactive composer metadata into three icon controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        ComposerMetadataControls(
          languages: PostLanguageSelection.fromPrimary('en').add('fr'),
          onLanguagesChanged: (_) {},
          sponsored: false,
          onSponsoredChanged: (_) {},
          scheduledAtLocal: null,
          onSchedulePressed: (_) {},
        ),
      ),
    );

    expect(find.byKey(const Key('composer-language-control')), findsOneWidget);
    expect(find.byKey(const Key('composer-sponsored-control')), findsOneWidget);
    expect(find.byKey(const Key('composer-schedule-control')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Sponsored'), findsNothing);
    expect(find.text('Now'), findsNothing);
  });

  testWidgets(
    'language context shows selections and removes a checked language',
    (
      tester,
    ) async {
      var languages = PostLanguageSelection.fromPrimary('en').add('fr');
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => ComposerMetadataControls(
              languages: languages,
              onLanguagesChanged: (value) => setState(() => languages = value),
              sponsored: false,
              onSponsoredChanged: (_) {},
              scheduledAtLocal: null,
              onSchedulePressed: (_) {},
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('composer-language-control')));
      await tester.pumpAndSettle();

      expect(find.text('English'), findsOneWidget);
      expect(find.text('French'), findsOneWidget);
      expect(find.text('Add language'), findsOneWidget);

      await tester.tap(find.text('French'));
      await tester.pumpAndSettle();

      expect(languages.values, ['en']);
      expect(find.text('1'), findsOneWidget);
    },
  );

  testWidgets('language context adds another language from search', (
    tester,
  ) async {
    var languages = PostLanguageSelection.fromPrimary('en');
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => ComposerMetadataControls(
            languages: languages,
            onLanguagesChanged: (value) => setState(() => languages = value),
            sponsored: false,
            onSponsoredChanged: (_) {},
            scheduledAtLocal: null,
            onSchedulePressed: (_) {},
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('composer-language-control')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add language'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Welsh');
    await tester.pump();
    await tester.tap(find.text('Welsh').last);
    await tester.pumpAndSettle();

    expect(languages.values, ['en', 'cy']);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('sponsored context checks the option and activates its color', (
    tester,
  ) async {
    var sponsored = false;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) => ComposerMetadataControls(
            languages: PostLanguageSelection.fromPrimary('en'),
            onLanguagesChanged: (_) {},
            sponsored: sponsored,
            onSponsoredChanged: (value) => setState(() => sponsored = value),
            scheduledAtLocal: null,
            onSchedulePressed: (_) {},
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('composer-sponsored-control')));
    await tester.pumpAndSettle();
    expect(find.text('Sponsored'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    expect(
      find.text(
        'This post includes sponsorship or other commercial consideration',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Sponsored'));
    await tester.pumpAndSettle();

    expect(sponsored, isTrue);
    final button = tester.widget<IconButton>(
      find.byKey(const Key('composer-sponsored-control')),
    );
    expect(button.color, AppTheme.lightThemeData.colorScheme.primary);
  });

  testWidgets('scheduled control shows a compact primary date and time', (
    tester,
  ) async {
    var presses = 0;
    await tester.pumpWidget(
      _app(
        ComposerMetadataControls(
          languages: PostLanguageSelection.fromPrimary('en'),
          onLanguagesChanged: (_) {},
          sponsored: false,
          onSponsoredChanged: (_) {},
          scheduledAtLocal: DateTime(2026, 9, 15, 14, 30),
          onSchedulePressed: (_) => presses++,
        ),
      ),
    );

    expect(find.text('Sep 15, 2:30 PM'), findsOneWidget);
    final schedule = find.byKey(const Key('composer-schedule-control'));
    expect(tester.widget<TextButton>(schedule), isNotNull);
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: schedule, matching: find.byType(Icon)),
          )
          .color,
      AppTheme.lightThemeData.colorScheme.primary,
    );

    await tester.tap(schedule);
    expect(presses, 1);
  });

  testWidgets('announces complete metadata values and selected states', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        ComposerMetadataControls(
          languages: PostLanguageSelection.fromPrimary('en').add('fr'),
          onLanguagesChanged: (_) {},
          sponsored: true,
          onSponsoredChanged: (_) {},
          scheduledAtLocal: null,
          onSchedulePressed: (_) {},
        ),
      ),
    );

    final languages = tester.getSemantics(
      find.bySemanticsLabel('Post languages'),
    );
    expect(languages.value, 'English, French');
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Sponsored'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('When')).value,
      'Now',
    );
    semantics.dispose();
  });

  testWidgets('hides unavailable actions and wraps without overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: ComposerMetadataControls(
            languages: PostLanguageSelection.fromPrimary('en'),
            onLanguagesChanged: (_) {},
            sponsored: false,
            onSponsoredChanged: null,
            showSponsored: false,
            scheduledAtLocal: null,
            onSchedulePressed: null,
            showSchedule: false,
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('composer-language-control')), findsOneWidget);
    expect(find.byKey(const Key('composer-sponsored-control')), findsNothing);
    expect(find.byKey(const Key('composer-schedule-control')), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('composer-language-control'))).height,
      48,
    );
    expect(tester.takeException(), isNull);
  });
}

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.lightThemeData,
  localizationsDelegates: appLocalizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);
