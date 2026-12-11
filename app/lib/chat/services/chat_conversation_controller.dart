import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/chat/data/chat_draft_store.dart';
import 'package:craftsky_app/chat/data/chat_repository.dart';
import 'package:craftsky_app/chat/models/chat_conversation.dart';
import 'package:craftsky_app/chat/models/chat_draft.dart';
import 'package:craftsky_app/chat/models/chat_history.dart';
import 'package:craftsky_app/chat/models/chat_identifier.dart';
import 'package:craftsky_app/chat/models/chat_message.dart';
import 'package:craftsky_app/chat/models/chat_outgoing_message.dart';
import 'package:craftsky_app/chat/models/chat_state.dart';
import 'package:craftsky_app/chat/models/text_validation.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

/// In-memory presentation state under one captured account activation.
final class ChatConversationController extends ChangeNotifier {
  new({
    required this.account,
    required this.id,
    required this._repository,
    required this._store,
    required this._draftLease,
    required this._operation,
    this._onSharedStateChanged,
    this._onInboxChanged,
    this._onReadStarted,
    this._onReadReconciled,
    ChatOperationId Function()? newOperationId,
    ErrorReporter reporter = const NoopErrorReporter(),
  }) : _newOperationId =
           newOperationId ?? (() => ChatOperationId.parse(const Uuid().v4())),
       _reporter = GuardedErrorReporter(reporter);

  final AccountKey account;
  final ChatConversationId id;
  final ChatRepository _repository;
  final ChatDraftStore _store;
  final ChatDraftLease _draftLease;
  final ActiveAccountOperation _operation;
  final Future<void> Function()? _onSharedStateChanged;
  final Future<void> Function(ChatConversation, {required bool sent})?
  _onInboxChanged;
  final void Function() Function(ChatConversation)? _onReadStarted;
  final Future<void> Function()? _onReadReconciled;
  final ChatOperationId Function() _newOperationId;
  final ErrorReporter _reporter;
  ChatConversation? conversation;
  ChatHistory history = const ChatHistory.empty();
  ChatDraft draft = const ChatDraft.empty();
  final _confirmedOutgoing = <ChatOperationId, ChatOutgoingMessage>{};
  final _deletedMessages = <ChatMessageId>{};
  final _reacting = <ChatMessageId>{};
  final _reactionEdits = <ChatMessageId, int>{};
  int _reactionVersion = 0;
  int _historyPageVersion = 0;
  ({int revision, int pageVersion})? _olderHistoryReconciliation;

  List<ChatOutgoingMessage> get outgoingMessages =>
      !_current || conversation == null
      ? const []
      : [
          ..._confirmedOutgoing.values,
          if (draft.pending case final attempt?)
            ChatOutgoingMessage(attempt: attempt),
        ];
  bool loading = true;
  bool busy = false;
  bool saveFailed = false;
  bool failed = false;
  bool left = false;
  bool loadingOlder = false;
  bool refreshing = false;
  Completer<void>? _refreshCompletion;
  bool _disposed = false;
  bool _draftLoaded = false;
  int _contentEpoch = 0;
  bool _foreground = false;
  bool _reading = false;
  ChatMessage? _lastRead;
  ChatMessage? _pendingPresented;
  final _historyGaps = <_HistoryGap>[];

  void setForeground({required bool value}) {
    _foreground = value;
    if (!value) _pendingPresented = null;
  }

  int _compareMessage(ChatMessage a, ChatMessage b) {
    final date = a.sentAt.compareTo(b.sentAt);
    return date == 0 ? a.id.value.compareTo(b.id.value) : date;
  }

