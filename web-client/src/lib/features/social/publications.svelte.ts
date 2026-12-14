import type {
	Post,
	PostPresentation,
	CommentItem,
	PostEditResult,
	Profile,
	ProjectUpdateSource
} from '#lib/api/types.ts';
import { visible } from './model';
import { craftKey } from './craft-feeds';
import { effectivePatterns } from '../composer/model';
import { craftChoice, projectOptionFor } from '../composer/project-options';
import {
	isNewCraftFilter,
	matchesCraftDetailFilters
} from './craft-detail-filters';
import { matchesNamedProjectItem } from './filter-model';
import { reportFailure } from '../diagnostics/client.ts';
import type { ProjectFilters } from '#lib/api/types.ts';
export const publicationsContext = Symbol('confirmed-publications');

/** PDS-confirmed writes bridge the delay before list reads observe the new record. */
export class Publications {
	posts = $state<Post[]>([]);
	removed = $state<string[]>([]);
	private counters = $state<
		Record<string, { replyCount: number; quoteCount: number }>
	>({});
	private profileBaseline?: Profile;
	private profileFloor = $state<
		{ value: Profile; expiresAt: number } | undefined
	>();

	/** Only authoritative profile reads establish a baseline for later writes. */
	observeProfile(profile: Profile) {
		if (profile.did === this.did) this.profileBaseline = profile;
	}
	profileStats(profile: Profile): Profile {
		const floor = this.profileFloor;
		if (profile.did !== this.did || !floor || Date.now() >= floor.expiresAt)
			return profile;
		const maximum = (value: number | undefined, minimum: number | undefined) =>
			value === undefined || minimum === undefined
				? value
				: Math.max(value, minimum);
		return {
			...profile,
			postCount: maximum(profile.postCount, floor.value.postCount),
			postsLast7Days: maximum(
				profile.postsLast7Days,
				floor.value.postsLast7Days
			),
			projectCount: maximum(profile.projectCount, floor.value.projectCount)
		};
	}
	private acceptProfileStats(post: Post, updatesExistingProject: boolean) {
		if (post.reply || !this.profileBaseline) return;
		const current = this.profileStats(this.profileBaseline);
		const increment = (value: number | undefined) =>
			value === undefined ? undefined : value + 1;
		this.profileFloor = {
			value: {
				...current,
				postCount: post.project
					? current.postCount
					: increment(current.postCount),
				postsLast7Days: increment(current.postsLast7Days),
				projectCount:
					post.project && !updatesExistingProject
						? increment(current.projectCount)
						: current.projectCount
			},
			expiresAt: Date.now() + 30_000
		};
	}
	private acceptedAt = new Map<string, number>();
	private projectDetails = new Set<string>();
	private projectUpdates = $state<Record<string, ProjectUpdateSource>>({});
	private edits = $state<Record<string, Post>>({});
	private editChecks = new Map<string, () => void>();

