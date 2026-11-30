import 'package:craftsky_app/subscriptions/services/revenuecat_service.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service_native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const purchases = MethodChannel('purchases_flutter');
  const ui = MethodChannel('purchases_ui_flutter');
  const ownership = MethodChannel('social.craftsky/store_ownership');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  var current = true;
  var grouped = true;
  var changeDuringLookup = false;
  var target = 'business';
  Map<String, dynamic>? customerOverride;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls.clear();
    current = true;
    grouped = true;
    changeDuringLookup = false;
    target = 'business';
    customerOverride = null;
    messenger
      ..setMockMethodCallHandler(purchases, (call) async {
        calls.add(call);
        if (call.method == 'getOfferings') {
          final offering = _offering(target);
          return {
            'all': {target: offering},
            'current': offering,
          };
        }
        if (call.method == 'getCustomerInfo') {
          return customerOverride ??
              _customer(
                debugDefaultTargetPlatformOverride == TargetPlatform.iOS
                    ? 'APP_STORE'
                    : 'PLAY_STORE',
              );
        }
        if (call.method == 'purchasePackage') {
          throw PlatformException(
            code: PurchasesErrorCode.purchaseCancelledError.index.toString(),
          );
        }
        return null;
      })
      ..setMockMethodCallHandler(ownership, (call) async {
        expect(call.method, 'canChangePlan');
        if (changeDuringLookup) current = false;
        return grouped;
      });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger
      ..setMockMethodCallHandler(purchases, null)
      ..setMockMethodCallHandler(ui, null)
      ..setMockMethodCallHandler(ownership, null);
  });

  Future<DirectPaywallResult> dismissAfterCallbacks(
    List<MethodCall> callbacks,
  ) async {
    messenger.setMockMethodCallHandler(ui, (call) async {
      final arguments = call.arguments as Map<Object?, Object?>;
      final presentationId = arguments['presentationId'];
      for (final callback in callbacks) {
        await messenger.handlePlatformMessage(
          'com.revenuecat.purchasesui/PresentedPaywall/$presentationId',
          const StandardMethodCodec().encodeMethodCall(callback),
          (_) {},
        );
      }
      return 'CANCELLED';
    });
    const service = NativeRevenueCatService();
    return await service.presentPaywall((await service.getOffering(target))!);
  }

  for (final (code, result) in [
    (
      PurchasesErrorCode.productAlreadyPurchasedError,
      DirectPaywallResult.existingStoreSubscription,
    ),
    (
      PurchasesErrorCode.receiptAlreadyInUseError,
      DirectPaywallResult.storeAccountConflict,
    ),
    (
      PurchasesErrorCode.paymentPendingError,
      DirectPaywallResult.paymentPending,
    ),
  ]) {
    test('paywall distinguishes ${code.name} on dismissal', () async {
      expect(
        await dismissAfterCallbacks([
          MethodCall('onPurchaseError', {
            'code': code.index,
            'message': '',
            'underlyingErrorMessage': '',
          }),
        ]),
        result,
      );
    });
  }

  test('paywall preserves completed restore before dismissal', () async {
    expect(
      await dismissAfterCallbacks([
        MethodCall('onRestoreCompleted', _customer('PLAY_STORE')),
      ]),
      DirectPaywallResult.restored,
    );
  });

  test('a pending purchase can follow an empty paywall restore', () async {
    expect(
      await dismissAfterCallbacks([
        MethodCall('onRestoreCompleted', {
          ..._customer('PLAY_STORE'),
          'activeSubscriptions': const <String>[],
          'entitlements': const {
            'all': <String, dynamic>{},
            'active': <String, dynamic>{},
          },
        }),
        MethodCall('onPurchaseError', {
          'code': PurchasesErrorCode.paymentPendingError.index,
          'message': '',
          'underlyingErrorMessage': '',
        }),
      ]),
      DirectPaywallResult.paymentPending,
    );
  });

  test(
    'Android upgrade explicitly replaces existing SKU with prorated charge',
    () async {
      const service = NativeRevenueCatService();
      final offering = await service.getOffering(target);
      expect(
        await service.changePlan(offering!, isCurrent: () => current),
        DirectPaywallResult.cancelled,
      );
      final purchase = calls.singleWhere(
        (call) => call.method == 'purchasePackage',
      );
      expect(
        (purchase.arguments
            as Map<Object?, Object?>)['googleOldProductIdentifier'],
        'old.plan',
      );
      expect(
        (purchase.arguments as Map<Object?, Object?>)['storeReplacementMode'],
        'CHARGE_PRORATED_PRICE',
      );
    },
  );
  test(
    'Android downgrade explicitly defers replacement until renewal',
    () async {
      target = 'plus';
      const service = NativeRevenueCatService();
      final offering = await service.getOffering(target);
      await service.changePlan(offering!, isCurrent: () => current);
      final purchase = calls.singleWhere(
        (call) => call.method == 'purchasePackage',
      );
      expect(
        (purchase.arguments as Map<Object?, Object?>)['storeReplacementMode'],
        'DEFERRED',
      );
    },
  );
  test('iOS separate subscription groups prevent any purchase', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    grouped = false;
    const service = NativeRevenueCatService();
    final offering = await service.getOffering(target);
    await expectLater(
      service.changePlan(offering!, isCurrent: () => current),
      throwsA(isA<NativePlanChangeUnavailableException>()),
    );
    expect(calls.where((call) => call.method == 'purchasePackage'), isEmpty);
  });
  test(
    'paid replacement uses product evidence when grants shadow access',
    () async {
      customerOverride = _promotionalCustomer('PLAY_STORE');
      const service = NativeRevenueCatService();
      final offering = await service.getOffering(target);
      await service.changePlan(offering!, isCurrent: () => current);
      final purchase = calls.singleWhere(
        (call) => call.method == 'purchasePackage',
      );
      expect(
        (purchase.arguments
            as Map<Object?, Object?>)['googleOldProductIdentifier'],
        'old.plan',
      );
      expect(
        (purchase.arguments as Map<Object?, Object?>)['storeReplacementMode'],
        'CHARGE_PRORATED_PRICE',
      );
    },
  );
  test(
    'a retired shared entitlement cannot authorize plan replacement',
    () async {
      final customer = _customer('PLAY_STORE');
      final entitlements = customer['entitlements'] as Map<String, dynamic>;
      final active = entitlements['active'] as Map<String, dynamic>;
      final marker = {
        ...(active['plus'] as Map<String, dynamic>),
        'identifier': 'paid',
      };
      customer['entitlements'] = {
        'all': {'paid': marker},
        'active': {'paid': marker},
      };
      customerOverride = customer;
      const service = NativeRevenueCatService();
      final offering = await service.getOffering(target);

      await expectLater(
        service.changePlan(offering!, isCurrent: () => current),
        throwsA(isA<NativePlanChangeUnavailableException>()),
      );
      expect(calls.where((call) => call.method == 'purchasePackage'), isEmpty);
    },
  );
  test(
    'promo-only and multiple paid plans cannot replace a fallback',
    () async {
      for (final mode in [
        'promo-only',
        'wrong-store',
        'multiple',
        'one-time',
      ]) {
        final customer = _promotionalCustomer(
          mode == 'wrong-store' ? 'STRIPE' : 'PLAY_STORE',
        );
        final subscriptions =
            customer['subscriptionsByProductIdentifier']
                as Map<String, dynamic>;
        if (mode == 'promo-only') subscriptions.remove('old.plan');
        if (mode == 'multiple') {
          subscriptions['other.plan'] = _purchaseInfo(
            'other.plan',
            'PLAY_STORE',
          );
          (customer['activeSubscriptions'] as List<String>).add('other.plan');
        }
        if (mode == 'one-time') {
          (customer['activeSubscriptions'] as List<String>).remove('old.plan');
        }
        customerOverride = customer;
        const service = NativeRevenueCatService();
        final offering = await service.getOffering(target);
        await expectLater(
          service.changePlan(offering!, isCurrent: () => current),
          throwsA(isA<NativePlanChangeUnavailableException>()),
          reason: mode,
        );
      }
      expect(calls.where((call) => call.method == 'purchasePackage'), isEmpty);
    },
  );
  test(
    'account switch while iOS groups load cancels before purchase',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      changeDuringLookup = true;
      const service = NativeRevenueCatService();
      final offering = await service.getOffering(target);
      expect(
        await service.changePlan(offering!, isCurrent: () => current),
        DirectPaywallResult.cancelled,
      );
      expect(calls.where((call) => call.method == 'purchasePackage'), isEmpty);
    },
  );
}

