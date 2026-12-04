import { describe, expect, it } from 'vitest';
import type { AppNotification, Profile } from '#lib/api/types.ts';
import {
	notificationCopy,
	notificationDestination,
	profileTabs,
	joinedAge
} from './presentation';

describe('native social presentation policy', () => {
	it('uses the native joined-age thresholds and handles invalid/future dates', () => {
		const now = Date.parse('2026-11-02T12:00:00Z');
		expect(joinedAge('2026-11-02T14:00:00Z', now)).toBe('today');
		expect(joinedAge('2026-10-31T12:00:00Z', now)).toBe('2d');
		expect(joinedAge('2026-09-01T12:00:00Z', now)).toBe('2mo');
		expect(joinedAge('2025-11-02T12:00:00Z', now)).toBe('1y');
		expect(joinedAge('invalid', now)).toBe('');
	});
	it('keeps normal/blocked tabs and orders business tabs by actual availability', () => {
		const profile = {
			did: 'did:plc:a',
			accountType: 'business',
			business: { products: [] }
		} as unknown as Profile;
		expect(profileTabs(profile, false)).toEqual([
			'posts',
			'about',
			'projects',
			'comments',
			'reposts'
		]);
		expect(profileTabs(profile, true)).toEqual([
			'posts',
			'about',
			'products',
			'events',
			'projects',
			'comments',
			'reposts'
		]);
		expect(profileTabs({ ...profile, hasUpcomingEvents: true }, false)).toEqual(
			['posts', 'about', 'events', 'projects', 'comments', 'reposts']
		);
		expect(
			profileTabs(
				{
					...profile,
					business: {
						cid: 'business-cid',
						products: [{ title: 'Pattern', images: [] }]
					}
				},
				false
			)
		).toEqual([
			'posts',
			'about',
			'products',
			'projects',
			'comments',
			'reposts'
		]);
		expect(profileTabs({ ...profile, blocking: true }, false)).toEqual([
			'posts',
			'projects',
			'comments',
			'reposts'
		]);
	});
	it('uses human notification copy and never turns unknown wire values into visible prose', () => {
		expect(
			notificationCopy({
				type: 'like',
				preview: { role: 'comment' }
			} as AppNotification).action
		).toBe('liked your comment');
		expect(
			notificationCopy({ type: 'PRIVATE_ENUM_CANARY' } as AppNotification)
				.action
		).toBe('New activity');
		expect(
			notificationCopy({
				type: 'instagram_match',
				actor: { did: 'did:plc:a' }
			} as AppNotification).canFollow
		).toBe(true);
	});
	it('does not resurface protected post preview text or blocked-actor follow actions', () => {
		const item = {
			type: 'follow',
			actor: { blocking: true },
			subjectPost: { availability: 'blocked' },
			preview: { text: 'PRIVATE_PREVIEW_CANARY' }
		} as unknown as AppNotification;
		expect(notificationCopy(item)).toMatchObject({
			canFollow: false,
			preview: ''
		});
	});
	it('keeps parent context distinct from a new reply and quotes the original content role', () => {
		const reply = notificationCopy({
			type: 'reply',
			subjectPost: {
				uri: 'at://did:plc:a/social.craftsky.feed.post/parent',
				author: { did: 'did:plc:a' },
				text: 'The parent project',
				project: { common: { title: 'Dinosaur blanket' } }
			},
			preview: { text: 'The new comment', role: 'comment' }
		} as AppNotification);
		expect(reply.context).toBe('↳ Your post: Dinosaur blanket');
		expect(reply.action).toBe('commented on your post');
		expect(reply.previewText).toBe('The new comment');
		expect(
			notificationCopy({
				type: 'quote',
				preview: { text: 'New quote', role: 'post' },
				quotedPreview: { text: 'Original reply', role: 'reply' }
			} as AppNotification).action
		).toBe('quoted your reply');
	});
	it('uses the parent role in reply copy and opens the thread focused on the new reply', () => {
		const base = 'at://did:plc:a/social.craftsky.feed.post/';
		const root = { uri: base + 'root', cid: 'root-cid' };
		const item = {
			type: 'reply',
			subjectPost: {
				uri: base + 'parent',
				author: { did: 'did:plc:a' },
				text: 'Parent comment',
				reply: { root, parent: root }
			},
			reply: { uri: base + 'new-reply', cid: 'reply-cid', rkey: 'new-reply' },
			preview: { role: 'reply', text: 'New reply' }
		} as AppNotification;
		expect(notificationCopy(item).action).toBe('replied to your comment');
		expect(notificationDestination(item)).toBe(
			`/posts/did%3Aplc%3Aa/root?focus=${encodeURIComponent(base + 'new-reply')}`
		);
	});
	it('honours explicit unavailable wire fields across all preview and follow surfaces', () => {
		for (const unavailable of [
			{ actor: { available: false } },
			{ contentAvailable: false }
		]) {
			const result = notificationCopy({
				type: 'quote',
				...unavailable,
				preview: { text: 'PRIVATE_PREVIEW_CANARY' },
				quotedPreview: { text: 'PRIVATE_QUOTE_CANARY' }
			} as AppNotification);
			expect(result).toMatchObject({
				available: false,
				action: 'Activity unavailable',
				canFollow: false,
				preview: '',
				previewText: '',
				context: ''
			});
			expect(JSON.stringify(result)).not.toContain('PRIVATE_');
		}
	});
});
