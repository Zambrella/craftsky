import 'dart:convert';

import 'package:craftsky_app/auth/models/account_operation_canceled.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:crypto/crypto.dart';

enum HandoffPurpose {
  login,
  chat,
  blueskyCrossPost;

  bool get isCapability => this != login;
}

final class CapabilityHandoffSourceUnavailable
    implements Exception, AccountOperationCancellation {
  const new();
  @override
  String toString() => 'Consent source session unavailable';
}

final _blueskyAttemptIdPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');

bool isBlueskyHandoffAttemptId(Object? value) =>
    value is String && _blueskyAttemptIdPattern.hasMatch(value);

/// A server-issued session that remains unusable until the client confirms
/// that this complete receipt has been durably stored.
final class PendingHandoff {
  new({
    required this.token,
    required String did,
    required String handle,
    required this.receiptId,
    required this.confirmBy,
    this.purpose = HandoffPurpose.login,
    this.sourceTokenHash,
    this.sourceSessionGeneration,
    this.attemptId,
  }) : did = Did.parse(did),
       handle = Handle.parse(handle) {
    if (token.isEmpty || receiptId.isEmpty) {
      throw const FormatException('Invalid pending handoff');
    }
    if (purpose.isCapability &&
        (sourceTokenHash == null ||
            !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(sourceTokenHash!) ||
            base64Url.decode('$sourceTokenHash=').length != 32 ||
            (sourceSessionGeneration != null &&
                sourceSessionGeneration! < 1))) {
      throw const FormatException('Invalid consent handoff binding');
    }
    if (purpose == HandoffPurpose.login &&
        (sourceTokenHash != null || sourceSessionGeneration != null)) {
      throw const FormatException('Unexpected consent handoff binding');
    }
    if (purpose == HandoffPurpose.blueskyCrossPost
        ? !isBlueskyHandoffAttemptId(attemptId)
        : attemptId != null) {
      throw const FormatException('Invalid consent attempt');
    }
  }

  factory fromMap(Map<String, dynamic> map) {
    final confirmBy = DateTime.tryParse(_requiredString(map, 'confirmBy'));
    if (confirmBy == null) {
      throw const FormatException('Invalid confirmBy');
    }
    final purpose = switch (map['purpose']) {
      null || 'login' => HandoffPurpose.login,
      'chat' => HandoffPurpose.chat,
      'blueskyCrossPost' => HandoffPurpose.blueskyCrossPost,
      _ => throw const FormatException('Invalid handoff purpose'),
    };
    final sourceHash = map['sourceTokenHash'];
    final sourceGeneration = map['sourceSessionGeneration'];
    final attemptId = map['attemptId'];
    if ((sourceHash != null && sourceHash is! String) ||
        (sourceGeneration != null && sourceGeneration is! int) ||
        (attemptId != null && attemptId is! String)) {
      throw const FormatException('Invalid consent handoff binding');
    }
    return PendingHandoff(
      token: _requiredString(map, 'token'),
      did: _requiredString(map, 'did'),
      handle: _requiredString(map, 'handle'),
      receiptId: _requiredString(map, 'receiptId'),
      confirmBy: confirmBy.toUtc(),
      purpose: purpose,
      sourceTokenHash: sourceHash as String?,
      sourceSessionGeneration: sourceGeneration as int?,
      attemptId: attemptId as String?,
    );
  }

  final String token;
  final Did did;
  final Handle handle;
  final String receiptId;
  final DateTime confirmBy;
  final HandoffPurpose purpose;
  final String? sourceTokenHash;
  final int? sourceSessionGeneration;
  final String? attemptId;

  bool matchesSourceToken(String token) =>
      sourceTokenHash ==
      base64Url
          .encode(sha256.convert(utf8.encode(token)).bytes)
          .replaceAll('=', '');

  PendingHandoff bindSource(int generation) => PendingHandoff(
    token: token,
    did: did.value,
    handle: handle.value,
    receiptId: receiptId,
    confirmBy: confirmBy,
    purpose: purpose,
    sourceTokenHash: sourceTokenHash,
    sourceSessionGeneration: generation,
    attemptId: attemptId,
  );

  Map<String, Object?> toMap() => {
    'token': token,
    'did': did.value,
    'handle': handle.value,
    'receiptId': receiptId,
    'confirmBy': confirmBy.toUtc().toIso8601String(),
    if (purpose.isCapability) 'purpose': purpose.name,
    'sourceTokenHash': ?sourceTokenHash,
    'sourceSessionGeneration': ?sourceSessionGeneration,
    'attemptId': ?attemptId,
  };

  @override
  String toString() => 'PendingHandoff(<redacted>)';

  static String _requiredString(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is! String || value.isEmpty) {
      throw FormatException('Invalid $key');
    }
    return value;
  }
}
