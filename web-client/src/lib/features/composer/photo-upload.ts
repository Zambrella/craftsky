import { APIError } from '#lib/api/transport.ts';
import { abortable } from '#lib/async.ts';
import type { DiagnosticOperation } from '../diagnostics/privacy';

export function photoOperation(error: unknown): DiagnosticOperation {
	if (
		(error instanceof DOMException && error.name === 'TimeoutError') ||
		(error instanceof APIError &&
			(error.code === 'image_upload_timeout' ||
				error.status === 408 ||
				error.status === 504))
	)
		return 'composer.photo.timeout';
	if (error instanceof APIError && error.status === 0)
		return 'composer.photo.connection';
	if (error instanceof APIError && error.code === 'pds_write_failed')
		return 'composer.photo.pds';
	return 'composer.photo.upload';
}

export async function uploadPhoto<T>(
	send: () => Promise<T>,
	signal: AbortSignal
): Promise<T> {
	for (let attempt = 1; ; attempt++) {
		signal.throwIfAborted();
		try {
			return await send();
		} catch (error) {
			signal.throwIfAborted();
			const transient =
				error instanceof APIError
					? [0, 408, 500, 502, 503, 504].includes(error.status) &&
						error.code !== 'invalid_response'
					: error instanceof DOMException && error.name === 'TimeoutError';
			const delay = Math.max(
				attempt,
				error instanceof APIError ? (error.retryAfter ?? 0) : 0
			);
			if (!transient || attempt >= 3 || delay > 5) throw error;
			await abortable(
				new Promise<void>((resolve) => setTimeout(resolve, delay * 1000)),
				signal
			);
		}
	}
}
