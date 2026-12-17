<script lang="ts">
	import { UserFacingError } from '#lib/user-facing-error.ts';
	import { APITransport } from '#lib/api/transport.ts';
	import { reportFailure } from '../diagnostics/client.ts';
	import { usePrompt } from '../social/prompt';
	const ask = usePrompt();
	import type { CraftskyAPI, Profile } from '#lib/api/client.ts';
	import { getContext, onDestroy, untrack } from 'svelte';
	import CompactIdentity from '../social/CompactIdentity.svelte';
	import Avatar from '#lib/Avatar.svelte';
	import { colours } from './model.ts';
	import { disablePush, forgetPush } from '../push/client.ts';
	import { clearAccountChat } from './account-cleanup.ts';
	import { Work } from './work.svelte.ts';
	import Feedback from './Feedback.svelte';
	import type { Session } from './model.ts';
	import { visibleSettingsGroups } from './presentation.ts';
	import SettingsIcon from './SettingsIcon.svelte';
	import PlusTierIcon from '../shell/PlusTierIcon.svelte';
	import Preferences from './Preferences.svelte';
	import Connections from './Connections.svelte';
	import Account from './Account.svelte';
	import Billing from './Billing.svelte';
	import Instagram from './Instagram.svelte';
	import Business from './Business.svelte';
	import SettingsPageLayout from './SettingsPageLayout.svelte';
	import { subscriptionsEnabled } from '../shell/release-config';
	import { useSubscriptionFeature } from '../shell/subscription-feature';
	const premium = useSubscriptionFeature();
	let {
		api,
		path,
		session
	}: { api: CraftskyAPI; path: string[]; session: Session } = $props();
	let parts = $derived(
		path.includes('settings') ? path.slice(path.indexOf('settings') + 1) : path
	);
	let section = $derived(parts[0] || '');
	let instagramView = $derived(section === 'instagram' ? parts[1] : undefined);
	const externalLinks: Partial<Record<string, string>> = {
		help: 'https://lichen.wiki/@craftsky.social/craft-sky'
	};
	const menu = new Work('settings.SettingsWorkspace.action');
	let restricted = $state(false),
		profile = $state<Profile>();
	let theme = $state('Use device setting');
	const openAccounts = getContext<() => void>('craftsky-open-accounts');
	const paid = $derived(premium.allowed());
	const free = $derived(premium.access?.effectiveTier === 'free');
	function loadMenu() {
		void menu.load(
			async () => {
				const policy = await api.account.eligibility();
				const [me] =
					policy.state === 'eligible'
						? await Promise.all([
								api.profiles.me().catch((error) => {
									void reportFailure(
										error,
										'settings.SettingsWorkspace.profile'
									);
									return undefined;
								}),
								premium.access
									? undefined
									: premium.readAccess(api.billing.access).catch((error) => {
											void reportFailure(
												error,
												'settings.SettingsWorkspace.access'
											);
										})
							])
						: [];
				return { policy, me };
			},
			(value) => {
				restricted = value.policy.state === 'restricted';
				profile = value.me;
				try {
					const mode = localStorage.getItem('craftsky.theme');
					theme =
						mode === 'dark'
							? 'Dark'
							: mode === 'light'
								? 'Light'
								: 'Use device setting';
				} catch {}
			},
			'settings.SettingsWorkspace.loadMenu'
		);
	}
	$effect(() => {
		if (!section) untrack(loadMenu);
	});
	onDestroy(() => menu.dispose());
	let shownGroups = $derived(
		visibleSettingsGroups(restricted, premium.allowed('business'))
	);
	async function signOut() {
		if (
			!(await ask({
				title: 'Sign out?',
				detail: 'Sign out of this account?',
				confirmLabel: 'Sign out'
			}))
		)
			return;
		void menu.run(
			async () => {
				if (!session.id)
					throw new UserFacingError('Reopen Settings to sign out.');
				await disablePush(api, session.id).catch(() => {});
				await new APITransport(fetch, '/api/auth').request('POST', '/logout', {
					body: { accountId: session.id },
					response: 'empty'
				});
				await forgetPush(session.id).catch(() => {});
				try {
					clearAccountChat(localStorage, session.id, session.did);
				} catch {}
				location.assign('/feed');
			},
			() => {},
			'',
			'settings.SettingsWorkspace.signOut'
		);
	}
</script>

<SettingsPageLayout
	section={section || 'index'}
	backHref={instagramView
		? '/settings/instagram'
		: section
			? '/settings'
			: undefined}
	backLabel={instagramView ? 'Back to Instagram' : 'Back to Settings'}
