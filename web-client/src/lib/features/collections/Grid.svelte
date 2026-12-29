<script lang="ts">
	import type { Tile } from './model';
	import { key } from './model';
	let {
		tiles,
		did,
		preview = false
	}: { tiles: Tile[]; did: string; preview?: boolean } = $props();
	let width = $state(0);
	const columns = $derived(width >= 900 ? 4 : width >= 600 ? 3 : 2);
	const gap = 10;
	function span(tile: Tile) {
		const ratio = tile.media?.image.aspectRatio;
		const tileWidth = width / columns - gap;
		return Math.round(
			tileWidth * (ratio ? ratio.height / ratio.width : 1) + gap
		);
	}
</script>

<div
	class="grid"
	style:--gap={gap + 'px'}
	bind:clientWidth={width}
	class:ready={width > 0}
	style:grid-template-columns={'repeat(' + columns + ',minmax(0,1fr))'}
>
	{#each tiles as tile (tile.makeUri)}
		{#if tile.media}
			<a
				href={preview || !tile.postUri
					? undefined
					: '/posts/' +
						encodeURIComponent(did) +
						'/' +
						encodeURIComponent(key(tile.postUri))}
				style:grid-row={width ? 'span ' + span(tile) : undefined}
			>
				<img
					src={tile.media.image.thumb}
					loading="lazy"
					alt={tile.media.image.alt || tile.title || 'Project'}
				/>
				{#if tile.media.video}<span aria-label="Video">▶</span>{/if}
			</a>
		{/if}
	{/each}
</div>

<style>
	.grid {
		display: grid;
		gap: var(--gap);
		padding: 5px;
	}
	.ready {
		grid-auto-rows: 1px;
		row-gap: 0;
	}
	a {
		position: relative;
		display: block;
		align-self: start;
		border-radius: 16px;
	}
	a[href]::after {
		content: '';
		position: absolute;
		inset: 0;
		border-radius: inherit;
		background: var(--ink);
		opacity: 0;
		transition: opacity 160ms;
	}
	a[href]:hover::after {
		opacity: 0.06;
	}
	a[href]:active::after {
		opacity: 0.16;
		transition: none;
	}
	img {
		display: block;
		width: 100%;
		border-radius: 16px;
	}
	.ready a {
		height: calc(100% - var(--gap));
	}
	.ready img {
		height: 100%;
		object-fit: cover;
	}
	span {
		position: absolute;
		left: 10px;
		bottom: 10px;
		background: #0009;
		color: white;
		border-radius: 50%;
		padding: 6px 10px;
	}
</style>
