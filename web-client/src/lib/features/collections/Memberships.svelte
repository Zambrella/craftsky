<script lang="ts">
	import { onMount, type Snippet } from 'svelte';
	import Icon from '../shell/Icon.svelte';
	import type { CraftskyAPI } from '../../api/client';
	import {
		collectionPath,
		key,
		type Collection,
		type CollectionPublicationTarget,
		type Tile
	} from './model';
	import './collection-checkbox.css';
	let {
		api,
		did,
		post,
		card
	}: {
		api: CraftskyAPI;
		did: string;
		post: string;
		card: Snippet<[onAddToCollections?: () => void]>;
	} = $props();
	let rows = $state<Collection[]>([]),
		seed = $state<Tile>(),
		busy = $state(false),
		message = $state(''),
		sheetError = $state(''),
		selected = $state<string[]>([]);
	let sheet: HTMLDialogElement;
	function edit() {
		message = '';
		sheetError = '';
		selected = rows.filter((row) => row.contains).map((row) => row.rkey);
		sheet.showModal();
	}
	let loading = $state(true),
		failed = $state(false);
	let pending = $state<CollectionPublicationTarget[]>([]);
	async function resolve(
		job: CollectionPublicationTarget,
		action: 'retry' | 'dismiss'
	) {
		busy = true;
		try {
			await api.collections.resolve({ did, rkey: job.rkey }, job.make, action);
			await load();
		} catch {
			message = 'Refresh the project to check the latest status.';
		} finally {
			busy = false;
		}
	}
	async function load() {
		loading = true;
		failed = false;
		message = '';
		let project: Tile | undefined;
		let jobs: typeof pending;
		let cursor: string | undefined;
		const all: Collection[] = [];
		try {
			do {
				const page = await api.collections.memberships(did, post, cursor);
				project ??= page.project;
				jobs = page.pending ?? [];
				all.push(...page.items);
				cursor = page.cursor ?? undefined;
			} while (cursor);
			seed = project;
			pending = jobs;
			rows = all;
		} catch {
			failed = true;
		} finally {
			loading = false;
		}
	}
	onMount(() => {
		void load();
	});
	async function save() {
		if (!seed) return;
		const make = key(seed.makeUri);
		busy = true;
		message = '';
		try {
			for (const row of rows) {
				const add = selected.includes(row.rkey);
				if (add === !!row.contains) continue;
				const old = await api.collections.get(row);
				if (!old.record || old.cid !== row.cid) {
					failed = true;
					sheet.close();
					message = 'A collection changed. Reload before editing.';
					return;
				}
				if (add && old.record.items.length >= 200) {
					sheetError =
						row.name + ' is full. Remove a project before adding another.';
					return;
				}
				const body = old.record;
				if (add) body.items.push({ make });
				else {
					body.items = body.items.filter((e) => e.make !== make);
					if (body.cover?.make === make) delete body.cover;
				}
				const saved = await api.collections.save(
					body,
					crypto.randomUUID(),
					old
				);
				row.cid = saved.cid;
				row.contains = add;
			}
			sheet.close();
		} catch {
			sheetError =
				'Some changes could not be saved. Check the collection and try again.';
		} finally {
			busy = false;
		}
	}
</script>

{@render card(
	seed && rows.length && !busy && !loading && !failed ? edit : undefined
)}

{#if failed}<p role="alert">
		Collections unavailable. <button onclick={load}>
			Retry loading collections
		</button>
	</p>
{:else if loading}<p role="status">Loading collections…</p>{/if}
{#each pending as job}
	<p>
		Your project is published. {rows.find((c) => c.rkey === job.rkey)?.name ??
			'Collection'} · {job.state === 'pending'
			? 'Adding project…'
			: job.state === 'full'
				? 'Collection is full'
				: job.state === 'missing'
					? 'Collection unavailable'
					: 'Addition not confirmed'}
		{#if job.state === 'pending'}<button
				disabled={busy || loading}
				onclick={load}
			>
				Refresh
			</button>{:else}
			<button disabled={busy || loading} onclick={() => resolve(job, 'retry')}>
				Retry addition
			</button><button
				disabled={busy || loading}
				onclick={() => resolve(job, 'dismiss')}
			>
				Dismiss
			</button>{/if}
	</p>
{/each}
{#if message}<p role="alert">{message}</p>{/if}
{#if rows.some((row) => row.contains)}<nav aria-label="Part of">
		Part of
		{#each rows.filter((row) => row.contains) as row}<a
				href={collectionPath(row)}
			>
				<Icon name="collections" size={18} />
				<span>{row.name}</span>
			</a>{/each}
	</nav>{/if}
<dialog
	class="craftsky-sheet"
	bind:this={sheet}
	aria-label="Add to collections"
	closedby={busy ? 'none' : 'any'}
	oncancel={(event) => {
		if (busy) event.preventDefault();
	}}
>
	<h2>Add to collections</h2>
	<div class="choices">
		{#each rows as row (row.rkey)}
			<label>
				<span>{row.name}</span>
				<input
					class="collection-checkbox"
					type="checkbox"
					value={row.rkey}
					bind:group={selected}
					disabled={busy}
				/>
			</label>
		{/each}
	</div>
	{#if sheetError}<p role="alert">{sheetError}</p>{/if}
	<button class="button" disabled={busy} onclick={save}>
		{busy ? 'Saving…' : 'Save'}
	</button>
	<button
		class="cancel"
		disabled={busy}
		onclick={() => {
			message = '';
			sheet.close();
		}}
	>
		Cancel
	</button>
</dialog>

<style>
	nav {
		display: flex;
		align-items: center;
		flex-wrap: wrap;
		gap: 8px 12px;
		margin: 12px 16px;
	}
	nav a {
		display: inline-flex;
		align-items: center;
		gap: 6px;
		color: var(--primary);
		font-weight: 600;
		overflow-wrap: anywhere;
	}
	nav a :global(svg) {
		flex: none;
	}
	p button {
		margin: 6px;
		text-decoration: underline;
		cursor: pointer;
		padding: 8px;
	}
	.craftsky-sheet {
		background: var(--paper);
		color: var(--ink);
		padding: 16px 16px max(16px, env(safe-area-inset-bottom));
		overflow: hidden;
	}
	.craftsky-sheet[open] {
		display: flex;
		flex-direction: column;
		gap: 8px;
	}
	h2 {
		margin: 0;
		font-size: 20px;
	}
	.choices {
		overflow-y: auto;
		overscroll-behavior: contain;
	}
	.choices label {
		flex-direction: row;
		align-items: center;
		justify-content: space-between;
		min-height: 56px;
		font-weight: 400;
		cursor: pointer;
		overflow-wrap: anywhere;
	}
	dialog button {
		flex: none;
		min-height: 48px;
		cursor: pointer;
	}
	.cancel {
		background: transparent;
		border: 0;
		color: var(--primary);
		font-weight: 600;
		box-shadow: none;
	}
</style>
