<script lang="ts">
	import { getContext, onMount } from 'svelte';
	import { goto, pushState, replaceState } from '$app/navigation';
	import { page } from '$app/state';
	import type { CraftskyAPI, PostPresentation } from '#lib/api/client.ts';
	import {
		signInContext,
		type RequestSignIn
	} from '../browsing/account-action';
	import { pageHistoryContext, type PageHistory } from '../shell/page-history';
	import SingleSelect from '#lib/SingleSelect.svelte';
	import MultiSelect from '#lib/MultiSelect.svelte';
	import Icon from '../shell/Icon.svelte';
	import CraftBadge from '../../CraftBadge.svelte';
	import { notify } from './toasts.svelte';
	import ChoiceMenu from './ChoiceMenu.svelte';
	import MemberPost from './MemberPost.svelte';
	import EmptyState from './EmptyState.svelte';
	import Skeleton from './Skeleton.svelte';
	import { craftFeeds } from './craft-feeds';
	import { filterFamilies } from './filter-model';
	import {
		advancedLink,
		challengeCriteria,
		detailChoices,
		encodeCriteria,
		decodeCriteria,
		dateBounds,
		terms,
		summary,
		summaryParts,
		matchMode,
		shared,
		details,
		dates,
		media,
		authors,
		sorts,
		type Criteria
	} from './advanced-search';

	let { api, did }: { api: CraftskyAPI; did?: string } = $props();
	const guest = $derived(api.audience === 'guest');
	const signIn = getContext<RequestSignIn | undefined>(signInContext);
	const history = getContext<PageHistory | undefined>(pageHistoryContext);
	function options(labels: Record<string, string>) {
		return Object.entries(labels).map(([id, label]) => ({ id, label }));
	}
	const inputs = [
		{ label: 'Keywords and hashtags', words: 'keywords', tags: 'hashtags' },
		{
			label: 'Exclude keywords and hashtags',
			words: 'excludedKeywords',
			tags: 'excludedHashtags'
		}
	] as const;
	type RunMode = 'sort' | 'submit' | 'refresh' | 'more' | 'link';
	let draft = $state<Criteria>({ v: 1 }),
		text = $state(['', '']),
		applied = $state<Criteria>(),
		posts = $state<PostPresentation[]>([]),
		cursor = $state<string | null>(),
		submittedText = $state<string[]>([]),
		pending = $state<RunMode>(),
		notice = $state(''),
		error = $state(''),
		personal = $state(false);
	const editing = $derived(!applied || !!page.state.advancedFilters);
	let ready = $state(false);
	let expanded = $state(false);
	function editFilters() {
		if (!applied) return;
		restore(applied);
		text = [...submittedText];
		notice = '';
		error = '';
		pushState('#filters', { ...page.state, advancedFilters: true });
		window.scrollTo(0, 0);
	}
	let clearing = $state(false);
	$effect(() => {
		if (clearing && !page.state.advancedFilters) {
			clearing = false;
			reset();
		}
	});
	const busy = $derived(!!pending);
	// An aborted refresh has no reusable page, even when the list is empty.
	let hasPage = false;
	let controller: AbortController | undefined;
	const craft = $derived(draft.crafts?.length === 1 ? draft.crafts[0] : '');
	const reversedRange = $derived(
		!!(draft.from && draft.to && draft.from > draft.to)
	);
	const valid = $derived(
		draft.date === 'custom'
			? !!(draft.from && draft.to && !reversedRange)
			: !!(
					text.some((t) => t.trim()) ||
					draft.crafts?.length ||
					draft.postType ||
					draft.author ||
					draft.date ||
					draft.media
				)
	);
	const groups = $derived([...shared, ...(craft ? details : [])]);
	function restore(a: Criteria) {
		draft = structuredClone($state.snapshot(a));
		if (draft.sort === 'chronological') delete draft.sort;
		draft.keywordMode = matchMode(a);
		text = inputs.map(({ words, tags }) =>
			[
				...(a[words] ?? []),
				...(a[tags] ?? []).map((tag) => '#' + tag.replace(/^#/, ''))
			].join(' ')
		);
	}
	let resetCount = $state(0);
	function reset() {
		if (page.state.advancedFilters) {
			clearing = true;
			window.history.back();
			return;
		}
		controller?.abort();
		pending = undefined;
		applied = undefined;
		posts = [];
		cursor = null;
		hasPage = false;
		resetCount++;
		if (page.url.search) replaceState('/search/advanced', page.state);
		window.scrollTo(0, 0);
		restore({ v: 1 });
		error = '';
		notice = '';
		personal = false;
		submittedText = [];
	}
	function changeCraft(values: string[]) {
		draft.crafts = values;
		const next = { ...draft.projectFilters };
		for (const key of details)
			if (next[key]) {
				delete next[key];
				notice = 'Craft-specific filters cleared because the crafts changed.';
			}
		draft.projectFilters = next;
	}
	function detail(key: string, values: string[]) {
		const next = { ...draft.projectFilters };
		if (values.length) {
			next[key] = values;
			draft.postType = 'projects';
		} else delete next[key];
		draft.projectFilters = next;
	}
	const hasKeywords = $derived(
		terms(text[0]).some((term) => !term.startsWith('#'))
	);
	function updateTerms(i: number, value: string) {
		text[i] = value;
	}
	function submit() {
		const a = $state.snapshot(draft);
		inputs.forEach(({ words, tags }, i) => {
			const parts = terms(text[i]);
			// Preserve keyword order when reopening a search.
			const plain = parts.filter((term) => !term.startsWith('#'));
			if (words === 'excludedKeywords') plain.sort();
			const hashtags = [
				...new Set(
					parts
						.filter((term) => term.startsWith('#'))
						.map((term) => term.slice(1).toLowerCase())
				)
			].sort();
			if (plain.length) a[words] = plain;
			else delete a[words];
			if (hashtags.length) a[tags] = hashtags;
			else delete a[tags];
		});
		if (a.hashtags?.length)
			a.hashtagMode = draft.keywordMode === 'any' ? 'any' : 'all';
		else delete a.hashtagMode;
		if (!hasKeywords || a.keywordMode !== 'any') delete a.keywordMode;
		if (hasKeywords && !a.sort && !applied?.keywords?.length)
			a.sort = 'relevant';
		if (!hasKeywords && a.sort === 'relevant') delete a.sort;
		if (!a.crafts?.length) delete a.crafts;
		if (a.sort === 'chronological') delete a.sort;
		for (const key of ['sort', 'author', 'media', 'date', 'postType'] as const)
			if (!a[key]) delete a[key];
		if (a.date !== 'custom') {
			delete a.from;
			delete a.to;
		}
		if (!Object.keys(a.projectFilters ?? {}).length) delete a.projectFilters;
		void run(a, 'submit');
	}
	function changeSort(sort: string) {
		if (!applied || busy || sort === (applied.sort || 'chronological')) return;
		const next = $state.snapshot(applied);
		if (sort === 'chronological') delete next.sort;
		else next.sort = sort;
		void run(next, 'sort');
	}
	async function run(a: Criteria, mode: RunMode, original?: string) {
		const more = mode === 'more';
		if (guest && a.author) {
			personal = true;
			// The parent guest runtime initializes its tab session on mount.
			queueMicrotask(() => {
				if (personal) signIn?.();
			});
			return;
		}
		controller?.abort();
		const request = (controller = new AbortController());
		error = '';
		notice = '';
		pending = mode;
		try {
			const token = original ?? encodeCriteria(a);
			const bounds = dateBounds(a);
			if (mode === 'submit' || mode === 'link' || mode === 'sort') {
				if (mode !== 'sort') expanded = false;
				applied = a;
				posts = [];
				cursor = null;
				hasPage = false;
				if (mode === 'submit' && page.state.advancedFilters)
					window.history.back();
				// Preserve the original text and chip order when editing a local search.
				if (mode === 'link') restore(a);
				if (mode !== 'sort') submittedText = [...text];
				window.scrollTo(0, 0);
			}
			const result = await api.search.advanced(token, bounds, {
				limit: 20,
				cursor: more ? cursor : undefined,
				signal: request.signal
			});
			if (request.signal.aborted) return;
			posts = more ? [...posts, ...result.items] : result.items;
			cursor = result.cursor;
			hasPage = true;
			if ((mode === 'submit' || mode === 'sort') && !guest)
				void api.search
					.saveRecent({
						type: 'advanced',
						displayLabel: Array.from(summary(a, { includeSort: true }))
							.slice(0, 120)
							.join(''),
						payload: a
					})
					.catch(() => {
						if (!request.signal.aborted)
							notice = 'Search history could not be saved.';
					});
		} catch (failure) {
			if (!request.signal.aborted)
				error =
					failure instanceof RangeError
						? 'This search is too long. Remove a few filters.'
						: 'Could not load results. Check the filters and dates or try again.';
		} finally {
			if (!request.signal.aborted) pending = undefined;
		}
	}
	type Editor = {
		draft: Criteria;
		text: string[];
		applied?: Criteria;
		editing: boolean;
		submittedText: string[];
	};
	type Results = {
		posts: PostPresentation[];
		cursor?: string | null;
	};
	onMount(() => {
		const params = page.url.searchParams;
		const { editor, results } =
			history?.advancedView<Editor, Results | undefined>(
				page.url.search === '?resume=1'
			) ?? {};
		let activeView = results?.beginLoad();
		const unsubscribe = results?.onInvalidate(() => {
			activeView = results?.beginLoad();
			controller?.abort();
			pending = undefined;
			posts = [];
			hasPage = false;
			cursor = null;
			if (applied) void run(applied, 'refresh');
		});
		const token = params.get('criteria');
		if (editor?.value) {
			({ draft, text, applied, submittedText } = editor.value);
			if (applied && editor.value.editing && !page.state.advancedFilters)
				pushState('#filters', { ...page.state, advancedFilters: true });
			if (applied && results?.value) {
				({ posts, cursor } = results.value);
				hasPage = true;
			} else if (applied) void run(applied, 'refresh');
		} else if (token !== null) {
			try {
				if (
					params.getAll('criteria').length !== 1 ||
					[...params.keys()].some((key) => key !== 'criteria')
				)
					throw new Error();
				const a = decodeCriteria(token);
				void run(a, 'link', token);
			} catch {
				error =
					'This search link is invalid. Clear the filters to start again.';
			}
		} else if (params.get('challenge-tag')) {
			restore(challengeCriteria(params.get('challenge-tag')!));
		} else if (params.get('craft')) {
			const choice = craftFeeds().find(
				(c) =>
					c.id === params.get('craft') ||
					c.id.split('#').pop() === params.get('craft')
			);
			if (choice) restore({ v: 1, crafts: [choice.id], postType: 'projects' });
		} else text[0] = params.get('q') ?? '';
		ready = true;
		editor?.ready();
		results?.ready();
		return () => {
			unsubscribe?.();
			controller?.abort();
			if (!personal && (!token || applied || resetCount)) {
				editor?.save(
					$state.snapshot({ draft, text, applied, editing, submittedText })
				);
				activeView?.save(
					hasPage
						? (JSON.parse(JSON.stringify({ posts, cursor })) as Results)
						: undefined
				);
			}
		};
	});
	async function copy() {
		if (!applied) return;
		try {
			await navigator.clipboard.writeText(
				'https://app.craftsky.social' + advancedLink(applied)
			);
			notify('Search link copied.');
		} catch {
			notice = 'Could not copy the link. Please try again.';
		}
	}
</script>

<header class="workspace-heading">
	{#if editing && applied}
		<button
			class="icon-button"
			aria-label="Back to results"
			onclick={() => window.history.back()}
		>
			<Icon name="back" />
		</button>
	{:else}
		<a
			class="icon-button"
			aria-label="Simple search"
			title="Simple search"
			href="/search"
			onclick={(event) => {
				const original = page.url.searchParams.get('q');
				if (
					!original ||
					event.metaKey ||
					event.ctrlKey ||
					event.shiftKey ||
					event.altKey
				)
					return;
				event.preventDefault();
				void goto('/search', { state: { simpleSearchDraft: original } });
			}}
		>
			<Icon name="back" />
		</a>
	{/if}
	<h1>{editing ? 'Advanced search' : 'Search results'}</h1>
	{#if !editing && applied}
		<div class="sort-action">
			<ChoiceMenu
				label="Sort results"
				triggerIcon="filter"
				disabled={busy}
				value={applied.sort || 'chronological'}
				options={[
					{
						value: 'relevant',
						label: sorts.relevant,
						icon: 'search',
						disabled: !applied.keywords?.length,
						description: applied.keywords?.length
							? undefined
							: 'Add a keyword or phrase to rank results.'
					},
					{ value: 'chronological', label: 'Latest', icon: 'clock' },
					{ value: 'oldest', label: sorts.oldest, icon: 'history' },
					{ value: 'popular', label: sorts.popular, icon: 'growth' }
				]}
				onchange={changeSort}
			/>
		</div>
	{/if}
</header>
<section class="advanced">
	{#if applied && !editing}
		{@const parts = summaryParts(applied)}
		{@const limit = 3}
		{@const crafts = applied.crafts ?? []}
		{@const labels = parts.slice(crafts.length, expanded ? undefined : limit)}
		{@const hidden = parts.length - limit}
		<div class="result-toolbar">
			<div class="summary">
				{#each expanded ? crafts : crafts.slice(0, limit) as craft}<span>
						<CraftBadge {craft} />
					</span>{/each}
				{#if labels.length}<span>{labels.join(' · ')}</span>{/if}
				{#if hidden > 0}<button
						class="more"
						aria-expanded={expanded}
						onclick={() => (expanded = !expanded)}
					>
						{expanded ? 'Show less' : '+' + hidden + ' more'}
					</button>{/if}
			</div>
			<div class="tools">
				<button class="button" disabled={busy} onclick={editFilters}>
					<Icon name="adjustments" size={18} bold />Edit filters
				</button>
				<button
					class="icon-button"
					aria-label="Copy search link"
					title="Copy search link"
					onclick={copy}
				>
					<Icon name="link" size={22} />
				</button>
			</div>
		</div>
	{/if}
	{#if personal}
		<p>Sign in to run this personal search.</p>
		<a href="/search/advanced">Start a new search</a>
		<button onclick={(event) => signIn?.(event.currentTarget)}>Sign in</button>
	{/if}
	{#if editing && !personal}
		{#key resetCount}
			<form
				inert={!ready || pending === 'submit' || pending === 'link'}
				onsubmit={(event) => {
					event.preventDefault();
					if (valid && !busy) submit();
				}}
			>
				{#each inputs as { label: name }, i}
					<div class="line" class:with-match={i === 0}>
						<label>
							<span>{name}</span><input
								type="text"
								disabled={!ready}
								spellcheck={true}
								placeholder={'#hastags, words or "exact phrases"'}
								value={text[i]}
								oninput={(e) => updateTerms(i, e.currentTarget.value)}
							/>
						</label>
						{#if terms(text[i]).length}
							<div class="terms">
								{#each terms(text[i]) as term}
									{@const chipLabel = term.replace(/^"(.+)"$/u, '$1')}
									<button
										type="button"
										aria-label={'Remove ' + name + ': ' + chipLabel}
										onclick={() =>
											updateTerms(
												i,
												terms(text[i])
													.filter((v) => v !== term)
													.join(' ')
											)}
									>
										<span>{chipLabel}</span><Icon name="close" size={18} bold />
									</button>
								{/each}
							</div>
						{/if}
						{#if i === 0}
							<SingleSelect
								label="Match terms"
								clearable={false}
								options={options({ all: 'All', any: 'Any' })}
								value={draft.keywordMode || 'all'}
								onchange={(value) => (draft.keywordMode = value)}
							/>
						{/if}
					</div>
				{/each}
				<SingleSelect
					label="Post type"
					clearable={false}
					options={options({
						'': 'All posts',
						regular: 'Regular posts',
						projects: 'Projects'
					})}
					value={draft.postType}
					onchange={(value) => {
						draft.postType = value;
						if (value !== 'projects') delete draft.projectFilters;
					}}
				/>
				<MultiSelect
					label="Crafts"
					placeholder=""
					options={craftFeeds()}
					values={draft.crafts ?? []}
					maximum={craftFeeds().length}
					onchange={changeCraft}
				/>
				{#if draft.postType !== 'regular'}
					<fieldset>
						<legend>Project filters</legend>
						{#each groups as key (key)}
							{#if key === 'selfDrafted'}
								<label class="toggle">
									<input
										type="checkbox"
										checked={!!draft.projectFilters?.selfDrafted}
										onchange={(e) =>
											detail(key, e.currentTarget.checked ? ['true'] : [])}
									/>Self drafted
								</label>
							{:else}
								{@const choices = detailChoices(key, craft)}
								{#if choices.length}
									<MultiSelect
										label={key === 'projectItem'
											? 'Project type'
											: (filterFamilies.find(([name]) => name === key)?.[1] ??
												key)}
										placeholder=""
										options={choices}
										values={draft.projectFilters?.[key] ?? []}
										onchange={(v) => detail(key, v)}
									/>
								{/if}
							{/if}
						{/each}
					</fieldset>
				{/if}
				<div class="pair">
					<SingleSelect
						label="Date posted"
						clearable={false}
						options={options({ '': 'Any time', ...dates })}
						value={draft.date}
						onchange={(value) => (draft.date = value)}
					/>
					{#if draft.date === 'custom'}
						<label>
							<span>From</span><input
								type="date"
								required
								max={draft.to}
								bind:value={draft.from}
							/>
						</label><label>
							<span>To</span><input
								type="date"
								required
								min={draft.from}
								aria-invalid={reversedRange}
								bind:value={draft.to}
							/>
						</label>
						{#if reversedRange}<p role="alert" class="range-error">
								To must be on or after From.
							</p>{/if}
					{/if}
					<SingleSelect
						label="Media"
						clearable={false}
						options={options({ '': 'Any', ...media })}
						value={draft.media}
						onchange={(value) => (draft.media = value)}
					/>
					<SingleSelect
						label="Posted by"
						clearable={false}
						options={options({ '': 'Everyone', ...authors })}
						value={draft.author}
						onchange={(value) => {
							if (guest && value) signIn?.();
							else draft.author = value;
						}}
					/>
				</div>
				<div class="actions submit">
					<button type="button" onclick={reset}>
						Clear all filters
					</button><button class="button" disabled={!valid || busy}>
						Show results
					</button>
				</div>
			</form>
		{/key}
	{/if}
	{#if notice}<p role="status">{notice}</p>{/if}
	{#if error}<p role="alert">{error}</p>{/if}
	{#if !editing && pending === 'more'}<p role="status">
			Loading results…
		</p>{:else if !editing && !busy && !error && applied && !posts.length}
		<EmptyState
			icon="search"
			title="No results found"
			detail="Try a different keyword or remove a filter."
		/>
	{/if}
</section>
{#if !editing}
	{#if busy && pending !== 'more'}<Skeleton kind="posts" />{/if}
	{#each posts as post (post.uri)}<MemberPost
			value={post}
			{api}
			{did}
			onRemove={() => (posts = posts.filter((item) => item.uri !== post.uri))}
		/>{/each}
	{#if cursor && applied}<button
			disabled={busy}
			onclick={() => applied && run(applied, 'more')}
		>
			Load more
		</button>{/if}
{/if}

<style>
	.range-error {
		grid-column: 1 / -1;
		color: var(--red-ink);
		margin: 0;
	}
	.sort-action {
		margin-inline-start: auto;
	}
	.workspace-heading {
		justify-content: flex-start;
		gap: 20px;
		padding-inline-start: 4px;
	}
	.advanced {
		padding: 16px;
		overflow-wrap: anywhere;
		--search-inset: calc(
			var(--guest-banner-height, 0px) + var(--guest-navigation-height, 0px)
		);
	}
	form,
	fieldset,
	.line,
	.pair {
		display: grid;
		min-width: 0;
		gap: 16px;
		grid-template-columns: minmax(0, 1fr);
	}
	label:not(.toggle) {
		gap: var(--field-label-gap);
		font-weight: 700;
		line-height: 1.3;
		padding: 0 3px 3px 0;
	}
	label:not(.toggle) input:not(:focus) {
		transform: translate(3px, 3px);
	}
	form :global(input) {
		scroll-margin-block: 96px calc(var(--search-inset) + 88px);
	}
	fieldset {
		border: 0;
		margin: 0;
		padding: 0;
	}
	legend {
		padding: 0;
		margin-bottom: 16px;
		font-weight: 600;
		font-size: 1.125rem;
	}
	.actions,
	.toggle,
	.terms {
		display: flex;
		align-items: center;
		flex-wrap: wrap;
		gap: 8px;
	}
	.toggle {
		flex-direction: row-reverse;
		justify-content: space-between;
		min-height: 56px;
		padding-inline: 16px 28px;
		font-weight: 400;
	}
	.terms button span {
		min-width: 0;
	}
	.terms button {
		max-width: 100%;
		overflow-wrap: anywhere;
	}
	.actions button:not(.button) {
		background: transparent;
		color: var(--primary);
		border: 0;
	}
	.actions button:not(.button):hover {
		background: var(--primary-soft);
	}
	.submit {
		position: sticky;
		bottom: var(--search-inset);
		background: var(--paper);
		padding: 12px;
		margin: 0 -16px -16px;
		justify-content: space-between;
		z-index: 2;
	}
	.submit .button:disabled {
		background: color-mix(in srgb, var(--ink) 12%, var(--paper));
		color: var(--ink-3);
		box-shadow: none;
		border-color: transparent;
		opacity: 1;
		transform: none;
	}
	.workspace-heading h1 {
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
		min-width: 0;
	}
	.workspace-heading:has(.sort-action) {
		gap: 8px;
	}
	.result-toolbar {
		display: grid;
		grid-template-columns: minmax(0, 1fr) auto;
		align-items: start;
		gap: 8px;
		margin-bottom: 8px;
	}
	.summary {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 4px 8px;
		font-size: 14px;
	}
	.summary > span {
		display: flex;
		align-items: center;
		min-width: 0;
	}
	.summary > span:first-child {
		min-height: 48px;
	}
	.tools {
		display: flex;
		align-items: center;
		gap: 4px;
	}
	.tools .button {
		gap: 8px;
		padding: 8px 12px;
		color: var(--ink);
		background: var(--surface);
	}
	.tools .button:hover {
		background: color-mix(in srgb, var(--ink) 8%, var(--surface));
	}
	.tools .button:active {
		background: color-mix(in srgb, var(--ink) 18%, var(--surface));
	}
	.tools .icon-button,
	.more {
		color: var(--primary);
	}
	.more {
		padding: 0;
		background: transparent;
		border: 0;
		min-height: 28px;
		font-size: 14px;
	}
	.advanced:has(.result-toolbar) {
		padding-block: 8px 0;
	}
	@media (min-width: 600px) {
		.line.with-match {
			grid-template-columns: minmax(0, 1fr) 160px;
		}
		.line .terms {
			grid-column: 1;
			grid-row: 2;
		}
		.pair {
			grid-template-columns: repeat(2, minmax(0, 1fr));
		}
	}
</style>
