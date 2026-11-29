import { APIError, type CraftskyAPI } from '#lib/api/client.ts';
import { subscriptionNeedsRefresh } from './subscription-checkout';

export async function readBillingState(
	billing: Pick<CraftskyAPI['billing'], 'get' | 'ensure'>,
	requireCurrent: () => void
) {
	requireCurrent();
	try {
		const state = await billing.get();
		requireCurrent();
		return state;
	} catch (error) {
		requireCurrent();
		if (!(error instanceof APIError) || error.status !== 404) throw error;
		const state = await billing.ensure();
		requireCurrent();
		return state;
	}
}

/** Poll the billing snapshot, then let the caller fetch confirmed access once. */
export async function reconcileBillingState(
	billing: Pick<CraftskyAPI['billing'], 'get' | 'reconcile'>,
	requireCurrent: () => void
) {
	requireCurrent();
	await billing.reconcile();
	requireCurrent();
	let state = await billing.get();
	requireCurrent();
	for (
		let attempt = 0;
		attempt < 15 && subscriptionNeedsRefresh(state);
		attempt++
	) {
		await new Promise((resolve) => setTimeout(resolve, 500));
		requireCurrent();
		state = await billing.get();
		requireCurrent();
	}
	return state;
}
