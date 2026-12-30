import type { JsonObject } from '#lib/api/client.ts';
import { craftChoice, primaryCrafts } from '../composer/project-options';
import { filterOptions, projectItemFilterChoices } from './filter-model';
import { label } from '#lib/public.ts';

export type Criteria = {
	v: number;
	keywords?: string[];
	hashtags?: string[];
	excludedKeywords?: string[];
	excludedHashtags?: string[];
	keywordMode?: string;
	hashtagMode?: string;
	postType?: string;
	crafts?: string[];
	projectFilters?: Record<string, string[]>;
	date?: string;
	from?: string;
	to?: string;
	media?: string;
	author?: string;
	sort?: string;
};
export const dates = {
	last24Hours: 'Last 24 hours',
	last7Days: 'Last 7 days',
	last30Days: 'Last 30 days',
	last3Months: 'Last 3 months',
	lastYear: 'Last year',
	custom: 'Custom range'
};
export const media = {
	either: 'Has images or video',
	images: 'Has images',
	video: 'Has video',
	text: 'Text only'
};
export const authors = {
	following: 'People I follow (including me)',
	me: 'My posts'
};
export const sorts = {
	oldest: 'Oldest',
	popular: 'Most popular',
	relevant: 'Most relevant'
};
export const shared = ['status', 'patternDifficulty', 'selfDrafted'];
export const details = [
	'projectItem',
	'knittingMethod',
	'crochetMethod',
	'embroideryMethod',
	'embroideryStyle',
	'loomType',
	'feltingMethod'
];
export const fields = [
	'keywords',
	'hashtags',
	'excludedKeywords',
	'excludedHashtags'
] as const;
export function encodeCriteria(value: JsonObject) {
	const bytes = new TextEncoder().encode(JSON.stringify(value));
	if (bytes.length > 1500) throw new RangeError('Search too long');
	return btoa(String.fromCharCode(...bytes))
		.replaceAll('+', '-')
		.replaceAll('/', '_')
		.replaceAll('=', '');
}
export function advancedLink(value: JsonObject) {
	return '/search/advanced?criteria=' + encodeCriteria(value);
}
export function decodeCriteria(input: string): Criteria {
	if (!/^[a-zA-Z0-9_-]{1,2000}$/.test(input)) throw new Error();
	const bytes = Uint8Array.from(
		atob(input.replaceAll('-', '+').replaceAll('_', '/')),
		(c) => c.charCodeAt(0)
	);
	const raw = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
	const a = JSON.parse(raw);
	if (!a || a.v !== 1) throw new Error();
	// Count object keys before JSON.parse's duplicate-key collapse.
	const keyCount = raw.match(/"(?:[^"\\]|\\.)*"\s*:/g)?.length;
	const options: Record<string, string[]> = {
		author: Object.keys(authors),
		media: Object.keys(media),
		date: Object.keys(dates),
		sort: [...Object.keys(sorts), 'chronological'],
		postType: ['regular', 'projects'],
		keywordMode: ['all', 'any'],
		hashtagMode: ['all', 'any']
	};
	const keys = Object.keys(a);
	const allowed = [
		'v',
		...fields,
		'crafts',
		'projectFilters',
		'from',
		'to',
		...Object.keys(options)
	];
	if (
		keyCount !== keys.length + Object.keys(a.projectFilters ?? {}).length ||
		keys.some(
			(k) =>
				!allowed.includes(k) ||
				a[k] == null ||
				(options[k] && !['', ...options[k]].includes(a[k]))
		) ||
		['from', 'to'].some((k) => k in a && typeof a[k] !== 'string') ||
		('projectFilters' in a &&
			(typeof a.projectFilters !== 'object' || Array.isArray(a.projectFilters)))
	)
		throw new Error();
	for (const k of [...fields, 'crafts']) {
		if (
			k in a &&
			(!Array.isArray(a[k]) || a[k].some((x: unknown) => typeof x !== 'string'))
		)
			throw new Error();
	}
	if (
		a.projectFilters &&
		Object.values(a.projectFilters).some(
			(x) => !Array.isArray(x) || x.some((v) => typeof v !== 'string')
		)
	)
		throw new Error();
	validateDefinition(a);
	return a;
}

export function detailChoices(key: string, craft: string) {
	return key === 'projectItem'
		? projectItemFilterChoices(craft, [])
		: filterOptions(key, craft).map((x) => ({ id: x.id, label: x.labels.en }));
}

function calendarDate(value?: string) {
	if (!value || !/^\d{4}-\d\d-\d\d$/.test(value)) return false;
	const day = new Date(value + 'T00:00:00Z');
	return Number.isFinite(day.getTime()) && day.toISOString().startsWith(value);
}

