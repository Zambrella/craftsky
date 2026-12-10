import { abortable, withDeadline } from '#lib/async.ts';
import { UserFacingError, InputError } from '#lib/user-facing-error.ts';
import type {
	BlobReference,
	CraftskyAPI,
	PostPayload
} from '#lib/api/client.ts';
import { containerDurationMs } from './video-duration.ts';
import type { DraftMedia } from '../drafts/store.ts';
import { uploadBunnyVideo } from './bunny-video.ts';
import { postLimits, videoSourceMime } from './limits';

export interface ImageTransform {
	rotation?: number;
	crop?: { x: number; y: number; width: number; height: number };
}

/** A native-style picker selects either photos or one video, never a mixed embed. */
export function attachmentSelection(
	files: readonly { type: string; name: string }[]
): 'images' | 'video' | undefined {
	if (!files.length) return;
	const videos = files.filter(
		(file) => file.type.startsWith('video/') || /\.(mp4|mov)$/i.test(file.name)
	);
	if (videos.length && files.length !== 1)
		throw new InputError(
			'Choose photos or one video, rather than mixing them.'
		);
	return videos.length ? 'video' : 'images';
}
export async function prepareImage(
	source: Blob,
	name: string,
	transform: ImageTransform = {},
	limits: {
		maxDimension: number;
		maxBytes: number;
		sizeErrorMessage?: string;
	} = {
		maxDimension: 4000,
		maxBytes: 2_000_000
	}
): Promise<DraftMedia> {
	const { maxDimension, maxBytes } = limits;
	if (source.size > postLimits.imageSourceBytes)
		throw new InputError('Choose an image smaller than 40 MB.');
	let bitmap: ImageBitmap;
	try {
		bitmap = await createImageBitmap(source);
	} catch (cause) {
		const message =
			'This image could not be read. Try another image or export it as a JPEG or PNG.';
		// For a Blob source, the browser uses InvalidStateError when its bytes
		// cannot be decoded as an image. Other decoder failures remain reportable.
		if (cause instanceof DOMException && cause.name === 'InvalidStateError')
			throw new InputError(message, { cause });
		throw new UserFacingError(message, { cause });
	}
	try {
		const crop = transform.crop || { x: 0, y: 0, width: 1, height: 1 };
		if (
			crop.x < 0 ||
			crop.y < 0 ||
			crop.width <= 0 ||
			crop.height <= 0 ||
			crop.x + crop.width > 1.001 ||
			crop.y + crop.height > 1.001
		)
			throw new InputError('Choose a crop within the image.');
		const sw = Math.max(1, Math.round(bitmap.width * crop.width)),
			sh = Math.max(1, Math.round(bitmap.height * crop.height));
		const rotation = (((transform.rotation || 0) % 4) + 4) % 4;
		const rotated = rotation % 2 === 1;
		let width = rotated ? sh : sw,
			height = rotated ? sw : sh;
		const scale = Math.min(1, maxDimension / width, maxDimension / height);
		width = Math.max(1, Math.round(width * scale));
		height = Math.max(1, Math.round(height * scale));
		const canvas = document.createElement('canvas');
		canvas.width = width;
		canvas.height = height;
		const context = canvas.getContext('2d');
		if (!context)
			throw new UserFacingError(
				'Image editing is unavailable in this browser.'
			);
		context.fillStyle = 'white';
		context.fillRect(0, 0, width, height);
		context.translate(width / 2, height / 2);
		context.rotate((rotation * Math.PI) / 2);
		const dw = rotated ? height : width,
			dh = rotated ? width : height;
		context.drawImage(
			bitmap,
			bitmap.width * crop.x,
			bitmap.height * crop.y,
			sw,
			sh,
			-dw / 2,
			-dh / 2,
			dw,
			dh
		);
		const encode = (quality: number) =>
			new Promise<Blob>((resolve, reject) =>
				canvas.toBlob(
					(blob) =>
						blob
							? resolve(blob)
							: reject(new UserFacingError('Could not prepare this image.')),
					'image/jpeg',
					quality
				)
			);
		let blob = await encode(0.88);
		let quality = 0.78;
		while (blob.size > maxBytes && quality >= 0.28) {
			blob = await encode(quality);
			quality -= 0.1;
		}
		if (blob.size > maxBytes)
			throw new InputError(
				limits.sizeErrorMessage ??
					(maxBytes === 2_000_000
						? 'Crop this image further to fit the 2 MB image limit.'
						: 'Choose a smaller thumbnail image.')
			);
		return {
			id: crypto.randomUUID(),
			name,
			blob,
			mime: blob.type,
			alt: '',
			width,
			height
		};
	} finally {
		bitmap.close();
	}
}
async function unplayableVideo(
	result: DraftMedia,
	file: File
): Promise<DraftMedia> {
	const durationMs = await containerDurationMs(file);
	if (durationMs !== undefined && durationMs > 600_000)
		throw new InputError(
			'This video is too long. Videos must be ten minutes or shorter. Trim it and try again.'
		);
	return { ...result, previewUnavailable: true, durationMs };
}

