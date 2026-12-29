<script lang="ts">
	import { onMount, untrack } from 'svelte';
	import type { CraftskyAPI } from '../../api/client';
	import { collectionPath, move, type Collection } from './model';
	import { goto } from '$app/navigation';
	import Cover from './Cover.svelte';
	let {
		api,
		did,
		owner,
		initial
	}: {
		initial?: import('../../api/types').Page<Collection>;
		api: CraftskyAPI;
		did: string;
		owner: boolean;
	} = $props();
	const snapshot = untrack(() => initial);
	let rows = $state<Collection[]>(snapshot?.items ?? []),
		cursor = $state<string | undefined>(snapshot?.cursor ?? undefined),
		busy = $state(false),
		error = $state(''),
		arranging = $state(false);
	async function load(next?: string, all = false) {
		busy = true;
		error = '';
		try {
			let staged = next ? [...rows] : [];
			do {
				const page = await api.collections.list(did, next);
				staged.push(...page.items);
				next = page.cursor ?? undefined;
			} while (next && (all || !staged.length));
			rows = staged;
			cursor = next;
		} catch {
			error = 'Could not load collections.';
		} finally {
			busy = false;
		}
	}
	onMount(() => {
		if (!snapshot || (!rows.length && cursor)) void load(cursor);
	});
	async function arrange() {
		if (!arranging && cursor) await load(cursor, true);
		if (!cursor && !busy) arranging = !arranging;
	}
	async function reorder(from: number, to: number) {
		busy = true;
		error = '';
		try {
			const sorted = move(rows, from, to);
			const current = await Promise.all(
				sorted.map((row) => api.collections.get(row))
			);
			for (const [i, item] of current.entries()) {
				if (!item.record || item.cid !== sorted[i].cid) throw Error();
				if (item.record.position !== i)
					await api.collections.save(
						{ ...item.record, position: i },
						crypto.randomUUID(),
						item
					);
			}
			rows = sorted;
			arranging = false;
			await load(undefined, true);
		} catch {
			arranging = false;
			await load(undefined, true);
			error = 'Order may have changed. Check the saved order and try again.';
		} finally {
			busy = false;
		}
	}
</script>

{#if owner || rows.length || cursor || error}
	<section aria-label="Collections">
		{#if owner && rows.length > 1}<button disabled={busy} onclick={arrange}>
				{arranging ? 'Done' : 'Arrange collections'}
			</button>{/if}
		<div class="strip">
			{#if owner}<button
					class="new"
					onclick={() => goto('/compose/collection')}
				>
					<svg
						aria-hidden="true"
						width="36"
						height="36"
						viewBox="0 0 24 24"
						fill="none"
						stroke="currentColor"
						stroke-width="2"
					>
						<circle cx="12" cy="12" r="9" />
						<path d="M7 12h10M12 7v10" />
					</svg>
					<span>New collection</span>
				</button>{/if}
			{#each rows as row, i (row.rkey)}
				<div>
					<a href={collectionPath(row)}>
						<b>
							{#if row.cover}<Cover
									media={row.cover}
									x={row.x}
									y={row.y}
								/>{:else}Empty{/if}
						</b>{row.name}
					</a>
					{#if arranging}<button
							disabled={busy || !i}
							aria-label={'Move ' + row.name + ' earlier'}
							onclick={() => reorder(i, i - 1)}
						>
							←
						</button><button
							disabled={busy || i === rows.length - 1}
							aria-label={'Move ' + row.name + ' later'}
							onclick={() => reorder(i, i + 1)}
						>
							→
						</button>{/if}
				</div>
			{/each}
			{#if cursor}<button disabled={busy} onclick={() => load(cursor)}>
					More collections
				</button>{/if}
		</div>
		{#if error}<p role="alert">
				{error}
				<button onclick={() => load(undefined, arranging)}>Retry</button>
			</p>{/if}
	</section>
{/if}

<style>
	.strip {
		display: flex;
		gap: 16px;
		overflow-x: auto;
		/* The centred 88px cover adds 5px inside its 98px tile. */
		padding: 4px 2px 12px 11px;
		text-align: center;
		align-items: start;
	}
	.strip > div,
	.new {
		flex: 0 0 98px;
		overflow-wrap: anywhere;
		font-size: 0.875rem;
	}
	b {
		display: grid;
		place-items: center;
		width: 88px;
		height: 88px;
		border-radius: 26px;
		overflow: hidden;
		background: color-mix(in srgb, currentColor 8%, transparent);
		margin: 0 auto 6px;
	}
	.strip .new {
		display: grid;
		grid-template-rows: 88px auto;
		place-items: center;
		gap: 6px;
		padding: 0;
		border: 0;
		border-radius: 16px;
		box-shadow: none;
		background: transparent;
		color: var(--primary);
		font:
			600 15px/1.2 Outfit,
			system-ui,
			sans-serif;
		text-align: center;
		overflow-wrap: normal;
	}
	.new span {
		max-width: 84px;
	}
	.strip .new:hover {
		background: color-mix(in srgb, currentColor 8%, transparent);
	}
	.strip .new:active {
		background: color-mix(in srgb, currentColor 16%, transparent);
	}
	a {
		display: block;
		line-height: 1.2;
		color: inherit;
		text-decoration: none;
		font-weight: 600;
	}
	button {
		cursor: pointer;
		min-height: 36px;
		min-width: 36px;
	}
	button:disabled {
		opacity: 0.45;
	}
</style>
