<script lang="ts">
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
	let options = $state<Collection[]>([]),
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
{:else if options.length}
	<details>
		<summary>Collections ({selection.length})</summary>
		<p>
			Projects are added after publication. Check the published project for any
			additions that need attention.
		</p>
		{#each options as row}<label>
				<input
					type="checkbox"
					checked={selection.includes(row.rkey)}
					onchange={(e) =>
						change(
							e.currentTarget.checked
								? [...selection, row.rkey]
								: selection.filter((k) => k !== row.rkey)
						)}
				/>{row.name}
			</label>{/each}
	</details>
{/if}

<style>
	details {
		margin: 10px 0;
	}
	summary,
	label {
		display: block;
		cursor: pointer;
		padding: 8px;
	}
	input {
		margin-right: 8px;
	}
</style>
