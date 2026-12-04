import 'package:craftsky_app/subscriptions/models/billing_state.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/services/subscription_diagnostics.dart';

enum ReconciliationIntent { purchase, restore }

enum ReconciliationDecision { pending, completed, failed }

enum ReconciliationOutcome { completed, failed, timedOut, cancelled }

final class ReconciliationEvaluation {
  const new(this.decision, this.state);

  final ReconciliationDecision decision;
  final BillingState state;
}

final class ReconciliationResult {
  const new({
    required this.outcome,
    required this.targetGeneration,
    this.state,
  });

  final ReconciliationOutcome outcome;
  final int? targetGeneration;
  final BillingState? state;
}

final class ReconciliationTracker {
  new({
    required this.baseline,
    required this.intent,
    BillingState? comparisonBaseline,
    this.expectedTier,
  }) : comparisonBaseline = comparisonBaseline ?? baseline;

  final BillingState baseline;
  final BillingState comparisonBaseline;
  final ReconciliationIntent intent;
  final SubscriptionTier? expectedTier;
  int? targetGeneration;

  ReconciliationEvaluation evaluate(BillingState state) {
    targetGeneration ??=
        state.requestedGeneration > baseline.requestedGeneration
        ? state.requestedGeneration
        : null;
    final target = targetGeneration;
    if (target == null || state.reconciledGeneration < target) {
      return ReconciliationEvaluation(ReconciliationDecision.pending, state);
    }
    if (_hasAnomaly(state)) {
      return ReconciliationEvaluation(ReconciliationDecision.failed, state);
    }
    if (intent == ReconciliationIntent.purchase &&
        _hasInvalidNewPurchaseLicense(comparisonBaseline, state)) {
      return ReconciliationEvaluation(ReconciliationDecision.failed, state);
    }
    if (intent == ReconciliationIntent.restore ||
        _hasRecognizedPurchaseChange(comparisonBaseline, state)) {
      return ReconciliationEvaluation(ReconciliationDecision.completed, state);
    }
    return ReconciliationEvaluation(ReconciliationDecision.pending, state);
  }

  bool _hasAnomaly(BillingState state) {
    if (!billingRelationshipsResolved(state)) return true;
    if (expectedTier == null) {
      return state.subscriptions.any(
            (value) => isBillingAnomaly(value.anomaly),
          ) ||
          state.licenses.any((value) => isBillingAnomaly(value.anomaly));
    }
    final subscriptions = {
      for (final value in state.subscriptions) value.id: value,
    };
    return state.licenses
        .where((value) => value.tier == expectedTier)
        .any(
          (license) =>
              isBillingAnomaly(license.anomaly) ||
              isBillingAnomaly(
                subscriptions[license.subscriptionId]?.anomaly ?? '',
              ),
        );
  }

  bool _hasRecognizedPurchaseChange(
    BillingState baseline,
    BillingState current,
  ) {
    if (expectedTier != null &&
        current.subscriptions.any(
          (subscription) =>
              subscription.givesAccess &&
              !subscription.pendingPayment &&
              !isBillingAnomaly(subscription.anomaly) &&
              subscription.pendingTier == expectedTier &&
              subscription.autoRenewalStatus == 'will_change_product',
        )) {
      return true;
    }
    final previousLicenses = {
      for (final value in baseline.licenses) value.id: value,
    };
    final previousSubscriptions = {
      for (final value in baseline.subscriptions) value.id: value,
    };
    final subscriptions = {
      for (final value in current.subscriptions) value.id: value,
    };
    return current.licenses
        .where((value) => expectedTier == null || value.tier == expectedTier)
        .any((license) {
          final subscription = subscriptions[license.subscriptionId];
          if (subscription == null ||
              !subscription.givesAccess ||
              subscription.pendingPayment) {
            return false;
          }
          final previousLicense = previousLicenses[license.id];
          final previous = previousSubscriptions[license.subscriptionId];
          return previousLicense == null ||
              previous == null ||
              !previous.givesAccess ||
              previous.pendingPayment ||
              previousLicense.tier != license.tier ||
              previous.productId != subscription.productId;
        });
  }