	/** Follow the accepted CID across navigation; stale index reads are not success. */
	watchEdit(
		rkey: string,
		result: PostEditResult,
		load: () => Promise<PostPresentation>
	) {
		const uri = `at://${this.did}/social.craftsky.feed.post/${rkey}`;
		this.editChecks.get(uri)?.();
		let cancelled = false;
		let timer: ReturnType<typeof setTimeout> | undefined;
		const cancel = () => {
			cancelled = true;
			clearTimeout(timer);
		};
		this.editChecks.set(uri, cancel);
		const finish = () => {
			cancel();
			if (this.editChecks.get(uri) === cancel) this.editChecks.delete(uri);
		};
		const check = async (attempt = 0) => {
			try {
				const post = await load();
				if (cancelled || this.removed.includes(uri)) return;
				if (
					visible(post) &&
					post.uri === uri &&
					post.author.did === this.did &&
					post.cid === result.acceptedCid
				) {
					this.edits[uri] = post;
					const oldest = Object.keys(this.edits);
					if (oldest.length > 50) delete this.edits[oldest[0]];
					this.observe([post]);
					finish();
					return;
				}
			} catch (error) {
				if (!cancelled && attempt >= 30)
					void reportFailure(error, 'post.edit.reconcile');
				// A background read failure does not change the accepted write outcome.
			}
			if (cancelled) return;
			if (attempt >= 30) finish();
			else
				timer = setTimeout(
					() => void check(attempt + 1),
					attempt === 0 ? 1000 : 2000
				);
		};
		void check();
	}
	dispose() {
		for (const cancel of this.editChecks.values()) cancel();
		this.editChecks.clear();
	}
	constructor(readonly did: string) {}
	private recent() {
		return this.posts.filter(
			(post) => Date.now() - (this.acceptedAt.get(post.uri) || 0) < 300000
		);
	}
	acceptedProjectDetail(did: string, rkey: string): Post | undefined {
		if (did !== this.did) return;
		return this.recent().find(
			(post) => post.rkey === rkey && this.projectDetails.has(post.uri)
		);
	}
	forgetAcceptedProjectDetail(did: string, rkey: string) {
		const accepted = this.acceptedProjectDetail(did, rkey);
		if (accepted) this.projectDetails.delete(accepted.uri);
	}
	observe(values: PostPresentation[]) {
		for (const value of values) {
			if (value.uri) this.projectDetails.delete(value.uri);
		}
		const latest = new Map(
			values.filter(visible).map((post) => [post.uri, post])
		);
		for (const [uri, observed] of latest) {
			const edit = this.edits[uri];
			if (
				edit &&
				observed.cid !== edit.cid &&
				(observed.editedAt || '') > (edit.editedAt || '')
			)
				this.edits[uri] = observed;
		}
		if (
			this.posts.some((post) => {
				const observed = latest.get(post.uri);
				return (
					observed &&
					observed.cid !== post.cid &&
					(observed.editedAt || '') >= (post.editedAt || '')
				);
			})
		)
			this.posts = this.posts.map((post) => {
				const observed = latest.get(post.uri);
				return observed && (observed.editedAt || '') >= (post.editedAt || '')
					? observed
					: post;
			});
	}
	accept(
		post: Post,
		context?: Post,
		projectUpdateSource?: ProjectUpdateSource,
		openProjectDetail = false
	) {
		if (
			post.author.did !== this.did ||
			this.posts.some((item) => item.uri === post.uri)
		)
			return;
		this.acceptProfileStats(post, !!projectUpdateSource);
		if (projectUpdateSource)
			this.projectUpdates[post.uri] = projectUpdateSource;
		if (openProjectDetail && post.project) this.projectDetails.add(post.uri);
		this.acceptedAt.set(post.uri, Date.now());
		this.posts = [post, ...this.posts].slice(0, 50);
		for (const uri of this.acceptedAt.keys())
			if (!this.posts.some((post) => post.uri === uri)) {
				this.acceptedAt.delete(uri);
				this.projectDetails.delete(uri);
				delete this.projectUpdates[uri];
			}
		if (
			context &&
			(post.reply?.parent.uri === context.uri ||
				post.quote?.uri === context.uri)
		) {
			const base = this.counters[context.uri] || {
				replyCount: context.replyCount,
				quoteCount: context.quoteCount
			};
			this.counters = {
				...this.counters,
				[context.uri]: {
					replyCount:
						Math.max(base.replyCount, context.replyCount) +
						(post.reply ? 1 : 0),
					quoteCount:
						Math.max(base.quoteCount, context.quoteCount) + (post.quote ? 1 : 0)
				}
			};
		}
	}
	remove(uri: string) {
		this.editChecks.get(uri)?.();
		this.editChecks.delete(uri);
		delete this.edits[uri];
		this.acceptedAt.delete(uri);
		this.projectDetails.delete(uri);
		delete this.projectUpdates[uri];
		this.posts = this.posts.filter((item) => item.uri !== uri);
		this.removed = [...this.removed, uri].slice(-100);
	}
	overlay(value: PostPresentation): PostPresentation {
		if (!visible(value)) return value; // Authoritative privacy/moderation always wins.
		const edit = this.edits[value.uri];
		// Keep live counters/viewer interaction state; replace only stale record content.
		const post =
			edit &&
			value.cid !== edit.cid &&
			(value.editedAt || '') <= (edit.editedAt || '')
				? {
						...value,
						...edit,
						likeCount: value.likeCount,
						replyCount: value.replyCount,
						repostCount: value.repostCount,
						quoteCount: value.quoteCount,
						viewerHasLiked: value.viewerHasLiked,
						viewerHasSaved: value.viewerHasSaved,
						viewerHasReplied: value.viewerHasReplied,
						viewerHasReposted: value.viewerHasReposted
					}
				: value;
		const counts = this.counters[post.uri];
		return counts
			? {
					...post,
					replyCount: Math.max(post.replyCount, counts.replyCount),
					quoteCount: Math.max(post.quoteCount, counts.quoteCount)
				}
			: post;
	}
	merge(
		values: PostPresentation[],
		include: (post: Post) => boolean,
		groupedProjects = false
	): PostPresentation[] {
		const uris = new Set(values.map((item) => item.uri));
		const pendingReplacements = groupedProjects
			? new Set(
					Object.values(this.projectUpdates).flatMap((update) => [
						update.makeUri,
						update.previousUri
					])
				)
			: undefined;
		return [
			...this.recent().filter(
				(item) =>
					include(item) &&
					!uris.has(item.uri) &&
					(!groupedProjects ||
						(!this.projectUpdates[item.uri] &&
							!pendingReplacements?.has(item.uri)))
			),
			...values
		]
			.filter((item) => !item.uri || !this.removed.includes(item.uri))
			.map((item) => this.overlay(item));
	}
	comments(values: CommentItem[], root: string): CommentItem[] {
		const present = new Set(values.map((item) => item.post.uri));
		const fresh: CommentItem[] = this.recent()
			.filter(
				(item) => item.reply?.parent.uri === root && !present.has(item.uri)
			)
			.map((post) => ({
				post,
				placement: 'viewerAuthored',
				replies: { items: [], loaded: false }
			}));
		return [...fresh, ...values]
			.filter((item) => !this.removed.includes(item.post.uri || ''))
			.map((item) => {
				const parents = new Set([
					item.post.uri,
					...item.replies.items.map((reply) => reply.post.uri)
				]);
				const replies = this.merge(
					item.replies.items.map((reply) => reply.post),
					(post) => !!post.reply && parents.has(post.reply.parent.uri)
				);
				return {
					...item,
					post: this.overlay(item.post),
					replies: {
						...item.replies,
						loaded: item.replies.loaded,
						items: replies.map((post) => ({
							...item.replies.items.find(
								(reply) => reply.post.uri === post.uri
							),
							post
						}))
					}
				};
			});
	}
}

