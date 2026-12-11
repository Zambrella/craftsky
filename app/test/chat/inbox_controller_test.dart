import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/chat/data/chat_repository.dart';
import 'package:craftsky_app/chat/models/chat_conversation.dart';
import 'package:craftsky_app/chat/models/chat_identifier.dart';
import 'package:craftsky_app/chat/services/chat_inbox_controller.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:flutter_test/flutter_test.dart';

// IT-001 / FR-002, FR-008: independent shared inbox/request pagination.
void main() {
  for (final (name, error, canRefresh) in [
    (
      'acknowledged partial progress',
      const ApiServerError(
        'messaging unavailable',
        details: ApiFailureDetails(fields: {'marked': '1'}),
      ),
      true,
    ),
    ('lost acknowledgement', const ApiNetworkError('offline'), true),
    (
      'revoked messaging access',
      const ApiBadRequest('chat_authorization_required'),
      false,
    ),
  ]) {
    test('bulk read reconciles only with access after $name', () async {
      final repository = _BulkReadRepository(error);
      final inbox = ChatInboxController(
        account: AccountKey('did:plc:owner'),
        bucket: ChatBucket.accepted,
        repository: repository,
        operation: ActiveAccountOperation.withGuard(
          ownership: null,
          isCurrent: () => true,
        ),
      );
      addTearDown(inbox.dispose);
      await inbox.refresh();
      expect(inbox.items.map((item) => item.unreadCount), [1, 1]);

      final result = await inbox.markRead();

      expect(result, (refreshCounts: canRefresh, failed: true));
      expect(repository.listCalls, canRefresh ? 2 : 1);
      final firstUnread = canRefresh ? 0 : 1;
      expect(inbox.items.map((item) => item.unreadCount), [firstUnread, 1]);
      expect(inbox.markingRead, isFalse);
    });
  }

  test(
    'background refresh retains loaded conversations until every page succeeds',
    () async {
      final repository = _PagedRepository();
      final inbox = ChatInboxController(
        account: AccountKey('did:plc:owner'),
        bucket: ChatBucket.accepted,
        repository: repository,
        operation: ActiveAccountOperation.withGuard(
          ownership: null,
          isCurrent: () => true,
        ),
      );
      addTearDown(inbox.dispose);
      await inbox.refresh();
      await inbox.loadMore();
      expect(inbox.items, hasLength(2));
      repository.refreshing = true;
      final refresh = inbox.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(inbox.items, hasLength(2));
      repository.finish.complete();
      await refresh;
      expect(inbox.items, hasLength(2));
      repository.fail = true;
      await inbox.refresh();
      expect(inbox.items, hasLength(2));
      expect(inbox.failed, isTrue);
    },
  );

  for (final boundary in ['current', 'changed owner', 'disposed']) {
    test(
      'RETURN-002 post-action refresh coalesces after pending fetch: $boundary',
      () async {
        final repository = _Repository();
        var current = true;
        final inbox = ChatInboxController(
          account: AccountKey('did:plc:owner'),
          bucket: ChatBucket.accepted,
          repository: repository,
          operation: ActiveAccountOperation.withGuard(
            ownership: null,
            isCurrent: () => current,
          ),
        );
        if (boundary != 'disposed') addTearDown(inbox.dispose);
        await inbox.refresh();
        final background = inbox.refresh();
        expect(repository.acceptedCalls, 2);
        final reconciliations = [
          inbox.refresh(afterCurrent: true),
          inbox.refresh(afterCurrent: true),
        ];
        expect(repository.acceptedCalls, 2);
        if (boundary == 'changed owner') current = false;
        if (boundary == 'disposed') inbox.dispose();
        repository.emptyPage.complete(
          ChatConversationPage.fromMap({
            'items': [_item('external-conversation', ChatBucket.accepted)],
          }),
        );
        await background;
        await Future.wait(reconciliations);
        expect(repository.acceptedCalls, boundary == 'current' ? 3 : 2);
        if (boundary == 'current') {
          expect(inbox.items.first.muted, true);
          expect(inbox.items, hasLength(2));
        }
      },
    );
  }

  test(
    'confirmed read updates visible row before an older refresh completes',
    () async {
      final repository = _Repository();
      final inbox = ChatInboxController(
        account: AccountKey('did:plc:owner'),
        bucket: ChatBucket.accepted,
        repository: repository,
        operation: ActiveAccountOperation.withGuard(
          ownership: null,
          isCurrent: () => true,
        ),
      );
      addTearDown(inbox.dispose);
      await inbox.refresh();
      final old = inbox.refresh();
      final original = _item('external-conversation', ChatBucket.accepted);
      inbox.applyConversation(
        ChatConversation.fromMap({...original, 'unreadCount': 0}),
        sent: false,
      );
      expect(inbox.items.single.unreadCount, 0);

      repository.emptyPage.complete(
        ChatConversationPage.fromMap({
          'items': [original],
        }),
      );
      await old;
      expect(inbox.items.single.unreadCount, 0);
    },
  );

  test(
    'independent buckets preserve empty continuations and merge stable IDs',
    () async {
      final repository = _Repository();
      final guard = ActiveAccountOperation.withGuard(
        ownership: null,
        isCurrent: () => true,
      );
      final account = AccountKey('did:plc:owner');
      final inbox = ChatInboxController(
        account: account,
        bucket: ChatBucket.accepted,
        repository: repository,
        operation: guard,
      );
      final requests = ChatInboxController(
        account: account,
        bucket: ChatBucket.request,
        repository: repository,
        operation: guard,
      );
      addTearDown(inbox.dispose);
      addTearDown(requests.dispose);
      await inbox.refresh();
      await requests.refresh();
      expect(inbox.items.single.id.value, 'external-conversation');
      expect(requests.items.single.bucket, ChatBucket.request);
      final more = inbox.loadMore();
      await inbox.loadMore();
      expect(repository.acceptedCalls, 2);
      repository.emptyPage.complete(
        ChatConversationPage.fromMap(const {
          'items': <ChatConversation>[],
          'cursor': '00000000-0000-4000-8000-000000000456',
        }),
      );
      await more;
      expect(inbox.items, hasLength(1));
      expect(inbox.hasMore, isTrue);
      await inbox.loadMore();
      expect(inbox.items.map((item) => item.id.value), [
        'external-conversation',
        'another-conversation',
      ]);
      expect(inbox.items.first.muted, isTrue);
      expect(inbox.hasMore, isFalse);
      expect(requests.items.single.id.value, 'external-request');
      expect(repository.requestCalls, 1);
    },
  );
}