  /// The view supplies only actually visible message IDs, never fetched IDs.
  Future<void> presented(List<ChatMessageId> visible) async {
    if (!_current || !_foreground || loading) return;
    final epoch = _contentEpoch;
    for (final item in history.messages) {
      if (visible.contains(item.id) &&
          (_lastRead == null || _compareMessage(item, _lastRead!) > 0) &&
          (_pendingPresented == null ||
              _compareMessage(item, _pendingPresented!) > 0)) {
        _pendingPresented = item;
      }
    }
    if (_reading) return;
    _reading = true;
    try {
      while (_current && _foreground && _pendingPresented != null) {
        final target = _pendingPresented!;
        _pendingPresented = null;
        final summaryBeforeRead = conversation;
        final finishRead =
            summaryBeforeRead != null &&
                summaryBeforeRead.unreadCount > 0 &&
                summaryBeforeRead.lastMessage?.id == target.id
            ? _onReadStarted?.call(summaryBeforeRead)
            : null;
        try {
          final summary = await _operation.step(
            () => _repository.updateRead(id, target.id),
          );
          if (epoch != _contentEpoch) return;
          if (summary.id != id ||
              summary.peer.did != summaryBeforeRead?.peer.did) {
            throw const FormatException('Invalid conversation read result');
          }
          ChatConversation? updated;
          _publish(() {
            _lastRead = target;
            if (identical(conversation, summaryBeforeRead)) {
              // The mutation response does not evaluate send eligibility.
              conversation = updated = summary.withSendEligibility(
                allowed:
                    summary.bucket == ChatBucket.accepted &&
                    summaryBeforeRead?.canSend == true,
              );
            }
          });
          await _sharedChanged(updated: updated);
          try {
            await _onReadReconciled?.call();
          } on AccountOperationDiscarded {
            rethrow;
          } on Object {
            // A count-provider error cannot undo a confirmed read or establish
            // that this conversation became inaccessible.
          }
        } finally {
          finishRead?.call();
        }
      }
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      _contentFailure(error, stack, 'read', epoch);
    } finally {
      _reading = false;
      if (_current && _foreground && _pendingPresented != null) {
        unawaited(presented(const []));
      }
    }
  }

  bool get _current => !_disposed && _operation.isCurrent;

  void _contentFailure(
    Object error,
    StackTrace stack,
    String operation,
    int epoch,
  ) {
    if (!_current || epoch != _contentEpoch) return;
    final denied =
        error is ApiUnauthorized ||
        (error is ApiBadRequest &&
            error.code != 'chat_relationship_unavailable' &&
            (const {
                  'chat_conversation_unavailable',
                  'chat_authorization_required',
                  'chat_restricted',
                  'chat_disconnected',
                  'chat_connection_changed',
                }.contains(error.code) ||
                const {403, 404, 410}.contains(error.details.statusCode)));
    if (denied) {
      invalidateAccess();
      return;
    }
    _report(error, stack, operation);
    _publish(() => failed = true);
  }

  void invalidateAccess() {
    _publish(() {
      _contentEpoch++;
      conversation = null;
      history = const ChatHistory.empty();
      _confirmedOutgoing.clear();
      _deletedMessages.clear();
      _reactionEdits.clear();
      _olderHistoryReconciliation = null;
      _historyGaps.clear();
      _lastRead = null;
      _pendingPresented = null;
      failed = true;
    });
  }

  bool get canSend =>
      _current && !busy && conversation?.canSend == true && draft.canSend;

  bool get canInteract =>
      _current &&
      !busy &&
      !loading &&
      !left &&
      conversation?.bucket == ChatBucket.accepted &&
      conversation?.canSend == true;

  bool isReacting(ChatMessageId id) => _reacting.contains(id);

  ChatMessage? _message(ChatMessageId id) =>
      history.messages.where((message) => message.id == id).firstOrNull;

  ChatMessageQuote? quote(ChatMessageId id) {
    if (_deletedMessages.contains(id)) return ChatMessageQuote.deleted(id);
    final message = _message(id);
    return message == null ? null : ChatMessageQuote.fromMessage(message);
  }

  bool get canSendAgain {
    final attempt = draft.pending;
    if (!_current || busy || conversation?.canSend != true || attempt == null) {
      return false;
    }
    return switch (attempt.state) {
      ChatDraftSendState.pending => false,
      ChatDraftSendState.failed => validateMessageText(draft.text) == null,
      ChatDraftSendState.uncertain => validateMessageText(attempt.text) == null,
    };
  }

  void _publish(void Function() action) {
    if (!_current) return;
    _operation.publish(() {
      action();
      history = history.without(_deletedMessages);
      notifyListeners();
    });
  }

  void _report(Object error, StackTrace stack, String operation) {
    unawaited(
      _reporter.captureException(
        error,
        stackTrace: stack,
        context: ReportContext(
          feature: 'Chat',
          operation: operation,
          classification: 'chat.failure',
          workflow: PrivateOperationalFailureContext(
            accountDid: account.did.value,
          ),
        ),
      ),
    );
  }

