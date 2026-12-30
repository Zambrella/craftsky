<script lang="ts">
	import type { Challenge, ChallengeRun } from '../../api/client';
	import { challengeMask } from './challenge-page';
	import Icon from '../shell/Icon.svelte';
	import { confirmExternalLink } from './prompt';
	import { label } from '../../public';
	let {
		event,
		onEnter
	}: { event: Challenge; onEnter: (trigger: HTMLElement) => void } = $props();
	const dates = new Intl.DateTimeFormat('en-GB', {
		day: 'numeric',
		month: 'short',
		year: 'numeric'
	});
	const times = new Intl.DateTimeFormat('en-GB', {
		hour: '2-digit',
		minute: '2-digit'
	});
	function localDate(value: string) {
		const date = new Date(value);
		return dates.format(date) + ' ' + times.format(date);
	}
	let dialog: HTMLDialogElement;
	export function open() {
		copyAttempt++;
		copyStatus = 'idle';
		dialog.showModal();
	}
	let trigger: HTMLButtonElement;
	let failed = $state(false);
	let copyAttempt = 0;
	let copyStatus = $state<'idle' | 'copied' | 'failed'>('idle');
	const url = $derived(
		'https://app.craftsky.social/feed?challenge=' + event.slug
	);
	async function copyLink() {
		const attempt = ++copyAttempt;
		copyStatus = 'idle';
		try {
			await navigator.clipboard.writeText(url);
			if (attempt === copyAttempt) copyStatus = 'copied';
		} catch {
			if (attempt === copyAttempt) copyStatus = 'failed';
		}
	}
</script>

