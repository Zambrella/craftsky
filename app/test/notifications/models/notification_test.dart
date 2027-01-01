import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/notifications/models/craftsky_notification.dart';
import 'package:craftsky_app/notifications/models/notification_category.dart';
import 'package:craftsky_app/notifications/models/notification_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(initializeMappers);

  Map<String, dynamic> actor([String did = 'did:plc:alice']) => {
    'did': did,
    'handle': 'alice.craftsky.social',
    'displayName': 'Alice',
    'avatarCid': 'bafyavatar',
  };

  Map<String, dynamic> post() => {
    'uri': 'at://did:plc:viewer/social.craftsky.feed.post/root',
    'cid': 'bafypost',
    'rkey': 'root',
    'text': 'viewer post',
    'tags': <String>[],
    'likeCount': 1,
    'repostCount': 2,
    'replyCount': 3,
    'viewerHasLiked': false,
    'viewerHasReposted': false,
    'viewerHasSaved': false,
    'sponsored': false,
    'viewerHasReplied': false,
    'createdAt': '2026-05-28T12:00:00Z',
    'indexedAt': '2026-05-28T12:00:01Z',
    'author': {'did': 'did:plc:viewer', 'handle': 'viewer.craftsky.social'},
  };

  Map<String, dynamic> base(String type, String rkey) => {
    'uri': 'at://did:plc:alice/social.craftsky.feed.$type/$rkey',
    'cid': 'bafy$rkey',
    'rkey': rkey,
    'type': type,
    'actor': actor(),
    'createdAt': '2026-05-28T13:00:00Z',
    'indexedAt': '2026-05-28T13:00:01Z',
  };

  test('a missing reply subject leaves the rest of the page readable', () {
    final page = NotificationPage.fromMap({
      'items': [base('reply', 'gone'), base('follow', 'next')],
    });
    expect(page.items.first, isA<UnavailableNotification>());
    expect(page.items.last, isA<FollowNotification>());
  });

  test('decodes newness for social, unavailable, actor and system rows', () {
    final maps = [
      base('follow', 'follow1'),
      {...base('like', 'like1'), 'subjectPost': post()},
      {...base('quote', 'quote1'), 'subjectPost': post()},
      {...base('like', 'unavailable'), 'contentAvailable': false},
      {...base('instagramMatch', 'match1'), 'id': 'match1'},
      {
        'id': 'system',
        'type': 'moderation',
        'createdAt': '2026-05-28T13:00:00Z',
        'indexedAt': '2026-05-28T13:00:01Z',
      },
      {
        'id': 'unknown',
        'type': 'unknown',
        'createdAt': '2026-05-28T13:00:00Z',
        'indexedAt': '2026-05-28T13:00:01Z',
      },
    ];
    for (final map in maps) {
      expect(
        CraftskyNotification.fromMap({...map, 'isNew': true}).isNew,
        isTrue,
      );
      expect(
        CraftskyNotification.fromMap({...map, 'isNew': false}).isNew,
        isFalse,
      );
      expect(CraftskyNotification.fromMap(map).isNew, isFalse);
    }
  });

  test('decodes mixed notification item types and opaque cursor', () {
    final page = NotificationPage.fromMap({
      'cursor': 'opaque-next',
      'items': [
        base('follow', 'follow1'),
        {...base('like', 'like1'), 'subjectPost': post()},
        {...base('repost', 'repost1'), 'subjectPost': post()},
        {
          ...base('reply', 'reply1'),
          'uri': 'at://did:plc:alice/social.craftsky.feed.post/reply1',
          'subjectPost': post(),
          'reply': {
            'uri': 'at://did:plc:alice/social.craftsky.feed.post/reply1',
            'cid': 'bafyreply1',
            'rkey': 'reply1',
          },
        },
        {
          ...base('mention', 'mention1'),
          'uri': 'at://did:plc:alice/social.craftsky.feed.post/mention1',
          'subjectPost': post(),
        },
      ],
    });

    expect(page.cursor, 'opaque-next');
    expect(page.items, hasLength(5));
    expect(page.items[0], isA<FollowNotification>());
    expect(page.items[1], isA<LikeNotification>());
    expect(page.items[2], isA<RepostNotification>());
    expect(page.items[3], isA<ReplyNotification>());
    expect(page.items[4], isA<MentionNotification>());
    expect(
      (page.items[0] as SocialNotification).actor.displayLabel(
        'Handle unavailable',
      ),
      'Alice',
    );
    expect((page.items[1] as LikeNotification).subjectPost.text, 'viewer post');
    expect(
      (page.items[3] as ReplyNotification).reply!.rkey.toString(),
      'reply1',
    );
    expect(
      (page.items[4] as MentionNotification).subjectPost.text,
      'viewer post',
    );
  });

  test('UT-005 / AT-006 decodes seven types, unknown, and tombstones', () {
    final availablePost = post();
    final items = <Map<String, dynamic>>[
      {...base('follow', 'follow'), 'id': 'id-follow'},
      {...base('like', 'like'), 'id': 'id-like', 'subjectPost': availablePost},
      {
        ...base('repost', 'repost'),
        'id': 'id-repost',
        'subjectPost': availablePost,
      },
      {
        ...base('reply', 'reply'),
        'id': 'id-reply',
        'subjectPost': availablePost,
      },
      {
        ...base('mention', 'mention'),
        'id': 'id-mention',
        'subjectPost': availablePost,
      },
      {
        ...base('quote', 'quote'),
        'id': 'id-quote',
        'subjectPost': availablePost,
      },
      {...base('everythingElse', 'other'), 'id': 'id-other'},
      {...base('futureCategory', 'future'), 'id': 'id-future'},
      {
        ...base('like', 'gone'),
        'id': 'id-gone',
        'contentAvailable': false,
        'actor': {'available': false},
      },
    ];

    final decoded = items.map(CraftskyNotification.fromMap).toList();

    expect(
      decoded.map((item) => item.type),
      [
        NotificationCategory.follow,
        NotificationCategory.like,
        NotificationCategory.repost,
        NotificationCategory.reply,
        NotificationCategory.mention,
        NotificationCategory.quote,
        NotificationCategory.everythingElse,
        NotificationCategory.unknown,
        NotificationCategory.like,
      ],
    );
    expect(decoded.map((item) => item.id), contains('id-quote'));
    expect(decoded[7], isA<GenericNotification>());
    expect(decoded[8], isA<UnavailableNotification>());
  });

  test('nested AppView values use generated mapping and copyWith', () {
    final decodedActor = NotificationActor.fromMap(actor());
    final renamedActor = decodedActor.copyWith(displayName: 'Alicia');
    final reply = NotificationReplyRefMapper.fromMap({
      'uri': 'at://did:plc:alice/social.craftsky.feed.post/reply1',
      'cid': 'bafyreply1',
      'rkey': 'reply1',
    });

    expect(renamedActor.displayName, 'Alicia');
    expect(reply.rkey.toString(), 'reply1');
    expect(
      reply.toMap(),
      containsPair(
        'uri',
        'at://did:plc:alice/social.craftsky.feed.post/reply1',
      ),
    );
  });

  test('IT-031 decodes Instagram match rows as actor notifications', () {
    final notification = CraftskyNotification.fromMap({
      'id': '00000000-0000-0000-0000-000000000321',
      'type': 'instagramMatch',
      'actor': {...actor(), 'viewerIsFollowing': true},
      'createdAt': '2026-07-19T12:00:00Z',
      'indexedAt': '2026-07-19T12:04:00Z',
    });

    expect(notification, isA<InstagramMatchNotification>());
    expect(notification, isNot(isA<SocialNotification>()));
    expect(notification.id, '00000000-0000-0000-0000-000000000321');
    expect(notification.type, NotificationCategory.instagramMatch);
    expect(
      (notification as InstagramMatchNotification).actor.did,
      'did:plc:alice',
    );
  });

  test('decodes moderation rows with their case reference', () {
    final notification = CraftskyNotification.fromMap({
      'id': '00000000-0000-4000-8000-000000000323',
      'type': 'moderation',
      'caseReference': 'MOD-550e8400-e29b-41d4-a716-446655440000',
      'createdAt': '2026-09-11T12:00:00Z',
      'indexedAt': '2026-09-11T12:00:01Z',
    });

    expect(notification, isA<ModerationNotification>());
    expect(notification.type, NotificationCategory.moderation);
    expect(
      (notification as ModerationNotification).caseReference.value,
      'MOD-550e8400-e29b-41d4-a716-446655440000',
    );
  });

  test('keeps malformed moderation rows visible but inert', () {
    final notification = CraftskyNotification.fromMap({
      'id': '00000000-0000-4000-8000-000000000324',
      'type': 'moderation',
      'caseReference': 'invalid',
      'createdAt': '2026-09-11T12:00:00Z',
      'indexedAt': '2026-09-11T12:00:01Z',
    });

    expect(notification, isA<GenericSystemNotification>());
    expect(notification.type, NotificationCategory.moderation);
  });

  test(
    'UT-012 keeps unknown and malformed system variants actorless and inert',
    () {
      Map<String, dynamic> system(String type, Object? payload) => {
        'id': '00000000-0000-0000-0000-000000000322',
        'type': type,
        'createdAt': '2026-07-19T12:00:00Z',
        'indexedAt': '2026-07-19T12:04:00Z',
        'system': payload,
      };

      final unknown = CraftskyNotification.fromMap(
        system('futureSystemType', {'privateFutureFact': 'ignored'}),
      );
      final malformed = CraftskyNotification.fromMap(
        system('instagramMatch', {'count': 0, 'countCapped': false}),
      );
      final unknownActorless = CraftskyNotification.fromMap(
        system('futureActorlessType', null),
      );

      for (final notification in [unknown, malformed, unknownActorless]) {
        expect(notification, isA<GenericSystemNotification>());
        expect(notification, isNot(isA<SocialNotification>()));
      }
    },
  );

  test('AT-006 decodes notification-actor viewer relationship state', () {
    final decoded = NotificationActor.fromMap({
      ...actor(),
      'muted': false,
      'blocking': true,
      'blockedBy': false,
    });

    expect(decoded.muted, isFalse);
    expect(decoded.blocking, isTrue);
    expect(decoded.blockedBy, isFalse);
    expect(decoded.hasViewerState, isTrue);
  });
}
