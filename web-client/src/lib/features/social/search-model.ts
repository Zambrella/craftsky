import { advancedLink } from './advanced-search';
import type { Author, RecentSearch } from '#lib/api/types.ts';

export function searchDestination(
	value: string,
	sort?: string
): string | undefined {
	const q = value.trim();
	if (!q) return;
	const query = new URLSearchParams({
		q,
		tab: q.startsWith('@')
			? 'profiles'
			: q.startsWith('#')
				? 'hashtags'
				: 'posts'
	});
	if (sort === 'popular' || sort === 'chronological') query.set('sort', sort);
	return '/search?' + query;
}
export function recentDestination(item: RecentSearch): string {
	if (item.type === 'advanced') return advancedLink(item.payload);
	const p = item.payload;
	if (item.type === 'profile' && typeof p.did === 'string')
		return '/profiles/' + encodeURIComponent(p.did);
	if (item.type === 'hashtag' && typeof p.tag === 'string')
		return '/search/tags?tag=' + encodeURIComponent(p.tag);
	const query = new URLSearchParams({
		q: typeof p.q === 'string' ? p.q : '',
		tab:
			item.type === 'post'
				? 'posts'
				: item.type === 'project'
					? 'projects'
					: typeof p.q === 'string' && p.q.trim().startsWith('@')
						? 'profiles'
						: typeof p.q === 'string' && p.q.trim().startsWith('#')
							? 'hashtags'
							: 'posts'
	});
	if (p.sort === 'chronological' || p.sort === 'popular')
		query.set('sort', p.sort);
	if (p.filters && typeof p.filters === 'object' && !Array.isArray(p.filters))
		for (const [key, value] of Object.entries(p.filters)) {
			if (typeof value === 'string' || typeof value === 'boolean')
				query.set(key, String(value));
			else if (Array.isArray(value))
				for (const entry of value)
					if (typeof entry === 'string') query.append(key, entry);
		}
	return '/search?' + query;
}

export function recentAuthor(item: RecentSearch): Author | undefined {
	const p = item.payload;
	if (
		item.type !== 'profile' ||
		typeof p.did !== 'string' ||
		typeof p.handle !== 'string'
	)
		return;
	const custom = p.customisation;
	return {
		did: p.did,
		handle: p.handle,
		displayName: typeof p.displayName === 'string' ? p.displayName : undefined,
		avatar: typeof p.avatar === 'string' ? p.avatar : undefined,
		accountType:
			p.accountType === 'business' || p.accountType === 'regular'
				? p.accountType
				: undefined,
		customisation:
			custom &&
			typeof custom === 'object' &&
			!Array.isArray(custom) &&
			typeof custom.colour === 'string' &&
			typeof custom.profileBackground === 'string'
				? { colour: custom.colour, profileBackground: custom.profileBackground }
				: undefined,
		crafts: Array.isArray(p.crafts)
			? p.crafts.filter((craft): craft is string => typeof craft === 'string')
			: []
	};
}
