import { InputError } from '#lib/user-facing-error.ts';
import { excerpt, graphemeCount } from '#lib/text.ts';
import type {
	ChatConversation,
	ChatMessage,
	ChatLinkFacet,
	ChatMessageReference,
	ChatReaction,
	ChatReceipt
} from '#lib/api/client.ts';

export interface FrozenSend {
	operationId: string;
	text: string;
	replyToId?: string;
	state: 'pending' | 'uncertain' | 'failed';
}
export interface MessageDraft {
	text: string;
	replyToId?: string;
	pending?: FrozenSend;
}
export interface FrozenReport {
	operationId: string;
	reasonType: string;
	reason: string;
	state: 'pending' | 'uncertain' | 'failed';
}
export interface StorageLike {
	getItem(key: string): string | null;
	setItem(key: string, value: string): void;
	removeItem(key: string): void;
}
const operationID =
	/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const states = new Set(['pending', 'uncertain', 'failed']);
const encoder = new TextEncoder();
export { graphemeCount } from '#lib/text.ts';
export function validateText(text: string, report = false): string | undefined {
	if (!text.isWellFormed())
		return 'Remove the invalid character before continuing.';
	if (!report && !text.trim()) return 'Write a message before sending.';
	if (
		encoder.encode(text).length > (report ? 20_000 : 10_000) ||
		graphemeCount(text) > (report ? 2_000 : 1_000)
	)
		return report
			? 'Use at most 2,000 characters and 20,000 UTF-8 bytes.'
			: 'Use at most 1,000 characters and 10,000 UTF-8 bytes.';
	return undefined;
}

/** Delivery recovery is private browser data, partitioned by account session. */
export class MessageDraftStore {
	private observed = new Map<string, string | null>();
	constructor(
		private readonly storage: StorageLike,
		private readonly account: string
	) {}
	private key(id: string): string {
		return `craftsky.chat.v1:${encodeURIComponent(this.account)}:${encodeURIComponent(id)}`;
	}
	load(id: string): MessageDraft {
		const raw = this.storage.getItem(this.key(id));
		this.observed.set(this.key(id), raw);
		if (!raw) return { text: '' };
		try {
			if (raw.length > 50_000) throw new Error('Oversized delivery record');
			// Older records may also contain unsent composer text. Restore only
			// the snapshot associated with an actual send attempt.
			const pending = (JSON.parse(raw) as MessageDraft).pending;
			if (!pending) return { text: '' };
			if (
				!operationID.test(pending.operationId) ||
				typeof pending.text !== 'string' ||
				validateText(pending.text) ||
				(pending.replyToId !== undefined &&
					(typeof pending.replyToId !== 'string' ||
						!pending.replyToId ||
						!pending.replyToId.isWellFormed() ||
						encoder.encode(pending.replyToId).length > 512)) ||
				!states.has(pending.state)
			)
				throw new Error('Invalid attempt');
			return {
				text: pending.text,
				pending: {
					...pending,
					state: pending.state === 'pending' ? 'uncertain' : pending.state
				}
			};
		} catch (cause) {
			throw new Error('The saved delivery could not be read.', { cause });
		}
	}
	async save(id: string, draft: MessageDraft): Promise<void> {
		const key = this.key(id);
		const value = draft.pending
			? JSON.stringify({ text: draft.pending.text, pending: draft.pending })
			: null;
		const write = () => {
			if (this.storage.getItem(key) !== (this.observed.get(key) ?? null))
				throw new InputError(
					'Messaging recovery changed in another tab. Reopen the conversation before sending.'
				);
			if (value === null) this.storage.removeItem(key);
			else this.storage.setItem(key, value);
			this.observed.set(key, value);
		};
		// Shared localStorage needs an origin-wide lock: a read/compare/write alone is not atomic.
		if (typeof window === 'undefined')
			write(); // non-browser unit fixtures
		else if (navigator.locks) await navigator.locks.request(key, write);
		else
			throw new InputError(
				'This browser cannot safely save messaging recovery. Use a browser with Web Locks support.'
			);
	}
	loadReport(id: string, message?: string): FrozenReport | undefined {
		const raw = this.storage.getItem(this.key(`report:${id}:${message || ''}`));
		if (!raw) return;
		if (raw.length > 50_000) throw new Error('Invalid saved report');
		const value = JSON.parse(raw) as FrozenReport;
		if (
			!value ||
			!operationID.test(value.operationId) ||
			!states.has(value.state) ||
			typeof value.reason !== 'string' ||
			validateText(value.reason, true) ||
			!reportReasons.some((item) => item[1] === value.reasonType)
		)
			throw new Error('Invalid saved report');
		return {
			...value,
			state: value.state === 'pending' ? 'uncertain' : value.state
		};
	}
	saveReport(
		id: string,
		message: string | undefined,
		report: FrozenReport | undefined
	): void {
		const key = this.key(`report:${id}:${message || ''}`);
		if (report) this.storage.setItem(key, JSON.stringify(report));
		else this.storage.removeItem(key);
	}
}

