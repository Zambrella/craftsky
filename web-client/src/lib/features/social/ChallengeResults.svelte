<script lang="ts">
	import { onMount } from 'svelte';
	import type { CraftskyAPI, PostPresentation } from '../../api/client';
	import { challengePage } from './challenge-page';
	import { Work } from './work.svelte';
	import MemberPost from './MemberPost.svelte';
	import EmptyState from './EmptyState.svelte';
	import Status from './Status.svelte';
	import LoadMore from '../../LoadMore.svelte';
	let {
		api,
		did,
		tag,
		active,
		onInfo
	}: {
		active: boolean;
		onInfo: () => void;
		api: CraftskyAPI;
		did?: string;
		tag: string;
	} = $props();
	const work = new Work('social.Feed.action');
	const controller = new AbortController();
	let posts = $state<PostPresentation[]>([]);
	let cursor = $state<string>();
	function load() {
		return work.run(
			() => challengePage(api.search, tag, cursor, controller.signal),
			(page) => {
				const byURI = new Map(posts.map((post) => [post.uri, post]));
				for (const post of page.items) byURI.set(post.uri, post);
				posts = [...byURI.values()];
				cursor = page.cursor || undefined;
			}
		);
	}
	onMount(() => {
		void load();
		return () => {
			controller.abort();
			work.dispose();
		};
	});
</script>

<Status {work} skeleton="posts" reload={() => void load()} />
{#each posts as post (post.uri)}
	<MemberPost
		value={post}
		{api}
		{did}
		onRemove={() => (posts = posts.filter((p) => p.uri !== post.uri))}
	/>
{:else}
	{#if work.hasLoaded && !work.error && !work.busy}<div class="invitation">
			<EmptyState
				fill
				icon="trophy"
				title="No projects yet."
				detail={active
					? `What will you make? Share a project with #${tag} to join in.`
					: `This challenge has ended. There are no visible projects tagged #${tag}.`}
			>
				{#snippet actions()}<button class="text-action" onclick={onInfo}>
						View challenge
					</button>{/snippet}
			</EmptyState>
		</div>{/if}
{/each}
{#if cursor}<LoadMore
		loading={work.busy}
		loadingLabel="Loading more projects"
		autoLoad={!work.error}
		pageKey={cursor}
		onclick={() => void load()}
	/>{/if}

<style>
	.invitation {
		--empty-offset: 64px;
		overflow-wrap: anywhere;
	}
	.text-action {
		border: 0;
		background: transparent;
		color: var(--primary);
	}
	.text-action:hover {
		background: color-mix(in srgb, var(--primary) 8%, transparent);
	}
</style>
