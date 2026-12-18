<script lang="ts">
	import StitchSpinner from '#lib/StitchSpinner.svelte';
	let {
		busy,
		label,
		pending
	}: { busy: boolean; label: string; pending: string } = $props();
</script>

{#if busy}
	<span aria-hidden="true"><StitchSpinner /></span>
	{pending}
{:else}
	{label}
{/if}

<style>
	span {
		display: inline-flex;
	}
	span :global(.stitch-spinner),
	span :global(svg) {
		color: inherit;
		width: 18px;
		height: 18px;
	}
</style>
