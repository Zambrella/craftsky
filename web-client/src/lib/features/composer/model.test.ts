import { describe, expect, it } from 'vitest';
import {
	buildFacets,
	buildDraftFacets,
	selectedQuoteImage,
	responseLabel,
	scheduledLocalDate,
	scheduledUTCDate,
	scheduleWindow,
	validScheduleDate,
	defaultProject,
	normalizeCrossStitchProject,
	editChanges,
	freezeWrite,
	options,
	postPayload,
	projectFacets,
	projectWrite,
	projectValidationLabel,
	validateDraft,
	textLength
} from './model.ts';
import { newDraft } from '../drafts/store.ts';
import type { JsonObject, PostEditSeed } from '#lib/api/client.ts';

describe('composer data contracts', () => {
	it('uses readable labels for rejected project fields', () => {
		expect(projectValidationLabel('project.common.title')).toBe('Project name');
		expect(projectValidationLabel('project.common.patterns[1].name')).toBe(
			'Pattern name'
		);
		expect(projectValidationLabel('project.details.projectSubtype')).toBe(
			'Project subtype'
		);
		expect(projectValidationLabel('project.details')).toBe('Project details');
		expect(projectValidationLabel('embed.external.uri')).toBe(
			'embed.external.uri'
		);
	});

	it('sends a facet-only edit when removing a named project link', async () => {
		const draft = newDraft('did:plc:maker');
		draft.text = 'Wool hat';
		draft.projectLinks = [];
		draft.edit = {
			editable: {
				text: draft.text,
				sponsored: false,
				langs: draft.langs,
				facets: [
					{
						index: { byteStart: 0, byteEnd: 8 },
						features: [
							{
								$type: 'app.bsky.richtext.facet#link',
								uri: 'https://app.craftsky.social/posts/did:plc:maker/make'
							}
						]
					}
				]
			}
		} as unknown as PostEditSeed;
		const facets = await buildDraftFacets(draft, async () => 'did:plc:maker');
		expect(editChanges(draft, facets)).toEqual({ facets: null });
	});
	it('gives an explicit project link precedence over a prior facet on the same caption', async () => {
		const draft = newDraft('did:plc:maker');
		draft.text = '#mitten #retained';
		const url = 'https://app.craftsky.social/posts/did:plc:maker/make';
		draft.projectLinks = [{ start: 0, end: 7, label: '#mitten', url }];
		const existing = await buildFacets(draft.text, async () => 'did:plc:maker');
		draft.edit = {
			editable: {
				text: draft.text,
				sponsored: false,
				langs: draft.langs,
				facets: existing
			}
		} as unknown as PostEditSeed;
		const facets = await buildDraftFacets(draft, async () => 'did:plc:maker');
		expect(editChanges(draft, facets)).toEqual({
			facets: [
				{
					index: { byteStart: 0, byteEnd: 7 },
					features: [{ $type: 'app.bsky.richtext.facet#link', uri: url }]
				},
				existing[1]
			]
		});
	});
	it('validates the full scheduling window before staging', () => {
		const now = Date.parse('2026-11-29T12:00:25Z');
		expect(validScheduleDate('2026-11-29T12:05:25Z', now)).toBe(false);
		expect(validScheduleDate('2026-11-29T12:05:00Z', now)).toBe(false);
		expect(validScheduleDate('2026-11-29T12:06:00Z', now)).toBe(true);
		expect(validScheduleDate('2026-12-27T12:01:00Z', now)).toBe(false);
	});
	it('applies the scheduled image limit only to scheduled submissions', () => {
		const draft = newDraft('did:plc:maker');
		draft.text = 'Five photos';
		draft.images = Array.from({ length: 5 }, (_, index) => ({
			id: String(index),
			name: 'Photo',
			mime: 'image/jpeg',
			alt: 'A scarf'
		}));
		expect(validateDraft(draft, true)).toContain(
			'Scheduled posts can contain up to four images.'
		);
		expect(validateDraft(draft)).toEqual([]);
	});
	it('preserves historical import identity when freezing a normalized project payload', () => {
		const draft = newDraft('did:plc:maker', 'project');
		draft.text = 'My original caption';
		const details = {
			$type: 'social.craftsky.project.knitting#details',
			projectType: 'social.craftsky.project.defs#homeGoods',
			projectSubtype: '  Lampshade  '
		};
		draft.project = { ...defaultProject(['knitting']), details };
		draft.instagramImport = {
			sourceKey: 'ab'.repeat(16),
			createdAt: '2020-02-03T12:34:56.000Z'
		};
		const payload = postPayload(draft, []);
		const pending = freezeWrite(payload as unknown as JsonObject, draft);
		draft.instagramImport.createdAt = '2021-01-01T00:00:00.000Z';
		draft.text = 'Edited later';
		expect(pending.body.instagramImport).toEqual({
			sourceKey: 'ab'.repeat(16),
			createdAt: '2020-02-03T12:34:56.000Z'
		});
		expect(pending.body.project).toEqual({
			...draft.project,
			details: { ...details, projectSubtype: 'Lampshade' }
		});
		expect(pending.body.text).toBe('My original caption');
		expect(pending.body).not.toHaveProperty('createdAt');
		expect(pending.body).not.toHaveProperty('externalImport');
		expect(postPayload(newDraft('did:plc:maker'), [])).not.toHaveProperty(
			'instagramImport'
		);
	});
	it('requires explicit shortening of imported captions and prevents scheduled imports', () => {
		const draft = newDraft('did:plc:maker');
		draft.text = '🧶'.repeat(2001);
		draft.instagramImport = {
			sourceKey: 'ab'.repeat(16),
			createdAt: '2020-02-03T12:34:56.000Z'
		};
		expect(validateDraft(draft)).toContain(
			'Posts can contain up to 2,000 characters.'
		);
		expect(postPayload(draft, []).text).toBe(draft.text);
		expect(validateDraft(draft, true)).toContain(
			'Imported Instagram posts cannot be scheduled.'
		);
		draft.scheduleLater = true;
		expect(validateDraft(draft)).toContain(
			'Imported Instagram posts cannot be scheduled.'
		);
	});
	it('writes custom item text with its selected parent type', () => {
		const project = {
			common: { craftType: 'social.craftsky.feed.defs#knitting' },
			details: {
				$type: 'social.craftsky.project.knitting#details',
				projectType: 'social.craftsky.project.defs#homeGoods',
				projectSubtype: '  Lampshade  ',
				machineModel: 'Existing machine'
			}
		};
		expect(projectWrite(project).details).toEqual({
			...project.details,
			projectSubtype: 'Lampshade'
		});
	});
	it('promotes a legacy cross-stitch draft and keeps the source embroidery metadata', () => {
		const crossStitch = 'social.craftsky.feed.defs#crossStitch';
		const knitting = { craftType: 'social.craftsky.feed.defs#knitting' };
		const project = {
			common: {
				craftType: 'social.craftsky.feed.defs#embroidery',
				title: 'Bookmark for a friend',
				additionalCrafts: [knitting, { craftType: 'cross-stitch' }],
				patterns: [{ name: 'Flowers' }]
			},
			details: {
				$type: 'social.craftsky.project.embroidery#details',
				projectType: 'social.craftsky.project.defs#accessory',
				projectSubtype: 'social.craftsky.project.embroidery.defs#bookmark',
				method: 'hand',
				style: ' social.craftsky.project.embroidery.defs#crossStitch ',
				methods: [{ method: 'machine', styles: [{ style: 'needlepoint' }] }],
				futureField: { authorText: 'Retain this' }
			}
		};
		const normalized = normalizeCrossStitchProject(project);
		expect(normalized).toEqual({
			common: {
				...project.common,
				craftType: crossStitch,
				additionalCrafts: [knitting]
			},
			details: {
				$type: 'social.craftsky.project.crossStitch#details',
				projectType: project.details.projectType,
				projectSubtype: project.details.projectSubtype,
				legacyEmbroidery: project.details
			}
		});
		expect(projectWrite(project)).toEqual(normalized);
		expect(normalizeCrossStitchProject(normalized)).toBe(normalized);
	});
	it('keeps ambiguous legacy embroidery drafts for the maker', () => {
		const common = { craftType: 'embroidery' };
		const details = {
			$type: 'social.craftsky.project.embroidery#details',
			methods: [{ method: 'hand', styles: [{ style: 'Cross Stitch' }] }]
		};
		expect(normalizeCrossStitchProject({ common, details })).toMatchObject({
			common: { craftType: 'social.craftsky.feed.defs#crossStitch' },
			details: { legacyEmbroidery: details }
		});
		for (const project of [
			{ common, details: { ...details, style: 'needlepoint' } },
			{
				common,
				details: {
					...details,
					methods: [
						...details.methods,
						{ method: 'hand', styles: [{ style: 'sashiko' }] }
					]
				}
			},
			{
				common: {
					...common,
					additionalCrafts: [{ craftType: 'cross-stitch', note: 'Retain this' }]
				},
				details
			}
		])
			expect(normalizeCrossStitchProject(project)).toBe(project);
	});
	it('uses profile craft preference order and leaves unsupported or empty preferences unselected', () => {
		expect(defaultProject(['unknown', 'sewing', 'knitting']).common).toEqual({
			craftType: 'social.craftsky.feed.defs#sewing',
			status: 'social.craftsky.feed.defs#finished'
		});
		expect(defaultProject(['unknown']).common).toEqual({
			status: 'social.craftsky.feed.defs#finished'
		});
	});
	it('builds UTF-8 facet offsets after emoji and resolves exact mention handles', async () => {
		const text = '🧶 Hello @maker.example #knitting https://example.com';
		const handles: string[] = [];
		const facets = await buildFacets(text, async (handle) => {
			handles.push(handle);
			return 'did:plc:maker';
		});
		expect(handles).toEqual(['maker.example']);
		const encoded = new TextEncoder().encode(text);
		const decoder = new TextDecoder();
		expect(
			facets.map((facet) =>
				decoder.decode(
					encoded.slice(facet.index.byteStart, facet.index.byteEnd)
				)
			)
		).toEqual(['@maker.example', '#knitting', 'https://example.com']);
		expect(facets[0].features[0]).toEqual({
			$type: 'app.bsky.richtext.facet#mention',
			did: 'did:plc:maker'
		});
	});
	it('leaves unresolved mentions as readable text while keeping independent hashtags', async () => {
		const facets = await buildFacets('@missing.example #sewing', async () => {
			throw new Error('Not found');
		});
		expect(facets).toHaveLength(1);
		expect(facets[0].features[0].tag).toBe('sewing');
	});
	it('uses the canonical Flutter taxonomy and craft-specific subtype inventory', () => {
		expect(options('craft').map((item) => item.id)).toContain(
			'social.craftsky.feed.defs#knitting'
		);
		const sewing = options(
			'projectSubtype',
			'social.craftsky.feed.defs#sewing'
		);
		expect(sewing.length).toBeGreaterThan(20);
		expect(
			sewing.every(
				(item) =>
					item.craft === null ||
					item.craft === 'social.craftsky.feed.defs#sewing'
			)
		).toBe(true);
	});
	it('publishes older project drafts with canonical size and pattern lists', () => {
		const draft = newDraft('did:plc:maker');
		draft.kind = 'project';
		draft.project = {
			common: {
				craftType: 'social.craftsky.feed.defs#knitting',
				pattern: { name: 'Hat', designer: 'Ada' }
			},
			details: {
				$type: 'social.craftsky.project.knitting#details',
				needleSizeMm: '4.0mm'
			}
		};
		expect(postPayload(draft, []).project).toEqual({
			common: {
				craftType: 'social.craftsky.feed.defs#knitting',
				patterns: [{ name: 'Hat', designer: 'Ada' }]
			},
			details: {
				$type: 'social.craftsky.project.knitting#details',
				needleSizesMm: ['4.0mm']
			}
		});
	});

	it('keeps untouched project leaves and emits indexed pattern edits with explicit size clearing', () => {
		const draft = newDraft('did:plc:maker');
		draft.kind = 'project';
		draft.text = 'Hat';
		const original = {
			common: {
				craftType: 'social.craftsky.feed.defs#knitting',
				patterns: [
					{
						existingIndex: 0,
						name: 'First',
						designer: 'Ada',
						futureField: true
					},
					{ existingIndex: 1, name: 'Second' }
				],
				pattern: { name: 'Legacy' }
			},
			details: {
				$type: 'social.craftsky.project.knitting#details',
				needleSizeMm: '4.0mm',
				needleSizesMm: ['4.0mm']
			}
		};
		draft.edit = {
			editable: {
				text: draft.text,
				langs: [...draft.langs],
				sponsored: false,
				project: original
			}
		} as unknown as PostEditSeed;
		draft.project = structuredClone(original);
		expect(editChanges(draft, [])).toEqual({});
		draft.project = {
			common: {
				...original.common,
				patterns: [{ existingIndex: 0, name: 'Revised', futureField: true }]
			},
			details: { ...original.details, needleSizesMm: [] }
		};
		expect(editChanges(draft, [])).toEqual({
			project: {
				common: {
					patterns: [{ existingIndex: 0, name: 'Revised', designer: null }]
				},
				details: { needleSizesMm: [] }
			}
		});
	});
	it('retains sibling patterns and their authored facets when replacing another', async () => {
		const draft = newDraft('did:plc:maker');
		draft.kind = 'project';
		draft.text = 'Scarf';
		const retainedFacet = {
			index: { byteStart: 0, byteEnd: 10 },
			features: [{ $type: 'app.bsky.richtext.facet#tag', tag: 'wool-blue' }]
		};
		const oldMention = {
			index: { byteStart: 0, byteEnd: 14 },
			features: [
				{ $type: 'app.bsky.richtext.facet#mention', did: 'did:plc:old' }
			]
		};
		const original = {
			common: {
				craftType: 'social.craftsky.feed.defs#knitting',
				patterns: [
					{ existingIndex: 0 },
					{ existingIndex: 1, name: '#wool-blue', nameFacets: [retainedFacet] },
					{
						existingIndex: 2,
						name: 'Original',
						designer: '@maker.example',
						designerFacets: [oldMention]
					}
				]
			}
		};
		draft.edit = {
			editable: {
				text: draft.text,
				langs: [...draft.langs],
				sponsored: false,
				project: original
			}
		} as unknown as PostEditSeed;
		const handles: string[] = [];
		draft.project = await projectFacets(
			{
				common: {
					...original.common,
					patterns: [
						...original.common.patterns.slice(0, 2),
						{ name: 'Replacement', designer: '@maker.example' },
						{}
					]
				}
			},
			original,
			async (handle) => {
				handles.push(handle);
				return 'did:plc:current';
			}
		);
		expect(editChanges(draft, [])).toEqual({
			project: {
				common: {
					patterns: [
						{ existingIndex: 0 },
						{ existingIndex: 1 },
						{
							name: 'Replacement',
							designer: '@maker.example',
							designerFacets: [
								{
									index: oldMention.index,
									features: [
										{
											$type: 'app.bsky.richtext.facet#mention',
											did: 'did:plc:current'
										}
									]
								}
							]
						}
					]
				}
			}
		});
		expect(handles).toEqual(['maker.example']);
	});
	it('accepts changes to a different Macramé cord while preserving its sibling diameter', () => {
		const draft = newDraft('did:plc:maker');
		draft.kind = 'project';
		draft.text = 'Wall hanging';
		const original = {
			common: {
				craftType: 'social.craftsky.feed.defs#macrame',
				status: 'social.craftsky.feed.defs#finished'
			},
			details: {
				$type: 'social.craftsky.project.macrame#details',
				cords: [
					{ existingIndex: 0, material: 'Cotton', diameterMm: 'approx. 4' },
					{ existingIndex: 1, material: 'Jute', diameterMm: '5' }
				]
			}
		};
		draft.edit = {
			editable: {
				text: draft.text,
				langs: [...draft.langs],
				sponsored: false,
				project: original
			}
		} as unknown as PostEditSeed;
		const [cotton, jute] = original.details.cords;
		const projectWithCords = (cords: JsonObject[]) => ({
			...original,
			details: { ...original.details, cords }
		});
		draft.project = projectWithCords([{ ...jute, material: 'Hemp' }, cotton]);
		expect(validateDraft(draft)).toEqual([]);
		expect(editChanges(draft, [])).toEqual({
			project: {
				details: {
					cords: [{ existingIndex: 1, material: 'Hemp' }, { existingIndex: 0 }]
				}
			}
		});
		draft.project = projectWithCords([cotton]);
		expect(validateDraft(draft)).toEqual([]);
		draft.project = projectWithCords([
			cotton,
			{ ...jute, diameterMm: 'about 5' }
		]);
		expect(validateDraft(draft)).toContain(
			'Cord diameter needs a positive decimal amount.'
		);
	});
	it.each([false, true])(
		'requires project status before a write (scheduling=%s)',
		(scheduling) => {
			const draft = newDraft('did:plc:maker');
			draft.kind = 'project';
			draft.text = 'Wall hanging';
			const common = { craftType: 'social.craftsky.feed.defs#macrame' };
			draft.project = { common };
			expect(validateDraft(draft, scheduling)).toContain(
				'Choose a project status.'
			);
			draft.project = {
				common: { ...common, status: 'social.craftsky.feed.defs#wip' }
			};
			expect(validateDraft(draft, scheduling)).not.toContain(
				'Choose a project status.'
			);
		}
	);
	it('validates grapheme/UTF-8 limits and disallowed scheduled media shapes', () => {
		const draft = newDraft('did:plc:maker');
		draft.text = '🧶'.repeat(2000);
		expect(textLength(draft.text)).toBe(2000);
		expect(validateDraft(draft)).toEqual([]);
		draft.text += '!';
		expect(validateDraft(draft)).toContain(
			'Posts can contain up to 2,000 characters.'
		);
		draft.text = 'Hello';
		draft.video = {
			id: 'video',
			name: 'video.mp4',
			mime: 'video/mp4',
			alt: ''
		};
		expect(validateDraft(draft, true)).toContain(
			'Only new posts and projects with images or links can be scheduled.'
		);
	});
	it('freezes the exact keyed payload independently of subsequent editor changes', () => {
		const draft = newDraft('did:plc:maker');
		draft.text = 'Before';
		const body: JsonObject = {
			text: 'Before',
			langs: ['en'],
			sponsored: false
		};
		const frozen = freezeWrite(body, draft);
		body.text = 'After';
		(body.langs as string[]).push('fr');
		expect(frozen.body).toEqual({
			text: 'Before',
			langs: ['en'],
			sponsored: false
		});
		expect(frozen.key).toMatch(/^[0-9a-f-]{36}$/);
		expect(frozen.kind).toBe('create');
	});
	it('keeps unmodified media and project fields out of an edit and preserves retained image indices when reordered', () => {
		const draft = newDraft('did:plc:maker');
		draft.text = 'Before';
		draft.edit = {
			editable: {
				text: 'Before',
				langs: ['en'],
				sponsored: false,
				images: [
					{ existingIndex: 0, alt: 'First' },
					{ existingIndex: 1, alt: 'Second' }
				]
			},
			post: { author: { did: draft.owner }, rkey: 'post' },
			baseCid: 'cid'
		} as unknown as PostEditSeed;
		draft.images = [
			{
				id: '1',
				name: 'First',
				mime: 'image/jpeg',
				existingIndex: 0,
				alt: 'First'
			},
			{
				id: '2',
				name: 'Second',
				mime: 'image/jpeg',
				existingIndex: 1,
				alt: 'Second'
			}
		];
		expect(editChanges(draft, [])).toEqual({});
		draft.images.reverse();
		draft.images[0].alt = 'Updated';
		expect(editChanges(draft, [])).toEqual({
			images: [
				{ existingIndex: 1, alt: 'Updated' },
				{ existingIndex: 0, alt: 'First' }
			]
		});
		draft.text = 'Changed';
		expect(editChanges(draft, [])).toMatchObject({
			text: 'Changed',
			facets: null
		});
	});
	it('requires completed uploads and never puts local blob bytes in post JSON', () => {
		const draft = newDraft('did:plc:maker');
		draft.text = 'A quilt';
		draft.images = [
			{
				id: '1',
				name: 'quilt.jpg',
				mime: 'image/jpeg',
				blob: new Blob(['private']),
				alt: 'A blue quilt'
			}
		];
		expect(() => postPayload(draft, [])).toThrow('not finished');
		draft.images[0].uploaded = {
			$type: 'blob',
			ref: { $link: 'bafy-image' },
			mimeType: 'image/jpeg',
			size: 7
		};
		const payload = postPayload(draft, []);
		expect(payload.images?.[0]).toEqual({
			image: draft.images[0].uploaded,
			alt: 'A blue quilt'
		});
		expect(JSON.stringify(payload)).not.toContain('private');
	});
	it('updates external metadata and retained video alt text using partial edit objects', () => {
		const draft = newDraft('did:plc:maker');
		draft.text = 'Link';
		draft.edit = {
			editable: {
				text: 'Link',
				langs: ['en'],
				sponsored: false,
				embed: {
					$type: 'app.bsky.embed.external',
					external: {
						uri: 'https://example.com',
						title: 'Before',
						description: 'Details',
						thumb: {
							$type: 'blob',
							ref: { $link: 'old-thumb' },
							mimeType: 'image/jpeg',
							size: 10
						}
					}
				}
			}
		} as unknown as PostEditSeed;
		draft.external = {
			uri: 'https://example.com',
			title: 'After',
			description: 'Details',
			thumb: {
				$type: 'blob',
				ref: { $link: 'old-thumb' },
				mimeType: 'image/jpeg',
				size: 10
			}
		};
		expect(editChanges(draft, [])).toEqual({
			embed: { external: { title: 'After' } }
		});
		draft.edit.editable.embed = {
			$type: 'app.bsky.embed.video',
			alt: 'Original description'
		};
		draft.external = undefined;
		draft.embedChanges = { alt: 'Updated description' };
		expect(editChanges(draft, [])).toEqual({
			embed: { alt: 'Updated description' }
		});
	});
});

