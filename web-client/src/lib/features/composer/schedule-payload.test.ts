import { describe, expect, it, vi } from 'vitest';
import { newDraft, type DraftMedia } from '../drafts/store';
import { buildSchedulePayload } from './schedule-payload';

const image = (id: string): DraftMedia => ({
	id,
	name: 'Photo',
	blob: new Blob(['photo'], { type: 'image/jpeg' }),
	mime: 'image/jpeg',
	alt: 'Wool'
});

function dependencies() {
	return {
		schedules: { stageMedia: vi.fn(async () => ({})) },
		search: { resolveMention: vi.fn(async () => ({ did: 'did:plc:new' })) }
	};
}

describe('scheduled editor payload', () => {
	it.each(['standard', 'project'] as const)(
		'stages a %s video privately and resumes after interruption',
		async (kind) => {
			const draft = newDraft('did:plc:maker', kind);
			if (kind === 'project')
				draft.project = {
					common: {
						craftType: 'social.craftsky.feed.defs#knitting',
						title: 'Socks'
					}
				};
			draft.video = {
				id: 'local',
				mime: 'video/mp4',
				name: 'private.mp4',
				blob: new Blob([new Uint8Array(6000012)]),
				thumbnail: new Blob(['jpeg']),
				alt: 'Heel turn',
				width: 16,
				height: 9
			};
			const api = dependencies();
			const signal = new AbortController().signal;
			const stage = api.schedules.stageMedia;
			stage
				.mockResolvedValueOnce({})
				.mockRejectedValueOnce(new Error('offline'));
			await expect(
				buildSchedulePayload(draft, api, signal, vi.fn())
			).rejects.toThrow('offline');
			const payload = await buildSchedulePayload(draft, api, signal, vi.fn());
			expect(stage).toHaveBeenCalledTimes(4);
			expect(stage).toHaveBeenNthCalledWith(
				3,
				expect.any(String),
				expect.objectContaining({ size: 12 }),
				'application/octet-stream',
				signal
			);
			expect(payload.video).toMatchObject({
				parts: [expect.any(String), expect.any(String)],
				thumbMediaId: expect.any(String),
				sizeBytes: 6000012,
				alt: 'Heel turn',
				width: 16,
				height: 9
			});
			expect(await buildSchedulePayload(draft, api, signal, vi.fn())).toEqual(
				payload
			);
			expect(stage).toHaveBeenCalledTimes(4);
			expect(payload).not.toHaveProperty('media');
			expect(JSON.stringify(payload)).not.toContain('private.mp4');
		}
	);

	it('keeps the reviewed source and structured snapshot in a scheduled project update', async () => {
		const draft = newDraft('did:plc:maker', 'project');
		draft.text = 'Ready to wear';
		draft.project = {
			common: {
				craftType: 'social.craftsky.feed.defs#knitting',
				title: 'My socks'
			}
		};
		draft.projectUpdateSource = {
			makeUri: 'at://did:plc:maker/social.craftsky.feed.post/first',
			previousUri: 'at://did:plc:maker/social.craftsky.feed.post/previous'
		};
		const api = dependencies();
		const payload = await buildSchedulePayload(
			draft,
			api,
			new AbortController().signal,
			vi.fn()
		);
		expect(payload).toMatchObject({
			text: draft.text,
			project: draft.project,
			projectUpdateSource: draft.projectUpdateSource
		});
		expect(payload.project).not.toHaveProperty('update');
		expect(payload).not.toHaveProperty('media');
		expect(api.schedules.stageMedia).not.toHaveBeenCalled();
	});
	it('retains original annotations and craft tags, then replaces changed content', async () => {
		const draft = newDraft('did:plc:maker');
		draft.text = '@original.example ';
		const oldFacet = {
			index: { byteStart: 0, byteEnd: 17 },
			features: [
				{ $type: 'app.bsky.richtext.facet#mention', did: 'did:plc:old' }
			]
		};
		const crafts = [{ craftType: 'social.craftsky.feed.defs#knitting' }];
		draft.scheduleBaseline = { text: draft.text, facets: [oldFacet], crafts };
		const api = dependencies();
		const signal = new AbortController().signal;
		const stage = vi.fn();
		expect(await buildSchedulePayload(draft, api, signal, stage)).toMatchObject(
			{
				text: draft.text,
				facets: [oldFacet],
				crafts
			}
		);
		expect(api.search.resolveMention).not.toHaveBeenCalled();

		draft.text = '🧶 @new.example';
		const changed = await buildSchedulePayload(draft, api, signal, stage);
		expect(changed).toMatchObject({
			crafts,
			facets: [
				{
					index: { byteStart: 5, byteEnd: 17 },
					features: [{ did: 'did:plc:new' }]
				}
			]
		});
		expect(api.search.resolveMention).toHaveBeenCalledWith(
			'new.example',
			signal
		);
		draft.text = 'No annotations';
		const removed = await buildSchedulePayload(draft, api, signal, stage);
		expect(removed).not.toHaveProperty('facets');
		expect(removed).not.toHaveProperty('external');
	});

	it('counts prepared images and keeps the staged IDs of retained images', async () => {
		const alreadyStaged = { ...image('original'), scheduledId: 'retained' };
		const draft = newDraft('did:plc:maker');
		draft.images = [alreadyStaged, image('new-one'), image('new-two')];
		const api = dependencies();
		const signal = new AbortController().signal;
		const stage = vi.fn();
		const payload = await buildSchedulePayload(draft, api, signal, stage);
		expect(payload.media).toMatchObject([
			{ id: 'retained' },
			{ id: 'new-one' },
			{ id: 'new-two' }
		]);
		expect(stage.mock.calls).toEqual([
			[1, 2],
			[2, 2]
		]);
		expect(api.schedules.stageMedia).toHaveBeenCalledTimes(2);
	});

	it('keeps a preview source separate from its destination and drops removed thumbnails', async () => {
		const draft = newDraft('did:plc:maker');
		draft.externalSource = 'https://links.example/pattern';
		draft.external = {
			uri: 'https://patterns.example/hat#details',
			title: 'Hat',
			description: 'Knitting pattern'
		};
		draft.externalImage = image('preview');
		const api = dependencies();
		const signal = new AbortController().signal;
		const stage = vi.fn();
		const payload = await buildSchedulePayload(draft, api, signal, stage);
		expect(payload.external).toMatchObject({
			sourceUri: draft.externalSource,
			uri: draft.external.uri,
			thumbMediaId: 'preview'
		});
		expect(stage.mock.calls).toEqual([[1, 1]]);

		draft.external = undefined;
		const removed = await buildSchedulePayload(draft, api, signal, stage);
		expect(removed).not.toHaveProperty('external');
		expect(api.schedules.stageMedia).toHaveBeenCalledOnce();
	});
});

