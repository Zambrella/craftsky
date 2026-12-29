<script lang="ts">
	import { onMount } from 'svelte';
	import Icon from '../shell/Icon.svelte';
	import type { CraftskyAPI } from '../../api/client';
	import { collectionPath, key, type Collection, type Tile } from './model';
	import { goto } from '$app/navigation';
	let { api, did, post }: { api: CraftskyAPI; did: string; post: string } =
		$props();
	let rows = $state<Collection[]>([]),
		seed = $state<Tile>(),
		open = $state(false),
		busy = $state(false),
		message = $state(''),
		selected = $state<string[]>([]);
	let loading = $state(true),
		failed = $state(false);
	let pending = $state<{ rkey: string; state: string }[]>([]);
	async function resolve(rkey: string, action: string) {
		busy = true;
		try {
			await api.collections.resolve(
				{ did, rkey },
				seed ? key(seed.makeUri) : post,
				action
			);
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
		let jobs: typeof pending = [];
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
			selected = all.filter((row) => row.contains).map((row) => row.rkey);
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
					message = 'A collection changed. Reload before editing.';
					return;
				}
				if (add && old.record.items.length >= 200) {
					message =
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
			open = false;
		} catch {
			message =
				'Some changes could not be saved. Check the collection and try again.';
		} finally {
			busy = false;
		}
	}
</script>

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
			<button
				disabled={busy || loading}
				onclick={() => resolve(job.rkey, 'retry')}
			>
				Retry addition
			</button><button
				disabled={busy || loading}
				onclick={() => resolve(job.rkey, 'dismiss')}
			>
				Dismiss
			</button>{/if}
	</p>
{/each}
{#if !open && message}<p role="alert">{message}</p>{/if}
{#if rows.some((row) => row.contains)}<nav aria-label="Part of">
		Part of
		{#each rows.filter((row) => row.contains) as row}<a
				href={collectionPath(row)}
			>
				<Icon name="collections" size={18} />
				<span>{row.name}</span>
			</a>{/each}
	</nav>{/if}
{#if seed}
	<button disabled={busy || loading} onclick={() => (open = !open)}>
		Add to collections
	</button>
	{#if open}<fieldset disabled={busy || loading}>
			<legend>Your collections</legend>
			{#each rows as row}<label>
					<input
						type="checkbox"
						value={row.rkey}
						bind:group={selected}
					/>{row.name}
				</label>{/each}
			<button onclick={save}>Save changes</button><button
				onclick={() =>
					goto('/compose/collection?post=' + encodeURIComponent(post))}
			>
				New collection
			</button>
			{#if message}<p role="alert">{message}</p>{/if}
		</fieldset>
	{/if}
{/if}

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
	fieldset {
		padding: 12px;
	}
	button {
		margin: 6px;
		text-decoration: underline;
	}
	button {
		cursor: pointer;
		padding: 8px;
	}
	label {
		display: block;
		padding: 8px;
	}
</style>
