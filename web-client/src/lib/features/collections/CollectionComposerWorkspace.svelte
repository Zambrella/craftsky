<script lang="ts">
	import { getContext, onMount } from 'svelte';
	import type { CraftskyAPI } from '../../api/client';
	import { collectionPath, type Collection, type Tile } from './model';
	import Editor from './Editor.svelte';

	let {
		api,
		did,
		edit,
		post
	}: { api: CraftskyAPI; did: string; edit?: string; post: string | null } =
		$props();
	const origin = getContext<() => string | undefined>(
		'craftsky-composer-origin'
	)();
	const returnTo =
		getContext<(destination: string) => Promise<void>>('craftsky-return');
	const close = (destination?: string) =>
		returnTo(destination || origin || (old ? collectionPath(old) : '/profile'));
	let old = $state<Collection>();
	let seed = $state<Tile>();
	let failed = $state(false);

	async function load() {
		failed = false;
		try {
			if (edit !== undefined) {
				if (!edit) {
					failed = true;
					return;
				}
				const collection = await api.collections.get(
					{ did, rkey: edit },
					undefined,
					'edit'
				);
				if (!collection.record) {
					failed = true;
					return;
				}
				old = collection;
			} else if (post) {
				seed = (await api.collections.memberships(did, post)).project;
				if (!seed) failed = true;
			}
		} catch {
			failed = true;
		}
	}
	onMount(() => void load());
</script>

{#if failed}
	<p role="alert">Couldn’t open the collection editor.</p>
	<button onclick={load}>Try again</button>
	<button onclick={() => close()}>Cancel</button>
{:else if edit !== undefined ? old : !post || seed}
	<Editor {api} {old} {seed} {close} />
{:else}
	<p role="status">Loading collection…</p>
{/if}
