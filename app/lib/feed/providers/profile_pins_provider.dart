import 'dart:collection';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/providers/user_posts_provider.dart';
import 'package:craftsky_app/projects/providers/user_projects_provider.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_pins_provider.g.dart';

final class ProfilePinsPresentation {
  new({
    required this.confirmed,
    Set<ProfilePinSlot> pendingSlots = const {},
  }) : pendingSlots = UnmodifiableSetView(Set.of(pendingSlots));

  final ProfilePinState confirmed;
  final Set<ProfilePinSlot> pendingSlots;

  bool isPending(ProfilePinSlot slot) => pendingSlots.contains(slot);

  ProfilePinsPresentation copyWith({
    ProfilePinState? confirmed,
    Set<ProfilePinSlot>? pendingSlots,
  }) => ProfilePinsPresentation(
    confirmed: confirmed ?? this.confirmed,
    pendingSlots: pendingSlots ?? this.pendingSlots,
  );
}

enum ProfilePinMutationOutcome {
  pinned,
  unpinned,
  pinFailed,
  unpinFailed,
  staleCompletion,
}

@riverpod
class ProfilePins extends _$ProfilePins {
  @override
  Future<ProfilePinsPresentation> build(ActiveAccountLease accountLease) async {
    final confirmed = await ref.watch(postRepositoryProvider).profilePins();
    return ProfilePinsPresentation(confirmed: confirmed);
  }

  Future<ProfilePinMutationOutcome?> pin({
    required Did did,
    required RecordKey rkey,
    required ProfilePinSlot slot,
  }) => _mutate(
    did: did,
    rkey: rkey,
    slot: slot,
    isPin: true,
  );

  Future<ProfilePinMutationOutcome?> unpin({
    required Did did,
    required RecordKey rkey,
    required ProfilePinSlot slot,
  }) => _mutate(
    did: did,
    rkey: rkey,
    slot: slot,
    isPin: false,
  );

  Future<ProfilePinMutationOutcome?> _mutate({
    required Did did,
    required RecordKey rkey,
    required ProfilePinSlot slot,
    required bool isPin,
  }) async {
    final current = state.value;
    if (current == null || current.isPending(slot)) return null;
    final accountOperation = ActiveAccountOperation.capture(ref);
    final ownership = accountOperation.ownership;
    if (ownership != null && ownership != accountLease) {
      return ProfilePinMutationOutcome.staleCompletion;
    }

    state = AsyncData(
      current.copyWith(pendingSlots: {...current.pendingSlots, slot}),
    );
    try {
      final repository = ref.read(postRepositoryProvider);
      final confirmed = isPin
          ? await repository.pin(did, rkey)
          : await repository.unpin(did, rkey);
      if (!accountOperation.isCurrent) {
        return ProfilePinMutationOutcome.staleCompletion;
      }
      final latest = state.value ?? current;
      // Concurrent changes to the other slot may already have been applied
      // locally by the time this response arrives.
      state = AsyncData(
        latest.copyWith(
          confirmed: ProfilePinState(
            standardPostUri: slot == ProfilePinSlot.standard
                ? confirmed.standardPostUri
                : latest.confirmed.standardPostUri,
            projectPostUri: slot == ProfilePinSlot.project
                ? confirmed.projectPostUri
                : latest.confirmed.projectPostUri,
          ),
          pendingSlots: {...latest.pendingSlots}..remove(slot),
        ),
      );
      _refreshProfileList(slot, did);
      return isPin
          ? ProfilePinMutationOutcome.pinned
          : ProfilePinMutationOutcome.unpinned;
    } on Object catch (error) {
      if (!accountOperation.isCurrent) {
        return ProfilePinMutationOutcome.staleCompletion;
      }
      final latest = state.value ?? current;
      state = AsyncData(
        latest.copyWith(
          pendingSlots: {...latest.pendingSlots}..remove(slot),
        ),
      );
      if (error case ApiBadRequest(code: 'subscription_required')) {
        ref.invalidate(subscriptionAccessProvider(accountLease.session));
        for (final pinSlot in ProfilePinSlot.values) {
          _refreshProfileList(pinSlot, did);
        }
        ref.invalidateSelf();
      }
      return isPin
          ? ProfilePinMutationOutcome.pinFailed
          : ProfilePinMutationOutcome.unpinFailed;
    }
  }

  void _refreshProfileList(ProfilePinSlot slot, Did did) {
    final audience = ref.read(browsingContextProvider);
    switch (slot) {
      case ProfilePinSlot.standard:
        final provider = userPostsProvider(did, audience: audience);
        if (ref.read(provider.exists)) ref.invalidate(provider);
      case ProfilePinSlot.project:
        final provider = userProjectsProvider(did, audience: audience);
        if (ref.read(provider.exists)) ref.invalidate(provider);
    }
  }
}