/** Only the primary craft controls craft-feed membership, matching AppView. */
export function matchesProject(
	post: Post,
	craft: string,
	filters: ProjectFilters
) {
	const project = post.project;
	if (
		!project ||
		post.reply ||
		craftKey(project.common.craftType) !== craftKey(craft)
	)
		return false;
	const difficulties = filters.patternDifficulty;
	const desiredDifficulties = Array.isArray(difficulties)
		? difficulties
		: difficulties
			? [difficulties]
			: [];
	const selfDrafted =
		filters.selfDrafted === true || filters.selfDrafted === 'true';
	const patterns = effectivePatterns(
		project.common.patterns,
		project.common.pattern
	);
	if (
		(desiredDifficulties.length || selfDrafted) &&
		!patterns.some(
			(pattern) =>
				(!selfDrafted || pattern.selfDrafted === true) &&
				(!desiredDifficulties.length ||
					(pattern.difficulty &&
						desiredDifficulties.some(
							(difficulty) =>
								typeof difficulty === 'string' &&
								craftKey(difficulty) === craftKey(pattern.difficulty ?? '')
						)))
		)
	)
		return false;
	if (!matchesCraftDetailFilters(project.details, craft, filters)) return false;
	const fields: Record<string, unknown> = {
		...project.details,
		status: project.common.status,
		color: project.common.colors,
		designTag: project.common.designTags
	};
	return Object.entries(filters).every(([key, selected]) => {
		if (
			key === 'selfDrafted' ||
			key === 'patternDifficulty' ||
			isNewCraftFilter(key)
		)
			return true;
		const desired = Array.isArray(selected) ? selected : [selected];
		if (key === 'projectItem') {
			const details = project.details;
			if (!details || details.$type !== craftChoice(craft)?.detailsType)
				return false;
			let type = details.projectType;
			if (
				craftKey(craft) === 'dyeing' &&
				!Object.hasOwn(details, 'projectType')
			) {
				const material = details.materialForm;
				type =
					typeof material === 'string' && /^[a-z0-9]+$/i.test(material)
						? `social.craftsky.project.dyeing#${material}`
						: material;
			}
			return desired.some((value) => {
				if (typeof value !== 'string') return false;
				if (projectOptionFor(value)?.family === 'projectType') {
					return (
						matchesNamedProjectItem(type, value) ||
						(typeof type === 'string' &&
							matchesNamedProjectItem(details.projectSubtype, value))
					);
				}
				return matchesNamedProjectItem(details.projectSubtype, value);
			});
		}
		if (key === 'projectType' || key === 'projectSubtype') {
			const details = project.details;
			if (!details) return false;
			const values = [details.projectSubtype];
			if (key === 'projectType') {
				values.push(
					craftKey(craft) === 'dyeing' && !Object.hasOwn(details, 'projectType')
						? details.materialForm
						: details.projectType
				);
			}
			return desired.some(
				(value) =>
					typeof value === 'string' &&
					values.some((actual) => matchesNamedProjectItem(actual, value))
			);
		}
		const actual = Array.isArray(fields[key])
			? (fields[key] as unknown[])
			: [fields[key]];
		return desired.some(
			(value) =>
				typeof value === 'string' &&
				actual.some(
					(candidate) =>
						typeof candidate === 'string' &&
						craftKey(candidate) === craftKey(value)
				)
		);
	});
}
