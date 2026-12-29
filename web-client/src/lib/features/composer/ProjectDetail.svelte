<script lang="ts">
	import { onDestroy, tick, type Snippet } from 'svelte';
	import { pushState } from '$app/navigation';
	import { page } from '$app/state';
	import { clearFieldError } from '#lib/field-validation.ts';
	import ComposerDetailPage from './ComposerDetailPage.svelte';
	import Icon from '../shell/Icon.svelte';
	let {
		title,
		description,
		backLabel,
		icon,
		open,
		visible = true,
		disabled = false,
		onopen,
		onclose,
		beforeClose = () => true,
		children
	}: {
		title: string;
		description: string;
		backLabel?: string;
		icon: string;
		open: boolean;
		visible?: boolean;
		disabled?: boolean;
		onopen: () => void;
		onclose: () => void;
		beforeClose?: () => boolean | Promise<boolean>;
		children: Snippet;
	} = $props();
	const uid = $props.id();
	let trigger: HTMLButtonElement;
	let closing = false;
	let disposed = false;
	async function openPage() {
		clearFieldError(trigger);
		await pushState('', { ...page.state, projectDetail: uid });
	}
	async function close() {
		if (closing || disposed) return;
		closing = true;
		if (!(await beforeClose()) || disposed) {
			closing = false;
			return;
		}
		history.back();
	}
	$effect(() => {
		if (page.state.projectDetail === uid) {
			if (visible && !open) onopen();
		} else if (open) void finishBack();
	});
	async function finishBack() {
		const accepted = closing || (await beforeClose());
		if (disposed) return;
		if (!accepted) {
			await pushState('', { ...page.state, projectDetail: uid });
			return;
		}
		onclose();
		closing = false;
		await tick();
		requestAnimationFrame(() => {
			if (!disposed && !open && visible)
				trigger?.focus({ preventScroll: true });
		});
	}

	onDestroy(() => {
		disposed = true;
	});
</script>

<button
	bind:this={trigger}
	type="button"
	class="project-detail-action"
	aria-label={title}
	aria-describedby={uid + '-description'}
	aria-controls={uid + '-page'}
	aria-expanded={open}
	hidden={!visible}
	{disabled}
	onclick={openPage}
>
	<Icon name={icon} /><span>
		<strong>{title}</strong><small id={uid + '-description'}>
			{description}
		</small>
	</span><Icon name="chevron" />
</button>

{#if open}
	<ComposerDetailPage id={uid} {title} {backLabel} onback={close} {disabled}>
		{@render children()}
	</ComposerDetailPage>
{/if}

<style>
	.project-detail-action {
		display: flex;
		align-items: center;
		gap: 16px;
		width: 100%;
		padding: 12px 8px;
		min-height: 72px;
		background: transparent;
		border: 0;
		border-radius: 0;
		box-shadow: none;
		color: var(--ink);
		text-align: left;
		font: inherit;
		cursor: pointer;
	}
	.project-detail-action[hidden] {
		display: none;
	}
	.project-detail-action > span {
		flex: 1;
		min-width: 0;
		display: grid;
		gap: 4px;
	}
	.project-detail-action strong {
		font-size: 16px;
		font-weight: 500;
	}
	.project-detail-action small {
		color: var(--ink-3);
		font-size: 14px;
		font-weight: 400;
		overflow-wrap: anywhere;
		line-height: 1.5;
	}
	.project-detail-action:hover {
		background: color-mix(in srgb, var(--primary) 8%, transparent);
	}
	.project-detail-action:disabled {
		opacity: 0.5;
		cursor: default;
	}
</style>
