import { test, expect } from '@playwright/test';
import { resolve } from 'node:path';
const fixture = 'http://127.0.0.1:19847';
const account = {
	id: '0c10030a-6208-43c2-8048-d3edcc609271',
	did: 'did:plc:alice',
	handle: 'alice.test',
	token: Buffer.alloc(32, 1).toString('base64url')
};
test.beforeEach(async ({ page, context }) => {
	await fetch(fixture + '/__test/reset');
	await fetch(fixture + '/__test/control', {
		method: 'POST',
		headers: { 'content-type': 'application/json' },
		body: JSON.stringify({ visual: true })
	});
	await page.route('**/api/service-status', (route) =>
		route.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
	);
	await page.route('https://fixture.craftsky.test/app-icon.png', (route) =>
		route.fulfill({
			path: resolve('static/app-icon.png'),
			contentType: 'image/png'
		})
	);
	await context.addCookies([
		{
			name: 'craftsky_account_' + account.id,
			value: Buffer.from(JSON.stringify(account)).toString('base64url'),
			url: 'http://127.0.0.1:19846',
			httpOnly: true,
			sameSite: 'Lax'
		},
		{
			name: 'craftsky_active',
			value: account.id,
			url: 'http://127.0.0.1:19846',
			httpOnly: true,
			sameSite: 'Lax'
		}
	]);
});

async function newPost(page: import('@playwright/test').Page) {
	await page
		.getByRole('button', { name: 'Create post', exact: true })
		.filter({ visible: true })
		.click();
	await page
		.getByRole('link', { name: /^Regular post/ })
		.filter({ visible: true })
		.click();
	await expect(page).toHaveURL(/compose$/);
}
for (const reduced of [false, true]) {
	test(`publishing uses the real Rive asset and returns to an updated feed: reduced=${reduced}`, async ({
		page
	}) => {
		await page.emulateMedia({
			reducedMotion: reduced ? 'reduce' : 'no-preference'
		});
		await page.addInitScript(() =>
			localStorage.setItem('craftsky.theme', 'dark')
		);
		let initial: unknown;
		await page.route('**/api/appview/v1/feed/timeline*', async (route) => {
			if (!initial) initial = await (await route.fetch()).json();
			await route.fulfill({ json: initial });
		});
		let release!: () => void;
		const held = new Promise<void>((resolve) => (release = resolve));
		await page.route('**/api/appview/v1/posts', async (route) => {
			if (route.request().method() === 'POST') await held;
			await route.continue();
		});
		const errors: string[] = [];
		page.on('pageerror', (error) => errors.push(error.message));
		await page.goto('/feed');
		await expect(page.locator('.post-card').first()).toBeVisible();
		const before = await page.locator('.post-card').count();
		await newPost(page);
		await page
			.getByRole('textbox', {
				name: 'What would you like to share?',
				exact: true
			})
			.fill('Confirmed, visible before indexing');
		await page.getByRole('button', { name: 'Post', exact: true }).click();
		const overlay = page.getByRole('dialog', {
			name: 'Publishing post…',
			exact: true
		});
		await expect(overlay).toBeVisible();
		await expect(overlay.locator('.publishing-animation')).toHaveAttribute(
			'data-ready',
			'true',
			{ timeout: 15000 }
		);
		const canvas = overlay.locator('canvas');
		const pixels = () =>
			canvas.evaluate((node) => {
				const data = Array.from(
					(node as HTMLCanvasElement)
						.getContext('2d')!
						.getImageData(
							0,
							0,
							(node as HTMLCanvasElement).width,
							(node as HTMLCanvasElement).height
						).data
				);
				return {
					drawn: data.some((value, i) => i % 4 === 3 && value > 0),
					hash: data.join(','),
					themed: data.some(
						(value, i) =>
							i % 4 === 0 &&
							value === 120 &&
							data[i + 1] === 144 &&
							data[i + 2] === 255
					)
				};
			});
		// Asset readiness can precede the first browser paint on a busy runner.
		await expect.poll(pixels).toMatchObject({ drawn: true, themed: true });
		const first = await pixels();
		if (reduced) {
			// Compare across rendering opportunities without assuming a frame rate.
			await page.evaluate(
				() =>
					new Promise<void>((resolve) =>
						requestAnimationFrame(() => requestAnimationFrame(() => resolve()))
					)
			);
			expect((await pixels()).hash).toBe(first.hash);
		} else
			await expect.poll(async () => (await pixels()).hash).not.toBe(first.hash);
		await page.keyboard.press('Escape');
		await expect(overlay).toBeVisible();
		await expect(page).toHaveURL(/compose$/);
		release();
		await expect(page).toHaveURL('/feed');
		await expect(
			page
				.locator('.post-card')
				.filter({ hasText: 'Confirmed, visible before indexing' })
		).toHaveCount(1);
		await expect(page.locator('.post-card')).toHaveCount(before + 1);
		await page
			.getByRole('navigation', { name: 'App navigation', exact: true })
			.getByRole('link', { name: 'Home', exact: true })
			.click();
		await expect(
			page
				.locator('.post-card')
				.filter({ hasText: 'Confirmed, visible before indexing' })
		).toHaveCount(1);
		expect(errors).toEqual([]);
	});
}

