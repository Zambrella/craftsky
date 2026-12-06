<script lang="ts">
	import { onDestroy, tick } from 'svelte';
	import {
		APIError,
		type CraftskyAPI,
		type ProjectHistoryItem,
		type ProjectNavigation
	} from '#lib/api/client.ts';
	import { projectPostPath } from '#lib/project-links.ts';
	import { reportFailure } from '../diagnostics/client.ts';
	import MemberPost from './MemberPost.svelte';
	let {
		api,
		viewer,
		did,
		rkey,
		currentPostUri,
		navigation
	}: {
		api: CraftskyAPI;
		viewer?: string;
		did: string;
		rkey: string;
		currentPostUri: string;
		navigation: ProjectNavigation;
	} = $props();
	const controls = $props.id();
	let trigger = $state<HTMLButtonElement>();
	let heading = $state<HTMLHeadingElement>();
	let open = $state(false);
	let items = $state<ProjectHistoryItem[]>([]);
	let cursor = $state<string>();
	let loading = $state(false);
	let error = $state(false);
	let controller: AbortController | undefined;
	onDestroy(() => controller?.abort());
	async function load(after?: string) {
		controller?.abort();
		controller = new AbortController();
		const { signal } = controller;
		loading = true;
		error = false;
		try {
			const page = await api.posts.projectHistory(did, rkey, {
				limit: 20,
				cursor: after,
				signal
			});
			if (signal.aborted) return;
			const unique = new Map(
				(after ? items : []).map((item) => [item.post.uri, item])
			);
			for (const item of page.items) {
				if (item.post.uri !== currentPostUri) unique.set(item.post.uri, item);
			}
			items = [...unique.values()];
			cursor = page.cursor ?? undefined;
		} catch (cause) {
			if (signal.aborted) return;
			if (
				after &&
				cause instanceof APIError &&
				cause.code === 'invalid_cursor'
			) {
				await load();
				return;
			}
			void reportFailure(cause, 'social.Thread.action');
			error = true;
		} finally {
			if (!signal.aborted) loading = false;
		}
	}
	async function toggle() {
		open = !open;
		if (!open) {
			controller?.abort();
			loading = false;
			await tick();
			trigger?.focus();
			return;
		}
		void load();
		await tick();
		heading?.focus();
	}
</script>

<nav aria-label="Project history navigation">
	{#if navigation.previousPost}<a
			href={projectPostPath(navigation.previousPost)}>Previous update</a
		>{/if}
	{#if navigation.latestPost}<a href={projectPostPath(navigation.latestPost)}
			>Latest update</a
		>{/if}
	{#if navigation.hasHistory}<button
			type="button"
			bind:this={trigger}
			aria-expanded={open}
			aria-controls={controls}
			onclick={toggle}>All posts about this project</button
		>{/if}
</nav>
<section
	id={controls}
	hidden={!open}
	aria-labelledby={`${controls}-heading`}
	aria-busy={loading}
>
	{#if open}
		<h2 id={`${controls}-heading`} bind:this={heading} tabindex="-1">
			All posts about this project
		</h2>
		{#if loading}<p role="status">Loading project history…</p>{/if}
		{#if error}<p role="status">Project history could not load.</p>
			<button type="button" onclick={() => load()}>Try again</button>{/if}
		{#if !loading && !error && !items.length && !cursor}<p role="status">
				There are no other posts about this project.
			</p>{/if}
		{#each items as item (item.post.uri)}
			<div class="history-entry">
				<p>
					{item.kind === 'projectUpdate' ? 'Project update' : 'Linked post'}
				</p>
				<MemberPost value={item.post} {api} did={viewer} />
			</div>
		{/each}
		{#if cursor}<button
				type="button"
				disabled={loading}
				onclick={() => load(cursor)}>Load more posts</button
			>{/if}
		<button type="button" onclick={toggle}>Close project history</button>
	{/if}
</section>

<style>
	nav {
		display: flex;
		flex-wrap: wrap;
		gap: 10px 16px;
		align-items: center;
		padding: 12px 16px;
	}
	section {
		padding: 12px 16px;
	}
	section h2 {
		font-size: 1.08rem;
	}
	.history-entry {
		margin-block: 16px;
	}
	.history-entry > p {
		color: var(--ink-3);
		margin-bottom: 4px;
	}
</style>
