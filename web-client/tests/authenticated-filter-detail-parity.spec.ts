import { test, expect } from '@playwright/test';
const base = 'http://127.0.0.1:19846';
const alice = {
	id: '0c10030a-6208-43c2-8048-d3edcc609271',
	did: 'did:plc:alice',
	handle: 'alice.test',
	token: Buffer.alloc(32, 1).toString('base64url')
};
test.beforeEach(async ({ context, page }) => {
	await fetch('http://127.0.0.1:19847/__test/reset');
	await page.route('**/api/service-status', (route) =>
		route.fulfill({ json: { schemaVersion: 2, revision: 'healthy' } })
	);
	await context.addCookies([
		{
			name: 'craftsky_account_' + alice.id,
			value: Buffer.from(JSON.stringify(alice)).toString('base64url'),
			url: base,
			httpOnly: true,
			sameSite: 'Lax'
		},
		{
			name: 'craftsky_active',
			value: alice.id,
			url: base,
			httpOnly: true,
			sameSite: 'Lax'
		}
	]);
	await page.route('**/api/appview/v1/projects*', (route) =>
		route.fulfill({ json: { items: [] } })
	);
});
test('native sort sheets preserve craft selection and move to a pointer menu on wide layouts', async ({
	page
}) => {
	await page.setViewportSize({ width: 402, height: 874 });
	await page.goto('/feed?craft=knitting');
	await page.getByLabel('Sort projects: Newest', { exact: true }).click();
	const menu = page.locator('.choice-menu[open] .menu-items');
	await expect(menu).toHaveCSS('position', 'fixed');
	await menu.getByRole('link', { name: 'Popular', exact: true }).click();
	await expect(page).toHaveURL(/sort=popular/);
	expect(new URL(page.url()).searchParams.get('craft')).toBe('knitting');
	expect(new URL(page.url()).searchParams.has('status')).toBe(false);
	await page.setViewportSize({ width: 1280, height: 900 });
	await page.getByLabel('Sort projects: Popular', { exact: true }).click();
	await expect(menu).toHaveCSS('border-top-left-radius', '14px');
	expect(
		await menu.evaluate((el) => el.getBoundingClientRect().width)
	).toBeLessThanOrEqual(280);
	await expect(page.locator('html')).not.toHaveCSS('overflow', 'hidden');
	await page.keyboard.press('Escape');
	await expect(page.locator('.choice-menu[open]')).toHaveCount(0);
});