describe('native composition context', () => {
	it('only uses a current image CID returned with the quote target', () => {
		const target = {
			images: [{ cid: 'current' }, { cid: 'second' }]
		} as Parameters<typeof selectedQuoteImage>[0];
		expect(selectedQuoteImage(target, 'second')).toBe('second');
		expect(selectedQuoteImage(target, 'stale')).toBeUndefined();
		expect(selectedQuoteImage(target, null)).toBeUndefined();
		expect(selectedQuoteImage({}, 'current')).toBeUndefined();
	});
	it('distinguishes a root comment from a nested reply using strong refs', () => {
		const root = {
				uri: 'at://did:plc:a/social.craftsky.feed.post/root',
				cid: 'root-cid'
			},
			parent = {
				uri: 'at://did:plc:b/social.craftsky.feed.post/comment',
				cid: 'comment-cid'
			};
		expect(responseLabel({ reply: { root, parent: root } })).toBe('Comment');
		expect(responseLabel({ reply: { root, parent } })).toBe('Reply');
	});
	it('preserves a valid local scheduling instant and rejects corrupt dates', () => {
		const local = '2027-05-04T15:32';
		expect(scheduledLocalDate(scheduledUTCDate(local))).toBe(local);
		expect(scheduledUTCDate('not a date')).toBeUndefined();
		expect(scheduledLocalDate('bad')).toBe('');
		expect(scheduledUTCDate('')).toBeUndefined();
	});
});

it('matches the native whole-minute scheduling window, including fractional-minute boundaries', () => {
	const now = Date.parse('2026-11-03T10:00:12.123Z');
	expect(scheduleWindow(now)).toEqual({
		earliest: Date.parse('2026-11-03T10:06:00Z'),
		latest: Date.parse('2026-12-01T10:00:00Z')
	});
});
