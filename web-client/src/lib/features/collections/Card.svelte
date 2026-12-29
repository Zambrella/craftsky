<script lang="ts">
	import { notify } from '../social/toasts.svelte';
	import Icon from '../shell/Icon.svelte';
	import { onDestroy, onMount } from 'svelte';
	import type { CraftskyAPI } from '../../api/client';
	import { link, move, type Collection, type Tile } from './model';
	import { stillEligible } from './card';
	import { renderCard } from './render';
	import { canShareCard, shareCardFile } from '../social/profile-share-card';
	let { api, view }: { api: CraftskyAPI; view: Collection } = $props();
	const eligible = $derived(view.items?.filter((t) => t.media) ?? []);
	let selection = $state<Tile[]>([]),
		height = $state(1350),
		preview = $state(''),
		message = $state(''),
		busy = $state(false);
	let copyFailed = $state(false);
	async function copyLink() {
		copyFailed = false;
		try {
			await navigator.clipboard.writeText(link(view));
			if (active) notify('Link copied.');
		} catch {
			copyFailed = true;
		}
	}
	let file = $state.raw<File>();
	const canShare = $derived(!!file && canShareCard(file));
	let active = true,
		generation = 0;
	function reset() {
		if (preview) URL.revokeObjectURL(preview);
		preview = '';
		file = undefined;
		message = '';
	}
	onDestroy(() => {
		generation++;
		active = false;
		reset();
	});
	async function validate() {
		const [current, maker] = await Promise.all([
			api.collections.get(view),
			api.profiles.me()
		]);
		if (!active || !stillEligible(view, current, maker.did, selection))
			throw Error();
		return maker;
	}
	async function generate(deliver = false, download = false) {
		const attempt = ++generation;
		busy = true;
		message = '';
		try {
			if (!deliver) {
				reset();
				const maker = await validate();
				if (generation !== attempt) return;
				const rendered = await renderCard(view, maker, selection, height);
				await validate();
				if (generation !== attempt) return;
				file = rendered;
				preview = URL.createObjectURL(rendered);
			} else if (file) {
				await validate();
				if (generation !== attempt) return;
				if (download) {
					const a = document.createElement('a');
					a.href = preview;
					a.download = file.name;
					a.click();
				} else await shareCardFile(file, preview);
			}
		} catch (e) {
			if (generation !== attempt) return;
			if (!(e instanceof Error && e.name === 'AbortError')) {
				reset();
				message =
					'Could not verify or prepare this card. Refresh the collection and try again.';
			}
		} finally {
			if (generation === attempt) busy = false;
		}
	}
	let editor: HTMLDialogElement;
	let projectList: HTMLDivElement;
	let draft = $state<Tile[]>([]);
	function edit() {
		draft = selection.slice();
		editor.showModal();
		projectList.scrollTop = 0;
	}
	function update(items: Tile[], size = height) {
		selection = items;
		height = size;
		if (items.length) void generate();
	}
	onMount(() => {
		update(eligible.slice(0, 4));
	});
</script>