for (const [craft, fields] of [
	['knitting', ['Project type', 'Knitting method']],
	['embroidery', ['Project type', 'Embroidery method', 'Embroidery style']],
	['sewing', ['Project type']],
	['spinning', []]
] as const) {
	test(
		'advanced search from ' + craft + ' preserves feed context',
		async ({ page }) => {
			await page.setViewportSize({ width: 402, height: 874 });
			await page.goto('/feed?craft=' + craft);
			await page
				.getByRole('link', { name: 'Search projects', exact: true })
				.click();
			await expect(
				page.getByRole('heading', { name: 'Advanced search' })
			).toBeVisible();
			await expect(
				page.getByRole('combobox', { name: 'Post type', exact: true })
			).toHaveValue('Projects');
			for (const name of ['Status', 'Pattern difficulty', ...fields]) {
				await expect(
					page.getByRole('searchbox', { name, exact: true })
				).toBeVisible();
			}
			if (!fields.length)
				await expect(
					page.getByRole('searchbox', { name: 'Project type', exact: true })
				).toHaveCount(0);
			await page.goBack();
			await expect(page).toHaveURL('/feed?craft=' + craft);
		}
	);
}
test('only explicit submission applies criteria and updates private history', async ({
	page
}) => {
	const requests: string[] = [];
	await page.route('**/api/appview/v1/search/advanced*', (route) => {
		requests.push(new URL(route.request().url()).searchParams.get('criteria')!);
		return route.fulfill({ json: { items: [] } });
	});
	await page.goto('/search/advanced');
	const show = page.getByRole('button', { name: 'Show results' });
	await expect(show).toBeDisabled();
	await page
		.getByRole('textbox', { name: 'Keywords and hashtags', exact: true })
		.fill('work in progress "summer dress" #Summer');
	await page
		.getByLabel('Exclude keywords and hashtags', { exact: true })
		.fill('#gift');
	await page.getByLabel('Self drafted').check();
	await expect(
		page.getByRole('combobox', { name: 'Post type', exact: true })
	).toHaveValue('Projects');
	expect(requests).toHaveLength(0);
	const saved = page.waitForRequest(
		(request) =>
			request.url().endsWith('/v1/search/recent') && request.method() === 'POST'
	);
	await show.click();
	const keywords = ['work', 'in', 'progress', '"summer dress"'];
	expect((await saved).postDataJSON()).toMatchObject({
		type: 'advanced',
		payload: { v: 1, keywords, excludedHashtags: ['gift'] }
	});
	const empty = page.locator('.social-empty');
	await expect(
		empty.getByRole('heading', { name: 'No results found' })
	).toBeVisible();
	await expect(empty.locator('.empty-icon svg')).toBeVisible();
	await expect(
		empty.getByText('Try a different keyword or remove a filter.')
	).toBeVisible();
	expect(
		JSON.parse(Buffer.from(requests[0], 'base64url').toString())
	).toMatchObject({
		v: 1,
		keywords,
		hashtags: ['summer'],
		hashtagMode: 'all',
		excludedHashtags: ['gift'],
		projectFilters: { selfDrafted: ['true'] }
	});
	await page.getByRole('button', { name: 'Edit filters' }).click();
	await page.getByRole('button', { name: 'Clear all filters' }).click();
	await expect(show).toBeDisabled();
	await expect(page.locator('.summary')).toHaveCount(0);
	await expect(
		page.getByRole('button', { name: 'Copy search link' })
	).toHaveCount(0);
	await expect(page.getByRole('button', { name: 'Hide filters' })).toHaveCount(
		0
	);
	await expect(page.getByText(/No results found/)).toHaveCount(0);
	expect(requests).toHaveLength(1);
});

