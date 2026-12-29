<script lang="ts">
	import { onMount } from 'svelte';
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
		let cursor: string | undefined;
		const all: Collection[] = [];
		try {
			do {
				const page = await api.collections.memberships(did, post, cursor);
				seed = page.project;
				pending = page.pending ?? [];
				all.push(...page.items);
				cursor = page.cursor ?? undefined;
			} while (cursor);
			rows = all;
			selected = all.filter((row) => row.contains).map((row) => row.rkey);
		} catch {
			message = 'Collections unavailable.';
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
				if (!old.record || old.cid !== row.cid) throw Error();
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
		{#if job.state === 'pending'}<button disabled={busy} onclick={load}>
				Refresh
			</button>{:else}
			<button disabled={busy} onclick={() => resolve(job.rkey, 'retry')}>
				Retry addition
			</button><button
				disabled={busy}
				onclick={() => resolve(job.rkey, 'dismiss')}
			>
				Dismiss
			</button>{/if}
	</p>
{/each}
{#if pending.length && message}<p role="alert">{message}</p>{/if}
{#if rows.some((row) => row.contains)}<nav aria-label="Part of">
		Part of
		{#each rows.filter((row) => row.contains) as row}<a
				href={collectionPath(row)}
			>
				{row.name}
			</a>{/each}
	</nav>{/if}
{#if seed}
	<button onclick={() => (open = !open)}>Add to collections</button>
	{#if open}<fieldset disabled={busy}>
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
	nav,
	fieldset {
		padding: 12px;
	}
	a,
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
