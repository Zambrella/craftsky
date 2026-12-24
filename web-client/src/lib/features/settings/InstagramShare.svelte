<script lang="ts">
	import { onDestroy } from 'svelte';
	import type { CraftskyAPI, Profile } from '#lib/api/client.ts';
	import ProfileShareCard from '../social/ProfileShareCard.svelte';
	import { Work } from './work.svelte';

	let { api, owner }: { api: CraftskyAPI; owner: string } = $props();
	const work = new Work('settings.Instagram.action');
	let profile = $state<Profile>();
	let trigger = $state<HTMLButtonElement>();
	onDestroy(() => work.dispose());
</script>

<section class="panel">
	<h2>Help your Instagram followers find you</h2>
	<p>
		Share your profile card on Instagram so your followers can find you on
		CraftSky.
	</p>
	<button
		bind:this={trigger}
		class="primary filled-pill"
		disabled={work.busy}
		aria-busy={work.busy}
		onclick={() =>
			work.run(
				() => api.profiles.me(),
				(me) => (profile = me),
				''
			)}
	>
		Share profile card
	</button>
	{#if work.error}<p role="alert">{work.error}</p>{/if}
</section>

{#if profile && profile.did === owner}
	<ProfileShareCard
		{profile}
		returnFocus={trigger}
		onClose={() => (profile = undefined)}
	/>
{/if}

<style>
	.panel {
		display: grid;
	}
	.panel h2 {
		font-size: 16px;
		line-height: 1.3;
		margin-bottom: 8px;
	}
	.panel p {
		font-size: 14px;
	}
	.panel [role='alert'] {
		margin-top: 8px;
	}
</style>
