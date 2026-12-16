import { craftBackgroundIds } from '../social/craft-icons';
import { label } from '../composer/project-options';

/** Order and labels mirror Flutter SettingsPage and NotificationCategory.preferenceValues. */
export const settingsGroups = [
	{
		title: 'Preferences',
		items: [
			['appearance', 'Appearance'],
			['customisation', 'Customisation'],
			['languages', 'Languages'],
			['manage-feeds', 'Manage feeds'],
			['notifications', 'Notifications'],
			['messaging', 'Direct messages'],
			['privacy', 'Privacy']
		]
	},
	{
		title: 'Connections',
		items: [
			['growth', 'Growth'],
			['followers', 'Followers'],
			['following', 'Following'],
			['muted', 'Muted accounts'],
			['blocked', 'Blocked accounts']
		]
	},
	{ title: 'Discovery', items: [['instagram', 'Find people from Instagram']] },
	{
		title: 'Business',
		items: [
			['business', 'Business details'],
			['events', 'Events'],
			['products', 'Products']
		]
	},
	{
		title: 'General',
		items: [
			['help', 'Help Centre'],
			['safety', 'Safety and support'],
			['moderation', 'Account standing'],
			['account', 'Account'],
			['about', 'About'],
			['feedback', 'Feedback & safety']
		]
	}
] as const;

export const notificationCategories = [
	'like',
	'follow',
	'reply',
	'mention',
	'quote',
	'repost',
	'instagramMatch',
	'moderation',
	'everythingElse'
] as const;
export const notificationLabels: Record<string, string> = {
	like: 'Likes',
	follow: 'Follows',
	reply: 'Comments & replies',
	mention: 'Mentions',
	quote: 'Quotes',
	repost: 'Reposts',
	instagramMatch: 'Instagram matches',
	moderation: 'Moderation',
	everythingElse: 'Everything else'
};
export const backgroundLabels: Record<string, string> = {
	none: 'None',
	'animated-flow': 'Aurora',
	'animated-waves': 'Colour pools',
	'animated-weave': 'Sunset',
	'animated-grain': 'Pigment',
	'animated-marble': 'Marble',
	'animated-textile': 'Woven',
	'animated-ribbons': 'Ribbon bands',
	'animated-silk': 'Liquid silk',
	'animated-bloom': 'Light bloom',
	'animated-sunbeams': 'Sunbeams',
	'animated-lagoon': 'Lagoon',
	'animated-nebula': 'Nebula',
	'animated-prism': 'Prism',
	...Object.fromEntries(
		craftBackgroundIds.map((id) => [id, label(id.slice('craft-'.length))])
	)
};
export function visibleSettingsGroups(restricted: boolean, business: boolean) {
	return settingsGroups
		.map((group) => ({
			...group,
			items: group.items.filter(
				([slug]) =>
					(!restricted ||
						[
							'help',
							'safety',
							'moderation',
							'account',
							'muted',
							'blocked',
							'about',
							'feedback'
						].includes(slug)) &&
					(group.title !== 'Business' || business)
			)
		}))
		.filter((group) => group.items.length);
}
