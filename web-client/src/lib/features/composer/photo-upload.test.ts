import { afterEach, expect, test, vi } from 'vitest';
import { APIError, CraftskyAPI } from '#lib/api/client.ts';
import { photoOperation, uploadPhoto } from './photo-upload';

afterEach(() => {
	vi.useRealTimers();
});

test('retries a dropped connection and temporary PDS failure with backoff', async () => {
	vi.useFakeTimers();
	const send = vi
		.fn()
		.mockRejectedValueOnce(new APIError(0, 'network_unavailable', 'private'))
		.mockRejectedValueOnce(new APIError(502, 'pds_write_failed', 'private'))
		.mockResolvedValue('ok');
	const work = uploadPhoto(send, new AbortController().signal);
	await vi.advanceTimersByTimeAsync(999);
	expect(send).toHaveBeenCalledTimes(1);
	await vi.advanceTimersByTimeAsync(2000);
	expect(send).toHaveBeenCalledTimes(2);
	await vi.advanceTimersByTimeAsync(1);
	await expect(work).resolves.toBe('ok');
});

test.each([401, 403, 413, 422, 429])(
	'does not retry status %i',
	async (status) => {
		const error = new APIError(status, 'failed', 'private');
		const send = vi.fn().mockRejectedValue(error);
		await expect(uploadPhoto(send, new AbortController().signal)).rejects.toBe(
			error
		);
		expect(send).toHaveBeenCalledTimes(1);
	}
);

test('stops during backoff when the composer is closed', async () => {
	vi.useFakeTimers();
	const controller = new AbortController();
	const send = vi
		.fn()
		.mockRejectedValue(new APIError(503, 'failed', 'private'));
	const work = uploadPhoto(send, controller.signal);
	await vi.advanceTimersByTimeAsync(200);
	controller.abort();
	await expect(work).rejects.toMatchObject({ name: 'AbortError' });
	await vi.runAllTimersAsync();
	expect(send).toHaveBeenCalledTimes(1);
});

test('exhaustion preserves the cause and distinguishes safe diagnostic operations', async () => {
	vi.useFakeTimers();
	const timeout = new DOMException('private', 'TimeoutError');
	const send = vi.fn().mockRejectedValue(timeout);
	const work = expect(
		uploadPhoto(send, new AbortController().signal)
	).rejects.toBe(timeout);
	await vi.runAllTimersAsync();
	await work;
	expect(send).toHaveBeenCalledTimes(3);
	expect(photoOperation(timeout)).toBe('composer.photo.timeout');
	expect(
		photoOperation(new APIError(0, 'network_unavailable', 'private'))
	).toBe('composer.photo.connection');
	expect(photoOperation(new APIError(502, 'pds_write_failed', 'private'))).toBe(
		'composer.photo.pds'
	);
});

test.each([502, 503, 504, 200])(
	'HTML response with status %i retries only transient failures',
	async (status) => {
		vi.useFakeTimers();
		const fetcher = vi
			.fn()
			.mockResolvedValueOnce(
				new Response('<html>gateway</html>', {
					status,
					headers: { 'Content-Type': 'text/html' }
				})
			)
			.mockResolvedValueOnce(Response.json({ cid: 'uploaded' }));
		const api = new CraftskyAPI(fetcher);
		const signal = new AbortController().signal;
		const work = uploadPhoto(
			() => api.media.image(new Blob(['photo']), 'image/jpeg', signal),
			signal
		);
		if (status === 200) {
			await expect(work).rejects.toMatchObject({
				status,
				code: 'invalid_response'
			});
			expect(fetcher).toHaveBeenCalledTimes(1);
		} else {
			await vi.advanceTimersByTimeAsync(1000);
			await expect(work).resolves.toMatchObject({ cid: 'uploaded' });
			expect(fetcher).toHaveBeenCalledTimes(2);
		}
	}
);
