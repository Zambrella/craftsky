import 'dart:convert';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/pending_handoff.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final class ProjectBlueskyConsentReturn {
  const new({
    required this.draftId,
    required this.revision,
    required this.lease,
    required this.authorized,
  });

  final String draftId;
  final int revision;
  final ActiveAccountLease lease;
  final bool authorized;

  @override
  String toString() => 'ProjectBlueskyConsentReturn(<redacted>)';
}

final projectBlueskyConsentProvider =
    NotifierProvider<ProjectBlueskyConsent, ProjectBlueskyConsentReturn?>(
      ProjectBlueskyConsent.new,
    );

/// A short-lived reference to the exact local checkpoint survives OAuth and an
/// app process restart. The project itself lives in account-scoped drafts.
final class ProjectBlueskyConsent
    extends Notifier<ProjectBlueskyConsentReturn?> {
  static const _storage = FlutterSecureStorage();
  static const _key = 'projectBlueskyConsent';
  static const _lifetime = Duration(minutes: 15);

  Future<void> _storageOperation = Future.value();

  @override
  ProjectBlueskyConsentReturn? build() => null;

  Future<void> begin({
    required String draftId,
    required int revision,
    required ActiveAccountLease source,
    required String attemptId,
  }) => _withStorage(() async {
    final pending = (
      draftId: draftId,
      revision: revision,
      source: source,
      attemptId: attemptId,
      expiresAt: DateTime.now().add(_lifetime),
    );
    await _storage.write(key: _key, value: _encode(pending));
    if (ref.mounted) state = null;
  });

  Future<void> abandon(ActiveAccountLease source, {required String draftId}) =>
      _withStorage(() async {
        final pending = await _restore();
        if (pending?.source == source && pending?.draftId == draftId) {
          await _clear();
        }
      });

  Future<bool> matches(ActiveAccountLease? source, String? attemptId) =>
      _withStorage(() async {
        final pending = await _restore();
        return pending != null && _matches(pending, source, attemptId);
      });

  Future<void> finish({
    required ActiveAccountLease? source,
    required ActiveAccountLease? current,
    required bool authorized,
    required String? attemptId,
  }) => _withStorage(() async {
    final pending = await _restore();
    if (pending == null ||
        !_matches(pending, source, attemptId) ||
        current == null ||
        current.session.account != pending.source.session.account) {
      return;
    }
    await _clear();
    if (!ref.mounted) return;
    state = ProjectBlueskyConsentReturn(
      draftId: pending.draftId,
      revision: pending.revision,
      lease: current,
      authorized: authorized,
    );
  });

  void clearReturn() => state = null;

  Future<T> _withStorage<T>(Future<T> Function() action) {
    final operation = _storageOperation.then((_) => action());
    _storageOperation = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  bool _matches(
    _PendingConsent pending,
    ActiveAccountLease? source,
    String? attemptId,
  ) =>
      pending.source == source &&
      pending.attemptId == attemptId &&
      pending.expiresAt.isAfter(DateTime.now());

  static String _encode(_PendingConsent pending) => jsonEncode({
    'draftId': pending.draftId,
    'revision': pending.revision,
    'attemptId': pending.attemptId,
    'owner': pending.source.session.account.did.value,
    'sessionGeneration': pending.source.session.sessionGeneration,
    'activationGeneration': pending.source.activationGeneration,
    'expiresAt': pending.expiresAt.toUtc().toIso8601String(),
  });

  static Future<_PendingConsent?> _restore() async {
    try {
      final stored = await _storage.read(key: _key);
      if (stored == null) return null;
      final data = jsonDecode(stored) as Map<String, dynamic>;
      final attemptId = data['attemptId'];
      if (!isBlueskyHandoffAttemptId(attemptId)) return null;
      return (
        draftId: data['draftId'] as String,
        revision: data['revision'] as int,
        attemptId: attemptId! as String,
        source: ActiveAccountLease(
          session: AccountSessionLease(
            account: AccountKey(data['owner'] as String),
            sessionGeneration: data['sessionGeneration'] as int,
          ),
          activationGeneration: data['activationGeneration'] as int,
        ),
        expiresAt: DateTime.parse(data['expiresAt'] as String),
      );
    } on Object {
      // The account-scoped project draft remains available through Drafts.
      return null;
    }
  }

  static Future<void> _clear() async {
    try {
      await _storage.delete(key: _key);
    } on Object {
      // The marker is short-lived and fenced to an exact draft and lease.
    }
  }
}

typedef _PendingConsent = ({
  String draftId,
  int revision,
  ActiveAccountLease source,
  String attemptId,
  DateTime expiresAt,
});
