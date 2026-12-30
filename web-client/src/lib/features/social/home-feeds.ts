import type { HomeFeedPreferences } from '#lib/api/types.ts';
import { label } from '#lib/public.ts';
import { craftFeeds, craftKey } from './craft-feeds';

export interface HomeFeedDefinition {
	id: string;
	label: string;
	href: string;
	icon?: string;
	iconSvg?: string | null;
	craft?: string;
}

export const following = 'following';
export const extendedNetworkFeed = 'extended-network';
const craftFeedId = (craft: string) => `projects:${craftKey(craft)}`;

export function homeFeedCatalog(
	profileCrafts: string[] = []
): HomeFeedDefinition[] {
	return [
		{
			id: following,
			label: 'Following',
			href: '/feed?source=following',
			icon: 'users'
		},
		{
			id: extendedNetworkFeed,
			label: 'Extended network',
			href: '/feed?source=extended-network',
			icon: 'extendedNetwork'
		},
		{
			id: 'challenges',
			label: 'CraftSky Challenges',
			href: '/feed',
			icon: 'trophy'
		},
		...craftFeeds(profileCrafts).map(({ id }) => ({
			id: craftFeedId(id),
			label: label(craftKey(id)),
			href: '/feed?craft=' + encodeURIComponent(id),
			craft: id
		}))
	];
}

export function requestedHomeFeed(
	params: Pick<URLSearchParams, 'get' | 'getAll'>
): string | undefined {
	const values = params.getAll('challenge');
	if (values.length)
		return (
			'challenge:' +
			(values.length === 1 && /^[a-z0-9]+(-[a-z0-9]+)*$/.test(values[0])
				? values[0]
				: '')
		);
	const craft = params.get('craft');
	if (craft) return craftFeedId(craft);
	const source = params.get('source');
	if (source === following || source === extendedNetworkFeed) return source;
}

export function arrangeHomeFeeds(
	catalog: HomeFeedDefinition[],
	preferences?: HomeFeedPreferences
) {
	const byId = new Map(catalog.map((feed) => [feed.id, feed]));
	const saved = [...(preferences?.feedOrder ?? [])];
	if (!saved.includes('challenges') && saved.includes(extendedNetworkFeed))
		saved.splice(saved.indexOf(extendedNetworkFeed) + 1, 0, 'challenges');
	const order = new Set([...saved, ...byId.keys()]);
	const hiddenIds = new Set(preferences?.hiddenFeedIds);
	const visible: HomeFeedDefinition[] = [];
	const hidden: HomeFeedDefinition[] = [];
	for (const id of order) {
		const feed = byId.get(id);
		if (feed) (hiddenIds.has(id) ? hidden : visible).push(feed);
	}
	const fallback = hidden[0];
	if (!visible.length && fallback) {
		visible.push(fallback);
		hidden.shift();
	}
	return { visible, hidden };
}

export function writeHomeFeedOrder(
	visible: HomeFeedDefinition[],
	hidden: HomeFeedDefinition[],
	previous: HomeFeedPreferences
): HomeFeedPreferences {
	const known = new Set([...visible, ...hidden].map(({ id }) => id));
	const previousHidden = new Set(previous.hiddenFeedIds);
	const unknownVisible = previous.feedOrder.filter(
		(id) => !known.has(id) && !previousHidden.has(id)
	);
	const unknownHidden = [
		...new Set([...previous.feedOrder, ...previousHidden])
	].filter((id) => !known.has(id) && previousHidden.has(id));
	const hiddenFeedIds = [...hidden.map(({ id }) => id), ...unknownHidden];
	return {
		feedOrder: [
			...visible.map(({ id }) => id),
			...unknownVisible,
			...hiddenFeedIds
		],
		hiddenFeedIds,
		revision: previous.revision
	};
}
export function expandChallenges(
	groups: HomeFeedDefinition[],
	tabs: HomeFeedDefinition[]
) {
	const expanded = groups.flatMap((group) =>
		group.id === 'challenges' ? tabs : [group]
	);
	return expanded.length ? expanded : [homeFeedCatalog()[0]];
}
export async function loadChallenges(
	api: import('../../api/client').CraftskyAPI['challenges'],
	signal: AbortSignal
) {
	const tabs = new Map<string, HomeFeedDefinition>();
	const seen = new Set<string>();
	let cursor: string | undefined;
	let deadline = Infinity;
	do {
		const start = performance.now();
		const page = await api.list(cursor, signal);
		signal.throwIfAborted();
		for (const item of page.items) {
			const { slug, shortName, iconSvg } = item;
			deadline = Math.min(
				deadline,
				start + Date.parse(item.endsAt) - Date.parse(page.serverTime)
			);
			tabs.set(slug, {
				id: 'challenge:' + slug,
				label: shortName,
				href: '/feed?challenge=' + slug,
				icon: 'trophy',
				iconSvg
			});
		}
		cursor = page.cursor;
		if (cursor && seen.has(cursor)) throw new Error('Repeated challenge page');
		if (cursor) seen.add(cursor);
	} while (cursor);
	return { tabs: [...tabs.values()], delay: deadline - performance.now() };
}
