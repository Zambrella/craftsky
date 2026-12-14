import { expect, it } from 'vitest';
import { graphemeCount } from '#lib/text.ts';
import {
	blueskyCaptionError,
	blueskyCaptionText,
	blueskyPublicationNotice,
	buildBlueskyFacets,
	seedBlueskyCaption
} from './bluesky';

it('seeds a description at a word boundary within both limits', () => {
	const seed = seedBlueskyCaption(` ${'🧶'.repeat(235)} finished project `);
	expect(seed).toEqual('🧶'.repeat(235));
	expect(graphemeCount(seedBlueskyCaption('🧶'.repeat(300)))).toBe(240);
	expect(
		new TextEncoder().encode(seedBlueskyCaption('👩🏾‍🎨'.repeat(300))).length
	).toBeLessThanOrEqual(3000);
});

it('reserves UTF-8 bytes for the disclosure when seeding a sponsored caption', () => {
	const description = '👩🏾‍🎨'.repeat(300);
	const seed = seedBlueskyCaption(description, true);
	expect(seed).toBe('👩🏾‍🎨'.repeat(199));
	expect(blueskyCaptionError(seed, true)).toBeUndefined();
});

it('validates empty captions and both limits for the final disclosure and text', () => {
	expect(blueskyCaptionError('', false)).toBeUndefined();
	expect(blueskyCaptionText('', true)).toBe('Sponsored');
	expect(blueskyCaptionError('🧶'.repeat(300), false)).toBeUndefined();
	expect(blueskyCaptionError('🧶'.repeat(300), true)).toBeTruthy();
	expect(blueskyCaptionError('👩🏾‍🎨'.repeat(250), false)).toBeTruthy();
});

it('builds facets from the visible disclosure and multibyte text', async () => {
	const text = blueskyCaptionText('🧶 https://example.com', true);
	const [facet] = await buildBlueskyFacets(text, async () => 'did:plc:example');
	expect(text).toBe('Sponsored\n\n🧶 https://example.com');
	expect(facet.index).toEqual({ byteStart: 16, byteEnd: 35 });
});

it('uses a safe authority for link facets without changing the caption', async () => {
	const text = 'https://example{.com https://%66oo.com https://example.com/%ZZ';
	const [facet, ...unexpected] = await buildBlueskyFacets(
		text,
		async () => 'did:plc:example'
	);
	expect(unexpected).toEqual([]);
	expect(facet).toMatchObject({
		index: { byteStart: 21, byteEnd: 38 },
		features: [{ uri: 'https://foo.com/' }]
	});
});

it('keeps distinct terminal notices for the optional Bluesky write', () => {
	expect(blueskyPublicationNotice({ status: 'posted' })).toMatch(
		/Posted to CraftSky and Bluesky/
	);
	expect(blueskyPublicationNotice({ status: 'failed' })).toMatch(
		/Bluesky post failed/
	);
	expect(blueskyPublicationNotice(undefined)).toMatch(/couldn’t be confirmed/);
});
