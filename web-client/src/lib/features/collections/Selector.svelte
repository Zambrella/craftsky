<script lang="ts">
	import './collection-checkbox.css';
	import { onMount } from 'svelte';
	import type { CraftskyAPI } from '../../api/client';
	import type { Collection } from './model';
	let {
		api,
		did,
		selection = [],
		change
	}: {
		api: CraftskyAPI;
		did: string;
		selection?: string[];
		change: (keys: string[]) => void;
	} = $props();
	let options = $state<Collection[]>(),
		failed = $state(false);
	async function load() {
		failed = false;
		let cursor: string | undefined;
		try {
			const all = [];
			do {
				const page = await api.collections.list(did, cursor);
				all.push(...page.items);
				cursor = page.cursor ?? undefined;
			} while (cursor);
			options = all;
		} catch {
			failed = true;
		}
	}
	onMount(() => {
		void load();
	});
</script>

{#if failed}<button type="button" onclick={load}>
		Retry loading collections
	</button>
{:else if !options}
	<p role="status">Loading collections…</p>
{:else if !options.length}
	<p>
		You don’t have any collections yet. Create one on your profile to group your
		projects.
	</p>
{:else}
	<div class="collection-options">
		{#each options as row (row.rkey)}
			<label>
				<span>{row.name}</span>
				<input
					class="collection-checkbox"
					type="checkbox"
					checked={selection.includes(row.rkey)}
					onchange={(e) =>
						change(
							e.currentTarget.checked
								? [...selection, row.rkey]
								: selection.filter((k) => k !== row.rkey)
						)}
				/>
			</label>{/each}
	</div>
{/if}

<style>
	.collection-options {
		min-width: 0;
	}
	.collection-options label {
		display: flex;
		flex-direction: row;
		align-items: center;
		justify-content: space-between;
		min-height: 56px;
		gap: 4px;
		font-size: 16px;
		line-height: 1.5;
		font-weight: 400;
		letter-spacing: 0.5px;
		cursor: pointer;
		overflow-wrap: anywhere;
	}
</style>
