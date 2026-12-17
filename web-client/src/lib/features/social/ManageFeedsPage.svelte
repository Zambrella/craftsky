<script lang="ts">
	import { getContext, onMount, tick } from 'svelte';
	import { flip } from 'svelte/animate';
	import { prefersReducedMotion } from 'svelte/motion';
	import { beforeNavigate } from '$app/navigation';
	import { page } from '$app/state';
	import type { HomeFeedPreferences } from '#lib/api/types.ts';
	import Icon from '../shell/Icon.svelte';
	import { reorderRow } from './reorder-row';
	import { craftIconMask } from './craft-icons';
	import { confirmNavigation } from './navigation-prompt';
	import { usePrompt } from './prompt';
	import type { HomeFeedSettings } from './home-feed-settings.svelte';
	import {
		arrangeHomeFeeds,
		writeHomeFeedOrder,
		type HomeFeedDefinition
	} from './home-feeds';
	let {
		catalog,
		settings
	}: { catalog: HomeFeedDefinition[]; settings: HomeFeedSettings } = $props();
	const returnTo =
		getContext<(destination: string) => Promise<void>>('craftsky-return');
	const fromSettings = page.url.searchParams.get('from') === 'settings';
	const origin = fromSettings ? '/settings' : '/feed' + page.url.search;
	const ask = usePrompt();
	const discardOptions = {
		title: 'Discard changes?',
		detail: "Your edits won't be saved.",
		confirmLabel: 'Discard',
		cancelLabel: 'Keep editing',
		danger: true
	};
	let back: HTMLButtonElement;
	let announcement = $state('');
	let attemptedSave = $state(false);
	type Layout = ReturnType<typeof arrangeHomeFeeds>;
	let draft = $state.raw<{
		layout: Layout;
		initial: Layout;
		preferences: HomeFeedPreferences;
	}>();
	let animateRows = $state(false);
	const saved = $derived(arrangeHomeFeeds(catalog, settings.saved));
	const feeds = $derived(draft?.layout ?? saved);
	const rows = $derived([...feeds.visible, ...feeds.hidden]);
	const ready = $derived(
		!!settings.saved && !settings.loading && !settings.read.error
	);
	const editable = $derived(ready && !settings.pendingSave);
	const dirty = $derived(!!draft);
	onMount(() => back.focus({ preventScroll: true }));
	beforeNavigate((navigation) => {
		if (settings.pendingSave) navigation.cancel();
	});
	confirmNavigation(() => dirty && !settings.pendingSave, discardOptions);

	function sameOrder(a: HomeFeedDefinition[], b: HomeFeedDefinition[]) {
		return (
			a.length === b.length && a.every(({ id }, index) => id === b[index].id)
		);
	}

	function unload(event: BeforeUnloadEvent) {
		if (dirty) {
			event.preventDefault();
			event.returnValue = '';
		}
	}

	async function close() {
		if (settings.pendingSave || (dirty && !(await ask(discardOptions)))) return;
		draft = undefined;
		await returnTo(origin);
	}

	async function save(event: SubmitEvent) {
		event.preventDefault();
		if (!draft || !editable) return;
		attemptedSave = true;
		const { layout, preferences } = draft;
		const applied = await settings.save(
			writeHomeFeedOrder(layout.visible, layout.hidden, preferences)
		);
		if (settings.conflict) {
			draft = undefined;
			announcement = '';
		}
		if (!applied) return;
		draft = undefined;
		await returnTo(origin);
	}

	function stage(
		visible: HomeFeedDefinition[],
		hidden: HomeFeedDefinition[],
		message: string,
		animate: boolean
	) {
		if (!editable || !settings.saved) return;
		const initial = draft?.initial ?? saved;
		const preferences = draft?.preferences ?? settings.saved;
		animateRows = animate;
		draft =
			sameOrder(visible, initial.visible) && sameOrder(hidden, initial.hidden)
				? undefined
				: { layout: { visible, hidden }, initial, preferences };
		settings.write.error = '';
		announcement = message;
	}

	async function toggle(
		feed: HomeFeedDefinition,
		isHidden: boolean,
		button: HTMLButtonElement
	) {
		if (!editable || (!isHidden && feeds.visible.length === 1)) return;
		const retainFocus = document.activeElement === button;
		if (isHidden) {
			stage(
				[...feeds.visible, feed],
				feeds.hidden.filter(({ id }) => id !== feed.id),
				`${feed.label} marked visible.`,
				true
			);
		} else {
			stage(
				feeds.visible.filter(({ id }) => id !== feed.id),
				[...feeds.hidden, feed],
				`${feed.label} marked hidden.`,
				true
			);
		}
		if (retainFocus) {
			await tick();
			button.focus({ preventScroll: true });
		}
	}

	function move(from: number, to: number, animate = false) {
		if (
			from === to ||
			from >= feeds.visible.length ||
			to < 0 ||
			to >= feeds.visible.length
		)
			return;
		const visible = [...feeds.visible];
		const [feed] = visible.splice(from, 1);
		if (!feed) return;
		visible.splice(to, 0, feed);
		stage(
			visible,
			feeds.hidden,
			`${feed.label} moved to position ${to + 1}.`,
			animate
		);
	}

	async function reorderKey(event: KeyboardEvent, index: number) {
		if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') return;
		event.preventDefault();
		const button = event.currentTarget as HTMLButtonElement;
		move(index, index + (event.key === 'ArrowUp' ? -1 : 1), true);
		await tick();
		button.focus({ preventScroll: true });
	}
