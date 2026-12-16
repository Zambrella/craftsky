import { test, expect } from '@playwright/test';

// AT-003, UT-004 / FR-002 / AC-003, AC-006: blank/typing/clear never
// initialize discovery, autocomplete or private search history for guests.
test('supports submitted-query guest search without discovery or autocomplete', async ({
	page
}) => {
	const requests: string[] = [];
	page.on('request', (request) => {
		const path = new URL(request.url()).pathname;
		const statusPoll =
			request.method() === 'GET' && path === '/api/service-status';
		if (path.startsWith('/api/') && !statusPoll)
			requests.push(request.method() + ' ' + request.url());
	});
	await page.goto('/search');
	const input = page.getByRole('searchbox', { name: 'Search CraftSky' });
	await expect(input).toBeVisible();
	await expect(
		page.getByText(/New makers|Trending hashtags|Recent searches/)
	).toHaveCount(0);
	await expect(page.getByRole('alert')).toHaveCount(0);
	await test.step('install clock', () => page.clock.install());
	await test.step('type query', () => input.fill('knitting'));
	await test.step('advance autocomplete interval', () =>
		page.clock.runFor(1000));
	await expect(page.locator('.suggestions')).toHaveCount(0);
	expect(requests).toEqual([]);
	await test.step('submit query', () => input.press('Enter'));
	await expect(
		page.getByText('Guest knitting project', { exact: true })
	).toBeVisible();
	await page.getByRole('link', { name: 'Profiles', exact: true }).click();
	await expect(page.getByText('Alice', { exact: true })).toBeVisible();
	await page.getByRole('link', { name: 'Tags', exact: true }).click();
	await expect(page.getByText('#knitting', { exact: true })).toBeVisible();
	await page.getByRole('button', { name: 'Clear search' }).click();
	await expect(input).toHaveValue('');
	await expect(page).toHaveURL('/search');
	await expect(
		page.getByText(/New makers|Trending hashtags|Recent searches/)
	).toHaveCount(0);
	expect(
		requests.filter(
			(value) =>
				!value.startsWith('GET ') || !value.includes('/api/public/search/')
		)
	).toEqual([]);
	expect(
		requests.some((value) => /suggestions|recent|hashtags\/top/.test(value))
	).toBe(false);
});

test('personal advanced links keep their criteria through sign-in and never run as public', async ({
	page
}) => {
	const token = Buffer.from(
		JSON.stringify({ v: 1, author: 'me', keywords: ['linen'] })
	).toString('base64url');
	const destination = '/search/advanced?criteria=' + token;
	const publicReads: string[] = [];
	page.on('request', (r) => {
		if (r.url().includes('/api/public/search/advanced'))
			publicReads.push(r.url());
	});
	await page.route('**/api/auth/start', (route) =>
		route.fulfill({ status: 400, json: { error: 'invalid_request' } })
	);
	await page.goto(destination);
	const register = page
		.getByRole('dialog')
		.getByRole('button', { name: 'Register', exact: true });
	const start = page.waitForRequest('**/api/auth/start');
	await register.click();
	expect((await start).postDataJSON().returnTo).toBe(destination);
	expect(publicReads).toEqual([]);
});

test('tag-only results default to Latest with relevance disabled', async ({
	page
}) => {
	await page.route('**/api/public/search/advanced*', (route) =>
		route.fulfill({ json: { items: [] } })
	);
	await page.goto('/search/advanced?q=%23linen');
	await page.getByRole('button', { name: 'Show results' }).click();
	await page.getByLabel('Sort results: Latest', { exact: true }).click();
	await expect(
		page.getByRole('button', { name: /Most relevant/ })
	).toBeDisabled();
	await expect(
		page.getByText('Add a keyword or phrase to rank results.')
	).toBeVisible();
});

test('advanced search shows the feed shimmer before results arrive', async ({
	page
}) => {
	let release!: () => void;
	const gate = new Promise<void>((resolve) => (release = resolve));
	await page.route('**/api/public/search/advanced*', async (route) => {
		await gate;
		await route.fulfill({ json: { items: [] } });
	});
	await page.goto('/search/advanced?q=linen');
	const submit = page.getByRole('button', { name: 'Show results' });
	const shimmer = page.getByRole('status', { name: 'Loading content' });
	await submit.click();
	try {
		await expect(shimmer).toBeVisible();
		await expect(submit).toBeHidden();
		await expect(
			page.getByRole('button', { name: 'Edit filters' })
		).toBeVisible();
		await expect(page.getByText(/No results found/)).toBeHidden();
	} finally {
		release();
	}
	await expect(page.getByText(/No results found/)).toBeVisible();
	await expect(shimmer).toBeHidden();
});

test('guests submit only public advanced searches and never save history', async ({
	page
}) => {
	const requests: string[] = [];
	page.on('request', (r) => {
		if (r.url().includes('/search/')) requests.push(new URL(r.url()).pathname);
	});
	await page.route('**/api/public/search/advanced*', (route) =>
		route.fulfill({ json: { items: [] } })
	);
	await page.goto('/search');
	await page.getByRole('searchbox', { name: 'Search CraftSky' }).fill('linen');
	await page.getByRole('link', { name: 'Advanced search' }).click();
	await expect(
		page.getByRole('textbox', { name: 'Keywords and hashtags', exact: true })
	).toHaveValue('linen');
	await page.getByRole('button', { name: 'Show results' }).click();
	await expect(page.getByText(/No results found/)).toBeVisible();
	expect(requests.filter((x) => x.startsWith('/api/'))).toEqual([
		'/api/public/search/advanced'
	]);
});

