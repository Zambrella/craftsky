<script lang="ts">
	import { challengeMask } from './challenge-page';

	import Icon from '../shell/Icon.svelte';
	import { homeChallenges } from './challenge-discovery.svelte';
	import { page } from '$app/state';

	const events = homeChallenges();
</script>

{#if events.failed}<button onclick={events.refresh}>
		Retry challenges
	</button>{/if}
{#each events.tabs as item (item.id)}
	<a
		href={item.href}
		aria-current={page.url.searchParams.get('challenge') === item.id.slice(10)
			? 'page'
			: undefined}
	>
		{#if item.iconSvg}<span
				aria-hidden="true"
				style:mask={challengeMask(item.iconSvg) + ' center / contain no-repeat'}
			></span>{:else}<Icon name="trophy" size={18} />{/if}{item.label}
	</a>
{/each}

<style>
	span {
		width: 18px;
		height: 18px;
		background: currentColor;
	}
	a {
		gap: 6px;
	}
</style>
