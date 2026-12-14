import 'package:craftsky_app/chat/data/api_chat_repository.dart';
import 'package:craftsky_app/chat/models/chat_conversation.dart';
import 'package:craftsky_app/chat/models/chat_identifier.dart';
import 'package:craftsky_app/chat/models/chat_state.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';

// IT-019 / FR-002 / NFR-003: fixed consumer route, bounded opaque paging.
void main() {
  test('replies and reactions use scoped AppView message operations', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
    final adapter = DioAdapter(dio: dio);
    final repository = ApiChatRepository(dio);
    final id = ChatConversationId.parse('conversation');
    final messageId = ChatMessageId.parse('original');
    final operation = ChatOperationId.parse(
      '00000000-0000-4000-8000-000000000123',
    );
    const original = {
      'id': 'original',
      'kind': 'text',
      'revision': 'r',
      'sentAt': '2026-10-19T12:00:00Z',
      'senderDid': 'did:plc:peer',
      'embedUrl': 'https://bsky.app/profile/did:plc:peer/post/post-key',
    };
    adapter.onPost(
      '/v1/chat/conversations/conversation/messages',
      (server) => server.reply(200, {
        'operationId': operation.value,
        'kind': 'send',
        'state': 'confirmed',
        'messageId': 'response',
        'message': {
          'id': 'response',
          'kind': 'text',
          'revision': 'r2',
          'sentAt': '2026-10-19T12:01:00Z',
          'senderDid': 'did:plc:owner',
          'text': '🧶 profile',
          'links': [
            {'start': 1, 'end': 3, 'url': 'https://invalid.test'},
            {
              'start': 3,
              'end': 10,
              'url': 'https://bsky.app/profile/peer.test',
            },
          ],
          'replyTo': original,
        },
      }),
      data: {
        'operationId': operation.value,
        'text': '🧶 profile',
        'replyTo': {'messageId': 'original'},
      },
    );
    final result = await repository.send(
      id,
      operation,
      '🧶 profile',
      replyTo: messageId,
    );
    expect(result.message?.replyTo?.id, messageId);
    expect(result.message?.replyTo?.embedUrl?.host, 'bsky.app');
    expect(result.message?.links.single.uri.host, 'bsky.app');
    expect(result.message?.links.single.start, 3);

    adapter.onPut(
      '/v1/chat/conversations/conversation/messages/original/reaction',
      (server) => server.reply(200, {
        ...original,
        'reactions': [
          {
            'value': '🧑🏽‍🤝‍🧑🏻',
            'senderDid': 'did:plc:owner',
            'createdAt': '2026-10-19T12:02:00Z',
          },
        ],
      }),
      data: {'value': '🧑🏽‍🤝‍🧑🏻', 'active': true},
    );
    final reaction = await repository.setReaction(
      id,
      messageId,
      value: '🧑🏽‍🤝‍🧑🏻',
      active: true,
    );
    expect(reaction.embedUrl?.host, 'bsky.app');
    expect(reaction.reactions.single.senderDid.value, 'did:plc:owner');
  });

  test('bulk read and shared notification rules use separate routes', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
    final adapter = DioAdapter(dio: dio);
    final repository = ApiChatRepository(dio);
    const requests = ChatNotificationRule(
      include: ChatNotificationAudience.follows,
      push: false,
    );
    adapter.onPut(
      '/v1/chat/read',
      (server) => server.reply(200, {'marked': 4}),
      data: {'status': 'request'},
    );
    await repository.markAllRead(ChatBucket.request);
    adapter.onPut(
      '/v1/chat/notification-preferences',
      (server) => server.reply(200, {
        'chat': {'include': 'all', 'push': true},
        'chatRequest': requests.toMap(),
      }),
      data: {'chatRequest': requests.toMap()},
    );
    final preferences = await repository.setNotificationPreferences(
      chatRequest: requests,
    );
    expect(preferences.chat.push, isTrue);
    expect(preferences.chatRequest.include, ChatNotificationAudience.follows);
    expect(preferences.chatRequest.push, isFalse);
  });

  for (final confirmed in [true, false]) {
    test(
      'DEL-002 fixed delete route requires confirmation=$confirmed',
      () async {
        final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
        var calls = 0;
        DioAdapter(dio: dio).onDelete(
          '/v1/chat/conversations/conversation/messages/own-1',
          (server) {
            calls++;
            server.reply(200, {'deleted': confirmed});
          },
        );
        final result = ApiChatRepository(dio).deleteMessage(
          ChatConversationId.parse('conversation'),
          ChatMessageId.parse('own-1'),
        );
        if (confirmed) {
          await result;
        } else {
          await expectLater(result, throwsFormatException);
        }
        expect(calls, 1);
      },
    );
  }
  test(
    'IT-004 conversation report sends a fixed target without caller evidence',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
      final adapter = DioAdapter(dio: dio);
      final repository = ApiChatRepository(dio);
      final operation = ChatOperationId.parse(
        '00000000-0000-4000-8000-000000000123',
      );
      final conversation = ChatConversationId.parse('conversation');
      var calls = 0;
      adapter.onPost(
        '/v1/chat/reports',
        (server) {
          calls++;
          server.reply(202, {
            'operationId': operation.value,
            'kind': 'report',
            'state': 'uncertain',
          });
        },
        data: {
          'operationId': operation.value,
          'conversationId': conversation.value,
          'subjectType': 'conversation',
          'reasonType': 'com.atproto.moderation.defs#reasonSpam',
          'reason': 'My explanation',
        },
      );
      final receipt = await repository.reportConversation(
        operation,
        conversation,
        'com.atproto.moderation.defs#reasonSpam',
        'My explanation',
      );
      expect(receipt.state, ChatOperationState.uncertain);
      expect(calls, 1);
      await expectLater(
        repository.reportConversation(
          operation,
          conversation,
          'unsupported',
          null,
        ),
        throwsArgumentError,
      );
      expect(calls, 1);
    },
  );
  for (final invalid in ['wrong conversation', 'missing messages']) {
    test('IT-019 combined details rejects $invalid', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
      DioAdapter(dio: dio).onGet(
        '/v1/chat/conversations/conversation/details',
        (server) => server.reply(200, {
          'conversation': {
            'id': invalid == 'wrong conversation' ? 'other' : 'conversation',
            'revision': 'r',
            'status': 'accepted',
            'muted': false,
            'unreadCount': 0,
            'canSend': true,
            'peer': {'did': 'did:plc:peer'},
          },
          if (invalid != 'missing messages')
            'messages': {'items': <Map<String, Object?>>[]},
        }),
      );
      await expectLater(
        ApiChatRepository(dio)
            .details(ChatConversationId.parse('conversation')),
        throwsA(isA<FormatException>()),
      );
    });
  }
  test('IT-002 initial details use one fixed combined read', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
    final adapter = DioAdapter(dio: dio);
    final repository = ApiChatRepository(dio);
    final id = ChatConversationId.parse('conversation');
    adapter.onGet(
      '/v1/chat/conversations/conversation/details',
      (server) => server.reply(200, {
        'conversation': {
          'id': id.value,
          'revision': 'r',
          'status': 'request',
          'muted': false,
          'unreadCount': 1,
          'canSend': false,
          'peer': {'did': 'did:plc:peer', 'handle': 'peer.test'},
        },
        'messages': {'items': <Map<String, Object?>>[]},
      }),
    );
    final details = await repository.details(id);
    expect(details.conversation.id, id);
    expect(details.conversation.bucket, ChatBucket.request);
    expect(details.messages.items, isEmpty);
  });
  test('IT-001 future last-message envelopes do not hide the conversation', () {
    final page = ChatConversationPage.fromMap(const {
      'items': [
        {
          'id': 'conversation',
          'revision': 'r',
          'status': 'accepted',
          'muted': false,
          'unreadCount': 1,
          'canSend': true,
          'peer': {'did': 'did:plc:peer'},
          'lastMessage': {
            'kind': 'unsupported',
            'id': '',
            'revision': '',
            'sentAt': '',
          },
        },
      ],
    });
    expect(page.items.single.id.value, 'conversation');
    expect(page.items.single.lastMessage, isNull);
  });

  test('IT-019 confirmed send requires an authoritative message ID', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
    final adapter = DioAdapter(dio: dio);
    final repository = ApiChatRepository(dio);
    final operation = ChatOperationId.parse(
      '00000000-0000-4000-8000-000000000123',
    );
    adapter.onGet(
      '/v1/chat/operations/${operation.value}',
      (server) => server.reply(200, {
        'operationId': operation.value,
        'kind': 'send',
        'state': 'confirmed',
      }),
    );
    await expectLater(
      repository.receipt(operation),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'status preferences heartbeat report and opaque open use fixed contracts',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
      final adapter = DioAdapter(dio: dio);
      final repository = ApiChatRepository(dio);
      final status = <String, dynamic>{
        'enabled': true,
        'pushEnabled': false,
        'state': 'ready',
        'generation': 2,
        'syncState': 'rateLimited',
        'recoveryCode': 'rateLimited',
        'lastSuccessAt': '2026-10-19T12:00:00Z',
        'capabilities': {
          'canRead': true,
          'canSend': true,
          'canReport': false,
          'canSetPolicy': true,
        },
      };
      adapter.onGet('/v1/chat/status', (server) => server.reply(200, status));
      final connection = await repository.status();
      expect(connection.canReport, isFalse);
      expect(connection.syncState, 'rateLimited');
      expect(connection.recoveryCode, 'rateLimited');
      expect(connection.lastSuccessAt, DateTime.utc(2026, 10, 19, 12));
      expect(connection.degraded().lastSuccessAt, connection.lastSuccessAt);
      adapter.onPut(
        '/v1/chat/connection',
        (server) => server.reply(200, {
          ...status,
          'enabled': false,
          'state': 'disabled',
        }),
        data: {'enabled': false},
      );
      expect((await repository.setConnection(enabled: false)).enabled, isFalse);
      adapter.onGet(
        '/v1/chat/unread-counts',
        (server) => server.reply(200, {'accepted': 100, 'requests': 4}),
      );
      final counts = await repository.unreadCounts();
      expect(counts.acceptedLabel, '99+');
      expect(counts.requestsLabel, '4');
      adapter.onGet(
        '/v1/chat/push-preferences',
        (server) => server.reply(200, {'pushEnabled': false}),
      );
      expect(await repository.pushPreference(), isFalse);
      adapter.onPut(
        '/v1/chat/push-preferences',
        (server) => server.reply(200, {'pushEnabled': true}),
        data: {'pushEnabled': true},
      );
      expect(await repository.setPushPreference(enabled: true), isTrue);
      adapter.onGet(
        '/v1/chat/incoming-policy',
        (server) => server.reply(200, {
          'allowIncoming': 'following',
          'persisted': true,
        }),
      );
      expect(
        (await repository.incomingPolicy()).value,
        ChatIncomingPolicy.following,
      );
      adapter.onPut(
        '/v1/chat/incoming-policy',
        (server) =>
            server.reply(200, {'allowIncoming': 'nobody', 'persisted': true}),
        data: {'allowIncoming': 'nobody'},
      );
      expect(
        (await repository.setIncomingPolicy(ChatIncomingPolicy.nobody))
            .persisted,
        isTrue,
      );
      adapter.onPost(
        '/v1/chat/sync',
        (server) => server.reply(200, {
          'revision': 9,
          'state': 'ready',
          'lastSuccessAt': '2026-10-19T10:00:00Z',
        }),
        data: {'view': 'inbox', 'knownRevision': 8},
      );
      expect(
        (await repository.heartbeat(ChatView.inbox, knownRevision: 8)).revision,
        9,
      );
      final reference = ChatOpenReference.parse(
        '00000000-0000-4000-8000-000000000789',
      );
      final id = ChatConversationId.parse('private-conversation');
      adapter.onGet(
        '/v1/chat/notification-opens/${reference.value}',
        (server) => server.reply(200, {
          'type': 'conversation',
          'conversationId': id.value,
        }),
      );
      expect(await repository.notificationOpen(reference), id);
      final operation = ChatOperationId.parse(
        '00000000-0000-4000-8000-000000000123',
      );
      final message = ChatMessageId.parse('message-1');
      const reason = 'com.atproto.moderation.defs#reasonSpam';
      adapter.onPost(
        '/v1/chat/reports',
        (server) => server.reply(200, {
          'operationId': operation.value,
          'kind': 'report',
          'state': 'confirmed',
        }),
        data: {
          'operationId': operation.value,
          'conversationId': id.value,
          'messageId': message.value,
          'reasonType': reason,
          'reason': 'private-explanation',
        },
      );
      expect(
        (await repository.report(
          operation,
          id,
          message,
          reason,
          'private-explanation',
        )).state,
        ChatOperationState.confirmed,
      );
      adapter.onPost(
        '/v1/chat/authorization',
        (server) => server.reply(200, {
          'authUrl': 'https://pds.test/oauth/authorize?state=private-state',
        }),
        data: {'handoffMode': 'verified_link', 'pushEnabled': false},
      );
      expect(
        (await repository.authorize(
          handoffMode: 'verified_link',
          pushEnabled: false,
        )).scheme,
        'https',
      );
      dio.close(force: true);
    },
  );

  test(
    'fixed conversation operations preserve receipts and explicit watermarks',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
      final adapter = DioAdapter(dio: dio);
      final repository = ApiChatRepository(dio);
      final id = ChatConversationId.parse('private-conversation');
      final message = ChatMessageId.parse('message-1');
      final operation = ChatOperationId.parse(
        '00000000-0000-4000-8000-000000000321',
      );
      const root = '/v1/chat/conversations/private-conversation';
      final conversation = <String, dynamic>{
        'id': id.value,
        'revision': 'rev-1',
        'status': 'accepted',
        'muted': false,
        'unreadCount': 0,
        'canSend': true,
        'peer': {'did': 'did:plc:external-peer'},
      };
      adapter.onGet(root, (server) => server.reply(200, conversation));
      expect((await repository.conversation(id)).id, id);
      adapter.onGet(
        '$root/messages',
        (server) => server.reply(200, {'items': <Object>[]}),
        queryParameters: {'limit': 50},
      );
      expect((await repository.history(id)).items, isEmpty);
      adapter.onPost(
        '$root/messages',
        (server) => server.reply(202, {
          'operationId': operation.value,
          'kind': 'send',
          'state': 'uncertain',
        }),
        data: {'operationId': operation.value, 'text': 'private-text'},
      );
      expect(
        (await repository.send(id, operation, 'private-text')).receipt.state,
        ChatOperationState.uncertain,
      );
      adapter.onGet(
        '/v1/chat/operations/${operation.value}',
        (server) => server.reply(200, {
          'operationId': operation.value,
          'kind': 'send',
          'state': 'confirmed',
          'messageId': message.value,
        }),
      );
      expect((await repository.receipt(operation)).messageId, message);
      adapter.onPut(
        '$root/read',
        (server) => server.reply(200, conversation),
        data: {'messageId': message.value},
      );
      await repository.updateRead(id, message);
      adapter.onPost(
        '$root/accept',
        (server) => server.reply(200, conversation),
      );
      await repository.accept(id);
      adapter.onPut('$root/mute', (server) => server.reply(200, conversation));
      await repository.setMuted(id, muted: true);
      adapter.onDelete(
        '$root/mute',
        (server) => server.reply(200, conversation),
      );
      await repository.setMuted(id, muted: false);
      adapter.onPost(
        '$root/leave',
        (server) => server.reply(200, {'left': true}),
      );
      await repository.leave(id);
      final peer = Did.parse('did:plc:external-peer');
      adapter.onGet(
        '/v1/chat/availability',
        (server) => server.reply(200, {'canChat': false}),
        queryParameters: {'recipientDid': peer.value},
      );
      expect((await repository.availability(peer)).canChat, isFalse);
      adapter.onPost(
        '/v1/chat/conversations',
        (server) => server.reply(200, conversation),
        data: {'recipientDid': peer.value},
      );
      expect((await repository.start(peer)).id, id);
      dio.close(force: true);
    },
  );

  test(
    'inbox uses fixed bucket and retains opaque empty-page continuation',
    () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.test'));
      final adapter = DioAdapter(dio: dio);
      final repository = ApiChatRepository(dio);
      const cursor = '00000000-0000-4000-8000-000000000123';
      adapter.onGet(
        '/v1/chat/conversations',
        (server) => server.reply(200, {
          'items': <Object>[],
          'cursor': cursor,
        }),
        queryParameters: {'status': 'request', 'limit': 50},
      );
      final page = await repository.conversations(bucket: ChatBucket.request);
      expect(page.items, isEmpty);
      expect(page.cursor, ChatCursor.parse(cursor));
      adapter.onGet(
        '/v1/chat/conversations',
        (server) => server.reply(200, {
          'items': [
            {
              'id': 'private-conversation',
              'revision': 'rev-1',
              'status': 'request',
              'muted': true,
              'unreadCount': 7,
              'canSend': false,
              'peer': {
                'did': 'did:plc:external-peer',
                'handle': 'external.test',
              },
            },
          ],
        }),
        queryParameters: {'status': 'request', 'limit': 50, 'cursor': cursor},
      );
      final next = await repository.conversations(
        bucket: ChatBucket.request,
        cursor: page.cursor,
      );
      expect(next.items.single.id.value, 'private-conversation');
      expect(next.items.single.peer.did.value, 'did:plc:external-peer');
      expect(next.items.single.muted, isTrue);
      expect(next.items.single.unreadCount, 7);
      expect(next.cursor, isNull);
      expect('${next.items.single}', isNot(contains('private-conversation')));
      await expectLater(
        repository.conversations(bucket: ChatBucket.accepted, limit: 101),
        throwsArgumentError,
      );
      dio.close(force: true);
    },
  );
}
