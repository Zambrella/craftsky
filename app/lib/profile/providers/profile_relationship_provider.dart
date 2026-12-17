import 'dart:async';
import 'dart:developer' as developer;

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/chat/providers/chat_providers.dart';
import 'package:craftsky_app/feed/providers/timeline_provider.dart';
import 'package:craftsky_app/notifications/providers/notification_new_count_provider.dart';
import 'package:craftsky_app/notifications/providers/notifications_provider.dart';
import 'package:craftsky_app/profile/data/profile_repository.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/profile/providers/profile_repository_provider.dart';
import 'package:craftsky_app/profile/providers/recent_members_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/search/providers/blank_search_provider.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/observability/consumed_failure.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_relationship_provider.g.dart';

typedef RelationshipReconciliationScheduler = void Function() Function(
  Duration delay,
  void Function() callback,
);

const relationshipReconciliationDelay = Duration(seconds: 2);

final relationshipReconciliationSchedulerProvider =
    Provider<RelationshipReconciliationScheduler>(
      (ref) => (delay, callback) {
        final timer = Timer(delay, callback);
        return timer.cancel;
      },
    );

final relationshipReconciliationDiagnosticProvider = Provider<void Function()>(
  (ref) =>
      () => developer.log(
        'confirmed relationship overlay awaiting index reconciliation',
        name: 'craftsky.relationships',
      ),
);

/// Account-owned relationship overlay for one target.
///
/// Successful mutations remain authoritative over stale AppView reads until
/// Tap exposes the same policy state. A different account gets a different
/// provider instance and therefore cannot see or complete this overlay.
@Riverpod(keepAlive: true)
class ProfileRelationshipController extends _$ProfileRelationshipController {
  void Function()? _cancelReconciliation;

  @override
  ProfileRelationship build(AccountKey account, Did did) {
    ref.onDispose(() => _cancelReconciliation?.call());
    return const ProfileRelationship();
  }

  void seed(ProfileRelationship server) {
    if (state.pendingAction != null) return;
    if (!state.confirmedOverlay) {
      state = server;
      return;
    }
    if (state.samePolicy(server)) {
      _cancelReconciliation?.call();
      _cancelReconciliation = null;
      state = server;
    }
  }

  /// Reconcile a relationship changed by another surface (such as settings).
  void confirmExternalMutation(ProfileRelationship result) {
    _cancelReconciliation?.call();
    _cancelReconciliation = null;
    state = result.copyWith(
      pendingAction: null,
      lastError: null,
      confirmedOverlay: true,
      initialized: true,
    );
    _invalidateAffectedSurfaces(refreshRecentMembers: true);
    _scheduleReconciliation(_captureLease());
  }

  Future<void> mutate(
    ProfileRelationshipAction action, {
    ProfileRelationship? baseline,
  }) async {
    if (action == ProfileRelationshipAction.block ||
        action == ProfileRelationshipAction.unblock) {
      throw ArgumentError.value(action, 'action', 'use ToggleBlockProfile');
    }
    if (state.pendingAction != null) return;
    if (baseline != null) seed(baseline);
    final previous = state;
    final lease = _captureLease();
    final reporter = ref.read(errorReporterProvider);
    state = _optimistic(previous, action).copyWith(
      pendingAction: action,
      lastError: null,
      initialized: true,
    );
    _suppressLoadedSurfaces(action);

    final repositoryProvider = accountRelationshipRepositoryProvider(account);
    final repositorySubscription = ref.listen(repositoryProvider, (_, _) {});
    var dispatched = false;
    try {
      final repository = await ref.read(repositoryProvider.future);
      if (!_isCurrent(lease)) return;
      dispatched = true;
      final result = await _apply(repository, action);
      if (!_isCurrent(lease)) return;
      state = result.copyWith(
        pendingAction: null,
        lastError: null,
        confirmedOverlay: true,
        initialized: true,
      );
      _invalidateAffectedSurfaces(refreshRecentMembers: true);
      _scheduleReconciliation(lease);
    } on Object catch (error, stack) {
      if (!_isCurrent(lease)) return;
      if (dispatched) {
        reportConsumedFailure(
          error,
          stack,
          reporter: reporter,
          feature: 'Relationships',
          operation: 'relationship.${action.name}',
          accountDid: account.did.value,
        );
      }
      state = previous.copyWith(pendingAction: null, lastError: error);
      _invalidateAffectedSurfaces();
    } finally {
      repositorySubscription.close();
    }
  }

