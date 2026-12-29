<script lang="ts">
	import { coverOffset } from './cover';
	import type { Media } from './model';
	let {
		media,
		x = 5000,
		y = 5000
	}: { media: Media; x?: number; y?: number } = $props();
	let w = $derived(media.image.aspectRatio?.width || 1);
	let h = $derived(media.image.aspectRatio?.height || 1);
	function offset(size: number) {
		return size <= Math.min(w, h)
			? 50
			: (100 * coverOffset(size, Math.min(w, h), size === w ? x : y)) /
					Math.abs(w - h);
	}
</script>

<img
	src={media.image.thumb}
	alt={media.image.alt || ''}
	style:object-position={offset(w) + '% ' + offset(h) + '%'}
/>

<style>
	img {
		width: 100%;
		height: 100%;
		object-fit: cover;
		display: block;
		border-radius: inherit;
	}
</style>
