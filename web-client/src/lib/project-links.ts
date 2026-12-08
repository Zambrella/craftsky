import type { Facet } from '#lib/api/types.ts';

export interface NamedProjectLink {
	start: number;
	end: number;
	label: string;
	url: string;
	makeUri?: string;
}

export interface TextEditRange {
	start: number;
	end: number;
}

const origin = 'https://app.craftsky.social';
const linkType = 'app.bsky.richtext.facet#link';
const encoder = new TextEncoder();

export function canonicalProjectPost(raw: string) {
	if (/[\s\\]/.test(raw)) return;
	const path = /^([^/:]+:\/\/[^/]+)\/posts\/([^/?#]+)\/([^/?#]+)$/.exec(raw);
	if (!path) return;
	const authority = path[1].toLowerCase();
	if (authority !== origin && authority !== `${origin}:443`) return;
	try {
		const did = decodeURIComponent(path[2]);
		const rkey = decodeURIComponent(path[3]);
		if (
			did.length <= 2048 &&
			/^did:[a-z]+:[a-zA-Z0-9._:%-]*[a-zA-Z0-9._-]$/.test(did) &&
			/^[a-zA-Z0-9_~.:-]{1,512}$/.test(rkey) &&
			rkey !== '.' &&
			rkey !== '..'
		)
			return { did, rkey };
	} catch {
		return undefined;
	}
}

export const projectPostPath = (ref: { did: string; rkey: string }) =>
	`/posts/${encodeURIComponent(ref.did)}/${encodeURIComponent(ref.rkey)}`;

export const projectPostURL = (ref: { did: string; rkey: string }) =>
	origin + projectPostPath(ref);

export function utf8Offsets(text: string) {
	const offsets = new Map<number, number>([[0, 0]]);
	let bytes = 0,
		index = 0;
	for (const point of text) {
		bytes += encoder.encode(point).length;
		index += point.length;
		offsets.set(bytes, index);
	}
	return offsets;
}

export function projectFacetTargets(text: string, facets: Facet[]) {
	const offsets = utf8Offsets(text);
	const targets = new Map<string, { did: string; rkey: string }>();
	for (const facet of facets) {
		const start = offsets.get(facet?.index?.byteStart);
		const end = offsets.get(facet?.index?.byteEnd);
		if (start === undefined || end === undefined || end <= start) continue;
		for (const feature of Array.isArray(facet.features) ? facet.features : []) {
			if (feature?.$type !== linkType || typeof feature.uri !== 'string')
				continue;
			const address = canonicalProjectPost(feature.uri);
			if (address) targets.set(projectPostPath(address), address);
		}
	}
	return targets;
}

export function restoreProjectLinks(
	text: string,
	facets: Facet[] | undefined | null
): NamedProjectLink[] {
	if (!Array.isArray(facets) || !facets.length) return [];
	const offsets = utf8Offsets(text);
	return facets.flatMap((facet) => {
		const start = offsets.get(facet?.index?.byteStart);
		const end = offsets.get(facet?.index?.byteEnd);
		const link = Array.isArray(facet?.features)
			? facet.features.find((feature) => feature?.$type === linkType)
			: undefined;
		if (
			start === undefined ||
			end === undefined ||
			end <= start ||
			typeof link?.uri !== 'string' ||
			!canonicalProjectPost(link.uri)
		)
			return [];
		const label = text.slice(start, end);
		return label === link.uri ? [] : [{ start, end, label, url: link.uri }];
	});
}

export function shiftProjectLinks(
	previous: string,
	next: string,
	links: NamedProjectLink[] = [],
	edit?: TextEditRange
): NamedProjectLink[] {
	if (previous === next || !links.length) return links;
	const shift = next.length - previous.length;
	let start = edit?.start ?? 0;
	let previousEnd = edit?.end ?? previous.length;
	if (
		!edit ||
		start < 0 ||
		previousEnd > previous.length ||
		previousEnd + shift < start ||
		previous.slice(0, start) !== next.slice(0, start) ||
		previous.slice(previousEnd) !== next.slice(previousEnd + shift)
	) {
		start = 0;
		while (
			start < previous.length &&
			start < next.length &&
			previous[start] === next[start]
		)
			start++;
		previousEnd = previous.length;
		let nextEnd = next.length;
		while (
			previousEnd > start &&
			nextEnd > start &&
			previous[previousEnd - 1] === next[nextEnd - 1]
		) {
			previousEnd--;
			nextEnd--;
		}
	}
	return links.flatMap((link) => {
		const shifted =
			link.end <= start
				? link
				: link.start >= previousEnd
					? { ...link, start: link.start + shift, end: link.end + shift }
					: undefined;
		return shifted && next.slice(shifted.start, shifted.end) === shifted.label
			? [shifted]
			: [];
	});
}

export function projectLinkFacets(
	text: string,
	links: NamedProjectLink[] = []
): Facet[] {
	return links.flatMap((link) => {
		if (
			link.start < 0 ||
			link.end <= link.start ||
			text.slice(link.start, link.end) !== link.label ||
			!canonicalProjectPost(link.url)
		)
			return [];
		return [
			{
				index: {
					byteStart: encoder.encode(text.slice(0, link.start)).length,
					byteEnd: encoder.encode(text.slice(0, link.end)).length
				},
				features: [{ $type: linkType, uri: link.url }]
			}
		];
	});
}