class _Repository implements ChatRepository {
  int acceptedCalls = 0;
  int requestCalls = 0;
  final emptyPage = Completer<ChatConversationPage>();
  @override
  Future<ChatConversationPage> conversations({
    required ChatBucket bucket,
    ChatCursor? cursor,
    int limit = 50,
  }) async {
    if (bucket == ChatBucket.request) {
      requestCalls++;
      return ChatConversationPage.fromMap({
        'items': [_item('external-request', bucket)],
      });
    }
    acceptedCalls++;
    if (acceptedCalls == 2) return await emptyPage.future;
    return ChatConversationPage.fromMap({
      'items': [
        _item('external-conversation', bucket, muted: acceptedCalls > 1),
        if (acceptedCalls > 1) _item('another-conversation', bucket),
      ],
      if (acceptedCalls == 1) 'cursor': '00000000-0000-4000-8000-000000000123',
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

Map<String, dynamic> _item(
  String id,
  ChatBucket bucket, {
  bool muted = false,
}) => {
  'id': id,
  'revision': 'rev-1',
  'status': bucket.name,
  'muted': muted,
  'unreadCount': 1,
  'canSend': bucket == ChatBucket.accepted,
  'peer': {'did': 'did:plc:external', 'handle': 'external.test'},
};

class _PagedRepository implements ChatRepository {
  bool refreshing = false;
  bool fail = false;
  final finish = Completer<void>();
  @override
  Future<ChatConversationPage> conversations({
    required ChatBucket bucket,
    ChatCursor? cursor,
    int limit = 50,
  }) async {
    if (cursor != null && refreshing) {
      await finish.future;
      if (fail) throw StateError('offline');
    }
    return ChatConversationPage.fromMap({
      'items': [_item(cursor == null ? 'newest' : 'older', bucket)],
      if (cursor == null) 'cursor': '00000000-0000-4000-8000-000000000123',
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _BulkReadRepository implements ChatRepository {
  new(this.failure);

  final ApiException failure;
  int listCalls = 0;

  @override
  Future<ChatConversationPage> conversations({
    required ChatBucket bucket,
    ChatCursor? cursor,
    int limit = 50,
  }) async => ChatConversationPage.fromMap({
    'items': [
      {..._item('first', bucket), 'unreadCount': ++listCalls == 1 ? 1 : 0},
      _item('second', bucket),
    ],
  });

  @override
  Future<void> markAllRead(ChatBucket bucket) async => throw failure;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
