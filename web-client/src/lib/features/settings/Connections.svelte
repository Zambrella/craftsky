<script lang="ts">
	import { appendPage } from '#lib/pagination.ts';
	import { useSubscriptionFeature } from '../shell/subscription-feature';
	const premium = useSubscriptionFeature();
	import { usePrompt } from '../social/prompt';
	const ask = usePrompt();
	import { onMount, onDestroy, untrack } from 'svelte';
	import {
		APIError,
		newOperationKey,
		type Author,
		type CraftskyAPI,
		type FollowerGrowth,
		type FollowerGrowthPeriod
	} from '#lib/api/client.ts';
	import { title } from './model.ts';
	import Avatar from '#lib/Avatar.svelte';
	import { Work } from './work.svelte.ts';
	import Feedback from './Feedback.svelte';
	import ConnectionsSkeleton from './ConnectionsSkeleton.svelte';
	import LoadMore from '#lib/LoadMore.svelte';
	import { followerChart } from './native-settings.ts';
	import CompactIdentity from '../social/CompactIdentity.svelte';
	import EmptyState from '../social/EmptyState.svelte';
	let {
		api,
		section,
		profileId
	}: { api: CraftskyAPI; section: string; profileId?: string } = $props();
	function relationships(cursor?: string) {
		return profileId && (kind === 'followers' || kind === 'following')
			? api.profiles.profileRelationships(profileId, kind, { cursor })
			: api.profiles.relationships(kind, { cursor });
	}
	const work = new Work('settings.Connections.action');
	let loaded = $state(false);
	let loadingMore = $state(false);
	let items = $state<Author[]>([]),
		cursor = $state<string | null>(null),
		total = $state<number | null>(null);
	const periods = {
		'7d': '7 days',
		'30d': '30 days',
		'1y': '1 year'
	} satisfies Record<FollowerGrowthPeriod, string>;
	const periodOptions: FollowerGrowthPeriod[] = ['7d', '30d', '1y'];
	const countFormat = new Intl.NumberFormat();
	let period = $state<FollowerGrowthPeriod>('30d');
	let growth = $state<FollowerGrowth>();
	let totalSnapshot =
		$state<
			Pick<FollowerGrowth, 'latestFollowerCount' | 'latestSnapshotDate'>
		>();
	let growthRequest = $state(0);
	let refreshingAccess = $state(false);
	const access = $derived(premium.access);
	const allowsPlus = $derived(premium.allowed());

	$effect(() => {
		if (section !== 'growth') return;
		if (!allowsPlus) {
			growth = undefined;
			totalSnapshot = undefined;
			return;
		}
		const selected = period;
		void growthRequest;
		const controller = new AbortController();
		untrack(() => void loadGrowth(selected, controller.signal));
		return () => controller.abort();
	});
	let query = $state('');
	let chartWidth = $state(600);
	const selectedGrowth = $derived(
		growth?.period === period ? growth : undefined
	);
	const chart = $derived(
		selectedGrowth
			? followerChart(selectedGrowth.points, selectedGrowth.period, chartWidth)
			: undefined
	);
	const missingDays = $derived(
		selectedGrowth?.points.filter((point) => point.count === null).length ?? 0
	);
	const latestObservedCount = $derived(
		selectedGrowth?.points.findLast((point) => point.count !== null)?.count
	);
	const missingDaysLabel = $derived(
		missingDays === 1
			? '1 day has no observation'
			: `${countFormat.format(missingDays)} days have no observation`
	);
	const changeLabel = $derived.by(() => {
		const change = selectedGrowth?.netChange;
		if (change == null) return 'Not enough history';
		if (change === 0) return 'No change';
		return `${change > 0 ? 'Up' : 'Down'} ${countFormat.format(Math.abs(change))}`;
	});
	function formatDate(value: string, style: 'day' | 'month' | 'axis' = 'day') {
		const date = new Date(value + 'T00:00:00Z');
		return Number.isFinite(date.getTime())
			? new Intl.DateTimeFormat(undefined, {
					month: 'short',
					day: style !== 'month' ? 'numeric' : undefined,
					year: style !== 'axis' ? 'numeric' : undefined,
					timeZone: 'UTC'
				}).format(date)
			: value;
	}
	const kind = $derived(
		section === 'muted'
			? 'mutes'
			: section === 'blocked'
				? 'blocks'
				: (section as 'followers' | 'following')
	);
	const initialListLoading = $derived(
		work.loading && !loaded && ['followers', 'following'].includes(kind)
	);
	let filtered = $derived(
		items.filter((p) =>
			`${p.handle} ${p.displayName || ''}`
				.toLowerCase()
				.includes(query.toLowerCase())
		)
	);
	function load() {
		return work.load(
			() => relationships(),
			(value) => {
				loaded = true;
				items = value.items;
				cursor = value.cursor || null;
				total = value.totalCount;
			},
			'settings.Connections.load'
		);
	}
	function loadGrowth(selected: FollowerGrowthPeriod, signal: AbortSignal) {
		growth = undefined;
		return work.load(
			async () => {
				try {
					return await api.profiles.followerGrowth(selected, signal);
				} catch (error) {
					if (
						!signal.aborted &&
						error instanceof APIError &&
						error.status === 403
					)
						totalSnapshot = undefined;
					throw error;
				}
			},
			(data) => {
				if (signal.aborted) return;
				growth = data;
				const { latestFollowerCount, latestSnapshotDate } = data;
				totalSnapshot = { latestFollowerCount, latestSnapshotDate };
			},
			'settings.Connections.load'
		);
	}
	async function refreshAccess() {
		if (refreshingAccess) return;
		refreshingAccess = true;
		try {
			await premium.refresh?.();
		} finally {
			refreshingAccess = false;
		}
	}
	async function more() {
		const next = cursor;
		if (!next || loadingMore || work.busy || work.retry) return;
		await work.run(
			async () => {
				loadingMore = true;
				try {
					return await relationships(next);
				} finally {
					loadingMore = false;
				}
			},
			(value) => {
				items = appendPage(items, value.items, (item) => item.did);
				cursor = value.cursor || null;
			},
			'',
			'settings.Connections.more'
		);
	}
	function remove(profile: Author) {
		const id = profile.did;
		const key = newOperationKey();
		const request = async () => {
			if (kind === 'mutes') await api.profiles.unmute(id);
			else if (kind === 'blocks') await api.profiles.unblock(id, key);
			else await api.profiles.unfollow(id, key);
		};
		void work.run(
			request,
			() => {
				items = items.filter((p) => p.did !== id);
				if (total !== null) total = Math.max(0, total - 1);
			},
			kind === 'mutes'
				? 'Account unmuted.'
				: kind === 'blocks'
					? 'Account unblocked.'
					: 'Unfollowed.',
			'settings.Connections.remove'
		);
	}
	onMount(() => {
		if (section !== 'growth') void load();
	});
	onDestroy(() => work.dispose());
