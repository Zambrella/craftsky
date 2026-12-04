import { expect, test } from '@playwright/test';

const origin = 'http://127.0.0.1:19846';
const owner = {
	id: '0c10030a-6208-43c2-8048-d3edcc609271',
	did: 'did:plc:alice',
	handle: 'alice.test',
	token: Buffer.alloc(32, 1).toString('base64url')
};
const first = {
	did: owner.did,
	rkey: 'first',
	uri: `at://${owner.did}/social.craftsky.feed.post/first`
};
const second = {
	did: owner.did,
	rkey: 'second',
	uri: `at://${owner.did}/social.craftsky.feed.post/second`
};
const target = {
	postRef: first,
	makeUri: first.uri,
	displayName: 'Café socks',
	craftType: 'social.craftsky.feed.defs#knitting',
	status: 'social.craftsky.feed.defs#wip',
	publishedAt: '2026-12-04T12:00:00Z'
};
const secondTarget = {
	...target,
	postRef: second,
	makeUri: second.uri,
	displayName: 'Finished hat'
};
const secondURL = `https://app.craftsky.social/posts/${owner.did}/${second.rkey}`;

test.beforeEach(async ({ context, page }) => {
	await context.addCookies([
		{
			name: `craftsky_account_${owner.id}`,
			value: Buffer.from(JSON.stringify(owner)).toString('base64url'),
			url: origin,
			httpOnly: true,
			sameSite: 'Lax'
		},
		{
			name: 'craftsky_active',
			value: owner.id,
			url: origin,
			httpOnly: true,
			sameSite: 'Lax'
		}
	]);
	await page.route(
		'**/api/appview/v1/profiles/me/project-suggestions**',
		(route) => {
			const query =
				new URL(route.request().url()).searchParams.get('q')?.toLowerCase() ||
				'';
			return route.fulfill({
				json: {
					items: [target, secondTarget].filter((project) =>
						project.displayName.toLowerCase().includes(query)
					)
				}
			});
		}
	);
});

test('links named makes from the toolbar and from a pasted exact post URL', async ({
	page
}) => {
	await page.route(
		'**/api/appview/v1/posts/*/second/project-link-target',
		(route) => route.fulfill({ json: secondTarget })
	);
	let write: Record<string, unknown> | undefined;
	await page.route('**/api/appview/v1/posts', (route) => {
		if (route.request().method() !== 'POST') return route.continue();
		write = route.request().postDataJSON();
		return route.fulfill({
			status: 201,
			json: { ...first, cid: 'accepted', text: write?.text, author: owner }
		});
	});
	await page.goto('/compose');
	const editor = page.getByRole('textbox', {
		name: 'What would you like to share?'
	});
	await editor.fill('🧶 Made');
	await page.getByRole('button', { name: 'Link project', exact: true }).click();
	await expect(
		page.getByRole('listbox', { name: 'Project suggestions' })
	).toBeVisible();
	await editor.press('Enter');
	await expect(editor).toHaveValue('🧶 Made Café socks ');
	await editor.evaluate((node, url) => {
		const field = node as HTMLTextAreaElement;
		const clipboardData = new DataTransfer();
		clipboardData.setData('text/plain', url);
		field.dispatchEvent(
			new ClipboardEvent('paste', { bubbles: true, clipboardData })
		);
		field.setRangeText(url, field.selectionStart, field.selectionEnd, 'end');
		field.dispatchEvent(
			new InputEvent('input', { bubbles: true, inputType: 'insertFromPaste' })
		);
	}, secondURL);
	await page
		.getByRole('button', { name: 'Link to project', exact: true })
		.click();
	await expect(editor).toHaveValue('🧶 Made Café socks Finished hat');
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect
		.poll(() => write)
		.toMatchObject({
			text: '🧶 Made Café socks Finished hat',
			facets: [
				{
					index: { byteStart: 10, byteEnd: 21 },
					features: [
						{
							$type: 'app.bsky.richtext.facet#link',
							uri: 'https://app.craftsky.social/posts/did%3Aplc%3Aalice/first'
						}
					]
				},
				{
					index: { byteStart: 22, byteEnd: 34 },
					features: [{ $type: 'app.bsky.richtext.facet#link', uri: secondURL }]
				}
			]
		});
});

