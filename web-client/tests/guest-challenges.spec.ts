import { test, expect } from '@playwright/test';
test('initial challenge metadata comes only from public lookups', async ({
	request
}) => {
	for (const slug of [
		'stitch-2027',
		'ended',
		'unknown',
		'stitch-2027&challenge=other'
	]) {
		const result = await request.get('/feed?challenge=' + slug);
		const html = await result.text();
		expect(result.status()).toBe(200);
		expect(html).not.toContain('PRIVATE_CANARY');
		if (slug === 'unknown' || slug.includes('&'))
			expect(html).not.toContain('Stitch together');
		else {
			expect(html).toContain('property="og:title" content="Stitch together"');
			expect(html).toContain(
				'https://app.craftsky.social/feed?challenge=' + slug
			);
			expect(html).toContain('https://app.craftsky.social/social-share.png');
			expect(html).toContain('Fabric &amp; thread');
		}
	}
});
test('guest keyboard access and challenge sign in', async ({ page }) => {
	await page.route('**/api/service-status', (r) =>
		r.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
	);
	await page.goto('/feed?challenge=stitch-2027');
	const info = page.getByRole('button', { name: 'Challenge info' });
	await expect(info).toBeVisible();
	await expect(page.locator('.workspace-heading h1')).toHaveText('Home');
	await info.focus();
	await page.keyboard.press('Enter');
	const dialog = page.getByRole('dialog', { name: 'Stitch together' });
	const width = await dialog.evaluate((el) => el.getBoundingClientRect().width);
	expect(width).toBeCloseTo(
		Math.min(560, (await page.evaluate(() => window.innerWidth)) - 48),
		0
	);
	const header = dialog.locator('header');
	await expect(header.getByRole('button', { name: 'Share' })).toBeVisible();
	await expect(header.getByRole('button', { name: 'Close' })).toBeVisible();
	await expect(header.locator('h2')).toHaveCSS('overflow', 'visible');
	const enter = dialog.getByRole('button', { name: 'Enter challenge' });
	await expect(enter).toBeInViewport({ ratio: 1 });
	expect(
		await enter.evaluate(
			(button) =>
				button.clientWidth >= button.closest('dialog')!.clientWidth - 54
		)
	).toBe(true);
	await page.keyboard.press('Escape');
	await expect(info).toBeFocused();
	await page.getByRole('button', { name: 'View challenge' }).click();
	await expect(dialog.getByText('#Stitch2027', { exact: true })).toBeVisible();
	await dialog.getByRole('button', { name: 'Enter challenge' }).click();
	await expect(
		page.getByRole('dialog', { name: 'Join CraftSky' })
	).toBeVisible();
	await page.getByRole('button', { name: 'Explore CraftSky' }).click();
	await page.getByRole('link', { name: 'Search challenge projects' }).click();
	await expect(page).toHaveURL('/search/advanced?challenge-tag=Stitch2027');
	await expect(
		page.locator('input,textarea').filter({ visible: true }).first()
	).toHaveValue('#Stitch2027');
});

test('challenge lookup recovers from a failed request and clears withdrawn details', async ({
	page
}) => {
	await page.route('**/api/service-status', (r) =>
		r.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
	);
	let attempts = 0;
	await page.route('**/api/public/challenges/stitch-2027', (r) => {
		attempts++;
		if (attempts === 1)
			return r.fulfill({
				status: 503,
				json: { error: 'unavailable', message: 'Try again' }
			});
		if (attempts === 2) return r.continue();
		return r.fulfill({
			status: 404,
			json: { error: 'challenge_not_found', message: 'Not found' }
		});
	});
	await page.goto('/feed?challenge=stitch-2027');
	await page
		.getByRole('button', { name: 'Retry', exact: true })
		.first()
		.click();
	const info = page.getByRole('button', { name: 'Challenge info' });
	await expect(info).toBeVisible();
	await page.evaluate(() =>
		document.dispatchEvent(new Event('visibilitychange'))
	);
	await expect(
		page.getByText('This challenge is unavailable.', { exact: false })
	).toBeVisible();
	await expect(info).toHaveCount(0);
	await expect(
		page.getByRole('link', { name: 'Search challenge projects' })
	).toHaveCount(0);
	await expect(page.getByRole('link', { name: 'All crafts' })).toBeVisible();
});

test('Share copies the canonical link and offers manual copy on failure', async ({
	page
}) => {
	await page.addInitScript(() => {
		Object.defineProperty(navigator, 'share', {
			value: () => {
				throw new Error('Unexpected share sheet');
			}
		});
		Object.defineProperty(navigator, 'clipboard', {
			value: {
				writeText: async (link: string) => {
					if (document.body.dataset.copied)
						throw new Error('Clipboard blocked');
					document.body.dataset.copied = link;
				}
			}
		});
	});
	await page.goto('/feed?challenge=stitch-2027');
	await page.getByRole('button', { name: 'Challenge info' }).click();
	const dialog = page.getByRole('dialog', { name: 'Stitch together' });
	const share = dialog.getByRole('button', { name: 'Share' });
	const url = 'https://app.craftsky.social/feed?challenge=stitch-2027';
	await share.click();
	await expect(page.locator('body')).toHaveAttribute('data-copied', url);
	await expect(dialog.getByRole('status')).toHaveText(
		'Link copied to clipboard.'
	);
	await share.click();
	await expect(dialog.getByRole('status')).not.toContainText('Link copied');
	await expect(dialog.getByLabel('Challenge link')).toHaveValue(url);
});

test('guest challenge tabs survive feed switches until refresh', async ({
	page
}) => {
	let reads = 0;
	await page.route('**/api/public/challenges?*', (route) => {
		reads++;
		return route.fulfill({
			json: {
				serverTime: '2027-09-01T00:00:00Z',
				items:
					reads === 1
						? [
								{
									slug: 'stitch-2027',
									shortName: 'Stitch',
									endsAt: '2027-10-01T00:00:00Z',
									displayPriority: 1
								}
							]
						: []
			}
		});
	});
	await page.route('**/api/service-status', (r) =>
		r.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
	);
	await page.goto('/feed');
	await page.getByRole('button', { name: 'Explore CraftSky' }).click();
	const tabs = page.getByRole('navigation', { name: 'Home feeds' });
	const tab = tabs.getByRole('link', { name: 'Stitch', exact: true });
	await tab.click();
	await expect(
		page.getByRole('button', { name: 'Challenge info' })
	).toBeVisible();
	expect(reads).toBe(1);
	await expect(tab).toHaveAttribute('aria-current', 'page');
	await tabs.getByRole('link', { name: 'All crafts', exact: true }).click();
	await expect(
		tabs.getByRole('link', { name: 'All crafts', exact: true })
	).toHaveAttribute('aria-current', 'page');
	expect(reads).toBe(1);
	await page.evaluate(() =>
		window.dispatchEvent(new Event('craftsky-refresh'))
	);
	await expect(tab).toHaveCount(0);
	expect(reads).toBe(2);
});
