import { test, expect, type BrowserContext, type Page } from '@playwright/test';
const base = 'http://127.0.0.1:19846',
	fixture = 'http://127.0.0.1:19847';
const alice = {
	id: '0c10030a-6208-43c2-8048-d3edcc609271',
	did: 'did:plc:alice',
	handle: 'alice.test',
	token: Buffer.alloc(32, 1).toString('base64url')
};
const bob = {
	id: 'c6dc7d6a-4bff-45f0-87ee-d42634646546',
	did: 'did:plc:bob',
	handle: 'bob.test',
	token: Buffer.alloc(32, 2).toString('base64url')
};
async function configure(value: unknown) {
	const response = await fetch(fixture + '/__test/control', {
		method: 'POST',
		headers: { 'Content-Type': 'application/json' },
		body: JSON.stringify(value)
	});
	expect(response.ok).toBe(true);
}
async function authState() {
	return (await (await fetch(fixture + '/__test/auth-state')).json()) as {
		events: {
			stage: string;
			name: string;
			meetsMinimumAge?: boolean;
			policyVersion?: string;
		}[];
		deletions: { jobId: string; name: string; accepted: boolean }[];
	};
}
async function seed(context: BrowserContext, both = false) {
	await context.addCookies(
		[alice, ...(both ? [bob] : [])].map((account) => ({
			name: 'craftsky_account_' + account.id,
			value: Buffer.from(JSON.stringify(account)).toString('base64url'),
			url: base,
			httpOnly: true,
			sameSite: 'Lax' as const
		}))
	);
	await context.addCookies([
		{
			name: 'craftsky_active',
			value: alice.id,
			url: base,
			httpOnly: true,
			sameSite: 'Lax'
		}
	]);
}
async function signIn(page: Page, handle = 'alice.test') {
	// Guest home already has the eventual /feed URL. Wait for the actual
	// provider confirmation instead of using that URL as an auth barrier.
	const confirmation = page.waitForResponse(
		(response) => new URL(response.url()).pathname === '/auth/browser/confirm'
	);
	await page.goto('/sign-in?add=1');
	await page.getByLabel('Your Atmosphere Handle').fill(handle);
	await page.getByRole('button', { name: 'Sign in', exact: true }).click();
	await confirmation;
}
async function accounts(page: Page) {
	return await page.evaluate(async () => {
		const response = await fetch('/api/session');
		return (await response.json()) as {
			accounts: { id: string; did: string; handle: string }[];
			active: string | null;
		};
	});
}
test.beforeEach(async ({ page }) => {
	await page.route('**/api/service-status', (route) =>
		route.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
	);
	await fetch(fixture + '/__test/reset');
});

