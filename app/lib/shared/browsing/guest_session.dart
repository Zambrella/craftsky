import 'package:flutter_riverpod/flutter_riverpod.dart';

bool isPublicReadingLocation(String path) =>
    path == '/safety' ||
    RegExp(r'^/profiles/did(?::|%3[Aa])[^/]+/collections/[234567a-z]{13}$')
        .hasMatch(path) ||
    path == '/feed' ||
    path == '/projects' ||
    path == '/search' ||
    path == '/search/advanced' ||
    RegExp(r'^/search/tags/[^/]+$').hasMatch(path) ||
    RegExp(r'^/profiles/(?!me$|recent$)[^/]+$').hasMatch(path) ||
    RegExp(r'^/posts/[^/]+/[^/]+(?:/(?:likes|reposts|quotes))?$')
        .hasMatch(path) ||
    RegExp(r'^/events/[^/]+/[^/]+$').hasMatch(path);

/// Process lifetime, independent of account-bound caches. No credentials/state
/// from a member are stored here and no attempted mutation is ever replayed.
final class GuestSession {
  bool explored = false;
  String returnTo = '/feed';
  bool shouldPrompt(String path) =>
      !explored && (path == '/feed' || path == '/projects');
  void explore() => explored = true;
  String consumeReturnTo() {
    final destination = returnTo;
    returnTo = '/feed';
    return destination;
  }

  String? _requestedEntry;
  String? _confirmedEntry;
  void cancelEntry() {
    _requestedEntry = null;
    _confirmedEntry = null;
  }

  void confirmEntry() {
    _confirmedEntry = _requestedEntry;
    _requestedEntry = null;
  }

  bool consumeEntry(String slug) {
    final matches = _confirmedEntry == slug;
    _confirmedEntry = null;
    return matches;
  }

  void prepareSignIn(String location, {String? enter}) {
    cancelEntry();
    final uri = Uri.tryParse(location);
    returnTo =
        uri != null &&
            !uri.hasScheme &&
            !uri.hasAuthority &&
            !uri.hasFragment &&
            isPublicReadingLocation(uri.path) &&
            (uri.path == '/feed' && uri.queryParameters.containsKey('challenge')
                ? uri.queryParameters.length == 1 &&
                      uri.queryParametersAll['challenge']!.length == 1 &&
                      RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$')
                          .hasMatch(uri.queryParameters['challenge']!)
                : uri.path == '/search/advanced'
                ? uri.queryParameters.keys.every((key) => key == 'criteria')
                : uri.queryParameters.keys.every(
                    const {
                      'q',
                      'tab',
                      'craft',
                      'showComments',
                      'initialImageCid',
                    }.contains,
                  ))
        ? uri.toString()
        : '/feed';
    if (enter != null && returnTo == '/feed?challenge=$enter') {
      _requestedEntry = enter;
    }
  }
}

final guestSessionProvider = Provider<GuestSession>((ref) => GuestSession());

class GuestPromptOpen extends Notifier<bool> {
  @override
  bool build() => false;
  void open() => state = true;
  void close() {
    if (ref.mounted) state = false;
  }
}

final guestPromptOpenProvider = NotifierProvider<GuestPromptOpen, bool>(
  GuestPromptOpen.new,
);
