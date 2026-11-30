import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/subscriptions/data/subscription_api_client.dart';
import 'package:craftsky_app/subscriptions/models/billing_state.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_purchase_controller.dart';
import 'package:craftsky_app/subscriptions/services/billing_account_guard.dart';
import 'package:craftsky_app/subscriptions/services/paywall_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

String? _customerFor(AccountSessionLease lease) =>
    lease.account.did.value == 'did:plc:alice'
    ? '20000000-0000-4000-8000-000000000001'
    : null;

void main() {
  test(
    'pending store payment requests a refresh without confirming purchase',
    () async {
      final api = _ScriptedApi([_state(7, 7)]);
      var confirmed = false;
      final result = await _controller(
        api,
        presentPaywall: (_, _) async => PaywallOutcome.paymentPending,
        onProviderConfirmed: (_, _) => confirmed = true,
      ).purchase(SubscriptionTier.plus);

      expect(result.outcome, SubscriptionPurchaseOutcome.paymentPending);
      expect(api.reconciliationCalls, 1);
      expect(confirmed, isFalse);
    },
  );

  test(
    'stale native preflight refreshes and blocks a new web purchase',
    () async {
      final api = _ScriptedApi([
        _state(7, 7).copyWith(
          reconciledAt: _now.subtract(const Duration(minutes: 6)),
        ),
        _state(8, 8, licenses: [_pair('new', store: 'stripe')]),
      ]);
      var presentations = 0;
      final result = await _controller(
        api,
        nativeStore: 'app_store',
        presentPaywall: (_, _) async {
          presentations++;
          return PaywallOutcome.reconcile;
        },
      ).purchase(SubscriptionTier.plus);

      expect(result.outcome, SubscriptionPurchaseOutcome.notEligible);
      expect(api.reconciliationCalls, 1);
      expect(presentations, 0);
    },
  );

  test(
    'native preflight refuses snapshots still missing a fresh timestamp',
    () async {
      final api = _ScriptedApi([
        _state(7, 7).copyWith(reconciledAt: null),
        _state(8, 8).copyWith(
          reconciledAt: _now.add(const Duration(minutes: 2)),
        ),
      ]);
      var presentations = 0;
      final result = await _controller(
        api,
        presentPaywall: (_, _) async {
          presentations++;
          return PaywallOutcome.reconcile;
        },
      ).purchase(SubscriptionTier.plus);

      expect(result.outcome, SubscriptionPurchaseOutcome.failed);
      expect(api.reconciliationCalls, 1);
      expect(presentations, 0);
    },
  );

  for (final restoredTier in [SubscriptionTier.free, SubscriptionTier.plus]) {
    test(
      'restoring ${restoredTier.name} from Business paywall confirms restore '
      'without buying Business',
      () async {
        final after = _state(
          2,
          2,
          licenses: restoredTier == SubscriptionTier.free
              ? []
              : [_pair('restored')],
        );
        var purchases = 0;
        var restores = 0;
        final result = await _controller(
          _ScriptedApi([_state(1, 1), _state(1, 1), after]),
          presentPaywall: (_, _) async => PaywallOutcome.restored,
          onProviderConfirmed: (_, _) => purchases++,
          onRestoreConfirmed: (_) => restores++,
        ).purchase(SubscriptionTier.business);

        expect(result.outcome, SubscriptionPurchaseOutcome.completed);
        expect(result.retry, isNull);
        expect(purchases, 0);
        expect(restores, 1);
        expect(result.state, same(after));
      },
    );
  }

  test(
    'restored paywall retries reconciliation without tier or payment',
    () async {
      var current = true;
      var presentations = 0;
      var restores = 0;
      final api = _ScriptedApi([_state(1, 1)]);
      final controller = _controller(
        api,
        isCurrent: () => current,
        presentPaywall: (_, _) async {
          presentations++;
          current = false;
          return PaywallOutcome.restored;
        },
        onRestoreConfirmed: (_) => restores++,
      );
      final pending = await controller.purchase(SubscriptionTier.business);
      expect(pending.outcome, SubscriptionPurchaseOutcome.pending);
      expect(restores, 1);
      current = true;
      api.states.addAll([
        _state(1, 1),
        _state(2, 2, licenses: [_pair('restored')]),
      ]);
      final restored = await pending.retry!();

      expect(restored.outcome, SubscriptionPurchaseOutcome.completed);
      expect(presentations, 1);
      expect(api.reconciliationCalls, 1);
    },
  );
  test(
    'existing store purchase requests sync without confirming a new tier',
    () async {
      final api = _ScriptedApi([_state(1, 1)]);
      var confirmations = 0;
      final result = await _controller(
        api,
        presentPaywall: (_, _) async =>
            PaywallOutcome.existingStoreSubscription,
        onProviderConfirmed: (_, _) => confirmations++,
      ).purchase(SubscriptionTier.business);
      expect(
        result.outcome,
        SubscriptionPurchaseOutcome.existingStoreSubscription,
      );
      expect(api.reconciliationCalls, 1);
      expect(confirmations, 0);
      expect(result.retry, isNull);
    },
  );

  test('same-store upgrade replaces the plan and completes '
      'same-ID access', () async {
    final before = _state(1, 1, licenses: [_pair('old')]);
    final after = _state(
      2,
      2,
      licenses: [_pair('old', tier: SubscriptionTier.business)],
    );
    var changes = 0;
    var purchases = 0;
    final result = await _controller(
      _ScriptedApi([before, before, after]),
      nativeStore: 'app_store',
      allowNativeTierChanges: true,
      presentPlanChange: (_, _) async {
        changes++;
        return PaywallOutcome.reconcile;
      },
      presentPaywall: (_, _) async {
        purchases++;
        return PaywallOutcome.reconcile;
      },
    ).purchase(SubscriptionTier.business);
    expect(result.outcome, SubscriptionPurchaseOutcome.completed);
    expect(changes, 1);
    expect(purchases, 0);
  });
  test(
    'deferred downgrade confirms Plus while keeping Business active',
    () async {
      final before = _state(
        1,
        1,
        licenses: [_pair('old', tier: SubscriptionTier.business)],
      );
      final after = _state(
        2,
        2,
        licenses: [
          _pair(
            'old',
            tier: SubscriptionTier.business,
            pendingTier: SubscriptionTier.plus,
            renewal: 'will_change_product',
          ),
        ],
      );
      final result = await _controller(
        _ScriptedApi([before, before, after]),
        nativeStore: 'play_store',
        allowNativeTierChanges: true,
        presentPlanChange: (_, _) async => PaywallOutcome.reconcile,
      ).purchase(SubscriptionTier.plus);
      // An App Store plan cannot be replaced through Play.
      expect(result.outcome, SubscriptionPurchaseOutcome.notEligible);
      final native = await _controller(
        _ScriptedApi([before, before, after]),
        nativeStore: 'app_store',
        allowNativeTierChanges: true,
        presentPlanChange: (_, _) async => PaywallOutcome.reconcile,
      ).purchase(SubscriptionTier.plus);
      expect(native.outcome, SubscriptionPurchaseOutcome.completed);
      expect(native.state?.licenses.single.tier, SubscriptionTier.business);
      expect(
        native.state?.subscriptions.single.pendingTier,
        SubscriptionTier.plus,
      );
    },
  );

  for (final stores in [
    ('app_store', 'play_store'),
    ('play_store', 'app_store'),
  ]) {
    test(
      'dispatch blocks ${stores.$2} subscription from checkout in ${stores.$1}',
      () async {
        final api = _ScriptedApi([
          _state(1, 1, licenses: [_pair('old', store: stores.$2)]),
        ]);
        var presentations = 0;
        final result = await _controller(
          api,
          nativeStore: stores.$1,
          presentPaywall: (_, _) async {
            presentations++;
            return PaywallOutcome.reconcile;
          },
        ).purchase(SubscriptionTier.business);
        expect(result.outcome, SubscriptionPurchaseOutcome.notEligible);
        expect(presentations, 0);
      },
    );
  }

  test(
    'IT-006 new purchase completes unassigned and requests assignment',
    () async {
      final result = await _runPurchase([
        _state(7, 7),
        _state(7, 7),
        _state(8, 8, licenses: [_pair('new')]),
      ]);

      expect(result.outcome, SubscriptionPurchaseOutcome.completed);
    },
  );

  test('IT-006 inaccessible new license requires support', () async {
    final inaccessible = _pair('new', givesAccess: false);

    final result = await _runPurchase([
      _state(7, 7),
      _state(7, 7),
      _state(8, 8, licenses: [inaccessible]),
    ]);

    expect(result.outcome, SubscriptionPurchaseOutcome.anomaly);
    expect(result.retry, isNull);
  });

  test('IT-006 orphan subscription requires support', () async {
    const orphan = BillingSubscription(
      id: '30000000-0000-4000-8000-000000000009',
      productId: 'craftsky_plus',
      store: 'app_store',
      status: 'active',
      givesAccess: true,
      pendingPayment: false,
      autoRenewalStatus: 'will_renew',
      anomaly: 'none',
    );

    final result = await _runPurchase([
      _state(7, 7),
      _state(7, 7),
      _state(8, 8, extraSubscriptions: [orphan]),
    ]);

    expect(result.outcome, SubscriptionPurchaseOutcome.anomaly);
    expect(result.retry, isNull);
  });

  test('IT-006 same-subscription recovery preserves assignment', () async {
    final dormant = _pair(
      'same',
      givesAccess: false,
      renewal: 'will_not_renew',
      assigned: 'did:plc:bob',
    );
    final recovered = _pair('same', assigned: 'did:plc:bob');

    final result = await _runPurchase([
      _state(7, 7, licenses: [dormant]),
      _state(7, 7, licenses: [dormant]),
      _state(8, 8, licenses: [recovered]),
    ]);

    expect(result.outcome, SubscriptionPurchaseOutcome.completed);
    expect(result.state?.licenses.single.assignedDid, Did.parse('did:plc:bob'));
  });

  test(
    'AT-002 post-lapse new license does not replace dormant assignment',
    () async {
      final old = _pair(
        'old',
        givesAccess: false,
        renewal: 'will_not_renew',
        assigned: 'did:plc:bob',
      );
      final fresh = _pair('new');

      final result = await _runPurchase([
        _state(7, 7, licenses: [old]),
        _state(7, 7, licenses: [old]),
        _state(8, 8, licenses: [old, fresh]),
      ]);

      expect(result.outcome, SubscriptionPurchaseOutcome.completed);
      expect(
        result.state?.licenses.first.assignedDid,
        Did.parse('did:plc:bob'),
      );
      expect(result.state?.licenses.last.assignedDid, isNull);
    },
  );

  test('AT-014 reconciled purchase anomaly requires support', () async {
    final anomaly = _pair('new', anomaly: 'duplicate_tier');

    final result = await _runPurchase([
      _state(7, 7),
      _state(7, 7),
      _state(8, 8, licenses: [anomaly]),
    ]);

    expect(result.outcome.name, 'anomaly');
    expect(result.state, isNotNull);
    expect(result.retry, isNull);
  });

  test('IT-006 ineligible tier never presents checkout', () async {
    final api = _ScriptedApi([
      _state(7, 7, licenses: [_pair('active')]),
    ]);
    var presentations = 0;
    final controller = _controller(
      api,
      presentPaywall: (_, _) async {
        presentations++;
        return PaywallOutcome.reconcile;
      },
    );

    final result = await controller.purchase(SubscriptionTier.plus);

    expect(result.outcome, SubscriptionPurchaseOutcome.notEligible);
    expect(presentations, 0);
  });

  test('REG-004 paywall cancellation performs no AppView mutation', () async {
    final api = _ScriptedApi([_state(7, 7)]);
    final result = await _controller(
      api,
      presentPaywall: (_, _) async => PaywallOutcome.cancelled,
    ).purchase(SubscriptionTier.plus);

    expect(result.outcome, SubscriptionPurchaseOutcome.cancelled);
    expect(api.reconciliationCalls, 0);
    expect(api.states, isEmpty);
  });

  test(
    'AT-006 unavailable offering remains distinct from provider failure',
    () async {
      final api = _ScriptedApi([_state(7, 7)]);
      final result = await _controller(
        api,
        presentPaywall: (_, _) async => PaywallOutcome.offeringUnavailable,
      ).purchase(SubscriptionTier.plus);

      expect(result.outcome, SubscriptionPurchaseOutcome.offeringUnavailable);
    },
  );

  test('IT-010 confirmed purchase is pending after route disposal', () async {
    var current = true;
    final api = _ScriptedApi([_state(7, 7)]);
    final result = await _controller(
      api,
      isCurrent: () => current,
      presentPaywall: (_, _) async {
        current = false;
        return PaywallOutcome.reconcile;
      },
    ).purchase(SubscriptionTier.plus);

    expect(result.outcome, SubscriptionPurchaseOutcome.pending);
    expect(result.retry, isNotNull);
    expect(api.reconciliationCalls, 0);
  });

  test('IT-014 confirmed purchase is pending after owner removal', () async {
    var registry = _ownerRegistry();
    var confirmed = false;
    final api = _ScriptedApi([_state(7, 7)]);
    final result = await _controller(
      api,
      readRegistry: () => registry,
      presentPaywall: (_, _) async {
        registry = registry.remove('did:plc:alice');
        return PaywallOutcome.reconcile;
      },
      onProviderConfirmed: (_, _) => confirmed = true,
    ).purchase(SubscriptionTier.plus);

    expect(result.outcome, SubscriptionPurchaseOutcome.pending);
    expect(result.retry, isNotNull);
    expect(confirmed, isTrue);
    expect(api.reconciliationCalls, 0);
  });

  test('IT-014 AppView UUID mismatch never presents paywall', () async {
    var presentations = 0;
    final controller = _controller(
      _ScriptedApi([
        _state(
          7,
          7,
          revenueCatAppUserId: '20000000-0000-4000-8000-000000000099',
        ),
      ]),
      presentPaywall: (_, _) async {
        presentations++;
        return PaywallOutcome.reconcile;
      },
    );

    await expectLater(
      controller.purchase(SubscriptionTier.plus),
      throwsA(isA<BillingAccountGuardException>()),
    );
    expect(presentations, 0);
  });

  test('IT-006 Plus purchase ignores concurrent Business license', () async {
    final business = _pair('new', tier: SubscriptionTier.business);

    final result = await _runPurchase([
      _state(7, 7),
      _state(7, 7),
      _state(8, 8, licenses: [business]),
    ]);

    expect(result.outcome, SubscriptionPurchaseOutcome.pending);
  });

  test(
    'complimentary access cannot confirm an unobserved paid purchase',
    () async {
      final promoOnly = _state(8, 8).copyWith(
        promotionalGrants: [
          const PromotionalGrant(
            id: '50000000-0000-4000-8000-000000000001',
            tier: SubscriptionTier.plus,
            givesAccess: true,
          ),
        ],
      );
      var presentations = 0;
      final api = _ScriptedApi([
        _state(7, 7),
        _state(7, 7),
        promoOnly,
        promoOnly,
        promoOnly,
      ]);
      final result = await _controller(
        api,
        presentPaywall: (_, _) async {
          presentations++;
          return PaywallOutcome.reconcile;
        },
      ).purchase(SubscriptionTier.plus);

      expect(result.outcome, SubscriptionPurchaseOutcome.pending);
      expect(result.retry, isNotNull);
      expect(presentations, 1);
    },
  );

  test('recognized paid Plus completes when owner has higher access', () async {
    // Effective access is server-authoritative even when grant display metadata
    // has not arrived yet. Exact paid license recognition stays required.
    final dormant = _pair(
      'same',
      givesAccess: false,
      renewal: 'will_not_renew',
      assigned: 'did:plc:alice',
    );
    var presentations = 0;
    final result = await _controller(
      _ScriptedApi([
        _state(7, 7, licenses: [dormant]),
        _state(7, 7, licenses: [dormant]),
        _state(8, 8, licenses: [_pair('same', assigned: 'did:plc:alice')]),
      ]),
      presentPaywall: (_, _) async {
        presentations++;
        return PaywallOutcome.reconcile;
      },
      readAccess: (did) async => SubscriptionAccess(
        did: did,
        effectiveTier: SubscriptionTier.business,
        givesAccess: true,
        assignedTier: SubscriptionTier.business,
      ),
    ).purchase(SubscriptionTier.plus);

    expect(result.outcome, SubscriptionPurchaseOutcome.completed);
    expect(result.retry, isNull);
    expect(presentations, 1);
  });

  test(
    'IT-006 recovered assignment requires matching DID and granted access',
    () async {
      final dormant = _pair(
        'same',
        givesAccess: false,
        renewal: 'will_not_renew',
        assigned: 'did:plc:bob',
      );
      final recovered = _pair('same', assigned: 'did:plc:bob');
      final mismatches = [
        SubscriptionAccess(
          did: Did.parse('did:plc:alice'),
          effectiveTier: SubscriptionTier.plus,
          givesAccess: true,
          assignedTier: SubscriptionTier.plus,
        ),
        SubscriptionAccess(
          did: Did.parse('did:plc:bob'),
          effectiveTier: SubscriptionTier.free,
          givesAccess: false,
          assignedTier: SubscriptionTier.plus,
        ),
      ];

      for (final access in mismatches) {
        final api = _ScriptedApi([
          _state(7, 7, licenses: [dormant]),
          _state(7, 7, licenses: [dormant]),
          _state(8, 8, licenses: [recovered]),
        ]);
        final result = await _controller(
          api,
          readAccess: (_) async => access,
        ).purchase(SubscriptionTier.plus);

        expect(result.outcome, SubscriptionPurchaseOutcome.pending);
      }
    },
  );

  test(
    'AT-007 post-purchase read failure retries reconciliation only',
    () async {
      final api = _ScriptedApi(
        [
          _state(7, 7),
          _state(7, 7),
          _state(8, 8, licenses: [_pair('new')]),
        ],
        failReadNumbers: {2},
      );
      var presentations = 0;
      final result = await _controller(
        api,
        presentPaywall: (_, _) async {
          presentations++;
          return PaywallOutcome.reconcile;
        },
      ).purchase(SubscriptionTier.plus);

      expect(result.outcome, SubscriptionPurchaseOutcome.pending);
      expect(result.retry, isNotNull);
      expect(api.reconciliationCalls, 0);

      final retried = await result.retry!();
      expect(retried.outcome, SubscriptionPurchaseOutcome.completed);
      expect(api.reconciliationCalls, 1);
      expect(presentations, 1);
    },
  );

  test(
    'IT-014 confirmed purchase owner race preserves pending intent',
    () async {
      for (final staleRead in [1, 2]) {
        var registry = _ownerRegistry();
        var presentations = 0;
        final api = _ScriptedApi(
          [_state(7, 7), _state(7, 7)],
          onRead: (read) {
            if (read == staleRead) registry = _beneficiaryActiveRegistry();
          },
        );

        final result = await _controller(
          api,
          readRegistry: () => registry,
          presentPaywall: (_, _) async {
            presentations++;
            return PaywallOutcome.reconcile;
          },
        ).purchase(SubscriptionTier.plus);

        expect(
          result.outcome,
          staleRead == 1
              ? SubscriptionPurchaseOutcome.cancelled
              : SubscriptionPurchaseOutcome.pending,
        );
        expect(presentations, staleRead == 1 ? 0 : 1);
        expect(api.reconciliationCalls, 0);
      }
    },
  );

  test('AT-007 reconciliation POST failure retries without checkout', () async {
    var presentations = 0;
    final api = _ScriptedApi(
      [
        _state(7, 7),
        _state(7, 7),
        _state(7, 7),
        _state(8, 8, licenses: [_pair('new')]),
      ],
      failReconciliationNumbers: {1},
    );
    final result = await _controller(
      api,
      presentPaywall: (_, _) async {
        presentations++;
        return PaywallOutcome.reconcile;
      },
    ).purchase(SubscriptionTier.plus);

    expect(result.outcome, SubscriptionPurchaseOutcome.pending);
    final retried = await result.retry!();
    expect(retried.outcome, SubscriptionPurchaseOutcome.completed);
    expect(api.reconciliationCalls, 2);
    expect(presentations, 1);
  });

  test('AT-007 reconciliation timeout remains pending and retryable', () async {
    var presentations = 0;
    final api = _ScriptedApi([
      _state(7, 7),
      _state(7, 7),
      _state(7, 7),
      _state(7, 7),
      _state(7, 7),
    ]);
    final result = await _controller(
      api,
      presentPaywall: (_, _) async {
        presentations++;
        return PaywallOutcome.reconcile;
      },
    ).purchase(SubscriptionTier.plus);

    expect(result.outcome, SubscriptionPurchaseOutcome.pending);
    api.states.addAll([
      _state(7, 7),
      _state(8, 8, licenses: [_pair('new')]),
    ]);
    final retried = await result.retry!();
    expect(retried.outcome, SubscriptionPurchaseOutcome.completed);
    expect(presentations, 1);
  });

  test(
    'IT-010 resumed foreground does not discard a suspended purchase poll',
    () async {
      var foregroundChecks = 0;
      final result = await _controller(
        _ScriptedApi([
          _state(7, 7),
          _state(7, 7),
          _state(8, 8, licenses: [_pair('new')]),
        ]),
        isForeground: () {
          foregroundChecks++;
          return foregroundChecks != 5;
        },
      ).purchase(SubscriptionTier.plus);

      expect(result.outcome, SubscriptionPurchaseOutcome.pending);
      expect(result.retry, isNotNull);
    },
  );

  test(
    'IT-010 pending purchase reacquires owner after account switching',
    () async {
      var registry = _ownerRegistry().upsertAndActivate(
        token: 'bob-token',
        did: 'did:plc:bob',
        handle: 'bob.test',
      );
      registry = registry.activate(
        registry.leaseFor(AccountKey('did:plc:alice'))!,
      );
      final api = _ScriptedApi(
        [
          _state(7, 7),
          _state(7, 7),
          _state(8, 8, licenses: [_pair('new')]),
        ],
        failReadNumbers: {2},
      );
      var presentations = 0;
      final controller = _controller(
        api,
        readRegistry: () => registry,
        presentPaywall: (_, _) async {
          presentations++;
          return PaywallOutcome.reconcile;
        },
      );

      final pending = await controller.purchase(SubscriptionTier.plus);
      registry = registry.activate(
        registry.leaseFor(AccountKey('did:plc:bob'))!,
      );
      registry = registry.activate(
        registry.leaseFor(AccountKey('did:plc:alice'))!,
      );
      final retried = await pending.retry!();

      expect(retried.outcome, SubscriptionPurchaseOutcome.completed);
      expect(api.reconciliationCalls, 1);
      expect(presentations, 1);
    },
  );
}