for (const theme of ['light', 'dark'] as const) {
	test(`startup uses saved ${theme} theme before content and hands off to feed skeletons`, async ({
		page,
		context
	}) => {
		await seed(context);
		await page.emulateMedia({
			colorScheme: theme === 'dark' ? 'light' : 'dark',
			reducedMotion: 'reduce'
		});
		if (theme === 'dark')
			await page.setViewportSize({ width: 390, height: 844 });
		await page.addInitScript((theme) => {
			localStorage.setItem('craftsky.theme', theme);
			const observer = new MutationObserver(() => {
				if (document.body) {
					(window as any).themeAtBody = document.documentElement.dataset.theme;
					observer.disconnect();
				}
			});
			observer.observe(document.documentElement || document, {
				childList: true,
				subtree: true
			});
		}, theme);
		let releaseAccount!: () => void;
		const accountGate = new Promise<void>(
			(resolve) => (releaseAccount = resolve)
		);
		let releaseFeed!: () => void;
		const feedGate = new Promise<void>((resolve) => (releaseFeed = resolve));
		await page.route('**/api/appview/v1/account/eligibility', async (route) => {
			await accountGate;
			await route.continue();
		});
		await page.route('**/api/appview/v1/feed/timeline*', async (route) => {
			await feedGate;
			await route.continue();
		});
		await page.goto('/feed');
		const startup = page.getByRole('status', {
			name: 'Loading your CraftSky',
			exact: true
		});
		await expect(startup).toBeVisible();
		await expect(startup.locator('img')).toBeVisible();
		await expect(startup.locator('img')).toHaveCSS('animation-name', 'none');
		expect(await page.evaluate(() => (window as any).themeAtBody)).toBe(theme);
		await expect(page.locator('html')).toHaveAttribute('data-theme', theme);
		const position = await startup.locator('img').boundingBox();
		const viewport = page.viewportSize()!;
		const contentWidth = await page.evaluate(
			() => document.body.getBoundingClientRect().width
		);
		expect(
			Math.abs(position!.x + position!.width / 2 - contentWidth / 2)
		).toBeLessThan(2);
		expect(
			Math.abs(position!.y + position!.height / 2 - viewport.height / 2)
		).toBeLessThan(2);
		releaseAccount();
		await expect(startup).toHaveCount(0);
		await expect(
			page.getByRole('heading', { name: 'Home', exact: true })
		).toBeVisible();
		await expect(page.locator('.feed-content .skeletons')).toBeVisible();
		releaseFeed();
		await expect(page.locator('.feed-content .skeletons')).toHaveCount(0);
		await page.locator('a[href="/search"]:visible').first().click();
		await expect(startup).toHaveCount(0);
	});
}

test('browser sign-in crosses the fake provider and persists HttpOnly pending before confirmation', async ({
	page,
	context
}) => {
	await configure({ pauseConfirmation: true });
	const callbackPaths: string[] = [];
	page.on('request', (request) => {
		const url = new URL(request.url());
		if (url.pathname.includes('complete')) callbackPaths.push(url.pathname);
	});

	// WebKit omits Set-Cookie on redirect responses. Inspect what the browser
	// actually persisted while AppView is holding the confirmation response.
	const login = signIn(page);
	try {
		await expect
			.poll(async () => (await authState()).events.at(-1)?.stage)
			.toBe('confirm');
		const pending = await context.cookies();
		expect(
			pending.find((cookie) => cookie.name === 'craftsky_pending')
		).toMatchObject({
			httpOnly: true,
			sameSite: 'Lax'
		});
		expect(
			pending.some((cookie) => cookie.name.startsWith('craftsky_account_'))
		).toBe(false);
	} finally {
		await configure({ pauseConfirmation: false });
		await login;
	}
	await expect(page).toHaveURL(/\/feed$/);
	await expect(
		page.getByRole('heading', { name: 'Home', exact: true })
	).toBeVisible();
	expect(callbackPaths).toContain('/auth/browser/complete');
	expect(callbackPaths).not.toContain('/auth/complete');
	const cookies = await context.cookies(),
		credential = cookies.find((cookie) =>
			cookie.name.startsWith('craftsky_account_')
		)!;
	expect(credential.httpOnly).toBe(true);
	expect(credential.sameSite).toBe('Lax');
	expect(cookies.some((cookie) => cookie.name === 'craftsky_pending')).toBe(
		false
	);
	const privateValue = JSON.parse(
		Buffer.from(credential.value, 'base64url').toString()
	) as { token: string };
	expect(await page.content()).not.toContain(privateValue.token);
	expect(await page.evaluate(() => document.cookie)).not.toContain('craftsky_');
	expect((await authState()).events.map((event) => event.stage)).toEqual([
		'start',
		'provider',
		'exchange',
		'confirm'
	]);
});

