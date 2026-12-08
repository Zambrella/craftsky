import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/profile/widgets/profile_customisation_theme.dart';
import 'package:craftsky_app/settings/pages/profile_customisation_page.dart';
import 'package:craftsky_app/shared/image/image_cache_providers.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/pages/subscription_page.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_page_model_provider.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/plus_tier_icon.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/image_cache_fakes.dart';
import '../fakes/recording_messenger.dart';
import '../profile/fakes/fake_profile_repository.dart';

final _defaultProfile = Profile(
  did: 'did:plc:alice',
  handle: 'alice.example',
  crafts: const [],
);

FakeProfileRepository _repository({
  Future<Profile> Function()? onFetchMe,
  Future<ProfileCustomisation> Function(ProfileCustomisation)? onSave,
}) => FakeProfileRepository(
  onFetchMe: onFetchMe ?? () async => _defaultProfile,
  onUpdateCustomisation: onSave ?? (value) async => value,
);

final class _RegistryStorage implements SessionRegistryStorage {
  SessionRegistry _registry = SessionRegistry.empty().upsertAndActivate(
    token: 'test-token',
    did: 'did:plc:alice',
    handle: 'alice.example',
  );

  @override
  Future<SessionRegistry> read() async => _registry;

  @override
  Future<void> write(SessionRegistry registry) async => _registry = registry;
}

Widget _app({
  required FakeProfileRepository repository,
  required Widget home,
  ThemeData? theme,
  RecordingMessenger? messenger,
  FakeBaseCacheManager? imageCache,
  SubscriptionTier tier = SubscriptionTier.plus,
  TextScaler textScaler = TextScaler.noScaling,
}) => ProviderScope(
  overrides: [
    // This override belongs to the test harness's root ProviderScope.
    // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
    profileRepositoryProvider.overrideWithValue(repository),
    // The root test scope supplies an in-memory registry for each test.
    // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
    secureSessionRegistryStorageProvider.overrideWithValue(_RegistryStorage()),
    // The root test scope supplies entitlements without a billing request.
    // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
    subscriptionAccessProvider.overrideWith(
      (ref, lease) async => SubscriptionAccess(
        did: lease.account.did,
        effectiveTier: tier,
        givesAccess: tier != SubscriptionTier.free,
      ),
    ),
    subscriptionPageModelProvider.overrideWith(
      (ref) => SubscriptionPageModel(
        access: SubscriptionAccess(
          did: _defaultProfile.did,
          effectiveTier: tier,
          givesAccess: tier != SubscriptionTier.free,
        ),
        billingAvailability: BillingAvailability.unavailable,
      ),
    ),
    if (imageCache != null)
      profileImageCacheManagerProvider.overrideWith((ref) => imageCache),
  ],
  child: MessengerScope(
    messenger: messenger ?? RecordingMessenger(),
    child: MaterialApp(
      theme: theme ?? AppTheme.lightThemeData,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: home,
    ),
  ),
);

