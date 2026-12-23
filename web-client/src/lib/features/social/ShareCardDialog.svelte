<script lang="ts">
	import { onMount, onDestroy, untrack } from 'svelte';
	import type { Profile } from '#lib/api/client.ts';
	import { label } from '#lib/public.ts';
	import Icon from '../shell/Icon.svelte';
	import { Work } from './work.svelte';
	import { renderProjectCard, type ProjectCover } from './project-share-card';
	import { shareCardEffects } from './share-card-effects';
	import {
		profileShareURL,
		renderProfileShareCard,
		captureProfileShareCardEffects,
		shareCardFile,
		canShareCard
	} from './profile-share-card';
	let {
		profile,
		projectLink,
		project,
		onClose,
		returnFocus
	}: (
		| { profile: Profile; project?: never; projectLink?: never }
		| { project: ProjectCover; profile?: never; projectLink: string }
	) & { onClose: () => void; returnFocus?: HTMLElement } = $props();
	let dialog: HTMLDialogElement;
	let copying = $state(false);
	let copyError = $state('');
	async function copyLink() {
		copying = true;
		copyError = '';
		try {
			await navigator.clipboard.writeText(
				profile ? profileShareURL(profile.did) : projectLink!
			);
		} catch {
			copyError = 'The link could not be copied. Please try again.';
		} finally {
			copying = false;
		}
	}
	let file = $state<File>();
	const download = $derived(!!file && !canShareCard(file));
	let url = $state('');
	let exportedURL = $state('');
	const work = new Work(
		untrack(() => (project ? 'social.Feed.action' : 'social.Profile.action'))
	);
	const id = $props.id();
	function effects(node: HTMLElement, enabled: boolean) {
		if (!project) return shareCardEffects(node, enabled);
	}
	function prepare() {
		return work.run(
			async () => {
				if (project) {
					const preview = await renderProjectCard(project);
					return { preview, exported: preview };
				}
				const preview = await renderProfileShareCard(profile!);
				return {
					preview,
					exported: await captureProfileShareCardEffects(preview)
				};
			},
			(value) => {
				file = value.exported;
				url = URL.createObjectURL(value.preview);
				exportedURL = URL.createObjectURL(value.exported);
			}
		);
	}
	onMount(() => {
		dialog.showModal();
		void prepare();
		return () => {
			dialog.close();
			returnFocus?.focus({ preventScroll: true });
		};
	});
	onDestroy(() => {
		work.dispose();
		if (url) URL.revokeObjectURL(url);
		if (exportedURL) URL.revokeObjectURL(exportedURL);
	});
</script>

<dialog
	bind:this={dialog}
	aria-labelledby={id + '-title'}
	oncancel={(event) => {
		event.preventDefault();
		if (!work.busy || !file) onClose();
	}}
	onclick={(event) => {
		if (event.target === dialog && (!work.busy || !file)) {
			const bounds = dialog.getBoundingClientRect();
			if (
				event.clientX < bounds.left ||
				event.clientX > bounds.right ||
				event.clientY < bounds.top ||
				event.clientY > bounds.bottom
			)
				onClose();
		}
	}}
