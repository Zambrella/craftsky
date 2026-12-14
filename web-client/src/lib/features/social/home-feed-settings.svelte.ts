import {
	APIError,
	type CraftskyAPI,
	type HomeFeedPreferences
} from '#lib/api/client.ts';
import { Work } from './work.svelte';

export const homeFeedSettingsContext = Symbol('home-feed-settings');

export class HomeFeedSettings {
	readonly read = new Work('social.Feed.action');
	readonly write = new Work('social.Feed.action');
	saved = $state.raw<HomeFeedPreferences>();
	activeFeedId = $state<string>();
	loading = $state(false);
	conflict = $state(false);
	pendingSave = $state.raw<Promise<boolean>>();
	private pendingWrite: Promise<void> | undefined;
	private pendingLoad: Promise<void> | undefined;

	constructor(private readonly api: CraftskyAPI['homeFeeds']) {}

	load() {
		if (this.pendingLoad) return this.pendingLoad;
		this.loading = true;
		// A reopened editor must read after a PUT already started by this tab.
		this.pendingLoad = Promise.resolve(this.pendingWrite)
			.then(() =>
				this.read.run(this.api.read, (value) => {
					this.saved = value;
					this.write.error = '';
				})
			)
			.finally(() => {
				this.pendingLoad = undefined;
				this.loading = false;
			});
		return this.pendingLoad;
	}

	save(value: HomeFeedPreferences): Promise<boolean> {
		if (!this.saved || this.loading || this.read.error || this.pendingSave)
			return Promise.resolve(false);
		this.pendingSave = this.writeValue(value);
		return this.pendingSave;
	}

	private async writeValue(value: HomeFeedPreferences) {
		this.conflict = false;
		let applied = false;
		this.pendingWrite = this.write.run(
			async () => {
				try {
					return await this.api.save(value);
				} catch (error) {
					if (
						!(error instanceof APIError) ||
						error.code !== 'home_feed_preferences_conflict' ||
						error.status !== 409
					)
						throw error;
					this.conflict = true;
				}
			},
			(saved) => {
				if (!saved) return;
				this.saved = saved;
				applied = true;
			}
		);
		await this.pendingWrite;
		this.pendingWrite = undefined;
		if (this.conflict) await this.load();
		this.pendingSave = undefined;
		return applied;
	}

	dispose() {
		this.read.dispose();
		this.write.dispose();
	}
}
