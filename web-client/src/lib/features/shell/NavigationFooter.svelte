<script lang="ts">
	import FeedbackMenu from '../moderation/FeedbackMenu.svelte';
	const version = __CRAFTSKY_VERSION__.trim();
</script>

<div class="sidebar-about">
	<a href="https://craftsky.social/terms" target="_blank" rel="noreferrer">
		Terms
	</a><a
		href="https://craftsky.social/privacy"
		target="_blank"
		rel="noreferrer"
	>
		Privacy
	</a><FeedbackMenu />
	{#if version}<small>{version}</small>{/if}
</div>