test('a temporary confirmation outage retains pending state and retries without repeating provider authorization', async ({
	page,
	context
}) => {
	await configure({ confirmFailures: 1 });
	await signIn(page);
	await expect(page).toHaveURL(/\/feed\?.*error=confirmation_pending/);
	expect(
		(await context.cookies()).some(
			(cookie) => cookie.name === 'craftsky_pending'
		)
	).toBe(true);
	expect(
		(await context.cookies()).filter((cookie) =>
			cookie.name.startsWith('craftsky_account_')
		)
	).toHaveLength(0);
	await page.getByRole('link', { name: 'Retry confirmation' }).click();
	await expect(page).toHaveURL(/\/feed$/);
	const stages = (await authState()).events.map((event) => event.stage);
	expect(stages.filter((stage) => stage === 'confirm')).toHaveLength(2);
	expect(stages.filter((stage) => stage === 'exchange')).toHaveLength(1);
	expect(stages.filter((stage) => stage === 'provider')).toHaveLength(1);
});

test('reopening sign-in recovers an interrupted confirmation for the same handle', async ({
	page
}) => {
	await page.setViewportSize({ width: 390, height: 844 });
	await configure({ confirmFailures: 1 });
	await signIn(page);
	await expect(page).toHaveURL(/confirmation_pending/);
	await page.goto('/sign-in');
	await page.getByLabel('Your Atmosphere Handle').fill('alice.test');
	await page.getByRole('button', { name: 'Sign in', exact: true }).click();
	await page.getByRole('link', { name: 'Retry confirmation' }).click();
	await expect(page).toHaveURL(/\/feed$/);
	expect((await accounts(page)).accounts.map((account) => account.did)).toEqual(
		[alice.did]
	);
	expect(
		(await authState()).events.filter((event) => event.stage === 'provider')
	).toHaveLength(1);
});

test('two browser accounts switch independently and isolate API401 while preserving cookies on503', async ({
	page,
	context
}) => {
	await signIn(page);
	await expect(page).toHaveURL(/\/feed$/);
	await signIn(page, 'bob.test');
	await expect(page).toHaveURL(/\/feed$/);
	let state = await accounts(page);
	expect(state.accounts.map((account) => account.did).sort()).toEqual([
		alice.did,
		bob.did
	]);
	expect(
		state.accounts.find((account) => account.id === state.active)?.did
	).toBe(bob.did);
	await page.getByRole('button', { name: /^Switch accounts,/ }).click();
	await page
		.locator('.account-menu .person-row')
		.filter({ hasText: '@alice.test' })
		.click();
	await expect(
		page.getByRole('dialog', { name: 'Switch accounts?', exact: true })
	).toHaveCount(0);
	await expect(
		page.getByRole('button', {
			name: 'Switch accounts, @alice.test',
			exact: true
		})
	).toBeVisible();
	state = await accounts(page);
	const bobId = state.accounts.find((account) => account.did === bob.did)!.id,
		aliceId = state.accounts.find((account) => account.did === alice.did)!.id;
	await configure({
		owners: { bob: { apiStatus: 503, apiPath: '/v1/profiles/me' } }
	});
	let status = await page.evaluate(
		async (id) =>
			(
				await fetch('/api/appview/v1/profiles/me', {
					headers: { 'X-Craftsky-Account-Id': id }
				})
			).status,
		bobId
	);
	expect(status).toBe(503);
	expect((await accounts(page)).accounts).toHaveLength(2);
	await configure({
		owners: { bob: { apiStatus: 401, apiPath: '/v1/profiles/me' } }
	});
	status = await page.evaluate(
		async (id) =>
			(
				await fetch('/api/appview/v1/profiles/me', {
					headers: { 'X-Craftsky-Account-Id': id }
				})
			).status,
		bobId
	);
	expect(status).toBe(401);
	state = await accounts(page);
	expect(state.accounts.map((account) => account.did)).toEqual([alice.did]);
	expect(state.active).toBe(aliceId);
	expect(
		(await context.cookies()).some((cookie) =>
			cookie.name.startsWith('craftsky_account_' + aliceId + '_')
		)
	).toBe(true);
});