test('publishing from a profile returns to that exact tab with the accepted post', async ({
	page
}) => {
	await page.goto('/profiles/did%3Aplc%3Aalice?tab=posts');
	await expect(page.locator('.profile-content')).toBeVisible();
	await newPost(page);
	await page
		.getByRole('textbox', {
			name: 'What would you like to share?',
			exact: true
		})
		.fill('Posted from my profile');
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect(page).toHaveURL('/profiles/did%3Aplc%3Aalice?tab=posts');
	await expect(page.locator('.profile-content')).toContainText(
		'Posted from my profile'
	);
});

test('a confirmed comment returns to the original thread and appears before indexed comments', async ({
	page
}) => {
	await page.route('**/api/appview/v1/posts/*/*/comments*', (route) =>
		route.fulfill({ json: { comments: { items: [], cursor: null } } })
	);
	await page.goto('/posts/did%3Aplc%3Aalice/first?show-comments=true');
	await page.getByRole('link', { name: 'Add a comment', exact: true }).click();
	await page
		.getByRole('textbox', { name: 'Write your comment', exact: true })
		.fill('A confirmed new comment');
	await page.getByRole('button', { name: 'Comment', exact: true }).click();
	await expect(page).toHaveURL(
		'/posts/did%3Aplc%3Aalice/first?show-comments=true'
	);
	await expect(page.locator('.thread-comments')).toContainText(
		'A confirmed new comment'
	);
});

for (const theme of ['light', 'dark']) {
	test(`delete confirmation uses destructive styling in ${theme}`, async ({
		page
	}) => {
		await page.addInitScript(
			(theme) => localStorage.setItem('craftsky.theme', theme),
			theme
		);
		await page.goto('/posts/did%3Aplc%3Aalice/first');
		await page.getByLabel('More post actions', { exact: true }).first().click();
		await page.getByRole('button', { name: 'Delete', exact: true }).click();
		const dialog = page.getByRole('dialog', {
			name: 'Delete post?',
			exact: true
		});
		const button = dialog.getByRole('button', { name: 'Delete', exact: true });
		await page.mouse.move(0, 0);
		await expect(button).toHaveCSS('background-color', 'rgb(184, 32, 22)');
		await expect(button).toHaveCSS('color', 'rgb(255, 255, 255)');
		await dialog.getByRole('button', { name: 'Cancel', exact: true }).click();
		await expect(dialog).toHaveCount(0);
	});
}

test('animation loading failure retains the publishing overlay and does not prevent acceptance', async ({
	page
}) => {
	await page.route('**/publishing.*.riv', (route) => route.abort());
	let release!: () => void;
	const held = new Promise<void>((resolve) => (release = resolve));
	await page.route('**/api/appview/v1/posts', async (route) => {
		if (route.request().method() === 'POST') await held;
		await route.continue();
	});
	await page.goto('/compose');
	await page
		.getByRole('textbox', {
			name: 'What would you like to share?',
			exact: true
		})
		.fill('Published with fallback animation');
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	const overlay = page.getByRole('dialog', {
		name: 'Publishing post…',
		exact: true
	});
	await expect(overlay.locator('.stitches')).toBeVisible();
	release();
	await expect(page).toHaveURL('/feed');
	await expect(
		page
			.locator('.post-card')
			.filter({ hasText: 'Published with fallback animation' })
	).toHaveCount(1);
});

test('an unconfirmed write closes the overlay, retains the exact draft and adds no feed row', async ({
	page
}) => {
	await page.route('**/api/appview/v1/posts', (route) =>
		route.fulfill({
			status: 202,
			json: { status: 'ambiguous' },
			headers: { 'retry-after': '1' }
		})
	);
	await page.goto('/feed');
	await expect(page.locator('.post-card').first()).toBeVisible();
	await newPost(page);
	await page
		.getByRole('textbox', {
			name: 'What would you like to share?',
			exact: true
		})
		.fill('Unconfirmed publication');
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect(
		page.getByRole('heading', { name: 'Waiting for confirmation', exact: true })
	).toBeVisible();
	await expect(page.locator('.publishing-overlay')).not.toBeVisible();
	await page
		.getByRole('navigation', { name: 'App navigation', exact: true })
		.getByRole('link', { name: 'Home', exact: true })
		.click();
	await expect(page).toHaveURL('/feed');
	await expect(
		page.locator('.post-card').filter({ hasText: 'Unconfirmed publication' })
	).toHaveCount(0);
});

