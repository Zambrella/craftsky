<script lang="ts">
	import './craftsky-dialog.css';
	import { onMount } from 'svelte';
	import type { PromptOptions } from './prompt';
	let {
		title,
		detail,
		confirmLabel,
		danger = false,
		cancelLabel = 'Cancel',
		href,
		target,
		onResult
	}: PromptOptions & { onResult: (accepted: boolean) => void } = $props();
	let dialog: HTMLDialogElement;
	const id = $props.id();
	onMount(() => {
		const previous = document.activeElement;
		dialog.showModal();
		return () => {
			dialog.close();
			if (previous instanceof HTMLElement && previous.isConnected)
				previous.focus({ preventScroll: true });
		};
	});
</script>

<dialog
	class="craftsky-dialog"
	bind:this={dialog}
	aria-labelledby={id + '-title'}
	aria-describedby={id + '-detail'}
	oncancel={(event) => {
		event.preventDefault();
		onResult(false);
	}}
	onclick={(event) => {
		if (event.target === dialog) {
			const bounds = dialog.getBoundingClientRect();
			if (
				event.clientX < bounds.left ||
				event.clientX > bounds.right ||
				event.clientY < bounds.top ||
				event.clientY > bounds.bottom
			)
				onResult(false);
		}
	}}
>
	<h2 id={id + '-title'}>{title}</h2>
	<p id={id + '-detail'}>{detail}</p>
	{#if href}<p class="destination">{href}</p>{/if}
	<div class="actions">
		<button class="cancel" onclick={() => onResult(false)}>
			{cancelLabel}
		</button>
		{#if href}<a
				class="button primary-button"
				data-external-confirmed
				{href}
				{target}
				rel="noopener noreferrer"
				onclick={() => onResult(true)}
			>
				{confirmLabel}
			</a>
		{:else}<button
				class:danger
				class:primary-button={!danger}
				onclick={() => onResult(true)}
			>
				{confirmLabel}
			</button>{/if}
	</div>
</dialog>
