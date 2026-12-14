<script lang="ts">
	import type { DraftMedia } from '../drafts/store';
	import { safeURL } from '#lib/public.ts';
	import { limitText } from './text-limit';
	let {
		title,
		description,
		cover
	}: {
		title: string;
		description: string;
		cover?: DraftMedia;
	} = $props();
	const cardTitle = $derived(
		limitText(title.trim(), { graphemes: 200, bytes: 2000 }) ||
			'CraftSky project'
	);
	const cardDescription = $derived(
		limitText(description.trim(), { graphemes: 300, bytes: 3000 })
	);
	const previewCover = $derived.by(() => {
		const size = cover?.uploaded?.size ?? cover?.blob?.size ?? 0;
		const mime = cover?.uploaded?.mimeType ?? cover?.mime ?? '';
		return size > 0 &&
			size <= 1_000_000 &&
			/^image\/(jpeg|png|webp)$/.test(mime)
			? cover
			: undefined;
	});
	let localURL = $state('');
	$effect(() => {
		if (!previewCover?.blob) {
			localURL = '';
			return;
		}
		const url = URL.createObjectURL(previewCover.blob);
		localURL = url;
		return () => URL.revokeObjectURL(url);
	});
	const imageURL = $derived(localURL || safeURL(previewCover?.remoteUrl));
</script>

<div role="group" aria-label="Project card preview">
	<h3>Project card preview</h3>
	<div class="project-card">
		{#if imageURL}<img src={imageURL} alt={previewCover?.alt || ''} />{/if}
		<div class="project-card-content">
			<strong>{cardTitle}</strong>
			{#if cardDescription}<p>{cardDescription}</p>{/if}
			<small>app.craftsky.social</small>
		</div>
	</div>
</div>

<style>
	h3 {
		margin: 0 0 8px;
		font-size: 14px;
		font-weight: 500;
		line-height: 20px;
	}
	.project-card {
		width: 100%;
		margin: 0;
		overflow: hidden;
		background: var(--paper-2);
		border: 1px solid var(--hairline);
		border-radius: 12px;
	}
	.project-card img {
		display: block;
		width: 100%;
		aspect-ratio: 2 / 1;
		object-fit: cover;
		object-position: center;
	}
	.project-card-content {
		display: grid;
		gap: 4px;
		padding: 12px;
		overflow-wrap: anywhere;
	}
	.project-card strong,
	.project-card p {
		display: -webkit-box;
		-webkit-box-orient: vertical;
		overflow: hidden;
	}
	.project-card strong {
		font-size: 16px;
		font-weight: 500;
		line-height: 20px;
		-webkit-line-clamp: 2;
		line-clamp: 2;
	}
	.project-card p {
		margin: 0;
		font-size: 14px;
		font-weight: 400;
		line-height: 20px;
		white-space: pre-wrap;
		-webkit-line-clamp: 3;
		line-clamp: 3;
	}
	.project-card small {
		color: var(--ink-3);
		font-size: 12px;
		line-height: 16px;
	}
</style>