async function blueskyFixture(value: Record<string, unknown>) {
	await fetch(fixture + '/__test/control', {
		method: 'POST',
		headers: { 'content-type': 'application/json' },
		body: JSON.stringify(value)
	});
}
async function newProject(page: import('@playwright/test').Page) {
	await page.goto('/compose/project');
	await page
		.getByRole('textbox', { name: 'Project name', exact: true })
		.fill('A wool scarf');
	const description = page.getByRole('textbox', {
		name: 'Project description'
	});
	await description.fill('Notes on the wool scarf');
	const share = page.getByRole('button', {
		name: 'Share to Bluesky',
		exact: true
	});
	return {
		description,
		share,
		badge: share.locator('.bluesky-selection-badge'),
		editor: page.getByRole('region', { name: 'Share to Bluesky' }),
		consent: page.getByRole('region', {
			name: 'Allow CraftSky to post to Bluesky?'
		}),
		caption: page.getByRole('textbox', { name: 'Bluesky caption' })
	};
}

test('project collections open from the toolbar and retain multiple selections', async ({
	page
}) => {
	await page.route('**/api/appview/v1/profiles/*/collections*', (route) =>
		route.fulfill({
			json: {
				items: [
					{ name: 'Knits', rkey: '3kabcde234567' },
					{ name: 'Gifts', rkey: '3kabcde234568' }
				]
			}
		})
	);
	const { description, share } = await newProject(page);
	const trigger = page.getByRole('button', {
		name: 'Collections',
		exact: true
	});
	await expect(share).toBeVisible();
	await trigger.click();
	const picker = page.getByRole('region', { name: 'Collections', exact: true });
	const name = picker.getByText('Knits', { exact: true });
	const checkbox = picker.getByLabel('Knits');
	await expect(name).toHaveCSS('font-weight', '400');
	const textBox = (await name.boundingBox())!;
	const checkBox = (await checkbox.boundingBox())!;
	expect(checkBox.x).toBeGreaterThan(textBox.x + textBox.width);
	expect(checkBox.y + checkBox.height / 2).toBeCloseTo(
		textBox.y + textBox.height / 2,
		0
	);
	await name.click();
	await expect(checkbox).toBeChecked();
	await picker.getByLabel('Gifts').check();
	await picker.getByRole('button', { name: 'Done' }).click();
	await expect(trigger).toHaveText('2');
	await expect(description).toHaveValue('Notes on the wool scarf');
	await trigger.click();
	await expect(picker.getByLabel('Knits')).toBeChecked();
	await picker.getByLabel('Gifts').uncheck();
	await page.goBack();
	await expect(trigger).toHaveText('1');
	await expect(trigger).toBeFocused();
});

test('an invalid pattern link is marked in the editor and blocks publishing', async ({
	page
}) => {
	await newProject(page);
	const craft = page.getByRole('combobox', { name: 'Primary craft required' });
	await craft.click();
	await page.getByRole('option', { name: 'Crochet', exact: true }).click();
	const pattern = page.getByRole('button', {
		name: 'Pattern details',
		exact: true
	});
	await pattern.click();
	const detail = page.getByRole('region', {
		name: 'Pattern details',
		exact: true
	});
	const link = detail.getByRole('textbox', { name: 'Link', exact: true });
	await link.fill('patterns.example/scarf');
	await expect(link).toHaveAttribute('aria-invalid', 'true');
	await expect(link).toHaveAccessibleDescription(/Enter a full link/);
	await page.goBack();
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect(
		page.getByRole('alert').filter({ hasText: 'Check the link in pattern 1.' })
	).toBeVisible();
	await expect(pattern).toBeFocused();
	await pattern.click();
	await expect(link).toHaveAttribute('aria-invalid', 'true');
	await link.fill('');
	await expect(link).not.toHaveAttribute('aria-invalid');
	await link.fill('https://patterns.example/scarf');
	await expect(link).not.toHaveAttribute('aria-invalid');
});