for (const status of [503, 401]) {
	test(`startup ${status} preserves an accessible switch to another retained account`, async ({
		page,
		context
	}) => {
		await page.setViewportSize({ width: 402, height: 874 });
		await seed(context, true);
		await configure({
			owners: {
				alice: { apiStatus: status, apiPath: '/v1/account/eligibility' }
			}
		});
		await page.goto('/feed');
		await expect(
			page.getByRole('heading', {
				name:
					status === 401 ? 'Your session has expired' : 'Account unavailable',
				exact: true
			})
		).toBeVisible();
		await expect(
			page.getByRole('status', { name: 'Loading your CraftSky', exact: true })
		).toHaveCount(0);
		await page
			.getByRole('button', { name: 'Switch account', exact: true })
			.click();
		const chooser = page.getByRole('dialog', { name: 'Accounts', exact: true });
		await expect(chooser).toBeVisible();
		await chooser.getByRole('button', { name: /@bob\.test/ }).click();
		await expect(
			page.getByRole('dialog', { name: 'Switch accounts?', exact: true })
		).toHaveCount(0);
		await expect(
			page.getByRole('heading', { name: 'Home', exact: true })
		).toBeVisible();
		const state = await accounts(page);
		expect(
			state.accounts.find((account) => account.id === state.active)?.did
		).toBe(bob.did);
		expect(state.accounts.some((account) => account.did === alice.did)).toBe(
			status === 503
		);
	});
}

for (const optedIn of [false, true]) {
	test(`onboarding saves error reporting opt-in ${optedIn} independently of the age and policy declaration`, async ({
		page,
		context
	}) => {
		await seed(context);
		await configure({ owners: { alice: { completed: false } } });
		await page.goto('/feed');
		await expect(
			page.getByRole('heading', { name: 'Make it yours', exact: true })
		).toBeVisible();
		await page.getByRole('button', { name: 'Next', exact: true }).click();
		await expect(
			page.getByRole('heading', { name: 'What do you make?', exact: true })
		).toBeVisible();
		await page.getByRole('button', { name: 'Next', exact: true }).click();
		await expect(
			page.getByRole('heading', { name: 'Our community guidelines' })
		).toBeVisible();
		const declaration = page.getByRole('checkbox', { name: /16 years old/ }),
			join = page.getByRole('button', {
				name: 'Finish',
				exact: true
			});
		await expect(declaration).toBeVisible();
		await expect(join).toBeDisabled();
		const diagnostics = page.getByRole('checkbox', {
			name: /Enable error reporting/
		});
		await expect(diagnostics).toBeVisible();
		await expect(diagnostics).not.toBeChecked();
		await diagnostics.check();
		await expect(join).toBeDisabled();
		await diagnostics.setChecked(optedIn);
		await declaration.check();
		await expect(join).toBeEnabled();
		await join.click();
		await expect(
			page.getByRole('heading', { name: 'Home', exact: true })
		).toBeVisible();
		const completion = (await authState()).events.find(
			(event) => event.stage === 'onboarding'
		);
		expect(completion).toMatchObject({
			name: 'alice',
			meetsMinimumAge: true,
			policyVersion: 'v1'
		});
		expect(
			await page.evaluate(() =>
				localStorage.getItem('craftsky.diagnostics-consent')
			)
		).toBe(String(optedIn));
		await page.reload();
		expect(
			await page.evaluate(() =>
				localStorage.getItem('craftsky.diagnostics-consent')
			)
		).toBe(String(optedIn));
	});
}

