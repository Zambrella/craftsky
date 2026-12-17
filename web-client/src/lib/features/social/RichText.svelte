<script lang="ts">
	import { confirmExternalLink } from './prompt';
	import { facetParts } from './model';
	import { plainTextParts } from './plain-text';
	import type { Facet } from '#lib/api/types.ts';
	import Icon from '../shell/Icon.svelte';
	let {
		text,
		facets,
		detectPlainText = false
	}: {
		text: string;
		facets?: Facet[] | null;
		detectPlainText?: boolean;
	} = $props();
	const parts = $derived(
		detectPlainText ? plainTextParts(text) : facetParts(text, facets)
	);
</script>

{#each parts as part}{#if part.href}<a
			href={part.href}
			rel={part.external ? 'ugc nofollow noreferrer' : undefined}
			onclick={(event) => {
				if (part.external) confirmExternalLink(event);
			}}
		>
			{#if part.namedProject}<span class="project-link-icon">
					<Icon name="projectPost" />
				</span>{/if}{part.text}
		</a>{:else}{part.text}{/if}{/each}

<style>
	a {
		text-decoration: none;
	}

	a:hover {
		text-decoration: underline;
	}

	.project-link-icon {
		display: inline-block;
		margin-inline-end: 0.2em;
		vertical-align: -0.125em;
	}

	.project-link-icon :global(svg) {
		display: block;
		width: 1em;
		height: 1em;
	}
</style>