export async function inspectVideo(
	file: File,
	signal?: AbortSignal
): Promise<DraftMedia> {
	signal?.throwIfAborted();
	if (file.size > postLimits.videoSourceBytes)
		throw new InputError(
			'This video is too large. Videos must be 300 MB or smaller. Choose a smaller file or export a smaller copy.'
		);
	if (!file.size)
		throw new InputError(
			'This video file is empty. Choose another MP4 or MOV file.'
		);
	const mime = videoSourceMime(
		new Uint8Array(await file.slice(0, 12).arrayBuffer())
	);
	signal?.throwIfAborted();
	if (!mime)
		throw new InputError(
			"This video format isn't supported. Choose an MP4 or MOV file."
		);
	const result: DraftMedia = {
		id: crypto.randomUUID(),
		name: file.name,
		blob: file,
		mime,
		alt: ''
	};
	const url = URL.createObjectURL(file);
	const element = document.createElement('video');
	try {
		try {
			await withDeadline(
				15_000,
				signal,
				() =>
					new Promise<void>((resolve, reject) => {
						element.onloadedmetadata = () => resolve();
						element.onerror = () =>
							reject(
								new UserFacingError(
									'This video cannot be previewed in your browser.'
								)
							);
						element.preload = 'metadata';
						element.src = url;
					})
			);
		} catch (error) {
			signal?.throwIfAborted();
			// Browsers without HEVC/QuickTime decoding can still upload a valid MOV.
			// AppView validates duration after Bunny processing and before publication.
			if (mime !== 'video/quicktime') {
				if (error instanceof DOMException && error.name === 'TimeoutError')
					throw new UserFacingError('Could not read this video.', {
						cause: error
					});
				throw error;
			}
			return unplayableVideo(result, file);
		}
		if (!Number.isFinite(element.duration) || element.duration <= 0) {
			if (mime === 'video/quicktime') return unplayableVideo(result, file);
			throw new UserFacingError('Could not read this video.');
		}
		if (element.duration > 600)
			throw new InputError(
				'This video is too long. Videos must be ten minutes or shorter. Trim it and try again.'
			);
		return {
			...result,
			durationMs: Math.round(element.duration * 1000),
			width: element.videoWidth || undefined,
			height: element.videoHeight || undefined
		};
	} finally {
		element.onloadedmetadata = null;
		element.onerror = null;
		element.removeAttribute('src');
		element.load();
		URL.revokeObjectURL(url);
	}
}
const videoOrigin = 'https://video.bsky.app';
async function boundedJSON(
	response: Response
): Promise<Record<string, unknown>> {
	if (!response.body)
		throw new UserFacingError('The video service did not return a response.');
	const reader = response.body.getReader();
	const chunks: Uint8Array[] = [];
	let size = 0;
	try {
		for (;;) {
			const part = await reader.read();
			if (part.done) break;
			size += part.value.length;
			if (size > 65536)
				throw new UserFacingError(
					'The video service returned an invalid response.'
				);
			chunks.push(part.value);
		}
	} finally {
		await reader.cancel().catch(() => {});
		reader.releaseLock();
	}
	const data = new Uint8Array(size);
	let offset = 0;
	for (const chunk of chunks) {
		data.set(chunk, offset);
		offset += chunk.length;
	}
	let value: unknown;
	try {
		value = JSON.parse(new TextDecoder().decode(data));
	} catch (cause) {
		throw new UserFacingError(
			'The video service returned an invalid response.',
			{ cause }
		);
	}
	if (!value || typeof value !== 'object' || Array.isArray(value))
		throw new UserFacingError(
			'The video service returned an invalid response.'
		);
	return value as Record<string, unknown>;
}
function blobValue(value: unknown): BlobReference | undefined {
	if (!value || typeof value !== 'object') return;
	const blob = value as BlobReference;
	if (
		blob.$type === 'blob' &&
		typeof blob.ref?.$link === 'string' &&
		blob.mimeType === 'video/mp4' &&
		typeof blob.size === 'number' &&
		blob.size > 0 &&
		blob.size <= 300_000_000
	)
		return blob;
}
const delay = (milliseconds: number, signal: AbortSignal) =>
	new Promise<void>((resolve, reject) => {
		const aborted = () => {
			clearTimeout(timer);
			reject(new DOMException('Cancelled', 'AbortError'));
		};
		const timer = setTimeout(() => {
			signal.removeEventListener('abort', aborted);
			resolve();
		}, milliseconds);
		if (signal.aborted) aborted();
		else signal.addEventListener('abort', aborted, { once: true });
	});