test('Bluesky project caption is independent, reviewed with sponsorship, and sent with byte-based facets', async ({
	page
}) => {
	await blueskyFixture({ blueskyGranted: true });
	const project = await newProject(page);
	await expect(project.share).toHaveAttribute('aria-pressed', 'false');
	await expect(project.badge).toHaveCount(0);
	await project.share.click();
	await expect(project.caption).toHaveValue('Notes on the wool scarf');
	await expect(project.editor.getByText('A wool scarf')).toBeVisible();
	await project.caption.fill('🧶'.repeat(301));
	await expect(
		project.editor.getByRole('button', { name: 'Use this caption' })
	).toBeDisabled();
	const caption =
		'  🧶 https://example.com https://example.com/%ZZ https://[  ';
	await project.caption.fill(caption);
	await project.editor
		.getByRole('button', { name: 'Use this caption' })
		.click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'true');
	await expect(project.badge.locator('svg')).toBeVisible();
	await expect(project.badge.locator('svg')).toHaveCSS('width', '12px');
	await expect(project.badge).toHaveCSS('width', '16px');
	await expect(project.badge).toHaveCSS('height', '16px');
	await expect(project.badge).toHaveAttribute('aria-hidden', 'true');
	let repeatedGrantChecks = 0;
	await page.route('**/api/appview/v1/projects/bluesky/status', (route) => {
		repeatedGrantChecks++;
		return route.fulfill({ status: 503 });
	});
	await project.description.fill('Edited only on CraftSky');
	await page.getByRole('button', { name: 'Sponsored options' }).click();
	await page.getByRole('switch', { name: 'Sponsored content' }).check();
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect(
		project.editor.getByText('Sponsored', { exact: true })
	).toBeVisible();
	await expect(project.caption).toHaveValue(caption);
	await page.keyboard.press('Escape');
	await expect(project.editor).not.toBeVisible();
	await expect(project.share).toHaveAttribute('aria-pressed', 'true');
	await expect(project.badge).toBeVisible();
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect(project.editor).toBeVisible();
	await project.editor
		.getByRole('button', { name: 'Use this caption' })
		.click();
	await expect(project.editor).not.toBeVisible();
	expect(repeatedGrantChecks).toBe(0);
	const sent = page.waitForRequest(
		(request) =>
			new URL(request.url()).pathname === '/api/appview/v1/posts' &&
			request.method() === 'POST'
	);
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	expect((await sent).postDataJSON()).toMatchObject({
		text: 'Edited only on CraftSky',
		blueskyCrossPost: {
			text: `Sponsored\n\n${caption.trim()}`,
			facets: [{ index: { byteStart: 16, byteEnd: 35 } }]
		}
	});
	await expect(page).toHaveURL(/\/posts\/did%3Aplc%3Aalice\/created-/);
	await expect(page.getByText('Posted to CraftSky and Bluesky.')).toBeVisible();
	await expect(page.getByRole('link', { name: 'View on Bluesky' })).toHaveCount(
		0
	);
});

test('Bluesky caption suggests mentions and hashtags and publishes their final UTF-8 ranges', async ({
	page
}) => {
	await blueskyFixture({ blueskyGranted: true });
	const requests: { account: string; value: string | null }[] = [];
	await page.route('**/api/appview/v1/facets/mentions?*', (route) => {
		const request = route.request();
		requests.push({
			account: request.headers()['x-craftsky-account-id'],
			value: new URL(request.url()).searchParams.get('q')
		});
		return route.fulfill({
			json: {
				items: [
					{ did: 'did:plc:bob', handle: 'bob.test', displayName: 'Bob Maker' }
				]
			}
		});
	});
	await page.route('**/api/appview/v1/facets/mentions/resolve?*', (route) => {
		const request = route.request();
		requests.push({
			account: request.headers()['x-craftsky-account-id'],
			value: new URL(request.url()).searchParams.get('handle')
		});
		return route.fulfill({ json: { did: 'did:plc:bob' } });
	});
	await page.route('**/api/appview/v1/facets/hashtags?*', (route) =>
		route.fulfill({ json: { items: [{ tag: 'knitting', postCount: 12 }] } })
	);
	const project = await newProject(page);
	await page.getByRole('button', { name: 'Sponsored options' }).click();
	await page.getByRole('switch', { name: 'Sponsored content' }).check();
	await project.share.click();
	await project.caption.fill('  🧶 Thanks @bo');
	const accounts = project.editor.getByRole('listbox', {
		name: 'Account suggestions'
	});
	await expect(
		accounts.getByRole('option', { name: /Bob Maker/ })
	).toBeVisible();
	await project.caption.press('Enter');
	await expect(project.caption).toHaveValue('  🧶 Thanks @bob.test ');
	await project.caption.pressSequentially('#kni');
	const hashtags = project.editor.getByRole('listbox', {
		name: 'Hashtag suggestions'
	});
	await expect(hashtags).toBeVisible();
	await project.caption.press('Escape');
	await expect(hashtags).toBeHidden();
	await expect(project.caption).toBeFocused();
	await project.caption.pressSequentially('t');
	await hashtags.getByRole('option', { name: '#knitting 12 posts' }).click();
	await expect(project.caption).toHaveValue('  🧶 Thanks @bob.test #knitting ');
	await project.caption.pressSequentially('https://example.com  ');
	const paint = project.editor.locator('.facet-text-paint span');
	for (const text of ['@bob.test', '#knitting', 'https://example.com']) {
		await expect(paint.filter({ hasText: text })).toHaveAttribute(
			'style',
			'color: var(--primary);'
		);
	}
	await project.editor
		.getByRole('button', { name: 'Use this caption' })
		.click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'true');
	const sent = page.waitForRequest(
		(request) =>
			new URL(request.url()).pathname === '/api/appview/v1/posts' &&
			request.method() === 'POST'
	);
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	const payload = (await sent).postDataJSON();
	expect(payload.text).toBe('Notes on the wool scarf');
	expect(payload.blueskyCrossPost).toEqual({
		text: 'Sponsored\n\n🧶 Thanks @bob.test #knitting https://example.com',
		facets: [
			{
				index: { byteStart: 23, byteEnd: 32 },
				features: [
					{ $type: 'app.bsky.richtext.facet#mention', did: 'did:plc:bob' }
				]
			},
			{
				index: { byteStart: 33, byteEnd: 42 },
				features: [{ $type: 'app.bsky.richtext.facet#tag', tag: 'knitting' }]
			},
			{
				index: { byteStart: 43, byteEnd: 62 },
				features: [
					{ $type: 'app.bsky.richtext.facet#link', uri: 'https://example.com/' }
				]
			}
		]
	});
	expect(requests).toEqual([
		{ account: account.id, value: 'bo' },
		{ account: account.id, value: 'bob.test' }
	]);
});

