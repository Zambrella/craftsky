import { APIError } from '#lib/api/client.ts';
import { UserFacingError } from '#lib/user-facing-error.ts';
import { record, text, type Session } from './model.ts';
export async function deletionRequest<T>(
	session: Session,
	path: 'start' | 'confirm' | 'cancel',
	body: Record<string, string>
): Promise<T> {
	if (!session.id)
		throw new UserFacingError('Reopen your account settings to continue.');
	const response = await fetch(`/api/auth/deletion/${path}`, {
		method: 'POST',
		credentials: 'same-origin',
		headers: {
			'X-Craftsky-Account-Id': session.id,
			'Content-Type': 'application/json'
		},
		redirect: 'manual',
		cache: 'no-store',
		body: JSON.stringify(body)
	});
	if (!response.ok) {
		let value: unknown;
		try {
			value = await response.json();
		} catch {}
		throw new APIError(
			response.status,
			text(record(value).error) || 'request_failed',
			'Account deletion failed'
		);
	}
	return response.status === 204
		? (undefined as T)
		: ((await response.json()) as T);
}
