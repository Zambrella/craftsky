<script lang="ts">
	import { onDestroy, onMount, tick, type Snippet } from 'svelte';
	import {
		APIError,
		type CraftskyAPI,
		type ProjectHistoryDirection,
		type ProjectHistoryItem
	} from '#lib/api/client.ts';
	import { projectPostPath } from '#lib/project-links.ts';
	import { compactDate, fullTimestamp } from '#lib/public.ts';
	import StitchSpinner from '#lib/StitchSpinner.svelte';
	import { reportFailure } from '../diagnostics/client.ts';
	import { rememberPage } from '../shell/page-history';
	import { postAddress, visible } from './model';

	let {
		api,
		did,
		rkey,
		currentPostUri,
		commentsAnchor,
		children
	}: {
		api: CraftskyAPI;
		did: string;
		rkey: string;
		currentPostUri: string;
		commentsAnchor?: HTMLElement;
		children: Snippet;
	} = $props();

	type Side = {
		items: ProjectHistoryItem[];
		cursor?: string;
		loading: boolean;
		error: boolean;
		pages: number;
	};

	const controls = $props.id();
	const request = new AbortController();
	const historyView =
		rememberPage<Record<ProjectHistoryDirection, number>>('project-timeline');
	const directionLabels = { newer: 'Newer posts', older: 'Older posts' };
	const sides = $state<Record<ProjectHistoryDirection, Side>>({
		newer: { items: [], loading: false, error: false, pages: 0 },
		older: { items: [], loading: false, error: false, pages: 0 }
	});
	const hasRelatedPosts = $derived(
		sides.newer.items.length > 0 || sides.older.items.length > 0
	);
	const showSide = (side: Side) =>
		side.items.length > 0 || !!side.cursor || side.loading || side.error;
	let viewed = $state<HTMLElement>();

	onMount(() => {
		const pages = historyView?.value;
		void Promise.all([
			restore('newer', pages?.newer ?? 1),
			restore('older', pages?.older ?? 1)
		]).finally(() => historyView?.ready());
	});
	onDestroy(() => request.abort());

	async function restore(direction: ProjectHistoryDirection, pages: number) {
		await load(direction);
		const side = sides[direction];
		while (
			!request.signal.aborted &&
			!side.error &&
			side.cursor &&
			side.pages < pages
		) {
			await load(direction);
		}
	}

	async function load(direction: ProjectHistoryDirection) {
		const side = sides[direction];
		if (side.loading || request.signal.aborted) return;
		const headingID = controls + '-' + direction;
		const focused = document.activeElement;
		const keepFocus =
			focused?.id === headingID + '-load' ||
			focused?.id === headingID + '-retry';
		const after = side.cursor;
		side.loading = true;
		side.error = false;
		const read = (cursor?: string) =>
			api.posts.projectHistory(did, rkey, {
				direction,
				limit: 3,
				cursor,
				signal: request.signal
			});
		try {
			let restart = false;
			const result = await read(after).catch((cause) => {
				if (
					!after ||
					!(cause instanceof APIError) ||
					cause.code !== 'invalid_cursor'
				)
					throw cause;
				restart = true;
				return read();
			});
			if (request.signal.aborted) return;
			const anchor =
				commentsAnchor &&
				window.scrollY > 0 &&
				commentsAnchor.getBoundingClientRect().top < window.innerHeight
					? commentsAnchor
					: direction === 'newer' && (after || window.scrollY > 0)
						? viewed
						: undefined;
			const position = anchor?.getBoundingClientRect().top;
			const existing = restart ? [] : side.items;
			const page = result.items.filter(
				(item) => item.post.uri && item.post.uri !== currentPostUri
			);
			const ordered =
				direction === 'newer' ? [...page, ...existing] : [...existing, ...page];
			side.items = [
				...new Map(ordered.map((item) => [item.post.uri, item])).values()
			];
			side.cursor = result.cursor ?? undefined;
			side.pages = restart ? 1 : side.pages + 1;
			historyView?.save({ newer: sides.newer.pages, older: sides.older.pages });
			side.loading = false;
			await tick();
			if (request.signal.aborted) return;
			if (anchor && position !== undefined) {
				const offset = anchor.getBoundingClientRect().top - position;
				if (offset) window.scrollBy({ top: offset, behavior: 'instant' });
			}
		} catch (cause) {
			if (request.signal.aborted) return;
			void reportFailure(cause, 'social.Thread.action');
			side.error = true;
		} finally {
			if (!request.signal.aborted) {
				side.loading = false;
				if (keepFocus) {
					await tick();
					if (
						!request.signal.aborted &&
						document.activeElement === document.body
					) {
						const next = side.error ? '-retry' : side.cursor ? '-load' : '';
						document
							.getElementById(headingID + next)
							?.focus({ preventScroll: true });
					}
				}
			}
		}
	}

	function rowCopy(item: ProjectHistoryItem) {
		const kind =
			item.kind === 'projectUpdate' ? 'Project update' : 'Linked post';
		const post = item.post;
		if (!visible(post)) return { kind, caption: 'Post unavailable' };
		const href = postAddress(post.uri);
		if (post.moderation)
			return { kind, caption: 'Content warning', href, date: post.createdAt };
		const status =
			item.kind === 'projectUpdate'
				? post.project?.common.status
						?.trim()
						.replace(/^social\.craftsky\.feed\.defs#/, '')
				: undefined;
		return {
			kind,
			status: status === 'finished' || status === 'wip' ? status : undefined,
			caption: post.text.replace(/\s+/g, ' ').trim(),
			href,
			date: post.createdAt
		};
	}
</script>

{#snippet loadButton(direction: ProjectHistoryDirection, side: Side)}
	{#if side.cursor && !side.error}
		<button
			id={controls + '-' + direction + '-load'}
			type="button"
			class="timeline-button"
			disabled={side.loading}
			aria-busy={side.loading}
			aria-label={'Load ' + direction + ' posts'}
			onclick={() => load(direction)}
		>
			<span class="load-indicator">
				{#if side.loading}<StitchSpinner
						label={'Loading ' + direction + ' posts'}
					/>
				{:else}<span aria-hidden="true">
						{direction === 'newer' ? '↑' : '↓'}
					</span>{/if}
			</span>
			Load {direction} posts
		</button>
	{/if}
{/snippet}

{#snippet list(direction: ProjectHistoryDirection)}
	{@const side = sides[direction]}
	{#if showSide(side)}
		<section
			aria-labelledby={controls + '-' + direction}
			aria-busy={side.loading}
		>
			<h2 id={controls + '-' + direction} class="visually-hidden" tabindex="-1">
				{directionLabels[direction]}
			</h2>
			{#if direction === 'newer' && side.cursor && !side.error}
				<header>
					{@render loadButton(direction, side)}
				</header>
			{/if}
			{#if side.loading && !side.cursor && !side.items.length}
				<p class="timeline-feedback" role="status">
					Loading {direction} posts…
				</p>
			{/if}
			{#if side.error}
				<div class="timeline-feedback">
					<p role="status">Could not load {direction} posts.</p>
					<button
						id={controls + '-' + direction + '-retry'}
						type="button"
						class="timeline-button"
						onclick={() => load(direction)}
					>
						Try again
					</button>
				</div>
			{/if}
			{#if side.items.length > 0}
				<ol>
					{#each side.items as item (item.post.uri)}
						{@const row = rowCopy(item)}
						<li
							class="entry"
							class:project-update={item.kind === 'projectUpdate'}
						>
							<svelte:element
								this={row.href ? 'a' : 'div'}
								href={row.href ? projectPostPath(row.href) : undefined}
								class="entry-content"
							>
								<div class="entry-heading">
									<h3>
										{row.kind}
										{#if row.status}<span class="status-badge {row.status}">
												{row.status === 'finished' ? 'Finished' : 'WIP'}
											</span>{/if}
									</h3>
									{#if row.date}
										<time datetime={row.date} title={fullTimestamp(row.date)}>
											{compactDate(row.date)}
										</time>
									{/if}
								</div>
								{#if row.caption}<p class="entry-caption">{row.caption}</p>{/if}
							</svelte:element>
						</li>
					{/each}
				</ol>
			{/if}
			{#if direction === 'older' && side.cursor && !side.error}
				<footer>{@render loadButton(direction, side)}</footer>
			{/if}
		</section>
	{/if}
{/snippet}

<div class:timeline={hasRelatedPosts}>
	{@render list('newer')}
	<article class="viewed-post" bind:this={viewed} aria-current="true">
		{@render children()}
	</article>
	{@render list('older')}
</div>

<style>
	.timeline {
		--timeline-gutter: 16px;
		--timeline-rail-width: 1px;
		position: relative;
		margin-inline: 16px;
		padding-inline-start: var(--timeline-gutter);
	}
	.timeline::before {
		content: '';
		position: absolute;
		inset-block: 8px;
		inset-inline-start: 0;
		width: var(--timeline-rail-width);
		background: var(--hairline);
		pointer-events: none;
	}
	section {
		position: relative;
	}
	:not(.timeline) > section {
		margin-inline: 16px;
	}
	section header,
	section footer,
	.timeline-feedback {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 6px 12px;
		min-height: 44px;
		padding-block: 6px;
	}
	section header {
		justify-content: flex-end;
	}
	.timeline-button {
		display: inline-flex;
		align-items: center;
		gap: 5px;
		min-height: 36px;
		padding: 5px 10px;
		border: 1px solid var(--hairline);
		border-radius: 999px;
		background: var(--surface);
		box-shadow: none;
		color: var(--primary);
		font-size: 13px;
		font-weight: 600;
	}
	.timeline-button:hover {
		background: color-mix(in srgb, var(--primary) 8%, var(--surface));
	}
	.load-indicator {
		display: grid;
		place-items: center;
		inline-size: 14px;
		block-size: 14px;
	}
	.load-indicator :global(.stitch-spinner),
	.load-indicator :global(.stitch-spinner svg) {
		inline-size: 100%;
		block-size: 100%;
	}
	.timeline-button:focus-visible,
	a.entry-content:focus-visible {
		outline: 2px solid var(--primary);
		outline-offset: 2px;
	}
	ol {
		list-style: none;
		margin: 0;
		padding: 0;
	}
	.entry {
		position: relative;
	}
	.entry + .entry {
		border-block-start: 1px solid var(--hairline);
	}
	.entry::before,
	.timeline .viewed-post::before {
		--marker-size: 9px;
		content: '';
		position: absolute;
		inset-inline-start: calc(
			var(--timeline-rail-width) / 2 - var(--timeline-gutter) -
				var(--marker-size) / 2
		);
		inset-block-start: 20px;
		box-sizing: border-box;
		inline-size: var(--marker-size);
		block-size: var(--marker-size);
		background: var(--surface);
		border: 1.5px solid var(--ink-3);
		border-radius: 50%;
	}
	.entry.project-update::before {
		border-radius: 2px;
		border-color: var(--primary);
	}
	.entry-content {
		display: block;
		padding: 8px 12px;
		color: var(--ink);
		text-decoration: none;
	}
	a.entry-content:hover {
		background: color-mix(in srgb, var(--primary) 8%, transparent);
	}
	.entry-heading {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 8px;
	}
	.entry-heading h3 {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 2px 6px;
		min-width: 0;
		margin: 0;
		font-size: 14px;
		font-weight: 600;
	}
	.entry-heading .status-badge {
		padding: 2px 6px;
		border-width: 1.2px;
		font-size: 11px;
		line-height: 1.2;
	}
	.entry-heading time {
		flex-shrink: 0;
	}
	.entry-heading time,
	.entry-caption,
	.timeline-feedback {
		color: var(--ink-2);
	}
	.entry-heading time,
	.entry-caption {
		font-size: 13px;
		line-height: 1.45;
	}
	.timeline-feedback {
		font-size: 12px;
	}
	.timeline-feedback p {
		margin: 0;
	}
	.entry-caption {
		display: -webkit-box;
		-webkit-box-orient: vertical;
		-webkit-line-clamp: 2;
		line-clamp: 2;
		overflow: hidden;
		overflow-wrap: anywhere;
		margin: 2px 0 0;
	}
	.project-update .entry-caption {
		-webkit-line-clamp: 1;
		line-clamp: 1;
	}
	.timeline .viewed-post {
		position: relative;
		margin-block: 12px 8px;
	}
	.timeline .viewed-post::before {
		--marker-size: 13px;
		inset-block-start: 17.5px;
		border: 1px solid var(--primary);
		background: var(--primary);
		box-shadow: inset 0 0 0 2px var(--surface);
	}
	.timeline .viewed-post :global(.member-post) {
		margin-inline: 0;
		margin-block-start: 0;
	}
</style>
