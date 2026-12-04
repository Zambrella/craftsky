<script lang="ts">
	import type { CraftskyAPI, ProjectTarget } from '#lib/api/client.ts';
	import Icon from '../shell/Icon.svelte';
	import { reportFailure } from '../diagnostics/client.ts';
	let {
		api,
		disabled = false,
		onchoose
	}: {
		api: CraftskyAPI;
		disabled?: boolean;
		onchoose: (project: ProjectTarget) => void;
	} = $props();
	let query = $state('');
	let items = $state<ProjectTarget[]>([]);
	let cursor = $state<string>();
	let loading = $state(true);
	let failed = $state(false);
	let retry = $state(0);
	let controller: AbortController | undefined;
	$effect(() => {
		const ownerAPI = api;
		const q = query.trim();
		void retry;
		controller = new AbortController();
		const { signal } = controller;
		items = [];
		cursor = undefined;
		loading = true;
		failed = false;
		const timer = setTimeout(() => void load(ownerAPI, q, signal), q ? 220 : 0);
		return () => {
			clearTimeout(timer);
			controller?.abort();
		};
	});
	async function load(
		ownerAPI: CraftskyAPI,
		q: string,
		signal: AbortSignal,
		after?: string
	) {
		loading = true;
		failed = false;
		try {
			const page = await ownerAPI.profiles.projectSuggestions(q, {
				limit: 20,
				cursor: after,
				signal
			});
			if (signal.aborted) return;
			const additions = new Map(items.map((item) => [item.makeUri, item]));
			for (const item of page.items) additions.set(item.makeUri, item);
			items = [...additions.values()];
			cursor = page.cursor ?? undefined;
		} catch (error) {
			if (signal.aborted) return;
			void reportFailure(error, 'composer.suggestions');
			failed = true;
		} finally {
			if (!signal.aborted) loading = false;
		}
	}
</script>

<section
	class="project-picker"
	aria-label="Choose a project to update"
	aria-busy={loading}
>
	<label
		>Search your projects<input
			type="search"
			bind:value={query}
			{disabled}
		/></label
	>
	{#if loading}<p role="status">Finding projects…</p>{/if}
	{#if failed}
		<p role="status">Projects could not load.</p>
		<button type="button" onclick={() => retry++} {disabled}>Try again</button>
	{:else if !loading && !items.length}<p role="status">
			{query.trim()
				? 'No matching projects.'
				: 'You haven’t shared any projects yet.'}
		</p>{/if}
	<ul>
		{#each items as item (item.makeUri)}
			<li>
				<button type="button" onclick={() => onchoose(item)} {disabled}>
					{#if item.thumbnail?.thumb || item.thumbnail?.url}<img
							src={item.thumbnail.thumb || item.thumbnail.url}
							alt=""
							loading="lazy"
						/>{:else}<Icon name="projectPost" />{/if}
					<span
						><strong>{item.displayName}</strong>{#if item.status}<small
								>{item.status.endsWith('#finished')
									? 'Finished'
									: 'In progress'}</small
							>{/if}</span
					>
				</button>
			</li>
		{/each}
	</ul>
	{#if cursor && !failed}<button
			type="button"
			disabled={disabled || loading}
			onclick={() =>
				controller && load(api, query.trim(), controller.signal, cursor)}
			>Load more projects</button
		>{/if}
</section>

<style>
	.project-picker {
		display: grid;
		gap: 12px;
	}
	label {
		display: grid;
		gap: 6px;
	}
	ul {
		padding: 0;
		display: grid;
		gap: 8px;
		list-style: none;
	}
	li button {
		display: flex;
		gap: 12px;
		align-items: center;
		text-align: left;
		width: 100%;
	}
	li img {
		height: 42px;
		width: 42px;
		object-fit: cover;
		border-radius: 6px;
	}
	li span {
		display: grid;
		gap: 2px;
	}
</style>