for (const action of ['confirm', 'cancel', 'Escape']) {
	test(
		'expired deletion verification returns to settings via ' + action,
		async ({ page, context }) => {
			await seed(context);
			await page.goto('/settings/account');
			const start = page.getByRole('button', {
				name: 'Delete CraftSky account',
				exact: true
			});
			await start.click();
			await page.getByRole('button', { name: 'Continue', exact: true }).click();
			const identifier = page.getByRole('textbox', {
				name: 'Account identifier'
			});
			await expect(identifier).toBeVisible();
			await context.clearCookies({ name: 'craftsky_deletion_pending' });
			if (action !== 'Escape') await configure({ expireDeletions: true });
			if (action === 'confirm') {
				await identifier.fill(alice.did);
				await page
					.getByRole('button', { name: 'Permanently delete CraftSky account' })
					.click();
			} else if (action === 'cancel')
				await page.getByRole('button', { name: 'Cancel deletion' }).click();
			else await page.keyboard.press('Escape');
			await expect(page.getByText(/verification has expired/i)).toBeVisible();
			if (action === 'Escape') {
				// The AppView expiry sweep can lag behind the browser cookie.
				await configure({ expireDeletions: true });
				await page
					.getByRole('button', { name: 'Retry account settings' })
					.click();
			}
			await expect(start).toBeVisible();
			expect(
				(await authState()).events.some((e) => e.stage === 'deletion-accepted')
			).toBe(false);
		}
	);
}

test('pending deletion survives reload and cancellation restores account settings', async ({
	page,
	context
}) => {
	await seed(context);
	await page.goto('/settings/account?deletion=ready');
	const start = page.getByRole('button', {
		name: 'Delete CraftSky account',
		exact: true
	});
	await start.click();
	await page.getByRole('button', { name: 'Continue', exact: true }).click();
	await expect(
		page.getByRole('button', { name: 'Cancel deletion' })
	).toBeVisible();
	await page.reload();
	await page.getByRole('button', { name: 'Cancel deletion' }).click();
	await expect(page).toHaveURL(/\/settings\/account$/);
	await expect(start).toBeVisible();
	expect((await authState()).deletions).toEqual([]);
});

test('restricted accounts retain settings and complete owner-bound reauthentication and empty202 deletion', async ({
	page,
	context
}) => {
	await seed(context, true);
	await configure({ owners: { alice: { eligibility: 'restricted' } } });
	await page.goto('/feed');
	await expect(
		page.getByRole('heading', { name: 'Your account is restricted' })
	).toBeVisible();
	await page.goto('/settings');
	await expect(
		page.getByRole('heading', { name: 'Settings', exact: true })
	).toBeVisible();
	await page.goto('/settings/account');
	await page
		.getByRole('button', { name: 'Delete CraftSky account', exact: true })
		.click();
	const deletionDialog = page.getByRole('dialog');
	await expect(deletionDialog).toBeVisible();
	await expect(
		deletionDialog.getByRole('heading', {
			name: 'Delete CraftSky account?',
			exact: true
		})
	).toBeVisible();
	await page.getByRole('button', { name: 'Continue', exact: true }).click();
	await expect(page).toHaveURL(/\/settings\/account\?deletion=ready$/);
	const identifier = page.getByRole('textbox', {
			name: 'Account identifier',
			exact: true
		}),
		confirm = page.getByRole('button', {
			name: 'Permanently delete CraftSky account',
			exact: true
		});
	await expect(identifier).toBeVisible();
	await identifier.fill(bob.did);
	await expect(confirm).toBeDisabled();
	await identifier.fill(alice.did);
	await expect(confirm).toBeEnabled();
	const pending = (await context.cookies()).find(
		(cookie) => cookie.name === 'craftsky_deletion_pending'
	)!;
	expect(pending.httpOnly).toBe(true);
	const proof = JSON.parse(
		Buffer.from(pending.value, 'base64url').toString()
	) as { jobId: string; proof: string };
	expect(await page.content()).not.toContain(proof.proof);
	const wrong = await page.evaluate(
		async (input) =>
			(
				await fetch('/api/auth/deletion/confirm', {
					method: 'POST',
					headers: {
						'Content-Type': 'application/json',
						'X-Craftsky-Account-Id': input.accountId
					},
					body: JSON.stringify({
						jobId: input.jobId,
						confirmationDid: 'did:plc:alice'
					})
				})
			).status,
		{ accountId: bob.id, jobId: proof.jobId }
	);
	expect(wrong).toBe(400);
	expect((await authState()).deletions[0].accepted).toBe(false);
	await confirm.click();
	await expect(page).toHaveURL(/\/feed(?:\?auth=1)?$/);
	expect((await accounts(page)).accounts.map((account) => account.did)).toEqual(
		[bob.did]
	);
	expect(
		(await context.cookies()).some(
			(cookie) => cookie.name === 'craftsky_deletion_pending'
		)
	).toBe(false);
	expect((await authState()).deletions[0]).toMatchObject({
		name: 'alice',
		accepted: true
	});
});

