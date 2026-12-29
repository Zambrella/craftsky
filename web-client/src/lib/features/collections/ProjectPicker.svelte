<script lang="ts">
	import PhotoPicker from './PhotoPicker.svelte';
	import { onDestroy } from 'svelte';
	import { label } from '#lib/public.ts';
	import { reorderRow } from '../social/reorder-row';
	import Icon from '../shell/Icon.svelte';
	import ProjectDetail from '../composer/ProjectDetail.svelte';
	import type { CraftskyAPI } from '../../api/client';
	import { chosen, key, move, type RecordData, type Tile } from './model';
	let {
		api,
		draft = $bindable(),
		pool = $bindable(),
		picking = $bindable(),
		manualCovers
	}: {
		api: CraftskyAPI;
		draft: RecordData;
		pool: Record<string, Tile>;
		picking: boolean;
		manualCovers: boolean;
	} = $props();
	let results = $state<string[]>([]),
		crafts = $state<Record<string, string>>({}),
		query = $state(''),
		filter = $state(''),
		cursor = $state<string>(),
		searching = $state(false);
	let searchError = $state('');
	let request = 0;
	onDestroy(() => {
		request++;
		clearTimeout(debounce);
	});
	let searchInput = $state<HTMLInputElement>();
	let expanded = $state('');
	let appliedQuery = $state('');
	let debounce: ReturnType<typeof setTimeout> | undefined;
	const craftOptions = $derived([
		...new Set(results.map((id) => crafts[id]).filter(Boolean))
	]);
	const selected = $derived(
		new Map(draft.items.map((item, i) => [item.make, i]))
	);
	const pinned = $derived(
		[...selected.keys()].filter(
			(id) =>
				(!filter || crafts[id] === filter) &&
				(!appliedQuery ||
					results.includes(id) ||
					pool[id]?.title?.toLowerCase().includes(appliedQuery.toLowerCase()))
		)
	);
	const projectIds = $derived([
		...pinned,
		...results.filter(
			(id) => !selected.has(id) && (!filter || crafts[id] === filter)
		)
	]);

	let announcement = $state('');
	function moveProject(from: number, to: number) {
		const make = pinned[from];
		const start = selected.get(make);
		const end = selected.get(pinned[to]);
		if (start === undefined || end === undefined || start === end) return;
		draft.items = move(draft.items, start, end);
		announcement = `${pool[make]?.title || 'Project'} moved to position ${end + 1} of ${draft.items.length}.`;
	}
	function reorderKey(event: KeyboardEvent, index: number) {
		if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') return;
		event.preventDefault();
		moveProject(index, index + (event.key === 'ArrowUp' ? -1 : 1));
	}
	function queueSearch() {
		clearTimeout(debounce);
		request++;
		searching = true;
		debounce = setTimeout(() => void search(), 300);
	}
	async function search(next?: string) {
		clearTimeout(debounce);
		const text = next ? appliedQuery : query.trim();
		const token = ++request;
		searching = true;
		searchError = '';
		try {
			const page = await api.collections.choices(text, next);
			if (token !== request) return;
			if (!next) {
				results = [];
				appliedQuery = text;
				filter = '';
			}
			for (const result of page.items) {
				const id = key(result.makeUri);
				pool[id] = {
					makeUri: result.makeUri,
					title: result.displayName,
					choices: result.choices
				};
				crafts[id] = result.craftType;
				if (!results.includes(id)) results.push(id);
			}
			cursor = page.cursor ?? undefined;
		} catch {
			if (token === request)
				searchError = 'Could not load projects. Try searching again.';
		} finally {
			if (token === request) searching = false;
		}
	}
	function toggle(make: string) {
		if (selected.has(make)) {
			if (expanded === make) expanded = '';
			draft.items = draft.items.filter((entry) => entry.make !== make);
			if (draft.cover?.make === make) draft.cover = undefined;
		} else if (draft.items.length < 200) draft.items.push({ make });
	}
</script>

<ProjectDetail
	title="Projects"
	icon="projectPost"
	backLabel="Back to collection"
	description={draft.items.length === 0
		? 'Choose projects for your collection'
		: draft.items.length === 1
			? '1 project selected'
			: `${draft.items.length} projects selected`}
	open={picking}
	onopen={() => {
		picking = true;
		if (!results.length && !searching) void search();
	}}
	onclose={() => (picking = false)}