/** Freeze and persist this value before starting the request. Retries reuse it. */
export function freezeSend(
	draft: MessageDraft,
	newID: () => string = () => crypto.randomUUID()
): MessageDraft {
	if (draft.pending)
		throw new InputError('Resolve the existing attempt first.');
	const invalid = validateText(draft.text);
	if (invalid) throw new InputError(invalid);
	const id = newID();
	if (!operationID.test(id)) throw new Error('Invalid message operation.');
	return {
		...draft,
		pending: {
			operationId: id,
			text: draft.text,
			replyToId: draft.replyToId,
			state: 'pending'
		}
	};
}

export function reconcileSend(
	draft: MessageDraft,
	receipt: ChatReceipt
): MessageDraft {
	const attempt = draft.pending;
	if (
		!attempt ||
		receipt.operationId !== attempt.operationId ||
		receipt.kind !== 'send' ||
		!['confirmed', 'failed', 'uncertain'].includes(receipt.state) ||
		(receipt.state === 'confirmed' && !receipt.messageId)
	)
		throw new Error('The messaging receipt did not match this attempt.');
	if (receipt.state === 'confirmed')
		return { text: draft.text === attempt.text ? '' : draft.text };
	return { ...draft, pending: { ...attempt, state: receipt.state } };
}

export function mergeMessages(
	current: ChatMessage[],
	incoming: ChatMessage[]
): ChatMessage[] {
	const values = new Map(current.map((message) => [message.id, message]));
	for (const message of incoming) values.set(message.id, message);
	return [...values.values()].sort(compareMessages);
}

export function compareMessages(a: ChatMessage, b: ChatMessage): number {
	return (
		Date.parse(a.sentAt) - Date.parse(b.sentAt) || a.id.localeCompare(b.id)
	);
}

export const conversationURL = (id: string): string =>
	`/messages/conversations/${encodeURIComponent(id)}`;
export const actorLabel = (actor: {
	displayName?: string | null;
	handle?: string | null;
}): string => actor.displayName || actor.handle || 'Someone';
export const messageText = (message: ChatMessageReference): string =>
	message.kind === 'deleted'
		? 'Message deleted'
		: message.kind === 'text'
			? message.text || (chatEmbedLink(message.embedUrl) ? 'Shared link' : '')
			: 'Unsupported message';
