import type { BlueskyCrossPostOutcome } from '#lib/api/client.ts';
import type { Draft } from '../drafts/store';
import { buildFacets, validateText } from './model';
import { limitText } from './text-limit';

export const blueskyCaptionLimit = 300;
export const blueskySponsorship = 'Sponsored';
const sponsorshipPrefix = blueskySponsorship + '\n\n';
const byteLimit = 3000;

export function canCrossPostProject(
	draft: Draft,
	scheduling: boolean
): boolean {
	return (
		draft.kind === 'project' &&
		!scheduling &&
		!draft.scheduleId &&
		!draft.edit &&
		!draft.reply &&
		!draft.quote &&
		!draft.instagramImport
	);
}

export function seedBlueskyCaption(
	description: string,
	sponsored = false
): string {
	const text = description.trim();
	// The fixed ASCII disclosure counts toward the final Bluesky byte budget.
	const bytes = sponsored ? byteLimit - sponsorshipPrefix.length : byteLimit;
	const seed = limitText(text, { graphemes: 240, bytes });
	if (seed.length === text.length || /\s/u.test(text[seed.length]))
		return seed.trimEnd();
	const boundary = seed.search(/\s+\S*$/u);
	return boundary > 0 ? seed.slice(0, boundary) : seed.trimEnd();
}

export function blueskyCaptionText(
	caption: string,
	sponsored: boolean
): string {
	const authored = caption.trim();
	if (!sponsored) return authored;
	return authored ? sponsorshipPrefix + authored : blueskySponsorship;
}

export function blueskyCaptionError(caption: string, sponsored: boolean) {
	if (
		!validateText(
			blueskyCaptionText(caption, sponsored),
			blueskyCaptionLimit,
			byteLimit
		)
	)
		return 'Use at most 300 characters and 3,000 UTF-8 bytes.';
}

export async function buildBlueskyFacets(
	text: string,
	resolve: (handle: string) => Promise<string>
) {
	const facets = await buildFacets(text, resolve);
	return facets.flatMap((facet) => {
		const [feature] = facet.features;
		if (feature.$type !== 'app.bsky.richtext.facet#link') return [facet];
		const uri = feature.uri;
		// Keep malformed link candidates as plain caption text. Serialize parsed
		// links so browser decoding and AppView URL validation agree on the host.
		if (typeof uri !== 'string' || /\\|%(?![0-9a-f]{2})/i.test(uri)) return [];
		try {
			const url = new URL(uri);
			if (!/^(?:[a-z0-9._-]+|\[[a-f0-9:.]+\])$/i.test(url.hostname)) return [];
			return [{ ...facet, features: [{ ...feature, uri: url.href }] }];
		} catch {
			return [];
		}
	});
}

export function blueskyPublicationNotice(
	outcome: BlueskyCrossPostOutcome | undefined
): string {
	if (outcome?.status === 'posted') return 'Posted to CraftSky and Bluesky.';
	if (outcome?.status === 'failed') {
		switch (outcome.reason) {
			case 'permission_required':
				return 'Posted to CraftSky. The Bluesky post failed because permission is unavailable.';
			case 'project_restricted':
				return 'Posted to CraftSky. The Bluesky post failed because this project cannot be shared publicly.';
			default:
				return 'Posted to CraftSky. The Bluesky post failed.';
		}
	}
	return 'Posted to CraftSky. The Bluesky post couldn’t be confirmed.';
}
