import { it, expect } from 'vitest';
import { allowedRoute } from './routes';
import { returnPath } from './session';
import {
	advancedLink,
	decodeCriteria,
	terms,
	dateBounds
} from '../../features/social/advanced-search';

it('permits only authenticated advanced GET on the member proxy', () => {
	expect(allowedRoute('GET', '/v1/search/advanced')).toBe(true);
	expect(allowedRoute('POST', '/v1/search/advanced')).toBe(false);
	expect(allowedRoute('GET', '/v1/public/search/advanced')).toBe(false);
});
it('keeps personal criteria within sign-in return limits, including Unicode and phrases', () => {
	const value = {
		v: 1,
		author: 'following',
		postType: 'projects',
		crafts: ['social.craftsky.feed.defs#knitting'],
		projectFilters: {
			knittingMethod: ['social.craftsky.project.knitting.defs#hand']
		},
		date: 'custom',
		from: '2024-02-29',
		to: '2024-03-02',
		keywords: terms('café "Sophie Scarf" café'),
		excludedHashtags: ['gift'],
		sort: 'oldest'
	};
	const path = advancedLink(value);
	expect(returnPath(path)).toBe(path);
	expect(decodeCriteria(path.split('=')[1])).toEqual(value);
	expect(value.keywords).toEqual(['café', '"Sophie Scarf"']);
	expect(() => advancedLink({ v: 1, keywords: ['é'.repeat(750)] })).toThrow();
});
it('resolves both local dates inclusively through calendar rollover', () => {
	expect(
		dateBounds({ v: 1, date: 'custom', from: '2026-12-31', to: '2027-01-01' })
	).toEqual({
		fromInstant: new Date(2026, 11, 31).toISOString(),
		untilInstant: new Date(2027, 0, 2).toISOString()
	});
});

it('rejects ambiguous personal links before sign-in', () => {
	for (const raw of [
		'{"v":1,"author":"me","aUthor":"","media":"images"}',
		'{"v":1,"author":"me","author":"following"}',
		'{"v":1,"author":"other"}'
	]) {
		expect(() => decodeCriteria(btoa(raw).replaceAll('=', ''))).toThrow();
	}
});

it.each([
	'{"v":1,"author":"me","sort":"relevant"}',
	'{"v":1,"author":"me","date":"custom"}',
	'{"v":1,"author":"me","postType":"projects","projectFilters":{"bogus":["x"]}}',
	'{"v":1,"author":"me","date":"custom","from":"2025-02-29","to":"2025-03-02"}',
	'{"v":1,"author":"me","postType":"projects","crafts":["social.craftsky.feed.defs#knitting"],"projectFilters":{"crochetMethod":["hand"]}}',
	'{"v":1,"author":"me","excludedHashtags":["#bad tag"]}'
])('rejects invalid personal criteria %s before sign-in', (raw) => {
	expect(() => decodeCriteria(btoa(raw).replaceAll('=', ''))).toThrow();
});

it('preserves entry order and handles smart quotes in exact phrases', () => {
	for (const text of [
		'#hashtag, word, "exact phrase"',
		'#hashtag word “exact phrase”'
	]) {
		expect(terms(text)).toEqual(['#hashtag', 'word', '"exact phrase"']);
	}
	expect(terms('“blue, wool” wool socks')).toEqual([
		'"blue, wool"',
		'wool',
		'socks'
	]);
	expect(terms('“exact phrase')).toEqual(['"exact phrase']);
});
