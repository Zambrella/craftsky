<script lang="ts">
	import type { QuotePreviewPost } from '#lib/api/types.ts';
	import Avatar from '#lib/Avatar.svelte';
	import ImportedPostLabel from '#lib/ImportedPostLabel.svelte';
	import StitchSpinner from '#lib/StitchSpinner.svelte';
	import SponsoredLabel from '#lib/SponsoredLabel.svelte';
	import { compactDate, fullTimestamp } from '#lib/public.ts';
	import { profileStyle, safeLink, name } from './model';
	import CompactIdentity from './CompactIdentity.svelte';
	import Icon from '../shell/Icon.svelte';
	import VideoThumbnail from './VideoThumbnail.svelte';
	import ExternalCard from './ExternalCard.svelte';
	type SummaryPost = Omit<QuotePreviewPost, 'uri' | 'cid'>;
	type Props =
		| { post: SummaryPost; href: string; saved?: boolean; selection?: never }
		| {
				post: Omit<SummaryPost, 'author'> & { author?: SummaryPost['author'] };
				href?: never;
				saved?: never;
				selection: {
					label: string;
					onclick: () => void;
					disabled?: boolean;
					loading?: boolean;
				};
		  };
	let { post, href, saved = false, selection }: Props = $props();
	const title = $derived(post.project?.common.title);
	const image = $derived(post.images?.[0]);
	const ratio = $derived(
		image?.aspectRatio &&
			image.aspectRatio.width > 0 &&
			image.aspectRatio.height > 0
			? image.aspectRatio.width / image.aspectRatio.height
			: undefined
	);
</script>

<div class="post-summary" class:selectable={selection}>
	{#if !selection && post.author}
		<header style={profileStyle(post.author.customisation)}>
			<a
				class="summary-author"
				href={saved ? href : '/profiles/' + encodeURIComponent(post.author.did)}
				aria-label={saved
					? 'View saved post by ' + name(post.author)
					: 'View profile of ' + name(post.author)}
			>
				<Avatar author={post.author} />
				<CompactIdentity author={post.author} />
			</a>
			{#if saved}<a class="summary-time" {href}>
					{@render timestamp()}
				</a>{:else}{@render timestamp()}{/if}
		</header>
	{/if}
	{#if selection}
		<div class="summary-content">{@render content()}</div>
	{:else}
		<a class="summary-content" {href}>{@render content()}</a>
	{/if}
	{#if !post.video && !image && post.external && safeLink(post.external.uri)}
		<div class="summary-external">
			<ExternalCard external={post.external} compact passive={!!selection} />
		</div>
	{/if}
	{#if selection}
		{@render timestamp()}
		<button
			class="summary-selection"
			type="button"
			aria-label={selection.label}
			aria-busy={selection.loading || undefined}
			onclick={selection.onclick}
			disabled={selection.disabled}
		></button>
	{/if}
</div>

{#snippet content()}
	<ImportedPostLabel source={post.externalImport?.source} />
	{#if post.sponsored}<SponsoredLabel />{/if}
	{#if selection}
		<div class="summary-title">
			<h3>{selection.label}</h3>
			{#if selection.loading}
				<span class="selection-progress">
					<StitchSpinner label="Loading project details" />
				</span>
			{/if}
		</div>
	{:else if title}
		<h3>{title}</h3>
	{/if}
	{#if post.text}<p class="summary-text">{post.text}</p>{/if}
	{#if post.video && ((!saved && !selection) || !image)}<VideoThumbnail
			video={post.video}
		/>{:else if image && safeLink(image.thumb || image.fullsize || '')}<div
			class="summary-image"
			style:--image-ratio={ratio || 1}
			class:unknown-ratio={!ratio}
		>
			<img
				src={safeLink(image.thumb || image.fullsize || '')}
				alt={image.alt}
				loading="lazy"
			/>
		</div>{/if}
{/snippet}

{#snippet timestamp()}
	<time datetime={post.createdAt} title={fullTimestamp(post.createdAt)}
		>{#if post.editedAt}<Icon name="edit" size={13} />{/if}{compactDate(
			post.createdAt
		)}</time
	>
{/snippet}

<style>
	.post-summary {
		display: block;
		padding: 12px;
		color: var(--ink);
		text-decoration: none;
		container-type: inline-size;
	}
	.selectable {
		position: relative;
		--post-image-max-height: min(50svh, 360px);
	}
	.post-summary .summary-selection {
		position: absolute;
		z-index: 1;
		inset: 0;
		width: 100%;
		background: transparent;
		border: 0;
		border-radius: inherit;
		box-shadow: none;
	}
	.post-summary .summary-selection:hover:not(:disabled) {
		background: color-mix(in srgb, var(--primary) 8%, transparent);
	}
	.summary-selection:focus-visible {
		outline: 2px solid var(--primary);
		outline-offset: -2px;
	}
	.summary-title {
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 8px;
	}
	.summary-title:not(:first-child) {
		margin-top: 8px;
	}
	.summary-title h3 {
		margin: 0;
		overflow-wrap: anywhere;
	}
	.selection-progress {
		display: flex;
		flex: none;
	}
	.selection-progress :global(.stitch-spinner),
	.selection-progress :global(svg) {
		width: 18px;
		height: 18px;
	}
	.selectable time {
		margin-top: 4px;
		min-width: 0;
	}
	header {
		display: flex;
		gap: 12px;
		align-items: center;
		min-width: 0;
	}
	header :global(.avatar) {
		flex-shrink: 0;
	}
	.summary-author,
	.summary-content,
	.summary-time {
		color: inherit;
		text-decoration: none;
	}
	.summary-author {
		display: flex;
		align-items: center;
		gap: 12px;
		min-width: 0;
		flex: 1;
	}
	.summary-content {
		display: block;
	}
	time {
		display: inline-flex;
		align-items: center;
		gap: 4px;
		flex-shrink: 0;
		min-width: 48px;
		justify-content: flex-end;
		font-size: 12px;
		line-height: 1.45;
		color: var(--ink-2);
	}
	h3 {
		margin: 8px 0 0;
		font-size: 14px;
		font-weight: 600;
		line-height: 1.4;
	}
	.summary-text {
		margin: 8px 0 0;
		display: -webkit-box;
		-webkit-line-clamp: 4;
		line-clamp: 4;
		-webkit-box-orient: vertical;
		overflow: hidden;
		line-height: 1.5;
	}
	.summary-image {
		margin-top: 8px;
		width: 100%;
		height: min(
			calc(100cqw / var(--image-ratio)),
			var(--post-image-max-height)
		);
		border-radius: 8px;
		border: 1px solid var(--hairline);
		overflow: hidden;
		background: var(--paper-2);
	}
	.summary-image.unknown-ratio {
		height: 320px;
		max-height: var(--post-image-max-height);
	}
	.summary-image img {
		display: block;
		width: 100%;
		height: 100%;
		object-fit: contain;
	}
	.summary-external {
		margin-top: 8px;
	}
	.selectable :global(.video-thumbnail) {
		max-block-size: var(--post-image-max-height);
	}
	@media (min-width: 768px) {
		.selectable .summary-image {
			max-inline-size: calc(var(--post-image-max-height) * var(--image-ratio));
		}
		.selectable :global(.video-thumbnail) {
			max-inline-size: calc(var(--post-image-max-height) * 16 / 9);
		}
	}
</style>
