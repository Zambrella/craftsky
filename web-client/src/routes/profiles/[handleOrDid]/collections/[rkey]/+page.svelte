<script lang="ts">
	import AuthenticatedPage from '#lib/features/shell/AuthenticatedPage.svelte';
	import Metadata from '#lib/Metadata.svelte';
	import Gallery from '#lib/features/collections/Gallery.svelte';
	import { collectionPath } from '#lib/features/collections/model.ts';
	import { authorName } from '#lib/public.ts';
	import type { PageData } from './$types';
	let { data }: { data: PageData } = $props();
</script>

{#if data.authenticated}<AuthenticatedPage data={data.authenticated} />{:else}
	<Metadata
		title={data.collection.name + ' · ' + authorName(data.profile)}
		description={data.collection.description ||
			data.collection.count + ' projects on CraftSky'}
		path={collectionPath(data.collection)}
		image={data.collection.cover?.image.fullsize}
		imageAlt={data.collection.cover?.image.alt}
	/>
	{#key data.collection}<Gallery
			initial={data.collection}
			id={data.collection}
		/>{/key}
{/if}
