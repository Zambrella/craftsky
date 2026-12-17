import type {
	Author,
	Post,
	PostPresentation,
	Facet,
	ProfileCustomisation
} from '#lib/api/types.ts';
import type { Post as PublicPost } from '#lib/public.ts';
import { craftBackgroundIds } from './craft-icons';
import palettes from './palette.json';
import {
	canonicalProjectPost,
	projectPostPath,
	utf8Offsets
} from '#lib/project-links.ts';
export function visible(value: PostPresentation): value is Post {
	return (
		'author' in value && !!value.author && !!value.uri && !value.availability
	);
}
export function postAddress(uri: string) {
	const match =
		/^at:\/\/([^/]+)\/social\.craftsky\.feed\.post\/([^/?#]+)$/.exec(uri);
	return match ? { did: match[1], rkey: match[2] } : undefined;
}
export function postRoute(
	post: Pick<Post, 'uri' | 'author'> & { rkey?: string }
) {
	const address = postAddress(post.uri);
	return `/posts/${encodeURIComponent(address?.did || post.author.did)}/${encodeURIComponent(address?.rkey || post.rkey || '')}`;
}
export function publicPost(post: Post): PublicPost {
	return {
		rkey: post.rkey,
		text: post.text,
		author: {
			did: post.author.did,
			handle: post.author.handle,
			displayName: post.author.displayName || undefined,
			avatar: post.author.avatar || undefined,
			crafts: post.author.crafts ?? undefined,
			business: post.author.accountType === 'business',
			...(post.author.customisation
				? { customisation: post.author.customisation }
				: {})
		},
		createdAt: post.createdAt,
		editedAt: post.editedAt,
		images: post.images || [],
		crafts: post.crafts,
		project: post.project,
		video: post.video,
		sponsored: post.sponsored,
		externalImport: post.externalImport,
		projectNavigation: post.projectNavigation,
		facets: post.facets
	};
}
export function safeLink(raw: string) {
	try {
		const url = new URL(raw);
		if (url.protocol === 'https:' && !url.username && !url.password)
			return url.href;
	} catch {}
	return undefined;
}
export interface TextPart {
	text: string;
	href?: string;
	external?: boolean;
	namedProject?: true;
}
export function facetParts(
	text: string,
	facets: Facet[] | null | undefined
): TextPart[] {
	if (!Array.isArray(facets) || !facets.length) return [{ text }];
	const offsets = utf8Offsets(text);
	const out: TextPart[] = [];
	let end = 0;
	const annotations = Array.isArray(facets)
		? facets.filter(
				(facet) =>
					facet &&
					facet.index &&
					Number.isSafeInteger(facet.index.byteStart) &&
					Number.isSafeInteger(facet.index.byteEnd) &&
					Array.isArray(facet.features)
			)
		: [];
	for (const facet of annotations.sort(
		(a, b) => a.index.byteStart - b.index.byteStart
	)) {
		const start = offsets.get(facet.index.byteStart),
			stop = offsets.get(facet.index.byteEnd);
		if (
			start === undefined ||
			stop === undefined ||
			start < end ||
			stop <= start
		)
			continue;
		const label = text.slice(start, stop);
		let href: string | undefined,
			external = false,
			namedProject = false;
		for (const feature of facet.features) {
			if (!feature || typeof feature !== 'object') continue;
			const type = String(feature.$type || '');
			if (type.endsWith('#link') && typeof feature.uri === 'string') {
				const project = canonicalProjectPost(feature.uri);
				href = project ? projectPostPath(project) : safeLink(feature.uri);
				external = !!href && !project;
				namedProject = !!project && label !== feature.uri;
			}
			if (
				type.endsWith('#mention') &&
				typeof feature.did === 'string' &&
				/^did:[a-z]+:[^/\s]+$/.test(feature.did)
			)
				href = '/profiles/' + encodeURIComponent(feature.did);
			if (type.endsWith('#tag') && typeof feature.tag === 'string')
				href = '/search/tags?tag=' + encodeURIComponent(feature.tag);
			if (href) break;
		}
		if (!href) continue;
		if (start > end) out.push({ text: text.slice(end, start) });
		out.push({
			text: label,
			href,
			external,
			...(namedProject ? { namedProject: true } : {})
		});
		end = stop;
	}
	if (end < text.length || !out.length) out.push({ text: text.slice(end) });
	return out;
}
export function profileStyle(value?: ProfileCustomisation) {
	const key = value?.colour as keyof typeof palettes;
	const p = Object.hasOwn(palettes, key) ? palettes[key] : palettes.cobalt;
	return p
		? `--profile-accent:${p.base};--profile-soft:${p.softContainer};--profile-foreground:${p.foreground};--profile-dark:${p.darkAccent};--profile-texture-tint:${p.textureTint}`
		: '';
}
export function texture(value?: ProfileCustomisation) {
	const background = value?.profileBackground;
	if (background && craftBackgroundIds.includes(background))
		return `url('/profile_backgrounds/${background}.svg')`;
}
export const name = (author: Author) =>
	author.displayName || author.handle || author.did;

export function pinSlot(
	post: Pick<Post, 'reply' | 'project' | 'quote'>
): 'standard' | 'project' | undefined {
	if (post.reply || (post.project && post.quote)) return;
	return post.project ? 'project' : 'standard';
}
export function quoteCanRender(post: Post): boolean {
	const view = post.quoteView;
	return (
		!!view &&
		view.state === 'visible' &&
		!!view.post &&
		!!view.post.author?.did &&
		!view.post.availability &&
		!view.post.moderation
	);
}
