import type { RequestHandler } from './$types';
import { projectSharePhoto } from '#lib/server/profile-share-avatar.ts';

export const GET: RequestHandler = ({ url }) =>
	projectSharePhoto(url.searchParams.get('url'));