test('excludes a make that the author already linked from project suggestions', async ({
	page
}) => {
	await page.goto('/compose');
	const editor = page.getByRole('textbox', {
		name: 'What would you like to share?'
	});
	await editor.press('!');
	const suggestions = page.getByRole('listbox', {
		name: 'Project suggestions'
	});
	await suggestions.getByRole('option', { name: /Café socks/ }).click();
	await expect(editor).toHaveValue('Café socks ');
	await editor.press('!');
	await expect(
		suggestions.getByRole('option', { name: /Finished hat/ })
	).toBeVisible();
	await expect(
		suggestions.getByRole('option', { name: /Café socks/ })
	).toHaveCount(0);
});

test('an unavailable named link in a restored draft leaves room for a tenth eligible make', async ({
	page
}) => {
	const make = (index: number) => {
		const rkey = `make${index}`;
		return {
			...target,
			postRef: { ...first, rkey, uri: first.uri.replace(/first$/, rkey) },
			makeUri: first.uri.replace(/first$/, rkey),
			displayName: `Sweater ${index}`
		};
	};
	await page.route(
		'**/api/appview/v1/posts/*/*/project-link-target',
		(route) => {
			const rkey = new URL(route.request().url()).pathname.split('/').at(-2)!;
			const index = Number(rkey.slice(4));
			return index === 0
				? route.fulfill({ status: 404, json: { error: 'post_not_found' } })
				: route.fulfill({ json: make(index) });
		}
	);
	await page.route(
		'**/api/appview/v1/profiles/me/project-suggestions**',
		(route) => route.fulfill({ json: { items: [make(10), make(11)] } })
	);
	let write: Record<string, unknown> | undefined;
	await page.route('**/api/appview/v1/posts', (route) => {
		if (route.request().method() !== 'POST') return route.continue();
		write = route.request().postDataJSON();
		return route.fulfill({
			status: 201,
			json: { ...first, cid: 'accepted', text: write?.text, author: owner }
		});
	});
	await page.goto('/compose');
	const saved = await page.evaluate(
		({ unavailable, addressPrefix, did }) =>
			new Promise<string>((resolve, reject) => {
				const id = crypto.randomUUID();
				const request = indexedDB.open('craftsky-private-drafts', 1);
				request.onupgradeneeded = () => {
					const store = request.result.createObjectStore('drafts', {
						keyPath: ['owner', 'id']
					});
					store.createIndex('owner', 'owner');
				};
				request.onerror = () => reject(request.error);
				request.onsuccess = () => {
					const db = request.result;
					const transaction = db.transaction('drafts', 'readwrite');
					transaction.oncomplete = () => {
						db.close();
						resolve(id);
					};
					transaction.onerror = () => reject(transaction.error);
					transaction.objectStore('drafts').put({
						id,
						owner: did,
						updatedAt: new Date().toISOString(),
						kind: 'standard',
						text:
							unavailable.displayName +
							' ' +
							Array.from(
								{ length: 9 },
								(_, index) => `${addressPrefix}${index + 1}`
							).join(' '),
						langs: ['en'],
						sponsored: false,
						images: [],
						projectLinks: [
							{
								start: 0,
								end: unavailable.displayName.length,
								label: unavailable.displayName,
								url: addressPrefix + '0',
								makeUri: unavailable.makeUri
							}
						]
					});
				};
			}),
		{
			unavailable: make(0),
			addressPrefix: `https://app.craftsky.social/posts/${owner.did}/make`,
			did: owner.did
		}
	);
	await page.goto(`/compose?draft=${saved}`);
	const editor = page.getByRole('textbox', {
		name: 'What would you like to share?'
	});
	await expect(page.getByRole('link', { name: 'Sweater 0' })).toBeVisible();
	await editor.press('End');
	await editor.press(' ');
	await editor.press('!');
	const suggestions = page.getByRole('listbox', {
		name: 'Project suggestions'
	});
	await suggestions.getByRole('option', { name: /Sweater 10/ }).click();
	await expect(page.getByRole('link', { name: 'Sweater 10' })).toBeVisible();
	await editor.press('!');
	await suggestions.getByRole('option', { name: /Sweater 11/ }).click();
	await expect(
		page.getByText('Link up to 10 projects in one post.')
	).toBeVisible();
	await expect(page.getByRole('link', { name: 'Sweater 11' })).toHaveCount(0);
	await editor.press('Backspace');
	await page
		.getByRole('alert')
		.filter({ hasText: 'Link up to 10 projects in one post.' })
		.getByRole('button', { name: 'Dismiss notification' })
		.click();
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect.poll(() => write?.facets).toHaveLength(11);
	await expect.poll(() => write?.text).toMatch(/^Sweater 0 .* Sweater 10$/);
});