</script>

<svelte:window onbeforeunload={unload} />

<form aria-labelledby="manage-feeds-title" onsubmit={save}>
	<header class="workspace-heading">
		<button
			type="button"
			class="icon-button"
			aria-label={fromSettings ? 'Back to Settings' : 'Back to Home'}
			bind:this={back}
			disabled={!!settings.pendingSave}
			onclick={close}
		>
			<Icon name="back" />
		</button>
		<h1 id="manage-feeds-title">Manage feeds</h1>
		<button type="submit" class="appbar-save" disabled={!dirty || !editable}>
			{settings.write.busy ? 'Saving…' : 'Save'}
		</button>
	</header>
	{#if attemptedSave && settings.conflict}
		<div class="notice" role="alert">
			Your feed settings changed elsewhere. Your edits weren’t saved.
			{#if ready}You can try again with the updated feeds.{/if}
		</div>
	{/if}
	{#if settings.loading}
		<p class="empty" role="status">Loading feed settings…</p>
	{:else if settings.read.error}
		<div class="notice" role="alert">
			Couldn’t load your feed settings. <button
				type="button"
				onclick={() => settings.load()}
			>
				Retry
			</button>
		</div>
	{:else if ready}
		<span class="visually-hidden" id="feed-reorder-help">
			Use the up or down arrow key to move this feed.
		</span>
		{#if settings.write.error}
			<div class="notice" role="alert">
				Couldn’t save your changes. Try again.
			</div>
		{/if}
		<ol class="feed-list" aria-label="Manage Home feeds" role="list">
			{#each rows as feed, index (feed.id)}
				{@const hidden = index >= feeds.visible.length}
				{@const icon = feed.craft && craftIconMask(feed.craft)}
				{@const lastVisible = !hidden && feeds.visible.length === 1}
				<li
					class:hidden
					animate:flip={{
						duration: animateRows && !prefersReducedMotion.current ? 200 : 0
					}}
					use:reorderRow={{
						group: 'home-feeds',
						index,
						enabled: !hidden && editable && !lastVisible,
						onmove: move
					}}
				>
					<span class="feed-name">
						{#if icon}<span
								class="craft-icon"
								style:--craft-icon={icon}
								aria-hidden="true"
							></span>{:else if feed.icon}<Icon name={feed.icon} />{/if}
						<span>
							{feed.label}
							{#if hidden}<span class="feed-status">Hidden</span>{/if}
						</span>
					</span>
					<button
						type="button"
						class="icon-button"
						aria-label={(hidden ? 'Show ' : 'Hide ') + feed.label}
						aria-disabled={!editable || lastVisible}
						title={lastVisible
							? 'Keep at least one feed visible'
							: (hidden ? 'Show ' : 'Hide ') + feed.label}
						onclick={(event) => toggle(feed, hidden, event.currentTarget)}
					>
						<Icon name={hidden ? 'visibilityOff' : 'visibility'} />
					</button>
					{#if hidden}
						<span class="drag-placeholder" aria-hidden="true"></span>
					{:else}
						<button
							type="button"
							class="icon-button drag-handle"
							aria-label={'Reorder ' + feed.label}
							aria-describedby="feed-reorder-help"
							aria-keyshortcuts="ArrowUp ArrowDown"
							title="Drag to reorder, or use the up and down arrow keys"
							aria-disabled={!editable || lastVisible}
							onkeydown={(event) => reorderKey(event, index)}
						>
							<Icon name="reorder" />
						</button>
					{/if}
				</li>
			{/each}
		</ol>
		<p class="visually-hidden" role="status">
			{settings.write.busy ? 'Saving feed settings…' : announcement}
		</p>
	{/if}
</form>

<style>
	.workspace-heading {
		justify-content: flex-start;
	}
	header.workspace-heading > button.icon-button {
		color: var(--ink);
	}
	.appbar-save {
		margin-inline-start: auto;
		font-size: 14px;
		font-weight: 600;
	}
	.appbar-save:disabled {
		opacity: 0.5;
	}
	.feed-list {
		list-style: none;
		padding: 0;
		margin: 0 16px;
	}
	.feed-list li {
		display: flex;
		align-items: center;
		gap: 4px;
		min-height: 56px;
	}
	.feed-name {
		flex: 1;
		display: flex;
		align-items: center;
		gap: 10px;
	}
	.feed-list li.hidden {
		min-height: 72px;
		color: var(--ink-2);
	}
	.feed-status {
		display: block;
		font-size: 14px;
	}
	.craft-icon {
		width: 24px;
		height: 24px;
		flex: none;
		background: currentColor;
		mask: var(--craft-icon) center / contain no-repeat;
	}
	.drag-handle {
		touch-action: none;
		user-select: none;
		cursor: grab;
	}
	.drag-placeholder {
		flex: 0 0 48px;
	}
	[aria-disabled='true'] {
		opacity: 0.45;
		cursor: default;
	}
</style>
