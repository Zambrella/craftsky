<script lang="ts">
	import {
		signInContext,
		protectAccountAction,
		type RequestSignIn
	} from '../browsing/account-action';
	import { untrack, onMount, onDestroy, tick, getContext } from 'svelte';
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import {
		APIError,
		CraftskyAPI,
		type PostPresentation,
		type CommentItem,
		type Author
	} from '#lib/api/client.ts';
	import Memberships from '../collections/Memberships.svelte';
	import MemberPost from './MemberPost.svelte';
	import ProjectHistory from './ProjectHistory.svelte';
	import { Publications, publicationsContext } from './publications.svelte';
	import { visible, postAddress } from './model';
	import { rememberPage } from '../shell/page-history';
	import { Work } from './work.svelte';
	import Status from './Status.svelte';
	import Icon from '../shell/Icon.svelte';
	import Avatar from '#lib/Avatar.svelte';
	import EmptyState from './EmptyState.svelte';
	import CompactIdentity from './CompactIdentity.svelte';
	import ChoiceMenu from './ChoiceMenu.svelte';
	import LoadMore from '#lib/LoadMore.svelte';
	let {
		api,
		session,
		initialPost,
		did,
		rkey,
		section = ''
	}: {
		api: CraftskyAPI;
		session?: { id: string; did: string };
		initialPost?: PostPresentation;
		did: string;
		rkey: string;
		section?: string;
	} = $props();
	const snapshot = untrack(() => initialPost);
	const guest = $derived(api.audience === 'guest');
	const requestSignIn = getContext<RequestSignIn | undefined>(signInContext);
	const publications = getContext<Publications | undefined>(
		publicationsContext
	);
	const back = getContext<(event: MouseEvent) => void>('craftsky-back');
	const historyView = rememberPage<{
		pages: number;
		sort: 'oldest' | 'newest' | 'follows';
		collapsed: string[];
	}>('thread');
	let loadedPages = $state(0);
	const work = new Work('social.Thread.action');
	let loadingMore = $state(false);
	let loadingRepliesFor = $state<string>();
	if (snapshot) work.hasLoaded = true;
	let post = $state<PostPresentation | undefined>(snapshot),
		comments = $state<CommentItem[]>([]),
		people = $state<Author[]>([]),
		quotes = $state<PostPresentation[]>([]),
		cursor = $state<string | null>();
	let sort = $state<'oldest' | 'newest' | 'follows'>(
		historyView?.value?.sort || 'oldest'
	);
	let ancestors = $state<{ state: string; post?: PostPresentation }[]>([]);
	let focusMessage = $state('');
	let showingAcceptedProject = false;
	let collapsed = $state<string[]>(historyView?.value?.collapsed || []);
	$effect(() => {
		historyView?.save({ pages: loadedPages, sort, collapsed: [...collapsed] });
	});
	const focused = page.url.searchParams.get('focus') || undefined;
	const showComments = $derived(
		!section && page.url.searchParams.get('show-comments') === 'true'
	);
	let commentsSection = $state<HTMLElement>();
	onMount(() => {
		void (async () => {
			const returning = !!historyView?.value?.pages;
			const pages = historyView?.value?.pages || 1;
			await load();
			while (!dead && cursor && !work.error && loadedPages < pages)
				await load(true);
			await tick();
			if (
				!dead &&
				showComments &&
				!focused &&
				!returning &&
				post &&
				!work.error
			)
				commentsSection?.scrollIntoView({
					block: 'start',
					behavior: 'instant'
				});
			historyView?.ready();
		})();
	});
	let dead = false;
	onDestroy(() => {
		dead = true;
		work.dispose();
	});
	function load(more = false) {
		if (work.busy) return Promise.resolve();
		const nextCursor = more ? cursor : undefined;
		const ordering = sort;
		return work.run(
			async () => {
				loadingMore = more;
				try {
					let root = post;
					if (!more && (loadedPages || !snapshot)) {
						try {
							root = await api.posts.get(did, rkey);
						} catch (error) {
							if (
								!guest &&
								!section &&
								session?.did === did &&
								error instanceof APIError &&
								error.status === 404 &&
								error.code === 'post_not_found'
							) {
								const accepted = publications?.acceptedProjectDetail(did, rkey);
								if (accepted)
									return { kind: 'accepted-project' as const, root: accepted };
							}
							if (
								error instanceof APIError &&
								[401, 403].includes(error.status)
							)
								publications?.forgetAcceptedProjectDetail(did, rkey);
							if (showingAcceptedProject) {
								post = undefined;
								showingAcceptedProject = false;
							}
							throw error;
						}
						if (showingAcceptedProject) {
							// The indexed read replaces the transient owner view before loading comments.
							post = root;
							showingAcceptedProject = false;
							publications?.observe([root]);
						}
					}
					if (!guest && !section && root && visible(root) && root.reply) {
						const address = postAddress(root.reply.root.uri);
						if (address)
							return {
								kind: 'redirect' as const,
								href: `/posts/${encodeURIComponent(address.did)}/${encodeURIComponent(address.rkey)}?focus=${encodeURIComponent(root.uri)}`
							};
					}
					if (section === 'likes' || section === 'reposts')
						return {
							root,
							kind: 'people' as const,
							page: await api.posts[section](did, rkey, { cursor: nextCursor })
						};
					if (section === 'quotes')
						return {
							root,
							kind: 'quotes' as const,
							page: await api.posts.quotes(did, rkey, { cursor: nextCursor })
						};
					return {
						root,
						kind: 'comments' as const,
						page: await api.posts.comments(did, rkey, {
							sort: ordering,
							focus: more ? undefined : focused,
							cursor: nextCursor
						})
					};
				} finally {
					loadingMore = false;
				}
			},
			(result) => {
				if (result.kind === 'redirect') {
					void goto(result.href, { replaceState: true });
					return;
				}
				if (result.kind === 'accepted-project') {
					post = result.root;
					showingAcceptedProject = true;
					return;
				}
				loadedPages = more ? loadedPages + 1 : 1;
				if (result.root) publications?.observe([result.root]);
				post = result.root;
				if (result.kind === 'people') {
					people = more ? [...people, ...result.page.items] : result.page.items;
					cursor = result.page.cursor;
				} else if (result.kind === 'quotes') {
					quotes = more ? [...quotes, ...result.page.items] : result.page.items;
					cursor = result.page.cursor;
				} else {
					ancestors = result.page.ancestors || [];
					const values = more
						? [...comments, ...result.page.comments.items]
						: result.page.comments.items;
					comments =
						publications?.comments(values, result.root?.uri || '') || values;
					cursor = result.page.comments.cursor;
					focusMessage =
						result.page.focus && result.page.focus.status !== 'included'
							? 'The linked comment is unavailable in this thread.'
							: '';
					if (result.page.focus?.status === 'included')
						void tick().then(() => {
							if (!dead)
								document.querySelector('.comment.focused')?.scrollIntoView({
									block: 'center',
									behavior: matchMedia('(prefers-reduced-motion: reduce)')
										.matches
										? 'instant'
										: 'smooth'
								});
						});
				}
			},
			undefined,
			'social.Thread.load'
		);
	}
	function replies(comment: CommentItem) {
		if (!visible(comment.post) || work.busy) return;
		const more = comment.replies.loaded && !!comment.replies.cursor;
		const address = comment.post;
		void work.run(
			async () => {
				loadingRepliesFor = address.uri;
				try {
					return await api.posts.replies(address.author.did, address.rkey, {
						cursor: comment.replies.cursor
					});
				} finally {
					loadingRepliesFor = undefined;
				}
			},
			(result) => {
				comment.replies = {
					...result,
					items: more
						? [...comment.replies.items, ...result.items]
						: result.items
				};
				comments = comments.map((item) =>
					item.post.uri === comment.post.uri ? comment : item
				);
				comments =
					publications?.comments(comments, post?.uri || '') || comments;
				collapsed = collapsed.filter((uri) => uri !== address.uri);
			},
			undefined,
			'social.Thread.replies'
		);
	}
