import {
	captureVideoThumbnailFrames,
	videoThumbnailPercent
} from './video-thumbnail-frames';
import type { CraftskyAPI, Facet, JsonObject } from '#lib/api/client.ts';
import { UserFacingError } from '#lib/user-facing-error.ts';
import type { Draft, DraftMedia } from '../drafts/store';
import {
	buildDraftFacets,
	facetHashtags,
	projectFacets,
	projectWrite
} from './model';

const partBytes = 6_000_000;
interface StagedVideo {
	owner: string;
	draftId: string;
	parts: string[];
	cover?: { source: Blob | number; id: string };
}
const stagedVideos = new WeakMap<Blob, StagedVideo>();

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

	if (value.video) {
		const video = value.video;
		const file = video.blob;
		if (!file || !file.size || file.size > 300_000_000)
			throw new UserFacingError('Choose a video up to 300 MB.');
		let staged = stagedVideos.get(file);
		if (
			!staged ||
			staged.owner !== value.owner ||
			staged.draftId !== value.id
		) {
			staged = {
				owner: value.owner,
				draftId: value.id,
				parts: video.scheduledParts ?? []
			};
			stagedVideos.set(file, staged);
		}
		const parts = staged.parts;
		const total = Math.ceil(file.size / partBytes);
		for (let i = parts.length; i < total; i++) {
			signal.throwIfAborted();
			onStaging(i + 1, total);
			const id = crypto.randomUUID();
			await api.schedules.stageMedia(
				id,
				file.slice(i * partBytes, (i + 1) * partBytes),
				'application/octet-stream',
				signal
			);
			parts.push(id);
		}
		const source =
			video.thumbnail ?? videoThumbnailPercent(video.thumbnailFramePercent);
		let thumbMediaId =
			video.scheduledCoverId ??
			(staged.cover?.source === source ? staged.cover.id : undefined);
		let cover = video.thumbnail;
		if (
			!thumbMediaId &&
			!cover &&
			video.durationMs &&
			typeof document !== 'undefined'
		) {
			try {
				await captureVideoThumbnailFrames(
					file,
					video.durationMs,
					signal,
					(percent, image) => {
						if (percent === videoThumbnailPercent(video.thumbnailFramePercent))
							cover = image;
					}
				);
			} catch {
				signal.throwIfAborted();
			}
		}

		if (cover && !thumbMediaId) {
			thumbMediaId = crypto.randomUUID();
			await api.schedules.stageMedia(thumbMediaId, cover, 'image/jpeg', signal);
			staged.cover = { source, id: thumbMediaId };
		}
		payload.video = {
			parts: [...parts],
			mimeType: video.mime,
			sizeBytes: file.size,
			durationMs: video.durationMs ? Math.round(video.durationMs) : undefined,
			alt: video.alt,
			thumbMediaId,
			...(video.width && video.height
				? { width: video.width, height: video.height }
				: {})
		};
		return payload;
	}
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
