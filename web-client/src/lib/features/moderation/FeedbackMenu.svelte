<script lang="ts">
	import Icon from '../shell/Icon.svelte';
	import { contextMenu } from '../social/context-menu';
	let { standalone = false }: { standalone?: boolean } = $props();
	const topics = [
		{
			value: 'childSafety',
			label: 'Report a child safety concern',
			icon: 'shield'
		},
		{
			value: 'safetyConcern',
			label: 'Report another safety concern',
			icon: 'report'
		}
	];
	const id = $props.id();
	let dialog: HTMLDialogElement;
	function report(value: string) {
		reasonType = value;
		details = '';
		status = 'idle';
		dialog.showModal();
	}
	let reasonType = $state(''),
		details = $state('');
	let status = $state<'idle' | 'sending' | 'received' | 'failed'>('idle');
	let busy = $derived(status === 'sending');
	async function submit(event: SubmitEvent) {
		event.preventDefault();
		if (busy || !reasonType || !details.trim()) return;
		status = 'sending';
		try {
			const response = await fetch('/api/public/feedback/reports', {
				method: 'POST',
				credentials: 'omit',
				redirect: 'error',
				headers: { 'Content-Type': 'application/json' },
				body: JSON.stringify({ reasonType, details: details.trim() })
			});
			const result = response.status === 201 ? await response.json() : null;
			status =
				result?.status === 'accepted' && typeof result.reportId === 'string'
					? 'received'
					: 'failed';
		} catch {
			status = 'failed';
		}
	}
</script>

{#snippet actions()}
	{#each topics as topic}
		<button type="button" onclick={() => report(topic.value)}
			><Icon name={topic.icon} /><span>{topic.label}</span></button
		>
	{/each}
	<a
		href="https://userinput.app/s/did:plc:lmmx63zcns6gewgxqfdt4kof/3mpr5izppvt2k?lang=en"
		target="_blank"
		rel="noreferrer"
		><Icon name="messages" /><span>Report a bug or share feedback</span></a
	>
{/snippet}
{#if standalone}
	<div class="standalone">{@render actions()}</div>
{:else}
	<details use:contextMenu>
		<summary class="sidebar-feedback"
			><Icon name="messages" size={20} />Feedback</summary
		>
		<div class="menu-items">{@render actions()}</div>
	</details>
{/if}
<dialog
	bind:this={dialog}
	aria-labelledby={id}
	onkeydown={(event) => event.stopPropagation()}
>
	<h2 {id}>{topics.find((t) => t.value === reasonType)?.label}</h2>
	{#if status === 'received'}
		<p role="status">Thank you. CraftSky has received your message.</p>
		<button type="button" onclick={() => dialog.close()}>Done</button>
	{:else}
		<form onsubmit={submit}>
			<fieldset disabled={busy}>
				<p>
					Your message goes privately to CraftSky’s moderation team without your
					account details.
				</p>
				<p>
					If someone is in immediate danger, contact local emergency services.
					Describe where the concern occurred. Never download, copy or share
					suspected abuse material.
				</p>
				<label for={id + '-message'}>Your message</label>
				<textarea
					id={id + '-message'}
					bind:value={details}
					rows="5"
					maxlength="1000"
					spellcheck="true"
					required></textarea>
				{#if status === 'failed'}<p role="alert">
						Couldn’t send your message. Please try again.
					</p>{/if}
				<div class="actions">
					<button type="button" onclick={() => dialog.close()}>Cancel</button>
					<button
						class="button"
						type="submit"
						disabled={busy || !details.trim()}
						>{busy ? 'Sending…' : 'Submit'}</button
					>
				</div>
			</fieldset>
		</form>
	{/if}
</dialog>

<style>
	details {
		width: 100%;
	}
	summary {
		cursor: pointer;
		list-style: none;
	}
	summary::-webkit-details-marker {
		display: none;
	}
	.standalone {
		display: grid;
		gap: 12px;
	}
	.standalone :is(button, a) {
		display: flex;
		align-items: center;
		gap: 12px;
		text-align: left;
	}
	dialog {
		width: min(500px, 92vw);
		max-height: 90dvh;
		background: var(--surface);
		color: var(--ink);
		border: 1.5px solid var(--ink);
		border-radius: 20px;
		padding: 22px;
		text-align: left;
	}
	dialog::backdrop {
		background: rgb(0 0 0 / 54%);
	}
	h2 {
		margin: 0;
		font-size: 1.25rem;
	}
	.actions {
		display: flex;
		justify-content: flex-end;
		gap: 12px;
	}
	fieldset {
		border: 0;
		padding: 0;
		min-width: 0;
	}
	textarea {
		width: 100%;
		font: inherit;
		padding: 0.75rem;
		border: 1px solid currentColor;
		border-radius: 0.75rem;
		margin: 0.5rem 0 1rem;
		resize: vertical;
	}
</style>
