import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/chat/data/chat_repository.dart';
import 'package:craftsky_app/chat/models/chat_conversation.dart';
import 'package:craftsky_app/chat/models/chat_identifier.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/widgets/retained_page.dart';
import 'package:flutter/foundation.dart';

/// One bucket for one captured account activation.
final class ChatInboxController extends ChangeNotifier {
  new({
    required this.account,
    required this.bucket,
    required this._repository,
    required this._operation,
    ErrorReporter reporter = const NoopErrorReporter(),
  }) : _reporter = GuardedErrorReporter(reporter);

  final AccountKey account;
  final ChatBucket bucket;
  final ChatRepository _repository;
  final ActiveAccountOperation _operation;
  final ErrorReporter _reporter;
  List<ChatConversation> items = const [];
  ChatCursor? cursor;
  bool loading = true;
  bool loadingMore = false;
  bool failed = false;
  bool markingRead = false;
  ChatConversationId? markingConversation;
  bool _disposed = false;
  int _snapshot = 0;
  bool _refreshing = false;
  late Completer<void> _refreshCompletion;

  bool get hasMore => cursor != null;
  bool get _current => !_disposed && _operation.isCurrent;

  void _publish(void Function() action) {
    if (!_current) return;
    _operation.publish(() {
      action();
      notifyListeners();
    });
  }

  void _report(Object error, StackTrace stack) {
    unawaited(
      _reporter.captureException(
        error,
        stackTrace: stack,
        context: ReportContext(
          feature: 'Chat',
          operation: 'inbox',
          classification: 'chat.failure',
          workflow: PrivateOperationalFailureContext(
            accountDid: account.did.value,
          ),
        ),
      ),
    );
  }

  /// Applies a confirmed mutation immediately, fencing any older list fetch.
  void applyConversation(ChatConversation conversation, {required bool sent}) {
    if (!_current || conversation.bucket != bucket) return;
    final index = items.indexWhere((item) => item.id == conversation.id);
    if (index == -1 && !sent) return;
    final previous = index < 0 ? null : items[index];
    final previousMessage = previous?.lastMessage;
    final nextMessage = conversation.lastMessage;
    if (previousMessage != null &&
        (nextMessage == null ||
            previousMessage.sentAt.isAfter(nextMessage.sentAt) ||
            (previousMessage.sentAt == nextMessage.sentAt &&
                previousMessage.id.value.compareTo(nextMessage.id.value) >
                    0))) {
      return;
    }
    _publish(() {
      ++_snapshot;
      final updated = [...items];
      if (sent && nextMessage != null) {
        if (index >= 0) updated.removeAt(index);
        updated.insert(
          0,
          previous?.withLastMessage(nextMessage) ?? conversation,
        );
      } else if (index >= 0) {
        updated[index] = conversation;
      }
      items = List.unmodifiable(updated);
    });
  }

  /// Mutations need a fetch started after the action, even if an older refresh
  /// is still running. Multiple waiting reconciliations share the next fetch.
  Future<void> refresh({bool afterCurrent = false}) async {
    if (!_current) return;
    if (_refreshing) {
      if (afterCurrent) {
        await _refreshCompletion.future;
        if (_current) await refresh();
      }
      return;
    }
    _refreshing = true;
    final completion = Completer<void>();
    _refreshCompletion = completion;
    final snapshot = ++_snapshot;
    _publish(() => loading = true);
    try {
      final page = await reloadLoadedRange<ChatConversation, ChatCursor>(
        minimumItems: items.length,
        key: (item) => item.id,
        fetch: (cursor) async {
          final page = await _operation.step(
            () => _repository.conversations(bucket: bucket, cursor: cursor),
          );
          return (items: page.items, cursor: page.cursor);
        },
      );
      if (snapshot != _snapshot) return;
      _publish(() {
        items = List.unmodifiable(
          {for (final item in page.items) item.id: item}.values,
        );
        cursor = page.cursor;
        failed = false;
      });
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (!_current) return;
      _report(error, stack);
      _publish(() => failed = true);
    } finally {
      _refreshing = false;
      completion.complete();
      _publish(() => loading = false);
    }
  }

  Future<void> loadMore() async {
    final continuation = cursor;
    if (!_current || loading || loadingMore || continuation == null) return;
    final snapshot = _snapshot;
    _publish(() => loadingMore = true);
    try {
      final page = await _operation.step(
        () => _repository.conversations(bucket: bucket, cursor: continuation),
      );
      if (snapshot != _snapshot) return;
      _publish(() {
        final merged = {for (final item in items) item.id: item};
        for (final item in page.items) {
          merged[item.id] = item;
        }
        items = List.unmodifiable(merged.values);
        cursor = page.cursor;
        failed = false;
      });
    } on AccountOperationDiscarded {
      return;
    } on Object catch (error, stack) {
      if (!_current) return;
      _report(error, stack);
      _publish(() => failed = true);
    } finally {
      _publish(() => loadingMore = false);
    }
  }

  Future<({bool refreshCounts, bool failed})> markRead({
    ChatConversationId? id,
  }) async {
    if (!_current ||
        markingRead ||
        (id != null &&
            !items.any((item) => item.id == id && item.unreadCount > 0))) {
      return (refreshCounts: false, failed: false);
    }
    _publish(() {
      markingRead = true;
      markingConversation = id;
    });
    try {
      if (id == null) {
        await _operation.step(() => _repository.markAllRead(bucket));
      } else {
        final summary = await _operation.step(
          () => _repository.markConversationRead(id),
        );
        if (summary.id != id) {
          throw const FormatException('Invalid messaging read result');
        }
        applyConversation(summary, sent: false);
      }
      await refresh(afterCurrent: true);
      return (refreshCounts: _current, failed: false);
    } on AccountOperationDiscarded {
      return (refreshCounts: false, failed: false);
    } on Object catch (error, stack) {
      if (!_current) return (refreshCounts: false, failed: false);
      _report(error, stack);
      final denied =
          error is ApiUnauthorized ||
          (error is ApiBadRequest &&
              (error.details.statusCode == 403 ||
                  const {
                    'chat_authorization_required',
                    'chat_connection_changed',
                    'chat_disconnected',
                    'chat_restricted',
                  }.contains(error.code)));
      if (denied) return (refreshCounts: false, failed: true);
      // Even an unacknowledged write may have marked some conversations.
      await refresh(afterCurrent: true);
      return (refreshCounts: _current, failed: _current);
    } finally {
      _publish(() {
        markingRead = false;
        markingConversation = null;
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    items = const [];
    cursor = null;
    super.dispose();
  }
}
