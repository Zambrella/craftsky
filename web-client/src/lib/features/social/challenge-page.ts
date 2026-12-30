import type { CraftskyAPI } from '../../api/client';
import { challengeCriteria, encodeCriteria } from './advanced-search';
export async function challengePage(
	search: Pick<CraftskyAPI['search'], 'advanced'>,
	tag: string,
	cursor: string | undefined,
	signal: AbortSignal
) {
	const page = await search.advanced(
		encodeCriteria(challengeCriteria(tag.toLowerCase())),
		{},
		{ cursor, signal, limit: 20 }
	);
	signal.throwIfAborted();
	return page;
}
export function entryTime(
	event: {
		endsAt: string;
		serverTime: string;
		status: string;
	},
	elapsed = 0
) {
	return event.status === 'active'
		? Math.max(
				0,
				Date.parse(event.endsAt) - Date.parse(event.serverTime) - elapsed
			)
		: 0;
}

// AppView supplies validated geometry. A standalone image also needs the SVG namespace.
export function challengeMask(svg: string) {
	const image = /\sxmlns\s*=/.test(svg)
		? svg
		: svg.replace('<svg', '<svg xmlns="http://www.w3.org/2000/svg"');
	return 'url("data:image/svg+xml,' + encodeURIComponent(image) + '")';
}
