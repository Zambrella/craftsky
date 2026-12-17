<script lang="ts">
	import { contextMenu } from './context-menu';
	import { reportFailure } from '../diagnostics/client.ts';
	import { getContext, onMount, onDestroy, untrack } from 'svelte';
	import {
		notificationBadgeContext,
		type BeginNotificationSeen,
		type FinishNotificationSeen
	} from '../shell/notification-badge.svelte';
	import { page } from '$app/state';
	import { newOperationKey } from '#lib/api/client.ts';
	import type {
		CraftskyAPI,
		AppNotification,
		NotificationCategory
	} from '#lib/api/client.ts';
	import { Work } from './work.svelte';
	import Status from './Status.svelte';
	import Avatar from '#lib/Avatar.svelte';
	import { compactDate } from '#lib/public.ts';
	import { profileStyle } from './model';
	import {
		notificationCopy,
		notificationCategories,
		notificationDestination
	} from './presentation';
	import EmptyState from './EmptyState.svelte';
	import Icon from '../shell/Icon.svelte';
	import LoadMore from '#lib/LoadMore.svelte';
	import { appendPage, reloadPages } from '#lib/pagination.ts';
	import { rememberPage } from '../shell/page-history';
	let { api, did = '' }: { api: CraftskyAPI; did?: string } = $props();
	const work = new Work('social.Activity.action');
	let loadingMore = $state(false);
	const beginSeen = getContext<BeginNotificationSeen | undefined>(
		notificationBadgeContext
	);
	const history = rememberPage<number>('notifications');
	let loadedPages = history?.value ?? 1;
	const requests = new AbortController();
	const notificationKey = (item: AppNotification) => item.id;
	let disposed = false;
	let pendingSeen: FinishNotificationSeen | undefined;
	let items = $state<AppNotification[]>([]),
		cursor = $state<string | null>(null);
	const requestedCategory = page.url.searchParams.get('category');
	const category: NotificationCategory | undefined =
		requestedCategory === 'everythingElse'
			? requestedCategory
			: notificationCategories.find(
					([value]) => value === requestedCategory
				)?.[0] || undefined;
	let refreshRequested = $state(false);
	$effect(() => {
		if (!refreshRequested || work.busy) return;
		refreshRequested = false;
		untrack(() => void load());
	});
	async function load(more = false) {
		if (disposed || work.busy) return;
		const finish = !more ? beginSeen?.() : undefined;
		if (finish) pendingSeen = finish;
		let accepted = false;
		try {
			await work.run(
				async () => {
					loadingMore = more;
					try {
						const fetchPage = (next?: string | null) =>
							api.notifications.list({
								cursor: next,
								category,
								signal: requests.signal
							});
						return more
							? { ...(await fetchPage(cursor)), pages: loadedPages + 1 }
							: await reloadPages(fetchPage, loadedPages, notificationKey);
					} finally {
						loadingMore = false;
					}
				},
				(value) => {
					items = more
						? appendPage(items, value.items, notificationKey)
						: value.items;
					cursor = value.cursor || null;
					loadedPages = value.pages;
					history?.save(loadedPages);
					accepted = true;
				},
				undefined,
				'social.Activity.load'
			);
			history?.ready();
			if (disposed) return;
			if (!accepted) {
				if (work.retry) work.retry = () => load(more);
				return;
			}
			if (!more) {
				// A started acknowledgement can finish after leaving this page.
				if (pendingSeen === finish) pendingSeen = undefined;
				await api.notifications.seen();
			}
			finish?.(true);
		} catch (error) {
			void reportFailure(error, 'social.Activity.seen');
			// Seen is background bookkeeping; restore/reconcile the badge if it fails.
		} finally {
			finish?.(false);
			if (pendingSeen === finish) pendingSeen = undefined;
		}
	}
	function follow(item: AppNotification) {
		const actor = item.actor;
		if (!actor) return;
		const key = newOperationKey();
		void work.run(
			async () => {
				const current =
					typeof actor.viewerIsFollowing === 'boolean'
						? actor
						: await api.profiles.get(actor.did);
				return current.viewerIsFollowing
					? api.profiles.unfollow(actor.did, key)
					: api.profiles.follow(actor.did, key);
			},
			(profile) => {
				items = items.map((old) =>
					old.actor?.did === profile.did
						? { ...old, actor: { ...old.actor, ...profile } }
						: old
				);
			},
			undefined,
			'social.Activity.follow'
		);
	}
	onMount(() => {
		void load();
		const refresh = () => (refreshRequested = true);
		window.addEventListener('craftsky-activity-refresh', refresh);
		return () =>
			window.removeEventListener('craftsky-activity-refresh', refresh);
	});
	onDestroy(() => {
		disposed = true;
		requests.abort();
		pendingSeen?.(false);
		work.dispose();
	});
</script>