it('keeps explicit regular crafts through draft restore and both publication paths', async () => {
	const { postPayload } = await import('./model');
	const crafts = [
		{ craftType: 'social.craftsky.feed.defs#knitting' },
		{ craftType: 'social.craftsky.feed.defs#crochet' }
	];
	const draft = structuredClone({
		...newDraft('did:plc:maker', 'standard'),
		text: 'Hello',
		crafts
	});
	expect(postPayload(draft, [])).toMatchObject({ crafts });
	expect(
		await buildSchedulePayload(
			draft,
			dependencies(),
			new AbortController().signal,
			() => {},
			[]
		)
	).toMatchObject({ crafts });
});

it('retains private collection targets only on new project publication', async () => {
	const draft = newDraft('did:plc:maker', 'project');
	draft.text = 'Knits';
	draft.project = {
		common: { craftType: 'social.craftsky.feed.defs#knitting' }
	};
	draft.collectionKeys = ['3kabcde234567'];
	const { postPayload } = await import('./model');
	const schedule = () =>
		buildSchedulePayload(
			draft,
			dependencies(),
			new AbortController().signal,
			() => {},
			[]
		);
	expect(postPayload(draft, []).collectionKeys).toEqual(draft.collectionKeys);
	expect((await schedule()).collectionKeys).toEqual(draft.collectionKeys);
	draft.projectUpdateSource = {
		makeUri: 'at://did:plc:maker/social.craftsky.feed.post/first',
		previousUri: 'at://did:plc:maker/social.craftsky.feed.post/previous'
	};
	expect(postPayload(draft, []).collectionKeys).toBeUndefined();
	expect((await schedule()).collectionKeys).toBeUndefined();
});