  AccountSessionLease? _captureLease() =>
      ref.read(sessionRegistryProvider).value?.leaseFor(account);

  bool _isCurrent(AccountSessionLease? captured) {
    if (!ref.mounted) return false;
    if (captured == null) return true;
    return ref.read(sessionRegistryProvider).value?.leaseFor(account) ==
        captured;
  }

  ProfileRelationship _optimistic(
    ProfileRelationship current,
    ProfileRelationshipAction action,
  ) => switch (action) {
    ProfileRelationshipAction.mute => current.copyWith(muted: true),
    ProfileRelationshipAction.unmute => current.copyWith(muted: false),
    ProfileRelationshipAction.block ||
    ProfileRelationshipAction.unblock => current,
  };

  Future<ProfileRelationship> _apply(
    ProfileRepository repository,
    ProfileRelationshipAction action,
  ) => switch (action) {
    ProfileRelationshipAction.mute => repository.mute(did),
    ProfileRelationshipAction.unmute => repository.unmute(did),
    ProfileRelationshipAction.block ||
    ProfileRelationshipAction.unblock => Future<ProfileRelationship>.error(
      DiagnosticStateError('Block mutations use ToggleBlockProfile'),
    ),
  };

  void _invalidateAffectedSurfaces({bool refreshRecentMembers = false}) {
    final activeLease = ref.read(sessionRegistryProvider).value?.activeLease;
    if (refreshRecentMembers &&
        activeLease != null &&
        activeLease.session.account == account) {
      ref.invalidate(recentMembersProvider(activeLease));
    }
    ref
      ..invalidate(chatPreviewProvider)
      ..invalidate(chatRecipientAvailabilityProvider)
      ..invalidate(
        userProfileProvider(did, audience: ref.read(browsingContextProvider)),
      )
      ..invalidate(timelineProvider)
      ..invalidate(extendedNetworkProvider)
      ..invalidate(blankSearchProvider)
      ..invalidate(accountNotificationsProvider(account))
      ..invalidate(notificationsProvider)
      ..invalidate(accountNotificationNewCountProvider(account))
      ..invalidate(notificationNewCountProvider);
  }

  void _suppressLoadedSurfaces(ProfileRelationshipAction action) {
    if (action != ProfileRelationshipAction.mute &&
        action != ProfileRelationshipAction.block) {
      return;
    }
    // Checking existence neither starts the feed nor keeps it alive.
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    if (ref.read(timelineProvider.exists)) {
      // Synchronously update an existing feed; no async dependency is retained.
      // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
      ref.read(timelineProvider.notifier).suppressActor(did);
    }
    // Checking existence neither starts the feed nor keeps it alive.
    // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
    if (ref.read(extendedNetworkProvider.exists)) {
      // Synchronously update an existing feed; no async dependency is retained.
      // ignore: riverpod_lint/only_use_keep_alive_inside_keep_alive
      ref.read(extendedNetworkProvider.notifier).suppressActor(did);
    }
    var removed = 0;
    final accountNotifications = accountNotificationsProvider(account);
    if (ref.read(accountNotifications.exists)) {
      removed = ref.read(accountNotifications.notifier).suppressActor(did);
    }
    if (ref.read(notificationsProvider.exists)) {
      final legacyRemoved = ref
          .read(notificationsProvider.notifier)
          .suppressActor(did);
      if (legacyRemoved > removed) removed = legacyRemoved;
    }
    final accountCount = accountNotificationNewCountProvider(account);
    if (ref.read(accountCount.exists)) {
      ref.read(accountCount.notifier).suppress(removed);
    }
    if (ref.read(notificationNewCountProvider.exists)) {
      ref.read(notificationNewCountProvider.notifier).suppress(removed);
    }
  }

  void _scheduleReconciliation(AccountSessionLease? lease) {
    _cancelReconciliation?.call();
    _cancelReconciliation =
        ref.read(relationshipReconciliationSchedulerProvider)(
          relationshipReconciliationDelay,
          () {
            _cancelReconciliation = null;
            if (!_isCurrent(lease) || !state.confirmedOverlay) return;
            ref.read(relationshipReconciliationDiagnosticProvider)();
            _invalidateAffectedSurfaces(refreshRecentMembers: true);
          },
        );
  }
}

final ProfileRelationshipControllerFamily profileRelationshipProvider =
    profileRelationshipControllerProvider;
