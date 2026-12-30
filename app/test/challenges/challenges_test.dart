import 'package:craftsky_app/challenges/challenges.dart';
import 'package:craftsky_app/home/models/home_feed_definition.dart';
import 'package:craftsky_app/home/models/home_feed_preferences.dart';
import 'package:craftsky_app/shared/browsing/guest_session.dart';
import 'package:craftsky_app/shared/browsing/public_read_transport.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only explicit confirmed sign-in can resume once', () {
    final session = GuestSession();
    const path = '/feed?challenge=stitch';
    session
      ..prepareSignIn(path)
      ..confirmEntry();
    expect(session.consumeEntry('stitch'), isFalse);
    session
      ..prepareSignIn(path, enter: 'stitch')
      ..cancelEntry()
      ..confirmEntry();
    expect(session.consumeEntry('stitch'), isFalse);
    session
      ..prepareSignIn(path, enter: 'stitch')
      ..confirmEntry();
    expect(session.consumeEntry('stitch'), isTrue);
    expect(session.consumeEntry('stitch'), isFalse);
  });
  test('exact project criteria', () {
    expect(challengeCriteria('Stitch2027'), {
      'v': 1,
      'postType': 'projects',
      'hashtags': ['Stitch2027'],
      'sort': 'chronological',
    });
  });
  test('empty group falls back without saving', () {
    expect(
      expandChallenges(const [HomeFeedDefinition.challenges()], []).single.id,
      'following',
    );
  });
  test('guest discovery', () {
    expect(
      PublicReadRequest.resolve('/v1/challenges', 'GET', {}).path,
      '/v1/public/challenges',
    );
  });
  test('stable group follows extended network in an existing layout', () {
    const prefs = HomeFeedPreferences(
      feedOrder: ['extended-network', 'following'],
    );
    final visible = prefs.arrange(const [
      HomeFeedDefinition.following(),
      HomeFeedDefinition.extendedNetwork(),
      HomeFeedDefinition.challenges(),
    ]).visible;
    expect(visible.map((f) => f.id), [
      'extended-network',
      'challenges',
      'following',
    ]);
  });
}
