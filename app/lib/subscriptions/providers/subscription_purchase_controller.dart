import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:craftsky_app/subscriptions/data/subscription_api_client.dart';
import 'package:craftsky_app/subscriptions/models/billing_state.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/models/subscription_rules.dart';
import 'package:craftsky_app/subscriptions/services/billing_account_guard.dart';
import 'package:craftsky_app/subscriptions/services/paywall_coordinator.dart';
import 'package:craftsky_app/subscriptions/services/reconciliation_coordinator.dart';
import 'package:craftsky_app/subscriptions/services/subscription_diagnostics.dart';

enum SubscriptionPurchaseOutcome {
  completed,
  notEligible,
  cancelled,
  offeringUnavailable,
  providerError,
  storeAccountConflict,
  planChangeUnavailable,
  existingStoreSubscription,
  paymentPending,
  pending,
  anomaly,
  failed,
}

final class SubscriptionPurchaseResult {
  const new({
    required this.outcome,
    this.state,
    this.retry,
  });

  final SubscriptionPurchaseOutcome outcome;
  final BillingState? state;
  final Future<SubscriptionPurchaseResult> Function()? retry;
}

final class SubscriptionPurchaseController {
  const new({
    required this.ownerGuard,
    required this.api,
    required this.presentPaywall,
    required this.wait,
    required this.readAccess,
    this.presentPlanChange,
    this.isCurrent = _alwaysCurrent,
    this.diagnostics = const SubscriptionDiagnostics(),
    this.isForeground = _alwaysCurrent,
    this.onProviderConfirmed,
    this.onRestoreConfirmed,
    this.nativeStore,
    this.allowNativeTierChanges = false,
    this.maxReconciliationAttempts = 30,
    this.clock = DateTime.now,
  });

  final SubscriptionDiagnostics diagnostics;
  final BillingAccountGuard ownerGuard;
  final SubscriptionApi api;
  final Future<PaywallOutcome> Function(
    BillingAccountLease owner,
    SubscriptionTier tier,
  )
  presentPaywall;
  final Future<PaywallOutcome> Function(BillingAccountLease, SubscriptionTier)?
  presentPlanChange;
  final ReconciliationWait wait;
  final Future<SubscriptionAccess> Function(Did did) readAccess;
  final bool Function() isCurrent;
  final bool Function() isForeground;
  final void Function(SubscriptionTier tier, BillingState beforeProvider)?
  onProviderConfirmed;
  final void Function(BillingState beforeProvider)? onRestoreConfirmed;
  final int maxReconciliationAttempts;
  final String? nativeStore;
  final bool allowNativeTierChanges;
  final DateTime Function() clock;

