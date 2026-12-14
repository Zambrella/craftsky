import 'package:craftsky_app/chat/models/chat_identifier.dart';
import 'package:craftsky_app/chat/models/chat_state.dart';
import 'package:craftsky_app/chat/models/text_validation.dart';
import 'package:flutter/foundation.dart';

enum ChatDraftSendState { pending, failed, uncertain }

@immutable
final class ChatDraftAttempt {
  const new({
    required this.operationId,
    required this.text,
    required this.revision,
    required this.state,
    this.replyTo,
  });

  final ChatOperationId operationId;
  final String text;
  final int revision;
  final ChatDraftSendState state;
  final ChatMessageId? replyTo;

  ChatDraftAttempt withState(ChatDraftSendState value) => ChatDraftAttempt(
    operationId: operationId,
    text: text,
    revision: revision,
    state: value,
    replyTo: replyTo,
  );

  @override
  String toString() => 'ChatDraftAttempt(<redacted>)';
}

/// In-memory composition state. This reducer never dispatches network work.
@immutable
final class ChatDraft {
  const new _({
    required this.text,
    required this.revision,
    this.replyTo,
    this.pending,
  });
  const new empty() : text = '', revision = 0, replyTo = null, pending = null;

  /// Private local-storage representation, never an AppView request body.
  factory fromStorage(Map<String, dynamic> map) {
    final rawAttempt = map['attempt'];
    if (rawAttempt == null) return const ChatDraft.empty();
    if (rawAttempt is! Map<String, dynamic>) {
      throw const FormatException('Invalid local messaging attempt');
    }
    final id = rawAttempt['operationId'];
    final submitted = rawAttempt['text'];
    final revision = rawAttempt['revision'];
    final state = rawAttempt['state'];
    final rawReplyTo = rawAttempt['replyTo'];
    if (id is! String ||
        submitted is! String ||
        validateMessageText(submitted) != null ||
        revision is! int ||
        revision < 0 ||
        (rawReplyTo != null && rawReplyTo is! String) ||
        !ChatDraftSendState.values.any((value) => value.name == state)) {
      throw const FormatException('Invalid local messaging attempt');
    }
    // Older records may also contain unsent edits.
    // Restore only the submitted message.
    final replyTo = rawReplyTo is String
        ? ChatMessageId.parse(rawReplyTo)
        : null;
    return ChatDraft._(
      text: submitted,
      revision: revision,
      replyTo: replyTo,
      pending: ChatDraftAttempt(
        operationId: ChatOperationId.parse(id),
        text: submitted,
        revision: revision,
        replyTo: replyTo,
        state: state == 'failed'
            ? ChatDraftSendState.failed
            : ChatDraftSendState.uncertain,
      ),
    );
  }

  Map<String, Object?> toStorage() {
    final attempt = pending;
    if (attempt == null) return {};
    return {
      'text': attempt.text,
      'revision': attempt.revision,
      'attempt': {
        'operationId': attempt.operationId.value,
        'text': attempt.text,
        'revision': attempt.revision,
        'state': attempt.state.name,
        'replyTo': ?attempt.replyTo?.value,
      },
    };
  }

  final String text;
  final int revision;
  final ChatMessageId? replyTo;
  final ChatDraftAttempt? pending;

  /// Keep the submitted text recoverable while showing a fresh composer.
  bool get _showsFreshComposer =>
      pending?.state == ChatDraftSendState.pending &&
      pending?.revision == revision;

  String get composerText => _showsFreshComposer ? '' : text;
  ChatMessageId? get composerReplyTo => _showsFreshComposer ? null : replyTo;

  bool get canSend => pending == null && validateMessageText(text) == null;

  ChatDraft edit(String value) => value == text
      ? this
      : ChatDraft._(
          text: value,
          revision: revision + 1,
          replyTo: replyTo,
          pending: pending,
        );

  ChatDraft setReplyTo(ChatMessageId? id) => id == replyTo
      ? this
      : ChatDraft._(
          text: text,
          revision: revision + 1,
          replyTo: id,
          pending: pending,
        );

  ChatDraft beginSend(ChatOperationId id) {
    if (!canSend) throw StateError('Messaging draft cannot be submitted');
    return ChatDraft._(
      text: text,
      revision: revision,
      replyTo: replyTo,
      pending: ChatDraftAttempt(
        operationId: id,
        text: text,
        revision: revision,
        replyTo: replyTo,
        state: ChatDraftSendState.pending,
      ),
    );
  }

  ChatDraft markUncertain() => pending == null
      ? this
      : ChatDraft._(
          text: text,
          revision: revision,
          replyTo: replyTo,
          pending: pending!.withState(ChatDraftSendState.uncertain),
        );

  ChatDraft resolve(ChatReceipt receipt) {
    final attempt = pending;
    if (attempt == null ||
        receipt.operationId != attempt.operationId ||
        receipt.kind != 'send') {
      return this;
    }
    if (receipt.state == ChatOperationState.confirmed) {
      return ChatDraft._(
        text: revision == attempt.revision ? '' : text,
        revision: revision + (revision == attempt.revision ? 1 : 0),
        replyTo: revision == attempt.revision ? null : replyTo,
      );
    }
    return ChatDraft._(
      text: text,
      revision: revision,
      replyTo: replyTo,
      pending: attempt.withState(
        receipt.state == ChatOperationState.failed
            ? ChatDraftSendState.failed
            : ChatDraftSendState.uncertain,
      ),
    );
  }

  ChatDraft repeatUncertain(ChatOperationId id) {
    final attempt = pending;
    if (attempt == null ||
        attempt.state != ChatDraftSendState.uncertain ||
        id == attempt.operationId ||
        validateMessageText(attempt.text) != null) {
      throw StateError('Messaging attempt cannot be repeated');
    }
    return ChatDraft._(
      text: text,
      revision: revision,
      replyTo: replyTo,
      pending: ChatDraftAttempt(
        operationId: id,
        text: attempt.text,
        revision: attempt.revision,
        replyTo: attempt.replyTo,
        state: ChatDraftSendState.pending,
      ),
    );
  }

  /// Called only by an explicit recovery choice after explaining uncertainty.
  ChatDraft releaseAttempt() => ChatDraft._(
    text: text,
    revision: revision,
    replyTo: replyTo,
  );

  ChatDraft restoreAttempt(ChatDraftAttempt? attempt) {
    if (attempt != null && attempt.revision > revision) {
      throw StateError('Messaging attempt revision is invalid');
    }
    return ChatDraft._(
      text: text,
      revision: revision,
      replyTo: replyTo,
      pending: attempt,
    );
  }

  ChatDraft withoutUnsentText() => switch (pending) {
    final attempt? => ChatDraft._(
      text: attempt.text,
      revision: attempt.revision,
      replyTo: attempt.replyTo,
      pending: attempt,
    ),
    null => const ChatDraft.empty(),
  };

  @override
  String toString() => 'ChatDraft(<redacted>)';
}