test('Bluesky editor uses the compact composer viewport and restores focus on Back', async ({
	page
}) => {
	await page.setViewportSize({ width: 390, height: 844 });
	const project = await newProject(page);
	await project.share.focus();
	await page.keyboard.press('Enter');
	await expect(project.editor).toBeVisible();
	expect(await project.editor.boundingBox()).toMatchObject({
		x: 0,
		y: 0,
		width: 390,
		height: 844
	});
	await expect(
		project.editor.getByRole('button', { name: 'Back to project' })
	).toBeFocused();
	await expect(project.editor.getByText('23 of 300 characters')).toBeVisible();
	await project.editor.screenshot({
		path: test.info().outputPath('bluesky-editor-compact.png')
	});
	await project.caption.focus();
	await page.evaluate(() => {
		const viewport = window.visualViewport!;
		Object.defineProperty(viewport, 'height', {
			configurable: true,
			value: 520
		});
		viewport.dispatchEvent(new Event('resize'));
	});
	const done = project.editor.getByRole('button', {
		name: 'Done',
		exact: true
	});
	await expect(done).toBeVisible();
	const action = (await done.boundingBox())!;
	expect(action.y + action.height).toBeLessThanOrEqual(520);
	await page.goBack();
	await expect(project.editor).not.toBeVisible();
	await expect(page).toHaveURL(/\/compose\/project$/);
	await expect(project.share).toBeFocused();
	await expect(project.description).toHaveValue('Notes on the wool scarf');
});

test('Bluesky editor shares the wide Pattern and craft details page and returns with Escape', async ({
	page
}) => {
	const project = await newProject(page);
	const craftSelect = page.getByRole('combobox', {
		name: 'Primary craft required',
		exact: true
	});
	await craftSelect.click();
	await page.getByRole('option', { name: 'Crochet', exact: true }).click();
	const pattern = page.getByRole('button', {
		name: 'Pattern details',
		exact: true
	});
	const craft = page.getByRole('button', {
		name: 'Crochet details',
		exact: true
	});
	await pattern.click();
	const patternPage = page.getByRole('region', {
		name: 'Pattern details',
		exact: true
	});
	await expect(patternPage).toBeVisible();
	const layout = await patternPage.boundingBox();
	const header = await patternPage.locator('header').boundingBox();
	await page.goBack();
	await expect(pattern).toBeFocused();
	await craft.click();
	const craftPage = page.getByRole('region', {
		name: 'Crochet details',
		exact: true
	});
	await expect(craftPage).toBeVisible();
	expect(await craftPage.boundingBox()).toEqual(layout);
	await page.goBack();
	await expect(craft).toBeFocused();
	await project.share.click();
	await expect(project.editor).toBeVisible();
	expect(await project.editor.boundingBox()).toEqual(layout);
	expect(await project.editor.locator('header').boundingBox()).toEqual(header);
	await expect(
		page.getByRole('dialog', { name: 'Share to Bluesky' })
	).toHaveCount(0);
	await expect(project.description).not.toBeVisible();
	await project.caption.focus();
	await page.keyboard.press('Escape');
	await expect(project.editor).not.toBeVisible();
	await expect(project.share).toBeFocused();
	await expect(project.description).toHaveValue('Notes on the wool scarf');
});

test('Bluesky removal retains a reviewed caption when the current edit exceeds the limit', async ({
	page
}) => {
	await blueskyFixture({ blueskyGranted: true });
	const project = await newProject(page);
	await project.share.click();
	await project.caption.fill('  A reviewed caption  ');
	await project.editor
		.getByRole('button', { name: 'Use this caption' })
		.click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'true');
	await project.share.click();
	await project.caption.fill('🧶'.repeat(301));
	await expect(
		project.editor.getByRole('button', { name: 'Use this caption' })
	).toBeDisabled();
	await expect(
		project.editor.getByText(
			'Use at most 300 characters and 3,000 UTF-8 bytes.'
		)
	).toBeVisible();
	await project.editor.getByRole('button', { name: 'Remove Bluesky' }).click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'false');
	await expect(project.badge).toHaveCount(0);
	await project.share.click();
	await expect(project.caption).toHaveValue('  A reviewed caption  ');
});

