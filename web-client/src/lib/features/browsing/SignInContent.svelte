<script lang="ts">
	import { clearFieldError, fieldError } from '#lib/field-validation.ts';
	import HandleInput from '#lib/HandleInput.svelte';
	import { page } from '$app/state';
	import { signInDestination } from './challenge-entry';
	import { onMount, tick } from 'svelte';
	type AuthAction = 'login' | 'register';
	let {
		onExplore,
		entrySlug,
		embedded = false,
		returnTo = '/feed'
	}: {
		entrySlug?: string;
		onExplore?: () => void;
		embedded?: boolean;
		returnTo?: string;
	} = $props();
	let handle = $state(''),
		busy = $state(false),
		resume = $state(false),
		ready = $state(false);
	let failure = $state<{ action: AuthAction; message: string }>();
	let errorNotice = $state<HTMLParagraphElement>();
	let signInForm: HTMLFormElement;
	onMount(() => {
		ready = true;
	});
	async function start(kind: AuthAction) {
		if (busy) return;
		busy = true;
		resume = false;
		let navigating = false;
		failure = undefined;
		const input = signInForm.querySelector('input');
		if (input) clearFieldError(input);
		try {
			let destination = returnTo;
			try {
				destination = signInDestination(sessionStorage, returnTo, entrySlug);
			} catch {
				/* Keep ordinary sign-in available. */
			}
			const response = await fetch('/api/auth/start', {
				method: 'POST',
				headers: { 'content-type': 'application/json' },
				body: JSON.stringify({ kind, handle, returnTo: destination })
			});
			const result = await response.json();
			if (!response.ok) {
				if (result.error === 'confirmation_pending') {
					resume = true;
					return;
				}
				if (
					kind === 'login' &&
					(response.status === 400 || response.status === 422) &&
					fieldError(
						'Your Atmosphere Handle',
						result.message || 'Enter a valid handle.',
						signInForm
					)
				)
					return;
				failure = {
					action: kind,
					message: result.message || 'Sign-in is unavailable. Please try again.'
				};
				return;
			}
			window.location.assign(result.authUrl);
			// Navigation is asynchronous. A second start would replace the intent cookie.
			navigating = true;
		} catch {
			failure = {
				action: kind,
				message: 'Could not connect. Please try again.'
			};
		} finally {
			if (!navigating) busy = false;
			if (failure) {
				await tick();
				errorNotice?.scrollIntoView({ block: 'nearest' });
			}
		}
	}
</script>

<svelte:window
	onpageshow={(event) => {
		if (event.persisted) busy = false;
	}}
/>

