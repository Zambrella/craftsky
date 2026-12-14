import { describe, it, expect, vi } from 'vitest';
import type { Post, Profile } from '#lib/api/types.ts';
import { Publications, matchesProject } from './publications.svelte.ts';
import { reportFailure } from '../diagnostics/client.ts';
vi.mock('../diagnostics/client.ts', () => ({ reportFailure: vi.fn() }));
const owner = 'did:plc:alice';
const post = (id = 'new', extra: Partial<Post> = {}): Post => ({
	uri: `at://${owner}/social.craftsky.feed.post/${id}`,
	cid: 'cid-' + id,
	rkey: id,
	author: { did: owner, handle: 'alice.test' },
	text: 'Confirmed',
	createdAt: new Date().toISOString(),
	indexedAt: new Date().toISOString(),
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
	viewerHasSaved: false,
	...extra
});
describe('confirmed publications', () => {
	it('keeps a published project update in social chronology while discovery awaits the indexed representative', () => {
		const state = new Publications(owner);
		const profile: Profile = {
			did: owner,
			handle: 'alice.test',
			crafts: [],
			links: [],
			viewerIsFollowing: false,
			isCraftskyProfile: true,
			projectCount: 1,
			postsLast7Days: 1
		};
		const project = {
			common: { craftType: 'social.craftsky.feed.defs#knitting' }
		};
		const original = post('original', { project });
		const latest = post('update', { project });
		state.observeProfile(profile);
		state.accept(latest, undefined, {
			makeUri: original.uri,
			previousUri: original.uri
		});
		expect(state.profileStats(profile)).toMatchObject({
			projectCount: 1,
			postsLast7Days: 2
		});
		expect(state.merge([original], () => true)).toEqual([latest, original]);
		expect(state.merge([original], () => true, true)).toEqual([original]);
		expect(state.merge([latest], () => true, true)).toEqual([latest]);
	});
	it('updates profile stats for standard and project publications without double counting indexed reads', () => {
		const state = new Publications(owner);
		const baseline: Profile = {
			did: owner,
			handle: 'alice.test',
			crafts: [],
			links: [],
			viewerIsFollowing: false,
			isCraftskyProfile: true,
			postCount: 4,
			projectCount: 3,
			postsLast7Days: 2
		};
		state.observeProfile(baseline);
		const standard = post();
		state.accept(standard);
		state.accept(standard);
		expect(state.profileStats(baseline)).toMatchObject({
			postCount: 5,
			projectCount: 3,
			postsLast7Days: 3
		});
		const indexed = state.profileStats(baseline);
		state.observeProfile(indexed);
		expect(state.profileStats(indexed)).toEqual(indexed);
		state.accept(
			post('project', {
				project: { common: { craftType: 'social.craftsky.feed.defs#sewing' } }
			})
		);
		expect(state.profileStats(baseline)).toMatchObject({
			postCount: 5,
			projectCount: 4,
			postsLast7Days: 4
		});
		state.observeProfile(baseline); // An older concurrent response cannot undo the floor.
		state.accept(post('another'));
		expect(state.profileStats(baseline)).toMatchObject({
			postCount: 6,
			projectCount: 4,
			postsLast7Days: 5
		});
		state.accept(
			post('reply', { reply: { root: standard, parent: standard } })
		);
		state.accept(
			post('other-account', {
				author: { did: 'did:plc:bob', handle: 'bob.test' }
			})
		);
		expect(state.profileStats(baseline).postsLast7Days).toBe(5);
		expect(
			state.profileStats({ ...baseline, did: 'did:plc:bob' }).postsLast7Days
		).toBe(2);
		expect(
			state.profileStats({ ...baseline, postCount: undefined }).postCount
		).toBeUndefined();
		vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 30_001);
		try {
			expect(state.profileStats(baseline)).toEqual(baseline);
		} finally {
			vi.restoreAllMocks();
		}
	});
	it('bridges stale list reads without duplicate insertion after indexing', () => {
		const state = new Publications(owner),
			accepted = post();
		expect(state.merge([], () => true)).toEqual([]);
		state.accept(accepted);
		state.accept(accepted);
		expect(state.merge([], () => true)).toEqual([accepted]);
		expect(state.merge([accepted], () => true)).toEqual([accepted]);
	});
	it('trusts authoritative protected rows and newer record versions', () => {
		const state = new Publications(owner),
			accepted = post();
		state.accept(accepted);
		const protectedRow = {
			uri: accepted.uri,
			availability: 'blocked' as const,
			relationship: { state: 'blocked', revealable: false }
		};
		expect(state.merge([protectedRow], () => true)).toEqual([protectedRow]);
		const updated = {
			...accepted,
			cid: 'edited-cid',
			text: 'Edited',
			editedAt: new Date().toISOString()
		};
		expect(state.merge([updated], () => true)[0]).toEqual(updated);
		state.observe([updated]);
		expect(state.merge([], () => true)[0]).toEqual(updated);
	});
	it('keeps account ownership and expiry bounded without persisting private state', () => {
		const state = new Publications('did:plc:bob');
		state.accept(post());
		expect(state.posts).toEqual([]);
		const owned = new Publications(owner);
		owned.accept(post());
		vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 300001);
		try {
			expect(owned.merge([], () => true)).toEqual([]);
		} finally {
			vi.restoreAllMocks();
		}
	});
	it('offers only the accepted owner project detail until it expires or an authoritative read arrives', () => {
		const state = new Publications(owner);
		const accepted = post('accepted', {
			project: { common: { craftType: 'knitting' } }
		});
		state.accept(post('regular'), undefined, undefined, true);
		state.accept(post('ordinary-project', { project: accepted.project }));
		state.accept(accepted, undefined, undefined, true);
		expect(state.acceptedProjectDetail(owner, 'accepted')).toEqual(accepted);
		expect(
			state.acceptedProjectDetail('did:plc:bob', 'accepted')
		).toBeUndefined();
		expect(state.acceptedProjectDetail(owner, 'regular')).toBeUndefined();
		expect(
			state.acceptedProjectDetail(owner, 'ordinary-project')
		).toBeUndefined();
		vi.spyOn(Date, 'now').mockReturnValue(Date.now() + 300001);
		try {
			expect(state.acceptedProjectDetail(owner, 'accepted')).toBeUndefined();
		} finally {
			vi.restoreAllMocks();
		}
		state.observe([accepted]);
		expect(state.acceptedProjectDetail(owner, 'accepted')).toBeUndefined();
	});
	it('does not resurrect deleted confirmed records from a stale list', () => {
		const state = new Publications(owner),
			accepted = post();
		state.accept(accepted);
		state.remove(accepted.uri);
		expect(state.merge([accepted], () => true)).toEqual([]);
	});
	it('adds confirmed comments/replies and counters once without claiming unloaded replies are complete', () => {
		const state = new Publications(owner),
			root = post('root'),
			comment = post('comment', { reply: { root, parent: root } }),
			reply = post('reply', { reply: { root, parent: comment } });
		state.accept(comment, root);
		state.accept(reply, comment);
		state.accept(reply, comment);
		const comments = state.comments([], root.uri);
		expect(comments).toHaveLength(1);
		expect(comments[0].replies.items.map((item) => item.post.uri)).toEqual([
			reply.uri
		]);
		expect(comments[0].replies.loaded).toBe(false);
		expect(state.overlay(root)).toMatchObject({ replyCount: 1 });
		expect(state.overlay(comment)).toMatchObject({ replyCount: 1 });
	});
	it('honours primary craft and active filters for new project rows', () => {
		const project = post('project', {
			project: {
				common: {
					craftType: 'social.craftsky.feed.defs#knitting',
					additionalCrafts: [
						{ craftType: 'social.craftsky.feed.defs#crochet' }
					],
					status: 'defs#finished',
					colors: ['defs#blue'],
					pattern: { difficulty: 'defs#easy', selfDrafted: true }
				},
				details: {
					projectType: 'social.craftsky.project.defs#garment',
					yarnWeight: 'defs#dk'
				}
			}
		});
		expect(
			matchesProject(project, 'knitting', {
				status: ['defs#finished'],
				color: ['defs#blue'],
				patternDifficulty: ['defs#easy'],
				selfDrafted: true,
				projectType: ['social.craftsky.project.defs#garment']
			})
		).toBe(true);
		expect(matchesProject(project, 'crochet', {})).toBe(false);
		expect(
			matchesProject(project, 'knitting', { yarnWeight: ['defs#aran'] })
		).toBe(false);
	});
	it('requires one current pattern to satisfy both filters and includes mixed-method Knitting', () => {
		const project = post('project', {
			project: {
				common: {
					craftType: 'social.craftsky.feed.defs#knitting',
					pattern: { difficulty: 'defs#advanced', selfDrafted: true },
					patterns: [
						{ difficulty: 'defs#beginner', selfDrafted: true },
						{ difficulty: 'defs#advanced' }
					]
				},
				details: {
					$type: 'social.craftsky.project.knitting#details',
					methods: [
						'social.craftsky.project.knitting.defs#hand',
						'social.craftsky.project.knitting.defs#machine'
					]
				}
			}
		});
		expect(
			matchesProject(project, 'knitting', {
				patternDifficulty: ['defs#advanced']
			})
		).toBe(true);
		expect(
			matchesProject(project, 'knitting', {
				patternDifficulty: ['defs#advanced'],
				selfDrafted: true
			})
		).toBe(false);
		expect(
			matchesProject(project, 'knitting', {
				patternDifficulty: ['defs#beginner'],
				selfDrafted: true,
				knittingMethod: ['machine']
			})
		).toBe(true);
	});
	it('includes a narrower named item in a broad filter and leaves custom names to search', () => {
		const prefix = 'social.craftsky.project.sewing.defs#';
		const project = post('tote', {
			project: {
				common: { craftType: 'social.craftsky.feed.defs#sewing' },
				details: {
					$type: 'social.craftsky.project.sewing#details',
					projectType: 'social.craftsky.project.defs#accessory',
					projectSubtype: prefix + 'tote'
				}
			}
		});
		expect(
			matchesProject(project, 'sewing', { projectSubtype: [prefix + 'bag'] })
		).toBe(true);
		project.project!.details!.projectSubtype = 'my #bag';
		expect(matchesProject(project, 'sewing', { projectSubtype: ['bag'] })).toBe(
			false
		);
		expect(
			matchesProject(project, 'sewing', { projectType: ['accessory'] })
		).toBe(true);
	});
	it('matches a reclassified Felting subtype under its new type and the previously saved type', () => {
		const prefix = 'social.craftsky.project.defs#';
		const project = post('felting', {
			project: {
				common: { craftType: 'social.craftsky.feed.defs#felting' },
				details: {
					$type: 'social.craftsky.project.felting#details',
					projectType: prefix + 'artDecoration',
					projectSubtype: 'social.craftsky.project.felting#figurine'
				}
			}
		});
		const art = { projectType: ['artDecoration'] };
		const toys = { projectType: ['toyHobby'] };
		expect(matchesProject(project, 'felting', art)).toBe(true);
		expect(matchesProject(project, 'felting', toys)).toBe(false);
		project.project!.details!.projectType = prefix + 'toyHobby';
		expect(matchesProject(project, 'felting', art)).toBe(true);
		expect(matchesProject(project, 'felting', toys)).toBe(true);
	});
	it('keeps locally published posts in a mixed type and subtype filter when either choice matches', () => {
		const garment = 'social.craftsky.project.defs#garment';
		const accessory = 'social.craftsky.project.defs#accessory';
		const prefix = 'social.craftsky.project.sewing.defs#';
		const filters = { projectItem: [garment, prefix + 'tote'] };
		const sewing = (projectType: string, projectSubtype?: string) =>
			post('sewing', {
				project: {
					common: { craftType: 'social.craftsky.feed.defs#sewing' },
					details: {
						$type: 'social.craftsky.project.sewing#details',
						projectType,
						projectSubtype
					}
				}
			});
		expect(matchesProject(sewing(garment), 'sewing', filters)).toBe(true);
		expect(
			matchesProject(sewing(accessory, prefix + 'tote'), 'sewing', filters)
		).toBe(true);
		expect(
			matchesProject(sewing(accessory, prefix + 'backpack'), 'sewing', filters)
		).toBe(false);
	});
	it('uses a legacy Dyeing material only when the current project type is absent', () => {
		const details = {
			$type: 'social.craftsky.project.dyeing#details',
			materialForm: 'spunYarn'
		};
		const project = post('dyeing', {
			project: {
				common: { craftType: 'social.craftsky.feed.defs#dyeing' },
				details
			}
		});
		const filters = {
			projectItem: ['social.craftsky.project.dyeing#yarnThread']
		};
		expect(matchesProject(project, 'dyeing', filters)).toBe(true);
		project.project!.details = { ...details, projectType: null };
		expect(matchesProject(project, 'dyeing', filters)).toBe(false);
	});
	it('matches grouped technique selections and the effective needle size list', () => {
		const prefix = 'social.craftsky.project.knitting.defs#';
		const project = post('project', {
			project: {
				common: { craftType: 'social.craftsky.feed.defs#knitting' },
				details: {
					$type: 'social.craftsky.project.knitting#details',
					techniques: [
						{
							technique: prefix + 'colourwork',
							subtypes: [{ subtype: prefix + 'fairIsle' }]
						},
						{ technique: prefix + 'cables' }
					],
					needleSizesMm: [],
					needleSizeMm: '4.5mm'
				}
			}
		});
		expect(
			matchesProject(project, 'knitting', { techniqueSubtype: ['fairisle'] })
		).toBe(true);
		expect(
			matchesProject(project, 'knitting', {
				technique: ['cables'],
				techniqueSubtype: ['fairIsle']
			})
		).toBe(false);
		expect(
			matchesProject(project, 'knitting', {
				technique: ['colourwork'],
				techniqueSubtype: ['fairIsle']
			})
		).toBe(true);
		expect(
			matchesProject(project, 'knitting', { needleSizeMm: ['4.5mm'] })
		).toBe(false);
		delete project.project!.details!.needleSizesMm;
		expect(
			matchesProject(project, 'knitting', { needleSizeMm: ['4.5mm'] })
		).toBe(true);
	});
});

