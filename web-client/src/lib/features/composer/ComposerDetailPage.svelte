<script lang="ts">
	import type { Snippet } from 'svelte';
	import { mountComposerPage } from './page-layout';
	import ComposerDetailAction from './ComposerDetailAction.svelte';
	import Icon from '../shell/Icon.svelte';
	let {
		id,
		title,
		onback,
		backLabel = 'Back to project',
		disabled = false,
		focusTitle = false,
		describedby,
		children,
		actions
	}: {
		id: string;
		title: string;
		backLabel?: string;
		onback: () => void | Promise<void>;
		disabled?: boolean;
		focusTitle?: boolean;
		describedby?: string;
		children: Snippet;
		actions?: Snippet;
	} = $props();
	let heading: HTMLHeadingElement;
	let detailPage: HTMLElement;
	$effect(() => {
		if (focusTitle) heading?.focus({ preventScroll: true });
	});

	function handleKey(event: KeyboardEvent) {
		if (
			event.key === 'Enter' &&
			event.target instanceof HTMLInputElement &&
			!(event.target.type === 'search' && event.target.form) &&
			detailPage.contains(event.target)
		)
			event.preventDefault();
		if (
			event.key === 'Escape' &&
			!event.defaultPrevented &&
			!document.querySelector('.app-main[inert]') &&
			!document.querySelector('dialog[open]')
		) {
			event.preventDefault();
			void onback();
		}
	}
</script>

<svelte:window onkeydown={handleKey} />
<div class="project-detail-host">
	<section
		id={id + '-page'}
		class="project-detail-page composer"
		aria-labelledby={id + '-title'}
		aria-describedby={describedby}
		bind:this={detailPage}
		use:mountComposerPage
	>
		<header class="workspace-header project-detail-heading page-appbar">
			<button
				type="button"
				class="icon-button project-detail-back"
				aria-label={backLabel}
				onclick={onback}
			>
				<Icon name="back" />
			</button>
			<h1 id={id + '-title'} tabindex="-1" bind:this={heading}>
				{title}
			</h1>
		</header>
		<div class="project-detail-scroll">
			<fieldset class="project-detail-fields" {disabled}>
				{@render children()}
			</fieldset>
		</div>
		{#if actions}{@render actions()}{:else}
			<ComposerDetailAction ondone={() => void onback()} />
		{/if}
	</section>
</div>

<style>
	.project-detail-page {
		position: fixed;
		z-index: 25;
		top: 0;
		left: var(--app-content-left, 0px);
		width: var(--app-content-width, 100vw);
		max-width: none;
		height: var(--composer-detail-height, 100dvh);
		margin: 0;
		background: var(--paper);
	}
	.project-detail-heading {
		justify-content: flex-start;
	}
	.project-detail-back {
		color: var(--ink);
		width: 48px;
		height: 48px;
		border: 0;
		border-radius: 50%;
		padding: 12px;
		background: transparent;
		box-shadow: none;
	}
	.project-detail-scroll {
		flex: 1;
		min-height: 0;
		overflow: auto;
		padding: 24px 16px calc(84px + env(safe-area-inset-bottom));
		overscroll-behavior: contain;
	}
	.project-detail-page:has(:global(.collection-options)) {
		.project-detail-heading > button.project-detail-back {
			color: var(--ink-2);
		}
		.project-detail-scroll {
			padding-top: 16px;
		}
		:global(.detail-action) {
			font-size: 15px;
			font-weight: 700;
		}
	}
	.project-detail-fields {
		display: grid;
		gap: 16px;
		border: 0;
		padding: 0;
		margin: 0;
		min-width: 0;
	}
</style>