test('inline project suggestions let the keyboard reach an equally named make on the next page', async ({
	page
}) => {
	const matches = Array.from({ length: 21 }, (_, index) => {
		const rkey = `same${index + 1}`;
		const uri = first.uri.replace(/first$/, rkey);
		return {
			...target,
			displayName: 'Same name',
			postRef: { ...first, rkey, uri },
			makeUri: uri
		};
	});
	await page.route(
		'**/api/appview/v1/profiles/me/project-suggestions**',
		(route) => {
			const cursor = new URL(route.request().url()).searchParams.get('cursor');
			return route.fulfill({
				json:
					cursor === 'page-two'
						? { items: matches.slice(20) }
						: { items: matches.slice(0, 20), cursor: 'page-two' }
			});
		}
	);
	await page.goto('/compose');
	const editor = page.getByRole('textbox', {
		name: 'What would you like to share?'
	});
	await editor.fill('!Same');
	const suggestions = page.getByRole('listbox', {
		name: 'Project suggestions'
	});
	await expect(
		suggestions.getByRole('option', { name: /Same name/ })
	).toHaveCount(20);
	await editor.press('ArrowUp');
	await expect(
		suggestions.getByRole('option', { name: 'Load more projects' })
	).toHaveAttribute('aria-selected', 'true');
	await editor.press('Enter');
	await expect(
		suggestions.getByRole('option', { name: /Same name/ })
	).toHaveCount(21);
	await editor.press('Enter');
	await expect(page.getByRole('link', { name: 'Same name' })).toHaveAttribute(
		'href',
		`/posts/${encodeURIComponent(owner.did)}/same21`
	);
});

test('native typing immediately before a named link keeps the published facet', async ({
	page
}) => {
	let write: Record<string, unknown> | undefined;
	await page.route('**/api/appview/v1/posts', (route) => {
		if (route.request().method() !== 'POST') return route.continue();
		write = route.request().postDataJSON();
		return route.fulfill({
			status: 201,
			json: { ...first, cid: 'accepted', text: write?.text, author: owner }
		});
	});
	await page.goto('/compose');
	const editor = page.getByRole('textbox', {
		name: 'What would you like to share?'
	});
	await editor.press('!');
	await page.getByRole('option', { name: /Café socks/ }).click();
	await expect(editor).toHaveValue('Café socks ');
	await editor.evaluate((node) =>
		(node as HTMLTextAreaElement).setSelectionRange(0, 0)
	);
	await editor.press('C');
	await expect(editor).toHaveValue('CCafé socks ');
	await expect(page.getByRole('link', { name: 'Café socks' })).toBeVisible();
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await expect
		.poll(() => write)
		.toMatchObject({
			text: 'CCafé socks',
			facets: [
				{
					index: { byteStart: 1, byteEnd: 12 },
					features: [
						{
							$type: 'app.bsky.richtext.facet#link',
							uri: `https://app.craftsky.social/posts/${encodeURIComponent(owner.did)}/first`
						}
					]
				}
			]
		});
});

test('a named facet restored for editing excludes the same make after a newer update', async ({
	page
}) => {
	const earlier = {
		...first,
		rkey: 'earlier',
		uri: first.uri.replace(/first$/, 'earlier')
	};
	const previousURL = `https://app.craftsky.social/posts/${owner.did}/${earlier.rkey}`;
	const text = 'Earlier socks';
	await page.route(
		'**/api/appview/v1/posts/*/earlier/project-link-target',
		(route) =>
			route.fulfill({
				json: { ...target, postRef: earlier, displayName: text }
			})
	);
	await page.route('**/api/appview/v1/posts/*/first/edit', async (route) => {
		const response = await route.fetch();
		const seed = await response.json();
		return route.fulfill({
			response,
			json: {
				...seed,
				editable: {
					...seed.editable,
					text,
					facets: [
						{
							index: { byteStart: 0, byteEnd: text.length },
							features: [
								{ $type: 'app.bsky.richtext.facet#link', uri: previousURL }
							]
						}
					]
				}
			}
		});
	});
	await page.goto('/compose/edit?did=did%3Aplc%3Aalice&rkey=first');
	await expect(page.getByRole('link', { name: text })).toHaveAttribute(
		'href',
		`/posts/${encodeURIComponent(owner.did)}/earlier`
	);
	const editor = page.getByRole('textbox', {
		name: 'What would you like to share?'
	});
	await editor.press('End');
	await editor.press(' ');
	await editor.press('!');
	const suggestions = page.getByRole('listbox', {
		name: 'Project suggestions'
	});
	await expect(
		suggestions.getByRole('option', { name: /Finished hat/ })
	).toBeVisible();
	await expect(
		suggestions.getByRole('option', { name: /Café socks/ })
	).toHaveCount(0);
});