{#snippet authError(action: AuthAction)}
	{#if failure?.action === action}
		<p bind:this={errorNotice} role="alert" class="notice auth-error">
			{failure.message}
		</p>
	{/if}
{/snippet}

<div class="welcome-scaffold" class:embedded>
	<section class="auth-card">
		<h1>Join CraftSky</h1>
		<p class="welcome-subtitle">
			Share what you make. Find people who make what you love.
		</p>
		{#if resume || page.url.searchParams.get('error')}<p
				role="status"
				class="notice"
			>
				{resume || page.url.searchParams.get('error') === 'confirmation_pending'
					? 'Your sign-in is saved. Retry confirmation to finish.'
					: 'Sign-in could not be completed. You can try again.'}
			</p>{/if}
		{#if resume || page.url.searchParams.get('error') === 'confirmation_pending'}<p>
				<a class="button" href="/auth/browser/confirm" data-sveltekit-reload>
					Retry confirmation
				</a>
			</p>{/if}
		<button
			class="button register"
			onclick={() => start('register')}
			disabled={busy || !ready}
		>
			{busy ? 'Redirecting…' : 'Register'}
		</button>
		{@render authError('register')}
		<p class="registration-handoff">
			You'll create your account with Bluesky, then return to CraftSky.
		</p>
		<div class="welcome-divider"><span>Or</span></div>
		<form
			bind:this={signInForm}
			onsubmit={(e) => {
				e.preventDefault();
				start('login');
			}}
		>
			<HandleInput bind:value={handle} disabled={!ready || busy} /><button
				class="button secondary-sign-in"
				disabled={busy || !ready}
			>
				{busy ? 'Redirecting…' : 'Sign in'}
			</button>
			{@render authError('login')}
		</form>
		<details class="atmosphere-explainer">
			<summary>What is an Atmosphere account?</summary>
			<p>
				CraftSky is built on the AT Protocol, so your account, posts and social
				graph are portable. You can use an existing Bluesky or compatible
				Atmosphere account, or register a new one.
			</p>
		</details>
		{#if onExplore}<button
				class="explore-button"
				type="button"
				onclick={onExplore}
			>
				Explore CraftSky
			</button>{/if}
		<p class="welcome-legal">
			By continuing, you agree to our <a
				href="https://craftsky.social/terms"
				target="_blank"
				rel="noreferrer"
			>
				Terms
			</a>
			and
			<a
				href="https://craftsky.social/privacy"
				target="_blank"
				rel="noreferrer"
			>
				Privacy Policy
			</a>.
		</p>
	</section>
</div>

<style>
	.welcome-scaffold {
		min-height: 100svh;
		display: grid;
		place-items: center;
		padding: 32px 16px;
		position: relative;
		overflow: hidden;
	}
	.welcome-scaffold.embedded {
		min-height: 0;
		padding: 24px;
	}
	.explore-button {
		margin-top: 12px;
		border: 0;
		background: transparent;
		box-shadow: none;
		color: var(--primary);
	}
	.explore-button:hover {
		background: transparent;
		text-decoration: underline;
	}
	.auth-card {
		position: relative;
		width: 100%;
		max-width: 560px;
		padding: 32px;
		border: 1.5px solid var(--ink);
		border-radius: 14px;
		background: var(--paper-2);
		box-shadow: 6px 6px 0 var(--shadow);
		display: flex;
		flex-direction: column;
	}
	h1 {
		font-family: 'DM Serif Display', Georgia, serif;
		font-size: 42px;
		font-weight: 400;
		line-height: 1.05;
		letter-spacing: -0.02em;
		text-align: center;
	}
	.welcome-subtitle {
		font-size: 16px;
		line-height: 1.5;
		text-align: center;
		color: var(--ink-2);
		margin-top: 8px;
	}
	.register {
		width: 100%;
		margin-top: 24px;
	}
	.registration-handoff {
		font-size: 13px;
		line-height: 1.45;
		color: var(--ink-2);
		text-align: center;
		margin-top: 8px;
	}
	.welcome-divider {
		display: flex;
		align-items: center;
		gap: 16px;
		margin: 24px 0;
		font-size: 13px;
		color: var(--ink-2);
		font-weight: 600;
		letter-spacing: 0.14em;
	}
	.welcome-divider::before,
	.welcome-divider::after {
		content: '';
		height: 1px;
		flex: 1;
		background: var(--hairline);
	}
	form {
		display: flex;
		flex-direction: column;
		gap: 16px;
	}
	.secondary-sign-in {
		background: var(--surface);
		color: var(--ink);
		width: 100%;
	}
	.secondary-sign-in:hover {
		background: var(--paper);
		color: var(--ink);
	}
	.auth-error {
		margin: 0;
	}
	.register + .auth-error {
		margin-top: 8px;
	}
	.atmosphere-explainer {
		margin-top: 24px;
		font-size: 14px;
	}
	.atmosphere-explainer summary {
		justify-content: space-between;
		font-size: 14px;
	}
	.atmosphere-explainer summary::after {
		content: '⌄';
	}
	.atmosphere-explainer[open] summary::after {
		transform: rotate(180deg);
	}
	.atmosphere-explainer p {
		background: var(--surface);
		padding: 16px;
		font-size: 14px;
		line-height: 1.5;
	}
	.welcome-legal {
		margin-top: 24px;
		text-align: center;
		font-size: 13px;
		line-height: 1.5;
		color: var(--ink-2);
	}
	@media (max-width: 420px) {
		.welcome-scaffold.embedded {
			padding: 12px;
		}
		.auth-card {
			padding: 32px 16px;
		}
	}
</style>