Map<String, dynamic> _promotionalCustomer(String paidStore) {
  final customer = _customer(paidStore);
  final promotional = {
    'identifier': 'plus',
    'isActive': true,
    'willRenew': false,
    'latestPurchaseDate': '2026-11-01T00:00:00Z',
    'originalPurchaseDate': '2026-11-01T00:00:00Z',
    'productIdentifier': 'rc_promo_plus',
    'isSandbox': false,
    'store': 'PROMOTIONAL',
  };
  return {
    ...customer,
    'entitlements': {
      'all': {'plus': promotional},
      'active': {'plus': promotional},
    },
    'activeSubscriptions': ['old.plan', 'rc_promo_plus'],
    'subscriptionsByProductIdentifier': {
      'old.plan': _purchaseInfo('old.plan', paidStore),
      'rc_promo_plus': _purchaseInfo('rc_promo_plus', 'PROMOTIONAL'),
    },
  };
}

Map<String, dynamic> _purchaseInfo(String product, String store) => {
  'productIdentifier': product,
  'purchaseDate': '2026-11-01T00:00:00Z',
  'isSandbox': false,
  'isActive': true,
  'willRenew': store != 'PROMOTIONAL',
  'store': store,
};

Map<String, dynamic> _offering(String tier) => {
  'identifier': tier,
  'serverDescription': tier,
  'metadata': <String, dynamic>{},
  'availablePackages': [
    {
      'identifier': r'$rc_monthly',
      'packageType': 'MONTHLY',
      'presentedOfferingContext': {'offeringIdentifier': tier},
      'product': {
        'identifier': 'new.$tier',
        'description': tier,
        'title': tier,
        'price': 10,
        'priceString': '£10',
        'currencyCode': 'GBP',
        'productCategory': 'SUBSCRIPTION',
      },
    },
  ],
};

Map<String, dynamic> _customer(String store) {
  final entitlement = {
    'identifier': 'plus',
    'isActive': true,
    'willRenew': true,
    'latestPurchaseDate': '2026-11-01T00:00:00Z',
    'originalPurchaseDate': '2026-11-01T00:00:00Z',
    'productIdentifier': 'old.plan',
    'isSandbox': true,
    'store': store,
  };
  return {
    'entitlements': {
      'all': {'plus': entitlement},
      'active': {'plus': entitlement},
    },
    'allPurchaseDates': <String, String>{},
    'activeSubscriptions': ['old.plan'],
    'allPurchasedProductIdentifiers': ['old.plan'],
    'nonSubscriptionTransactions': <dynamic>[],
    'firstSeen': '2026-11-01T00:00:00Z',
    'originalAppUserId': '20000000-0000-4000-8000-000000000001',
    'allExpirationDates': <String, String>{},
    'requestDate': '2026-11-13T00:00:00Z',
  };
}