for (const coverBytes of [1_000_000, 1_000_001]) {
	test(
		'Bluesky card preview follows the thumbnail limit for ' +
			coverBytes +
			' bytes',
		async ({ page }) => {
			await page.addInitScript((coverBytes) => {
				const encode = HTMLCanvasElement.prototype.toBlob;
				HTMLCanvasElement.prototype.toBlob = function (
					callback,
					type,
					quality
				) {
					encode.call(
						this,
						(blob) => {
							callback(
								blob?.type === 'image/jpeg' && blob.size < coverBytes
									? new Blob([blob, new Uint8Array(coverBytes - blob.size)], {
											type: blob.type
										})
									: blob
							);
						},
						type,
						quality
					);
				};
			}, coverBytes);
			const project = await newProject(page);
			await page
				.locator('input[type=file][multiple]')
				.setInputFiles(resolve('static/app-icon.png'));
			const photos = page.getByRole('region', {
				name: 'Photo details',
				exact: true
			});
			await expect(photos).toBeVisible();
			await photos
				.getByRole('textbox', { name: 'Image description' })
				.fill('A folded scarf');
			await photos.getByRole('button', { name: 'Back to post' }).click();
			await project.share.click();
			const card = project.editor.getByRole('group', {
				name: 'Project card preview'
			});
			const title = card.getByText('A wool scarf');
			const description = card.getByText('Notes on the wool scarf');
			const label = card.getByRole('heading', { name: 'Project card preview' });
			const domain = card.getByText('app.craftsky.social');
			await expect(title).toBeVisible();
			await expect(description).toBeVisible();
			await expect(label).toHaveCSS('font-size', '14px');
			await expect(label).toHaveCSS('margin-bottom', '8px');
			await expect(title).toHaveCSS('font-size', '16px');
			await expect(title).toHaveCSS('-webkit-line-clamp', '2');
			await expect(description).toHaveCSS('font-size', '14px');
			await expect(description).toHaveCSS('-webkit-line-clamp', '3');
			await expect(domain).toHaveCSS('font-size', '12px');
			if (coverBytes <= 1_000_000) {
				const cover = card.getByRole('img', { name: 'A folded scarf' });
				await expect(cover).toHaveCSS('aspect-ratio', '2 / 1');
				await expect(cover).toHaveCSS('object-fit', 'cover');
				expect((await cover.boundingBox())!.width).toBeCloseTo(
					(await card.boundingBox())!.width - 2
				);
				await project.editor.screenshot({
					path: test.info().outputPath('bluesky-editor-wide.png')
				});
				await page.setViewportSize({ width: 402, height: 874 });
				await project.editor.screenshot({
					path: test.info().outputPath('bluesky-editor-compact-cover.png')
				});
			} else {
				await expect(card.locator('img')).toHaveCount(0);
				expect(
					(await title.boundingBox())!.y - ((await label.boundingBox())!.y + 20)
				).toBeCloseTo(21);
			}
		}
	);
}

test('Bluesky selection clears on scheduling and saved drafts reopen with only the caption', async ({
	page
}) => {
	await blueskyFixture({ blueskyGranted: true });
	const project = await newProject(page);
	await project.share.click();
	await project.caption.fill('A caption to keep');
	await project.editor
		.getByRole('button', { name: 'Use this caption' })
		.click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'true');
	await expect(project.badge).toBeVisible();
	await page.getByRole('button', { name: 'When', exact: true }).click();
	await page.getByRole('menuitemradio', { name: 'Schedule for later' }).click();
	const future = new Date(Date.now() + 60 * 60 * 1000);
	future.setMinutes(future.getMinutes() - future.getTimezoneOffset());
	await page
		.getByLabel('Publish date and time')
		.fill(future.toISOString().slice(0, 16));
	await page.getByRole('button', { name: 'Set time' }).click();
	await expect(project.share).toHaveCount(0);
	await expect(project.badge).toHaveCount(0);
	await page.getByRole('button', { name: 'When', exact: true }).click();
	await page.getByRole('menuitemradio', { name: 'Now', exact: true }).click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'false');
	await expect(project.badge).toHaveCount(0);
	await project.share.click();
	await project.editor
		.getByRole('button', { name: 'Use this caption' })
		.click();
	await expect(project.badge).toBeVisible();
	await page.getByRole('button', { name: 'Save draft', exact: true }).click();
	await expect(project.description).toBeHidden();
	await page.goto('/drafts');
	await page.locator('a.draft-main').first().click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'false');
	await expect(project.badge).toHaveCount(0);
	await project.share.click();
	await expect(project.caption).toHaveValue('A caption to keep');
});