</script>

<div class="workspace-header">
	<a
		class="icon-button thread-back"
		href={section
			? `/posts/${encodeURIComponent(did)}/${encodeURIComponent(rkey)}`
			: '/feed'}
		aria-label="Back"
		onclick={back}
	>
		<Icon name="back" />
	</a>
	<h1>
		{section
			? section[0].toUpperCase() +
				section.slice(1) +
				(section === 'likes' && post && visible(post)
					? ` (${post.likeCount})`
					: '')
			: 'Post'}
	</h1>
</div>
<Status
	{work}
	skeleton={section === 'likes' || section === 'reposts' ? 'people' : 'posts'}
	reload={() => load()}
/>{#if focusMessage}<p class="notice">{focusMessage}</p>{/if}
{#if guest}{#each ancestors as ancestor}{#if ancestor.state === 'visible' && ancestor.post}<MemberPost
				{api}
				value={ancestor.post}
			/>{:else}<p class="notice">
				An earlier post is unavailable.
			</p>{/if}{/each}{/if}
{#snippet viewedPost(value: PostPresentation)}
	{#snippet card(onAddToCollections?: () => void)}
		<MemberPost
			{onAddToCollections}
			{value}
			{api}
			did={session?.did}
			detail
			initialImageCid={page.url.searchParams.get('imageCid') || undefined}
			onRemove={() => {
				void goto('/feed');
			}}
		/>
	{/snippet}
	{#if visible(value) && value.project && !value.reply}
		{#key value.uri}
			<Memberships {api} did={value.author.did} post={value.rkey} {card} />
		{/key}
	{:else}
		{@render card()}
	{/if}
	{#if visible(value) && (value.likeCount || value.repostCount || value.quoteCount)}
		<nav
			class="thread-interactions"
			aria-label="Post interactions"
			onclickcapture={(event) =>
				protectAccountAction(guest, requestSignIn, event)}
		>
			{#if value.likeCount}<a
					href={`/posts/${encodeURIComponent(did)}/${encodeURIComponent(rkey)}/likes`}
				>
					{value.likeCount}
					{value.likeCount === 1 ? 'Like' : 'Likes'}
				</a>
			{/if}
			{#if value.repostCount}<a
					href={`/posts/${encodeURIComponent(did)}/${encodeURIComponent(rkey)}/reposts`}
				>
					{value.repostCount}
					{value.repostCount === 1 ? 'Repost' : 'Reposts'}
				</a>
			{/if}
			{#if value.quoteCount}<a
					href={`/posts/${encodeURIComponent(did)}/${encodeURIComponent(rkey)}/quotes`}
				>
					{value.quoteCount}
					{value.quoteCount === 1 ? 'Quote' : 'Quotes'}
				</a>
			{/if}
		</nav>
	{/if}
{/snippet}
{#if post && !section}
	{#if visible(post) && post.projectNavigation?.hasHistory}
		{#key `${session?.id ?? 'guest'}:${did}/${rkey}`}
			<ProjectHistory
				{api}
				{did}
				{rkey}
				currentPostUri={post.uri}
				commentsAnchor={showComments || focused ? commentsSection : undefined}
			>
				{@render viewedPost(post)}
			</ProjectHistory>
		{/key}
	{:else}
		{@render viewedPost(post)}
	{/if}
{/if}
{#if section === 'likes' || section === 'reposts'}<section
		class="thread-people"
	>
		{#each people as author}<a
				class="thread-person people-row"
				href={'/profiles/' + encodeURIComponent(author.did)}
			>
				<Avatar
					author={{
						did: author.did,
						handle: author.handle,
						displayName: author.displayName || undefined,
						avatar: author.avatar || undefined
					}}
				/><CompactIdentity {author} />
			</a>{:else}{#if !work.busy && !work.error}<EmptyState
					title={section === 'likes' ? 'Likes' : 'Reposts'}
					detail={`No ${section} yet.`}
					icon={section === 'likes' ? 'heart' : 'repost'}
				/>{/if}{/each}
	</section>{:else if section === 'quotes'}{#each quotes as quote}<MemberPost
			value={quote}
			{api}
			did={session?.did}
		/>{:else}{#if !work.busy}<p class="empty">
				No quotes yet.
			</p>{/if}{/each}{:else}
	<section
		class="thread-comments"
		class:open-comments={showComments}
		bind:this={commentsSection}
		aria-label="Comments"
	>
		<div class="comments-heading">
			<h2 class="visually-hidden">Comments</h2>
			{#if !guest}
				<ChoiceMenu
					label="Comment order"
					value={sort}
					disabled={work.busy}
					options={[
						{ value: 'newest', label: 'Newest', icon: 'sort' },
						{ value: 'oldest', label: 'Oldest', icon: 'filter' },
						{ value: 'follows', label: 'Follows', icon: 'following' }
					]}
					onchange={(value) => {
						sort = value as typeof sort;
						load();
					}}
				/>{/if}
		</div>
		{#if post && visible(post)}<a
				class="comment-compose"
				class:guest
				onclick={(event) => protectAccountAction(guest, requestSignIn, event)}
				href={'/compose/reply?did=' +
					encodeURIComponent(did) +
					'&rkey=' +
					encodeURIComponent(rkey)}
				aria-label="Add a comment"
			>
				<Icon name="comment" size={20} />Comment
			</a>{/if}
		{#each comments as comment, i (`${'uri' in comment.post ? comment.post.uri : i}`)}<section
				class="comment"
				class:focused={comment.placement === 'focused'}
			>
				<MemberPost
					value={comment.post}
					detail
					{api}
					did={session?.did}
					onRemove={() =>
						(comments = comments.filter((old) => old !== comment))}
				/>
				{#if visible(comment.post) && ((comment.replies.loaded && comment.replies.items.length) || comment.post.replyCount > 0)}<div
						class="reply-controls"
					>
						{#if !comment.replies.loaded || collapsed.includes(comment.post.uri)}<button
								disabled={work.busy}
								onclick={() => {
									if (comment.replies.loaded && visible(comment.post))
										collapsed = collapsed.filter(
											(uri) => uri !== comment.post.uri
										);
									else replies(comment);
								}}
							>
								Show {comment.post.replyCount}
								{comment.post.replyCount === 1 ? 'reply' : 'replies'}
							</button>{:else}<button
								onclick={() => {
									if (visible(comment.post))
										collapsed = [...collapsed, comment.post.uri];
								}}
							>
								Hide replies
							</button>{/if}
					</div>{/if}
				{#if (comment.replies.loaded || comment.replies.items.length > 0) && (!visible(comment.post) || !collapsed.includes(comment.post.uri))}
					<div class="replies">
						{#each comment.replies.items as reply, j (`${'uri' in reply.post ? reply.post.uri : j}`)}<MemberPost
								value={reply.post}
								detail
								{api}
								did={session?.did}
								onRemove={() => {
									comment.replies.items = comment.replies.items.filter(
										(old) => old !== reply
									);
									comments = [...comments];
								}}
							/>{/each}{#if comment.replies.cursor}<LoadMore
								label="Load more replies"
								loadingLabel="Loading more replies"
								loading={work.busy &&
									visible(comment.post) &&
									loadingRepliesFor === comment.post.uri}
								onclick={() => replies(comment)}
								disabled={work.busy}
							/>{/if}
					</div>{/if}
			</section>{:else}{#if !work.busy && !work.error}<EmptyState
					title="Comments"
					detail="Start the conversation with a comment."
					icon="comment"
				/>{/if}{/each}
	</section>{/if}
{#if cursor}<LoadMore
		loading={work.busy && loadingMore}
		disabled={work.busy}
		loadingLabel={section === 'likes' || section === 'reposts'
			? 'Loading more accounts'
			: section === 'quotes'
				? 'Loading more quotes'
				: 'Loading more comments'}
		onclick={() => load(true)}
	/>{/if}

<style>
	.open-comments {
		min-height: calc(100dvh - var(--app-bar-height));
	}

	.workspace-header {
		justify-content: flex-start;
		gap: 8px;
	}
	.workspace-header h1 {
		flex: 1;
	}
	.thread-back {
		display: grid;
		place-items: center;
		width: 40px;
		height: 44px;
	}
	.comments-heading {
		display: flex;
		align-items: center;
		justify-content: flex-end;
		gap: 12px;
		padding: 8px 16px;
	}
	.comments-heading h2 {
		margin: 0;
		font-size: 18px;
	}
	.comment-compose {
		margin: 16px 16px 32px;
		padding: 8px 16px;
		min-height: 40px;
		display: flex;
		align-items: center;
		justify-content: center;
		gap: 8px;
		border: 0;
		border-radius: 999px;
		color: var(--on-primary);
		background: var(--primary);
		font-weight: 600;
		text-decoration: none;
	}
	.comment-compose:hover {
		background: var(--primary-hover);
		color: var(--on-primary);
	}
	.comment {
		padding: 0 16px;
	}
	.comment :global(.member-post) {
		border: 0;
		box-shadow: none;
		border-radius: 0;
		background: transparent;
		margin: 0 0 8px;
	}
	.comment :global(.post-card) {
		background: transparent;
		border-radius: 0;
	}
	.comment :global(.post-card) {
		padding: 8px 12px;
	}
	.comment :global(.post-actions) {
		border-top: 0;
		margin: 0 8px;
		padding: 0 0 8px;
	}
	.comment :global(.author small) {
		color: var(--ink-3);
		font-weight: 400;
	}
	.replies :global(.author small) {
		color: var(--ink-2);
	}
	.comment :global(.author) {
		margin-bottom: 12px;
	}
	.comment.focused {
		border-left: 4px solid var(--primary);
		background: var(--primary-soft);
	}
	.thread-interactions {
		display: flex;
		gap: 16px;
		flex-wrap: wrap;
		margin: 12px 16px;
	}
	.thread-interactions a {
		color: var(--primary);
		font-size: 14px;
		font-weight: 600;
		text-decoration: none;
	}
	.reply-controls {
		padding: 0 16px 8px 72px;
	}
	.reply-controls button {
		background: transparent;
		border: 0;
		box-shadow: none;
		color: light-dark(#597231, #9ebc68);
		font-size: 14px;
		padding: 8px 0;
	}
	@media (max-width: 600px) {
		.comment-compose.guest {
			display: none;
		}
		.comment-compose {
			position: fixed;
			z-index: 8;
			bottom: calc(
				max(16px, env(safe-area-inset-bottom)) +
					var(--guest-banner-height, 0px) + var(--guest-navigation-height, 0px)
			);
			left: 16px;
			right: 16px;
			margin: 0;
			border: 0;
			border-radius: 999px;
			box-shadow: none;
			background: var(--primary);
			color: white;
			justify-content: center;
			font-weight: 600;
			min-height: 52px;
		}
		.comment:last-child {
			margin-bottom: 64px;
		}
	}
	.replies {
		margin: 0 16px 8px 32px;
		padding: 8px 0;
		border: 1px solid var(--ink-4);
		border-radius: 14px;
		background: var(--paper-2);
	}
	.replies :global(.member-post) {
		margin-left: 0;
		margin-right: 0;
	}
</style>