test('advanced editor pops on submit and cancels on Back', async ({ page }) => {
	let runs = 0;
	await page.route('**/api/appview/v1/search/advanced*', (route) => {
		runs++;
		return route.fulfill({ json: { items: [] } });
	});
	await page.goto('/search/advanced?q=linen');
	const show = page.getByRole('button', { name: 'Show results' });
	const edit = page.getByRole('button', { name: 'Edit filters' });
	const input = page.getByRole('textbox', {
		name: 'Keywords and hashtags',
		exact: true
	});
	await show.click();
	await edit.click();
	await expect(page).toHaveURL(/#filters$/);
	await expect(page.getByText(/No results found/)).toBeHidden();
	await input.fill('wool');
	await page.goBack();
	await expect(page.locator('.summary')).toContainText('linen');
	await edit.click();
	await expect(input).toHaveValue('linen');
	await input.fill('silk');
	await show.click();
	await expect(page).not.toHaveURL(/#filters$/);
	await expect(page.locator('.summary')).toContainText('silk');
	await expect(edit).toBeEnabled();
	expect(runs).toBe(2);
});

test('returning via Search keeps applied results and pending edits', async ({
	page
}) => {
	let runs = 0;
	await page.route('**/api/appview/v1/search/advanced*', (route) => {
		runs++;
		return route.fulfill({ json: { items: [] } });
	});
	await page.goto('/search/advanced?q=linen');
	await page.getByRole('button', { name: 'Show results' }).click();
	await page.getByRole('button', { name: 'Edit filters' }).click();
	const words = page.getByRole('textbox', {
		name: 'Keywords and hashtags',
		exact: true
	});
	await words.fill('wool');
	const nav = page.getByRole('navigation', { name: 'App navigation' });
	await nav.getByRole('link', { name: 'Home', exact: true }).click();
	await expect(
		page.getByRole('heading', { name: 'Home', exact: true })
	).toBeVisible();
	await nav.getByRole('link', { name: 'Search', exact: true }).click();
	await expect(words).toHaveValue('wool');
	await expect(page.locator('.summary')).toHaveCount(0);
	await page.getByRole('button', { name: 'Clear all filters' }).click();
	await expect(page).toHaveURL(/\/search\/advanced$/);
	await nav.getByRole('link', { name: 'Home', exact: true }).click();
	await expect(
		page.getByRole('heading', { name: 'Home', exact: true })
	).toBeVisible();
	await nav.getByRole('link', { name: 'Search', exact: true }).click();
	await expect(words).toHaveValue('');
	await expect(page.locator('.summary')).toHaveCount(0);
	expect(runs).toBe(1);
});

test('a shared search reaches the signed-in AppView proxy without an interception', async ({
	page
}) => {
	const token = Buffer.from(
		JSON.stringify({ v: 1, author: 'me', media: 'images' })
	).toString('base64url');
	const response = page.waitForResponse((r) =>
		r.url().includes('/api/appview/v1/search/advanced?')
	);
	await page.goto('/search/advanced?criteria=' + token);
	const result = await response;
	expect(result.status()).toBe(200);
	expect(new URL(result.url()).searchParams.get('criteria')).toBe(token);
	await expect(
		page.getByRole('button', { name: 'Copy search link' })
	).toBeVisible();
});

test('remove individual terms without changing applied criteria', async ({
	page
}) => {
	let runs = 0;
	await page.route('**/api/appview/v1/search/advanced*', (route) => {
		runs++;
		return route.fulfill({ json: { items: [] } });
	});
	await page.goto('/search/advanced?q=wool+linen');
	const sort = page.getByRole('combobox', { name: 'Sort by' });
	await expect(sort).toHaveCount(0);
	await page.getByRole('button', { name: 'Show results' }).click();
	await page.getByRole('button', { name: 'Edit filters' }).click();
	await page
		.getByRole('button', { name: 'Remove Keywords and hashtags: linen' })
		.click();
	await expect(
		page.getByRole('textbox', { name: 'Keywords and hashtags', exact: true })
	).toHaveValue('wool');
	await page
		.getByRole('button', { name: 'Remove Keywords and hashtags: wool' })
		.click();
	await expect(page.locator('.summary')).toHaveCount(0);
	await expect(
		page.getByRole('button', { name: 'Show results' })
	).toBeDisabled();
	expect(runs).toBe(1);
});

test('simple search retains unsubmitted words when switching modes', async ({
	page
}) => {
	await page.goto('/search');
	const input = page.getByRole('searchbox', { name: 'Search CraftSky' });
	await input.fill('linen');
	await page.getByRole('link', { name: 'Advanced search' }).click();
	await expect(
		page.getByRole('textbox', { name: 'Keywords and hashtags', exact: true })
	).toHaveValue('linen');
	await page.getByRole('link', { name: 'Simple search' }).click();
	await expect(input).toHaveValue('linen');
	expect(new URL(page.url()).searchParams.has('q')).toBe(false);
	await input.press('Enter');
	await expect(page).toHaveURL(/q=linen/);
	for (const name of ['Projects', 'Profiles', 'Tags', 'Posts']) {
		await page.getByRole('link', { name, exact: true }).click();
		await expect(input).toHaveValue('linen');
	}
});

test('advanced results show craft badges and compact actions on narrow screens', async ({
	page
}) => {
	await page.setViewportSize({ width: 375, height: 812 });
	await page.route('**/api/appview/v1/search/advanced*', (route) =>
		route.fulfill({ json: { items: [] } })
	);
	const token = Buffer.from(
		JSON.stringify({
			v: 1,
			crafts: ['social.craftsky.feed.defs#crochet'],
			postType: 'regular',
			keywords: ['cotton', 'linen'],
			hashtags: ['summer'],
			sort: 'relevant'
		})
	).toString('base64url');
	await page.goto('/search/advanced?criteria=' + token);
	await expect(page.locator('.summary .craft-badge')).toHaveText('Crochet');
	await expect(page.locator('.sort-action summary')).toHaveText(
		'Most relevant'
	);
	await expect(
		page.getByRole('button', { name: 'Copy search link' })
	).toHaveText('');
	const positions = () =>
		page
			.locator('.summary .craft-badge, .result-toolbar .tools')
			.evaluateAll((nodes) =>
				nodes.map((node) => node.getBoundingClientRect().toJSON())
			);
	const before = await positions();
	expect(before[0].y + before[0].height / 2).toBeCloseTo(
		before[1].y + before[1].height / 2
	);
	const edit = page.getByRole('button', { name: 'Edit filters' });
	await edit.hover();
	await page.mouse.down();
	await expect(edit).toHaveCSS('box-shadow', 'none');
	await page.mouse.move(0, 0);
	await page.mouse.up();
	await page.getByRole('button', { name: '+3 more' }).click();
	await expect(page.locator('.summary')).toContainText('Regular posts');
	const toolbar = await page.locator('.result-toolbar').boundingBox();
	const summary = await page.locator('.summary').boundingBox();
	expect(before[1].right).toBeCloseTo(toolbar!.x + toolbar!.width);
	expect(before[1].top).toBe(toolbar!.y);
	expect(summary!.x + summary!.width).toBeLessThan(before[1].left);
	expect(await positions()).toEqual(before);
	await page.getByRole('button', { name: 'Show less' }).click();
	expect(await positions()).toEqual(before);
	expect(
		await page.evaluate(() => document.documentElement.scrollWidth)
	).toBeLessThanOrEqual(375);
});

test('changing advanced sort starts a new first page', async ({ page }) => {
	const sorts: string[] = [];
	const cursors: (string | null)[] = [];
	await page.route('**/api/appview/v1/search/advanced*', (route) => {
		const token = new URL(route.request().url()).searchParams.get('criteria')!;
		sorts.push(JSON.parse(Buffer.from(token, 'base64url').toString()).sort);
		cursors.push(new URL(route.request().url()).searchParams.get('cursor'));
		return route.fulfill({
			json: {
				items: [],
				cursor: cursors.length === 1 ? 'previous-page' : undefined
			}
		});
	});
	await page.goto('/search/advanced?q=linen');
	const submit = page.getByRole('button', { name: 'Show results' });
	await submit.click();
	await expect(page.getByRole('button', { name: 'Load more' })).toBeVisible();
	const edit = page.getByRole('button', { name: 'Edit filters' });
	const input = page.getByRole('textbox', {
		name: 'Keywords and hashtags',
		exact: true
	});
	await edit.click();
	await input.fill('discarded');
	await page.goBack();
	await expect(page.locator('.summary')).toHaveText('linen');
	await page.getByLabel('Sort results: Most relevant', { exact: true }).click();
	const menu = page.locator('.choice-menu[open] .menu-items');
	await expect(menu.getByRole('button')).toHaveCount(4);
	await menu.getByRole('button', { name: 'Oldest' }).click();
	await expect(page.getByLabel('Sort results: Oldest')).toBeVisible();
	await expect(page.locator('.summary')).toHaveText('linen');
	await expect(
		page.getByRole('button', { name: 'Edit filters' })
	).toBeEnabled();
	await expect(page.getByRole('button', { name: 'Load more' })).toHaveCount(0);
	expect(sorts).toEqual(['relevant', 'oldest']);
	expect(cursors).toEqual([null, null]);
	await edit.click();
	await expect(input).toHaveValue('linen');
});