</script>

<h1 class="workspace-heading">
	{section === 'growth'
		? 'Growth'
		: section === 'muted'
			? 'Muted accounts'
			: section === 'blocked'
				? 'Blocked accounts'
				: `${title(section)} (${total ?? 0})`}
</h1>
{#if initialListLoading}<ConnectionsSkeleton
	/>{:else if section !== 'growth'}<Feedback {work} reload={load} />{/if}
{#if section === 'growth'}
	<section class="growth-page">
		{#if allowsPlus}
			{#if totalSnapshot?.latestFollowerCount != null}<div
					class="follower-total"
				>
					<strong class="metric">
						{countFormat.format(totalSnapshot.latestFollowerCount)}
					</strong>
					<p class="muted">followers</p>
					{#if totalSnapshot.latestSnapshotDate}<p class="muted">
							Latest snapshot: {formatDate(totalSnapshot.latestSnapshotDate)}
						</p>{/if}
				</div>{/if}
			<h2>Trend</h2>
			<p class="muted">Craftsky followers. Updated daily. Dates are UTC.</p>
			<div class="segmented" role="group" aria-label="Growth period">
				{#each periodOptions as value (value)}<button
						aria-pressed={period === value}
						onclick={() => (period = value)}
					>
						{periods[value]}
					</button>{/each}
			</div>
			<Feedback {work} reload={() => growthRequest++} />
			{#if selectedGrowth}
				{#if chart}<p class="growth-change">{changeLabel}</p>
					<div class="growth-chart" bind:clientWidth={chartWidth}>
						<svg
							viewBox={`0 0 ${chartWidth} 240`}
							role="img"
							aria-label={[
								`Follower growth over ${periods[selectedGrowth.period]}`,
								latestObservedCount == null
									? undefined
									: `${countFormat.format(latestObservedCount)} followers`,
								changeLabel,
								`From ${formatDate(selectedGrowth.rangeStart)} to ${formatDate(selectedGrowth.rangeEnd)}`,
								missingDays ? missingDaysLabel : undefined,
								'Exact daily values are available below'
							]
								.filter(Boolean)
								.join('. ')}
						>
							{#each chart.ticks as tick}<line
									x1="58"
									x2={chartWidth - 22}
									y1={tick.y}
									y2={tick.y}
									stroke="var(--hairline)"
								/><text x="46" y={tick.y + 4} text-anchor="end">
									{countFormat.format(tick.count)}
								</text>{/each}
							<rect
								x="58"
								y="20"
								width={Math.max(40, chartWidth - 80)}
								height="184"
								stroke="var(--hairline)"
								fill="none"
							/>
							{#each chart.paths as path}<path
									d={path}
									fill="none"
									stroke="var(--primary)"
									stroke-width="3"
									stroke-linecap="round"
								/>{/each}
							{#each chart.dots as point}<circle
									cx={point.x}
									cy={point.y}
									r="4"
									fill="var(--surface)"
									stroke="var(--primary)"
									stroke-width="2"
								/>{/each}
							{#each chart.dates as point, index}<text
									x={point.x}
									y="228"
									text-anchor={index === 0
										? 'start'
										: index === chart.dates.length - 1
											? 'end'
											: 'middle'}
								>
									{formatDate(
										point.date,
										selectedGrowth.period === '1y' ? 'month' : 'axis'
									)}
								</text>{/each}
						</svg>
					</div>
					<details>
						<summary>View daily counts</summary>
						<table>
							<thead><tr><th>Date</th><th>Followers</th></tr></thead><tbody>
								{#each selectedGrowth.points as point (point.date)}<tr>
										<td>{point.date}</td><td>
											{point.count === null
												? 'Unavailable'
												: countFormat.format(point.count)}
										</td>
									</tr>{/each}
							</tbody>
						</table>
					</details>{:else}<p class="empty">
						{selectedGrowth.availableFrom
							? 'No observations in this period'
							: 'No follower history yet'}
					</p>{/if}
				{#if selectedGrowth.availableFrom && selectedGrowth.availableFrom > selectedGrowth.rangeStart}
					<p class="muted">
						History available since {formatDate(selectedGrowth.availableFrom)}
					</p>
				{/if}
				{#if selectedGrowth.availableFrom && missingDays}
					<p class="muted">{missingDaysLabel}</p>
				{/if}
			{/if}
		{:else if access}<p>
				Follower growth is included with CraftSky Plus and Business.
			</p>
			<button class="action" onclick={() => premium.require('Growth')}>
				Learn about subscriptions
			</button>
		{:else}
			<p>Subscription access is unavailable.</p>
			<button
				class="action"
				disabled={refreshingAccess}
				onclick={refreshAccess}
			>
				Check subscription access
			</button>
		{/if}
	</section>
{:else if !work.loading && loaded}
	<section class="native-list relationship-list">
		{#each filtered as profile (profile.did)}<div class="row identity-row">
				<a
					class="identity profile-list-identity"
					href={`/profiles/${encodeURIComponent(profile.did)}`}
				>
					<Avatar author={profile} /><CompactIdentity author={profile} />
				</a>
				{#if kind === 'mutes' || kind === 'blocks'}<button
						disabled={work.busy || !!work.retry}
						onclick={async () => {
							if (
								kind === 'blocks' &&
								!(await ask({
									title: 'Unblock account?',
									detail: profile.handle
										? `Unblock @${profile.handle}?`
										: 'Unblock this account?',
									confirmLabel: 'Unblock'
								}))
							)
								return;
							remove(profile);
						}}
					>
						{kind === 'mutes'
							? 'Unmute'
							: kind === 'blocks'
								? 'Unblock'
								: 'Unfollow'}
					</button>{/if}
			</div>{:else}<EmptyState
				fill
				icon={section === 'muted'
					? 'muted'
					: section === 'blocked'
						? 'blocked'
						: 'followers'}
				title={query
					? 'No matching accounts.'
					: section === 'muted'
						? 'You have not muted any accounts.'
						: section === 'blocked'
							? 'You have not blocked any accounts.'
							: section === 'followers'
								? profileId
									? 'No followers yet'
									: 'No one follows you yet'
								: profileId
									? 'Not following anyone yet'
									: 'You are not following anyone'}
				detail="Nothing here yet."
			/>{/each}
		{#if cursor}<LoadMore
				loading={loadingMore}
				disabled={work.busy || !!work.retry}
				loadingLabel="Loading more accounts"
				onclick={() => void more()}
			/>{/if}
	</section>
{/if}

<style>
	.metric {
		font-size: 30px;
		line-height: 1.15;
		font-weight: 600;
		color: var(--primary);
	}
	.follower-total {
		text-align: center;
		padding: 8px 0 32px;
	}
	.growth-page {
		padding-top: 8px;
	}
	.growth-change {
		display: inline-block;
		padding: 4px 10px;
		border-radius: 999px;
		background: color-mix(in srgb, var(--primary) 10%, var(--paper));
		color: var(--primary);
		font-size: 14px;
	}
	.relationship-list > .row {
		padding: 4px 16px;
		min-height: 56px;
		border: 0;
	}
	.relationship-list > .row button {
		border: 0;
		background: transparent;
		color: var(--primary);
		padding: 8px 12px;
	}

	.growth-chart {
		width: 100%;
		height: 240px;
	}
	.growth-chart svg {
		width: 100%;
		height: 240px;
	}
	.growth-chart text {
		font:
			400 12px Outfit,
			sans-serif;
		fill: var(--ink-2);
	}
	.profile-list-identity {
		color: inherit;
		text-decoration: none;
		flex: 1;
		min-height: 40px;
	}
	.relationship-list :global(.avatar) {
		width: 41px;
		height: 41px;
	}

	summary {
		cursor: pointer;
		font-weight: 600;
		padding: 0.8rem 0;
	}
</style>