<div class="share-page">
	<header class="page-appbar">
		<button
			class="icon-button"
			aria-label="Back to collection"
			onclick={() => history.back()}
		>
			<Icon name="back" />
		</button>Share collection
	</header>
	<div class="content">
		<div class="studio">
			{#if selection.length}
				<div
					class="stage"
					style:aspect-ratio={1080 / height}
					style:width={`min(100%, calc(max(220px, 100dvh - 400px) * ${1080 / height}))`}
				>
					{#if preview}
						<img src={preview} alt="Share card preview" />
					{:else if message}
						<div role="alert">
							{message}<button class="link" onclick={() => generate()}>
								Try again
							</button>
						</div>
					{:else}<span role="status">Preparing preview…</span>{/if}
				</div>
				<div class="formats">
					{#each [1350, 1920] as size}
						<button
							aria-pressed={height === size}
							disabled={busy}
							onclick={() => {
								if (height !== size) update(selection, size);
							}}
						>
							<i class:tall={size === 1920}></i>{size === 1350
								? 'Post · 4:5'
								: 'Story · 9:16'}
						</button>
					{/each}
				</div>
				<div class="line">
					<strong>Projects · {selection.length} of 4</strong><button
						class="link"
						disabled={busy}
						onclick={edit}
					>
						Edit projects
					</button>
				</div>
				<div class="thumbs">
					{#each selection as tile, i}
						<button
							disabled={busy}
							onclick={edit}
							aria-label={'Edit project ' +
								(i + 1) +
								', ' +
								(tile.title || 'Project')}
						>
							<img src={tile.media?.image.thumb} alt="" /><b>{i + 1}</b>
						</button>
					{/each}
				</div>
			{:else}<p>No project photos available.</p>{/if}
		</div>
	</div>
	{#if selection.length}
		<div class="delivery">
			<div class="actions">
				{#if canShare}
					<button
						class="primary"
						disabled={busy || !preview}
						onclick={() => generate(true)}
					>
						<Icon name="publish" size={20} />Share image
					</button>
				{/if}
				<button
					class={canShare ? 'save' : 'primary'}
					disabled={busy || !preview}
					onclick={() => generate(true, true)}
				>
					<Icon name="download" size={20} />Save
				</button>
			</div>
			<button class="link" onclick={copyLink}>
				<Icon name="link" size={20} />Copy collection link
			</button>
			{#if copyFailed}<span role="alert">
					Could not copy the collection link.
				</span>{/if}
		</div>
	{/if}
</div>
<dialog
	closedby="any"
	class="craftsky-sheet"
	bind:this={editor}
	aria-label="Edit projects"
>
	<h2>Edit projects</h2>
	<p>Choose up to four. The first photo gets the most space.</p>
	<div class="projects" bind:this={projectList}>
		{#each [...draft, ...eligible.filter((t) => !draft.some((d) => d.makeUri === t.makeUri))] as tile, i (tile.makeUri)}
			{@const title = tile.title || 'Project'}
			<div class="row">
				<img src={tile.media?.image.thumb} alt="" loading="lazy" /><span>
					{title}
				</span>
				{#if i < draft.length}
					<button
						aria-label={'Move ' + title + ' earlier'}
						disabled={!i}
						onclick={() => (draft = move(draft, i, i - 1))}
					>
						<Icon name="moveUp" />
					</button>
					<button
						class="down"
						aria-label={'Move ' + title + ' later'}
						disabled={i === draft.length - 1}
						onclick={() => (draft = move(draft, i, i + 1))}
					>
						<Icon name="moveUp" />
					</button>
					<button
						aria-label={'Remove ' + title}
						disabled={draft.length === 1}
						onclick={() => (draft = draft.filter((_, j) => j !== i))}
					>
						<Icon name="close" />
					</button>
				{:else}
					<button
						aria-label={'Add ' + title}
						disabled={draft.length === 4}
						onclick={() => (draft = [...draft, tile])}
					>
						<Icon name="plus" />
					</button>
				{/if}
			</div>
		{/each}
	</div>
	<footer>
		<button
			class="primary"
			onclick={() => {
				editor.close();
				update(draft);
			}}
		>
			Done
		</button>
	</footer>
</dialog>

<style>
	.page-appbar {
		font-size: var(--app-bar-title-size);
		font-weight: var(--app-bar-title-weight);
		justify-content: flex-start;
		gap: 20px;
		padding-left: 4px;
	}
	.share-page {
		display: grid;
		height: 100dvh;
		grid-template-rows: auto minmax(0, 1fr) auto;
	}
	.content {
		overflow-y: auto;
		overscroll-behavior: contain;
	}
	.studio,
	.delivery {
		width: calc(100% - 32px);
		margin: 0 auto;
	}
	.studio {
		padding: 16px 0;
	}
	button {
		cursor: pointer;
		display: flex;
		align-items: center;
		justify-content: center;
		gap: 8px;
		font-weight: 600;
		min-height: 44px;
	}
	button:disabled {
		opacity: 0.5;
		cursor: default;
	}
	.stage {
		margin: 0 auto 22px;
		display: grid;
		place-items: center;
		grid-template-columns: minmax(0, 1fr);
		grid-template-rows: minmax(0, 1fr);
		text-align: center;
	}
	.thumbs button,
	.formats button,
	.row button,
	button.link {
		padding: 0;
		border: 0;
		border-radius: 0;
		background: transparent;
	}
	.stage img {
		width: 100%;
		height: 100%;
		display: block;
		box-shadow: 0 4px 14px #17142126;
	}
	.formats,
	.line,
	.actions,
	.thumbs,
	.row,
	footer {
		display: flex;
		align-items: center;
		gap: 10px;
	}
	.formats {
		border: 1px solid var(--ink-3);
		border-radius: 40px;
		gap: 0;
		overflow: hidden;
	}
	.formats button {
		flex: 1;
		min-height: 38px;
		font-size: 15px;
		gap: 12px;
	}
	.formats button + button {
		border-left: 1px solid var(--ink-3);
	}
	.formats button:focus-visible {
		outline-offset: -4px;
	}
	.formats button[aria-pressed='true'] {
		background: var(--success-ink);
		color: var(--surface);
	}
	i {
		width: 10px;
		height: 14px;
		border: 1.5px solid;
		border-radius: 2px;
	}
	i.tall {
		height: 16px;
		border-block-width: 3px;
	}
	.line {
		justify-content: space-between;
		margin-top: 4px;
		min-height: 48px;
	}
	.line strong {
		font-weight: 600;
	}
	button.link {
		color: var(--primary);
		padding-inline: 12px;
		border-radius: 24px;
	}
	button.link:hover,
	.row button:hover,
	.formats button[aria-pressed='false']:hover {
		background: color-mix(in srgb, var(--primary) 8%, transparent);
	}
	.thumbs {
		flex-wrap: wrap;
	}
	.thumbs button,
	.row img {
		width: 56px;
		aspect-ratio: 1;
		position: relative;
		border-radius: 12px;
		overflow: hidden;
	}
	.thumbs img {
		width: 100%;
		height: 100%;
		object-fit: cover;
	}
	b {
		position: absolute;
		bottom: 3px;
		left: 3px;
		border-radius: 50%;
		background: #132eac;
		color: white;
		font-size: 12px;
		width: 20px;
		line-height: 20px;
		font-weight: 600;
	}
	p {
		color: var(--ink-2);
		font-size: 13px;
		line-height: 1.35;
		margin: 16px 0;
	}
	.delivery {
		padding: 8px 0 max(8px, env(safe-area-inset-bottom));
		text-align: center;
	}
	.delivery .link {
		margin: 6px auto 0;
	}
	.actions {
		gap: 12px;
	}
	.primary,
	.save {
		border-radius: 40px;
		border: 1.5px solid var(--ink);
		font-size: 15px;
		font-weight: 700;
		gap: 6px;
		box-shadow: 3px 3px var(--ink);
		min-height: 48px;
	}
	.primary {
		flex: 1;
		background: var(--primary);
		color: var(--on-primary);
	}
	.save {
		background: var(--surface);
		min-width: min(116px, 36%);
	}
	.craftsky-sheet {
		padding: 16px 16px 0;
		background: var(--paper);
		color: var(--ink);
		overflow: hidden;
	}
	.craftsky-sheet h2 {
		margin: 0;
		font-size: 20px;
	}
	.craftsky-sheet p {
		margin: 8px 0;
	}
	.craftsky-sheet[open] {
		display: flex;
		flex-direction: column;
	}
	.projects {
		overflow-y: auto;
		overscroll-behavior: contain;
	}
	.row {
		gap: 2px;
		border-bottom: 1px solid var(--hairline);
		padding: 8px 0;
	}
	.row img {
		width: 44px;
		height: 44px;
		object-fit: cover;
		margin-right: 8px;
	}
	.row span {
		flex: 1;
		overflow-wrap: anywhere;
	}
	.row button {
		width: 42px;
	}
	.down {
		transform: rotate(180deg);
	}
	footer {
		flex-shrink: 0;
		background: var(--paper);
		padding: 14px 0 max(18px, env(safe-area-inset-bottom));
	}
</style>
