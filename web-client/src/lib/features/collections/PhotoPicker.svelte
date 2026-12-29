<script lang="ts">
	import { key, type Photo, type Media, type RecordData } from './model';
	import Icon from '../shell/Icon.svelte';
	let {
		choose,
		draft = $bindable(),
		make,
		photos,
		media,
		title,
		manualCovers
	}: {
		choose: (photo: Photo) => void;
		draft: RecordData;
		make: string;
		photos: Media[];
		media?: Media;
		title: string;
		manualCovers: boolean;
	} = $props();
</script>

<div
	class="photo-options"
	role="group"
	aria-label={`Choose a photo for ${title}`}
>
	{#each photos as m, n}
		{@const photo = {
			source: key(m.source),
			image: m.image.cid
		}}
		<button
			class="photo"
			aria-label={`Photo ${n + 1} of ${photos.length}`}
			aria-pressed={media === m}
			onclick={() => choose(photo)}
		>
			<img src={m.image.thumb} alt={m.image.alt} />
			{#if media === m}<span>
					<Icon name="check" bold size={16} />
				</span>{/if}
		</button>
		{#if manualCovers}
			<button
				onclick={() =>
					(draft.cover = {
						make,
						photo,
						x: 5000,
						y: 5000
					})}
			>
				Use for cover
			</button>
		{/if}
	{/each}
</div>

<style>
	.photo-options {
		display: grid;
		grid-template-columns: repeat(auto-fill, minmax(min(96px, 100%), 1fr));
		gap: 8px;
		padding: 0 0 12px;
	}
	.photo-options .photo {
		position: relative;
		display: block;
		aspect-ratio: 1;
		padding: 0;
		border: 0;
		min-width: 0;
		width: 100%;
		border-radius: 16px;
		box-shadow: none;
		overflow: hidden;
	}
	.photo img {
		position: absolute;
		inset: 0;
		width: 100%;
		height: 100%;
	}
	.photo[aria-pressed='true']::after {
		content: '';
		position: absolute;
		inset: 0;
		border: 3px solid var(--primary);
		border-radius: inherit;
	}
	.photo:focus-visible {
		outline: 3px solid var(--ink);
		outline-offset: 1px;
	}
	.photo span {
		position: absolute;
		top: 6px;
		right: 6px;
		width: 24px;
		height: 24px;
		display: grid;
		place-items: center;
		border-radius: 50%;
		background: var(--primary);
		color: var(--on-primary, white);
	}
	.photo span :global(svg) {
		width: 16px;
		height: 16px;
	}

	img {
		object-fit: cover;
		border-radius: 16px;
	}
</style>
