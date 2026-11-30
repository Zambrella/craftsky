import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/subscriptions/models/billing_state.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/pages/subscription_page.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../test_support/session_registry_storage.dart';

void main() {
  testWidgets('pending Stripe payment offers only current-tier Manage', (
    tester,
  ) async {
    var managed = 0;
    await _pump(
      tester,
      _model(
        store: 'stripe',
        paidTier: SubscriptionTier.business,
        pendingPayment: true,
        paidAccess: false,
        onManage: () => managed++,
      ),
    );

    expect(find.text('Active'), findsNothing);
    expect(find.text('Downgrade'), findsNothing);
    await tester.ensureVisible(find.text('Manage'));
    await tester.tap(find.text('Manage'));
    expect(managed, 1);
  });
  for (final status in ['trialing', 'in_grace_period', 'in_billing_retry']) {
    testWidgets('$status keeps the paid tier Active and manageable', (
      tester,
    ) async {
      var managed = 0;
      await _pump(
        tester,
        _model(
          store: 'app_store',
          subscriptionStatus: status,
          onManage: () => managed++,
        ),
      );

      expect(
        find.byKey(const ValueKey('subscription-status-plus')),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Manage'));
      await tester.tap(find.text('Manage'));

      expect(managed, 1);
    });
  }
  for (final status in [
    'will_renew',
    'will_change_product',
    'will_not_renew',
    null,
  ]) {
    testWidgets('summary labels confirmed renewal correctly for $status', (
      tester,
    ) async {
      await _pump(
        tester,
        _model(
          store: 'app_store',
          renewalStatus: status,
          currentPeriodEndsAt: DateTime(2026, 12, 15, 15, 14),
          accessEndsAt: DateTime(2027, 1, 15, 15, 14),
        ),
      );
      final renewing =
          status == 'will_renew' || status == 'will_change_product';
      expect(
        find.textContaining(
          renewing ? 'Renews on Dec 15, 2026' : 'Access until Jan 15, 2027',
        ),
        findsOneWidget,
      );
      final card = tester.widget<CraftskyCard>(
        find.byKey(const ValueKey('subscription-access-card')),
      );
      expect(card.clipBehavior, Clip.none);
    });
  }

  testWidgets('Standard access hides the expired subscription end date', (
    tester,
  ) async {
    final expiredAt = DateTime(2026, 11, 15, 15, 14);
    await _pump(
      tester,
      _model(
        store: 'app_store',
        subscriptionStatus: 'expired',
        paidAccess: false,
        currentPeriodEndsAt: expiredAt,
        accessEndsAt: expiredAt,
      ),
    );

    expect(find.text('Current access: Standard'), findsOneWidget);
    expect(find.textContaining('Access until'), findsNothing);
    expect(find.textContaining('Renews on'), findsNothing);
    expect(
      find.textContaining('Manage or change your subscription'),
      findsNothing,
    );
  });

  for (final (store, message) in [
    (
      'app_store',
      'Manage or change your subscription in the App Store using the Apple '
          'Account you subscribed with.',
    ),
    (
      'play_store',
      'Manage or change your subscription in Google Play using the Google '
          'Account you subscribed with.',
    ),
    (
      'test_store',
      'This RevenueCat Test Store subscription expires automatically after '
          'its test renewals.',
    ),
  ]) {
    testWidgets('shows management guidance for $store', (tester) async {
      await _pump(tester, _model(store: store));

      expect(find.text(message), findsOneWidget);
      expect(find.text('Manage'), findsOneWidget);
      expect(find.text('Upgrade'), findsOneWidget);
    });
  }

  for (final tier in [SubscriptionTier.plus, SubscriptionTier.business]) {
    testWidgets(
      'subscribed ${tier.name} retains full cards and provider actions',
      (tester) async {
        var managed = 0;
        final purchases = <SubscriptionTier>[];
        await _pump(
          tester,
          _model(
            store: 'app_store',
            paidTier: tier,
            accessEndsAt: DateTime(2026, 12, 15, 15, 14),
            onManage: () => managed++,
            onPurchase: purchases.add,
          ),
        );
        expect(
          find.textContaining('Renews on Dec 15, 2026'),
          findsOneWidget,
        );
        expect(find.textContaining('Schedule posts,'), findsOneWidget);
        expect(find.textContaining('Everything in Plus,'), findsOneWidget);
        expect(find.text('£2.49 / month'), findsOneWidget);
        expect(find.text('£8.99 / month'), findsOneWidget);
        for (final label in [
          'Manage',
          if (tier == SubscriptionTier.plus) 'Upgrade' else 'Downgrade',
        ]) {
          await tester.ensureVisible(find.text(label));
          await tester.pumpAndSettle();
          await tester.tap(find.text(label));
        }
        expect(managed, 2);
        expect(purchases, isEmpty);
      },
    );
  }

  testWidgets(
    'pull refresh is unavailable while billing actions block refresh',
    (tester) async {
      var calls = 0;
      await _pump(
        tester,
        _model(refreshEnabled: false, onRefresh: () => calls++),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pull refresh waits for subscription refresh and allows another pull',
    (tester) async {
      var calls = 0;
      final completed = Completer<void>();
      await _pump(
        tester,
        _model(
          onRefresh: () {
            calls++;
            return completed.future;
          },
        ),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await tester.pump(const Duration(milliseconds: 700));
      expect(calls, 1);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await tester.pump(const Duration(milliseconds: 700));
      expect(calls, 1);
      completed.complete();
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pending checkout cards explain the block and offer safe cancellation',
    (tester) async {
      var canceled = 0;
      await _pump(
        tester,
        _model(pendingCheckout: true, onCancelCheckout: () => canceled++),
      );
      expect(
        find.textContaining('A purchase is still pending'),
        findsOneWidget,
      );
      final card = find.byKey(const ValueKey('subscription-tier-plus'));
      await tester.ensureVisible(card);
      await tester.tapAt(tester.getTopLeft(card) + const Offset(24, 24));
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.text('Cancel pending purchase'),
        ),
      );
      await tester.pumpAndSettle();
      expect(canceled, 1);
    },
  );

  testWidgets(
    'entire tier cards activate once and expose one accessible action',
    (tester) async {
      final selected = <SubscriptionTier>[];
      await _pump(tester, _model(onPurchase: selected.add));
      final semantics = tester.ensureSemantics();

      for (final tier in [SubscriptionTier.plus, SubscriptionTier.business]) {
        final card = find.byKey(ValueKey('subscription-tier-${tier.name}'));
        await tester.ensureVisible(card);
        await tester.tapAt(tester.getTopLeft(card) + const Offset(24, 24));
        expect(selected.last, tier);
        final label = tier == SubscriptionTier.plus ? 'Plus' : 'Business';
        final node = tester.getSemantics(
          find.bySemanticsLabel(RegExp('^$label:')),
        );
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      }
      expect(selected, [SubscriptionTier.plus, SubscriptionTier.business]);
      semantics.dispose();
    },
  );

  testWidgets('disabled tier cards do not dispatch from their body', (
    tester,
  ) async {
    final selected = <SubscriptionTier>[];
    await _pump(
      tester,
      _model(onPurchase: selected.add, actionsEnabled: false),
    );
    for (final tier in [SubscriptionTier.plus, SubscriptionTier.business]) {
      final card = find.byKey(ValueKey('subscription-tier-${tier.name}'));
      await tester.ensureVisible(card);
      expect(tester.widget<InkWell>(card).onTap, isNull);
      await tester.tapAt(tester.getTopLeft(card) + const Offset(24, 24));
    }
    expect(selected, isEmpty);
  });

  testWidgets(
    'complimentary Plus shows its expiry and both paid subscribe choices',
    (tester) async {
      var selected = SubscriptionTier.free;
      await _pump(
        tester,
        _model(promo: true, onPurchase: (tier) => selected = tier),
      );
      expect(find.text('Current access: Plus'), findsOneWidget);
      expect(find.text('Complimentary access'), findsOneWidget);
      expect(find.textContaining('Plus until'), findsOneWidget);
      expect(find.textContaining('paid billing immediately'), findsOneWidget);
      expect(find.text('Manage'), findsNothing);
      expect(find.text('Subscribe to Plus'), findsOneWidget);
      await tester.ensureVisible(find.text('Subscribe to Business'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subscribe to Business'));
      expect(selected, SubscriptionTier.business);
      await tester.ensureVisible(find.text('Subscribe to Plus'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subscribe to Plus'));
      expect(selected, SubscriptionTier.plus);
    },
  );

  testWidgets(
    'paid plus complimentary access keeps management without purchase timing',
    (tester) async {
      await _pump(tester, _model(store: 'app_store', promo: true));
      expect(find.text('Complimentary access'), findsOneWidget);
      expect(find.text('Manage'), findsOneWidget);
      expect(find.textContaining('paid billing immediately'), findsNothing);
      expect(find.text('Subscribe to Plus'), findsNothing);
    },
  );
  testWidgets('complimentary lifetime access has a clear no-expiry label', (
    tester,
  ) async {
    await _pump(tester, _model(promo: true, lifetimePromo: true));
    expect(find.text('Plus with no expiry date'), findsOneWidget);
    expect(find.textContaining('Plus until'), findsNothing);
    expect(find.text('Subscribe to Plus'), findsOneWidget);
  });
  testWidgets(
    'free account chooses a tier without a payer or assignment step',
    (tester) async {
      var selected = SubscriptionTier.free;
      await _pump(tester, _model(onPurchase: (tier) => selected = tier));
      expect(
        find.textContaining('Business includes everything in Plus'),
        findsNothing,
      );
      expect(find.textContaining('billing owner'), findsNothing);
      expect(find.textContaining('Assign'), findsNothing);
      expect(find.textContaining('web'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('subscription-view-details-business')),
      );
      expect(selected, SubscriptionTier.business);
    },
  );
  testWidgets(
    'native subscriber manages existing plan while replacements are gated',
    (tester) async {
      var selected = SubscriptionTier.free;
      await _pump(
        tester,
        _model(store: 'app_store', onPurchase: (tier) => selected = tier),
      );
      expect(find.text('Manage'), findsOneWidget);
      expect(find.text('Restore purchases'), findsOneWidget);
      expect(find.textContaining('Assigned to'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('subscription-view-details-business')),
      );
      expect(selected, SubscriptionTier.free);
    },
  );
  testWidgets(
    'Stripe access offers management and upgrade without native checkout',
    (tester) async {
      await _pump(tester, _model(store: 'stripe'));
      expect(find.text('Current access: Plus'), findsOneWidget);
      expect(find.text('View details'), findsNothing);
      expect(find.text('Manage'), findsOneWidget);
      expect(find.text('Upgrade'), findsOneWidget);
      expect(find.textContaining('web'), findsNothing);
      expect(
        find.text(
          'Manage or change your subscription through the Stripe '
          'billing portal.',
        ),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'store conflict explains ownership without guessing a handle',
    (tester) async {
      await _pump(
        tester,
        _model(notice: SubscriptionOperationNotice.storeAccountConflict),
      );
      expect(
        find.textContaining('linked to another CraftSky account'),
        findsOneWidget,
      );
      expect(find.textContaining('@'), findsNothing);
      expect(find.textContaining('website'), findsNothing);
    },
  );
}

SubscriptionPageModel _model({
  String? store,
  SubscriptionTier paidTier = SubscriptionTier.plus,
  DateTime? accessEndsAt,
  DateTime? currentPeriodEndsAt,
  String? renewalStatus = 'will_renew',
  String subscriptionStatus = 'active',
  bool pendingPayment = false,
  bool paidAccess = true,
  VoidCallback? onManage,
  bool promo = false,
  bool lifetimePromo = false,
  bool actionsEnabled = true,
  bool refreshEnabled = true,
  bool pendingCheckout = false,
  VoidCallback? onCancelCheckout,
  FutureOr<void> Function()? onRefresh,
  ValueChanged<SubscriptionTier>? onPurchase,
  SubscriptionOperationNotice? notice,
}) => SubscriptionPageModel(
  access: SubscriptionAccess(
    did: Did.parse('did:plc:alice'),
    effectiveTier: (store == null || !paidAccess) && !promo
        ? SubscriptionTier.free
        : paidTier,
    accessEndsAt: accessEndsAt,
    givesAccess: (store != null && paidAccess) || promo,
  ),
  billingAvailability: BillingAvailability.available,
  tierPrices: const {
    SubscriptionTier.plus: '£2.49',
    SubscriptionTier.business: '£8.99',
  },
  nativeStore: 'app_store',
  billingState: BillingState(
    billingAccountId: '10000000-0000-4000-8000-000000000001',
    revenueCatAppUserId: '20000000-0000-4000-8000-000000000001',
    requestedGeneration: 1,
    reconciledGeneration: 1,
    reconciliationStale: false,
    webCheckoutPending: pendingCheckout,
    subscriptions: store == null
        ? []
        : [
            BillingSubscription(
              id: '30000000-0000-4000-8000-000000000001',
              productId: 'plus',
              store: store,
              status: subscriptionStatus,
              givesAccess: paidAccess,
              pendingPayment: pendingPayment,
              anomaly: 'none',
              autoRenewalStatus: renewalStatus,
              currentPeriodEndsAt: currentPeriodEndsAt,
            ),
          ],
    licenses: store == null
        ? []
        : [
            BillingLicense(
              id: '40000000-0000-4000-8000-000000000001',
              subscriptionId: '30000000-0000-4000-8000-000000000001',
              tier: paidTier,
              assignedDid: Did.parse('did:plc:alice'),
              assignable: false,
              anomaly: 'none',
            ),
          ],
    promotionalGrants: promo
        ? [
            PromotionalGrant(
              id: '50000000-0000-4000-8000-000000000001',
              tier: SubscriptionTier.plus,
              givesAccess: true,
              expiresAt: lifetimePromo ? null : DateTime.utc(2027, 5, 13),
            ),
          ]
        : const [],
  ),
  operationNotice: notice,
  onPurchase: actionsEnabled ? onPurchase ?? (_) {} : null,
  onRestore: () {},
  onManage: onManage ?? () {},
  onRefresh: refreshEnabled ? onRefresh ?? () {} : null,
  onCancelCheckout: onCancelCheckout,
);

Future<void> _pump(WidgetTester tester, SubscriptionPageModel model) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // This override belongs to the test harness root scope.
        // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
        secureSessionRegistryStorageProvider.overrideWithValue(
          InMemorySessionRegistryStorage(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SubscriptionPageView(model: model),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