/** ADR 012 capability stays within this stack frame and is used only at the approved upload URL. */
export async function uploadVideo(
	api: CraftskyAPI,
	owner: string,
	media: DraftMedia,
	signal: AbortSignal,
	progress: (message: string) => void,
	fetcher: typeof fetch = fetch,
	bypassDeduplication = false
): Promise<NonNullable<PostPayload['embed']>> {
	return withDeadline(60 * 60 * 1000, signal, (deadline) =>
		uploadVideoWithinDeadline(
			api,
			owner,
			media,
			deadline,
			progress,
			fetcher,
			bypassDeduplication
		)
	);
}
async function uploadVideoWithinDeadline(
	api: CraftskyAPI,
	owner: string,
	media: DraftMedia,
	signal: AbortSignal,
	progress: (message: string) => void,
	fetcher: typeof fetch = fetch,
	bypassDeduplication = false
): Promise<NonNullable<PostPayload['embed']>> {
	if (signal.aborted) throw new DOMException('Cancelled', 'AbortError');
	if (!media.blob)
		throw new UserFacingError('The local video file is missing.');
	const limits = await api.media.videoLimits();
	if (!limits.canUpload)
		throw new UserFacingError(
			'Video upload is unavailable for this account. Verify your PDS email or check your upload allowance.'
		);
	if (media.thumbnail && limits.customThumbnail !== true)
		throw new UserFacingError(
			'Custom thumbnails are unavailable. Remove the image to publish.'
		);
	const authorization = await api.media.videoAuthorization(media.thumbnail);
	const cancelJob =
		authorization.provider === 'bunny' &&
		typeof authorization.jobId === 'string' &&
		/^[0-9a-f-]{36}$/.test(authorization.jobId)
			? authorization.jobId
			: undefined;
	try {
		if (signal.aborted) throw new DOMException('Cancelled', 'AbortError');
		const bunny = authorization.provider === 'bunny';
		if (
			authorization.provider != null &&
			!['bunny', 'bluesky'].includes(String(authorization.provider))
		)
			throw new UserFacingError(
				'Video uploads are currently unavailable for this account.'
			);
		if (
			typeof authorization.token !== 'string' ||
			typeof authorization.expiresAt !== 'string' ||
			!Number.isFinite(Date.parse(authorization.expiresAt)) ||
			Date.parse(authorization.expiresAt) <= Date.now()
		)
			throw new UserFacingError('Could not authorize this video upload.');
		let status: Record<string, unknown>;
		let bunnyJobId: string | undefined;
		if (bunny) {
			bunnyJobId = await uploadBunnyVideo(
				{
					...media,
					durationMs:
						media.durationMs ?? (await containerDurationMs(media.blob))
				},
				authorization,
				signal,
				progress,
				fetcher
			);
			status = { jobId: bunnyJobId, state: 'JOB_STATE_PROCESSING' };
		} else {
			if (media.mime !== 'video/mp4')
				throw new UserFacingError('This upload service requires an MP4 video.');
			const endpoint = new URL('/xrpc/app.bsky.video.uploadVideo', videoOrigin);
			endpoint.searchParams.set('did', owner);
			endpoint.searchParams.set('name', `craftsky-${crypto.randomUUID()}.mp4`);
			progress('Uploading video…');
			let source = media.blob;
			if (bypassDeduplication) {
				if (source.size > 300_000_000 - 16)
					throw new UserFacingError(
						'This video is too large to restore. Choose a smaller file.'
					);
				const box = crypto.getRandomValues(new Uint8Array(16));
				box.set([0, 0, 0, 16, 102, 114, 101, 101]);
				source = new Blob([source, box], { type: 'video/mp4' });
			}
			const data = await videoRequest(
				endpoint,
				{
					method: 'POST',
					body: source,
					headers: {
						'Content-Type': 'video/mp4',
						Authorization: `Bearer ${authorization.token}`
					},
					credentials: 'omit',
					redirect: 'error',
					referrerPolicy: 'no-referrer',
					cache: 'no-store',
					signal
				},
				signal,
				5 * 60 * 1000,
				fetcher
			);
			status = (data.jobStatus || data) as Record<string, unknown>;
		}
		const started = Date.now();
		let jobId = '';
		let polls = 0;
		for (;;) {
			if (signal.aborted) throw new DOMException('Cancelled', 'AbortError');
			if (bunnyJobId && status.jobId !== bunnyJobId)
				throw new UserFacingError('The video service returned an invalid job.');
			if (typeof status.jobId === 'string') jobId = status.jobId;
			const blob = blobValue(status.blob);
			if (bunnyJobId && status.state === 'JOB_STATE_COMPLETED' && !blob)
				throw new UserFacingError(
					'The video service returned an invalid processed video.'
				);
			if (
				blob &&
				jobId &&
				(status.state === 'JOB_STATE_COMPLETED' ||
					status.error === 'already_exists')
			)
				return {
					video: {
						jobId,
						blob,
						alt: media.alt,
						...(media.width && media.height
							? { aspectRatio: { width: media.width, height: media.height } }
							: {})
					}
				};
			if (status.error === 'video_thumbnail_failed')
				throw new InputError(
					'Could not upload the thumbnail. Try again or remove it to use the automatic cover.'
				);
			if (
				status.state === 'JOB_STATE_FAILED' ||
				(status.error && status.error !== 'already_exists')
			)
				throw new UserFacingError(
					status.error === 'pds_blob_too_large'
						? 'The processed video exceeds your account provider’s upload limit. Choose a shorter video or reduce its size. Your draft is safe.'
						: status.error === 'video_upload_timeout'
							? 'The video was processed, but saving it to your account timed out. Your draft is safe. Please try posting again.'
							: 'Video processing failed. Please try again or choose another video.'
				);
			if (!jobId || Date.now() - started >= (bunny ? 60 : 15) * 60 * 1000)
				throw new UserFacingError(
					'Video processing is taking too long. Keep your draft and try again.'
				);
			progress(
				`Processing video${typeof status.progress === 'number' ? ` · ${Math.min(100, Math.max(0, status.progress))}%` : ''}…`
			);
			await delay(bunny ? Math.min(++polls, 5) * 1000 : 2000, signal);
			if (bunnyJobId) {
				const result = await api.media.videoStatus(bunnyJobId, signal);
				if (
					!result?.jobStatus ||
					typeof result.jobStatus !== 'object' ||
					Array.isArray(result.jobStatus)
				)
					throw new UserFacingError(
						'The video service returned an invalid job.'
					);
				status = result.jobStatus;
				continue;
			}
			const query = new URL('/xrpc/app.bsky.video.getJobStatus', videoOrigin);
			query.searchParams.set('jobId', jobId);
			const data = await videoRequest(
				query,
				{
					credentials: 'omit',
					redirect: 'error',
					referrerPolicy: 'no-referrer',
					cache: 'no-store',
					signal
				},
				signal,
				30000,
				fetcher
			);
			if (!data.jobStatus || typeof data.jobStatus !== 'object')
				throw new UserFacingError('The video service returned an invalid job.');
			status = data.jobStatus as Record<string, unknown>;
		}
	} finally {
		if (signal.aborted && cancelJob) {
			try {
				await api.media.cancelVideo(cancelJob, AbortSignal.timeout(15000));
			} catch {
				/* The server's orphan cleanup remains the offline fallback. */
			}
		}
	}
}