// Personal links must be usable before asking a guest to sign in.
function validateDefinition(a: Criteria) {
	if (a.sort === 'relevant' && !a.keywords?.length) throw new Error();
	if (a.date === 'custom') {
		if (
			!a.from ||
			!a.to ||
			!calendarDate(a.from) ||
			!calendarDate(a.to) ||
			a.from > a.to
		)
			throw new Error();
	} else if (a.from || a.to) throw new Error();
	let length = 0;
	for (const key of fields) {
		const list = a[key] ?? [];
		if (list.length > 10) throw new Error();
		for (const raw of list) {
			const value = raw.trim();
			if (!value || /[\r\n]/.test(value)) throw new Error();
			if (key === 'hashtags' || key === 'excludedHashtags') {
				const tag = value.replace(/^#/, '').trim();
				if (!tag || [...tag].length > 128 || /[#/\s\p{Cc}]/u.test(tag))
					throw new Error();
			} else {
				length += [...value].length;
				if (
					length > 256 ||
					(value.includes('"') &&
						(!/^"[^"]+"$/.test(value) || !value.slice(1, -1).trim()))
				)
					throw new Error();
			}
		}
	}
	if (a.crafts)
		a.crafts = [
			...new Set(
				a.crafts.map((raw) => {
					const choice = craftChoice(raw.trim());
					if (!choice || !primaryCrafts.includes(choice)) throw new Error();
					return choice.id;
				})
			)
		];
	const craft = a.crafts?.length === 1 ? a.crafts[0] : '';
	let total = 0;
	for (const [key, values] of Object.entries(a.projectFilters ?? {})) {
		total += values.length;
		if (
			a.postType !== 'projects' ||
			!values.length ||
			values.length > 10 ||
			total > 50 ||
			!(shared.includes(key) || (craft && details.includes(key)))
		)
			throw new Error();
		if (key === 'selfDrafted') {
			if (values.length !== 1 || values[0] !== 'true') throw new Error();
		} else {
			const choices = detailChoices(key, craft);
			if (values.some((v) => !choices.some((option) => option.id === v)))
				throw new Error();
		}
	}
	if (
		!a.postType &&
		!a.author &&
		!a.date &&
		!a.media &&
		!a.crafts?.length &&
		!fields.some((k) => a[k]?.length)
	)
		throw new Error();
}
export function dateBounds(a: Criteria): Record<string, string> {
	if (a.date !== 'custom') return {};
	if (!a.from || !a.to || a.from > a.to) throw new Error();
	const start = new Date(a.from + 'T00:00:00'),
		end = new Date(a.to + 'T00:00:00');
	end.setDate(end.getDate() + 1);
	return { fromInstant: start.toISOString(), untilInstant: end.toISOString() };
}
export function terms(text: string) {
	const normalized = text.replace(/[“”]/gu, '"');
	return [...new Set(normalized.match(/"[^"]*(?:"|$)|[^\s,]+/gu) ?? [])];
}
export function matchMode(a: Criteria) {
	if (!a.keywords?.length && a.hashtags?.length)
		return a.hashtagMode === 'all' ? 'all' : 'any';
	return a.keywordMode === 'any' ? 'any' : 'all';
}
export function summary(a: Criteria, { includeSort = false } = {}) {
	return summaryParts(a, includeSort).join(' · ');
}

export function summaryParts(a: Criteria, includeSort = false) {
	return [
		...(a.crafts ?? []).map(label),
		(a.keywords?.length ?? 0) + (a.hashtags?.length ?? 0) > 1
			? matchMode(a) === 'any'
				? 'Any term'
				: 'All terms'
			: '',
		...(a.keywords ?? []),
		...(a.hashtags ?? []).map((x) => '#' + x),
		...(a.excludedKeywords ?? []).map((x) => 'Exclude ' + x),
		...(a.excludedHashtags ?? []).map((x) => 'Exclude #' + x),
		a.postType === 'projects'
			? 'Projects'
			: a.postType === 'regular'
				? 'Regular posts'
				: '',
		...Object.entries(a.projectFilters ?? {}).flatMap(([k, v]) =>
			k === 'selfDrafted' ? ['Self drafted'] : v.map(label)
		),
		a.date === 'custom'
			? a.from + ' – ' + a.to
			: dates[a.date as keyof typeof dates],
		media[a.media as keyof typeof media],
		authors[a.author as keyof typeof authors],
		includeSort ? sorts[a.sort as keyof typeof sorts] : ''
	].filter(Boolean);
}
export function challengeCriteria(tag: string) {
	return {
		v: 1,
		postType: 'projects',
		hashtags: [tag],
		sort: 'chronological'
	};
}
