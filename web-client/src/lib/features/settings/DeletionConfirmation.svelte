<script lang="ts">
	import './settings.css';
	import { onMount, onDestroy } from 'svelte';
	import { Work } from './work.svelte.ts';
	import Feedback from './Feedback.svelte';
	import type { Session } from './model.ts';
	import { APIError } from '#lib/api/client.ts';
	import { deletionRequest } from './deletion-request';
	import { drafts } from '../drafts/store.ts';
	import { forgetPush } from '../push/client.ts';
	import { clearAccountChat } from './account-cleanup.ts';

	let { session, jobId }: { session: Session; jobId: string } = $props();
	const work = new Work('settings.Account.action');
	work.loading = false;
	let confirmation = $state('');
	let deletionDialog: HTMLDialogElement;
	onMount(() => deletionDialog.showModal());
	onDestroy(() => work.dispose());
	function cancelDeletion() {
		finish('cancel');
	}
	function confirmDeletion(event: SubmitEvent) {
		event.preventDefault();
		if (confirmation === session.did) finish('confirm');
	}
	function finish(action: 'confirm' | 'cancel') {
		const confirm = action === 'confirm';
		void work.run(
			async () => {
				try {
					await deletionRequest(
						session,
						action,
						confirm ? { jobId, confirmationDid: confirmation } : { jobId }
					);
				} catch (error) {
					if (
						error instanceof APIError &&
						error.code === 'invalid_confirmation'
					)
						return 'expired';
					throw error;
				}
				if (!confirm) return 'cancelled';
				// Acceptance is final. Local cleanup cannot turn it into a retryable deletion.
				await Promise.allSettled([
					drafts.clear(session.did),
					session.id ? forgetPush(session.id) : Promise.resolve(),
					Promise.resolve().then(() => {
						if (session.id)
							clearAccountChat(localStorage, session.id, session.did);
					})
				]);
				return 'accepted';
			},
			(result) => {
				if (result === 'accepted') window.location.assign('/sign-in');
				else
					window.location.replace(
						result === 'expired'
							? '/settings/account?deletion=expired'
							: '/settings/account'
					);
			},
			'',
			confirm
				? 'settings.Account.confirmDeletion'
				: 'settings.Account.cancelDeletion'
		);
	}
</script>

<main id="main" class="settings-workspace">
	<dialog
		class="settings-dialog deletion-confirmation"
		bind:this={deletionDialog}
		oncancel={(event) => {
			event.preventDefault();
			if (!work.busy) cancelDeletion();
		}}
	>
		<div class="stack">
			<Feedback {work} />
			<h2>Delete CraftSky account</h2>

			<p>
				Permanently remove your CraftSky records and private CraftSky data. This
				does not delete your identity or your account with your account
				provider. This action cannot be undone.
			</p>
			<p class="notice">
				Deleting your CraftSky account does not cancel subscriptions or provider
				billing. Manage subscriptions with your store before deleting your
				account.
			</p>
			<form class="stack" onsubmit={confirmDeletion}>
				<fieldset class="form-fields" disabled={work.busy || !!work.retry}>
					<p>
						Your account provider has verified your identity. To confirm
						permanent deletion, type your complete account identifier exactly:
					</p>
					<code>{session.did}</code><label>
						Account identifier<input
							name="confirmation"
							required
							autocomplete="off"
							spellcheck="false"
							bind:value={confirmation}
						/>
					</label>
					<div class="actions">
						<button
							type="submit"
							class="danger"
							disabled={work.busy || confirmation !== session.did}
						>
							Permanently delete CraftSky account
						</button><button
							type="button"
							disabled={work.busy}
							onclick={cancelDeletion}
						>
							Cancel deletion
						</button>
					</div>
				</fieldset>
			</form>
		</div>
	</dialog>
</main>

<style>
	.deletion-confirmation {
		margin-top: 16px;
	}
</style>
