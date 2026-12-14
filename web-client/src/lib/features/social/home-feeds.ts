import type { HomeFeedPreferences } from '#lib/api/types.ts';
import { label } from '#lib/public.ts';
import { craftFeeds, craftKey } from './craft-feeds';

export interface HomeFeedDefinition {
	id: string;
	label: string;
	href: string;
	icon?: string;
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
		...craftFeeds(profileCrafts).map(({ id }) => ({
			id: craftFeedId(id),
			label: label(craftKey(id)),
			href: '/feed?craft=' + encodeURIComponent(id),
			craft: id
		}))
	];
}

export function requestedHomeFeed(
	params: Pick<URLSearchParams, 'get'>
): string | undefined {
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
	const order = new Set([...(preferences?.feedOrder ?? []), ...byId.keys()]);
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
