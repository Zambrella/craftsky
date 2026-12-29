import { authenticatedPage } from '#lib/server/auth/page.ts';
import { selected } from '#lib/server/auth/session.ts';
import { publicAPI } from '#lib/server/api.ts';
import type { Profile } from '#lib/public.ts';
import type { Collection } from '#lib/features/collections/model.ts';
import type { PageServerLoad } from './$types';
export const load: PageServerLoad = async ({
	params,
	url,
	fetch,
	cookies,
	setHeaders
}) => {
	setHeaders({ 'cache-control': 'private, no-store' });
	if (selected(cookies, url))
		return { authenticated: await authenticatedPage({ cookies, url }) };
	const id = encodeURIComponent(params.handleOrDid);
	const collection = await publicAPI<Collection>(
		fetch,
		'collections/' +
			id +
			'/' +
			encodeURIComponent(params.rkey) +
			'?view=gallery'
	);
	const profile = await publicAPI<Profile>(
		fetch,
		'profiles/' + encodeURIComponent(collection.did)
	);
	return { authenticated: null, collection, profile };
};