Future<void> _pumpRoutedPage(
  WidgetTester tester, {
  FakeProfileRepository? repository,
}) async {
  await tester.pumpWidget(
    _app(
      repository: repository ?? _repository(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const ProfileCustomisationPage(),
              ),
            ),
            child: const Text('Open customisation'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open customisation'));
  await tester.pumpAndSettle();
}

Future<void> _tapChoice(WidgetTester tester, String label) async {
  final choice = find.widgetWithText(ChoiceChip, label);
  await tester.ensureVisible(choice);
  await tester.tap(choice);
  await tester.pump();
}

void main() {
  testWidgets('edits a live local preview and saves both choices', (
    tester,
  ) async {
    ProfileCustomisation? submitted;
    final messenger = RecordingMessenger();
    final imageCache = FakeBaseCacheManager();
    final repository = FakeProfileRepository(
      onFetchMe: () async => Profile(
        did: 'did:plc:alice',
        handle: 'alice.example',
        displayName: 'Alice',
        avatar: 'https://example.test/alice.jpg',
        crafts: [],
      ),
      onUpdateCustomisation: (value) async {
        submitted = value;
        return value;
      },
    );

    await tester.pumpWidget(
      _app(
        repository: repository,
        imageCache: imageCache,
        messenger: messenger,
        home: const ProfileCustomisationPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Colour'), findsOneWidget);
    expect(find.text('Profile border'), findsNothing);
    expect(find.text('Profile background'), findsOneWidget);
    expect(find.text('Green'), findsOneWidget);
    expect(find.text('Lime'), findsNothing);
    expect(
      tester
          .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .imageUrl,
      'https://example.test/alice.jpg',
    );
    expect(
      tester.widget<ProfileAvatar>(find.byType(ProfileAvatar)).showShadow,
      isFalse,
    );
    final cobaltChip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Cobalt'),
    );
    expect(
      cobaltChip.color?.resolve({WidgetState.selected}),
      profileColour(profileColourBundles['cobalt']!.base),
    );
    final preview = find.byKey(const Key('profile-header-background'));
    final previewRect = tester.getRect(preview);
    await _tapChoice(tester, 'Terracotta');
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.widgetWithText(ChoiceChip, 'Punch Needle'),
      300,
      scrollable: scrollable,
    );
    await tester.drag(scrollable, const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Punch Needle'));
    await tester.pumpAndSettle();
    expect(tester.getRect(preview), previewRect);
    expect(find.byType(ProfileAvatar).hitTestable(), findsOneWidget);

    final avatar = tester.widget<Container>(
      find.byKey(const Key('profile-avatar-border')),
    );
    final border = (avatar.decoration! as BoxDecoration).border! as Border;
    expect(border.top.color, const Color(0xFF9A442D));
    expect(border.top.width, 5);
    expect(
      find.byKey(const Key('profile-header-background-texture')),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<CraftIcon>(find.byType(CraftIcon))
          .map((icon) => icon.craft),
      everyElement('punch-needle'),
    );

    await tester.scrollUntilVisible(
      find.widgetWithText(ChunkyButton, 'Save'),
      300,
      scrollable: scrollable,
    );
    expect(tester.getRect(preview), previewRect);
    await tester.tap(find.widgetWithText(ChunkyButton, 'Save'));
    await tester.pumpAndSettle();

    expect(
      submitted,
      const ProfileCustomisation(
        colour: 'terracotta',
        background: 'craft-punch-needle',
      ),
    );
    expect(messenger.calls.last.$2, 'Profile customisation saved');
  }, skip: !subscriptionsEnabled);

  testWidgets('free users can preview changes and Save opens the Plus gate', (
    tester,
  ) async {
    var writes = 0;
    await tester.pumpWidget(
      _app(
        repository: _repository(
          onSave: (value) async {
            writes++;
            return value;
          },
        ),
        tier: SubscriptionTier.free,
        home: const ProfileCustomisationPage(),
      ),
    );
    await tester.pumpAndSettle();
    await _tapChoice(tester, 'Rose');

    final save = find.widgetWithText(ChunkyButton, 'Save');
    await tester.scrollUntilVisible(
      save,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(of: save, matching: find.byType(PlusTierIcon)),
      findsOneWidget,
    );
    await tester.tap(save);
    await tester.pumpAndSettle();

    if (subscriptionsEnabled) {
      final paywall = tester.widget<SubscriptionPage>(
        find.byType(SubscriptionPage),
      );
      expect(paywall.featureTier, SubscriptionTier.plus);
      await tester.binding.handlePopRoute();
    } else {
      expect(find.text('Customisation is coming soon'), findsOneWidget);
      await tester.tap(find.text('OK'));
    }

    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.widgetWithText(ChoiceChip, 'Rose'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Rose'))
          .selected,
      isTrue,
    );
    expect(writes, 0);
  });

  testWidgets('retains the draft and shows exact feedback when save fails', (
    tester,
  ) async {
    final messenger = RecordingMessenger();
    final repository = FakeProfileRepository(
      onFetchMe: () async => Profile(
        did: 'did:plc:alice',
        handle: 'alice.example',
        crafts: [],
      ),
      onUpdateCustomisation: (_) async => throw StateError('save failed'),
    );

    await tester.pumpWidget(
      _app(
        repository: repository,
        messenger: messenger,
        home: const ProfileCustomisationPage(),
      ),
    );
    await tester.pumpAndSettle();

    await _tapChoice(tester, 'Rose');
    await tester.scrollUntilVisible(
      find.widgetWithText(ChunkyButton, 'Save'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.widgetWithText(ChunkyButton, 'Save'));
    await tester.pumpAndSettle();

    expect(
      messenger.calls.last.$2,
      "Couldn't save your profile customisation.",
    );
    expect(find.text('Save'), findsOneWidget);
    final rose = find.widgetWithText(ChoiceChip, 'Rose');
    await tester.scrollUntilVisible(
      rose,
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<ChoiceChip>(rose).selected, isTrue);
  }, skip: !subscriptionsEnabled);

  testWidgets('IR-005 clean, reverted, and saved pages pop without a prompt', (
    tester,
  ) async {
    await _pumpRoutedPage(tester);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Open customisation'), findsOneWidget);
    expect(find.text('Discard customisation changes?'), findsNothing);

    await tester.tap(find.text('Open customisation'));
    await tester.pumpAndSettle();
    await _tapChoice(tester, 'Rose');
    await _tapChoice(tester, 'Cobalt');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Open customisation'), findsOneWidget);
    expect(find.text('Discard customisation changes?'), findsNothing);

    await tester.tap(find.text('Open customisation'));
    await tester.pumpAndSettle();
    await _tapChoice(tester, 'Rose');
    await tester.scrollUntilVisible(
      find.widgetWithText(ChunkyButton, 'Save'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.widgetWithText(ChunkyButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Open customisation'), findsOneWidget);
    expect(find.text('Discard customisation changes?'), findsNothing);
  }, skip: !subscriptionsEnabled);

  testWidgets('IR-005 dirty Back uses the branded discard confirmation', (
    tester,
  ) async {
    await _pumpRoutedPage(tester);
    await _tapChoice(tester, 'Rose');
    await tester.pump();

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard customisation changes?'), findsOneWidget);
    expect(
      find.text("Your customisation changes won't be saved."),
      findsOneWidget,
    );
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Colour'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('Open customisation'), findsOneWidget);
  });

  testWidgets('IR-005 pending Save suppresses duplicate widget activation', (
    tester,
  ) async {
    final save = Completer<ProfileCustomisation>();
    var calls = 0;
    await tester.pumpWidget(
      _app(
        repository: _repository(
          onSave: (value) {
            calls++;
            return save.future;
          },
        ),
        home: const ProfileCustomisationPage(),
      ),
    );
    await tester.pumpAndSettle();
    await _tapChoice(tester, 'Seafoam');
    await tester.scrollUntilVisible(
      find.widgetWithText(ChunkyButton, 'Save'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.widgetWithText(ChunkyButton, 'Save'));
    await tester.tap(find.widgetWithText(ChunkyButton, 'Save'));
    await tester.pump();

    expect(calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    save.complete(const ProfileCustomisation(colour: 'seafoam'));
    await tester.pumpAndSettle();
  }, skip: !subscriptionsEnabled);

  testWidgets('IR-005 initial load error retries into the editor', (
    tester,
  ) async {
    var fetches = 0;
    await tester.pumpWidget(
      _app(
        repository: _repository(
          onFetchMe: () async {
            fetches++;
            if (fetches == 1) throw StateError('load failed');
            return _defaultProfile;
          },
        ),
        home: const ProfileCustomisationPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text("Couldn't load your profile customisation."),
      findsOneWidget,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Colour'), findsOneWidget);
    expect(fetches, 2);
  });

  testWidgets('IR-005 choices expose selection and ordered focus structure', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        repository: _repository(),
        home: const ProfileCustomisationPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .getSemantics(find.widgetWithText(ChoiceChip, 'Cobalt'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    expect(
      tester
          .getSemantics(find.widgetWithText(ChoiceChip, 'Orchid'))
          .flagsCollection
          .isSelected,
      Tristate.isFalse,
    );
    expect(
      tester
          .widgetList<FocusTraversalOrder>(find.byType(FocusTraversalOrder))
          .map((widget) => (widget.order as NumericFocusOrder).order)
          .where((order) => order < 80),
      orderedEquals(<double>[
        ...List.generate(
          profileColourCatalogue.length,
          (index) => 10.0 + index,
        ),
        ...List.generate(
          profileBackgroundCatalogue.length,
          (index) => 30.0 + index,
        ),
      ]),
    );
    await tester.scrollUntilVisible(
      find.text('Save'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    final saveOrder = tester.widget<FocusTraversalOrder>(
      find.ancestor(
        of: find.widgetWithText(ChunkyButton, 'Save'),
        matching: find.byType(FocusTraversalOrder),
      ),
    );
    expect((saveOrder.order as NumericFocusOrder).order, 80);
    semantics.dispose();
  });

  for (final themeName in <String>['light', 'dark']) {
    testWidgets('IR-005 supports large text in the $themeName theme', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _app(
          repository: _repository(),
          theme: themeName == 'light'
              ? AppTheme.lightThemeData
              : AppTheme.darkThemeData,
          textScaler: const TextScaler.linear(2),
          home: const ProfileCustomisationPage(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Save'),
        300,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.text('Save'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
