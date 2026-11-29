import { getContext } from 'svelte';
import type { SubscriptionAccess } from '#lib/api/types.ts';
import { usePrompt } from '../social/prompt';
import { comingSoon, subscriptionsEnabled } from './release-config';
import {
	subscriptionAccessContext,
	type SubscriptionAccessState
} from './subscription-access.svelte';

/** Discoverable paid actions share guarded, focus-restoring paywall entry. */
export function useSubscriptionFeature() {
	const access =
		getContext<() => SubscriptionAccess | undefined>('craftsky-access');
	const ask = usePrompt();
	const shared = getContext<SubscriptionAccessState | undefined>(
		subscriptionAccessContext
	);
	const present = getContext<(tier: 'plus' | 'business') => void>(
		'craftsky-feature-paywall'
	);
	const refresh = getContext<() => Promise<void>>('craftsky-refresh-access');
	const current = () => (shared ? shared.confirmed : access?.());
	function allowed(tier: 'plus' | 'business' = 'plus', fallback = false) {
		if (!subscriptionsEnabled()) return false;
		const confirmed = current();
		if (!confirmed) return !shared && fallback;
		return (
			confirmed.givesAccess &&
			(confirmed.effectiveTier === 'business' ||
				(tier === 'plus' && confirmed.effectiveTier === 'plus'))
		);
	}
	return {
		get access() {
			return current();
		},
		allowed,
		refresh,
		async readAccess(request: () => Promise<SubscriptionAccess>) {
			const publish = shared?.beginRead();
			const value = await request();
			publish?.(value);
			return value;
		},
		async require(feature: string, tier: 'plus' | 'business' = 'plus') {
			if (allowed(tier)) return true;
			if (!subscriptionsEnabled()) {
				comingSoon(feature);
				return false;
			}
			if (!current()) {
				await ask({
					title: 'Subscription access unavailable',
					detail: `Subscription access is unavailable. Try again before using ${feature}.`,
					confirmLabel: 'OK'
				});
				void refresh?.();
				return false;
			}
			present(tier);
			return false;
		}
	};
}