  Future<void> load() async {
    final epoch = _contentEpoch;
    try {
      final detailsFuture = _operation.step(() => _repository.details(id));
      final draftFuture = _operation.step(() => _store.load(_draftLease, id));
      // Attach error handlers to both futures immediately and retain the first
      // original typed failure instead of wrapping it in a parallel-wait error.
      await Future.wait<Object>([
        detailsFuture,
        draftFuture,
      ], eagerError: true);
      final details = await detailsFuture;
      final local = await draftFuture;
      if (epoch != _contentEpoch) return;
      _publish(() {
        conversation = details.conversation;
        history = const ChatHistory.empty().merge(details.messages);
        draft = local;
        _draftLoaded = true;
        loading = false;
        failed = false;
      });
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (!_current) return;
      _contentFailure(error, stack, 'load', epoch);
      _publish(() => loading = false);
    }
  }

  Future<void> loadOlder() async {
    final cursor = history.cursor;
    if (!_current || loading || loadingOlder || cursor == null) return;
    final epoch = _contentEpoch;
    final reactionVersion = _reactionVersion;
    _publish(() => loadingOlder = true);
    try {
      final response = await _operation.step(
        () => _repository.history(id, cursor: cursor),
      );
      if (epoch != _contentEpoch) return;
      final page = _withoutStaleReactions(response, reactionVersion);
      _publish(() {
        if (page.items.isNotEmpty) _historyPageVersion++;
        if (history.cursor != cursor) {
          // A newer refresh owns the continuation. The delayed older content
          // can still merge, but must not skip that newly discovered interval.
          history = history.merge(
            ChatMessagePage(items: page.items, cursor: history.cursor),
          );
          failed = false;
          return;
        }
        var next = page.cursor;
        if (_historyGaps.isNotEmpty) {
          final gap = _historyGaps.last;
          if (next == null ||
              page.items.any((message) => gap.olderIds.contains(message.id))) {
            next = gap.olderCursor;
            _historyGaps.removeLast();
          }
        }
        history = history.merge(
          ChatMessagePage(items: page.items, cursor: next),
        );
        failed = false;
      });
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (!_current) return;
      _contentFailure(error, stack, 'history', epoch);
    } finally {
      _publish(() => loadingOlder = false);
    }
  }

  void _mergeNewest(ChatMessagePage page) {
    final olderIds = {for (final message in history.messages) message.id};
    if (olderIds.isEmpty) {
      history = history.merge(page);
    } else if (page.cursor != null &&
        !page.items.any((message) => olderIds.contains(message.id))) {
      // Follow the new page back to the retained segment before resuming its
      // older continuation. A long absence must not leave an invisible gap.
      _historyGaps.add(_HistoryGap(olderIds, history.cursor));
      history = history.merge(page);
    } else {
      history = history.merge(
        ChatMessagePage(items: page.items, cursor: history.cursor),
      );
    }
  }

  ChatMessagePage _withoutStaleReactions(ChatMessagePage page, int version) =>
      version == _reactionVersion
      ? page
      : ChatMessagePage(
          items: [
            for (final message in page.items)
              if (message.kind == ChatMessageKind.deleted ||
                  (_reactionEdits[message.id] ?? 0) <= version)
                message
              else
                ?_message(message.id),
          ],
          cursor: page.cursor,
        );

