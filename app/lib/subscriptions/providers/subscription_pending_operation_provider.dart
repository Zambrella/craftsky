import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/subscriptions/models/billing_state.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum PendingSubscriptionOperationKind {
  purchase,
  restore,
  customerCenter,
}

enum PendingSubscriptionOperationPhase { nativeInFlight, reconciliationPending }

final class PendingSubscriptionOperation {
  const new _({
    required this.kind,
    required this.phase,
    required this.ownerDid,
    required this.operationId,
    this.beforeProvider,
    this.tier,
  });

  const new purchaseInFlight(
    Did ownerDid,
    SubscriptionTier tier,
    Object operationId,
  ) : this._(
        kind: PendingSubscriptionOperationKind.purchase,
        phase: PendingSubscriptionOperationPhase.nativeInFlight,
        ownerDid: ownerDid,
        operationId: operationId,
        tier: tier,
      );

  const new purchasePending(
    Did ownerDid,
    SubscriptionTier tier,
    BillingState beforeProvider,
    Object operationId,
  ) : this._(
        kind: PendingSubscriptionOperationKind.purchase,
        phase: PendingSubscriptionOperationPhase.reconciliationPending,
        ownerDid: ownerDid,
        operationId: operationId,
        tier: tier,
        beforeProvider: beforeProvider,
      );

  const new restoreInFlight(Did ownerDid, Object operationId)
    : this._(
        kind: PendingSubscriptionOperationKind.restore,
        phase: PendingSubscriptionOperationPhase.nativeInFlight,
        ownerDid: ownerDid,
        operationId: operationId,
      );

  const new restorePending(
    Did ownerDid,
    BillingState beforeProvider,
    Object operationId,
  ) : this._(
        kind: PendingSubscriptionOperationKind.restore,
        phase: PendingSubscriptionOperationPhase.reconciliationPending,
        ownerDid: ownerDid,
        operationId: operationId,
        beforeProvider: beforeProvider,
      );

  const new customerCenterInFlight(Did ownerDid, Object operationId)
    : this._(
        kind: PendingSubscriptionOperationKind.customerCenter,
        phase: PendingSubscriptionOperationPhase.nativeInFlight,
        ownerDid: ownerDid,
        operationId: operationId,
      );

  const new customerCenterPending(Did ownerDid, Object operationId)
    : this._(
        kind: PendingSubscriptionOperationKind.customerCenter,
        phase: PendingSubscriptionOperationPhase.reconciliationPending,
        ownerDid: ownerDid,
        operationId: operationId,
      );

  final PendingSubscriptionOperationKind kind;
  final PendingSubscriptionOperationPhase phase;
  final Did ownerDid;
  final Object operationId;
  final SubscriptionTier? tier;
  final BillingState? beforeProvider;

  bool get canReconcile =>
      phase == PendingSubscriptionOperationPhase.reconciliationPending;
}

final subscriptionPendingOperationProvider =
    NotifierProvider<
      SubscriptionPendingOperationController,
      Map<Did, PendingSubscriptionOperation>
    >(SubscriptionPendingOperationController.new);

final class SubscriptionPendingOperationController
    extends Notifier<Map<Did, PendingSubscriptionOperation>> {
  @override
  Map<Did, PendingSubscriptionOperation> build() => const {};

  bool beginPurchase(Did ownerDid, SubscriptionTier tier) => _begin(
    PendingSubscriptionOperation.purchaseInFlight(ownerDid, tier, Object()),
  );

  bool beginRestore(Did ownerDid) => _begin(
    PendingSubscriptionOperation.restoreInFlight(ownerDid, Object()),
  );

  bool beginCustomerCenter(Did ownerDid) => _begin(
    PendingSubscriptionOperation.customerCenterInFlight(ownerDid, Object()),
  );

  bool _begin(PendingSubscriptionOperation operation) {
    // Reconciliation is account-specific. A native purchase or restore
    // still holds the shared SDK until its native work finishes.
    if (state.containsKey(operation.ownerDid) ||
        state.values.any((current) => !current.canReconcile)) {
      return false;
    }
    _record(operation);
    return true;
  }

  void _record(PendingSubscriptionOperation operation) {
    state = Map.unmodifiable({...state, operation.ownerDid: operation});
  }

  PendingSubscriptionOperation? _find(Object operationId) => state.values
      .where((operation) => identical(operation.operationId, operationId))
      .firstOrNull;

  void recordPurchase(
    Object operationId,
    SubscriptionTier tier,
    BillingState beforeProvider,
  ) {
    final current = _find(operationId);
    if (current == null ||
        current.kind != PendingSubscriptionOperationKind.purchase ||
        current.phase != PendingSubscriptionOperationPhase.nativeInFlight ||
        current.tier != tier) {
      return;
    }
    _record(
      PendingSubscriptionOperation.purchasePending(
        current.ownerDid,
        tier,
        beforeProvider,
        operationId,
      ),
    );
  }

  void recordRestore(Object operationId, BillingState beforeProvider) {
    final current = _find(operationId);
    if (current == null ||
        current.kind != PendingSubscriptionOperationKind.restore ||
        current.phase != PendingSubscriptionOperationPhase.nativeInFlight) {
      return;
    }
    _record(
      PendingSubscriptionOperation.restorePending(
        current.ownerDid,
        beforeProvider,
        operationId,
      ),
    );
  }

  void recordPaywallRestore(Object operationId, BillingState beforeProvider) {
    final current = _find(operationId);
    if (current == null ||
        current.kind != PendingSubscriptionOperationKind.purchase ||
        current.phase != PendingSubscriptionOperationPhase.nativeInFlight) {
      return;
    }
    _record(
      PendingSubscriptionOperation.restorePending(
        current.ownerDid,
        beforeProvider,
        operationId,
      ),
    );
  }

  void recordCustomerCenterMutation(Object operationId) {
    final current = _find(operationId);
    if (current == null ||
        current.kind != PendingSubscriptionOperationKind.customerCenter ||
        current.phase != PendingSubscriptionOperationPhase.nativeInFlight) {
      return;
    }
    _record(
      PendingSubscriptionOperation.customerCenterPending(
        current.ownerDid,
        operationId,
      ),
    );
  }

  void clear(Object operationId) {
    final current = _find(operationId);
    if (current == null) return;
    state = Map.unmodifiable({...state}..remove(current.ownerDid));
  }

  void clearUnconfirmed(Object operationId) {
    if (_find(operationId)?.phase ==
        PendingSubscriptionOperationPhase.nativeInFlight) {
      clear(operationId);
    }
  }
}
