<script lang="ts">
	import PlusTierIcon from './PlusTierIcon.svelte';
	import { nativeIconAliases, nativeIconPaths } from './native-icons.ts';
	let {
		name,
		size = 24,
		filled = false,
		bold = false
	}: {
		name: string;
		size?: number;
		filled?: boolean;
		bold?: boolean;
	} = $props();
	let icon = $derived(
		nativeIconPaths[nativeIconAliases[name] || name] || nativeIconPaths.info
	);
</script>

{#if name === 'trophy'}
	<svg
		width={size}
		height={size}
		viewBox="0 0 24 24"
		fill="none"
		stroke="currentColor"
		stroke-width="1.7"
		stroke-linejoin="round"
		aria-hidden="true"
	>
		<path
			d="M6 3h12v5a6 6 0 0 1-12 0zM6 5H2q0 6 5 6m11-6h4q0 6-5 6m-5 3v6m-5 1h10"
		/>
	</svg>
{:else if name === 'subscription'}
	<PlusTierIcon {size} />
{:else}
	<svg
		width={size}
		height={size}
		viewBox="0 0 1024 1024"
		fill="currentColor"
		aria-hidden="true"
		focusable="false"
	>
		<path
			d={bold
				? icon.bold || icon.regular
				: filled
					? icon.fill || icon.regular
					: icon.regular}
		/>
	</svg>
{/if}