describe('indexed edits', () => {
	it('reports an exhausted background read once with its original failure', async () => {
		vi.useFakeTimers();
		vi.mocked(reportFailure).mockClear();
		const state = new Publications(owner);
		try {
			const failure = new TypeError('PRIVATE_CANARY');
			const load = vi.fn().mockRejectedValue(failure);
			state.watchEdit(
				'existing',
				{ acceptedCid: 'edited', changed: true },
				load
			);
			await vi.advanceTimersByTimeAsync(3000);
			expect(reportFailure).not.toHaveBeenCalled();
			await vi.runAllTimersAsync();
			expect(load).toHaveBeenCalledTimes(31);
			expect(reportFailure).toHaveBeenCalledExactlyOnceWith(
				failure,
				'post.edit.reconcile'
			);
		} finally {
			state.dispose();
			vi.useRealTimers();
		}
	});
	it('waits for the accepted CID, then replaces cached content everywhere without changing live interactions', async () => {
		vi.useFakeTimers();
		try {
			const state = new Publications(owner),
				original = post('existing');
			const edited = post('existing', {
				cid: 'accepted-edit',
				text: 'Edited text',
				editedAt: '2026-11-04T12:00:00Z'
			});
			const load = vi
				.fn()
				.mockResolvedValueOnce(original)
				.mockRejectedValueOnce(new Error('Read unavailable'))
				.mockResolvedValue(edited);
			state.watchEdit(
				original.rkey,
				{ acceptedCid: edited.cid, changed: true },
				load
			);
			await vi.advanceTimersByTimeAsync(0);
			expect(state.overlay(original)).toMatchObject({ text: 'Confirmed' });
			await vi.advanceTimersByTimeAsync(3000);
			expect(load).toHaveBeenCalledTimes(3);
			expect(
				state.merge(
					[{ ...original, likeCount: 7, viewerHasLiked: true }],
					() => true
				)[0]
			).toMatchObject({
				cid: edited.cid,
				text: 'Edited text',
				likeCount: 7,
				viewerHasLiked: true
			});
			expect(
				state.comments(
					[
						{
							post: original,
							placement: 'viewerAuthored',
							replies: { items: [], loaded: false }
						}
					],
					'root'
				)[0].post
			).toMatchObject({ text: 'Edited text' });
			const newer = {
				...edited,
				cid: 'even-newer',
				text: 'Newer edit',
				editedAt: '2026-11-04T12:01:00Z'
			};
			expect(state.overlay(newer)).toEqual(newer);
			const blocked = {
				uri: original.uri,
				availability: 'blocked' as const,
				relationship: { state: 'blocked', revealable: false }
			};
			expect(state.overlay(blocked)).toEqual(blocked);
			expect(state.merge([], () => true)).toEqual([]); // Editing never inserts an old post at the top.
			await vi.advanceTimersByTimeAsync(10000);
			expect(load).toHaveBeenCalledTimes(3);
			state.dispose();
		} finally {
			vi.useRealTimers();
		}
	});
	it('cancels obsolete reads on another edit, deletion and account teardown', async () => {
		vi.useFakeTimers();
		try {
			const state = new Publications(owner),
				original = post('existing');
			let finish!: (value: Post) => void;
			state.watchEdit(
				original.rkey,
				{ acceptedCid: 'first', changed: true },
				() => new Promise((resolve) => (finish = resolve))
			);
			const latest = { ...original, cid: 'second', text: 'Second edit' };
			state.watchEdit(
				original.rkey,
				{ acceptedCid: 'second', changed: true },
				async () => latest
			);
			await vi.advanceTimersByTimeAsync(0);
			finish({ ...original, cid: 'first', text: 'Obsolete edit' });
			await vi.advanceTimersByTimeAsync(0);
			expect(state.overlay(original)).toMatchObject({ text: 'Second edit' });
			state.remove(original.uri);
			expect(state.merge([original], () => true)).toEqual([]);
			const other = post('another');
			state.watchEdit(
				other.rkey,
				{ acceptedCid: 'later', changed: true },
				() => new Promise((resolve) => (finish = resolve))
			);
			state.dispose();
			finish({ ...other, cid: 'later', text: 'After logout' });
			await vi.advanceTimersByTimeAsync(10000);
			expect(state.overlay(other)).toEqual(other);
		} finally {
			vi.useRealTimers();
		}
	});
});