for (const enter of [false, true]) {
	test(
		'guest challenge sign-in ' +
			(enter ? 'resumes entry once' : 'keeps browsing'),
		async ({ page }) => {
			await configure({ visual: true });
			const url = '/feed?challenge=stitch-2027';
			await page.goto(url);
			const info = page.getByRole('button', { name: 'Challenge info' });
			await expect(info).toBeVisible();
			if (enter) {
				await info.click();
				await page.getByRole('button', { name: 'Enter challenge' }).click();
			} else {
				await page
					.getByRole('button', { name: 'Sign in', exact: true })
					.click();
			}
			const dialog = page.getByRole('dialog', { name: 'Join CraftSky' });
			await dialog.getByLabel('Your Atmosphere Handle').fill('alice.test');
			const confirmation = page.waitForResponse('**/auth/browser/confirm');
			await dialog
				.getByRole('button', { name: 'Sign in', exact: true })
				.click();
			await confirmation;
			if (enter) {
				await expect(page.getByText('Entering Stitch together')).toBeVisible();
				await expect(
					page.getByRole('textbox', { name: /Project description/ }).first()
				).toHaveValue('#Stitch2027');
				await page.goBack();
			}
			await expect(page).toHaveURL(url);
			await expect(info).toBeVisible();
			await page.reload();
			await expect(info).toBeVisible();
			await expect(page).toHaveURL(url);
		}
	);
}

for (const guest of [false, true]) {
	test(
		'challenge ends on composer lookup ' +
			(guest ? 'after guest sign-in' : 'as member'),
		async ({ page }) => {
			await configure({ visual: true });
			if (!guest) await signIn(page);
			const url = '/feed?challenge=stitch-2027';
			let expired = false;
			await page.route('**/challenges/stitch-2027', async (route) => {
				if (page.url().includes('/compose/project')) expired = true;
				if (!expired) return route.continue();
				await route.fulfill({
					json: {
						slug: 'stitch-2027',
						name: 'Stitch together',
						shortName: 'Stitch',
						hashtag: 'Stitch2027',
						crafts: [],
						serverTime: '2027-10-01T00:00:00Z',
						startsAt: '2027-09-01T00:00:00Z',
						endsAt: '2027-10-01T00:00:00Z',
						status: 'ended'
					}
				});
			});
			await page.goto(url);
			await page.getByRole('button', { name: 'Challenge info' }).click();
			await page.getByRole('button', { name: 'Enter challenge' }).click();
			if (guest) {
				const join = page.getByRole('dialog', { name: 'Join CraftSky' });
				await join.getByLabel('Your Atmosphere Handle').fill('alice.test');
				await join
					.getByRole('button', { name: 'Sign in', exact: true })
					.click();
			}
			await expect.poll(() => expired).toBe(true);
			await expect(page).toHaveURL(url);
			const details = page.getByRole('dialog', { name: 'Stitch together' });
			await expect(details.getByText(/Ended/)).toBeVisible();
			await expect(
				details.getByRole('button', { name: 'Enter challenge' })
			).toHaveCount(0);
			await details.getByRole('button', { name: 'Close' }).click();
			await page.reload();
			await expect(
				page.getByRole('button', { name: 'Challenge info' })
			).toBeVisible();
			await expect(details).not.toBeVisible();
		}
	);
}
