import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:craftsky_app/projects/composer/project_bluesky_caption.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AT-003 seeds an editable excerpt without splitting a word', () {
    final description = '${'knit ' * 47}stitch';

    expect(seedProjectBlueskyCaption(description), ('knit ' * 47).trim());
    expect(seedProjectBlueskyCaption(''), '');
    expect(seedProjectBlueskyCaption('a short project'), 'a short project');
  });

  test('UT-001 bounds the seed and final caption by Unicode bytes', () {
    const family = '👨‍👩‍👧‍👦';
    final seeded = seedProjectBlueskyCaption(family * 121);

    expect(seeded.characters.length, 120);
    expect(utf8.encode(seeded).length, 3000);
    expect(projectBlueskyCaptionLimit.accepts(family * 121), isFalse);
    expect(projectBlueskyCaptionLimit.accepts('a' * 301), isFalse);
    expect(projectBlueskyCaptionLimit.accepts(''), isTrue);
    final sponsorSeed = seedProjectBlueskyCaption(
      family * 121,
      sponsored: true,
    );
    expect(sponsorSeed.characters.length, 119);
    expect(
      projectBlueskyCaptionLimit.accepts(
        finalProjectBlueskyCaption(sponsorSeed, sponsored: true),
      ),
      isTrue,
    );
  });

  test('AT-008 counts the final visible sponsorship disclosure', () {
    expect(finalProjectBlueskyCaption('', sponsored: true), 'Sponsored');
    expect(finalProjectBlueskyCaption(' \n ', sponsored: true), 'Sponsored');
    expect(finalProjectBlueskyCaption('\n    🧶  ', sponsored: false), '🧶');
    expect(
      finalProjectBlueskyCaption('My project', sponsored: true),
      'Sponsored\n\nMy project',
    );
    expect(
      projectBlueskyCaptionLimit.accepts(
        finalProjectBlueskyCaption('a' * 300, sponsored: true),
      ),
      isFalse,
    );
  });

  test('bounds card metadata without splitting graphemes', () {
    const family = '👨‍👩‍👧‍👦';
    expect(projectBlueskyCardTitle(' 🧶 '), '🧶');
    expect(projectBlueskyCardTitle('a' * 201), 'a' * 200);
    expect(projectBlueskyCardTitle(family * 81), family * 80);
    expect(projectBlueskyCardDescription('b' * 301), 'b' * 300);
    expect(projectBlueskyCardDescription(family * 121), family * 120);
  });

  test('Bluesky link facets keep offsets and use valid destinations', () {
    Map<String, dynamic> link(String url, int start) => {
      'index': {'byteStart': start, 'byteEnd': start + url.length},
      'features': [
        {r'$type': 'app.bsky.richtext.facet#link', 'uri': url},
      ],
    };

    final facets = blueskyCaptionFacets([
      link('https://other.test/%ZZ', 0),
      link('https://other{.test', 24),
      link('https://%66oo.test', 45),
    ]);

    expect(facets, [
      {
        'index': {'byteStart': 45, 'byteEnd': 63},
        'features': [
          {r'$type': 'app.bsky.richtext.facet#link', 'uri': 'https://foo.test'},
        ],
      },
    ]);
  });
}
