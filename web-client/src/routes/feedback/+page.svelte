<script lang="ts">
	const topics = [
		['childSafety', 'Report a child safety concern'],
		['safetyConcern', 'Report another safety concern'],
		['bug', 'Report a bug'],
		['feedback', 'Share feedback or suggest a feature']
	];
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

<svelte:head><title>Feedback &amp; safety — CraftSky</title></svelte:head>
<article class="safety-guide">
	<h1>Feedback &amp; safety</h1>
	{#if status === 'received'}
		<p role="status">Thank you. CraftSky has received your message.</p>
		<a href="/">Done</a>
	{:else}
		<form onsubmit={submit}>
			<fieldset disabled={busy}>
				<legend
					>Choose a topic. Your message goes privately to CraftSky’s moderation
					team without your account details.</legend
				>
				{#each topics as [value, label]}
					<label
						><input
							type="radio"
							name="topic"
							{value}
							bind:group={reasonType}
							required
						/>{label}</label
					>
				{/each}
				{#if reasonType === 'childSafety' || reasonType === 'safetyConcern'}
					<p>
						If someone is in immediate danger, contact local emergency services.
						Describe where the concern occurred. Never download, copy or share
						suspected abuse material.
					</p>
				{/if}
				<label for="message">Your message</label>
				<textarea
					id="message"
					bind:value={details}
					rows="6"
					maxlength="1000"
					spellcheck="true"
					required></textarea>
				{#if status === 'failed'}<p role="alert">
						Couldn’t send your message. Please try again.
					</p>{/if}
				<button
					class="button"
					type="submit"
					disabled={busy || !reasonType || !details.trim()}
					>{busy ? 'Sending…' : 'Submit'}</button
				>
			</fieldset>
		</form>
	{/if}
</article>

<style>
	fieldset {
		border: 0;
		padding: 0;
		min-width: 0;
	}
	label {
		display: flex;
		gap: 0.65rem;
		align-items: center;
		min-height: 44px;
		cursor: pointer;
	}
	input[type='radio'] {
		width: 1.15rem;
		height: 1.15rem;
		flex: none;
	}
	textarea {
		width: 100%;
		font: inherit;
		padding: 0.75rem;
		border: 1px solid currentColor;
		border-radius: 0.75rem;
		margin-bottom: 1rem;
		resize: vertical;
	}
</style>
