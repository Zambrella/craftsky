import type { CraftskyAPI, ProfilePins, Post } from '#lib/api/client.ts';
import { pinSlot } from './model';

class ProfilePinState {
	value = $state<ProfilePins>();
	changes = $state({ standard: 0, project: 0 });
	private pending = $state({ standard: false, project: false });
	private loading?: Promise<void>;
	private generation = 0;

	constructor(private readonly api: CraftskyAPI) {}

	async load() {
		if (this.value) return;
		if (this.loading) return this.loading;
		const generation = this.generation;
		this.loading = this.api.posts
			.pins()
			.then((value) => {
				if (generation === this.generation) this.value = value;
			})
			.finally(() => {
				if (generation === this.generation) this.loading = undefined;
			});
		return this.loading;
	}

	clear() {
		if (!this.value && !this.loading) return;
		this.generation++;
		this.value = undefined;
		this.loading = undefined;
		this.pending = { standard: false, project: false };
		this.changes = {
			standard: this.changes.standard + 1,
			project: this.changes.project + 1
		};
	}

	isPinned(post: Post) {
		const slot = pinSlot(post);
		return slot === 'standard'
			? this.value?.standardPostUri === post.uri
			: slot === 'project'
				? this.value?.projectPostUri === post.uri
				: false;
	}

	isPending(post: Post) {
		const slot = pinSlot(post);
		return slot !== undefined && this.pending[slot];
	}

	async set(post: Post, pinned: boolean) {
		const slot = pinSlot(post);
		if (!slot || this.pending[slot] || !this.value) return false;
		this.pending[slot] = true;
		const generation = this.generation;
		try {
			const response = await (pinned
				? this.api.posts.pin(post.author.did, post.rkey)
				: this.api.posts.unpin(post.author.did, post.rkey));
			if (generation !== this.generation) return false;
			this.value = {
				...this.value,
				...(slot === 'standard'
					? { standardPostUri: response.standardPostUri }
					: { projectPostUri: response.projectPostUri })
			};
			this.changes[slot]++;
			return true;
		} finally {
			if (generation === this.generation) this.pending[slot] = false;
		}
	}
}

const stores = new WeakMap<CraftskyAPI, ProfilePinState>();

export function profilePins(api: CraftskyAPI) {
	let value = stores.get(api);
	if (!value) {
		value = new ProfilePinState(api);
		stores.set(api, value);
	}
	return value;
}