test('a searchable project update starts with structured details and fresh text', async ({
	page
}) => {
	let current = target;
	await page.route(
		'**/api/appview/v1/posts/*/first/project-update-source',
		(route) =>
			route.fulfill({
				json: {
					source: current,
					update: { makeUri: first.uri, previousUri: current.postRef.uri },
					project: {
						common: {
							craftType: target.craftType,
							title: current.displayName,
							status: target.status
						}
					},
					text: 'Earlier update text',
					images: [{ alt: 'Old photo' }]
				}
			})
	);
	await page.goto('/feed');
	await page.getByRole('button', { name: 'Create post', exact: true }).click();
	await page.getByRole('link', { name: /Project update/ }).click();
	await page
		.getByRole('searchbox', { name: 'Search your projects' })
		.fill('café');
	await page.getByRole('button', { name: /Café socks/ }).click();
	await expect(
		page.getByRole('heading', { name: 'Project update', exact: true })
	).toBeVisible();
	await expect(
		page.getByRole('textbox', { name: 'Project name', exact: true })
	).toHaveValue('Café socks');
	await expect(
		page.getByRole('textbox', { name: 'Project description' })
	).toHaveValue('');
	await expect(page.getByAltText('Old photo')).toHaveCount(0);
	const description = page.getByRole('textbox', {
		name: 'Project description'
	});
	await description.fill('Notes from this update');
	current = { ...target, postRef: second, displayName: 'Newest sock details' };
	await page.getByRole('button', { name: 'Post', exact: true }).click();
	await page.getByRole('button', { name: 'Load latest details' }).click();
	await expect(
		page.getByRole('textbox', { name: 'Project name', exact: true })
	).toHaveValue('Newest sock details');
	await expect(description).toHaveValue('Notes from this update');
});

test('an earlier post offers the exact latest update and typed associated history', async ({
	page
}) => {
	const original = {
		...first,
		cid: 'first-cid',
		text: 'The first socks update',
		author: { did: owner.did, handle: owner.handle },
		createdAt: target.publishedAt,
		project: {
			common: { craftType: target.craftType, title: target.displayName }
		},
		projectNavigation: { latestPost: second, hasHistory: true },
		langs: [],
		tags: [],
		facets: [],
		sponsored: false,
		images: [],
		likeCount: 0,
		repostCount: 0,
		quoteCount: 0,
		replyCount: 0
	};
	await page.route('**/api/appview/v1/posts/*/first', (route) =>
		route.fulfill({ json: original })
	);
	await page.route(
		'**/api/appview/v1/posts/*/first/project-history?*',
		(route) =>
			route.fulfill({
				json: {
					items: [
						{
							kind: 'linkedPost',
							post: {
								...original,
								...second,
								cid: 'second-cid',
								text: 'Wore these socks today',
								project: undefined,
								projectNavigation: undefined
							}
						},
						{ kind: 'projectUpdate', post: original }
					]
				}
			})
	);
	await page.goto(`/posts/${encodeURIComponent(owner.did)}/first`);
	await expect(
		page.getByRole('link', { name: 'Latest update', exact: true })
	).toHaveAttribute('href', `/posts/${encodeURIComponent(owner.did)}/second`);
	await page
		.getByRole('button', { name: 'All posts about this project' })
		.click();
	const history = page.getByRole('region', {
		name: 'All posts about this project'
	});
	await expect(history.getByText('Linked post', { exact: true })).toBeVisible();
	await expect(history.getByText('Wore these socks today')).toBeVisible();
	await expect(
		history.getByRole('paragraph').filter({ hasText: /^Project update$/ })
	).toBeVisible();
});