  Future<void> refresh({
    bool afterCurrent = false,
    int? contentRevision,
  }) async {
    if (!_current || loading || left) return;
    if (_refreshCompletion case final pending?) {
      if (afterCurrent) {
        await pending.future;
        await refresh(contentRevision: contentRevision);
      }
      return;
    }
    final completion = Completer<void>();
    _refreshCompletion = completion;
    final epoch = _contentEpoch;
    final reactionVersion = _reactionVersion;
    final previous = conversation;
    final loaded = history.messages;
    // A pagination request can complete with older data during this refresh.
    // Reconcile the span captured here, including when the revision stays put.
    final reconciliation = contentRevision == null
        ? null
        : (revision: contentRevision, pageVersion: _historyPageVersion);
    _publish(() => refreshing = true);
    try {
      final details = await _operation.step(() => _repository.details(id));
      if (epoch != _contentEpoch) return;
      _publish(() {
        if (identical(conversation, previous)) {
          conversation = details.conversation;
        } else if (conversation != null) {
          // A concurrent mutation won the summary race. Still apply the
          // checked eligibility and merge history without regressing its data.
          conversation = conversation!.withSendEligibility(
            allowed: conversation!.canSend && details.conversation.canSend,
          );
        }
        _mergeNewest(_withoutStaleReactions(details.messages, reactionVersion));
        failed = false;
      });
      if (loaded.isNotEmpty &&
          reconciliation != null &&
          reconciliation != _olderHistoryReconciliation) {
        final oldestLoaded = loaded.first;
        final loadedIds = {for (final message in loaded) message.id};
        var oldestFetched = details.messages.items.firstOrNull;
        var cursor = details.messages.cursor;
        final visited = <ChatCursor>{};
        // A change can affect any loaded message. Revalidate through the
        // cached boundary, and leave the user's pagination cursor intact.
        while (cursor != null &&
            (oldestFetched == null ||
                _compareMessage(oldestFetched, oldestLoaded) > 0) &&
            visited.add(cursor)) {
          final after = cursor;
          final response = await _operation.step(
            () => _repository.history(id, cursor: after),
          );
          if (epoch != _contentEpoch || !_current) return;
          cursor = response.cursor;
          final nextOldest = response.items.firstOrNull;
          final page = _withoutStaleReactions(response, reactionVersion);
          _publish(() {
            history = history.merge(
              ChatMessagePage(
                items: [
                  for (final message in page.items)
                    if (loadedIds.contains(message.id)) message,
                ],
                cursor: history.cursor,
              ),
            );
          });
          // AppView wraps each provider cursor in a new token. Also stop if
          // the provider returns a page that makes no chronological progress.
          if (nextOldest == null ||
              (oldestFetched != null &&
                  _compareMessage(nextOldest, oldestFetched) >= 0)) {
            break;
          }
          oldestFetched = nextOldest;
        }
        if (cursor == null ||
            (oldestFetched != null &&
                _compareMessage(oldestFetched, oldestLoaded) <= 0)) {
          _olderHistoryReconciliation = reconciliation;
        }
      }
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (!_current) return;
      _contentFailure(error, stack, 'refresh', epoch);
    } finally {
      _refreshCompletion = null;
      completion.complete();
      _publish(() => refreshing = false);
    }
  }

  Future<void> _sharedChanged({
    ChatConversation? updated,
    bool sent = false,
  }) async {
    final onInboxChanged = _onInboxChanged;
    final callback = updated != null && onInboxChanged != null
        ? () => onInboxChanged(updated, sent: sent)
        : _onSharedStateChanged;
    if (!_current || callback == null) return;
    try {
      await _operation.step(callback);
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (_current) _report(error, stack, 'counts');
    }
  }

  Future<void> _conversationAction(
    String name,
    Future<void> Function() effect,
  ) async {
    if (!_current || busy || loading || left) return;
    final epoch = _contentEpoch;
    _publish(() => busy = true);
    try {
      await _operation.step(effect);
      final summary = await _operation.step(() => _repository.conversation(id));
      if (epoch != _contentEpoch) return;
      _publish(() {
        conversation = summary;
        failed = false;
      });
      await _sharedChanged();
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (!_current) return;
      _contentFailure(error, stack, name, epoch);
    } finally {
      _publish(() => busy = false);
    }
  }

  Future<void> accept() async {
    if (conversation?.bucket != ChatBucket.request) return;
    await _conversationAction('accept', () async {
      await _repository.accept(id);
    });
  }

  Future<void> setMuted({required bool muted}) =>
      _conversationAction('mute', () async {
        await _repository.setMuted(id, muted: muted);
      });

  Future<void> setReaction(
    ChatMessageId messageId,
    String value, {
    bool? active,
  }) async {
    if (!canInteract || isReacting(messageId) || !isValidReaction(value)) {
      return;
    }
    final message = _message(messageId);
    if (message == null || message.kind != ChatMessageKind.text) return;
    final alreadyActive = message.reactions.any(
      (reaction) =>
          reaction.value == value && reaction.senderDid == account.did,
    );
    final desired = active ?? !alreadyActive;
    if (desired == alreadyActive) return;
    final epoch = _contentEpoch;
    _publish(() => _reacting.add(messageId));
    try {
      final updated = await _operation.step(
        () => _repository.setReaction(
          id,
          messageId,
          value: value,
          active: desired,
        ),
      );
      if (epoch != _contentEpoch) return;
      _publish(() {
        _reactionEdits[messageId] = ++_reactionVersion;
        history = history.merge(
          ChatMessagePage(items: [updated], cursor: history.cursor),
        );
        failed = false;
      });
      unawaited(_sharedChanged());
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      _contentFailure(error, stack, 'reaction', epoch);
    } finally {
      _publish(() => _reacting.remove(messageId));
    }
  }