for (const consent of ['approved', 'denied'] as const) {
	test(`Bluesky ${consent} consent returns to the prepared project and awaits explicit Post`, async ({
		page
	}) => {
		await blueskyFixture({
			blueskyDenial: consent === 'denied',
			blueskyOutcome: { status: 'failed', reason: 'provider_rejected' }
		});
		const project = await newProject(page);
		await project.share.click();
		await project.caption.fill('Prepared before consent');
		await project.editor
			.getByRole('button', { name: 'Use this caption' })
			.click();
		await expect(project.consent.getByRole('heading')).toBeFocused();
		await expect(project.caption).not.toBeVisible();
		await project.consent
			.getByRole('button', { name: 'Continue to authorization' })
			.click();
		await expect(page).toHaveURL(new RegExp(`blueskyConsent=${consent}$`));
		await expect(project.description).toHaveValue('Notes on the wool scarf');
		await expect(project.share).toHaveAttribute(
			'aria-pressed',
			String(consent === 'approved')
		);
		await project.share.click();
		await expect(project.caption).toHaveValue('Prepared before consent');
		await project.editor
			.getByRole('button', { name: 'Back to project' })
			.click();
		const sent = page.waitForRequest(
			(request) =>
				new URL(request.url()).pathname === '/api/appview/v1/posts' &&
				request.method() === 'POST'
		);
		await page.getByRole('button', { name: 'Post', exact: true }).click();
		const payload = (await sent).postDataJSON();
		if (consent === 'approved') {
			expect(payload.blueskyCrossPost).toEqual({
				text: 'Prepared before consent'
			});
			await expect(
				page.getByText('Posted to CraftSky. The Bluesky post failed.')
			).toBeVisible();
		} else {
			expect(payload).not.toHaveProperty('blueskyCrossPost');
			await expect(
				page.getByText('Your post has been published.')
			).toBeVisible();
		}
	});
}

for (const source of ['new project', 'saved draft'] as const) {
	test(`Bluesky consent opens directly from a ${source} and Browser Back restores the caption`, async ({
		page
	}) => {
		await page.route(
			'http://localhost:19847/__test/oauth-provider/*',
			(route) =>
				route.fulfill({
					contentType: 'text/html',
					body: '<h1>Provider consent</h1>'
				})
		);
		const project = await newProject(page);
		if (source === 'saved draft') {
			await page
				.getByRole('button', { name: 'Save draft', exact: true })
				.click();
			await expect(project.description).toBeHidden();
			await page.goto('/drafts');
			await page.locator('a.draft-main').first().click();
			await expect(project.description).toHaveValue('Notes on the wool scarf');
		}
		await project.share.click();
		await project.caption.fill('Prepared before dismissal');
		await project.editor
			.getByRole('button', { name: 'Use this caption' })
			.click();
		const leaveBlocked = await page.evaluate(
			() =>
				!window.dispatchEvent(new Event('beforeunload', { cancelable: true }))
		);
		expect(leaveBlocked).toBe(true);
		const dialogs: string[] = [];
		page.on('dialog', async (dialog) => {
			dialogs.push(dialog.type());
			await dialog.dismiss();
		});
		const authStart = page.waitForResponse('**/api/auth/start');
		await project.consent
			.getByRole('button', { name: 'Continue to authorization' })
			.click();
		expect((await authStart).status()).toBe(200);
		const provider = page.getByRole('heading', { name: 'Provider consent' });
		await expect
			.poll(
				async () =>
					dialogs[0] ?? ((await provider.isVisible()) ? 'provider' : '')
			)
			.toBe('provider');
		await page.goBack();
		await expect(page).toHaveURL(/\/compose\?draft=.*&blueskyConsent=denied$/);
		await expect(project.share).toHaveAttribute('aria-pressed', 'false');
		await project.share.click();
		await expect(project.caption).toHaveValue('Prepared before dismissal');
	});
}

test('Bluesky consent explains when browser storage blocks an accepted authorization start', async ({
	page
}) => {
	await page.addInitScript(() => {
		const setItem = Storage.prototype.setItem;
		Storage.prototype.setItem = function (key, value) {
			if (
				this === sessionStorage &&
				key.startsWith('craftsky-bluesky-consent:')
			)
				throw new DOMException(
					'Fixture rejected the return binding',
					'QuotaExceededError'
				);
			setItem.call(this, key, value);
		};
	});
	let providerVisits = 0;
	await page.route(
		'http://localhost:19847/__test/oauth-provider/*',
		(route) => {
			providerVisits++;
			return route.fulfill({ body: 'Provider consent' });
		}
	);
	const project = await newProject(page);
	await project.share.click();
	await project.caption.fill('Prepared before storage was blocked');
	await project.editor
		.getByRole('button', { name: 'Use this caption' })
		.click();
	const authStart = page.waitForResponse('**/api/auth/start');
	const proceed = project.consent.getByRole('button', {
		name: 'Continue to authorization'
	});
	await proceed.click();
	expect((await authStart).status()).toBe(200);
	await expect(project.consent.getByRole('alert')).toHaveText(
		'This browser could not save the authorization return. Check your browser storage and try again.'
	);
	expect(providerVisits).toBe(0);
	await expect(proceed).toBeEnabled();
	await project.consent
		.getByRole('button', { name: 'Keep CraftSky only' })
		.click();
	await expect(project.share).toHaveAttribute('aria-pressed', 'false');
	await project.share.click();
	await expect(project.caption).toHaveValue(
		'Prepared before storage was blocked'
	);
});