>
	<header>
		<h2 id={id + '-title'}>
			{project ? 'Your project card' : 'Your share card'}
		</h2>
		<button
			class="close-card"
			aria-label={project ? 'Close project card' : 'Close share card'}
			disabled={work.busy && !!file}
			onclick={onClose}
		>
			<Icon name="close" />
		</button>
	</header>
	<div class="card-stage" use:effects={!!url && !work.busy}>
		<div
			class="artwork"
			class:profile={!!profile}
			aria-busy={work.busy && !file}
		>
			{#if url}<img
					src={url}
					width={project ? 1080 : 1200}
					height={project ? 1350 : 1500}
					alt={project
						? [project.title, project.maker, project.pattern, project.badge]
								.filter(Boolean)
								.join('. ')
						: `${profile!.displayName?.trim() || profile!.handle}, @${profile!.handle}. ${profile!.crafts.map(label).join(', ')}. Scan to open this CraftSky profile.`}
				/>
			{:else}<div class="preparing" role="status">
					{work.error
						? project
							? 'Couldn’t prepare your project card.'
							: 'Couldn’t prepare your card.'
						: 'Loading...'}
				</div>{/if}
		</div>
	</div>
	<button
		class="share-card-button"
		disabled={work.busy}
		onclick={() => {
			if (file) void work.run(() => shareCardFile(file!, exportedURL));
			else void prepare();
		}}
		aria-busy={work.busy}
	>
		<Icon name={download ? 'download' : 'share'} /><span>
			{work.busy
				? 'Loading...'
				: !file && work.error
					? 'Try again'
					: download
						? 'Download'
						: 'Share'}
		</span>
	</button>
	<button
		class="copy-link"
		disabled={copying || (work.busy && !!file)}
		onclick={copyLink}
	>
		<Icon name="link" size={20} />Copy link
	</button>
	{#if copyError}<p class="message" role="status">{copyError}</p>{/if}
	{#if work.error}<p class="message" role="alert">{work.error}</p>{/if}
</dialog>

<style>
	dialog {
		width: min(560px, calc(100vw - 48px));
		max-width: none;
		max-height: calc(100svh - 48px);
		margin: auto;
		padding: 20px;
		border: 0;
		border-radius: 0;
		background: transparent;
		box-shadow: none;
		color: #f5efe4;
		overflow-y: auto;
		overflow-x: hidden;
		color-scheme: light;
	}
	dialog::backdrop {
		background: rgb(22 18 16 / 80%);
	}
	header {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 16px;
		margin-bottom: 20px;
	}
	h2 {
		font:
			600 24px Outfit,
			sans-serif;
		margin: 0;
		color: #f5efe4;
	}
	.close-card {
		width: 40px;
		height: 40px;
		min-height: 40px;
		min-width: 40px;
		flex: 0 0 40px;
		aspect-ratio: 1;
		padding: 8px;
		border-radius: 50%;
		background: #f5efe4;
		color: #161210;
		border: 0;
		box-shadow: none;
		display: grid;
		place-items: center;
	}
	.card-stage {
		aspect-ratio: 4 / 5;
		position: relative;
	}
	.card-stage:global(.motion-enabled) {
		touch-action: none;
		cursor: grab;
	}
	.card-stage:global(.dragging) {
		cursor: grabbing;
	}
	.artwork {
		position: relative;
		width: 100%;
		height: 100%;
		transform-origin: center;
		aspect-ratio: 4 / 5;
		background: #1535d6;
		overflow: hidden;
	}
	.artwork.profile {
		box-shadow:
			inset 1px 1px 2px #ffffff77,
			inset -1px -1px 2px #07186199,
			6px 7px #161210;
	}
	.artwork img {
		user-select: none;
		pointer-events: none;
		display: block;
		width: 100%;
		height: 100%;
	}
	.preparing {
		height: 100%;
		display: grid;
		place-items: center;
		font-size: 18px;
	}
	.copy-link {
		margin: 12px auto 0;
		display: flex;
		align-items: center;
		justify-content: center;
		min-height: 48px;
		gap: 8px;
		color: #f5efe4;
		background: transparent;
		border: 0;
		box-shadow: none;
		font:
			600 16px Outfit,
			sans-serif;
	}
	.share-card-button {
		margin: 28px 0 0;
		width: 100%;
		min-height: 48px;
		padding: 12px 24px;
		display: flex;
		align-items: center;
		justify-content: center;
		gap: 8px;
		background: #f5efe4;
		color: #161210;
		border: 2px solid #161210;
		border-radius: 999px;
		box-shadow: 4px 5px #161210;
		font:
			700 16px/20px Outfit,
			sans-serif;
		opacity: 1;
	}
	.share-card-button:disabled,
	.close-card:disabled {
		background: #f5efe4;
		color: #161210;
		opacity: 1;
		cursor: wait;
	}
	.message {
		margin: 14px 0 0;
		color: #f5efe4;
		text-align: center;
		font:
			400 14px/1.5 Outfit,
			sans-serif;
	}
</style>
