import type { Collection, Tile } from './model';
export function collectionImageName(title: string) {
	const clean = title
		.replace(/[<>:"/\\|?*\p{Cc}\u202a-\u202e\u2066-\u2069]/gu, '')
		.replace(/\s+/g, ' ')
		.trim()
		.replace(/\.png$/i, '');
	const encoder = new TextEncoder();
	let remaining = 240;
	let stem = '';
	for (const character of clean) {
		remaining -= encoder.encode(character).length;
		if (remaining < 0) break;
		stem += character;
	}
	const name = stem.replace(/^[. ]+|[. ]+$/g, '');
	if (!name) return 'CraftSky-collection.png';
	const reserved = /^(con|prn|aux|nul|com[1-9¹²³]|lpt[1-9¹²³]) *(\.|$)/i;
	return (reserved.test(name) ? '_' : '') + name + '.png';
}
export const footerHeight = 195;
export function layout(n: number, width: number, height: number) {
	if (n < 1 || n > 4) throw new RangeError();
	const area = height - footerHeight;
	const strip = n === 1 ? 0 : height === 1920 ? 402 : 303;
	const hero = area - strip;
	return [
		{ x: 0, y: 0, w: width, h: hero },
		...Array.from({ length: n - 1 }, (_, i) => {
			const gap = 8;
			const w = (width - n * gap) / (n - 1);
			return { x: gap + i * (w + gap), y: hero + gap, w, h: strip - 2 * gap };
		})
	];
}
export function stillEligible(
	original: Collection,
	current: Collection,
	owner: string,
	selected: Tile[]
) {
	return (
		!!current.record &&
		!!current.cid &&
		current.did === owner &&
		current.did === original.did &&
		current.rkey === original.rkey &&
		current.cid === original.cid &&
		selected.length > 0 &&
		selected.length <= 4 &&
		new Set(selected.map((t) => t.makeUri)).size === selected.length &&
		selected.every(
			(tile) =>
				tile.media &&
				current.items?.some(
					(t) =>
						t.makeUri === tile.makeUri &&
						t.media &&
						t.media.source === tile.media?.source &&
						t.media.image.cid === tile.media.image.cid
				)
		)
	);
}
