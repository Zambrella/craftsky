import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/subscriptions/models/billing_state.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_pending_operation_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('paywall restoration retains restore intent after route disposal', () {
    final container = ProviderContainer.test();
    final controller = container.read(
      subscriptionPendingOperationProvider.notifier,
    );
    final did = Did.parse('did:plc:alice');
    controller.beginPurchase(did, SubscriptionTier.business);
    final operation = container.read(
      subscriptionPendingOperationProvider,
    )[did]!;

    controller
      ..recordPaywallRestore(operation.operationId, _state)
      ..clearUnconfirmed(operation.operationId);

    final pending = container.read(subscriptionPendingOperationProvider)[did]!;
    expect(pending.kind, PendingSubscriptionOperationKind.restore);
    expect(pending.tier, isNull);
    expect(pending.beforeProvider, same(_state));
    expect(pending.operationId, same(operation.operationId));
    expect(pending.canReconcile, isTrue);
    container.dispose();
  });
  test('late callbacks cannot mutate or clear a replacement operation', () {
    final container = ProviderContainer.test();
    addTearDown(container.dispose);
    final controller = container.read(
      subscriptionPendingOperationProvider.notifier,
    );
    final did = Did.parse('did:plc:alice');
    expect(controller.beginPurchase(did, SubscriptionTier.plus), isTrue);
    final original = container.read(subscriptionPendingOperationProvider)[did]!;
    controller
      ..recordPurchase(
        original.operationId,
        SubscriptionTier.plus,
        _state,
      )
      ..clearUnconfirmed(original.operationId);
    expect(
      container.read(subscriptionPendingOperationProvider)[did]?.canReconcile,
      isTrue,
    );
    // A different route finishes reconciliation and begins another purchase.
    controller.clear(original.operationId);
    expect(controller.beginPurchase(did, SubscriptionTier.plus), isTrue);
    final replacement = container.read(
      subscriptionPendingOperationProvider,
    )[did]!;
    controller
      ..recordPurchase(original.operationId, SubscriptionTier.plus, _state)
      ..recordPaywallRestore(original.operationId, _state)
      ..clearUnconfirmed(original.operationId)
      ..clear(original.operationId);
    expect(
      container.read(subscriptionPendingOperationProvider)[did],
      same(replacement),
    );
    expect(replacement.canReconcile, isFalse);
    controller.clearUnconfirmed(replacement.operationId);
    expect(container.read(subscriptionPendingOperationProvider), isEmpty);
  });

  test('only native work blocks other accounts independently', () {
    final container = ProviderContainer.test();
    addTearDown(container.dispose);
    final controller = container.read(
      subscriptionPendingOperationProvider.notifier,
    );
    final alice = Did.parse('did:plc:alice');
    final bob = Did.parse('did:plc:bob');

    expect(controller.beginPurchase(alice, SubscriptionTier.plus), isTrue);
    expect(controller.beginRestore(bob), isFalse);
    final purchase = container.read(
      subscriptionPendingOperationProvider,
    )[alice]!;
    controller.recordPurchase(
      purchase.operationId,
      SubscriptionTier.plus,
      _state,
    );
    expect(controller.beginRestore(alice), isFalse);
    expect(controller.beginRestore(bob), isTrue);

    final operations = container.read(subscriptionPendingOperationProvider);
    expect(operations[alice]?.canReconcile, isTrue);
    expect(operations[bob]?.canReconcile, isFalse);
    controller.clear(operations[bob]!.operationId);
    expect(container.read(subscriptionPendingOperationProvider).keys, [alice]);
  });
}

const _state = BillingState(
  billingAccountId: '10000000-0000-4000-8000-000000000001',
  revenueCatAppUserId: '20000000-0000-4000-8000-000000000001',
  requestedGeneration: 1,
  reconciledGeneration: 1,
  reconciliationStale: false,
  subscriptions: [],
  licenses: [],
);
