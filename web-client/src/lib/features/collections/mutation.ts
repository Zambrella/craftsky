import { APIError } from '../../api/client';
import type { RecordData } from './model';

// An unchanged request must reuse its operation key after a lost response.
export class CollectionMutation {
	private previous = '';
	private operation = '';
	prepare(draft: RecordData, remove: boolean) {
		const data = {
			...draft,
			name: draft.name.trim(),
			description: draft.description || undefined
		};
		const serialized = JSON.stringify(remove ? null : data);
		if (serialized !== this.previous) {
			this.previous = serialized;
			this.operation = crypto.randomUUID();
		}
		return { data, operation: this.operation };
	}
}
export function mutationError(error: unknown) {
	if (error instanceof APIError) {
		if (error.status === 401 || error.status === 403)
			return 'Sign in again and check your collection permissions.';
		if (error.code === 'invalid_collection')
			return 'Check your collection details and make sure new projects still have an available photo or video.';
		if (error.code === 'collection_limit')
			return 'Collection limit reached. You can still edit existing collections.';
		if (error.status === 409)
			return 'This collection has changed. Reload before editing again.';
	}
	return 'Save not confirmed. Check your details or retry without changing them.';
}