Future<SubscriptionPurchaseResult> _runPurchase(List<BillingState> states) {
  final api = _ScriptedApi(states);
  return _controller(api).purchase(SubscriptionTier.plus);
}

SubscriptionPurchaseController _controller(
  _ScriptedApi api, {
  String? nativeStore,
  bool allowNativeTierChanges = false,
  Future<PaywallOutcome> Function(BillingAccountLease, SubscriptionTier)?
  presentPlanChange,
  Future<PaywallOutcome> Function(BillingAccountLease, SubscriptionTier)?
  presentPaywall,
  bool Function()? isCurrent,
  bool Function()? isForeground,
  Future<SubscriptionAccess> Function(Did)? readAccess,
  SessionRegistry Function()? readRegistry,
  void Function(SubscriptionTier, BillingState)? onProviderConfirmed,
  void Function(BillingState)? onRestoreConfirmed,
}) {
  final registry = readRegistry ?? _ownerRegistry;
  return SubscriptionPurchaseController(
    ownerGuard: BillingAccountGuard(registry, _customerFor),
    api: api,
    nativeStore: nativeStore,
    allowNativeTierChanges: allowNativeTierChanges,
    presentPlanChange: presentPlanChange,
    presentPaywall: presentPaywall ?? (_, _) async => PaywallOutcome.reconcile,
    wait: (_) async {},
    isCurrent: isCurrent ?? () => true,
    isForeground: isForeground ?? () => true,
    onProviderConfirmed: onProviderConfirmed,
    onRestoreConfirmed: onRestoreConfirmed,
    readAccess:
        readAccess ??
        (did) async => SubscriptionAccess(
          did: did,
          effectiveTier: SubscriptionTier.plus,
          givesAccess: true,
          assignedTier: SubscriptionTier.plus,
        ),
    maxReconciliationAttempts: 3,
    clock: () => _now,
  );
}