  Future<SubscriptionPurchaseResult> purchase(SubscriptionTier tier) async {
    final owner = ownerGuard.capture();
    late BillingState beforeProvider;
    try {
      beforeProvider = await ownerGuard.dispatchBillingState(
        owner,
        api.getBillingAccount,
      );
    } on BillingAccountGuardException catch (error) {
      if (!error.ownerSessionChanged) rethrow;
      return const SubscriptionPurchaseResult(
        outcome: SubscriptionPurchaseOutcome.cancelled,
      );
    }
    if (!isCurrent()) {
      return const SubscriptionPurchaseResult(
        outcome: SubscriptionPurchaseOutcome.cancelled,
      );
    }
    if (!_hasFreshSnapshot(beforeProvider)) {
      final refreshed = await _reconciliationFor(owner).reconcile(
        baseline: beforeProvider,
        intent: ReconciliationIntent.restore,
      );
      if (!isCurrent() || !ownerGuard.isCurrent(owner)) {
        return const SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.cancelled,
        );
      }
      final state = refreshed.state;
      if (refreshed.outcome == ReconciliationOutcome.failed && state != null) {
        return SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.anomaly,
          state: state,
        );
      }
      if (refreshed.outcome != ReconciliationOutcome.completed ||
          state == null ||
          !_hasFreshSnapshot(state)) {
        return const SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.failed,
        );
      }
      beforeProvider = state;
    }
    if (!purchaseEligibility(
      beforeProvider,
      tier,
      store: nativeStore,
      allowTierChanges: allowNativeTierChanges && presentPlanChange != null,
    ).eligible) {
      return const SubscriptionPurchaseResult(
        outcome: SubscriptionPurchaseOutcome.notEligible,
      );
    }

    final changingPlan = beforeProvider.subscriptions.any(
      (value) => value.givesAccess,
    );
    if (changingPlan && presentPlanChange == null) {
      return const SubscriptionPurchaseResult(
        outcome: SubscriptionPurchaseOutcome.planChangeUnavailable,
      );
    }
    final paywallOutcome = changingPlan
        ? await presentPlanChange!(owner, tier)
        : await presentPaywall(owner, tier);
    if (!isCurrent() &&
        paywallOutcome != PaywallOutcome.reconcile &&
        paywallOutcome != PaywallOutcome.restored) {
      return const SubscriptionPurchaseResult(
        outcome: SubscriptionPurchaseOutcome.cancelled,
      );
    }
    switch (paywallOutcome) {
      case PaywallOutcome.cancelled:
        return const SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.cancelled,
        );
      case PaywallOutcome.offeringUnavailable:
        return const SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.offeringUnavailable,
        );
      case PaywallOutcome.planChangeUnavailable:
        return const SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.planChangeUnavailable,
        );
      case PaywallOutcome.storeAccountConflict:
        return const SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.storeAccountConflict,
        );
      case PaywallOutcome.existingStoreSubscription:
      case PaywallOutcome.paymentPending:
        final paymentPending = paywallOutcome == PaywallOutcome.paymentPending;
        // The store may have newer billing state than AppView. Request a
        // refresh without marking this operation as a confirmed purchase.
        try {
          await ownerGuard.dispatch(owner, api.requestReconciliation);
        } on Object catch (error, stack) {
          diagnostics.report(
            error,
            stack,
            operation: paymentPending
                ? 'purchase.pendingStoreSync'
                : 'purchase.existingStoreSync',
          );
        }
        return SubscriptionPurchaseResult(
          outcome: paymentPending
              ? SubscriptionPurchaseOutcome.paymentPending
              : SubscriptionPurchaseOutcome.existingStoreSubscription,
        );
      case PaywallOutcome.providerError:
        return const SubscriptionPurchaseResult(
          outcome: SubscriptionPurchaseOutcome.providerError,
        );
      case PaywallOutcome.reconcile:
        onProviderConfirmed?.call(tier, beforeProvider);
        if (!isCurrent()) return _pendingRetry(tier, beforeProvider);
      case PaywallOutcome.restored:
        // A paywall can restore a different tier (or no current purchase).
        // Confirmation must follow restore semantics, not the displayed offer.
        onRestoreConfirmed?.call(beforeProvider);
        return await _reconcilePurchase(
          owner,
          tier,
          beforeProvider,
          restoring: true,
        );
    }
    if (!isForeground()) return _pendingRetry(tier, beforeProvider);

    return await _reconcilePurchase(owner, tier, beforeProvider);
  }

  Future<SubscriptionPurchaseResult> _reconcilePurchase(
    BillingAccountLease owner,
    SubscriptionTier tier,
    BillingState beforeProvider, {
    bool restoring = false,
  }) async {
    SubscriptionPurchaseResult pending() => _pendingRetry(
      tier,
      beforeProvider,
      restoring: restoring,
    );
    if (owner.revenueCatAppUserId != beforeProvider.revenueCatAppUserId ||
        !isCurrent() ||
        !ownerGuard.isCurrent(owner)) {
      return pending();
    }
    if (!isForeground()) return pending();
    late final BillingState generationBaseline;
    try {
      generationBaseline = await ownerGuard.dispatchBillingState(
        owner,
        api.getBillingAccount,
      );
    } on BillingAccountGuardException catch (error) {
      if (!error.ownerSessionChanged) rethrow;
      return pending();
    } on Object catch (error, stack) {
      diagnostics.report(error, stack, operation: 'purchase.reconcile');
      return pending();
    }
    if (!isCurrent()) {
      return pending();
    }
    final result = await _reconciliationFor(owner).reconcile(
      baseline: generationBaseline,
      comparisonBaseline: beforeProvider,
      intent: restoring
          ? ReconciliationIntent.restore
          : ReconciliationIntent.purchase,
      expectedTier: restoring ? null : tier,
    );

    if (result.outcome == ReconciliationOutcome.completed) {
      final state = result.state!;
      final assignedLicense = restoring
          ? null
          : _accessibleAssignedLicense(tier, state);
      final assignedDid = assignedLicense?.assignedDid;
      if (assignedDid != null) {
        try {
          final access = await readAccess(assignedDid);
          if (!isCurrent() || !isForeground() || !ownerGuard.isCurrent(owner)) {
            return pending();
          }
          // A separate grant can keep the assignee on Business after a
          // recognized paid Plus purchase. Paid license reconciliation above
          // still requires the requested tier; this checks access capability.
          final higherAccess =
              tier == SubscriptionTier.plus &&
              access.effectiveTier == SubscriptionTier.business;
          if (access.did != assignedDid ||
              !access.givesAccess ||
              (access.effectiveTier != tier && !higherAccess)) {
            return pending();
          }
        } on Object catch (error, stack) {
          diagnostics.report(error, stack, operation: 'purchase.access');
          return pending();
        }
      }
      return SubscriptionPurchaseResult(
        outcome: SubscriptionPurchaseOutcome.completed,
        state: state,
      );
    }

    return switch (result.outcome) {
      ReconciliationOutcome.completed => throw DiagnosticStateError(
        'handled above',
      ),
      ReconciliationOutcome.timedOut => pending(),
      ReconciliationOutcome.cancelled => pending(),
      ReconciliationOutcome.failed =>
        result.state == null
            ? pending()
            : SubscriptionPurchaseResult(
                outcome: SubscriptionPurchaseOutcome.anomaly,
                state: result.state,
              ),
    };
  }

  ReconciliationCoordinator _reconciliationFor(BillingAccountLease owner) =>
      ReconciliationCoordinator(
        diagnostics: diagnostics,
        requestReconciliation: () => ownerGuard.dispatch(
          owner,
          api.requestReconciliation,
        ),
        readBillingState: () => ownerGuard.dispatchBillingState(
          owner,
          api.getBillingAccount,
        ),
        wait: wait,
        isCurrent: () =>
            isCurrent() && isForeground() && ownerGuard.isCurrent(owner),
        maxAttempts: maxReconciliationAttempts,
      );

  // Match the age and clock-skew limits in AppView's web paywall preflight.
  bool _hasFreshSnapshot(BillingState state) {
    final now = clock();
    final reconciledAt = state.reconciledAt;
    return !state.reconciliationStale &&
        state.requestedGeneration <= state.reconciledGeneration &&
        reconciledAt != null &&
        now.difference(reconciledAt) <= const Duration(minutes: 5) &&
        !reconciledAt.isAfter(now.add(const Duration(minutes: 1)));
  }

  Future<SubscriptionPurchaseResult> reconcilePending(
    SubscriptionTier tier,
    BillingState beforeProvider, {
    bool restoring = false,
  }) async {
    if (!isCurrent()) {
      return _pendingRetry(tier, beforeProvider, restoring: restoring);
    }
    late final BillingAccountLease owner;
    try {
      owner = ownerGuard.capture();
    } on BillingAccountGuardException {
      return _pendingRetry(tier, beforeProvider, restoring: restoring);
    }
    return await _reconcilePurchase(
      owner,
      tier,
      beforeProvider,
      restoring: restoring,
    );
  }

  SubscriptionPurchaseResult _pendingRetry(
    SubscriptionTier tier,
    BillingState beforeProvider, {
    bool restoring = false,
  }) => SubscriptionPurchaseResult(
    outcome: SubscriptionPurchaseOutcome.pending,
    retry: () => reconcilePending(tier, beforeProvider, restoring: restoring),
  );

  BillingLicense? _accessibleAssignedLicense(
    SubscriptionTier tier,
    BillingState state,
  ) {
    final subscriptions = {
      for (final value in state.subscriptions) value.id: value,
    };
    return state.licenses
        .where(
          (license) =>
              license.tier == tier &&
              license.assignedDid != null &&
              (subscriptions[license.subscriptionId]?.givesAccess ?? false),
        )
        .firstOrNull;
  }
}

bool _alwaysCurrent() => true;
