<script lang="ts">
	import { onNavigate } from '$app/navigation';
	import { page } from '$app/state';
	import { getContext, onMount } from 'svelte';
	import type { CraftskyAPI, Profile } from '#lib/api/client.ts';
	import { type PageHistory, pageHistoryContext } from '../shell/page-history';
	import Feed from './Feed.svelte';
	import { homeChallenges } from './challenge-discovery.svelte';
	import { expandChallenges } from './home-feeds';
	import ManageFeedsPage from './ManageFeedsPage.svelte';
	import {
		HomeFeedSettings,
		homeFeedSettingsContext
	} from './home-feed-settings.svelte';
	import {
		arrangeHomeFeeds,
		homeFeedCatalog,
		requestedHomeFeed
	} from './home-feeds';
	let { api, did }: { api: CraftskyAPI; did: string } = $props();
	const settings = getContext<HomeFeedSettings>(homeFeedSettingsContext);
	const history = getContext<PageHistory>(pageHistoryContext);
	const replaceRoute = getContext<(destination: string) => Promise<void>>(
		'craftsky-replace-route'
	);
	const profile = getContext<() => Profile | undefined>('craftsky-profile');
	const editing = $derived(page.url.pathname.endsWith('/manage'));
	const selectedFromUrl = requestedHomeFeed(page.url.searchParams);
	const catalog = $derived(homeFeedCatalog(profile()?.crafts));
	const events = homeChallenges();
	const groups = $derived(arrangeHomeFeeds(catalog, settings.saved));
	const feeds = $derived({
		...groups,
		visible: expandChallenges(groups.visible, events.tabs)
	});
	let selected = $state<{ id: string; craft?: string }>();
	let editorOrigin: string | undefined;
	let redirecting = $state(false);
	const selectionKey = 'home-feed-selection';
	const editorOriginKey = 'home-feed-editor-origin';

	$effect(() => {
		if (editing || redirecting || !settings.read.hasLoaded) return;
		if (
			!selected &&
			!selectedFromUrl &&
			(settings.pendingSave || settings.loading)
		)
			return;
		const remembered = history.readState<string>(selectionKey);
		if (
			selected &&
			!selectedFromUrl &&
			!feeds.visible.some((f) => f.id === selected?.id)
		)
			selected = undefined;
		selected ??= selectedFromUrl?.startsWith('challenge:')
			? { id: selectedFromUrl }
			: (catalog.find(({ id }) => id === selectedFromUrl) ??
				feeds.visible.find(({ id }) => id === remembered) ??
				feeds.visible[0]);
		if (
			page.url.pathname === '/feed' &&
			!selectedFromUrl &&
			!selected.id.startsWith('challenge:')
		)
			history.saveState(selectionKey, selected.id);
	});
	$effect(() => {
		settings.activeFeedId = selected?.id;
	});
	onMount(() => {
		if (editing) editorOrigin = history.readState<string>(editorOriginKey);
		if (editing || !settings.read.hasLoaded) void settings.load();
	});
	onNavigate(async ({ from, to }) => {
		if (from?.url.pathname === '/feed' && to?.url.pathname === '/feed/manage') {
			editorOrigin = feeds.visible.find(({ id }) => id === selected?.id)?.id;
			if (editorOrigin?.startsWith('challenge:')) editorOrigin = 'challenges';
			void settings.load();
			return () => history.saveState(editorOriginKey, editorOrigin);
		}
		if (from?.url.pathname !== '/feed/manage' || to?.url.pathname !== '/feed')
			return;
		await settings.pendingSave;
		const needsFallback =
			from.url.search === to.url.search &&
			feeds.hidden.some(({ id }) => id === editorOrigin);
		editorOrigin = undefined;
		if (!needsFallback) return;
		if (!selectedFromUrl) {
			selected = feeds.visible[0];
			return;
		}
		redirecting = true;
		return () => {
			void replaceRoute('/feed');
		};
	});
</script>

{#if events.failed && !editing}<button onclick={events.refresh}>
		Retry challenges
	</button>{/if}
{#if selected && !redirecting}
	{#key selected.id}
		<Feed {api} {did} memberSelection={selected} memberTabs={feeds.visible} />
	{/key}
{:else if !editing}
	<p class="empty" role="status">Loading feeds…</p>
{/if}
{#if editing}
	<ManageFeedsPage {catalog} {settings} />
{/if}
