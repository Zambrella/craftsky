import type { CraftskyAPI, Facet, JsonObject } from '#lib/api/client.ts';
import { UserFacingError } from '#lib/user-facing-error.ts';
import type { Draft, DraftMedia } from '../drafts/store';
import {
	buildDraftFacets,
	facetHashtags,
	projectFacets,
	projectWrite
} from './model';

/** An edit replaces the schedule's editable fields and carries its reserved craft tags. */
export async function buildSchedulePayload(
	value: Draft,
	api: {
		schedules: Pick<CraftskyAPI['schedules'], 'stageMedia'>;
		search: Pick<CraftskyAPI['search'], 'resolveMention'>;
	},
	signal: AbortSignal,
	onStaging: (current: number, total: number) => void,
	preparedFacets?: Facet[]
): Promise<JsonObject> {
	const baseline = value.scheduleBaseline;
	const payload: JsonObject = {
		kind: value.kind,
		text: value.text,
		langs: value.langs,
		sponsored: value.sponsored,
		crafts:
			value.kind === 'standard'
				? (value.crafts ?? baseline?.crafts)
				: baseline?.crafts
	};
	const resolve = async (handle: string) =>
		(await api.search.resolveMention(handle, signal)).did;
	const facets = preparedFacets ?? (await buildDraftFacets(value, resolve));
	if (facets.length) payload.facets = facets as unknown as JsonObject[];
	if (value.kind === 'project' && value.project)
		payload.project = projectWrite(
			await projectFacets(
				value.project,
				baseline?.patterns
					? { common: { patterns: baseline.patterns } }
					: undefined,
				resolve,
				facetHashtags(value.text, facets)
			)
		);
	if (
		payload.project &&
		!value.projectUpdateSource &&
		!value.instagramImport &&
		value.collectionKeys?.length
	)
		payload.collectionKeys = [...value.collectionKeys];
	if (payload.project && value.projectUpdateSource)
		payload.projectUpdateSource = { ...value.projectUpdateSource };

	const thumbnail = value.external ? value.externalImage : undefined;
	const attachments = thumbnail ? [...value.images, thumbnail] : value.images;
	const total = attachments.filter((media) => !media.scheduledId).length;
	let current = 0;
	async function stage(media: DraftMedia): Promise<string> {
		if (media.scheduledId) return media.scheduledId;
		if (!media.blob) throw new UserFacingError('A media file is missing.');
		signal.throwIfAborted();
		onStaging(++current, total);
		await api.schedules.stageMedia(media.id, media.blob, media.mime, signal);
		media.scheduledId = media.id;
		return media.id;
	}
	const media: JsonObject[] = [];
	for (const image of value.images) {
		media.push({
			id: await stage(image),
			alt: image.alt,
			...(image.width && image.height
				? { width: image.width, height: image.height }
				: {})
		});
	}
	if (media.length) payload.media = media;
	if (value.external) {
		const { uri, title, description } = value.external;
		payload.external = {
			sourceUri: value.externalSource || uri.split('#')[0],
			uri,
			title,
			description,
			thumbMediaId: thumbnail ? await stage(thumbnail) : undefined
		};
	}
	return payload;
}
