import { test, expect } from '@playwright/test';
const account = {
	id: '0c10030a-6208-43c2-8048-d3edcc609271',
	did: 'did:plc:alice',
	handle: 'alice.test',
	token: Buffer.alloc(32, 1).toString('base64url')
};
test.beforeEach(async ({ context, page }) => {
	await fetch('http://127.0.0.1:19847/__test/reset');
	await page.route('**/api/service-status', (route) =>
		route.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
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
import { readFile } from 'node:fs/promises';
test('maker previews, saves and downloads their collection card', async ({
	page
}) => {
	const make = '3kabcde234566';
	const makeUri = 'at://' + account.did + '/social.craftsky.feed.post/' + make;
	const media = {
		source: makeUri,
		image: {
			cid: 'photo',
			thumb: '/app-icon.png',
			fullsize:
				'https://cdn.bsky.app/img/feed_fullsize/plain/did:plc:alice/photo@jpeg',
			alt: 'Wool'
		}
	};
	const id = { did: account.did, rkey: '3kabcde234567', cid: 'revision' };
	let record: unknown;
	const attempts: { payload: unknown; key: string | undefined }[] = [];
	await page.route('**/api/*-share-*', (route) =>
		route.fulfill({ path: 'static/app-icon.png' })
	);
	await page.route('**/api/appview/v1/profiles/*/collections*', (route) =>
		route.fulfill({ json: { items: [] } })
	);
	await page.route(
		'**/api/appview/v1/profiles/me/project-suggestions*',
		(route) =>
			route.fulfill({
				json: {
					items: [
						...(new URL(route.request().url()).searchParams.get('q')
							? []
							: [
									{
										makeUri: makeUri + '2',
										displayName: 'Scarf',
										craftType: 'social.craftsky.feed.defs#crochet',
										choices: [
											media,
											{
												...media,
												image: {
													...media.image,
													cid: 'second',
													alt: 'Scarf detail'
												}
											}
										]
									}
								]),
						{
							makeUri,
							displayName: 'Jumper',
							craftType: 'social.craftsky.feed.defs#knitting',
							choices: [media]
						}
					]
				}
			})
	);
	let finishSave!: () => void;
	const saving = new Promise<void>((resolve) => {
		finishSave = resolve;
	});
	await page.route('**/api/appview/v1/collections', async (route) => {
		record = route.request().postDataJSON();
		attempts.push({
			payload: record,
			key: route.request().headers()['idempotency-key']
		});
		await saving;
		if (attempts.length === 1)
			return route.fulfill({
				status: 202,
				headers: { 'retry-after': '1' },
				json: { status: 'ambiguous' }
			});
		return route.fulfill({ json: id });
	});
	await page.route('**/api/appview/v1/collections/*/*', (route) =>
		route.fulfill({
			json: {
				...id,
				name: 'Woollens',
				description: 'Warm layers',
				record,
				count: 1,
				items: [
					{
						makeUri,
						postUri: makeUri,
						media,
						choices: [media],
						title: 'Jumper'
					}
				]
			}
		})
	);
	await page.goto('/profiles/alice.test');
	const button = (name: string) =>
		page.getByRole('button', { name, exact: true });
	const create = page.getByRole('button', { name: /New collection/ });
	await create.click();
	await expect(page).toHaveURL(/\/compose\/collection$/);
	await expect(page.locator('dialog[open]')).toHaveCount(0);
	await expect(button('Close editor')).toHaveCSS('border-top-width', '0px');
	const project = page.getByRole('checkbox', { name: /Jumper/ });
	await expect(project).toHaveCount(0);
	await button('Projects').click();
	const scarf = page.getByRole('checkbox', { name: 'Scarf' });
	const list = page.getByRole('region', { name: 'Projects' });
	await expect(list.getByRole('checkbox').first()).toHaveAccessibleName(
		'Scarf'
	);
	await expect(list.getByText('Knitting', { exact: true })).toHaveCount(1);
	await button('Knitting').click();
	await expect(scarf).toHaveCount(0);
	await button('Knitting').click();
	await expect(scarf).toBeVisible();
	await project.check();
	await project.focus();
	await expect(project).toHaveCSS('box-shadow', 'none');
	await expect(project).toHaveCSS('outline-style', 'none');
	await expect(list.getByText('Jumper', { exact: true })).toHaveCount(1);
	await expect(list.getByRole('checkbox').first()).toHaveAccessibleName(
		'Jumper'
	);
	await scarf.check();
	const wide = page.viewportSize()!;
	await page.setViewportSize({ width: 375, height: 667 });
	const handle = button('Reorder Scarf');
	await expect(handle).toBeInViewport();
	await handle.dragTo(button('Reorder Jumper'), {
		targetPosition: { x: 20, y: 5 }
	});
	await expect(list.getByRole('checkbox').first()).toHaveAccessibleName(
		'Scarf'
	);
	await handle.press('ArrowDown');
	await expect(list.getByRole('checkbox').first()).toHaveAccessibleName(
		'Jumper'
	);
	await handle.press('ArrowUp');
	await expect(list.getByRole('checkbox').first()).toHaveAccessibleName(
		'Scarf'
	);
	await list.getByRole('button', { name: /Scarf.*Choose photo/ }).click();
	await expect(button('Use for cover')).toHaveCount(0);
	await expect(list.getByText('Choose photo')).toHaveCount(1);
	await expect(button('Photo 1 of 2')).toHaveAttribute('aria-pressed', 'true');
	await button('Photo 2 of 2').click();
	await expect(button('Photo 2 of 2')).toHaveAttribute('aria-pressed', 'true');
	await expect(button('Use automatic photo')).toHaveCount(0);
	await button('Photo 1 of 2').click();
	await expect(button('Photo 1 of 2')).toHaveAttribute('aria-pressed', 'true');
	expect(await list.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(
		true
	);
	await page.setViewportSize(wide);
	await scarf.uncheck();
	await scarf.focus();
	await expect(scarf).toHaveCSS('box-shadow', 'none');
	await scarf.press('Space');
	await expect(scarf).toBeChecked();
	await expect(scarf).toHaveCSS('outline-offset', '3px');
	await scarf.press('Space');
	await expect(scarf).not.toBeChecked();
	await page.keyboard.press('Escape');
	await expect(page.getByText('1 project selected')).toBeVisible();
	await page.keyboard.press('Escape');
	await button('Keep editing').click();
	await button('Projects').click();
	await expect(project).toBeChecked();
	await page.goBack();
	await expect(button('Projects')).toBeFocused();
	await button('Projects').click();
	await project.uncheck();
	await button('Done').click();
	await button('Close editor').click();
	await expect(create).toBeVisible();
	await create.click();
	await button('Projects').click();
	await project.check();
	await button('Back to collection').click();
	await button('Close editor').click();
	await button('Discard').click();
	expect(attempts).toHaveLength(0);
	await create.click();
	await page
		.getByRole('textbox', { name: 'Name', exact: true })
		.fill('Woollens');
	const editor = page.getByRole('region', { name: 'New collection' });
	const explanation = page.getByText(/A collection groups your projects/);
	await expect(explanation).toBeVisible();
	await expect(
		editor.getByRole('textbox', { name: 'Name', exact: true })
	).toHaveAttribute('required', '');
	await expect(editor.getByText('8/50', { exact: true })).toBeVisible();
	await expect(editor.getByText('0/500', { exact: true })).toBeVisible();
	await expect(button('Save collection')).toBeDisabled();
	const desktop = page.viewportSize()!;
	await page.setViewportSize({ width: 375, height: 667 });
	const description = editor.getByRole('textbox', {
		name: 'Description',
		exact: true
	});
	await expect(description).toHaveCSS('transform', 'matrix(1, 0, 0, 1, 3, 3)');
	await description.fill('Made by hand');
	await expect(description).toHaveCSS('transform', 'matrix(1, 0, 0, 1, 0, 0)');
	await expect(editor.getByText('12/500', { exact: true })).toBeVisible();
	await expect(button('Save collection')).toBeInViewport();
	expect(await editor.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(
		true
	);
	await button('Projects').click();
	await expect(button('Done')).toBeInViewport();
	await expect(button('Save collection')).toBeHidden();
	const picker = page.getByRole('region', { name: 'Projects' });
	expect(await picker.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(
		true
	);
	const search = picker.getByRole('searchbox');
	await expect(search).toHaveAttribute('placeholder', 'Find your projects');
	await expect(
		picker.getByRole('button', { name: 'Search', exact: true })
	).toHaveCount(0);
	await expect(search).toHaveCSS('border-top-width', '0px');
	await search.fill('Jumper');
	await expect(search).toHaveCSS('box-shadow', 'none');
	const results = page.waitForResponse('**/profiles/me/project-suggestions*');
	await search.press('Enter');
	await results;
	await expect(scarf).toHaveCount(0);
	await project.check();
	const clear = button('Clear search');
	const circle = await clear.locator('.clear-circle').boundingBox();
	const cross = await clear.locator('svg').boundingBox();
	expect(cross).toMatchObject({ width: 14, height: 14 });
	expect(cross!.x + cross!.width / 2).toBeCloseTo(
		circle!.x + circle!.width / 2
	);
	expect(cross!.y + cross!.height / 2).toBeCloseTo(
		circle!.y + circle!.height / 2
	);
	await clear.click();
	await expect(search).toHaveValue('');
	await expect(search).toBeFocused();
	await expect(button('Clear search')).toHaveCount(0);
	await expect(scarf).toBeVisible();
	await expect(project).toBeChecked();
	await button('Done').click();
	await expect(editor.getByText('1 project selected')).toBeVisible();
	await expect(editor.locator('img')).toHaveCount(0);
	await button('Preview').click();
	await expect(editor.getByRole('img', { name: 'Wool' })).toBeVisible();
	await expect(explanation).toHaveCount(0);
	await expect(button('Back to editing')).toBeVisible();
	await expect(editor.getByText('Made by hand')).toBeVisible();
	await page.setViewportSize(desktop);
	await button('Save collection').click();
	await expect(button('Saving…')).toBeDisabled();
	await expect(editor.getByText('Saving…')).toHaveCount(1);
	finishSave();
	await expect(button('Retry same save')).toBeVisible();
	await expect(button('Back to editing')).toHaveCount(0);
	await button('Retry same save').click();
	await expect(page).toHaveURL(/collections\/3kabcde234567/);
	expect(attempts[0].key).toBeTruthy();
	expect(attempts[1]).toEqual(attempts[0]);
	expect(record).toMatchObject({ name: 'Woollens', items: [{ make }] });
	let release!: () => void;
	const blocked = new Promise<void>((resolve) => {
		release = resolve;
	});
	await page.route(
		'**/api/project-share-photo*',
		async (route) => {
			await blocked;
			await route.fulfill({ path: 'static/app-icon.png' });
		},
		{ times: 1 }
	);
	const action = button('Create a share image');
	await expect(action).toHaveCSS('border-top-width', '0px');
	const galleryBio = await page.getByText('Warm layers').boundingBox();
	const actionBox = await action.boundingBox();
	expect(actionBox!.y).toBeGreaterThanOrEqual(
		galleryBio!.y + galleryBio!.height
	);
	const loading = page.waitForRequest('**/api/project-share-photo*');
	await button('Create a share image').click();
	await loading;
	await button('Back to collection').click();
	await expect(button('Save')).toBeHidden();
	await page.evaluate(() => {
		Object.defineProperty(navigator, 'canShare', {
			configurable: true,
			value: ({ files }: ShareData) =>
				files?.length === 1 && files[0].type === 'image/png'
		});
		Object.defineProperty(navigator, 'share', {
			configurable: true,
			value: async ({ files }: ShareData) => {
				document.body.dataset.sharedFile = files?.[0].name;
			}
		});
	});
	release();
	await button('Create a share image').click();
	await expect(button('Share image')).toBeEnabled();
	await page.evaluate(() =>
		Object.defineProperty(navigator, 'clipboard', {
			configurable: true,
			value: {
				writeText: async (text: string) => {
					document.body.dataset.copiedLink = text;
				}
			}
		})
	);
	await button('Copy collection link').click();
	await expect(
		page.getByRole('status').filter({ hasText: 'Link copied.' })
	).toBeVisible();
	await button('Dismiss notification').click();
	await expect(page.locator('body')).toHaveAttribute(
		'data-copied-link',
		'https://app.craftsky.social/profiles/did%3Aplc%3Aalice/collections/3kabcde234567'
	);
	await button('Share image').click();
	await expect(page.locator('body')).toHaveAttribute(
		'data-shared-file',
		'Woollens.png'
	);
	const column = await page.locator('main').boundingBox();
	const share = await button('Share image').boundingBox();
	const save = await button('Save').boundingBox();
	expect(share!.x).toBeCloseTo(column!.x + 16, 0);
	expect(save!.x + save!.width).toBeCloseTo(column!.x + column!.width - 16, 0);
	await page.setViewportSize({ width: 375, height: 400 });
	await expect(page.locator('main')).toHaveCSS('width', '375px');
	const saveButton = await button('Save').boundingBox();
	const copyButton = await button('Copy collection link').boundingBox();
	expect(copyButton!.y + copyButton!.height).toBeCloseTo(392, 0);
	expect(saveButton!.y + saveButton!.height).toBeLessThan(copyButton!.y);
	await expect(button('Change projects')).toHaveCount(0);
	const thumbnail = page.getByRole('button', { name: /^Edit project 1,/ });
	const preview = page.getByRole('img', { name: 'Share card preview' });
	for (const control of [preview, thumbnail, button('Edit projects')]) {
		await expect(control).toHaveCSS('border-top-width', '0px');
	}
	await expect(thumbnail).toHaveCSS('width', '56px');
	await expect(thumbnail.locator('img')).toHaveCSS('width', '56px');
	await thumbnail.scrollIntoViewIfNeeded();
	await expect(thumbnail).toBeInViewport();
	expect(await button('Save').boundingBox()).toEqual(saveButton);
	await expect(button('Share image')).toBeInViewport();
	await page.setViewportSize({ width: 390, height: 844 });
	const card = await preview.boundingBox();
	expect(card!.width / card!.height).toBeCloseTo(4 / 5, 2);
	await button('Edit projects').click();
	await expect(
		page.getByRole('dialog', { name: 'Edit projects' })
	).toBeVisible();
	const sheet = await page
		.getByRole('dialog', { name: 'Edit projects' })
		.boundingBox();
	expect(sheet!.y + sheet!.height).toBeCloseTo(844, 0);
	await button('Done').click();
	await page.setViewportSize(desktop);
	await thumbnail.click();
	const editorSheet = page.getByRole('dialog', { name: 'Edit projects' });
	await expect(editorSheet).toBeVisible();
	const bounds = await editorSheet.boundingBox();
	const main = await page.locator('main').boundingBox();
	expect(bounds!.width).toBeCloseTo(main!.width, 0);
	expect(bounds!.y + bounds!.height).toBeCloseTo(desktop.height, 0);
	expect(bounds!.x + bounds!.width / 2).toBeCloseTo(
		main!.x + main!.width / 2,
		0
	);
	await expect(editorSheet.getByRole('button', { name: 'Cancel' })).toHaveCount(
		0
	);
	await page.keyboard.press('Escape');
	await expect(editorSheet).toBeHidden();
	await preview.click();
	await expect(page.getByRole('dialog')).toHaveCount(0);
	await expect(button('Enlarge preview')).toHaveCount(0);
	const downloading = page.waitForEvent('download');
	await button('Save').click();
	const download = await downloading;
	expect(download.suggestedFilename()).toBe('Woollens.png');
	const png = await readFile(await download.path());
	expect([png.readUInt32BE(16), png.readUInt32BE(20)]).toEqual([1080, 1350]);

	await page.evaluate(() => {
		Object.defineProperty(navigator, 'canShare', { value: () => false });
	});
	await button('Story · 9:16').click();
	await expect(button('Save')).toBeEnabled();
	await expect(button('Share image')).toHaveCount(0);
	await expect(button('Copy collection link')).toBeVisible();
	const onlySave = await button('Save').boundingBox();
	expect(onlySave!.width).toBeCloseTo(main!.width - 32, 0);
	const story = page.waitForEvent('download');
	await button('Save').click();
	const tall = await readFile(await (await story).path());
	expect([tall.readUInt32BE(16), tall.readUInt32BE(20)]).toEqual([1080, 1920]);
	const deliveries: string[] = [];
	page.on('download', (file) => deliveries.push(file.suggestedFilename()));
	await page.route('**/api/appview/v1/profiles/me', (route) =>
		route.fulfill({ json: { did: 'did:plc:bob', handle: 'bob.test' } })
	);
	await button('Save').click();
	await expect(page.getByText(/Could not verify or prepare/)).toBeVisible();
	await expect(button('Save')).toBeDisabled();
	await button('Back to collection').click();
	expect(deliveries).toEqual([]);

	await page.getByLabel('More collection actions').click();
	await expect(button('Report collection')).toHaveCount(0);
	await button('Edit collection').click();
	await expect(explanation).toHaveCount(0);
	const nameField = page.getByRole('textbox', { name: 'Name', exact: true });
	await expect(page).toHaveURL(
		/\/compose\/collection\/edit\?collection=3kabcde234567$/
	);
	await nameField.fill('Winter woollens');
	await page.route(
		'**/api/appview/v1/collections/*/*',
		(route) =>
			route.fulfill({
				status: 409,
				json: { error: 'pds_record_conflict', message: 'Changed' }
			}),
		{ times: 1 }
	);
	const warning = page.waitForEvent('dialog');
	const reload = page.evaluate(() => location.reload());
	const dialog = await warning;
	await dialog.dismiss();
	await reload;
	expect(dialog.type()).toBe('beforeunload');
	await expect(nameField).toHaveValue('Winter woollens');
	await button('Save collection').click();
	await button('Discard edits and reload').click();
	await expect(nameField).toHaveValue('Woollens');
	await button('Close editor').click();
	await page.getByLabel('More collection actions').click();
	await expect(button('Edit collection')).toBeVisible();
});

test('a project-linked composer restores the selected project on reload', async ({
	page
}) => {
	const post = '3kabcde234566';
	await page.route('**/api/appview/v1/profiles/*/collections*', (route) =>
		route.fulfill({
			json: {
				items: [],
				project: {
					makeUri: 'at://' + account.did + '/social.craftsky.feed.post/' + post,
					title: 'Jumper',
					choices: []
				}
			}
		})
	);
	await page.goto('/compose/collection?post=' + post);
	await expect(page.getByText('1 project selected')).toBeVisible();
	await page.reload();
	await expect(page.getByText('1 project selected')).toBeVisible();
	await page.getByRole('button', { name: 'Close editor' }).click();
	await expect(page).toHaveURL('/profile');
});

test('arranging loads all pages before enabling moves', async ({ page }) => {
	const items = Array.from({ length: 21 }, (_, i) => ({
		did: account.did,
		rkey: String(i),
		name: 'Gallery ' + i,
		count: 0
	}));
	await page.route('**/api/appview/v1/profiles/*/collections*', (route) =>
		route.fulfill({
			json: new URL(route.request().url()).searchParams.has('cursor')
				? { items: items.slice(20) }
				: { items: items.slice(0, 20), cursor: 'next' }
		})
	);
	await page.goto('/profiles/alice.test');
	await page.getByRole('button', { name: 'Arrange collections' }).click();
	await expect(
		page.getByRole('button', { name: 'Move Gallery 20 earlier' })
	).toBeEnabled();
	await expect(
		page.getByRole('button', { name: 'More collections' })
	).toHaveCount(0);
});

test('membership retry, post menu, cancellation and saving existing collections', async ({
	page
}) => {
	await fetch('http://127.0.0.1:19847/__test/control', {
		method: 'POST',
		headers: { 'content-type': 'application/json' },
		body: JSON.stringify({ visual: true })
	});
	let available = false;
	await page.route('**/api/appview/v1/profiles/*/collections*', (route) =>
		route.fulfill(
			available
				? {
						json: {
							project: {
								makeUri:
									'at://did:plc:alice/social.craftsky.feed.post/3kabcde234566'
							},
							items: [
								{
									name: 'Knits',
									contains: true,
									cid: 'revision',
									did: account.did,
									rkey: '3kabcde234567'
								}
							]
						}
					}
				: { status: 503, json: { error: 'unavailable' } }
		)
	);
	await page.goto('/posts/did%3Aplc%3Aalice/visual-cardigan');
	const retry = page.getByRole('button', { name: 'Retry loading collections' });
	await expect(retry).toBeVisible();
	available = true;
	await retry.click();
	await expect(
		page.getByRole('link', { name: 'Knits', exact: true })
	).toBeVisible();
	await expect(retry).toHaveCount(0);
	const action = page.getByRole('button', {
		name: 'Add to collections',
		exact: true
	});
	await expect(action).toBeHidden();
	const more = page.getByLabel('More post actions').first();
	await more.click();
	await action.click();
	const sheet = page.getByRole('dialog', { name: 'Add to collections' });
	await expect(sheet).toBeVisible();
	await expect(sheet.getByText('New collection')).toHaveCount(0);
	await expect(sheet.getByRole('checkbox', { name: 'Knits' })).toBeChecked();
	await sheet.getByText('Knits').click();
	await sheet.getByRole('button', { name: 'Cancel' }).click();
	await more.click();
	await action.click();
	await expect(sheet.getByRole('checkbox', { name: 'Knits' })).toBeChecked();
	const id = { did: account.did, rkey: '3kabcde234567' };
	const writes: unknown[] = [];
	await page.route('**/api/appview/v1/collections/*/*', (route) => {
		if (route.request().method() === 'PUT') {
			writes.push(route.request().postDataJSON());
			return route.fulfill({ json: { ...id, cid: 'next' } });
		}
		return route.fulfill({
			json: {
				...id,
				cid: 'revision',
				record: {
					name: 'Knits',
					items: [{ make: '3kabcde234566' }, { make: '3kabcde234568' }]
				}
			}
		});
	});
	await sheet.getByText('Knits').click();
	await sheet.getByRole('button', { name: 'Save' }).click();
	await expect(sheet).toBeHidden();
	expect(writes).toEqual([
		{ name: 'Knits', items: [{ make: '3kabcde234568' }] }
	]);
	await expect(page.getByRole('navigation', { name: 'Part of' })).toHaveCount(
		0
	);
});

test('publication recovery from a media-less update uses the original make', async ({
	page
}) => {
	await fetch('http://127.0.0.1:19847/__test/control', {
		method: 'POST',
		headers: { 'content-type': 'application/json' },
		body: JSON.stringify({ visual: true })
	});
	const make = '3kabcde234566';
	const requests: unknown[] = [];
	await page.route('**/api/appview/v1/profiles/*/collections*', (route) =>
		route.fulfill({
			json: {
				items: [],
				pending: [{ make, rkey: '3kabcde234567', state: 'retry' }]
			}
		})
	);
	await page.route('**/api/appview/v1/collections/*/*/publication', (route) => {
		requests.push(route.request().postDataJSON());
		return route.fulfill({ status: 204 });
	});
	await page.goto('/posts/did%3Aplc%3Aalice/visual-cardigan');
	await page.getByRole('button', { name: 'Retry addition' }).click();
	await page.getByRole('button', { name: 'Dismiss', exact: true }).click();
	await expect.poll(() => requests.length).toBe(2);
	expect(requests).toEqual([
		{ make, action: 'retry' },
		{ make, action: 'dismiss' }
	]);
});
