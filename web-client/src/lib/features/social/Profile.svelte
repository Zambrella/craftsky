<script lang="ts">
	import CollectionStrip from '../collections/Strip.svelte';
	import BusinessIdentityIcon from './BusinessIdentityIcon.svelte';
	import ProfileShaderBackground from './ProfileShaderBackground.svelte';
	import { profileShaderStyle } from './profile-background-shader.ts';
	import { appendPage, reloadPages } from '#lib/pagination.ts';
	import { reportConfirmation } from '../moderation/report-confirmation';
	import {
		signInContext,
		protectAccountAction,
		type RequestSignIn
	} from '../browsing/account-action';
	import { notify } from './toasts.svelte';
	import { dragScroll } from '#lib/drag-scroll.ts';
	import ProfileLinkIcon from './ProfileLinkIcon.svelte';
	import ShareCardDialog from './ShareCardDialog.svelte';
	import RichText from './RichText.svelte';
	import { confirmExternalLink } from './prompt';
	import { contextMenu } from './context-menu';
	import { getContext, onMount, onDestroy, untrack } from 'svelte';
	import { Publications, publicationsContext } from './publications.svelte';
	import { profilePins } from './pins.svelte';
	import { page } from '$app/state';
	import {
		CraftskyAPI,
		APIError,
		newOperationKey,
		type Profile,
		type PostPresentation,
		type BusinessEvent
	} from '#lib/api/client.ts';
	import Avatar from '#lib/Avatar.svelte';
	import { safeURL } from '#lib/public.ts';
	import ImageGallery from './ImageGallery.svelte';
	import CraftBadge from '#lib/CraftBadge.svelte';
	import MemberPost from './MemberPost.svelte';
	import ReportForm from '../moderation/ReportForm.svelte';
	import type { ReportSubmission } from '#lib/api/types.ts';
	import type { ProfilePostPage } from '#lib/api/types.ts';
	import BusinessSummary from './BusinessSummary.svelte';
	import ProductCard from './ProductCard.svelte';
	import BusinessEventCard from './BusinessEventCard.svelte';
	import { reconcileProfile } from './saved-profile';
	import { Work } from './work.svelte';
	import Status from './Status.svelte';
	import Icon from '../shell/Icon.svelte';
	import EmptyState from './EmptyState.svelte';
	import CompactIdentity from './CompactIdentity.svelte';
	import ConfirmAction from './ConfirmAction.svelte';
	import LoadMore from '#lib/LoadMore.svelte';
	import { profileTabs, tabLabel, joinedAge } from './presentation';
	import { profileStyle, texture, safeLink } from './model';
	type PostTab = 'posts' | 'projects' | 'comments' | 'reposts';
	let {
		api,
		session,
		initial,
		id
	}: {
		api: CraftskyAPI;
		session?: { id: string; did: string; handle: string };
		id: string;
		initial?: {
			collections?: import('../../api/types').Page<
				import('../collections/model').Collection
			>;
			profile: Profile;
			posts: ProfilePostPage;
			events: { items: BusinessEvent[]; cursor?: string | null };
			tab: string;
		};
	} = $props();
	const snapshot = untrack(() => initial);
	const guest = $derived(api.audience === 'guest');
	const pins = $derived(profilePins(api));
	let seenPins = untrack(() => ({ ...pins.changes }));
	const requestSignIn = getContext<RequestSignIn | undefined>(signInContext);
	const work = new Work('social.Profile.action');
	const followWork = new Work('social.Profile.action');
	let avatarOpen = $state(false);

	const publications = getContext<Publications | undefined>(
		publicationsContext
	);
	let contentWork = $state(new Work('social.Profile.action'));
	const tabPages = new Map<
		string,
		{
			posts: PostPresentation[];
			events: BusinessEvent[];
			cursor?: string | null;
			pinnedPostUri?: string;
		}
	>();
	let loadedTab: string | undefined = snapshot?.tab;
	let shareCard = $state<Profile>();
	let shareReturnFocus = $state<HTMLElement>();
	let hydrated = $state(false);
	let profile = $state<Profile | undefined>(snapshot?.profile);
	const avatarURL = $derived(safeURL(profile?.avatar ?? undefined));
	if (snapshot) publications?.observeProfile(snapshot.profile);
	const displayedStats = $derived(
		profile ? publications?.profileStats(profile) || profile : undefined
	);
	let identityElement = $state<HTMLElement>();
	let headerCollapsed = $state(false);
	function updateHeader() {
		headerCollapsed =
			!!identityElement && identityElement.getBoundingClientRect().bottom <= 56;
	}
	$effect(() => {
		if (identityElement) updateHeader();
	});
	let posts = $state<PostPresentation[]>(snapshot?.posts.items || []),
		pinnedPostUri = $state(snapshot?.posts.pinnedPostUri),
		events = $state<BusinessEvent[]>(snapshot?.events.items || []),
		cursor = $state<string | null | undefined>(
			snapshot?.tab === 'events'
				? snapshot.events.cursor
				: snapshot?.posts.cursor
		);
	if (snapshot) {
		work.hasLoaded = true;
		untrack(() => {
			contentWork.hasLoaded = true;
		});
	}
	let reportLink = $state<string>();
	let reportOpen = $state(false);
	let confirmBlock = $state(false);
	let reveal = $state(false);
	let tabs = $derived(
		profile
			? profileTabs(profile, profile.did === session?.did)
			: ['posts', 'projects', 'comments', 'reposts']
	);
	let tab = $derived(
		[
			'posts',
			'projects',
			'comments',
			'reposts',
			'about',
			'events',
			'products'
		].includes(page.url.searchParams.get('tab') || '')
			? page.url.searchParams.get('tab')!
			: tabs[0]
	);
	const mergedPosts = $derived(
		publications?.merge(
			posts,
			(post) =>
				post.author.did === profile?.did &&
				(tab === 'comments'
					? !!post.reply
					: tab === 'projects'
						? !!post.project && !post.reply
						: tab === 'posts'
							? !post.reply && !post.project
							: false),
			tab === 'projects'
		) || posts
	);
	const displayedPosts = $derived.by(() => {
		if (!pinnedPostUri) return mergedPosts;
		const index = mergedPosts.findIndex((post) => post.uri === pinnedPostUri);
		return index > 0
			? [
					mergedPosts[index],
					...mergedPosts.slice(0, index),
					...mergedPosts.slice(index + 1)
				]
			: mergedPosts;
	});
	let generation = 0;
	onMount(() => {
		hydrated = true;
		if (snapshot) return;
		let timer: ReturnType<typeof setTimeout>;
		const delays = [400, 1000, 2500, 5000];
		function loadProfile() {
			void work.run(
				() => api.profiles.get(id),
				(value) => {
					const resolved =
						session?.did === value.did ? reconcileProfile(api, value) : value;
					profile = resolved;
					publications?.observeProfile(value);
					const delay = delays.shift();
					if (resolved !== value && delay !== undefined)
						timer = setTimeout(loadProfile, delay);
				},
				undefined,
				'social.Profile.profiles.get'
			);
		}
		loadProfile();
		return () => clearTimeout(timer);
	});
	onDestroy(() => {
		generation++;
		work.dispose();
		followWork.dispose();
		contentWork.dispose();
	});
	const profileDid = $derived(profile?.did);
	$effect(() => {
		const current = tab;
		if (!profileDid) return;
		untrack(() => {
			if (current === loadedTab) return;
			if (
				loadedTab &&
				contentWork.hasLoaded &&
				!contentWork.busy &&
				!contentWork.error
			)
				tabPages.set(loadedTab, { posts, events, cursor, pinnedPostUri });
			loadedTab = current;
			const revision = ++generation;
			contentWork.dispose();
			const pending = new Work('social.Profile.action');
			contentWork = pending;
			const cached = tabPages.get(current);
			cursor = cached?.cursor;
			pinnedPostUri = cached?.pinnedPostUri;
			posts = cached?.posts || [];
			events = cached?.events || [];
			if (cached || current === 'about' || current === 'products') {
				pending.hasLoaded = true;
				return;
			}
			if (current === 'events')
				void pending.run(
					() => api.business.profileEvents(id),
					(value) => {
						if (revision === generation) {
							events = value.items;
							cursor = value.cursor;
						}
					},
					undefined,
					'social.Profile.business.profileEvents'
				);
			else
				void pending.run(
					() => api.profiles.posts(id, current as PostTab),
					(value) => {
						if (revision === generation) acceptPosts(value);
					},
					undefined,
					'social.Profile.profiles.posts'
				);
		});
	});
	$effect(() => {
		if (!profileDid || profileDid !== session?.did) return;
		const changes = { ...pins.changes };
		untrack(() => {
			if (seenPins.standard !== changes.standard) invalidatePinTab('posts');
			if (seenPins.project !== changes.project) invalidatePinTab('projects');
			seenPins = changes;
		});
	});
	function invalidatePinTab(affected: 'posts' | 'projects') {
		tabPages.delete(affected);
		if (loadedTab !== affected) return;
		const revision = ++generation;
		contentWork.dispose();
		const pending = new Work('social.Profile.action');
		pending.hasLoaded = true;
		contentWork = pending;
		const count = posts.length;
		void pending.run(
			() => refreshPosts(affected, count),
			(value) => {
				if (revision === generation) acceptPosts(value);
			},
			undefined,
			'social.Profile.profiles.posts'
		);
	}
	function acceptPosts(value: ProfilePostPage) {
		publications?.observe(value.items);
		posts = value.items;
		cursor = value.cursor;
		pinnedPostUri = value.pinnedPostUri;
	}
	async function refreshPosts(current: PostTab, count: number) {
		const revision = generation;
		const target = api;
		const author = id;
		let pinned: string | undefined;
		const result = await reloadPages(
			async (after) => {
				if (revision !== generation)
					throw new DOMException('Profile changed', 'AbortError');
				const value = await target.profiles.posts(author, current, {
					cursor: after
				});
				if (!after) pinned = value.pinnedPostUri;
				return value;
			},
			1,
			postKey,
			count
		);
		return { ...result, pinnedPostUri: pinned };
	}
	const postKey = (post: PostPresentation) => post.uri ?? post;
	function more() {
		if (!cursor) return;
		const revision = generation;
		const current = tab;
		const after = cursor;
		if (current === 'events')
			void contentWork.run(
				() => api.business.profileEvents(id, { cursor: after }),
				(value) => {
					if (revision !== generation) return;
					events = [...events, ...value.items];
					cursor = value.cursor;
				},
				undefined,
				'social.Profile.more'
			);
		else
			void contentWork.run(
				async () => {
					try {
						const value = await api.profiles.posts(id, current as PostTab, {
							cursor: after
						});
						return {
							items: appendPage(posts, value.items, postKey),
							cursor: value.cursor,
							pinnedPostUri
						};
					} catch (error) {
						if (
							revision !== generation ||
							!(error instanceof APIError) ||
							error.code !== 'invalid_cursor'
						)
							throw error;
						return refreshPosts(current as PostTab, posts.length);
					}
				},
				(value) => {
					if (revision === generation) acceptPosts(value);
				},
				undefined,
				'social.Profile.more'
			);
	}

	function follow() {
		if (!profile) return;
		const key = newOperationKey(),
			following = profile.viewerIsFollowing;
		void followWork.run(
			() =>
				following
					? api.profiles.unfollow(id, key)
					: api.profiles.follow(id, key),
			(value) => {
				profile = value;
				publications?.observeProfile(value);
			},
			undefined,
			'social.Profile.follow'
		);
	}
	function relationship(action: 'mute' | 'block', confirmed = false) {
		if (!profile) return;
		const current = profile,
			key = newOperationKey();
		if (action === 'block' && !current.blocking && !confirmed) {
			confirmBlock = true;
			return;
		}
		void work.run(
			async () => {
				if (action === 'mute') {
					if (current.muted) await api.profiles.unmute(id);
					else await api.profiles.mute(id);
				} else {
					if (current.blocking) await api.profiles.unblock(id, key);
					else await api.profiles.block(id, key);
				}
				return api.profiles.get(id);
			},
			(value) => {
				profile = value;
				publications?.observeProfile(value);
				confirmBlock = false;
			},
			action === 'mute'
				? current.muted
					? 'Account unmuted.'
					: 'Account muted.'
				: current.blocking
					? 'Account unblocked.'
					: 'Account blocked.',
			'social.Profile.relationship'
		);
	}
	function report(submission: ReportSubmission) {
		const target = reportLink;
		void work.run(
			() =>
				target
					? api.profiles.reportLink(id, target, submission)
					: api.profiles.report(id, submission),
			() => {
				reportOpen = false;
				reportLink = undefined;
				notify(reportConfirmation, false, true);
			},
			undefined,
			'social.Profile.report'
		);
	}