test('Bluesky project update publishes a new snapshot and accepts a card-only caption', async ({
	page
}) => {
	await blueskyFixture({ blueskyGranted: true });
	const previousUri = `at://${account.did}/social.craftsky.feed.post/first`;
	const update = { makeUri: previousUri, previousUri };
	const craftType = 'social.craftsky.feed.defs#knitting';
	await page.route(
		'**/api/appview/v1/posts/*/first/project-update-source',
		(route) =>
			route.fulfill({
				json: {
					source: {
						postRef: { did: account.did, rkey: 'first', uri: previousUri },
						makeUri: previousUri,
						craftType,
						displayName: 'Original scarf',
						publishedAt: '2026-12-11T12:00:00Z'
					},
					project: {
						common: {
							craftType,
							title: 'Original scarf',
							status: 'social.craftsky.feed.defs#wip'
						}
					},
					update
				}
			})
	);
	await page.goto(
		`/compose/project?updateDid=${encodeURIComponent(account.did)}&updateRkey=first`
	);
	await expect(
		page.getByRole('heading', { name: 'Project update' })
	).toBeVisible();
	await page
		.getByRole('textbox', { name: 'Project description' })
		.fill('Finished the scarf');
	await page
		.getByRole('button', { name: 'Share to Bluesky', exact: true })
		.click();
	await expect(
		page.getByRole('group', { name: 'Project card preview' })
	).toContainText('Original scarf');
	await page.getByRole('textbox', { name: 'Bluesky caption' }).fill('');
	await page.getByRole('button', { name: 'Use this caption' }).click();
	const sent = page.waitForRequest(
		(request) =>
			new URL(request.url()).pathname === '/api/appview/v1/posts' &&
			request.method() === 'POST'
	);
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	expect((await sent).postDataJSON()).toMatchObject({
		projectUpdateSource: update,
		blueskyCrossPost: { text: '' }
	});
	await expect(page).toHaveURL(/\/posts\/did%3Aplc%3Aalice\/created-/);
	await expect(page.getByText('Posted to CraftSky and Bluesky.')).toBeVisible();
});

for (const nextRead of ['indexed', 'forbidden'] as const) {
	test(`Bluesky publication bridges an unindexed owner detail and honors a subsequent ${nextRead} read`, async ({
		page
	}) => {
		await blueskyFixture({ blueskyGranted: true });
		let read: 'pending' | typeof nextRead = 'pending';
		await page.route('**/api/appview/v1/posts/*/created-*', async (route) => {
			if (read === 'pending')
				return route.fulfill({
					status: 404,
					json: { error: 'post_not_found', message: 'Post is not indexed yet' }
				});
			if (read === 'forbidden')
				return route.fulfill({
					status: 403,
					json: { error: 'forbidden', message: 'Post is restricted' }
				});
			const response = await route.fetch();
			return route.fulfill({
				response,
				json: { ...(await response.json()), text: 'Indexed scarf details' }
			});
		});
		const project = await newProject(page);
		await project.share.click();
		await project.editor
			.getByRole('button', { name: 'Use this caption' })
			.click();
		await expect(project.share).toHaveAttribute('aria-pressed', 'true');
		await page.getByRole('button', { name: 'Post', exact: true }).click();
		await expect(page).toHaveURL(/\/posts\/did%3Aplc%3Aalice\/created-/);
		await expect(
			page.getByText('Notes on the wool scarf', { exact: true })
		).toBeVisible();
		await expect(
			page.getByText('Posted to CraftSky and Bluesky.')
		).toBeVisible();
		read = nextRead;
		await page.locator('[aria-label="Comment order: Oldest"]').click();
		await page.getByRole('button', { name: 'Newest', exact: true }).click();
		await expect(
			page.getByText('Notes on the wool scarf', { exact: true })
		).toHaveCount(0);
		if (nextRead === 'indexed') {
			await expect(
				page.getByText('Indexed scarf details', { exact: true })
			).toBeVisible();
		} else {
			await expect(page.getByRole('alert')).toBeVisible();
			read = 'pending';
			await page.locator('[aria-label="Comment order: Newest"]').click();
			await page.getByRole('button', { name: 'Oldest', exact: true }).click();
			await expect(page.getByRole('alert')).toBeVisible();
			await expect(
				page.getByText('Notes on the wool scarf', { exact: true })
			).toHaveCount(0);
			const detail = page.url();
			await page
				.getByRole('link', { name: 'Settings', exact: true })
				.filter({ visible: true })
				.first()
				.click();
			await page.getByRole('button', { name: 'Sign out', exact: true }).click();
			await page
				.getByRole('dialog', { name: 'Sign out?', exact: true })
				.getByRole('button', { name: 'Sign out', exact: true })
				.click();
			await expect(page).not.toHaveURL(/\/settings/);
			await page.goto(detail);
			await expect(
				page.getByText('Notes on the wool scarf', { exact: true })
			).toHaveCount(0);
		}
	});
}