<div class="workspace-heading notification-heading">
	<h1>Notifications</h1>
	<details class="notification-categories" use:contextMenu>
		<summary
			class="category-trigger"
			aria-label={notificationCategories.find(
				([value]) => value === (category || '')
			)?.[1] || 'All categories'}
		>
			<Icon name="filter" size={18} />
			{notificationCategories.find(
				([value]) => value === (category || '')
			)?.[1] || 'All categories'}
		</summary>
		<div class="menu-items">
			{#each notificationCategories as [value, label, icon]}
				<a
					href={'/notifications' + (value ? '?category=' + value : '')}
					aria-current={(category || '') === value ? 'page' : undefined}
				>
					<Icon name={icon} /><span>{label}</span>
					{#if (category || '') === value}<Icon name="check" />{/if}
				</a>
			{/each}
		</div>
	</details>
</div>
<Status
	{work}
	skeleton="activity"
	reload={() => load()}
/>{#each items as item (item.id)}{@const copy = notificationCopy(item)}
	{@const href = copy.interactive ? notificationDestination(item) : undefined}
	<article
		class="notification"
		class:unread={item.isNew}
		class:system={!item.actor}
		style={profileStyle(item.actor?.customisation)}
	>
		<div class="notification-main">
			{#if href}<a
					class="notification-destination"
					{href}
					aria-label={[
						item.actor?.displayName || item.actor?.handle,
						copy.action
					]
						.filter(Boolean)
						.join(' ')}
				></a>{/if}
			{#if item.actor}<a
					class="notification-avatar notification-profile"
					href={copy.available
						? '/profiles/' + encodeURIComponent(item.actor.did)
						: undefined}
					aria-label={copy.available
						? 'View profile of ' + (item.actor.displayName || item.actor.handle)
						: undefined}
				>
					<Avatar
						author={copy.available
							? {
									did: item.actor.did,
									handle: item.actor.handle,
									displayName: item.actor.displayName || undefined,
									avatar: item.actor.avatar || undefined
								}
							: {
									did: 'unavailable',
									handle: '',
									displayName: 'Account unavailable'
								}}
					/>
					<span
						class="notification-kind"
						class:like={copy.icon === 'heart' || !copy.available}
						class:repost={copy.icon === 'repost'}
						class:accent={copy.icon === 'at' || copy.icon === 'quotes'}
						class:generic={copy.icon === 'activity' && copy.available}
					>
						<Icon name={copy.icon} filled />
					</span>
				</a>{:else}<span
					class="system-icon"
					class:generic={copy.icon === 'activity'}
				>
					<Icon name={copy.icon} />
				</span>{/if}
			<div class="notification-body">
				{#if item.isNew}<span class="visually-hidden">
						New notification
					</span>{/if}
				<p class="notification-title">
					{#if item.actor && copy.available}<a
							class="notification-profile"
							href={'/profiles/' + encodeURIComponent(item.actor.did)}
						>
							<strong>
								{item.actor.displayName ||
									item.actor.handle ||
									'Account unavailable'}
							</strong>
						</a>
					{/if}{' '}{copy.action}
				</p>
				{#if copy.context}<p class="notification-context">
						{copy.context}
					</p>{/if}
				{#if copy.preview}<div class="notification-preview">
						{#if copy.previewTitle}<strong>
								{copy.previewTitle}
							</strong>{/if}{#if copy.previewText}<p>{copy.previewText}</p>{/if}
					</div>{/if}
				{#if copy.quotedPreview}<div
						class="notification-preview quoted-preview"
					>
						{#if copy.quotedPreview.projectTitle}<strong>
								{copy.quotedPreview.projectTitle}
							</strong>{/if}
						<p>{copy.quotedPreview.text}</p>
					</div>{/if}<time datetime={item.createdAt}>
					{compactDate(item.createdAt)}
				</time>
			</div>
		</div>
		{#if copy.canFollow && item.actor?.did !== did}<button
				class="follow-notification"
				class:following={item.actor?.viewerIsFollowing}
				disabled={work.busy || !!work.retry}
				onclick={() => follow(item)}
			>
				{item.actor?.viewerIsFollowing ? 'Unfollow' : 'Follow'}
			</button>{/if}
	</article>{:else}{#if !work.busy && !work.error}<EmptyState
			title={category
				? notificationCategories.find(([value]) => value === category)?.[1] ||
					'Notifications'
				: 'Notifications'}
			detail={category
				? 'No notifications in this category yet.'
				: 'You’re all caught up.'}
			icon="activity"
		>
			{#snippet actions()}{#if category}<a href="/notifications">
						Show all notifications
					</a>{/if}{/snippet}
		</EmptyState>{/if}{/each}{#if cursor}<LoadMore
		loading={loadingMore}
		disabled={work.busy}
		loadingLabel="Loading more notifications"
		onclick={() => load(true)}
	/>{/if}

<style>
	.notification-categories {
		margin-left: auto;
	}
	.category-trigger {
		display: flex;
		align-items: center;
		gap: 8px;
		min-height: 40px;
		padding: 8px 12px;
		border: 1.5px solid var(--hairline);
		border-radius: 8px;
		font-size: 15px;
		font-weight: 600;
		cursor: pointer;
	}
	.category-trigger::-webkit-details-marker {
		display: none;
	}
	.category-trigger :global(svg) {
		color: var(--primary);
	}
	.notification-categories .menu-items span {
		flex: 1;
	}
	.notification-categories .menu-items [aria-current='page'] {
		background: color-mix(in srgb, var(--primary) 4%, var(--surface));
	}
	.notification {
		position: relative;
		display: block;
		border: 0;
		padding: 12px 16px;
		margin: 0;
		background: transparent;
	}
	.notification.unread {
		background: color-mix(in srgb, var(--primary) 7%, var(--paper));
	}
	.notification-main {
		display: flex;
		align-items: flex-start;
		gap: 12px;
		text-decoration: none;
		color: var(--ink);
	}
	.notification-destination::after {
		content: '';
		position: absolute;
		inset: 0;
		z-index: 1;
	}
	.notification-destination:focus-visible::after {
		outline: 2px solid var(--primary);
		outline-offset: -2px;
	}
	.notification-profile,
	.follow-notification {
		position: relative;
		z-index: 2;
	}
	.notification-profile {
		color: inherit;
		text-decoration: none;
	}
	.notification-avatar {
		position: relative;
		padding: 0 4px 4px 0;
		flex-shrink: 0;
	}
	.notification-avatar :global(.avatar) {
		width: 55px;
		height: 55px;
		border-width: 3.5px;
		font-size: 24px;
		box-shadow: none;
	}
	.notification-kind {
		position: absolute;
		bottom: 0;
		right: 0;
		width: 26px;
		height: 26px;
		border: 2px solid var(--paper);
		display: grid;
		place-items: center;
		border-radius: 50%;
		color: var(--primary);
		background: var(--primary-soft);
	}
	.notification-kind.like {
		color: var(--red-ink);
		background: var(--rose, #fce5e7);
	}
	.notification-kind :global(svg) {
		width: 14px;
		height: 14px;
	}
	.system-icon {
		width: 24px;
		height: 24px;
		color: var(--primary);
		flex: none;
	}
	.system-icon.generic {
		color: var(--ink-3);
	}
	.system .notification-main {
		align-items: center;
	}
	.notification.unread::after {
		content: '';
		position: absolute;
		top: 8px;
		right: 8px;
		width: 6px;
		height: 6px;
		border-radius: 50%;
		background: var(--primary);
	}

	.notification-body {
		min-width: 0;
		flex: 1;
	}
	.notification .notification-title {
		font-size: 16px;
		line-height: 1.45;
		margin: 0 0 4px;
	}
	.notification-preview {
		color: var(--ink-2);
		line-height: 1.4;
		margin: 0 0 4px;
	}
	.notification-context {
		margin: 0 0 4px;
		font-size: 13px;
		color: var(--ink-2);
		white-space: nowrap;
		text-overflow: ellipsis;
		overflow: hidden;
	}
	.quoted-preview {
		margin-top: 8px;
		padding-left: 12px;
		border-left: 2px solid var(--hairline);
	}
	.notification-preview strong {
		display: block;
		color: var(--ink);
		font-weight: 600;
	}
	.notification-preview p {
		margin: 4px 0 0;
		white-space: pre-wrap;
		display: -webkit-box;
		-webkit-line-clamp: 3;
		line-clamp: 3;
		-webkit-box-orient: vertical;
		overflow: hidden;
	}
	.follow-notification {
		margin: 8px 0 0 71px;
		min-height: 36px;
		padding: 6px 16px;
		border: 1.5px solid var(--ink);
		box-shadow: 3px 3px 0 var(--ink);
		color: var(--on-primary);
		background: var(--primary);
	}
	.follow-notification.following {
		background: var(--surface);
		color: var(--ink);
	}
	.notification time {
		font-size: 13px;
	}

	.notification-heading {
		flex-wrap: nowrap;
		gap: 8px;
	}
	.notification-heading h1 {
		min-width: 0;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.notification-categories {
		flex-shrink: 0;
	}
	@media (max-width: 600px) {
		.notification-heading {
			gap: 4px;
		}
		.category-trigger {
			max-width: 170px;
		}
	}
	.notification-kind {
		background: var(--primary);
		color: var(--on-primary);
	}
	.notification-kind.like {
		background: #f03a2e;
		color: white;
	}
	.notification-kind.repost {
		background: var(--butter);
		color: var(--ink);
	}
	.notification-kind.accent {
		background: var(--accent, #f03a2e);
		color: white;
	}
	.notification-kind.generic {
		background: var(--ink-3);
		color: white;
	}
</style>
