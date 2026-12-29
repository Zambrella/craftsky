<script lang="ts">
	import { reportConfirmation } from '../moderation/report-confirmation';
	import { notify } from '../social/toasts.svelte';
	import ReportForm from '../moderation/ReportForm.svelte';
	import type { ReportSubmission } from '../../api/client';
	import { getContext, onMount } from 'svelte';
	import type { CraftskyAPI } from '../../api/client';
	import { link, type Identity, type Collection } from './model';
	import Icon from '../shell/Icon.svelte';
	import { contextMenu } from '../social/context-menu';
	import RichText from '../social/RichText.svelte';
	import Card from './Card.svelte';
	import Grid from './Grid.svelte';
	import { page } from '$app/state';
	import { goto, pushState } from '$app/navigation';
	const api = getContext<CraftskyAPI>('craftsky-api');
	let { initial, id }: { initial?: Collection; id: Identity } = $props();
	let view = $state<Collection | undefined>(undefined),
		message = $state('');
	const back = getContext<((event: MouseEvent) => void) | undefined>(
		'craftsky-back'
	);
	const profile = $derived('/profiles/' + encodeURIComponent(id.did));
	let gallery = $derived(view ?? initial);
	async function load() {
		message = '';
		try {
			view = await api.collections.get(id);
		} catch {
			message = 'This collection is unavailable.';
		}
	}
	onMount(() => {
		if (!initial) void load();
		else if (initial.cursor)
			void api.collections
				.get(id, initial)
				.then((result) => (view = result))
				.catch(() => (message = 'Could not load more projects.'));
	});
	let reportError = $state('');
	let reportOpen = $state(false),
		busy = $state(false);
	async function report(value: ReportSubmission) {
		busy = true;
		reportError = '';
		try {
			await api.collections.report(id, value);
			message = '';
			notify(reportConfirmation, false, true);
		} catch {
			reportError = 'Could not submit your report. Please try again.';
			return;
		} finally {
			busy = false;
		}
		reportOpen = false;
	}
	async function share(copy: boolean) {
		try {
			if (!copy && navigator.share)
				await navigator.share({ url: link(id), title: gallery?.name });
			else {
				await navigator.clipboard.writeText(link(id));
				notify('Link copied.');
			}
		} catch (e) {
			if (!(e instanceof Error && e.name === 'AbortError'))
				notify(
					'Could not share. Try copying the address from your browser.',
					true
				);
		}
	}
</script>

{#if gallery?.record && page.state.collectionCard === link(id)}
	<Card {api} view={gallery} />
{:else}
	<header class="page-appbar">
		<a class="icon-button" href={profile} aria-label="Back" onclick={back}>
			<Icon name="back" />
		</a>
		<span>Collection</span>
		{#if gallery}
			<details use:contextMenu>
				<summary class="icon-button" aria-label="More collection actions">
					<Icon name="more" />
				</summary>
				<div class="menu-items">
					<a href={profile}><Icon name="profile" />View maker profile</a>
					{#if gallery.record}
						<button
							onclick={() =>
								goto(
									'/compose/collection/edit?collection=' +
										encodeURIComponent(id.rkey)
								)}
						>
							<Icon name="edit" />Edit collection
						</button>
					{/if}
					{#if gallery.count}
						<div class="menu-divider"></div>
						<button onclick={() => share(true)}>
							<Icon name="link" />Copy link
						</button>
						<button onclick={() => share(false)}>
							<Icon name="share" />Share
						</button>
					{/if}
					{#if !gallery.record}
						<div class="menu-divider"></div>
						<button onclick={() => (reportOpen = true)}>
							<Icon name="flag" />Report collection
						</button>
					{/if}
				</div>
			</details>
		{/if}
	</header>
	<section>
		{#if gallery}
			<h1>{gallery.name}</h1>
			{#if gallery.description}<p class="description">
					<RichText text={gallery.description} detectPlainText />
				</p>{/if}
			{#if reportOpen}<ReportForm
					subject="collection"
					submitError={reportError}
					{busy}
					showContactEmail={api.audience === 'guest'}
					onSubmit={report}
					onCancel={() => {
						reportOpen = false;
						reportError = '';
					}}
				/>{/if}
			{#if gallery.record && gallery.count}<button
					class="create-card"
					onclick={() =>
						pushState('', { ...page.state, collectionCard: link(id) })}
				>
					Create a share image
				</button>{/if}
			{#if gallery.count}<Grid
					did={gallery.did}
					tiles={gallery.items ?? []}
				/>{:else}<p>
					Only you can see this empty collection. Add a project to show it on
					your profile.
				</p>{/if}
		{:else if !message}<p>Loading collection…</p>{/if}
		{#if message}<p role="alert">{message}</p>
			<button onclick={load}>Try again</button>{/if}
	</section>
{/if}

<style>
	.create-card {
		display: flex;
		width: 100%;
		min-height: 48px;
		justify-content: center;
		border: 0;
		background: transparent;
		color: var(--primary);
		font-weight: 600;
		padding: 12px 0;
		cursor: pointer;
	}
	.page-appbar {
		padding-inline: 4px 0;
		gap: 20px;
	}
	.page-appbar > span {
		flex: 1;
		font-size: var(--app-bar-title-size);
		font-weight: var(--app-bar-title-weight);
		line-height: var(--app-bar-title-line-height);
	}
	section {
		max-width: 1120px;
		margin: auto;
		padding: 12px;
	}
	h1,
	p {
		overflow-wrap: anywhere;
		margin: 0;
	}
	h1 {
		font:
			600 30px/1.25 Outfit,
			system-ui,
			sans-serif;
		letter-spacing: -0.02em;
	}
	p {
		font-size: 14px;
		letter-spacing: 0.2px;
		line-height: 1.35;
	}
	.description {
		margin-bottom: 8px;
	}
	section > button:not(.create-card) {
		border: 1px solid currentColor;
		border-radius: 24px;
		padding: 10px 16px;
		cursor: pointer;
	}
</style>
