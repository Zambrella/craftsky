import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// AppView-issued identities for sessions that have loaded billing in this run.
final billingCustomerCacheProvider = Provider<BillingCustomerCache>((ref) {
  final cache = BillingCustomerCache();
  ref.listen(sessionRegistryProvider, (_, next) {
    final registry = next.value;
    if (registry == null) return;
    cache._customers.removeWhere(
      (lease, _) => registry.leaseFor(lease.account) != lease,
    );
  });
  return cache;
});

final class BillingCustomerCache {
  final _customers = <AccountSessionLease, String>{};

  String? customerFor(AccountSessionLease session) => _customers[session];

  void remember(AccountSessionLease session, String appUserId) {
    _customers[session] = appUserId;
  }
}