  bool _hasInvalidNewPurchaseLicense(
    BillingState baseline,
    BillingState current,
  ) {
    final baselineLicenseIds = baseline.licenses
        .map((value) => value.id)
        .toSet();
    final subscriptions = {
      for (final value in current.subscriptions) value.id: value,
    };
    return current.licenses.any((license) {
      if ((expectedTier != null && license.tier != expectedTier) ||
          baselineLicenseIds.contains(license.id)) {
        return false;
      }
      final subscription = subscriptions[license.subscriptionId]!;
      return !subscription.givesAccess && !subscription.pendingPayment;
    });
  }
}

typedef ReconciliationWait = Future<void> Function(Duration duration);

final class ReconciliationCoordinator {
  new({
    required this.requestReconciliation,
    required this.readBillingState,
    ReconciliationWait? wait,
    bool Function()? isCurrent,
    this.maxAttempts = 30,
    this.diagnostics = const SubscriptionDiagnostics(),
  }) : wait = wait ?? _defaultWait,
       isCurrent = isCurrent ?? _alwaysCurrent {
    if (maxAttempts < 1) throw ArgumentError.value(maxAttempts, 'maxAttempts');
  }

  final Future<void> Function() requestReconciliation;
  final Future<BillingState> Function() readBillingState;
  final ReconciliationWait wait;
  final bool Function() isCurrent;
  final int maxAttempts;
  final SubscriptionDiagnostics diagnostics;

  Future<ReconciliationResult> reconcile({
    required BillingState baseline,
    required ReconciliationIntent intent,
    BillingState? comparisonBaseline,
    SubscriptionTier? expectedTier,
  }) async {
    if (!isCurrent()) return _result(ReconciliationOutcome.cancelled, null);
    try {
      await requestReconciliation();
    } on Object catch (error, stack) {
      diagnostics.report(error, stack, operation: 'reconciliation.request');
      return _result(
        isCurrent()
            ? ReconciliationOutcome.failed
            : ReconciliationOutcome.cancelled,
        null,
      );
    }

    final tracker = ReconciliationTracker(
      baseline: baseline,
      intent: intent,
      comparisonBaseline: comparisonBaseline,
      expectedTier: expectedTier,
    );
    Object? lastFailure;
    StackTrace? lastStack;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (!isCurrent()) {
        return _result(
          ReconciliationOutcome.cancelled,
          tracker.targetGeneration,
        );
      }
      try {
        final evaluation = tracker.evaluate(await readBillingState());
        lastFailure = null;
        lastStack = null;
        if (!isCurrent()) {
          return _result(
            ReconciliationOutcome.cancelled,
            tracker.targetGeneration,
          );
        }
        if (evaluation.decision != ReconciliationDecision.pending) {
          return ReconciliationResult(
            outcome: evaluation.decision == ReconciliationDecision.completed
                ? ReconciliationOutcome.completed
                : ReconciliationOutcome.failed,
            targetGeneration: tracker.targetGeneration,
            state: evaluation.state,
          );
        }
      } on Object catch (error, stack) {
        lastFailure = error;
        lastStack = stack;
        if (!isCurrent()) {
          return _result(
            ReconciliationOutcome.cancelled,
            tracker.targetGeneration,
          );
        }
      }
      if (attempt + 1 < maxAttempts) {
        await wait(const Duration(seconds: 1));
      }
    }
    if (lastFailure != null) {
      diagnostics.report(
        lastFailure,
        lastStack!,
        operation: 'reconciliation.poll',
      );
    }
    return _result(ReconciliationOutcome.timedOut, tracker.targetGeneration);
  }

  ReconciliationResult _result(
    ReconciliationOutcome outcome,
    int? targetGeneration,
  ) => ReconciliationResult(
    outcome: outcome,
    targetGeneration: targetGeneration,
  );

  static Future<void> _defaultWait(Duration duration) =>
      Future.delayed(duration);
  static bool _alwaysCurrent() => true;
}
