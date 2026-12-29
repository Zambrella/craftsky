<script lang="ts">
	import { CollectionMutation, mutationError } from './mutation';
	import ProjectPicker from './ProjectPicker.svelte';
	import Icon from '../shell/Icon.svelte';
	import { beforeNavigate } from '$app/navigation';
	import { onMount } from 'svelte';
	import {
		MutationOutcomeUnknownError,
		APIError,
		type CraftskyAPI
	} from '../../api/client';
	import {
		collectionPath,
		chosen,
		exactPhoto,
		key,
		type Collection,
		type Tile,
		type RecordData
	} from './model';
	import { collectionLimits } from './limits';
	import RecordTextField from '#lib/RecordTextField.svelte';
	import { usePrompt } from '../social/prompt';

	import '../composer/composer.css';
	const confirmChange = usePrompt();
	const titleId = $props.id();
	let scroll: HTMLDivElement;
	import Grid from './Grid.svelte';
	let {
		api,
		old,
		close,
		seed
	}: {
		api: CraftskyAPI;
		old?: Collection;
		close: (destination?: string) => Promise<void>;
		seed?: Tile;
	} = $props();
	let draft = $state<RecordData>({ name: '', position: Date.now(), items: [] }),
		pool = $state<Record<string, Tile>>({}),
		busy = $state(false),
		deleting = $state(false),
		message = $state(''),
		preview = $state(false);
	let retry = $state<boolean>(),
		conflict = $state(false);
	let picking = $state(false);
	const mutation = new CollectionMutation();
	let original = $state('');
	let leaving = false;
	let confirming = false;
	const signature = $derived(
		JSON.stringify([
			draft.name,
			draft.description ?? '',
			draft.items.map((item) => [
				item.make,
				item.photo?.source,
				item.photo?.image
			]),
			draft.cover?.make,
			draft.cover?.photo.source,
			draft.cover?.photo.image,
			draft.cover?.x,
			draft.cover?.y
		])
	);
	const changed = $derived(original !== '' && signature !== original);

	async function requestClose(destination?: string) {
		if (busy || confirming) return;
		if (changed) {
			confirming = true;
			const pending = retry !== undefined;
			const discard = await confirmChange({
				title: pending ? 'Leave collection?' : 'Discard changes?',
				detail: pending
					? 'Your change may already have been saved. Leaving will stop you from retrying it here.'
					: 'Your changes to this collection won’t be saved.',
				confirmLabel: pending ? 'Leave' : 'Discard',
				cancelLabel: pending ? 'Stay' : 'Keep editing',
				danger: true
			});
			confirming = false;
			if (!discard) return;
		}
		leaving = true;
		try {
			await close(destination);
		} finally {
			leaving = false;
		}
	}

	beforeNavigate((nav) => {
		if (leaving || nav.willUnload || (!busy && !changed)) return;
		nav.cancel();
		void requestClose(nav.to?.url.href);
	});

	function beforeLeave(event: BeforeUnloadEvent) {
		if (leaving || !changed) return;
		event.preventDefault();
		event.returnValue = '';
	}

	onMount(() => {
		if (old?.record) draft = structuredClone($state.snapshot(old.record));
		for (const tile of old?.items ?? []) pool[key(tile.makeUri)] = tile;
		if (seed) {
			pool[key(seed.makeUri)] = seed;
			draft.items.push({ make: key(seed.makeUri) });
		}
		original = signature;
	});
	const tiles = $derived(
		draft.items.map((entry) => ({
			...pool[entry.make],
			media: chosen(pool[entry.make]?.choices ?? [], entry.photo)
		}))
	);
	const manualCovers = false;
	const selectedCover = $derived(
		draft.cover
			? exactPhoto(pool[draft.cover.make]?.choices ?? [], draft.cover.photo)
			: undefined
	);
	async function commit(remove = false) {
		if (busy) return;
		if (
			remove &&
			!(await confirmChange({
				title: 'Delete collection?',
				detail:
					'This removes the collection from your public repository. Your projects will stay.',
				confirmLabel: 'Delete',
				danger: true
			}))
		)
			return;
		busy = true;
		deleting = remove;

		message = '';
		const { data, operation } = mutation.prepare(draft, remove);
		try {
			if (remove && old) {
				await api.collections.remove(old, operation);
				leaving = true;
				location.replace('/profiles/' + encodeURIComponent(old.did));
				return;
			}
			const saved = await api.collections.save(data, operation, old);
			leaving = true;
			location.replace(collectionPath(saved));
		} catch (e) {
			leaving = false;
			retry = e instanceof MutationOutcomeUnknownError ? remove : undefined;
			conflict = !!old && e instanceof APIError && e.status === 409;
			message = mutationError(e);
			busy = false;
		}
	}