export function chatEmbedLink(raw?: string): string | undefined {
	if (!raw) return;
	const craftSky = sharedCraftskyLink(raw);
	if (craftSky) return craftSky;
	const match =
		/^https:\/\/bsky\.app\/(profile|starter-pack)\/did:[a-z]+:[a-zA-Z0-9.:%_-]+(?:\/(.+))?$/.exec(
			raw
		);
	if (!match) return;
	const [, section, suffix] = match;
	if (section === 'profile' && !suffix) return raw;
	const path = suffix?.split('/') ?? [];
	const key = path.at(-1);
	if (!key || !/^[\w.:~-]+$/.test(key) || key === '.' || key === '..') return;
	if (
		(section === 'starter-pack' && path.length === 1) ||
		(section === 'profile' &&
			path.length === 2 &&
			['post', 'feed', 'lists'].includes(path[0]))
	)
		return raw;
}
export function conversationPreview(
	conversation: ChatConversation,
	viewerDid: string
) {
	const { lastMessage, lastReaction, peer, peerBlocked } = conversation;
	if (lastReaction && (lastReaction.senderDid === viewerDid || !peerBlocked)) {
		const reactionTime = Date.parse(lastReaction.createdAt);
		const messageTime = lastMessage
			? Date.parse(lastMessage.sentAt)
			: -Infinity;
		if (Number.isFinite(reactionTime) && reactionTime > messageTime) {
			const author =
				lastReaction.senderDid === viewerDid ? 'You' : actorLabel(peer);
			const snippet =
				lastReaction.message.kind === 'text'
					? excerpt(messageText(lastReaction.message), 60)
					: '';
			return {
				text: `${author} reacted ${lastReaction.value}${snippet ? ` to “${snippet}”` : ''}`,
				time: lastReaction.createdAt
			};
		}
	}
	return {
		text: lastMessage ? messageText(lastMessage) : 'Start a conversation',
		time: lastMessage?.sentAt
	};
}
export const deletedMessage = (message: ChatMessage): ChatMessage => ({
	id: message.id,
	revision: message.revision,
	kind: 'deleted',
	text: undefined,
	senderDid: undefined,
	sentAt: message.sentAt
});
export const quickReactions = ['❤️', '😂', '😮', '😢', '👍', '🎉'];
export function validReaction(value: string): boolean {
	return (
		value.isWellFormed() &&
		encoder.encode(value).length <= 64 &&
		graphemeCount(value) === 1 &&
		value.trim().length > 0
	);
}
export function validEmojiReaction(value: string): boolean {
	return (
		validReaction(value) &&
		/\p{Extended_Pictographic}|\p{Emoji_Presentation}|\u20e3/u.test(value)
	);
}

export function groupReactions(
	reactions: ChatReaction[] | undefined,
	viewerDid: string,
	peerName: string,
	peerBlocked = false
) {
	const groups = new Map<
		string,
		{ value: string; own: boolean; people: string[] }
	>();
	for (const { value, senderDid } of reactions ?? []) {
		const own = senderDid === viewerDid;
		if (peerBlocked && !own) continue;
		const group = groups.get(value) ?? { value, own: false, people: [] };
		group.own ||= own;
		group.people.push(own ? 'You' : peerName);
		groups.set(value, group);
	}
	return [...groups.values()];
}
export const safeAvatar = (raw?: string | null): string | undefined => {
	if (!raw) return undefined;
	try {
		const url = new URL(raw);
		return url.protocol === 'https:' && !url.username && !url.password
			? url.href
			: undefined;
	} catch {
		return undefined;
	}
};
export const reportReasons = [
	['Spam', 'com.atproto.moderation.defs#reasonSpam'],
	[
		'Illegal or prohibited content',
		'com.atproto.moderation.defs#reasonViolation'
	],
	['Misleading content', 'com.atproto.moderation.defs#reasonMisleading'],
	['Sexual content', 'com.atproto.moderation.defs#reasonSexual'],
	['Harassment or abuse', 'com.atproto.moderation.defs#reasonRude'],
	['Other', 'com.atproto.moderation.defs#reasonOther']
] as const;

