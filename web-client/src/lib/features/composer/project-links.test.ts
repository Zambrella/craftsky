import { expect, it } from 'vitest';
import {
	canonicalProjectPost,
	projectFacetTargets,
	restoreProjectLinks,
	shiftProjectLinks,
	projectLinkFacets
} from '#lib/project-links.ts';

const url = 'https://app.craftsky.social/posts/did%3Aplc%3Aalice/3aaaaaaaaaaa2';

it('preserves exact canonical links and rejects other origins, query strings and ambiguous paths', () => {
	expect(canonicalProjectPost(url)).toEqual({
		did: 'did:plc:alice',
		rkey: '3aaaaaaaaaaa2'
	});
	expect(
		canonicalProjectPost(
			url.replace('app.craftsky.social/', 'APP.craftsky.social:443/')
		)
	).toEqual({ did: 'did:plc:alice', rkey: '3aaaaaaaaaaa2' });
	for (const invalid of [
		url + '?focus=test',
		url + '#',
		url + '/more',
		url.replace('app.craftsky.social', 'app.craftsky.social.evil.test'),
		url.replace('social/', 'social:4433/'),
		url.replace('app.', '%61pp.'),
		url.replace('social/', 'social:0443/'),
		url.replace('alice/', 'alice%3A/'),
		url.replace('posts/', 'posts/%2F')
	]) {
		expect(canonicalProjectPost(invalid)).toBeUndefined();
	}
});

it('counts only exact destinations on valid UTF-8 ranges of the facets to publish', () => {
	const text = '🧶 scarf hat';
	const facet = (byteStart: number, byteEnd: number, uri: string) => ({
		index: { byteStart, byteEnd },
		features: [{ $type: 'app.bsky.richtext.facet#link', uri }]
	});
	const targets = projectFacetTargets(text, [
		facet(5, 10, url),
		facet(11, 14, url.replaceAll('%3A', ':')),
		facet(1, 4, url.replace(/3a+2$/, 'other')),
		facet(11, 14, url + '#partial')
	]);
	expect([...targets.values()]).toEqual([
		{ did: 'did:plc:alice', rkey: '3aaaaaaaaaaa2' }
	]);
});

it('round trips named UTF-8 links and shifts only intact spans across edits', () => {
	const text = '🧶 café mittens after';
	const links = [{ start: 3, end: 15, label: 'café mittens', url }];
	const facets = projectLinkFacets(text, links);
	expect(facets[0].index).toEqual({ byteStart: 5, byteEnd: 18 });
	expect(restoreProjectLinks(text, facets)).toEqual(links);
	expect(shiftProjectLinks(text, 'Hi ' + text, links)).toEqual([
		{ ...links[0], start: 6, end: 18 }
	]);
	expect(
		shiftProjectLinks(text, text.replace('mittens', 'scarf'), links)
	).toEqual([]);
	expect(
		restoreProjectLinks(url, [
			{ ...facets[0], index: { byteStart: 0, byteEnd: url.length } }
		])
	).toEqual([]);
});

it('shifts an intact named link when the editor inserts its first character before it', () => {
	const link = { start: 0, end: 5, label: 'Scarf', url };
	const text = 'Scarf done';
	const updated = 'SScarf done';
	const links = shiftProjectLinks(text, updated, [link], { start: 0, end: 0 });
	expect(links).toEqual([{ ...link, start: 1, end: 6 }]);
	expect(projectLinkFacets(updated, links)[0]?.index).toEqual({
		byteStart: 1,
		byteEnd: 6
	});
	expect(
		shiftProjectLinks(text, updated, [link], { start: 1, end: 1 })
	).toEqual([]);
});
