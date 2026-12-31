import { publicAPI } from '#lib/server/api.ts';
import type { Challenge } from '#lib/api/types.ts';
import { guestRoute } from '#lib/routes.ts';
import {
	device,
	selected,
	prefix,
	readDeletionIntent
} from '#lib/server/auth/session.ts';
import { upstream, UpstreamError } from '#lib/server/auth/upstream.ts';
import { redirect } from '@sveltejs/kit';
import { authenticatedPage } from '#lib/server/auth/page.ts';
import type { PageServerLoad } from './$types';
export const load: PageServerLoad = async (event) => {
	if (event.url.pathname === '/projects')
		redirect(303, '/feed' + event.url.search);
	const values = event.url.searchParams.getAll('challenge');
	let preview;
	if (
		event.url.pathname === '/feed' &&
		values.length === 1 &&
		/^[a-z0-9]+(-[a-z0-9]+)*$/.test(values[0])
	) {
		try {
			const item = await publicAPI<Challenge>(
				event.fetch,
				'challenges/' + values[0]
			);
			if (item.slug === values[0] && item.name)
				preview = {
					title: item.name,
					description:
						item.summary || 'Explore this official CraftSky challenge.',
					path: '/feed?challenge=' + item.slug,
					image: item.coverImageUrl
				};
		} catch {
			/* The feed handles unavailable and retry states independently. */
		}
	}
	const account = selected(event.cookies, event.url);
	if (!account && guestRoute(event.url.pathname))
		return {
			preview,
			guest: {
				path: event.url.pathname.slice(1).split('/').map(decodeURIComponent)
			}
		};
	const data = await authenticatedPage(event);
	// Only recovery endpoints are available while deletion is pending.
	const pending =
		event.url.pathname === '/settings/account'
			? readDeletionIntent(
					event.cookies.get(prefix(event.url) + 'deletion_pending'),
					true
				)
			: undefined;
	const deletionJobId =
		pending &&
		pending.accountId === data.session.id &&
		pending.did === data.session.did
			? pending.jobId
			: undefined;
	const deletionExpired =
		!deletionJobId &&
		event.url.pathname === '/settings/account' &&
		event.url.searchParams.get('deletion') === 'expired';
	if (deletionExpired && account) {
		// The expiry worker may still be restoring member access. A 401 through
		// the normal browser proxy would discard the recovery session.
		try {
			await upstream(
				'/v1/account/eligibility',
				device(event.cookies, event.url),
				undefined,
				account.token
			);
		} catch (error) {
			if (!(error instanceof UpstreamError)) throw error;
			return { ...data, preview, deletionRestoring: true };
		}
	}
	return { ...data, preview, deletionJobId, deletionExpired };
};