</script>

{#if profile ? profile.did !== session?.did : ![session?.did, session?.handle].includes(id)}<div
		class="profile-navigation"
		class:collapsed={headerCollapsed}
		class:reference-background={(profileShaderStyle(
			profile?.customisation?.profileBackground
		) ?? -1) >= 6}
		style={profile ? profileStyle(profile.customisation) : undefined}
	>
		<a
			class="icon-button"
			href="/feed"
			aria-label="Back"
			onclick={(event) => {
				if (history.length > 1) {
					event.preventDefault();
					history.back();
				}
			}}
		>
			<Icon name="back" />
		</a>
	</div>{/if}
<svelte:window onscroll={updateHeader} />
{#if profile && headerCollapsed}<div class="profile-compact-header">
		<div
			class="compact-profile-identity"
			class:own-profile={profile.did === session?.did}
		>
			{#if avatarURL}<button
					class="avatar-trigger"
					aria-label="View profile picture"
					onclick={() => (avatarOpen = true)}
				>
					<Avatar author={profile} />
				</button>{:else}<Avatar author={profile} />{/if}<CompactIdentity
				author={profile}
			/>
		</div>
	</div>{/if}
<Status {work} skeleton="profile" showLoading={!profile} />{#if profile}<div
		class="profile member-profile"
		style={profileStyle(profile.customisation)}
	>
		<div class="profile-band">
			{#if profileShaderStyle(profile.customisation?.profileBackground) !== undefined}<ProfileShaderBackground
					style={profileShaderStyle(profile.customisation?.profileBackground)!}
					colour={profile.customisation?.colour ?? 'cobalt'}
				/>{/if}
			{#if texture(profile.customisation)}<span
					class="profile-texture"
					style:mask-image={texture(profile.customisation)}
					aria-hidden="true"
				></span>{/if}
		</div>
		<div class="profile-identity" bind:this={identityElement}>
			{#if avatarURL}<button
					class="avatar-trigger"
					aria-label="View profile picture"
					onclick={() => (avatarOpen = true)}
				>
					<Avatar author={profile} large />
				</button>{:else}
				<Avatar
					author={{
						did: profile.did,
						handle: profile.handle,
						displayName: profile.displayName || undefined,
						avatar: profile.avatar || undefined
					}}
					large
				/>{/if}
			<h1>
				{#if profile.accountType === 'business'}<span
						class="business-icon"
						role="img"
						aria-label="Business"
						title="Business"
					>
						<BusinessIdentityIcon
							size={24}
							customisation={profile.customisation}
						/>
					</span>{/if}
				{profile.displayName ||
					(profile.handle ? '@' + profile.handle : 'Account unavailable')}
			</h1>
			{#if profile.pronouns}<p class="pronouns">{profile.pronouns}</p>{/if}
			<p class="handle">
				{#if profile.displayName}@{profile.handle}{/if}
			</p>
			<ul class="chips">
				{#each profile.crafts || [] as craft}<li>
						<CraftBadge {craft} />
					</li>{/each}
			</ul>
		</div>
		<div class="profile-meta stack">
			<Status work={followWork} showLoading={false} />
			{#if !profile.isCraftskyProfile}<p class="muted non-member">
					Non CraftSky profile
				</p>{/if}
			{#if profile.moderation && !reveal}<div class="notice">
					<Icon name="shield" />
					<p>This profile has a content warning.</p>
					<button onclick={() => (reveal = true)}>Show profile</button>
				</div>{/if}
			{#if !profile.moderation || reveal}{#if profile.business}<BusinessSummary
						business={profile.business}
					/>{:else}<div
						class="profile-stats"
						role="group"
						aria-label="Profile summary"
					>
						{#if profile.isCraftskyProfile && profile.createdAt}<div>
								<Icon name="calendar" size={20} /><strong>
									{joinedAge(profile.createdAt)}
								</strong><span>Joined</span>
							</div>{/if}
						{#if displayedStats?.postsLast7Days !== undefined}<div>
								<Icon name="edit" size={20} /><strong>
									{displayedStats?.postsLast7Days} posts
								</strong><span>Last 7 days</span>
							</div>{/if}
						{#if displayedStats?.projectCount !== undefined}<div>
								<Icon name="drafts" size={20} /><strong>
									{displayedStats?.projectCount}
								</strong><span>Projects</span>
							</div>{/if}
					</div>{/if}{/if}
			<div
				class="actions profile-actions"
				onclickcapture={(event) =>
					protectAccountAction(guest, requestSignIn, event)}
			>
				{#if profile.did === session?.did}<a
						class="secondary-button"
						href="/profile/edit"
					>
						<Icon name="edit" />Edit profile
					</a><a
						class="icon-button settings-action"
						href="/settings"
						aria-label="Settings"
					>
						<Icon name="settings" />
					</a>
				{:else}{#if !profile.blocking && !profile.blockedBy}<button
							class="button"
							class:following={profile.viewerIsFollowing}
							disabled={work.busy ||
								followWork.busy ||
								!!work.retry ||
								!!followWork.retry}
							aria-busy={followWork.busy}
							onclick={follow}
						>
							{#if followWork.busy}<span
									class="follow-spinner"
									aria-hidden="true"
								></span>{/if}{profile.viewerIsFollowing ? 'Unfollow' : 'Follow'}
						</button><a
							class="icon-button message-action"
							href={'/messages/new?did=' + encodeURIComponent(profile.did)}
							aria-label="Message"
						>
							<Icon name="messages" />
						</a>{:else if profile.blocking}<button
							class="secondary-button"
							disabled={work.busy}
							onclick={() => relationship('block')}
						>
							Unblock
						</button>{/if}{/if}
				<details class="profile-menu" use:contextMenu>
					<summary class="icon-button" aria-label="More profile actions">
						<Icon name="more" />
					</summary>
					<button
						class="menu-backdrop"
						tabindex="-1"
						aria-label="Close profile menu"
						onclick={(event) => {
							event.currentTarget.closest('details')!.open = false;
						}}
					></button>
					<div class="menu-items">
						{#if profile.did === session?.did}
							<button
								data-public-action
								onclick={(event) => {
									shareReturnFocus =
										event.currentTarget
											.closest('details')
											?.querySelector('summary') ?? undefined;
									shareCard = profile;
								}}
							>
								<Icon name="shareCard" />Share card
							</button>
						{/if}

						<button
							data-public-action
							disabled={work.busy}
							onclick={() =>
								void work.run(
									() =>
										navigator.clipboard.writeText(
											'https://app.craftsky.social/profiles/' +
												encodeURIComponent(profile!.did)
										),
									undefined,
									'Link copied.'
								)}
						>
							<Icon name="link" />Copy link
						</button>
						<a
							href={'/messages/new?link=' +
								encodeURIComponent(
									'https://app.craftsky.social/profiles/' +
										encodeURIComponent(profile.did)
								)}
						>
							<Icon name="send" />Send via chat
						</a>
						{#if profile.did !== session?.did}<button
								data-public-action
								onclick={() => {
									const url =
										'https://app.craftsky.social/profiles/' +
										encodeURIComponent(profile!.did);
									void work.run(() =>
										navigator.share
											? navigator.share({ url })
											: navigator.clipboard.writeText(url)
									);
								}}
							>
								<Icon name="share" />Share
							</button>
							{#if !guest && !profile.blocking && !profile.blockedBy}
								<div class="profile-menu-divider"></div>
								<a
									href={'/profiles/' +
										encodeURIComponent(profile.did) +
										'/followers'}
								>
									<Icon name="profile" />Followers
								</a>
								<a
									href={'/profiles/' +
										encodeURIComponent(profile.did) +
										'/following'}
								>
									<Icon name="profile" />Following
								</a>
							{/if}
							<div class="profile-menu-divider"></div>
							{#if !profile.blocking && !profile.blockedBy}<button
									disabled={work.busy ||
										followWork.busy ||
										!!work.retry ||
										!!followWork.retry}
									onclick={() => relationship('mute')}
								>
									<Icon name="mute" />{profile.muted
										? 'Unmute account'
										: 'Mute account'}
								</button>{/if}<button
								class="destructive"
								disabled={work.busy ||
									followWork.busy ||
									!!work.retry ||
									!!followWork.retry}
								onclick={() => relationship('block')}
							>
								<Icon name="block" />{profile.blocking
									? 'Unblock account'
									: 'Block account'}
							</button><button
								data-public-action
								disabled={work.busy ||
									followWork.busy ||
									!!work.retry ||
									!!followWork.retry}
								onclick={() => {
									reportLink = undefined;
									reportOpen = true;
								}}
							>
								<Icon name="flag" />Report profile
							</button>{#each profile.links || [] as link}{#if !link.rkey && safeLink(link.url)}<button
										disabled={work.busy ||
											followWork.busy ||
											!!work.retry ||
											!!followWork.retry}
										onclick={() => {
											reportLink = link.uri.split('/').pop();
											reportOpen = true;
										}}
									>
										<Icon name="flag" />Report link {link.title || link.url}
									</button>{/if}{/each}{/if}
					</div>
				</details>
			</div>
			{#if !guest && profile.did !== session?.did && profile.mutualFollowerCount}<a
					class="mutual-link"
					href={'/profiles/' + encodeURIComponent(id) + '/mutual-followers'}
				>
					<Icon name="profile" size={18} />{profile.mutualFollowerCount} mutual followers
				</a>{/if}
			{#if !profile.moderation || reveal}{#if profile.description}<p
						class="profile-bio prose"
					>
						<RichText text={profile.description} detectPlainText />
					</p>{/if}
				<ul class="profile-links">
					{#each profile.links || [] as link}{#if safeLink(link.url)}<li>
								<a
									href={safeLink(link.url)}
									target="_blank"
									rel="ugc nofollow noopener noreferrer"
									onclick={confirmExternalLink}
								>
									<ProfileLinkIcon url={link.icon} />{link.title ||
										new URL(link.url).hostname}<Icon
										name="external"
										size={16}
									/>
								</a>
							</li>{/if}{/each}
				</ul>
			{/if}
		</div>
		{#if confirmBlock}<ConfirmAction
				title="Block this account?"
				detail="Blocking is public on the AT Protocol. You will no longer see or interact with each other’s content."
				confirmLabel="Block"
				busy={work.busy}
				onRetry={work.retry}
				onConfirm={() => relationship('block', true)}
				onCancel={() => (confirmBlock = false)}
			/>{/if}
		{#if reportOpen}<ReportForm
				showContactEmail={guest}
				subject={reportLink ? 'profile link' : 'profile'}
				busy={work.busy}
				onRetry={work.retry}
				onSubmit={report}
				onCancel={() => {
					reportOpen = false;
					reportLink = undefined;
				}}
			/>{/if}
		{#if !profile.blocking && !profile.blockedBy}{#key profile.did}<CollectionStrip
					initial={snapshot?.collections}
					{api}
					did={profile.did}
					owner={profile.did === session?.did}
				/>{/key}{/if}
		<nav class="tabs" use:dragScroll aria-label="Profile content">
			{#each tabs as item}<a
					href={'?tab=' + item}
					data-sveltekit-reset="false"
					aria-current={tab === item ? 'page' : undefined}
				>
					{tabLabel(item)}
				</a>{/each}
		</nav>
		<div class="profile-content">
			<Status
				work={contentWork}
				skeleton={tab === 'comments' ? 'comments' : 'posts'}
			/>
			{#if tab === 'about'}<section class="profile-about stack">
					{#if profile.business}<BusinessSummary
							business={profile.business}
							full
						/>{/if}{#if profile.createdAt}<div>
							<h3>Joined</h3>
							<p>
								{new Date(profile.createdAt).toLocaleDateString(undefined, {
									month: 'long',
									year: 'numeric'
								})}
							</p>
						</div>{/if}
				</section>
			{:else if tab === 'products'}<section class="product-grid">
					{#each profile.business?.products || [] as product}<ProductCard
							{product}
						/>{:else}<EmptyState
							title="Products"
							detail={profile.did === session?.did
								? 'Add featured products to help visitors find your work.'
								: 'No featured products yet.'}
							icon="business"
						>
							{#snippet actions()}{#if profile?.did === session?.did}<a
										href="/settings/products"
									>
										Manage products
									</a>{/if}{/snippet}
						</EmptyState>{/each}
				</section>
			{:else if tab === 'events'}<section class="events-list">
					{#each events as event}<BusinessEventCard
							{event}
						/>{:else}{#if !contentWork.busy && !contentWork.error}<EmptyState
								title="Upcoming events"
								detail={profile.did === session?.did
									? 'Add an event appearance to share what’s coming up.'
									: 'No upcoming events yet.'}
								icon="calendar"
							>
								{#snippet actions()}{#if profile?.did === session?.did}<a
											href="/settings/events"
										>
											Manage events
										</a>{/if}{/snippet}
							</EmptyState>{/if}{/each}
				</section>{:else}{#each displayedPosts as post, i (`${'uri' in post ? post.uri : i}`)}<MemberPost
						value={post}
						pinned={!!pinnedPostUri && post.uri === pinnedPostUri}
						flat={tab === 'comments'}
						{api}
						did={session?.did}
						onRemove={() => {
							posts = posts.filter((value) => value !== post);
						}}
					/>{:else}{#if !contentWork.busy}<EmptyState
							title={tabLabel(tab)}
							detail="Nothing shared here yet."
							icon="drafts"
						/>{/if}{/each}{/if}
			{#if cursor}{#if guest && !hydrated}<a
						class="next"
						href={'/profiles/' +
							encodeURIComponent(id) +
							'?' +
							new URLSearchParams({ tab, cursor })}
					>
						Older {tab}
					</a>{:else}<LoadMore
						loading={contentWork.busy}
						autoLoad={tab !== 'events' && !contentWork.error}
						pageKey={JSON.stringify([id, tab, cursor])}
						loadingLabel={tab === 'events'
							? 'Loading more events'
							: 'Loading more posts'}
						onclick={more}
					/>{/if}{/if}
		</div>
	</div>{/if}

{#if shareCard && shareCard.did === profile?.did}
	<ShareCardDialog
		profile={shareCard}
		returnFocus={shareReturnFocus}
		onClose={() => (shareCard = undefined)}
	/>
{/if}
{#if avatarOpen && avatarURL}<ImageGallery
		images={[
			{
				fullsize: avatarURL,
				alt: `${profile?.displayName || profile?.handle || 'Account'} profile picture`
			}
		]}
		onclose={() => (avatarOpen = false)}
	/>{/if}

<style>
	.avatar-trigger {
		display: inline-flex;
		padding: 0;
		border: 0;
		border-radius: 50%;
		background: transparent;
		box-shadow: none;
		cursor: zoom-in;
	}
	.follow-spinner {
		width: 16px;
		height: 16px;
		border: 2px solid currentColor;
		border-right-color: transparent;
		border-radius: 50%;
		animation: follow-spin 1s linear infinite;
	}
	@keyframes follow-spin {
		to {
			transform: rotate(360deg);
		}
	}
	@media (prefers-reduced-motion: reduce) {
		.follow-spinner {
			animation: none;
		}
	}

	.profile-content {
		min-height: calc(100dvh - 106px);
	}

	.profile-menu .destructive {
		color: var(--red-ink);
	}
	.profile-compact-header {
		position: sticky;
		top: 0;
		height: 0;
		z-index: 19;
	}
	.compact-profile-identity {
		display: flex;
		align-items: center;
		gap: 10px;
		padding: 4px 16px 4px 64px;
		height: 56px;
		background: var(--paper);
		border-bottom: 1.5px solid var(--ink);
	}

	@media (min-width: 901px) {
		.compact-profile-identity.own-profile {
			padding-left: 16px;
		}
	}

	.profile-navigation {
		position: sticky;
		top: 0;
		height: 0;
		z-index: 20;
	}
	.profile-navigation .icon-button {
		position: relative;
		top: 4px;
		left: 4px;
		width: 48px;
		height: 48px;
		background: transparent;
		border: 0;
		box-shadow: none;
		color: var(--profile-foreground, white);
		border-radius: 50%;
	}
	.profile-navigation.reference-background:not(.collapsed) .icon-button {
		background: var(--paper);
		color: var(--ink);
	}
	.profile-navigation.collapsed .icon-button {
		color: var(--ink);
	}
	.profile-band {
		position: relative;
		overflow: hidden;
	}
	.profile-texture {
		position: absolute;
		inset: 0;
		background: var(--profile-texture-tint, #fff);
		opacity: 0.18;
		mask-repeat: repeat;
		mask-mode: alpha;
		image-rendering: pixelated;
		pointer-events: none;
	}

	.profile-meta {
		padding: 8px 16px 20px;
		gap: 16px;
	}
	.profile-bio {
		text-align: left;
		width: 100%;
		margin: 0;
		font-size: 15px;
	}
	.profile-stats {
		gap: 0;
		border: 1px solid var(--hairline);
		border-radius: 14px;
		padding: 12px 0;
		background: var(--surface);
		width: 100%;
	}
	.profile-stats > div {
		flex: 1;
		min-width: 0;
		display: grid;
		justify-items: center;
		gap: 4px;
	}
	.profile-stats > div + div {
		border-left: 1px solid var(--hairline);
	}
	.profile-stats :global(svg) {
		color: var(--primary);
	}
	.profile-stats strong {
		font-size: 16px;
		font-weight: 600;
	}
	.profile-stats span {
		font-size: 12px;
		color: var(--ink-2);
	}
	.profile-actions {
		width: 100%;
		max-width: none;
		align-self: center;
		align-items: center;
		flex-wrap: nowrap;
		gap: 12px;
	}
	.profile-actions > a,
	.profile-actions > button {
		display: inline-flex;
		align-items: center;
		justify-content: center;
		gap: 8px;
	}
	.profile-actions .following {
		color: var(--ink);
	}
	.profile-actions .icon-button {
		width: 44px;
		height: 44px;
		border: 1.5px solid var(--ink);
		border-radius: 12px;
		background: var(--surface);
		box-shadow: 2px 2px var(--shadow);
	}
	.profile-actions summary {
		cursor: pointer;
		list-style: none;
	}
	.profile-actions summary::-webkit-details-marker {
		display: none;
	}
	.profile-actions details {
		position: relative;
	}
	.mutual-link {
		background: transparent;
		border: 0;
		box-shadow: none;
		color: var(--primary);
		padding: 0;
		display: inline-flex;
		gap: 8px;
		align-self: center;
		align-items: center;
		font-size: 14px;
	}
	.profile-links {
		justify-content: flex-start;
		gap: 6px;
	}
	.profile-links li,
	.profile-links a {
		display: flex;
		align-items: center;
		gap: 8px;
	}
	.profile-links a {
		font-size: 14px;
	}
	.profile-identity :global(.profile-avatar) {
		width: 106px;
		height: 106px;
	}
	.profile-identity h1 {
		display: flex;
		justify-content: center;
		align-items: center;
		gap: 8px;
	}
	.business-icon {
		display: inline-flex;
		flex-shrink: 0;
	}
	.profile-identity {
		margin-top: -53px;
	}
	.profile-identity h1 {
		margin-top: 19px;
		font-size: 28px;
	}
	.member-profile > .tabs {
		position: sticky;
		top: var(--app-bar-height);
		z-index: 6;
		background: var(--paper);
		margin-top: 0;
		min-height: 48px;
	}
	.product-grid,
	.events-list {
		display: grid;
		grid-template-columns: 1fr;
		padding: 16px;
		gap: 12px;
	}
	.profile-about {
		padding: 16px;
		gap: 20px;
	}
	.profile-about h3 {
		font-size: 12px;
		line-height: 1.2;
		letter-spacing: 1.68px;
		color: var(--ink-2);
		font-weight: 600;
		margin: 0 0 4px;
	}
	.profile-about p {
		margin: 0;
		font-size: 14px;
		line-height: 1.5;
	}

	.profile-actions > .button,
	.profile-actions > .secondary-button {
		flex: 1;
		min-height: 48px;
		font-size: 16px;
	}
	.profile-identity .chips :global(.craft-badge) {
		background: var(--profile-soft, var(--primary-soft));
		border: 0;
		padding: 6px 12px;
		font-size: 14px;
	}
	.profile-identity .chips :global(.craft-icon) {
		width: 18px;
		height: 18px;
	}
	.profile-actions > .secondary-button {
		min-height: 48px;
		padding: 10px 24px;
		font-size: 16px;
		border: 1.5px solid var(--ink);
		box-shadow: 3px 3px var(--shadow);
		color: var(--ink);
	}
	.profile-actions .settings-action,
	.profile-actions .message-action {
		border-radius: 50%;
	}
	.profile-actions .following,
	.profile-actions > .secondary-button,
	.profile-actions .settings-action,
	.profile-actions .message-action,
	.profile-actions summary.icon-button {
		background: light-dark(
			var(--profile-soft, var(--primary-soft)),
			var(--surface)
		);
	}
	.profile-actions summary.icon-button {
		border: 0;
		box-shadow: none;
		border-radius: 50%;
		width: 40px;
		height: 40px;
	}
</style>