>
	<form
		class="search-input-row"
		onsubmit={(e) => {
			e.preventDefault();
			searchInput?.blur();
			void search();
		}}
	>
		<div class="search-field">
			<Icon name="search" />
			<input
				type="search"
				placeholder="Find your projects"
				aria-label="Find your projects"
				autocomplete="off"
				autocorrect="off"
				spellcheck="false"
				bind:this={searchInput}
				bind:value={query}
				oninput={queueSearch}
			/>
			{#if query}
				<button
					type="button"
					class="clear-search icon-button"
					aria-label="Clear search"
					onclick={() => {
						query = '';
						searchInput?.focus();
						void search();
					}}
				>
					<span class="clear-circle">
						<Icon name="close" size={14} bold />
					</span>
				</button>
			{/if}
		</div>
		{#if query}
			<button
				type="button"
				class="cancel-search"
				onclick={() => {
					query = '';
					searchInput?.blur();
					void search();
				}}
			>
				Cancel
			</button>
		{/if}
	</form>
	{#if craftOptions.length > 1}
		<div class="crafts">
			{#each craftOptions as craft}
				<button
					aria-pressed={filter === craft}
					onclick={() => (filter = filter === craft ? '' : craft)}
				>
					{label(craft)}
				</button>
			{/each}
		</div>
	{/if}
	{#if searchError}<p class="composer-error" role="alert">
			{searchError}
		</p>{/if}
	<div class="results">
		<strong class="selection-count" aria-live="polite">
			{draft.items.length} of 200 selected
		</strong>
		{#if !manualCovers && draft.items.length}<p class="cover-hint">
				The first project sets the collection cover.
			</p>{/if}
		<span class="visually-hidden" role="status">
			{announcement}
		</span>
		{#each projectIds as make, i (make)}
			{@const index = selected.get(make)}
			{@const entry = index === undefined ? undefined : draft.items[index]}
			{@const tile = pool[make]}
			{@const title = tile?.title || 'Unavailable project'}
			{@const media = chosen(tile?.choices ?? [], entry?.photo)}
			{@const photos = tile?.choices?.filter((m) => !m.video) ?? []}
			{@const canChoose =
				!!entry && (photos.length > 1 || (manualCovers && photos.length > 0))}
			{@const disabled = !entry && draft.items.length >= 200}
			<div
				use:reorderRow={{
					group: 'collection-projects',
					index: i,
					enabled: !!entry,
					onmove: moveProject
				}}
			>
				<div class="project-row">
					<input
						aria-label={title}
						type="checkbox"
						checked={!!entry}
						{disabled}
						onchange={() => toggle(make)}
					/>
					<button
						class="project-name"
						{disabled}
						aria-disabled={entry && !canChoose ? true : undefined}
						aria-expanded={canChoose ? expanded === make : undefined}
						onclick={() => {
							if (!entry) toggle(make);
							else if (canChoose) expanded = expanded === make ? '' : make;
						}}
					>
						{#if media}<img src={media.image.thumb} alt="" />{/if}
						<span>
							{media?.video ? '▶ ' : ''}{title}{#if canChoose}<small>
									Choose photo
								</small>{/if}
						</span>
						{#if canChoose}<Icon name="down" size={18} />{/if}
					</button>
					{#if entry && pinned.length > 1}
						<button
							type="button"
							class="drag-handle"
							aria-label={`Reorder ${title}`}
							aria-keyshortcuts="ArrowUp ArrowDown"
							title="Drag to reorder, or use the up and down arrow keys"
							onkeydown={(event) => reorderKey(event, i)}
						>
							<Icon name="reorder" />
						</button>
					{/if}
				</div>
				{#if entry && canChoose && expanded === make}
					<PhotoPicker
						choose={(photo) => (entry.photo = photo)}
						bind:draft
						{make}
						{photos}
						{media}
						{title}
						{manualCovers}
					/>
				{/if}
			</div>
		{/each}
		{#if searching}Loading projects…{:else if cursor}<button
				onclick={() => search(cursor)}
			>
				More projects
			</button>{:else if !projectIds.length && !searchError}No matching projects
			found.{/if}
	</div>
</ProjectDetail>

<style>
	:global(.composer) .search-input-row {
		flex-direction: row;
		display: flex;
		gap: 10px;
		align-items: center;
	}
	.search-field {
		min-width: 0;
		flex: 1;
		display: flex;
		align-items: center;
		gap: 16px;
		border: 1.5px solid var(--ink-3);
		border-radius: 14px;
		transform: translate(3px, 3px);
		margin-right: 3px;
		margin-bottom: 3px;
		transition:
			transform 120ms,
			box-shadow 120ms;
		padding: 0 12px;
		background: var(--surface);
	}
	.search-field:focus-within {
		border-color: var(--ink);
		outline: 2px solid var(--ink);
		outline-offset: -2px;
		box-shadow: 3px 3px var(--shadow);
		transform: none;
	}
	@media (prefers-reduced-motion: reduce) {
		.search-field {
			transition: none;
		}
	}
	.search-field input::-webkit-search-cancel-button {
		display: none;
	}
	.search-field > :global(svg) {
		flex-shrink: 0;
		color: var(--ink-2);
	}
	.search-input-row .clear-search {
		border: 0;
		padding: 8px 0 8px 8px;
		min-width: 32px;
		background: transparent;
		box-shadow: none;
	}

	:global(.composer) .search-input-row .cancel-search {
		border: 0;
		box-shadow: none;
		background: transparent;
		padding: 0;
		font-size: 14px;
		font-weight: 600;
		text-decoration: none;
		color: var(--primary);
	}

	.search-input-row .clear-circle {
		width: 20px;
		height: 20px;
		border: 2px solid currentColor;
		border-radius: 50%;
		display: grid;
		place-items: center;
	}
	/* The wrapper owns the focus ring and shadow, including the search icon. */
	:global(.composer) .search-input-row .search-field input[type='search'],
	:global(.composer)
		.search-input-row
		.search-field
		input[type='search']:is(:focus, :hover) {
		padding: 0;
		min-height: 53px;
		border: 0;
		border-radius: 0;
		background: transparent;
		outline: none;
		box-shadow: none;
	}
	.clear-circle :global(svg) {
		width: 14px;
		height: 14px;
	}
	.crafts,
	.project-row {
		display: flex;
		align-items: center;
		gap: 8px;
	}
	.crafts {
		flex-wrap: wrap;
	}
	.crafts button {
		min-height: 35px;
		padding: 6px 12px;
		font-size: 13px;
		line-height: 1.2;
		background: var(--surface);
	}
	.crafts button[aria-pressed='true'] {
		background: var(--primary);
		color: var(--on-primary, white);
	}
	.results {
		min-width: 0;
	}
	.selection-count {
		display: block;
		font-size: 15px;
		font-weight: 600;
		line-height: 1.2;
		color: var(--ink);
	}
	.results > div {
		border-bottom: 1px solid var(--hairline);
	}
	.project-row {
		gap: 0;
		padding: 10px 0;
	}
	.project-row input {
		appearance: none;
		width: 18px;
		height: 18px;
		border: 2px solid var(--ink-2);
		border-radius: 2px;
		background: transparent;
		margin: 0 15px;
		position: relative;
		flex: none;
		cursor: pointer;
	}
	/* Keep a 48px tap target around the 18px checkbox. */
	.project-row input::before {
		content: '';
		position: absolute;
		inset: -17px;
	}
	.project-row input:disabled {
		opacity: 0.5;
		cursor: default;
	}
	.project-row input:checked {
		background: var(--primary);
		border-color: var(--primary);
	}
	.project-row input:checked::after {
		content: '';
		position: absolute;
		inset: 0;
		background: var(--on-primary, white);
		clip-path: polygon(0 50%, 10% 40%, 36% 66%, 90% 12%, 100% 22%, 36% 86%);
	}
	@media (forced-colors: active) {
		.project-row input {
			appearance: auto;
		}
	}
	.project-row button {
		padding: 0;
		border: 0;
		box-shadow: none;
		background: transparent;
		border-radius: 10px;
		min-height: 48px;
	}
	.project-row .project-name {
		flex: 1;
		min-width: 0;
		justify-content: flex-start;
		text-align: left;
		font-size: 14px;
		line-height: 1.3;
		font-weight: 600;
	}
	.project-name span {
		flex: 1;
		min-width: 0;
		overflow-wrap: anywhere;
	}
	.project-name :global(svg) {
		flex: none;
		width: 14px;
		height: 14px;
	}
	.project-row .drag-handle {
		flex: 0 0 48px;
		touch-action: none;
		user-select: none;
		cursor: grab;
	}
	.drag-handle :global(svg) {
		display: none;
	}
	.drag-handle::before {
		content: '';
		width: 16px;
		height: 6px;
		box-sizing: border-box;
		border-block: 2px solid currentColor;
	}
	.project-name[aria-expanded] :global(svg) {
		stroke: currentColor;
		stroke-width: 12;
	}
	.project-name[aria-expanded='true'] :global(svg) {
		transform: rotate(180deg);
	}

	.cover-hint {
		margin: 0;
		font-size: 13px;
		line-height: 1.45;
		color: var(--ink-2);
	}
	.project-name small {
		display: block;
		font-size: 13px;
		color: var(--primary);
		font-weight: 600;
	}
	.project-row .project-name[aria-disabled='true'] {
		cursor: default;
		background: transparent;
	}
	.project-row img {
		margin-right: 2px;
		width: 48px;
		height: 48px;
		flex: none;
	}
	img {
		object-fit: cover;
		border-radius: 16px;
	}
</style>