>
	{#key `${session.did}:${section}`}
		{#if !section}
			<h1 class="workspace-heading">Settings</h1>
			<Feedback work={menu} reload={loadMenu} />
			{#if !menu.loading && !menu.error}
				<div
					class="settings-identity identity"
					style={`--profile-accent:${colours[profile?.customisation?.colour || 'cobalt'] || colours.cobalt}`}
				>
					<Avatar
						author={{
							did: session.did,
							handle: session.handle,
							displayName: profile?.displayName || session.handle,
							avatar: profile?.avatar
						}}
					/>
					<CompactIdentity
						author={{
							did: session.did,
							handle: session.handle,
							displayName: profile?.displayName,
							crafts: profile?.crafts || [],
							accountType: profile?.accountType,
							customisation: profile?.customisation
						}}
					/>
				</div>
				<button class="settings-tile" onclick={openAccounts}>
					<SettingsIcon name="switch" /><span class="tile-copy">
						Switch account
					</span><SettingsIcon name="chevron" size={24} />
				</button>
				{#if !restricted && subscriptionsEnabled()}<a
						class="panel subscription-callout"
						href="/settings/subscriptions"
					>
						<h2>
							<SettingsIcon name="subscription" size={28} />{paid
								? 'Your CraftSky subscription'
								: free
									? 'Make more with CraftSky'
									: 'Subscriptions'}
						</h2>
						<p>
							{#if free}
								Unlock scheduling, saved folders and more with <strong>
									Plus
								</strong>
								or <strong>Business</strong>.
							{:else}
								Review your access and subscription details.
							{/if}
						</p>
					</a>{/if}
				{#each shownGroups as group}<section class="settings-group">
						<h2 class="section-label">{group.title}</h2>
						<nav class="nav-list" aria-label={group.title}>
							{#each group.items as [slug, label]}{@const external =
									externalLinks[slug]}<a
									class="settings-tile"
									class:coming-soon={!subscriptionsEnabled() &&
										slug === 'growth'}
									aria-label={!subscriptionsEnabled() && slug === 'growth'
										? label + ' is coming soon'
										: undefined}
									onclick={(event) => {
										if (slug === 'growth' && !premium.allowed()) {
											event.preventDefault();
											void premium.require(label);
										}
									}}
									href={external ??
										(slug === 'feedback'
											? '/feedback'
											: slug === 'safety'
												? '/safety'
												: slug === 'notifications'
													? '/notifications/settings'
													: slug === 'manage-feeds'
														? '/feed/manage?from=settings'
														: `/settings/${slug}`)}
									target={external ? '_blank' : undefined}
									rel={external ? 'noopener noreferrer' : undefined}
								>
									<span class="tile-leading">
										<SettingsIcon
											name={slug === 'manage-feeds' ? 'adjustments' : slug}
										/>{#if subscriptionsEnabled() && free && slug === 'growth'}<span
												class="plus-mark"
												aria-hidden="true"
												data-plus-badge
											>
												<PlusTierIcon size={12} />
											</span>{/if}
									</span><span class="tile-copy">
										<span>{label}</span>{#if slug === 'appearance'}<small>
												{theme}
											</small>{:else if slug === 'instagram'}<small>
												Verify your account or privately import handles.
											</small>{/if}
									</span><SettingsIcon
										name={external ? 'external' : 'chevron'}
										size={24}
									/>
								</a>{/each}
						</nav>
					</section>{/each}
				<div class="settings-divider"></div>
				<button
					class="settings-tile danger"
					disabled={menu.busy}
					onclick={signOut}
				>
					<SettingsIcon name="logout" /><span class="tile-copy">Sign out</span>
				</button>
			{/if}
		{:else if !subscriptionsEnabled() && ['growth', 'subscriptions', 'billing', 'products', 'events', 'business'].includes(section)}<h1
				class="workspace-heading"
			>
				{section === 'growth' ? 'Growth' : 'Subscriptions'} is coming soon
			</h1>
			<p class="empty">
				This feature isn't available yet. We'll let you know when it launches.
			</p>
		{:else if ['appearance', 'customisation', 'languages', 'notifications', 'privacy', 'messaging'].includes(section)}<Preferences
				{api}
				{section}
				{session}
			/>
		{:else if ['followers', 'following', 'muted', 'blocked', 'growth'].includes(section)}<Connections
				{api}
				{section}
			/>
		{:else if ['account', 'moderation', 'about'].includes(section)}<Account
				{api}
				{session}
				{section}
				reference={parts[1]}
			/>
		{:else if ['subscriptions', 'billing'].includes(section)}<Billing
				{api}
				{session}
			/>
		{:else if section === 'instagram'}<Instagram
				{api}
				{session}
				view={instagramView}
			/>
		{:else if ['business', 'products', 'events'].includes(section)}<Business
				{api}
				{session}
				{section}
			/>
		{:else}<h1 class="workspace-heading">Page not found</h1>
			<p>Choose a page in <a href="/settings">Settings</a>.</p>{/if}
	{/key}
</SettingsPageLayout>
