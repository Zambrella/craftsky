import type { CraftskyAPI, Profile } from '#lib/api/client.ts';

// A successful PUT can precede the indexed GET. Scope the handoff to the
// authenticated shell's API instance, never to storage or a guest session.
const saves = new WeakMap<
	CraftskyAPI,
	{
		previous: Profile;
		saved: Profile;
		avatarChanged: boolean;
		expires: number;
	}
>();

export function rememberProfileSave(
	api: CraftskyAPI,
	previous: Profile,
	saved: Profile,
	avatarChanged: boolean
) {
	saves.set(api, {
		previous,
		saved,
		avatarChanged,
		expires: Date.now() + 15000
	});
}

function identity(profile: Profile) {
	return JSON.stringify([
		profile.displayName || '',
		profile.description || '',
		profile.pronouns || '',
		profile.crafts,
		profile.syncBluesky,
		profile.links?.map((link) => [link.url, link.title || '']) ?? []
	]);
}

export function reconcileProfile(api: CraftskyAPI, current: Profile) {
	const pending = saves.get(api);
	if (!pending || pending.saved.did !== current.did) return current;
	const { saved, previous } = pending;
	const stale =
		identity(current) === identity(previous) &&
		identity(current) !== identity(saved);
	const waitingForAvatar =
		pending.avatarChanged && current.avatar === previous.avatar;
	if (
		Date.now() >= pending.expires ||
		current.moderation ||
		(!stale && !waitingForAvatar)
	) {
		saves.delete(api);
		return current;
	}
	// Only substitute confirmed identity fields. Media, counts, business details
	// and viewer-specific state must continue to come from the read endpoint.
	return stale
		? {
				...current,
				displayName: saved.displayName,
				description: saved.description,
				pronouns: saved.pronouns,
				crafts: saved.crafts,
				syncBluesky: saved.syncBluesky,
				links: saved.links
			}
		: { ...current };
}