export interface MessageLink {
	text: string;
	href?: string;
}
export function messageLinks(
	text: string,
	facets: readonly ChatLinkFacet[] = []
): MessageLink[] {
	const facetLinks: ChatLinkFacet[] = [];
	for (const { start, end, url } of [...facets].sort(
		(a, b) => a.start - b.start
	)) {
		if (
			!Number.isInteger(start) ||
			!Number.isInteger(end) ||
			start < (facetLinks.at(-1)?.end ?? 0) ||
			end <= start ||
			end > text.length ||
			!text.slice(start, end).isWellFormed()
		)
			continue;
		try {
			const href = new URL(url);
			if (
				!['http:', 'https:'].includes(href.protocol) ||
				href.username ||
				href.password
			)
				continue;
			facetLinks.push({ start, end, url: href.href });
		} catch {
			continue;
		}
	}

	const ranges = [...facetLinks];
	for (const match of text.matchAll(/https?:\/\/[^\s<>"\u0000-\u0020]+/gi)) {
		const raw = match[0].replace(/[.,;!)\]}]+$/, '');
		const start = match.index!;
		const end = start + raw.length;
		if (facetLinks.some((facet) => facet.start < end && start < facet.end))
			continue;
		try {
			const url = new URL(raw);
			if (!url.hostname || url.username || url.password) continue;
			ranges.push({ start, end, url: url.href });
		} catch {
			continue;
		}
	}
	const parts: MessageLink[] = [];
	let offset = 0;
	for (const { start, end, url } of ranges.sort((a, b) => a.start - b.start)) {
		if (start > offset) parts.push({ text: text.slice(offset, start) });
		parts.push({ text: text.slice(start, end), href: url });
		offset = end;
	}
	if (offset < text.length) parts.push({ text: text.slice(offset) });
	return parts;
}
export interface CraftskyMessageLink {
	kind: 'profile' | 'post' | 'event';
	did: string;
	rkey?: string;
	focus?: string;
	href: string;
}
export function craftskyMessageLink(
	text: string
): CraftskyMessageLink | undefined {
	for (const link of messageLinks(text)) {
		if (!link.href) continue;
		const url = new URL(link.href);
		if (url.origin !== 'https://app.craftsky.social' || url.hash) continue;
		try {
			const path = url.pathname.split('/').slice(1).map(decodeURIComponent);
			const did = path[1];
			if (!/^did:[a-z]+:[^/\s?#]+$/.test(did || '')) continue;
			if (path.length === 2 && path[0] === 'profiles' && !url.search)
				return {
					kind: 'profile',
					did,
					href: `/profiles/${encodeURIComponent(did)}`
				};
			if (
				path.length !== 3 ||
				!['posts', 'events'].includes(path[0]) ||
				!path[2] ||
				/[\s/?#]/.test(path[2])
			)
				continue;
			let focus: string | undefined;
			if (url.search) {
				if (
					path[0] !== 'posts' ||
					url.searchParams.size !== 1 ||
					url.searchParams.getAll('focus').length !== 1
				)
					continue;
				focus = url.searchParams.get('focus')!;
				if (
					!/^at:\/\/did:[a-z]+:[^/\s]+\/social\.craftsky\.feed\.post\/[^/\s?#]+$/.test(
						focus
					)
				)
					continue;
			}
			return {
				kind: path[0] === 'posts' ? 'post' : 'event',
				did,
				rkey: path[2],
				focus,
				href: `/${path[0]}/${encodeURIComponent(did)}/${encodeURIComponent(path[2])}${focus ? '?focus=' + encodeURIComponent(focus) : ''}`
			};
		} catch {
			continue;
		}
	}
}

/** Only a complete, recognized public CraftSky URL may enter the share bridge. */
export function sharedCraftskyLink(
	raw: string | undefined | null
): string | undefined {
	if (!raw || raw.length > 2048 || /[\s\u0000-\u001f\u007f\\]/.test(raw))
		return;
	const parts = messageLinks(raw);
	if (
		parts.length !== 1 ||
		parts[0].text !== raw ||
		!parts[0].href ||
		!craftskyMessageLink(raw)
	)
		return;
	return parts[0].href;
}

export function prefillSharedLink(
	draft: MessageDraft,
	link: string
): MessageDraft {
	const safe = sharedCraftskyLink(link);
	if (!safe)
		throw new InputError(
			'Open the original CraftSky content to share this link.'
		);
	if (messageLinks(draft.text).some((part) => part.href === safe)) return draft;
	// An existing delivery keeps its frozen text/ID; the shared link becomes a separate editable draft.
	const text =
		draft.pending && draft.text === draft.pending.text ? '' : draft.text;
	return { ...draft, text: text ? `${text}\n\n${safe}` : safe };
}
