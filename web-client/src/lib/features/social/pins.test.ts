import { expect, it, vi } from 'vitest';
import type { CraftskyAPI, Post, ProfilePins } from '#lib/api/client.ts';
import { profilePins } from './pins.svelte';

const author = { did: 'did:plc:alice' };
const post = (rkey: string, project = false) =>
	({
		rkey,
		author,
		uri: `at://${author.did}/social.craftsky.feed.post/${rkey}`,
		project: project ? {} : undefined
	}) as Post;

it('keeps both slots when the earlier server snapshot arrives last', async () => {
	const standard = post('note');
	const project = post('project', true);
	const first = Promise.withResolvers<ProfilePins>();
	const second = Promise.withResolvers<ProfilePins>();
	const api = {
		posts: {
			pins: vi.fn().mockResolvedValue({}),
			pin: vi
				.fn()
				.mockReturnValueOnce(first.promise)
				.mockReturnValueOnce(second.promise)
		}
	};
	const state = profilePins(api as unknown as CraftskyAPI);
	await state.load();
	const projectChange = state.set(project, true);
	const standardChange = state.set(standard, true);
	expect(await state.set(standard, true)).toBe(false);
	expect(state.isPending(project)).toBe(true);

	second.resolve({
		standardPostUri: standard.uri,
		projectPostUri: project.uri
	});
	expect(await standardChange).toBe(true);
	first.resolve({ projectPostUri: project.uri, standardPostUri: null });
	expect(await projectChange).toBe(true);

	expect(state.isPinned(standard)).toBe(true);
	expect(state.isPinned(project)).toBe(true);
	expect(state.changes).toEqual({ standard: 1, project: 1 });
});

it('discards a pin completion after the account loses access', async () => {
	const standard = post('note');
	const pending = Promise.withResolvers<ProfilePins>();
	const api = {
		posts: {
			pins: vi.fn().mockResolvedValue({}),
			pin: vi.fn().mockReturnValue(pending.promise)
		}
	};
	const state = profilePins(api as unknown as CraftskyAPI);
	await state.load();
	const change = state.set(standard, true);
	state.clear();
	pending.resolve({ standardPostUri: standard.uri });
	expect(await change).toBe(false);
	expect(state.value).toBeUndefined();
	expect(state.isPending(standard)).toBe(false);
});

it('unpins a displayed project update through its exact saved target', async () => {
	const original = post('original', true);
	const update = Object.assign(post('update', true), {
		profilePinSourceUri: original.uri
	});
	const unpin = vi.fn().mockResolvedValue({ projectPostUri: null });
	const api = {
		posts: {
			pins: vi.fn().mockResolvedValue({ projectPostUri: original.uri }),
			unpin
		}
	};
	const state = profilePins(api as unknown as CraftskyAPI);
	await state.load();
	expect(state.isPinned(update)).toBe(true);
	const replacement = post('replacement', true);
	state.value = { projectPostUri: replacement.uri };
	expect(await state.set(update, false)).toBe(false);
	expect(unpin).not.toHaveBeenCalled();
	state.value = { projectPostUri: original.uri };
	expect(await state.set(update, false)).toBe(true);
	expect(unpin).toHaveBeenCalledExactlyOnceWith(author.did, original.rkey);
	expect(state.isPinned(update)).toBe(false);
	expect(await state.set(update, false)).toBe(false);
});