async function videoRequest(
	url: URL,
	options: RequestInit,
	parent: AbortSignal,
	timeout: number,
	fetcher: typeof fetch
) {
	return withDeadline(timeout, parent, async (signal) => {
		const response = await fetcher(url, { ...options, signal });
		if (!response.ok && response.status !== 409)
			throw new UserFacingError(
				'The video service could not complete this request. Please try again.'
			);
		return boundedJSON(response);
	});
}

/** Bound remote bytes while reading, before allocating a Blob. */
export async function remoteImage(
	url: URL,
	parent: AbortSignal,
	fetcher: typeof fetch = fetch
): Promise<Blob> {
	return withDeadline(60000, parent, async (signal) => {
		const response = await fetcher(url, {
			credentials: 'omit',
			redirect: 'error',
			referrerPolicy: 'no-referrer',
			cache: 'no-store',
			signal
		});
		if (!response.ok || !response.body)
			throw new UserFacingError('Could not load the published image.');
		const limit = 40_000_000;
		const reader = response.body.getReader();
		const parts: Uint8Array<ArrayBuffer>[] = [];
		let length = 0;
		try {
			if (Number(response.headers.get('content-length')) > limit)
				throw new UserFacingError('This image is too large to edit.');
			for (;;) {
				const next = await abortable(reader.read(), signal);
				if (next.done) break;
				length += next.value.length;
				if (length > limit)
					throw new UserFacingError('This image is too large to edit.');
				parts.push(next.value as Uint8Array<ArrayBuffer>);
			}
			return new Blob(parts, {
				type: response.headers.get('content-type') || ''
			});
		} finally {
			void reader.cancel().catch(() => {});
		}
	});
}
