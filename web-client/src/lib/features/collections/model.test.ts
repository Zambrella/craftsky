import { it, expect } from 'vitest';
import { guestRoute, authenticatedRoute } from '../../routes';
import { collectionPath, exactPhoto, move } from './model';
it('opens one stable link for either audience after a rename', () => {
	const path = collectionPath({ did: 'did:plc:alice', rkey: '3kabcde234567' });
	expect(path).toBe('/profiles/did%3Aplc%3Aalice/collections/3kabcde234567');
	expect(guestRoute(path) && authenticatedRoute(path)).toBe(true);
});
it('keeps unavailable entries when moving a project', () => {
	expect(move(['a', 'unavailable', 'b'], 2, 0)).toEqual([
		'b',
		'a',
		'unavailable'
	]);
});
it('does not crop an unrelated replacement or video poster', () => {
	const photo = { source: 'old', image: 'cid' };
	const img = {
		source: 'old',
		image: { cid: 'cid', thumb: 'a', fullsize: 'b', alt: '' }
	};
	expect(exactPhoto([{ ...img, source: 'new' }], photo)).toBeUndefined();
	expect(exactPhoto([{ ...img, video: true }], photo)).toBeUndefined();
	expect(exactPhoto([img], photo)).toEqual(img);
});