</script>

<svelte:window
	onbeforeunload={beforeLeave}
	onkeydown={(event) => {
		if (
			event.key === 'Escape' &&
			!event.defaultPrevented &&
			!picking &&
			!document.querySelector('dialog[open], .app-main[inert]')
		) {
			event.preventDefault();
			void requestClose();
		}
	}}
/>

<section class="composer" aria-labelledby={titleId}>
	<header class="composer-heading page-appbar">
		<button
			type="button"
			class="icon-button close-composer"
			aria-label="Close editor"
			onclick={() => requestClose()}
			disabled={busy}
		>
			<Icon name="close" />
		</button>
		<h1 id={titleId}>{old ? 'Edit collection' : 'New collection'}</h1>
		{#if retry === undefined}<button
				class="save-draft"
				disabled={busy}
				onclick={() => {
					preview = !preview;
					scroll.scrollTop = 0;
				}}
			>
				{preview ? 'Back to editing' : 'Preview'}
			</button>{/if}
	</header>
	<div class="composer-scroll" bind:this={scroll}>
		<fieldset class="editor-fields" disabled={busy}>
			{#if retry !== undefined}
				<p role="alert">
					The change could not be confirmed. Retry the same request to check its
					outcome.
				</p>
				<button class="primary" onclick={() => commit(retry)}>
					{busy
						? retry
							? 'Deleting…'
							: 'Saving…'
						: retry
							? 'Retry same deletion'
							: 'Retry same save'}
				</button>
			{:else}
				{#if preview}
					<h2>{draft.name}</h2>
					<p>{draft.description ?? ''}</p>
					<Grid did={old?.did ?? ''} {tiles} preview />
				{:else}
					{#if !old}
						<p>
							A collection groups your projects into a gallery on your profile.
							You can share it with a single link.
						</p>
					{/if}
					<RecordTextField
						label="Name"
						name="collection.name"
						required
						bind:value={draft.name}
						limit={collectionLimits.name}
					/>
					<RecordTextField
						label="Description"
						name="collection.description"
						rows={3}
						bind:value={
							() => draft.description ?? '',
							(value) => (draft.description = value)
						}
						limit={collectionLimits.description}
					/>
					<ProjectPicker
						{api}
						bind:draft
						bind:pool
						bind:picking
						{manualCovers}
					/>
					{#if manualCovers && draft.cover}
						{#if selectedCover}
							<label>
								Horizontal focus<input
									type="range"
									max="10000"
									bind:value={draft.cover.x}
								/>
							</label>
							<label>
								Vertical focus<input
									type="range"
									max="10000"
									bind:value={draft.cover.y}
								/>
							</label>
						{:else}<p>
								Cover unavailable. Showing the automatic cover.
							</p>{/if}<button onclick={() => (draft.cover = undefined)}>
							Automatic cover
						</button>
					{/if}
				{/if}
				{#if old && !preview}<button
						class="danger"
						onclick={() => commit(true)}
					>
						{busy && deleting ? 'Deleting…' : 'Delete collection'}
					</button>{/if}
			{/if}
		</fieldset>
	</div>
	{#if retry === undefined}
		<div class="composer-actions">
			{#if message}<p class="composer-error" role="alert">{message}</p>{/if}
			{#if conflict}<button
					onclick={() => {
						leaving = true;
						location.reload();
					}}
				>
					Discard edits and reload
				</button>{/if}
			<button
				class="primary"
				disabled={busy || !draft.name.trim() || (!old && !draft.items.length)}
				onclick={() => commit()}
			>
				{busy && !deleting ? 'Saving…' : 'Save collection'}
			</button>
		</div>
	{/if}
</section>

<style>
	.composer button.close-composer {
		border: 0;
		background: transparent;
		padding: 0;
	}
	.composer .editor-fields {
		grid-template-columns: minmax(0, 1fr);
	}
	.composer :global(.project-detail-page) {
		gap: 0;
	}
	.composer :global(.project-detail-heading) {
		padding-inline: 4px 0;
		gap: 20px;
	}
	.composer :global(.project-detail-heading .project-detail-back) {
		color: var(--ink-2);
	}
	.composer :global(.project-detail-scroll) {
		padding-top: 16px;
		scrollbar-width: thin;
	}
	.composer :global(.detail-action) {
		font-size: 15px;
		font-weight: 700;
	}
	.composer-actions {
		border-top: 1px solid var(--hairline);
	}
	.composer-actions button.primary {
		flex: none;
	}
</style>
