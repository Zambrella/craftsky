import 'package:craftsky_app/chat/models/chat_identifier.dart';
import 'package:craftsky_app/chat/models/chat_link_target.dart';
import 'package:craftsky_app/chat/models/text_validation.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:flutter/foundation.dart';

enum ChatMessageKind { text, deleted, unsupported }

@immutable
final class ChatMessage {
  const new _({
    required this.id,
    required this.kind,
    required this.revision,
    required this.sentAt,
    this.senderDid,
    this.text,
    this.embedUrl,
    this.replyTo,
    this.reactions = const [],
    this.links = const [],
  });

  factory fromMap(Map<String, dynamic> map) {
    final rawId = map['id'];
    final revision = map['revision'];
    final rawDate = map['sentAt'];
    if (rawId is! String || revision is! String || rawDate is! String) {
      throw const FormatException('Invalid messaging response');
    }
    final date = DateTime.tryParse(rawDate);
    if (date == null || !date.isUtc || revision.length > 512) {
      throw const FormatException('Invalid messaging response');
    }
    final id = ChatMessageId.parse(rawId);
    var kind = ChatMessageKind.unsupported;
    String? text;
    Uri? embedUrl;
    Did? sender;
    if (map['kind'] == 'deleted') {
      kind = ChatMessageKind.deleted;
    } else if (map['kind'] == 'text') {
      final rawText = map['text'];
      final rawSender = map['senderDid'];
      final validText =
          rawText is String && validateMessageText(rawText) == null;
      final embed = ChatLinkTarget.publicEmbedUrl(map['embedUrl']);
      if (rawSender is String && (validText || embed != null)) {
        sender = Did.parse(rawSender);
        text = validText ? rawText : null;
        embedUrl = embed;
        kind = ChatMessageKind.text;
      }
    }
    return ChatMessage._(
      id: id,
      kind: kind,
      revision: revision,
      sentAt: date.toUtc(),
      senderDid: sender,
      text: text,
      links: text == null
          ? const []
          : ChatTextLink.forMessage(text, map['links']),
      embedUrl: embedUrl,
      replyTo: switch (map['replyTo']) {
        final Map<String, dynamic> reply when kind == ChatMessageKind.text =>
          ChatMessageQuote.fromMap(reply),
        _ => null,
      },
      reactions: switch (map['reactions']) {
        final List<Object?> reactions when kind == ChatMessageKind.text =>
          List.unmodifiable([
            for (final value in reactions)
              if (value is Map<String, dynamic>)
                ChatMessageReaction.fromMap(value)
              else
                throw const FormatException('Invalid messaging response'),
          ]),
        _ => const [],
      },
    );
  }

  final ChatMessageId id;
  final ChatMessageKind kind;
  final String revision;
  final DateTime sentAt;
  final Did? senderDid;
  final String? text;
  final Uri? embedUrl;
  final ChatMessageQuote? replyTo;
  final List<ChatMessageReaction> reactions;
  final List<ChatTextLink> links;

  @override
  String toString() => 'ChatMessage(<redacted>)';
}

@immutable
final class ChatMessageQuote {
  const new _({
    required this.id,
    required this.kind,
    this.senderDid,
    this.text,
    this.embedUrl,
  });

  const new deleted(this.id)
    : kind = ChatMessageKind.deleted,
      senderDid = null,
      text = null,
      embedUrl = null;

  factory fromMap(Map<String, dynamic> map) {
    final rawId = map['id'];
    if (rawId is! String) {
      throw const FormatException('Invalid messaging response');
    }
    final id = ChatMessageId.parse(rawId);
    final rawText = map['text'];
    final rawSender = map['senderDid'];
    final embed = ChatLinkTarget.publicEmbedUrl(map['embedUrl']);
    final validText = rawText is String && validateMessageText(rawText) == null;
    if (map['kind'] == 'deleted') return ChatMessageQuote.deleted(id);
    if (map['kind'] == 'text' &&
        rawSender is String &&
        (validText || embed != null)) {
      return ChatMessageQuote._(
        id: id,
        kind: ChatMessageKind.text,
        senderDid: Did.parse(rawSender),
        text: validText ? rawText : null,
        embedUrl: embed,
      );
    }
    return ChatMessageQuote._(id: id, kind: ChatMessageKind.unsupported);
  }

  factory fromMessage(ChatMessage message) => ChatMessageQuote._(
    id: message.id,
    kind: message.kind,
    senderDid: message.senderDid,
    text: message.text,
    embedUrl: message.embedUrl,
  );

  final ChatMessageId id;
  final ChatMessageKind kind;
  final Did? senderDid;
  final String? text;
  final Uri? embedUrl;

  @override
  String toString() => 'ChatMessageQuote(<redacted>)';
}

@immutable
final class ChatMessageReaction {
  const new _(this.value, this.senderDid, this.createdAt);

  factory fromMap(Map<String, dynamic> map) {
    final value = map['value'];
    final sender = map['senderDid'];
    final rawDate = map['createdAt'];
    final date = rawDate is String ? DateTime.tryParse(rawDate) : null;
    if (value is! String ||
        !isValidReaction(value) ||
        sender is! String ||
        date == null ||
        !date.isUtc) {
      throw const FormatException('Invalid messaging response');
    }
    return ChatMessageReaction._(value, Did.parse(sender), date);
  }

  final String value;
  final Did senderDid;
  final DateTime createdAt;

  @override
  String toString() => 'ChatMessageReaction(<redacted>)';
}

@immutable
final class ChatMessagePage {
  new({required List<ChatMessage> items, this.cursor})
    : items = List.unmodifiable(items);

  factory fromMap(Map<String, dynamic> map) {
    final rawItems = map['items'];
    final rawCursor = map['cursor'];
    if (rawItems is! List ||
        rawItems.length > 100 ||
        (rawCursor != null && rawCursor is! String)) {
      throw const FormatException('Invalid messaging response');
    }
    return ChatMessagePage(
      items: [
        for (final item in rawItems)
          if (item is Map<String, dynamic>)
            ChatMessage.fromMap(item)
          else
            throw const FormatException('Invalid messaging response'),
      ],
      cursor: rawCursor == null ? null : ChatCursor.parse(rawCursor as String),
    );
  }

  final List<ChatMessage> items;
  final ChatCursor? cursor;

  @override
  String toString() => 'ChatMessagePage(<redacted>)';
}
