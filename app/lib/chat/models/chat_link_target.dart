import 'package:craftsky_app/feed/models/post_uri.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';

enum ChatLinkKind { post, profile, event }

/// A display-only candidate. Never authorizes a content read or message write.
final class ChatLinkTarget {
  const new _({required this.kind, required this.did, this.rkey, this.focus});
  const new post({required this.did, required this.rkey, this.focus})
    : kind = ChatLinkKind.post;
  const new profile({required this.did})
    : kind = ChatLinkKind.profile,
      rkey = null,
      focus = null;
  const new event({required this.did, required this.rkey})
    : kind = ChatLinkKind.event,
      focus = null;
  final ChatLinkKind kind;
  final Did did;
  final RecordKey? rkey;
  final AtUri? focus;

  static final _httpLinks = RegExp(
    r'''https?://[^\s<>"\x00-\x20]+''',
    caseSensitive: false,
  );
  static Iterable<ChatTextLink> textLinksIn(String text) sync* {
    for (final match in _httpLinks.allMatches(text)) {
      final raw = match.group(0)!.replaceFirst(RegExp(r'[.,;!\)\]\}]+$'), '');
      final uri = Uri.tryParse(raw);
      if (uri != null && uri.host.isNotEmpty && uri.userInfo.isEmpty) {
        yield ChatTextLink(
          start: match.start,
          end: match.start + raw.length,
          uri: uri,
        );
      }
    }
  }

  static Iterable<Uri> linksIn(String text) =>
      textLinksIn(text).map((link) => link.uri);
  static ChatLinkTarget? firstIn(String text) {
    for (final uri in linksIn(text)) {
      final target = fromUri(uri);
      if (target != null) return target;
    }
    return null;
  }

  static Uri? publicEmbedUrl(Object? value) {
    if (value is! String || value.length > 2048) return null;
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    if (fromUri(uri) != null) return uri;
    if (uri.scheme != 'https' ||
        uri.host != 'bsky.app' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final parts = uri.pathSegments;
    final (String did, String? key) = switch (parts) {
      ['profile', final did] => (did, null),
      ['profile', final did, 'post' || 'feed' || 'lists', final key] => (
        did,
        key,
      ),
      ['starter-pack', final did, final key] => (did, key),
      _ => ('', null),
    };
    try {
      Did.parse(did);
      if (key != null) RecordKey.parse(key);
      return uri;
    } on Object {
      return null;
    }
  }

  static ChatLinkTarget? fromUri(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.host != 'app.craftsky.social' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      return null;
    }
    try {
      final parts = uri.pathSegments;
      if (parts.any((part) => part == '.' || part == '..')) return null;
      if (parts.length == 2 && parts[0] == 'profiles' && !uri.hasQuery) {
        return ChatLinkTarget._(
          kind: ChatLinkKind.profile,
          did: Did.parse(parts[1]),
        );
      }
      if (parts.length == 3 && (parts[0] == 'posts' || parts[0] == 'events')) {
        final kind = parts[0] == 'posts'
            ? ChatLinkKind.post
            : ChatLinkKind.event;
        AtUri? focus;
        if (uri.hasQuery) {
          if (kind != ChatLinkKind.post ||
              uri.queryParametersAll.length != 1 ||
              uri.queryParametersAll['focus']?.length != 1) {
            return null;
          }
          focus = AtUri.parse(uri.queryParameters['focus']!);
          if (parseCraftskyPostUri(focus) == null) return null;
        }
        return ChatLinkTarget._(
          kind: kind,
          did: Did.parse(parts[1]),
          rkey: RecordKey.parse(parts[2]),
          focus: focus,
        );
      }
    } on Object {
      return null;
    }
    return null;
  }

  @override
  String toString() => 'ChatLinkTarget(<redacted>)';
}

final class ChatTextLink {
  const new({required this.start, required this.end, required this.uri});

  static List<ChatTextLink> forMessage(String text, Object? rawLinks) {
    final facets = <ChatTextLink>[];
    if (rawLinks is List<Object?> && rawLinks.length <= 1000) {
      for (final raw in rawLinks) {
        if (raw is! Map<String, dynamic>) continue;
        final start = raw['start'];
        final end = raw['end'];
        final url = raw['url'];
        if (start is! int ||
            end is! int ||
            start < 0 ||
            end > text.length ||
            start >= end ||
            !_isCodePointBoundary(text, start) ||
            !_isCodePointBoundary(text, end) ||
            url is! String ||
            url.length > 2048) {
          continue;
        }
        final uri = Uri.tryParse(url);
        if (uri == null ||
            (uri.scheme != 'https' && uri.scheme != 'http') ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty) {
          continue;
        }
        facets.add(ChatTextLink(start: start, end: end, uri: uri));
      }
    }
    final accepted = <ChatTextLink>[];
    for (final link in [...facets, ...ChatLinkTarget.textLinksIn(text)]) {
      if (!accepted.any(
        (previous) => link.start < previous.end && previous.start < link.end,
      )) {
        accepted.add(link);
      }
    }
    accepted.sort((a, b) => a.start.compareTo(b.start));
    return List.unmodifiable(accepted);
  }

  static bool _isCodePointBoundary(String text, int offset) =>
      offset == text.length || (text.codeUnitAt(offset) & 0xfc00) != 0xdc00;

  final int start;
  final int end;
  final Uri uri;
  @override
  String toString() => 'ChatTextLink(<redacted>)';
}