{#snippet formatted(runs: ChallengeRun[])}
	<div class="prose">
		{#each runs as run}
			<span class:strong={run.strong} class:emphasis={run.emphasis}>
				{#if run.href?.startsWith('https://')}<a
						href={run.href}
						onclick={confirmExternalLink}
						rel="noopener noreferrer"
						target="_blank"
					>
						{run.text}
					</a>{:else}{run.text}{/if}
			</span>
		{/each}
	</div>
{/snippet}
<button
	bind:this={trigger}
	class="icon-button"
	aria-label="Challenge info"
	onclick={open}
>
	<Icon name="info" />
</button>
<a
	class="icon-button"
	aria-label="Search challenge projects"
	href={'/search/advanced?challenge-tag=' + encodeURIComponent(event.hashtag)}
>
	<Icon name="search" />
</a>
<dialog bind:this={dialog} aria-labelledby="challenge-title">
	<section>
		<header>
			<h2 id="challenge-title">{event.name}</h2>
			<button
				class="icon-button"
				aria-label="Share"
				title="Copy challenge link"
				onclick={copyLink}
			>
				<Icon name="share" />
			</button>
			<button
				class="icon-button"
				aria-label="Close"
				onclick={() => dialog.close()}
			>
				<Icon name="close" />
			</button>
		</header>
		<div role="status" class="copy-status">
			{#if copyStatus === 'copied'}
				Link copied to clipboard.
			{:else if copyStatus === 'failed'}
				Couldn’t copy the link. Copy it manually below.
				<input
					aria-label="Challenge link"
					readonly
					value={url}
					onclick={(e) => e.currentTarget.select()}
				/>
			{/if}
		</div>
		{#if event.coverImageUrl && !failed}<img
				src={event.coverImageUrl}
				alt=""
				referrerpolicy="no-referrer"
				onerror={() => (failed = true)}
			/>{/if}
		<div class="identity">
			<div class="badge" aria-hidden="true">
				{#if event.iconSvg}<span
						style:mask={challengeMask(event.iconSvg) +
							' center / contain no-repeat'}
					></span>{:else}<Icon name="trophy" />{/if}
			</div>
			<div>Official CraftSky challenge<strong>#{event.hashtag}</strong></div>
		</div>
		{#if event.description}{@render formatted(event.description)}{/if}
		<div class="facts">
			<p>
				<Icon name="collections" size={20} />{event.crafts.length
					? event.crafts.map((c) => label(c)).join(', ')
					: 'All crafts'}
			</p>
			<p>
				<Icon name="calendar" size={20} />Starts {localDate(event.startsAt)}
			</p>
			<p>
				<Icon name="clock" size={20} />{event.status === 'ended'
					? 'Ended'
					: 'Ends'}
				{localDate(event.endsAt)}
			</p>
			{#if event.maxEntriesPerPerson}<p>
					<svg
						aria-hidden="true"
						width="20"
						height="20"
						viewBox="0 0 24 24"
						fill="none"
						stroke="currentColor"
						stroke-width="1.5"
						stroke-linejoin="round"
					>
						<path d="M2 5h20v4a3 3 0 0 0 0 6v4H2v-4a3 3 0 0 0 0-6zM9 5v14" />
					</svg>Maximum entries per person · {event.maxEntriesPerPerson}
				</p>{/if}
		</div>
		<h3>How to take part</h3>
		<p>
			Create a project or edit its current post to include #{event.hashtag}.
			Hosts check rules and entry limits.
		</p>
		{#if event.rules}<h3>Rules</h3>
			{@render formatted(event.rules)}{/if}
		{#if event.prizes}<h3>Prizes</h3>
			{@render formatted(event.prizes)}{/if}
		{#if event.terms}<details>
				<summary>
					Terms<Icon name="down" size={20} />
				</summary>{@render formatted(event.terms)}
			</details>{/if}
	</section>

	{#if event.status === 'active'}<button
			class="button primary"
			onclick={() => {
				dialog.close();
				onEnter(trigger);
			}}
		>
			Enter challenge
		</button>{/if}
</dialog>

<style>
	dialog {
		width: min(560px, calc(100vw - 48px));
		max-height: calc(100dvh - 48px);
		padding: 24px;
		border-radius: 14px;
		box-shadow: 10px 10px var(--shadow);
		overflow: hidden;
		color: var(--ink);
		background: var(--surface);
	}
	dialog[open] {
		display: flex;
		flex-direction: column;
	}
	dialog::backdrop {
		background: rgb(0 0 0 / 32%);
	}
	section {
		overflow: auto;
		overscroll-behavior: contain;
		overflow-wrap: anywhere;
		font-size: 0.875rem;
		line-height: 1.5;
	}
	header {
		display: flex;
		align-items: center;
		margin-bottom: 16px;
	}
	h2 {
		flex: 1;
		min-width: 0;
		margin: 0;
		font-size: 1.25rem;
		line-height: 1.25;
		font-weight: 600;
	}
	header .icon-button:focus-visible,
	summary:focus-visible {
		outline-offset: -3px;
	}
	dialog > .primary {
		flex: none;
		width: 100%;
		margin: 12px 0 0;
		font-weight: 700;
	}
	.copy-status:not(:empty) {
		margin-bottom: 16px;
		padding: 10px 14px;
		border-radius: 12px;
		background: var(--primary-soft);
		font-weight: 600;
	}
	.copy-status input {
		width: 100%;
		margin-top: 8px;
	}
	.identity {
		display: flex;
		gap: 12px;
		align-items: center;
		font-size: 0.8125rem;
		font-weight: 600;
		margin-bottom: 16px;
	}
	.identity strong {
		display: block;
		color: var(--primary);
		font-size: 1rem;
	}
	.badge {
		display: grid;
		place-items: center;
		flex: none;
		width: 48px;
		height: 48px;
		border-radius: 50%;
		border: 1.5px solid var(--ink);
		background: var(--butter);
	}
	.badge span {
		width: 26px;
		height: 26px;
		background: currentColor;
	}
	.facts {
		padding: 14px;
		background: var(--paper);
		border: 1px solid color-mix(in srgb, var(--ink) 16%, transparent);
		border-radius: 14px;
		display: grid;
		gap: 10px;
		margin-top: 20px;
	}
	.facts p {
		display: flex;
		gap: 10px;
		align-items: start;
	}
	.facts :global(svg) {
		flex: none;
		color: var(--primary);
	}
	h3,
	summary {
		font-size: 1rem;
		font-weight: 600;
		margin: 20px 0 6px;
		line-height: 1.5;
	}
	summary {
		justify-content: space-between;
		min-height: 48px;
	}
	details[open] summary :global(svg) {
		transform: rotate(180deg);
	}
	p {
		margin: 0;
		font-size: inherit;
		line-height: inherit;
		color: inherit;
	}
	img {
		width: 100%;
		max-height: 148px;
		object-fit: cover;
		border-radius: 12px;
		margin-bottom: 14px;
	}
	.prose {
		white-space: pre-line;
	}
	.strong {
		font-weight: 700;
	}
	.emphasis {
		font-style: italic;
	}
</style>