test('advanced search actions stay above guest navigation before scrolling', async ({
	page
}) => {
	await page.setViewportSize({ width: 402, height: 874 });
	await page.goto('/search/advanced');
	const banner = page.locator('.guest-banner');
	await expect(banner).toBeVisible();
	const submit = page.getByRole('button', { name: 'Show results' });
	await expect
		.poll(async () => {
			const actions = await submit.boundingBox();
			const guest = await banner.boundingBox();
			return (
				!!actions &&
				!!guest &&
				actions.y > 0 &&
				actions.y + actions.height <= guest.y
			);
		})
		.toBe(true);
});

test('advanced match selectors use composer menus and reset to their defaults', async ({
	page
}) => {
	await page.goto('/search/advanced');
	const keywords = page.getByRole('combobox', { name: 'Match terms' });
	const hashtags = page.getByRole('combobox', { name: 'Match hashtags' });
	await expect(keywords).toHaveValue('All');
	await expect(hashtags).toHaveCount(0);
	await keywords.click();
	await page.getByRole('option', { name: 'Any', exact: true }).click();
	await expect(keywords).toHaveValue('Any');
	await page.getByRole('button', { name: 'Clear all filters' }).click();
	await expect(keywords).toHaveValue('All');
});

test('advanced Any combines words, phrases and tags and restores exclusions', async ({
	page
}) => {
	let criteria;
	await page.route('**/api/public/search/advanced*', (route) => {
		const token = new URL(route.request().url()).searchParams.get('criteria')!;
		criteria = JSON.parse(Buffer.from(token, 'base64url').toString());
		return route.fulfill({ json: { items: [] } });
	});
	await page.goto('/search/advanced');
	const words = page.getByRole('textbox', {
		name: 'Keywords and hashtags',
		exact: true
	});
	const exclude = page.getByRole('textbox', {
		name: 'Exclude keywords and hashtags'
	});
	await expect(words).toHaveAttribute(
		'placeholder',
		'#hastags, words or "exact phrases"'
	);
	await words.fill('#Handmade, linen, “summer dress”');
	await expect(page.locator('.terms button')).toHaveText([
		'#Handmade',
		'linen',
		'summer dress'
	]);
	await exclude.fill('“baby gift” #Gift');
	await expect(page.locator('.terms').last().locator('button')).toHaveText([
		'baby gift',
		'#Gift'
	]);
	const mode = page.getByRole('combobox', { name: 'Match terms' });
	await mode.click();
	await page.getByRole('option', { name: 'Any', exact: true }).click();
	await page.getByRole('button', { name: 'Show results' }).click();
	await page.getByRole('button', { name: 'Edit filters' }).click();
	expect(criteria).toEqual({
		v: 1,
		keywords: ['"summer dress"', 'linen'],
		hashtags: ['handmade'],
		sort: 'relevant',
		excludedKeywords: ['"baby gift"'],
		excludedHashtags: ['gift'],
		keywordMode: 'any',
		hashtagMode: 'any'
	});
	await expect(words).toHaveValue('#Handmade, linen, “summer dress”');
	await expect(exclude).toHaveValue('“baby gift” #Gift');
	await expect(mode).toHaveValue('Any');
});
test('return to a simple draft without submitting it', async ({ page }) => {
	await page.goto('/search');
	const input = page.getByRole('searchbox', { name: 'Search CraftSky' });
	await input.fill('knitting');
	await page.getByRole('link', { name: 'Advanced search' }).click();
	await page.getByRole('link', { name: 'Simple search' }).click();
	await expect(input).toHaveValue('knitting');
	await expect(page).toHaveURL(/\/search$/);
	await input.press('Enter');
	await expect(
		page.getByText('Guest knitting project', { exact: true })
	).toBeVisible();
});

for (const [kind, raw] of Object.entries({
	ambiguous: '{"v":1,"author":"me","aUthor":"","media":"images"}',
	relevance: '{"v":1,"author":"me","sort":"relevant"}',
	date: '{"v":1,"author":"me","date":"custom"}',
	filters:
		'{"v":1,"author":"me","postType":"projects","projectFilters":{"bogus":["x"]}}'
}))
	test(
		kind + ' personal link offers reset without a prompt or public search',
		async ({ page }) => {
			const token = Buffer.from(raw).toString('base64url');
			const reads: string[] = [];
			page.on('request', (request) => {
				if (request.url().includes('/api/public/search/advanced'))
					reads.push(request.url());
			});
			await page.goto('/search/advanced?criteria=' + token);
			const notice = page.getByText(/This search link is invalid/);
			await expect(notice).toBeVisible();
			await expect(page.getByRole('dialog')).toHaveCount(0);
			await page.getByRole('button', { name: 'Clear all filters' }).click();
			await expect(notice).toHaveCount(0);
			await expect(page).toHaveURL(/\/search\/advanced$/);
			await expect(
				page.getByRole('button', { name: 'Show results' })
			).toBeDisabled();
			expect(reads).toEqual([]);
		}
	);

test('advanced custom dates reject reversed ranges and allow a single day', async ({
	page
}) => {
	await page.goto('/search/advanced');
	await page.getByRole('combobox', { name: 'Date posted' }).click();
	await page.getByRole('option', { name: 'Custom range' }).click();
	const from = page.getByLabel('From', { exact: true });
	const to = page.getByLabel('To', { exact: true });
	const show = page.getByRole('button', { name: 'Show results' });
	await from.fill('2026-12-15');
	await expect(show).toBeDisabled();
	await expect(to).toHaveAttribute('min', '2026-12-15');
	await to.fill('2026-12-14');
	await expect(show).toBeDisabled();
	await expect(page.getByText('To must be on or after From.')).toBeVisible();
	await to.fill('2026-12-15');
	await expect(show).toBeEnabled();
	await expect(from).toHaveAttribute('max', '2026-12-15');
	await from.fill('2026-12-16');
	await expect(show).toBeDisabled();
});