  Future<bool> deleteMessage(ChatMessageId messageId) async {
    if (!_current || busy || loading || left || conversation == null) {
      return false;
    }
    final message = _message(messageId);
    if (message?.kind != ChatMessageKind.text) {
      return false;
    }
    final epoch = _contentEpoch;
    _publish(() => busy = true);
    try {
      await _operation.step(() => _repository.deleteMessage(id, messageId));
      if (epoch != _contentEpoch) return false;
      _publish(() {
        _deletedMessages.add(messageId);
        _confirmedOutgoing.removeWhere(
          (_, outgoing) => outgoing.messageId == messageId,
        );
        failed = false;
      });
      await _sharedChanged();
      return _current && epoch == _contentEpoch;
    } on AccountOperationDiscarded {
      return false;
    } on Object catch (error, stack) {
      if (_current) _contentFailure(error, stack, 'delete', epoch);
      return false;
    } finally {
      _publish(() => busy = false);
    }
  }

  Future<bool> leave() async {
    if (!_current || busy || loading || left) return false;
    final epoch = _contentEpoch;
    _publish(() => busy = true);
    try {
      await _operation.step(() => _repository.leave(id));
      _publish(() {
        _contentEpoch++;
        left = true;
        conversation = null;
        history = const ChatHistory.empty();
      });
      await _sharedChanged();
      return _current && left;
    } on AccountOperationDiscarded {
      return false;
    } on Object catch (error, stack) {
      if (_current) {
        _contentFailure(error, stack, 'leave', epoch);
      }
      return false;
    } finally {
      _publish(() => busy = false);
    }
  }

  void edit(String text) {
    if (!_current || !_draftLoaded) return;
    // Treat input as an edit of the visible composer, including typing the
    // same text as the pending message into the newly cleared input.
    _publish(() {
      draft = draft
          .setReplyTo(draft.composerReplyTo)
          .edit(draft.composerText)
          .edit(text);
    });
  }

  void setReplyTo(ChatMessageId? id) {
    if (!canInteract ||
        !_draftLoaded ||
        (id != null && _message(id)?.kind != ChatMessageKind.text)) {
      return;
    }
    _publish(() => draft = draft.setReplyTo(id));
  }

  Future<bool> _persist(ChatDraft snapshot, {bool reportFailure = true}) async {
    try {
      await _store.save(_draftLease, id, snapshot);
      _publish(() => saveFailed = false);
      return true;
    } on ChatDraftLeaseExpired {
      return false;
    } on Object catch (error, stack) {
      if (reportFailure) _report(error, stack, 'draftSave');
      _publish(() => saveFailed = true);
      return false;
    }
  }

  bool prefillLink(String url) {
    if (!_current || loading || left || conversation == null) return false;
    final text = draft.composerText;
    edit(text.isEmpty ? url : '$text\n\n$url');
    return true;
  }

  void clearComposer() {
    if (!_current) return;
    draft = draft.withoutUnsentText();
  }

  Future<void> discardMessage() async {
    final attempt = draft.pending;
    if (!_current || busy || attempt == null) return;
    _publish(() => busy = true);
    try {
      if (await _persist(const ChatDraft.empty())) {
        _publish(() {
          final sameRevision = draft.revision == attempt.revision;
          draft = draft
              .releaseAttempt()
              .edit(sameRevision ? '' : draft.text)
              .setReplyTo(sameRevision ? null : draft.replyTo);
        });
      }
    } finally {
      _publish(() => busy = false);
    }
  }

  void _resolveReceipt(ChatReceipt receipt) {
    final attempt = draft.pending;
    if (conversation != null &&
        attempt != null &&
        receipt.operationId == attempt.operationId &&
        receipt.kind == 'send' &&
        receipt.state == ChatOperationState.confirmed) {
      _confirmedOutgoing[attempt.operationId] = ChatOutgoingMessage(
        attempt: attempt,
        messageId: receipt.messageId,
      );
    }
    draft = draft.resolve(receipt);
  }

  Future<void> checkReceipt() async {
    final attempt = draft.pending;
    if (!_current || busy || attempt == null) return;
    final epoch = _contentEpoch;
    _publish(() => busy = true);
    try {
      await _reconcileAttempt(attempt, epoch);
    } finally {
      _publish(() => busy = false);
    }
  }

