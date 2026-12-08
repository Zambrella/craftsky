import type { AppNotification, Profile } from '#lib/api/types.ts';
import { postAddress, postRoute, visible } from './model';

export const notificationCategories = [
	['', 'All categories', 'activity'],
	['like', 'Likes', 'heart'],
	['follow', 'Follows', 'userPlus'],
	['reply', 'Comments & replies', 'comment'],
	['mention', 'Mentions', 'at'],
	['quote', 'Quotes', 'quotes'],
	['repost', 'Reposts', 'repost'],
	['instagramMatch', 'Instagram matches', 'instagramMatch'],
	['moderation', 'Moderation', 'shield']
] as const;

export function notificationCopy(item: AppNotification) {
	const type = item.type.replaceAll('_', '').toLowerCase();
	const subject =
		item.subjectPost && visible(item.subjectPost)
			? item.subjectPost
			: undefined;
	const sourceUnavailable =
		item.actor?.available === false ||
		item.contentAvailable === false ||
		!!(item.subjectPost && !subject);
	const subjectReply = subject?.reply;
	const subjectRole = !subjectReply
		? 'post'
		: subjectReply.parent.uri === subjectReply.root.uri
			? 'comment'
			: 'reply';
	const roleSource =
		type === 'quote'
			? item.quotedPreview?.role
			: type === 'reply'
				? subjectRole
				: (item.preview?.role ?? subjectRole);
	const role =
		roleSource === 'reply'
			? 'reply'
			: roleSource === 'comment'
				? 'comment'
				: 'post';
	const actions: Record<string, [string, string]> = {
		follow: ['followed you', 'userPlus'],
		like: [`liked your ${role}`, 'heart'],
		repost: [`reposted your ${role}`, 'repost'],
		quote: [`quoted your ${role}`, 'quotes'],
		reply: [
			role === 'post' ? 'commented on your post' : `replied to your ${role}`,
			'comment'
		],
		mention: [`mentioned you in a ${role}`, 'at'],
		instagrammatch: [
			'was found through your Instagram following',
			'instagramMatch'
		],
		moderation: ['Review an update to your account standing', 'shield']
	};
	const [action, icon] = actions[type] || ['New activity', 'activity'];
	const preview = sourceUnavailable
		? undefined
		: item.preview ||
			(type !== 'reply' && subject
				? { text: subject.text, projectTitle: subject.project?.common.title }
				: undefined);
	const contextText =
		type === 'reply' && !sourceUnavailable && subject
			? (subject.project?.common.title || subject.text)
					.replace(/\s+/g, ' ')
					.trim()
			: '';
	return {
		action: sourceUnavailable ? 'Activity unavailable' : action,
		icon: sourceUnavailable ? 'activity' : icon,
		interactive: !sourceUnavailable && !!actions[type],
		available: !sourceUnavailable,
		canFollow:
			!sourceUnavailable &&
			['follow', 'instagrammatch'].includes(type) &&
			!!item.actor &&
			!item.actor.blocking &&
			!item.actor.blockedBy,
		preview: preview?.projectTitle || preview?.text || '',
		previewTitle: preview?.projectTitle || '',
		previewText: preview?.text || '',
		quotedPreview:
			!sourceUnavailable && type === 'quote' ? item.quotedPreview : undefined,
		context: contextText
			? subject?.reply
				? `↳ You: “${contextText}”`
				: `↳ Your post: ${contextText}`
			: ''
	};
}

function notificationPostRoute(uri: string) {
	const address = postAddress(uri);
	if (address)
		return `/posts/${encodeURIComponent(address.did)}/${encodeURIComponent(address.rkey)}`;
}

/** Resolve the thread directly so routing a reply never substitutes its parent as the focus. */
export function notificationDestination(item: AppNotification) {
	if (item.caseReference)
		return '/settings/moderation/' + encodeURIComponent(item.caseReference);
	if (item.subjectPost && visible(item.subjectPost)) {
		const post = item.subjectPost;
		const root = post.reply && notificationPostRoute(post.reply.root.uri);
		const focus = item.reply?.uri || (root ? post.uri : undefined);
		return (
			(root || postRoute(post)) +
			(focus ? '?focus=' + encodeURIComponent(focus) : '')
		);
	}
	return (
		(item.uri && notificationPostRoute(item.uri)) ||
		(item.actor
			? '/profiles/' + encodeURIComponent(item.actor.did)
			: '/settings/account')
	);
}

/** Matches ProfileTabPolicy in the Flutter client. Explicit old deep links remain addressable. */
export function profileTabs(profile: Profile, own: boolean): string[] {
	const remaining = ['projects', 'comments', 'reposts'];
	if (
		profile.accountType !== 'business' ||
		profile.blocking ||
		profile.blockedBy
	)
		return ['posts', ...remaining];
	return [
		'posts',
		'about',
		...(own || profile.business?.products?.length ? ['products'] : []),
		...(own || profile.hasUpcomingEvents ? ['events'] : []),
		...remaining
	];
}

export const tabLabel = (tab: string) =>
	tab === 'events'
		? 'Upcoming events'
		: tab === 'comments'
			? 'Comments & replies'
			: tab[0].toUpperCase() + tab.slice(1);

export function joinedAge(createdAt: string, now = Date.now()): string {
	const days = Math.max(
		0,
		Math.floor((now - Date.parse(createdAt)) / 86400000)
	);
	if (!Number.isFinite(days)) return '';
	return days === 0
		? 'today'
		: days < 31
			? `${days}d`
			: days < 365
				? `${Math.floor(days / 30)}mo`
				: `${Math.floor(days / 365)}y`;
}
