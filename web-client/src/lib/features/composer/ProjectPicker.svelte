<script lang="ts">
	import type { CraftskyAPI, ProjectTarget } from '#lib/api/client.ts';
	import Icon from '../shell/Icon.svelte';
	import PostSummary from '../social/PostSummary.svelte';
	import { reportFailure } from '../diagnostics/client.ts';
	let {
		api,
		choosingMake,
		onchoose
	}: {
		api: CraftskyAPI;
		choosingMake?: string;
		onchoose: (project: ProjectTarget) => void;
	} = $props();
	const disabled = $derived(choosingMake !== undefined);
	let query = $state('');
	let items = $state<ProjectTarget[]>([]);
	let cursor = $state<string>();
	let loading = $state(true);
	let failed = $state(false);
	let retry = $state(0);
	let controller: AbortController | undefined;
	const searchId = $props.id();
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
				includePost: true,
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

	function summaryFor(item: ProjectTarget) {
		if (item.post) return item.post;
		const thumbnail =
			item.thumbnail?.thumb || item.thumbnail?.url || item.thumbnail?.fullsize;
		return {
			createdAt: item.publishedAt,
			text: '',
			images: thumbnail ? [{ thumb: thumbnail, alt: '' }] : undefined
		};
	}
</script>

<section class="project-picker" aria-label="Choose a project to update">
	<label for={searchId} class="visually-hidden">Search your projects</label>
	<div class="project-search">
		<span class="search-icon" aria-hidden="true"><Icon name="search" /></span>
		<input
			id={searchId}
			type="search"
			style:padding-inline-start="calc(var(--field-padding-inline) + 28px)"
			placeholder="Search your projects"
			autocomplete="off"
			bind:value={query}
			{disabled}
		/>
	</div>
	<div class="composer-scroll project-results" aria-busy={loading}>
		{#if items.length}
			<ul aria-label="Your projects">
				{#each items as item (item.makeUri)}
					<li>
						<PostSummary
							post={summaryFor(item)}
							selection={{
								label: item.displayName,
								onclick: () => onchoose(item),
								loading: choosingMake === item.makeUri,
								disabled
							}}
						/>
					</li>
				{/each}
			</ul>
		{/if}
		{#if loading}<p role="status">Finding projects…</p>{/if}
		{#if failed}
			<p role="status">Projects could not load.</p>
			<button
				class="picker-action"
				type="button"
				onclick={() => retry++}
				{disabled}
			>
				Try again
			</button>
		{:else if !loading && !items.length}
			<p role="status">
				{query.trim()
					? 'No matching projects.'
					: 'You haven’t shared any projects yet.'}
			</p>
		{/if}
		{#if cursor && !failed}
			<button
				class="picker-action"
				type="button"
				disabled={disabled || loading}
				onclick={() =>
					controller && load(api, query.trim(), controller.signal, cursor)}
			>
				Load more projects
			</button>
		{/if}
	</div>
</section>

<style>
	.project-picker {
		flex: 1;
		min-height: 0;
		display: flex;
		flex-direction: column;
	}
	.project-search {
		position: relative;
		margin: 12px 16px 0;
	}
	.search-icon {
		position: absolute;
		inset-block: 0;
		inset-inline-start: var(--field-padding-inline);
		display: grid;
		align-items: center;
		color: var(--ink-2);
		pointer-events: none;
	}
	.search-icon :global(svg) {
		width: 20px;
		height: 20px;
	}
	.project-results {
		padding: 0 4px max(12px, env(safe-area-inset-bottom));
	}
	ul {
		margin: 0;
		padding: 0;
		list-style: none;
	}
	li + li {
		border-top: 1px solid var(--hairline);
	}
	p {
		margin: 12px;
		color: var(--ink-2);
	}
	.picker-action {
		margin: 12px;
	}
</style>
