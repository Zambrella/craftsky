import { getContext } from 'svelte';
import { type CraftskyAPI } from '../../api/client';
import { loadChallenges, type HomeFeedDefinition } from './home-feeds';
import { Work } from './work.svelte';

export const challengeDiscoveryContext = Symbol('challenge-discovery');
export function homeChallenges() {
	return getContext<ReturnType<typeof discovery>>(challengeDiscoveryContext);
}

export function discovery(
	api: () => CraftskyAPI,
	profile: () => string | undefined
) {
	let tabs = $state.raw<HomeFeedDefinition[]>([]);
	let revision = $state(0);
	let failed = $state(false);
	function refresh() {
		revision++;
	}
	$effect(() => {
		void revision;
		profile();
		const abort = new AbortController();
		let timer: ReturnType<typeof setTimeout>;
		const work = new Work('social.Feed.action');
		const client = api();
		void work
			.run(
				() => loadChallenges(client.challenges, abort.signal),
				(result) => {
					tabs = result.tabs;
					if (Number.isFinite(result.delay))
						timer = setTimeout(refresh, Math.min(result.delay, 2147483647));
				}
			)
			.then(() => {
				if (!abort.signal.aborted) {
					failed = !!work.error;
					if (failed) tabs = [];
				}
			});
		const resume = () => {
			if (!document.hidden) refresh();
		};
		document.addEventListener('visibilitychange', resume);
		window.addEventListener('craftsky-refresh', refresh);
		return () => {
			work.dispose();
			abort.abort();
			clearTimeout(timer);
			document.removeEventListener('visibilitychange', resume);
			window.removeEventListener('craftsky-refresh', refresh);
		};
	});
	return {
		get tabs() {
			return tabs;
		},
		get failed() {
			return failed;
		},
		refresh
	};
}
