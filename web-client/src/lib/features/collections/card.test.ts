import { expect, it } from 'vitest';
import { collectionImageName, layout, stillEligible } from './card';
import type { Collection, Tile } from './model';
it('makes portable PNG names from collection titles', () => {
	expect(collectionImageName('  Café: Spring / Summer? 🧶  ')).toBe(
		'Café Spring Summer 🧶.png'
	);
	expect(collectionImageName('..\\*.PNG')).toBe('CraftSky-collection.png');
	expect(collectionImageName('CON')).toBe('_CON.png');
	expect(collectionImageName('Knits.png')).toBe('Knits.png');
	expect(collectionImageName('🧶'.repeat(100))).toBe('🧶'.repeat(60) + '.png');
});
it('keeps equal gaps around supporting photos in both formats', () => {
	for (const height of [1350, 1920])
		for (const n of [1, 2, 3, 4]) {
			const cells = layout(n, 1080, height);
			expect(cells).toHaveLength(n);
			expect(cells[0].w).toBe(1080);
			const bottom = height - 195;
			if (n === 1) {
				expect(cells[0].h).toBe(bottom);
				continue;
			}
			let right = 0;
			for (const tile of cells.slice(1)) {
				expect(tile.x - right).toBeCloseTo(8);
				expect(tile.y - cells[0].h).toBe(8);
				expect(bottom - tile.y - tile.h).toBe(8);
				expect(tile.w).toBe(cells[1].w);
				expect(tile.h).toBeLessThan(cells[0].h);
				right = tile.x + tile.w;
			}
			expect(1080 - right).toBeCloseTo(8);
		}
});
it('refuses stale, hidden and foreign selections even when the collection CID matches', () => {
	const a = {
		makeUri: 'a',
		media: { source: 'p', image: { cid: 'b' } }
	} as Tile;
	const old = {
		did: 'd',
		rkey: 'k',
		cid: 'c',
		name: 'Knits',
		count: 1,
		x: 0,
		y: 0,
		record: { name: 'Knits', position: 0, items: [] },
		items: [a]
	} as Collection;
	expect(stillEligible(old, old, 'd', [a])).toBe(true);
	expect(stillEligible(old, old, 'e', [a])).toBe(false);
	expect(stillEligible(old, { ...old, items: [] }, 'd', [a])).toBe(false);
	expect(stillEligible(old, { ...old, cid: 'x' }, 'd', [a])).toBe(false);
});
