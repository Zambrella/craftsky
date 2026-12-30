<script lang="ts">
	import { page } from '$app/state';
	import { getContext, setContext } from 'svelte';
	import type { CraftskyAPI, Profile } from '#lib/api/client.ts';
	import {
		challengeDiscoveryContext,
		discovery
	} from './challenge-discovery.svelte';
	import Feed from './Feed.svelte';
	import HomeFeed from './HomeFeed.svelte';

	let { api, did }: { api: CraftskyAPI; did?: string } = $props();
	const profile = getContext<(() => Profile | undefined) | undefined>(
		'craftsky-profile'
	);
	const crafts = $derived(profile?.()?.crafts?.join(','));

	// Keep discovery and its expiry timer alive across query-only navigation.
	// Each feed still owns its results, scroll history and challenge details.
	setContext(
		challengeDiscoveryContext,
		discovery(
			() => api,
			() => crafts
		)
	);
</script>

{#key page.url.search}
	{#if did}<HomeFeed {api} {did} />{:else}<Feed {api} />{/if}
{/key}