SessionRegistry _ownerRegistry() => SessionRegistry.empty().upsertAndActivate(
  token: 'alice-token',
  did: 'did:plc:alice',
  handle: 'alice.test',
);

SessionRegistry _beneficiaryActiveRegistry() =>
    _ownerRegistry().upsertAndActivate(
      token: 'bob-token',
      did: 'did:plc:bob',
      handle: 'bob.test',
    );

final _now = DateTime.utc(2026, 11, 29, 12);

BillingState _state(
  int requested,
  int reconciled, {
  List<({BillingSubscription subscription, BillingLicense license})> licenses =
      const [],
  List<BillingSubscription> extraSubscriptions = const [],
  String revenueCatAppUserId = '20000000-0000-4000-8000-000000000001',
}) => BillingState(
  billingAccountId: '10000000-0000-4000-8000-000000000001',
  revenueCatAppUserId: revenueCatAppUserId,
  requestedGeneration: requested,
  reconciledGeneration: reconciled,
  reconciledAt: _now,
  reconciliationStale: requested > reconciled,
  subscriptions: [
    ...licenses.map((value) => value.subscription),
    ...extraSubscriptions,
  ],
  licenses: licenses.map((value) => value.license).toList(),
);

({BillingSubscription subscription, BillingLicense license}) _pair(
  String suffix, {
  bool givesAccess = true,
  String? renewal = 'will_renew',
  String? assigned,
  String store = 'app_store',
  SubscriptionTier? pendingTier,
  SubscriptionTier tier = SubscriptionTier.plus,
  String anomaly = 'none',
}) {
  final discriminator = suffix == 'old'
      ? '1'
      : suffix == 'new'
      ? '2'
      : '3';
  final subscriptionId = '30000000-0000-4000-8000-00000000000$discriminator';
  return (
    subscription: BillingSubscription(
      id: subscriptionId,
      productId: 'craftsky_plus_$suffix',
      store: store,
      status: 'active',
      givesAccess: givesAccess,
      pendingPayment: false,
      autoRenewalStatus: renewal,
      pendingTier: pendingTier,
      anomaly: anomaly,
    ),
    license: BillingLicense(
      id: '40000000-0000-4000-8000-00000000000$discriminator',
      subscriptionId: subscriptionId,
      tier: tier,
      assignedDid: assigned == null ? null : Did.parse(assigned),
      assignable: true,
      anomaly: anomaly,
    ),
  );
}

final class _ScriptedApi implements SubscriptionApi {
  new(
    this.states, {
    this.failReadNumbers = const {},
    this.failReconciliationNumbers = const {},
    this.onRead,
  });

  final List<BillingState> states;
  final Set<int> failReadNumbers;
  final Set<int> failReconciliationNumbers;
  final void Function(int read)? onRead;
  int reconciliationCalls = 0;
  int billingReads = 0;

  @override
  Future<BillingState> getBillingAccount() async {
    billingReads++;
    onRead?.call(billingReads);
    if (failReadNumbers.contains(billingReads)) throw StateError('unavailable');
    return states.removeAt(0);
  }

  @override
  Future<void> requestReconciliation() async {
    reconciliationCalls++;
    if (failReconciliationNumbers.contains(reconciliationCalls)) {
      throw StateError('unavailable');
    }
  }

  @override
  Future<BillingState> ensureBillingAccount() => throw UnimplementedError();

  @override
  Future<SubscriptionAccess> getAccess() => throw UnimplementedError();
}
