import { test, expect } from '@playwright/test';
const base = 'http://127.0.0.1:19846';

test('compact feeds reserve FAB clearance and show sponsored tooltips', async ({
	page
}) => {
	await page.setViewportSize({ width: 402, height: 874 });
	await page.route('**/api/appview/v1/feed/timeline*', (route) =>
		route.fulfill({
			json: {
				items: [{ itemKey: 'only', post: { ...post(), sponsored: true } }]
			}
		})
	);
	await page.goto('/feed');
	await expect(page.getByRole('button', { name: 'Create post' })).toBeVisible();
	await expect(page.getByText('Sponsored', { exact: true })).toHaveAttribute(
		'title',
		'The creator marked this post as sponsored because they received money, products, or another benefit.'
	);
	expect(
		await page
			.locator('main')
			.evaluate((node) => parseFloat(getComputedStyle(node).paddingBottom))
	).toBeGreaterThanOrEqual(88);
});

test('liking and unliking a reply keeps its branch expanded', async ({
	page
}) => {
	const root = post(),
		comment = { ...post('comment', 'Parent comment'), replyCount: 2 },
		reply = post('reply', 'Expanded reply');
	await page.route('**/api/appview/v1/posts/*/*', (route) =>
		route.fulfill({ json: root })
	);
	await page.route('**/api/appview/v1/posts/*/*/comments*', (route) =>
		route.fulfill({
			json: {
				post: root,
				sort: 'oldest',
				comments: {
					items: [
						{
							post: comment,
							placement: 'normal',
							replies: { loaded: false, items: [] }
						}
					]
				}
			}
		})
	);
	await page.route('**/api/appview/v1/posts/*/*/replies*', (route) =>
		route.fulfill({
			json: { loaded: true, items: [{ post: reply, flattened: false }] }
		})
	);
	await page.route('**/api/appview/v1/posts/*/*/likes', (route) =>
		route.request().method() === 'DELETE'
			? route.fulfill({ status: 204 })
			: route.fulfill({
					status: 201,
					json: {
						uri: 'at://did:plc:alice/social.craftsky.feed.like/test',
						cid: 'like-cid'
					}
				})
	);
	await page.goto('/posts/did%3Aplc%3Aalice/root');
	await page.getByRole('button', { name: /Show 2 replies/ }).click();
	const branch = page
		.locator('.member-post')
		.filter({ hasText: 'Expanded reply' });
	await branch.getByRole('button', { name: 'Like', exact: true }).click();
	await expect(
		branch.getByRole('button', { name: 'Like', exact: true })
	).toHaveAttribute('aria-pressed', 'true');
	await branch.getByRole('button', { name: 'Like', exact: true }).click();
	await expect(
		branch.getByRole('button', { name: 'Like', exact: true })
	).toHaveAttribute('aria-pressed', 'false');
	await expect(
		page.getByRole('button', { name: 'Hide replies', exact: true })
	).toBeVisible();
});
const alice = {
	id: '0c10030a-6208-43c2-8048-d3edcc609271',
	did: 'did:plc:alice',
	handle: 'alice.test',
	token: Buffer.alloc(32, 1).toString('base64url')
};
const maker = {
	did: alice.did,
	handle: alice.handle,
	displayName: 'Alice Maker',
	crafts: ['social.craftsky.feed.defs#knitting'],
	links: [],
	viewerIsFollowing: false,
	isCraftskyProfile: true,
	projectCount: 2,
	postsLast7Days: 3,
	createdAt: '2026-01-01T00:00:00Z',
	followerCount: 99,
	followingCount: 88
};
const post = (rkey = 'root', text = 'VISIBLE_REFRESH_CANARY') => ({
	uri: `at://${alice.did}/social.craftsky.feed.post/${rkey}`,
	cid: 'cid-' + rkey,
	rkey,
	text,
	author: maker,
	createdAt: '2026-11-01T12:00:00Z',
	indexedAt: '2026-11-01T12:00:00Z',
	tags: [],
	langs: ['en'],
	sponsored: false,
	likeCount: 0,
	repostCount: 0,
	quoteCount: 0,
	replyCount: 0,
	viewerHasLiked: false,
	viewerHasReposted: false,
	viewerHasReplied: false,
	viewerHasSaved: false
});
test.beforeEach(async ({ context, page }) => {
	await page.route('**/api/service-status', (route) =>
		route.fulfill({ json: { schemaVersion: 2, revision: 'fixture-healthy' } })
	);
	await fetch('http://127.0.0.1:19847/__test/reset');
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
});
test('refresh removes a formerly visible post when its current presentation is protected', async ({
	page
}) => {
	let reads = 0;
	await page.route('**/api/appview/v1/feed/timeline*', (route) =>
		route.fulfill({
			json: {
				items: [
					{
						itemKey: 'stable',
						post:
							reads++ === 0
								? post()
								: {
										uri: post().uri,
										availability: 'muted',
										relationship: { state: 'muted', revealable: true }
									}
					}
				]
			}
		})
	);
	await page.goto('/feed');
	await expect(
		page.getByText('VISIBLE_REFRESH_CANARY', { exact: true })
	).toBeVisible();
	await page
		.getByRole('link', { name: 'Home', exact: true })
		.filter({ visible: true })
		.click();
	await expect(page.getByText('This content is muted.')).toBeVisible();
	await expect(
		page.getByText('VISIBLE_REFRESH_CANARY', { exact: true })
	).toHaveCount(0);
	await expect(
		page.getByRole('navigation', { name: 'Post actions' })
	).toHaveCount(0);
});
test('a late mutation response cannot restore a post hidden by a newer refresh', async ({
	page
}) => {
	let reads = 0,
		release!: () => Promise<void>,
		started!: () => void;
	const waiting = new Promise<void>((resolve) => (started = resolve));
	await page.route('**/api/appview/v1/feed/timeline*', (route) =>
		route.fulfill({
			json: {
				items: [
					{
						itemKey: 'stable',
						post:
							reads++ === 0
								? post()
								: {
										availability: 'blocked',
										relationship: { state: 'blocked', revealable: false }
									}
					}
				]
			}
		})
	);
	await page.route('**/api/appview/v1/posts/**/likes', (route) => {
		release = () =>
			route.fulfill({ json: { uri: 'at://like', cid: 'like-cid' } });
		started();
	});
	await page.goto('/feed');
	await page.getByRole('button', { name: /Like$/ }).click();
	await waiting;
	await page
		.getByRole('link', { name: 'Home', exact: true })
		.filter({ visible: true })
		.click();
	await expect(page.getByText('This content is blocked.')).toBeVisible();
	const completed = page.waitForResponse((response) =>
		response.url().endsWith('/likes')
	);
	await release();
	await completed;
	await expect(
		page.getByText('VISIBLE_REFRESH_CANARY', { exact: true })
	).toHaveCount(0);
	await expect(
		page.getByRole('navigation', { name: 'Post actions' })
	).toHaveCount(0);
});
test('craft filters support multiple selections, repeated wire values and URL restoration', async ({
	page
}) => {
	const requests: URL[] = [];
	await page.route('**/api/appview/v1/projects*', (route) => {
		requests.push(new URL(route.request().url()));
		return route.fulfill({ json: { items: [] } });
	});
	await page.goto('/feed?craft=knitting');
	await page.getByRole('button', { name: /^Filter projects/ }).click();
	await expect(
		page.getByRole('region', { name: 'Filter Knitting projects', exact: true })
	).toBeVisible();
	await page
		.getByRole('searchbox', { name: 'Pattern difficulty', exact: true })
		.click();
	await expect(
		page
			.getByRole('group', { name: 'Pattern difficulty options', exact: true })
			.getByRole('checkbox', { name: 'Intermediate', exact: true })
	).toHaveCount(1);
	await page.keyboard.press('Escape');
	await page
		.getByRole('searchbox', { name: 'Project type', exact: true })
		.click();
	await page
		.getByRole('group', { name: 'Project type options', exact: true })
		.getByRole('checkbox', { name: 'Garment', exact: true })
		.click();
	await page
		.getByRole('searchbox', { name: 'Project type', exact: true })
		.click();
	await page
		.getByRole('group', { name: 'Project type options', exact: true })
		.getByRole('checkbox', { name: 'Accessory', exact: true })
		.click();
	await page
		.getByRole('searchbox', { name: 'Knitting method', exact: true })
		.click();
	await page
		.getByRole('group', { name: 'Knitting method options', exact: true })
		.getByRole('checkbox', { name: 'Hand', exact: true })
		.click();
	await page
		.getByRole('searchbox', { name: 'Knitting method', exact: true })
		.click();
	await page
		.getByRole('group', { name: 'Knitting method options', exact: true })
		.getByRole('checkbox', { name: 'Machine', exact: true })
		.click();
	await page
		.getByRole('button', { name: 'Apply filters', exact: true })
		.click();
	await expect.poll(() => requests.length).toBe(2);
	const query = requests[1].searchParams;
	expect(query.getAll('knittingMethod').sort()).toEqual([
		'social.craftsky.project.knitting.defs#hand',
		'social.craftsky.project.knitting.defs#machine'
	]);
	expect(query.getAll('projectItem').sort()).toEqual([
		'social.craftsky.project.defs#accessory',
		'social.craftsky.project.defs#garment'
	]);
	expect(query.has('status')).toBe(false);
	expect(query.has('selfDrafted')).toBe(false);
	expect(query.getAll('craftType')).toEqual([
		'social.craftsky.feed.defs#knitting'
	]);
	await page.getByRole('button', { name: /^Filter projects/ }).click();
	await expect(
		page.getByRole('region', { name: 'Filter Knitting projects', exact: true })
	).toBeVisible();
	await page
		.getByRole('searchbox', { name: 'Knitting method', exact: true })
		.click();
	await expect(
		page
			.getByRole('group', { name: 'Knitting method options', exact: true })
			.getByRole('checkbox', { name: 'Hand', exact: true })
	).toBeChecked();
	await expect(
		page
			.getByRole('group', { name: 'Knitting method options', exact: true })
			.getByRole('checkbox', { name: 'Machine', exact: true })
	).toBeChecked();
});
test('pin controls use the actual slot state and exclude replies', async ({
	page
}) => {
	const root = post('root', 'ROOT_PIN_POST'),
		reply = {
			...post('reply', 'REPLY_PIN_POST'),
			reply: {
				root: { uri: root.uri, cid: root.cid },
				parent: { uri: root.uri, cid: root.cid }
			}
		};
	await page.route('**/api/appview/v1/profiles/me/pins', (route) =>
		route.fulfill({ json: { standardPostUri: root.uri } })
	);
	await page.route('**/api/appview/v1/feed/timeline*', (route) =>
		route.fulfill({
			json: {
				items: [
					{ itemKey: 'root', post: root },
					{ itemKey: 'reply', post: reply }
				]
			}
		})
	);
	await page.goto('/feed');
	const rootCard = page
		.locator('.member-post')
		.filter({ hasText: 'ROOT_PIN_POST' });
	await rootCard.locator('summary[aria-label="More post actions"]').click();
	await expect(
		rootCard.getByRole('button', { name: 'Unpin', exact: true })
	).toBeVisible();
	await expect(
		rootCard.getByRole('button', { name: 'Pin', exact: true })
	).toHaveCount(0);
	await rootCard.locator('summary[aria-label="More post actions"]').click();
	const replyCard = page
		.locator('.member-post')
		.filter({ hasText: 'REPLY_PIN_POST' });
	await replyCard.locator('summary[aria-label="More post actions"]').click();
	await expect(
		replyCard.getByRole('button', { name: /^(Unpin|Pin)$/ })
	).toHaveCount(0);
	await expect(
		replyCard.getByRole('link', { name: 'Quote post', exact: true })
	).toHaveCount(0);
});
test('a successful pin refreshes the profile order and pinned attribution', async ({
	page
}) => {
	const recent = post('recent', 'MOST_RECENT_POST');
	const older = post('older', 'OLDER_POST_TO_PIN');
	let pinned = false;
	await page.route('**/api/appview/v1/profiles/me/pins', (route) =>
		route.fulfill({ json: {} })
	);
	await page.route('**/api/appview/v1/profiles/*/posts*', (route) =>
		route.fulfill({
			json: pinned
				? { items: [older, recent], pinnedPostUri: older.uri }
				: { items: [recent, older] }
		})
	);
	await page.route('**/api/appview/v1/posts/*/older/pin', (route) => {
		pinned = true;
		return route.fulfill({ json: { standardPostUri: older.uri } });
	});

	await page.goto('/profiles/did%3Aplc%3Aalice?tab=posts');
	const cards = page.locator('.member-post');
	await expect(cards.first()).toContainText('MOST_RECENT_POST');
	const target = cards.filter({ hasText: 'OLDER_POST_TO_PIN' });
	await target.locator('summary[aria-label="More post actions"]').click();
	await target.getByRole('button', { name: 'Pin', exact: true }).click();
	await expect(cards.first()).toContainText('OLDER_POST_TO_PIN');
	await expect(target.getByText('Pinned post', { exact: true })).toBeVisible();
	await expect(page.getByText('Pinned post', { exact: true })).toHaveCount(1);
});
test('profile pagination restarts after its pin cursor becomes stale', async ({
	page
}) => {
	const original = post('original', 'OLD_PROFILE_PAGE');
	const recent = post('recent', 'LATEST_PROFILE_POST');
	let initial = true;
	await page.route('**/api/appview/v1/profiles/*/posts*', (route) => {
		const cursor = new URL(route.request().url()).searchParams.get('cursor');
		if (cursor === 'previous-pin')
			return route.fulfill({ status: 400, json: { error: 'invalid_cursor' } });
		if (initial) {
			initial = false;
			return route.fulfill({
				json: { items: [original], cursor: 'previous-pin' }
			});
		}
		return route.fulfill({
			json: { items: [recent], pinnedPostUri: recent.uri }
		});
	});
	await page.goto('/profiles/did%3Aplc%3Aalice?tab=posts');
	await expect(
		page.getByText('LATEST_PROFILE_POST', { exact: true })
	).toBeVisible();
	await expect(page.getByText('Pinned post', { exact: true })).toBeVisible();
	await expect(page.getByText('OLD_PROFILE_PAGE', { exact: true })).toHaveCount(
		0
	);
});
test('a pinned project update unpins the original saved post', async ({
	page
}) => {
	const original = post('original', 'INITIAL_PROJECT_PIN');
	const update = {
		...post('update', 'LATEST_PINNED_PROJECT_UPDATE'),
		project: { common: { craftType: 'social.craftsky.feed.defs#knitting' } }
	};
	let pinned = true;
	let unpinRequests = 0;
	await page.route('**/api/appview/v1/profiles/me/pins', (route) =>
		route.fulfill({ json: { projectPostUri: pinned ? original.uri : null } })
	);
	await page.route('**/api/appview/v1/profiles/*/projects*', (route) => {
		expect(new URL(route.request().url()).searchParams.get('projectPin')).toBe(
			'latest'
		);
		return route.fulfill({
			json: pinned
				? {
						items: [{ ...update, profilePinSourceUri: original.uri }],
						pinnedPostUri: update.uri
					}
				: { items: [update] }
		});
	});
	await page.route('**/api/appview/v1/posts/*/original/pin', (route) => {
		expect(route.request().method()).toBe('DELETE');
		unpinRequests++;
		pinned = false;
		return route.fulfill({ json: { projectPostUri: null } });
	});

	await page.goto('/profiles/did%3Aplc%3Aalice?tab=projects');
	const card = page.locator('.member-post').filter({ hasText: update.text });
	await expect(card.getByText('Pinned post', { exact: true })).toBeVisible();
	await card.locator('summary[aria-label="More post actions"]').click();
	await card.getByRole('button', { name: 'Unpin', exact: true }).click();
	await expect(card.getByText('Pinned post', { exact: true })).toHaveCount(0);
	expect(unpinRequests).toBe(1);
});
test('a profile Message destination opens the selected recipient conversation', async ({
	page
}) => {
	const conversation = {
		id: 'selected-conversation',
		revision: 'one',
		status: 'accepted',
		muted: false,
		unreadCount: 0,
		canSend: true,
		peer: { did: 'did:plc:bob', handle: 'bob.test', displayName: 'Bob Maker' }
	};
	await page.route('**/api/appview/v1/chat/**', (route) => {
		const path = new URL(route.request().url()).pathname;
		return route.fulfill({
			json: path.endsWith('/status')
				? {
						enabled: true,
						generation: 1,
						pushEnabled: false,
						state: 'ready',
						capabilities: {
							canRead: true,
							canSend: true,
							canReport: true,
							canSetPolicy: true
						}
					}
				: path.endsWith('/availability')
					? { canChat: true, conversationId: conversation.id }
					: path.endsWith('/details')
						? { conversation, messages: { items: [] } }
						: path.endsWith('/unread-counts')
							? { accepted: 0, requests: 0 }
							: path.endsWith('/sync')
								? { revision: 1, state: 'ready' }
								: { items: [] }
		});
	});
	await page.goto('/messages/new?did=did%3Aplc%3Abob');
	await expect(page).toHaveURL(
		/\/messages\/conversations\/selected-conversation$/
	);
	await expect(
		page.getByRole('heading', { name: 'Bob Maker', exact: true })
	).toBeVisible();
});
test('profile headers tint craft textures and keep popularity counts in settings', async ({
	page
}) => {
	await page.route('**/api/appview/v1/profiles/%40did%3Aplc%3Aalice', (route) =>
		route.fulfill({
			json: {
				...maker,
				customisation: { colour: 'orchid', profileBackground: 'craft-knitting' }
			}
		})
	);
	await page.goto('/profiles/did%3Aplc%3Aalice?tab=about');
	const texture = page.locator('.profile-texture');
	await expect(texture).toHaveCSS('opacity', '0.18');
	expect(
		await texture.evaluate((node) => getComputedStyle(node).maskImage)
	).toContain('/profile_backgrounds/craft-knitting.svg');
	await expect(page.getByText('99 followers', { exact: true })).toHaveCount(0);
	await expect(page.getByText('88 following', { exact: true })).toHaveCount(0);
	const summary = page.locator('.profile-stats');
	await expect(summary.getByText('3 posts', { exact: true })).toBeVisible();
	await expect(summary.getByText('Last 7 days', { exact: true })).toBeVisible();
	await expect(summary.getByText('2', { exact: true })).toBeVisible();
	await expect(summary.getByText('Projects', { exact: true })).toBeVisible();
});
