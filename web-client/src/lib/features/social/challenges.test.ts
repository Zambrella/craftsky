import { expect, test } from 'vitest';
import { homeFeedCatalog, arrangeHomeFeeds } from './home-feeds';
test('one manageable group follows extended network even in an existing layout', () => {
	const { visible } = arrangeHomeFeeds(homeFeedCatalog(), {
		feedOrder: ['extended-network', 'following'],
		hiddenFeedIds: [],
		revision: 1
	});
	expect(visible.slice(0, 3).map((x) => x.id)).toEqual([
		'extended-network',
		'challenges',
		'following'
	]);
});
import { publicReadPath } from '../../api/public-path';
test('guest discovery and direct reads only', () => {
	expect(publicReadPath('challenges')).toContain('challenges');
	expect(publicReadPath('challenges/stitch-2027')).toContain('stitch-2027');
	expect(() => publicReadPath('challenges/stitch-2027/edit')).toThrow();
});
import { expandChallenges } from './home-feeds';
test('empty and hidden groups never leave a dead tab', () => {
	const catalog = homeFeedCatalog();
	const group = catalog.filter((x) => x.id === 'challenges');
	expect(expandChallenges(group, [])[0].id).toBe('following');
	const tabs = [{ id: 'challenge:a', label: 'A', href: '/feed?challenge=a' }];
	expect(expandChallenges(group, tabs)).toEqual(tabs);
	expect(
		expandChallenges(
			catalog.filter((x) => x.id !== 'challenges'),
			tabs
		)
	).not.toContainEqual(tabs[0]);
});
import { loadChallenges } from './home-feeds';
import { vi } from 'vitest';
test('discovery fails as a unit, then refreshes through all pages and expires by server time', async () => {
	const page = {
		serverTime: '2027-01-01T00:00:00Z',
		items: [
			{
				slug: 'stitch',
				shortName: 'Stitch',
				displayPriority: 1,
				endsAt: '2027-01-01T00:01:00Z'
			}
		]
	};
	const api = {
		list: vi
			.fn()
			.mockResolvedValueOnce({ ...page, cursor: 'next' })
			.mockRejectedValueOnce(new Error('offline'))
			.mockResolvedValueOnce(page),
		detail: vi.fn()
	};
	const signal = new AbortController().signal;
	await expect(loadChallenges(api, signal)).rejects.toThrow('offline');
	const result = await loadChallenges(api, signal);
	expect(result.tabs.map((x) => x.id)).toEqual(['challenge:stitch']);
	expect(result.delay).toBeLessThanOrEqual(60000);
});
import { challengeCriteria } from './advanced-search';
test('fresh exact project criteria', () => {
	expect(challengeCriteria('Stitch2027')).toEqual({
		v: 1,
		postType: 'projects',
		hashtags: ['Stitch2027'],
		sort: 'chronological'
	});
});
import { challengePage } from './challenge-page';
import { decodeCriteria } from './advanced-search';
test('passes only the viewer search and opaque page cursor', async () => {
	const advanced = vi.fn().mockResolvedValue({ items: [] });
	const signal = new AbortController().signal;
	await challengePage({ advanced }, 'Stitch2027', 'next', signal);
	expect(advanced).toHaveBeenCalledOnce();
	expect(decodeCriteria(advanced.mock.calls[0][0])).toMatchObject({
		hashtags: ['stitch2027'],
		postType: 'projects'
	});
	expect(advanced.mock.calls[0][2]).toEqual({
		cursor: 'next',
		signal,
		limit: 20
	});
});
test('browsing does not save history', async () => {
	const search = {
		advanced: vi.fn().mockResolvedValue({ items: [] }),
		saveRecent: vi.fn()
	};
	for (const cursor of [undefined, 'next', undefined])
		await challengePage(search, 'Stitch', cursor, new AbortController().signal);
	expect(search.saveRecent).not.toHaveBeenCalled();
});
test('ignore late member page even if transport ignores abort', async () => {
	const ctrl = new AbortController();
	const response = challengePage(
		{ advanced: vi.fn().mockResolvedValue({ items: [{ uri: 'private' }] }) },
		'Stitch',
		'next',
		ctrl.signal
	);
	ctrl.abort();
	await expect(response).rejects.toMatchObject({ name: 'AbortError' });
});
import { entryTime } from './challenge-page';
test('entry closes at the server end regardless of device date', () => {
	const end = '2027-10-01T00:00:00Z';
	expect(
		entryTime({
			serverTime: '2027-09-30T23:59:59Z',
			endsAt: end,
			status: 'active'
		})
	).toBe(1000);
	expect(entryTime({ serverTime: end, endsAt: end, status: 'ended' })).toBe(0);
});
import { requestedHomeFeed } from './home-feeds';
test('challenge visits take priority and reject duplicates', () => {
	expect(requestedHomeFeed(new URLSearchParams('challenge=stitch-2027'))).toBe(
		'challenge:stitch-2027'
	);
	expect(
		requestedHomeFeed(new URLSearchParams('challenge=a&challenge=b'))
	).toBe('challenge:');
});
test('ordinary feed URLs remain independent of a previous visit', () => {
	for (const [query, id] of [
		['challenge=stitch', 'challenge:stitch'],
		['source=following', 'following'],
		['source=extended-network', 'extended-network'],
		['craft=cross-stitch', 'projects:cross-stitch']
	])
		expect(requestedHomeFeed(new URLSearchParams(query))).toBe(id);
});
import { includesChallenge } from '../composer/model';
test('challenge banner uses the same ten slots across fields and restored drafts', () => {
	const nine = Array.from({ length: 9 }, (_, i) => '#make' + i).join(' ');
	const project = JSON.parse(
		JSON.stringify({ common: { patterns: [{ name: '#Stitch' }] } })
	);
	expect(includesChallenge(nine + ' #MAKE1', project, 'STITCH')).toBe(true);
	expect(includesChallenge(nine + ' #extra', project, 'Stitch')).toBe(false);
	expect(includesChallenge(nine + ' #Stitch #extra', {}, 'stitch')).toBe(true);
	expect(includesChallenge(nine, {}, 'Stitch')).toBe(false);
});
import { signInDestination, consumeEntry } from '../browsing/challenge-entry';
test('guest continuation requires matching explicit intent, once', () => {
	const data = new Map<string, string>();
	const storage = {
		setItem: (k: string, v: string) => data.set(k, v),
		getItem: (k: string) => data.get(k),
		removeItem: (k: string) => data.delete(k)
	} as unknown as Storage;
	const path = '/feed?challenge=stitch';
	const begin = () =>
		new URL(signInDestination(storage, path, 'stitch'), 'https://example.org')
			.hash;
	expect(consumeEntry(storage, 'stitch', '#enter=link')).toBe(false);
	const hash = begin();
	expect(consumeEntry(storage, 'stitch', hash)).toBe(true);
	expect(consumeEntry(storage, 'stitch', hash)).toBe(false);
	const abandoned = begin();
	expect(signInDestination(storage, path)).toBe(path);
	expect(consumeEntry(storage, 'stitch', abandoned)).toBe(false);
});

test('a slow detail response cannot extend the entry window', () => {
	const event = {
		serverTime: '2027-09-30T23:59:59Z',
		endsAt: '2027-10-01T00:00:00Z',
		status: 'active'
	};
	expect(entryTime(event, 750)).toBe(250);
	expect(entryTime(event, 1100)).toBe(0);
});

import { newDraft, decodeDraft } from '../drafts/store';
test('material-only challenge uses slots ten and eleven before and after draft restoration', () => {
	const owner = 'did:plc:alice';
	for (const position of [10, 11]) {
		const draft = {
			...newDraft(owner, 'project'),
			challengeSlug: 'stitch',
			text: Array.from({ length: position - 3 }, (_, i) => '#make' + i).join(
				' '
			),
			project: {
				common: {
					patterns: [{ name: '#pattern' }],
					materials: [{ text: '#cotton' }, { text: '#Stitch' }]
				}
			}
		};
		for (const value of [
			draft,
			decodeDraft(JSON.parse(JSON.stringify(draft)), owner)
		]) {
			expect(value.challengeSlug).toBe('stitch');
			expect(includesChallenge(value.text, value.project!, 'STITCH')).toBe(
				position === 10
			);
		}
	}
});
