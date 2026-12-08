import 'package:craftsky_app/projects/models/project_named_links.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'UT-014 an explicit project link keeps an unsupported sibling facet',
    () {
      const url = 'https://app.craftsky.social/posts/did:plc:alice/mitten';
      const unknown = {
        r'$type': 'example.com.facet#extension',
        'value': 'keep',
      };
      final changed = updateNamedProjectFacets(
        text: '#mitten',
        stored: const [
          {
            'index': {'byteStart': 0, 'byteEnd': 7},
            'features': [
              {r'$type': 'app.bsky.richtext.facet#tag', 'tag': 'mitten'},
              unknown,
            ],
          },
        ],
        links: const [(start: 0, end: 7, url: url)],
      );
      expect(
        changed.expand((facet) => facet['features'] as List),
        unorderedEquals([
          {r'$type': 'app.bsky.richtext.facet#link', 'uri': url},
          unknown,
        ]),
      );
    },
  );

  test('UT-003 recognizes the same canonical permalink shapes as AppView', () {
    const path = '/posts/did:plc:alice/3abc';
    final post = projectPostAddressFromPermalink(
      'https://app.craftsky.social$path',
    );
    expect(post, isNotNull);
    expect(
      projectPostAddressFromPermalink(
        'HTTPS://APP.CRAFTSKY.SOCIAL:443/posts/did%3Aplc%3Aalice/3abc',
      ),
      post,
    );
    for (final url in [
      'https://%61pp.craftsky.social$path',
      'https://app.craftsky.social:0443$path',
      'https://@app.craftsky.social$path',
      'https://app.craftsky.social/a/../posts/did:plc:alice/3abc',
      'https://app.craftsky.social/posts/did:plc:alice/3%3Fabc',
      'https://app.craftsky.social/posts/did:plc:alice%2F3abc',
    ]) {
      expect(projectPostAddressFromPermalink(url), isNull, reason: url);
    }
  });

  test('uses AppView thumbnail and preserves the exact older post address', () {
    final target = ProjectTarget.fromMap(const {
      'postRef': {
        'uri': 'at://did:plc:alice/social.craftsky.feed.post/earlier',
        'did': 'did:plc:alice',
        'rkey': 'earlier',
      },
      'makeUri': 'at://did:plc:alice/social.craftsky.feed.post/root',
      'displayName': 'Birch socks',
      'status': 'social.craftsky.feed.defs#wip',
      'thumbnail': {
        'thumb': 'https://example.test/thumb.jpg',
        'fullsize': 'https://example.test/full.jpg',
      },
    });
    expect(target.thumbnailUrl, 'https://example.test/thumb.jpg');
    final url = projectPostPermalink(target.post);
    expect(url, 'https://app.craftsky.social/posts/did:plc:alice/earlier');
    expect(projectPostAddressFromPermalink(url), target.post);
    expect(projectPostAddressFromPermalink('$url?other=1'), isNull);
  });
}
