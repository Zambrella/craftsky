import { logServerFailure } from '#lib/server/diagnostics.ts';
import { redirect } from '@sveltejs/kit';
import type { RequestHandler } from './$types';
import {
	device,
	prefix,
	options,
	encode,
	sameState,
	readIntent,
	handoffResult,
	credentials,
	selected,
	consentPurpose,
	blueskyReturnOutcome,
	capability,
	type Pending
} from '#lib/server/auth/session.ts';
import {
	upstream,
	exactQuery,
	UpstreamError
} from '#lib/server/auth/upstream.ts';
export const GET: RequestHandler = async ({ url, cookies, request }) => {
	const intent = readIntent(cookies.get(prefix(url) + 'intent'));
	if (
		(request.headers.get('sec-fetch-site') === 'cross-site' &&
			request.headers.get('sec-fetch-mode') !== 'navigate') ||
		!intent ||
		!exactQuery(url, ['state', 'code', 'error']) ||
		!sameState(intent.state, url.searchParams.get('state') || undefined)
	)
		redirect(303, '/sign-in?error=invalid_intent');
	const bluesky = intent.kind === 'blueskyCrossPost';
	if (bluesky && selected(cookies, url)?.id !== intent.source) {
		cookies.delete(prefix(url) + 'intent', { path: '/' });
		redirect(303, '/sign-in?error=source_unavailable');
	}
	if (url.searchParams.has('error')) {
		if (url.searchParams.has('code'))
			redirect(303, '/sign-in?error=invalid_handoff');
		cookies.delete(prefix(url) + 'intent', { path: '/' });
		if (bluesky)
			redirect(
				303,
				blueskyReturnOutcome(
					intent.returnTo,
					url.searchParams.get('error') === 'bluesky_consent_denied'
						? 'denied'
						: 'unavailable'
				)
			);
		redirect(303, '/sign-in?error=authorization_canceled');
	}
	const code = url.searchParams.get('code');
	if (!capability(code)) redirect(303, '/sign-in?error=invalid_handoff');
	try {
		const result = handoffResult(
			await upstream('/v1/auth/handoffs/exchange', device(cookies, url), {
				code
			})
		);
		if (
			!result ||
			result.purpose !== (consentPurpose(intent.kind) ? intent.kind : undefined)
		)
			throw new Error('Invalid handoff');
		if (
			consentPurpose(intent.kind) &&
			!credentials(cookies, url).some(
				(account) => account.id === intent.source && account.did === result.did
			)
		)
			throw new Error('Consent source unavailable');
		const pending: Pending = {
			...result,
			active: intent.active,
			returnTo: intent.returnTo,
			kind: intent.kind,
			...(intent.source ? { source: intent.source } : {})
		};
		cookies.set(prefix(url) + 'pending', encode(pending), options(url, 600));
		cookies.delete(prefix(url) + 'intent', { path: '/' });
	} catch (error) {
		logServerFailure(
			error,
			'auth.callback',
			'request',
			error instanceof UpstreamError
				? { status: error.status, code: error.code, requestId: error.requestId }
				: {}
		);
		if (bluesky) {
			cookies.delete(prefix(url) + 'intent', { path: '/' });
			redirect(303, blueskyReturnOutcome(intent.returnTo, 'unavailable'));
		}
		redirect(303, '/sign-in?error=handoff_unavailable');
	}
	// The pending cookie must survive its own response before activation is confirmed.
	redirect(303, '/auth/browser/confirm');
};