  // A receipt and an authorized history read are independent evidence. Neither
  // a missing receipt nor matching text in history proves a send's outcome.
  Future<void> _reconcileAttempt(ChatDraftAttempt attempt, int epoch) async {
    if (!_current) return;
    try {
      final receipt = await _operation.step(
        () => _repository.receipt(attempt.operationId),
      );
      _publish(() => _resolveReceipt(receipt));
      await _persist(draft);
      if (receipt.state == ChatOperationState.confirmed) {
        await _sharedChanged();
      }
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (_current) _report(error, stack, 'receipt');
    }
    if (!_current || epoch != _contentEpoch || conversation == null) return;
    try {
      final reactionVersion = _reactionVersion;
      final page = await _operation.step(() => _repository.history(id));
      if (epoch == _contentEpoch) {
        _publish(
          () => _mergeNewest(_withoutStaleReactions(page, reactionVersion)),
        );
      }
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      _contentFailure(error, stack, 'history', epoch);
    }
  }

  Future<void> send() async {
    if (!canSend) return;
    final operationId = _newOperationId();
    _publish(() {
      draft = draft.beginSend(operationId);
      busy = true;
    });
    await _submitAttempt();
  }

  Future<void> sendAgain({required bool duplicateRiskAcknowledged}) async {
    var attempt = draft.pending;
    if (!canSendAgain ||
        attempt == null ||
        (attempt.state == ChatDraftSendState.uncertain &&
            !duplicateRiskAcknowledged)) {
      return;
    }
    if (attempt.state == ChatDraftSendState.uncertain) {
      final epoch = _contentEpoch;
      final originalId = attempt.operationId;
      _publish(() => busy = true);
      try {
        await _reconcileAttempt(attempt, epoch);
      } finally {
        _publish(() => busy = false);
      }
      attempt = draft.pending;
      if (!canSendAgain ||
          attempt == null ||
          attempt.operationId != originalId ||
          epoch != _contentEpoch) {
        return;
      }
    }
    final next = _newOperationId();
    if (next == attempt.operationId) return;
    final retryAttempt = attempt;
    _publish(() {
      draft = retryAttempt.state == ChatDraftSendState.uncertain
          ? draft.repeatUncertain(next)
          : draft.releaseAttempt().beginSend(next);
      busy = true;
    });
    await _submitAttempt(restoreIfNotSubmitted: retryAttempt);
  }

  Future<void> _submitAttempt({ChatDraftAttempt? restoreIfNotSubmitted}) async {
    final epoch = _contentEpoch;
    final attempt = draft.pending!;
    final operationId = attempt.operationId;
    // Recovery identity must be durable before a network effect is possible.
    final saved = await _persist(draft);
    if (!_current) return;
    if (!saved) {
      _publish(() => draft = draft.restoreAttempt(restoreIfNotSubmitted));
      // A queued save of the proposed attempt must not outlive its rollback.
      // This repairs local metadata only; no network attempt follows failure.
      await _persist(draft, reportFailure: false);
      _publish(() {
        saveFailed = true;
        busy = false;
      });
      return;
    }
    try {
      final result = await _operation.step(
        () => _repository.send(
          id,
          operationId,
          attempt.text,
          replyTo: attempt.replyTo,
        ),
      );
      ChatConversation? updated;
      _publish(() {
        _resolveReceipt(result.receipt);
        final message = result.message;
        if (epoch == _contentEpoch && message != null) {
          history = history.merge(
            ChatMessagePage(items: [message], cursor: history.cursor),
          );
          final summary = conversation;
          final last = summary?.lastMessage;
          if (summary != null &&
              (last == null || _compareMessage(message, last) > 0)) {
            conversation = updated = summary.withLastMessage(message);
          }
        }
      });
      if (_current) await _persist(draft);
      if (result.receipt.state == ChatOperationState.confirmed) {
        // Unlock the composer once the result is durable. The inbox catches up
        // in the background.
        unawaited(_sharedChanged(updated: updated, sent: true));
      } else if (result.receipt.state == ChatOperationState.uncertain) {
        await _reconcileAttempt(attempt, epoch);
      }
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (!_current) return;
      _contentFailure(error, stack, 'send', epoch);
      _publish(() => draft = draft.markUncertain());
      await _persist(draft);
      await _reconcileAttempt(attempt, epoch);
    } finally {
      _publish(() => busy = false);
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    history = const ChatHistory.empty();
    conversation = null;
    draft = const ChatDraft.empty();
    _lastRead = null;
    _pendingPresented = null;
    _historyGaps.clear();
    super.dispose();
  }
}

final class _HistoryGap {
  const new(this.olderIds, this.olderCursor);
  final Set<ChatMessageId> olderIds;
  final ChatCursor? olderCursor;
}
