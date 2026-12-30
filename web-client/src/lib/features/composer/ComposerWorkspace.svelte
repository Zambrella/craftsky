<script lang="ts">
	import CollectionSelector from '../collections/Selector.svelte';
	import { executePublication } from './publication';
	import type { DiagnosticOperation } from '../diagnostics/privacy';
	import {
		UserFacingError,
		InputError,
		userErrorMessage
	} from '#lib/user-facing-error.ts';
	import { apiErrorMessage } from '#lib/api/error-message.ts';

	import Snackbar from '../social/Snackbar.svelte';
	import PublishingOverlay from './PublishingOverlay.svelte';
	import {
		Publications,
		publicationsContext
	} from '../social/publications.svelte';
	import { notify } from '../social/toasts.svelte';
	import {
		findField,
		showFieldError,
		focusField,
		presentFieldErrors
	} from '#lib/field-validation.ts';
	import { getContext, onDestroy, onMount, tick, untrack } from 'svelte';
	import { page } from '$app/state';
	import {
		beforeNavigate,
		goto,
		pushState,
		replaceState
	} from '$app/navigation';
	import {
		APIError,
		MutationOutcomeUnknownError,
		isDefinitiveWriteFailure,
		type CraftskyAPI,
		type Facet,
		type JsonObject,
		type Post,
		type Profile,
		type ProjectTarget,
		type ProjectUpdateSeed,
		type StrongRef
	} from '#lib/api/client.ts';
	import {
		drafts,
		newDraft,
		type Draft,
		type DraftMedia,
		type PendingWrite
	} from '../drafts/store.ts';
	import { photoOperation, uploadPhoto } from './photo-upload.ts';
	import {
		projectValidationLabel,
		buildDraftFacets,
		facetHashtags,
		patternRows,
		invalidPatternLink,
		patternLinkErrorAt,
		projectPatternLabels,
		projectFacets,
		label as projectLabel,
		defaultProject,
		normalizeCrossStitchProject,
		editChanges,
		freezeWrite,
		postPayload,
		record,
		str,
		textLength,
		validateText,
		validateDraft,
		selectedQuoteImage,
		responseLabel,
		scheduledLocalDate,
		scheduledUTCDate,
		validScheduleDate
	} from './model.ts';
	import MultiSelect from '#lib/MultiSelect.svelte';
	import { craftFeeds } from '../social/craft-feeds';
	import { primaryCrafts, sortedProjectOptions } from './project-options';
	import { buildSchedulePayload } from './schedule-payload';
	import {
		attachmentSelection,
		inspectVideo,
		prepareImage,
		uploadVideo
	} from './media.ts';
	import ProjectEditor from './ProjectEditor.svelte';
	import PhotoAttachments from './PhotoAttachments.svelte';
	import VideoAttachment from './VideoAttachment.svelte';
	import { hashtagsInText } from './facet-input';
	import FacetTextInput from './FacetTextInput.svelte';
	import ProjectPicker from './ProjectPicker.svelte';
	import {
		canonicalProjectPost,
		projectFacetTargets,
		projectPostPath,
		restoreProjectLinks,
		shiftProjectLinks,
		type NamedProjectLink,
		type TextEditRange
	} from '#lib/project-links.ts';
	import { postAddress } from '../social/model';
	import { composerLanguages } from './languages';
	import LanguagePicker from './LanguagePicker.svelte';
	import ComposerTarget from './ComposerTarget.svelte';
	import SchedulePicker from './SchedulePicker.svelte';
	import BlueskyCardPreview from './BlueskyCardPreview.svelte';
	import ComposerDetailAction from './ComposerDetailAction.svelte';
	import ComposerDetailPage from './ComposerDetailPage.svelte';
	import {
		blueskyCaptionError,
		blueskyCaptionLimit,
		blueskyCaptionText,
		blueskySponsorship,
		buildBlueskyFacets,
		canCrossPostProject,
		seedBlueskyCaption
	} from './bluesky';
	import SponsoredPicker from './SponsoredPicker.svelte';
	import ComposerLinkPreview from './ComposerLinkPreview.svelte';
	import {
		ComposerLinkPreviews,
		previewNavigation,
		type PreviewState
	} from './link-preview';
	import Icon from '../shell/Icon.svelte';
	import { useSubscriptionFeature } from '../shell/subscription-feature';
	import VideoPlayer from '../social/VideoPlayer.svelte';
	import { ComposerRecovery } from './recovery';
	import { reportFailure } from '../diagnostics/client.ts';
	import './composer.css';
	const instagramImportDestination = '/settings/instagram/posts';
	const maxLinkedProjects = 10;
	const linkedProjectLimitMessage = 'Link up to 10 projects in one post.';
	const postPrompt = "Share what you're making, learning, or thinking...";
	const postFormattingHelp =
		'You can @mention people, use #hashtags or add https://links.com.';
	const blueskyConsentUnavailable =
		'Bluesky permission wasn’t granted. You can still publish to CraftSky.';
	const blueskyAuthorizationStartFailed =
		'Could not open Bluesky authorization. Try again or keep CraftSky only.';
	function fitResponseViewport(node: HTMLElement) {
		const viewport = window.visualViewport;
		if (!viewport) return;
		let previousHeight = viewport.height;
		let openingEditor = true;

		const finishOpening = (event: FocusEvent) => {
			if (event.target instanceof HTMLTextAreaElement) openingEditor = false;
		};

		const update = () => {
			// Mobile browsers can resize just the visual viewport for the keyboard.
			if (viewport.scale === 1 && viewport.height < window.innerHeight) {
				const bottom = viewport.offsetTop + viewport.height;
				const top = node.getBoundingClientRect().top;
				node.style.setProperty(
					'--response-height',
					`${Math.max(0, bottom - top)}px`
				);
			} else {
				node.style.removeProperty('--response-height');
			}
			if (
				openingEditor &&
				viewport.scale === 1 &&
				viewport.height < previousHeight &&
				document.activeElement instanceof HTMLTextAreaElement
			) {
				const fields =
					document.activeElement.closest<HTMLFieldSetElement>('.editor-fields');
				if (fields && node.contains(fields)) scrollToResponseEditor(fields);
			}
			previousHeight = viewport.height;
		};

		update();
		node.addEventListener('focusout', finishOpening);
		viewport.addEventListener('resize', update);
		viewport.addEventListener('scroll', update);
		return () => {
			node.removeEventListener('focusout', finishOpening);
			viewport.removeEventListener('resize', update);
			viewport.removeEventListener('scroll', update);
			node.style.removeProperty('--response-height');
		};
	}
	function scrollToResponseEditor(fields: HTMLFieldSetElement) {
		const scroller = fields.closest<HTMLElement>('.composer-scroll');
		if (!scroller) return;
		const gap = parseFloat(getComputedStyle(scroller).paddingTop);
		scroller.scrollTop +=
			fields.getBoundingClientRect().top -
			scroller.getBoundingClientRect().top -
			gap;
	}
	function dismissResponseKeyboard(node: HTMLElement) {
		const dismiss = (event: MouseEvent) => {
			const editor = document.activeElement;
			if (!(editor instanceof HTMLTextAreaElement) || !node.contains(editor))
				return;
			if (
				event.target instanceof Element &&
				!event.target.closest(
					'a, button, input, label, select, summary, textarea'
				)
			)
				editor.blur();
		};
		node.addEventListener('click', dismiss);
		return () => node.removeEventListener('click', dismiss);
	}
	let {
		api,
		path,
		session
	}: {
		api: CraftskyAPI;
		path: string[];
		session: { id: string; did: string; handle: string };
	} = $props();
	import { PublicCraftskyAPI } from '../../api/public-client';
	import { includesChallenge } from './model';
	import { challengeMask, entryTime } from '../social/challenge-page';
	let challenge = $state.raw<import('../../api/types').Challenge>();
	$effect(() => {
		const slug = draft.challengeSlug;
		challenge = undefined;
		if (!slug) return;
		let pending: AbortController | undefined;
		let timer: ReturnType<typeof setTimeout>;
		async function check() {
			pending?.abort();
			clearTimeout(timer);
			const abort = (pending = new AbortController());
			const started = performance.now();
			challenge = undefined;
			try {
				const item = await new PublicCraftskyAPI().challenges.detail(
					slug!,
					abort.signal
				);
				const delay = entryTime(item, performance.now() - started);
				if (abort.signal.aborted || !delay) return;
				challenge = item;
				clearTimeout(timer);
				timer = setTimeout(() => void check(), Math.min(delay, 2147483647));
			} catch {
				/* Draft editing remains available offline. */
			}
		}
		const resume = () => {
			if (!document.hidden) void check();
		};
		void check();
		document.addEventListener('visibilitychange', resume);
		return () => {
			pending?.abort();
			clearTimeout(timer);
			document.removeEventListener('visibilitychange', resume);
		};
	});
	let draft = $state<Draft>(newDraft('did:pending'));
	let loading = $state(true);
	let initialized = $state(false);
	let busy = $state(false);
	let publishing = $state(false);
	let scheduling = $state(false);
	const currentProfile = getContext<(() => Profile | undefined) | undefined>(
		'craftsky-profile'
	);
	const postCrafts = $derived.by(() => {
		const preferred = craftFeeds(currentProfile?.()?.crafts, true);
		return [
			...preferred,
			...sortedProjectOptions(
				primaryCrafts.filter((craft) => !preferred.includes(craft))
			)
		];
	});
	const publications = getContext<Publications | undefined>(
		publicationsContext
	);
	const origin = getContext<(() => string | undefined) | undefined>(
		'craftsky-composer-origin'
	)?.();
	let mediaTasks = $state<string[]>([]);
	let mediaEdits = $state<string[]>([]);
	let error = $state('');
	let photoError = $state('');
	let notice = $state('');
	let progress = $state('');
	let stored = $state('');
	let mounted = $state(false);
	let recovery = $state<ComposerRecovery>();
	let closeDialog: HTMLDialogElement;
	let closing = $state(false);
	let existingDraft = $state(false);
	let closeDestination = $state(origin || '/feed');
	let closeTarget = $state('/feed');
	let approvedNavigation = false;
	let context = $state<Post>();
	const blueskyEditorId = $props.id();
	let blueskyTrigger = $state<HTMLButtonElement>();
	let collectionsTrigger = $state<HTMLButtonElement>();
	const collectionsId = blueskyEditorId + '-collections';
	const collectionsMarker = $derived(
		JSON.stringify([collectionsId, session.id, session.did, draft.id])
	);
	const canChooseCollections = $derived(
		draft.kind === 'project' &&
			!draft.projectUpdateSource &&
			!draft.edit &&
			!draft.instagramImport
	);
	const inCollections = $derived(
		canChooseCollections && page.state.projectDetail === collectionsMarker
	);
	let wasInBlueskyEditor = false;
	const blueskyEditorMarker = $derived(
		JSON.stringify([blueskyEditorId, session.id, session.did, draft.id])
	);
	const inBlueskyEditor = $derived(
		page.state.projectDetail === blueskyEditorMarker
	);
	let blueskySelected = $state(false);
	let blueskyReviewedSponsored = false;
	let blueskyText = $state('');
	let blueskyNeedsGrant = $state(false);
	let blueskyBusy = $state(false);
	let blueskyMessage = $state('');
	let blueskyLeaving = false;
	const finalBlueskyText = $derived(
		blueskyCaptionText(blueskyText, draft.sponsored)
	);
	const blueskyError = $derived(
		blueskyCaptionError(blueskyText, draft.sponsored)
	);
	let scheduleAt = $state('');
	let showSchedule = $state(false);
	let scheduleFull = $state(false);
	let textEditor = $state<ReturnType<typeof FacetTextInput>>();
	let pastedProject = $state<{
		url: string;
		start: number;
		target: ProjectTarget;
	}>();
	let pasteRequest = 0;
	let staleProject = $state<ProjectUpdateSeed>();
	let choosingMake = $state<string>();
	let previews = $state<ComposerLinkPreviews>();
	let externalFrozen = $state(false);
	let previewState = $state<PreviewState>({
		index: 0,
		total: 0,
		loading: false,
		dismissed: false,
		suppressed: false
	});
	let videoDetailsRequest = $state('');
	let customVideoThumbnail = $state(false);
	$effect(() => {
		if (!draft.video?.id) return;
		let active = true;
		void api.media
			.videoLimits()
			.then((limits) => {
				if (active) customVideoThumbnail = limits.customThumbnail === true;
			})
			.catch(() => {
				if (active) customVideoThumbnail = false;
			});
		return () => {
			active = false;
		};
	});
	let generation = 0;
	let destroyed = false;
	let controller = new AbortController();
	let publicationController = new AbortController();
	const premium = useSubscriptionFeature();
	const locked = $derived(
		busy || closing || mediaTasks.length > 0 || !!draft.pending
	);
	// Compare the live immutable Blob identities: snapshots clone Blob instances.
	const changed = $derived(recovery?.hasChanges(draft) ?? false);
	function mediaBusy(id: string, value: boolean) {
		if (value && !mediaTasks.includes(id)) mediaTasks = [...mediaTasks, id];
		else if (!value && mediaTasks.includes(id))
			mediaTasks = mediaTasks.filter((item) => item !== id);
	}
	function mediaEditing(id: string, value: boolean) {
		if (value && !mediaEdits.includes(id)) mediaEdits = [...mediaEdits, id];
		else if (!value && mediaEdits.includes(id))
			mediaEdits = mediaEdits.filter((item) => item !== id);
	}
	const canChooseSchedule = $derived(
		!draft.edit && !draft.instagramImport && !draft.reply && !draft.quote
	);
	const canSchedule = $derived(
		canChooseSchedule && (!!draft.scheduleId || premium.allowed())
	);
	const canCrossPost = $derived(
		canCrossPostProject(draft, showSchedule) && !draft.pending
	);
	const composingResponse = $derived(!!draft.reply && !draft.edit);
	const linkingProjects = $derived(
		draft.kind === 'standard' && !draft.reply && !draft.pending
	);
	const needsProjectChoice = $derived(
		draft.kind === 'project' &&
			page.url.searchParams.has('update') &&
			!draft.projectUpdateSource
	);
	const title = $derived(
		draft.edit
			? 'Edit post'
			: draft.reply
				? responseLabel(draft)
				: draft.quote
					? 'Quote'
					: draft.scheduleId
						? 'Edit scheduled post'
						: draft.kind === 'project'
							? draft.projectUpdateSource || needsProjectChoice
								? 'Project update'
								: 'Project post'
							: 'New post'
	);
	const canSaveDraft = $derived(
		!draft.reply && !draft.quote && !draft.edit && !draft.scheduleId
	);
	const draftSize = $derived(textLength(draft.text));
	const fixedEmbed = $derived(
		!!draft.edit &&
			!!record(draft.edit.editable.embed).$type &&
			!['app.bsky.embed.video', 'app.bsky.embed.external'].includes(
				str(record(draft.edit.editable.embed).$type)
			)
	);
	const retainedVideo = $derived(
		!!draft.edit?.post.video && draft.embedChanges !== null && !draft.video
	);
	const retainedExternal = $derived(externalFrozen && !!draft.external);
	let importedInitialText = $state<string>();
	const previewSuppressed = $derived(
		draft.kind === 'project' ||
			fixedEmbed ||
			retainedVideo ||
			retainedExternal ||
			!!draft.quote ||
			!!draft.video ||
			draft.images.length > 0 ||
			(!!draft.instagramImport && draft.text === importedInitialText) ||
			(!!draft.edit && draft.text === str(draft.edit.editable.text))
	);
	const canAddVideo = $derived(
		!fixedEmbed &&
			!draft.images.length &&
			!draft.quote &&
			!draft.reply &&
			!retainedExternal &&
			!draft.video
	);
	let initializedRoute = '';
	$effect(() => {
		const identity = session.did;
		const route = path.join('/');
		const query = page.url.search;
		const key = JSON.stringify([session.id, identity, route, query]);
		if (mounted && !blueskyLeaving && key !== initializedRoute) {
			initializedRoute = key;
			untrack(() => {
				void initialize(identity, route, new URLSearchParams(query));
			});
		}
	});
	$effect(() => {
		const text = draft.text,
			suppressed = previewSuppressed,
			dismissed = draft.externalDismissed === true;
		if (
			mounted &&
			initialized &&
			!loading &&
			!busy &&
			!closing &&
			!draft.pending
		)
			untrack(() => previews?.update(text, suppressed, dismissed));
	});
	$effect(() => {
		if (inCollections) {
			const trigger = collectionsTrigger;
			return () => {
				void tick().then(() => {
					if (!inCollections && trigger?.isConnected)
						trigger.focus({ preventScroll: true });
				});
			};
		}
	});
	$effect(() => {
		const open = inBlueskyEditor;
		if (!open && wasInBlueskyEditor) {
			void tick().then(() => {
				if (!inBlueskyEditor && !blueskyLeaving)
					blueskyTrigger?.focus({ preventScroll: true });
			});
		}
		wasInBlueskyEditor = open;
	});
	onMount(() => {
		mounted = true;
		function restoreFromBrowserBack(event: PageTransitionEvent) {
			if (event.persisted && blueskyLeaving) window.location.reload();
		}
		window.addEventListener('pageshow', restoreFromBrowserBack);
		return () => window.removeEventListener('pageshow', restoreFromBrowserBack);
	});
	beforeNavigate((nav) => {
		if (approvedNavigation || !initialized || nav.willUnload) return;
		if (publishing) {
			nav.cancel();
			return;
		}
		if (draft.pending) return; // Exact durable recovery survives leaving a pending action.
		if (changed || mediaEdits.length) {
			nav.cancel();
			requestClose(nav.to?.url.href || closeDestination);
		}
	});
	onDestroy(() => {
		preserveRecovery();
		destroyed = true;
		generation++;
		controller.abort();
		previews?.dispose();
		closeDialog?.close();
	});
	function preserveRecovery() {
		recovery?.abandon();
	}
	const returnTo =
		getContext<(destination: string) => Promise<void>>('craftsky-return');
	async function leaveEditor(destination: string) {
		approvedNavigation = true;
		try {
			await returnTo(destination);
		} finally {
			approvedNavigation = false;
		}
	}
	function requestClose(destination = closeDestination) {
		if (closing) return;
		if (draft.pending) {
			void leaveEditor(destination).catch((e) => {
				error = message(e, 'composer.requestClose');
			});
			return;
		}
		closeTarget = destination;
		if (!changed && !mediaEdits.length && !busy && !mediaTasks.length) {
			void leaveEditor(destination).catch((e) => {
				error = message(e, 'composer.requestClose');
			});
			return;
		}
		closeDialog.showModal();
	}
	function keepEditing() {
		if (!closing) closeDialog.close();
	}
	async function discardDraft() {
		const lifecycle = recovery,
			seq = generation;
		if (!lifecycle?.active || locked || mediaEdits.length) return;
		previews?.pause();
		closing = true;
		error = '';
		try {
			await lifecycle.discard($state.snapshot(draft as unknown) as Draft);
			if (seq !== generation || destroyed || recovery !== lifecycle) return;

			closeDialog.close();
			await leaveEditor(closeTarget);
		} catch (e) {
			if (seq === generation && !destroyed && !presentFieldErrors(e))
				error = message(e, 'composer.discardDraft');
		} finally {
			if (seq === generation && !destroyed) closing = false;
		}
	}
	async function initialize(
		owner: string,
		route: string,
		query: URLSearchParams
	) {
		preserveRecovery();
		previews?.dispose();
		previews = undefined;
		previewState = {
			index: 0,
			total: 0,
			loading: false,
			dismissed: false,
			suppressed: false
		};
		recovery = undefined;
		closeDialog?.close();
		blueskySelected = false;
		blueskyNeedsGrant = false;
		blueskyBusy = false;
		blueskyMessage = '';
		closing = false;
		const seq = ++generation;
		photoError = '';
		const ownedApi = api;
		controller.abort();
		controller = new AbortController();
		const signal = controller.signal;
		loading = true;
		initialized = false;
		error = '';
		notice = '';
		context = undefined;
		stored = '';
		busy = false;
		pastedProject = undefined;
		staleProject = undefined;
		choosingMake = undefined;

		scheduleFull = false;
		try {
			let nextContext: Post | undefined;
			let next = newDraft(
				owner,
				route.includes('project') ? 'project' : 'standard'
			);
			const saved = query.get('draft');
			const scheduled = query.get('schedule');
			const mode = route.includes('edit')
				? 'edit'
				: route.includes('reply')
					? 'reply'
					: route.includes('quote')
						? 'quote'
						: query.has('editDid')
							? 'edit'
							: query.has('replyDid')
								? 'reply'
								: query.has('quoteDid')
									? 'quote'
									: '';
			const did = query.get(`${mode}Did`) || query.get('did');
			const rkey = query.get(`${mode}Rkey`) || query.get('rkey');
			// Closing remains available while initialization is pending or fails.
			closeDestination =
				origin ||
				(saved
					? '/drafts'
					: scheduled
						? '/scheduled'
						: did && rkey
							? `/posts/${encodeURIComponent(did)}/${encodeURIComponent(rkey)}`
							: '/feed');
			closeTarget = closeDestination;
			if (saved) {
				const value = await drafts.get(owner, saved);
				if (!value)
					throw new UserFacingError(
						'This draft was not found for your account.'
					);
				next = { ...value, langs: composerLanguages(value.langs) };
				// Unreferenced PDS uploads may expire between editor sessions.
				// Keep an unresolved write and its media frozen for confirmation.
				if (!next.pending) {
					for (const image of next.images) {
						if (image.blob && image.existingIndex === undefined)
							delete image.uploaded;
					}
				}
			} else if (scheduled) {
				const item = await ownedApi.schedules.get(scheduled);
				if (seq !== generation || destroyed) return;
				if (item.status === 'publishing')
					throw new UserFacingError(
						'This post is being published. Return to Scheduled posts to check its status.'
					);
				const payload = item.payload;
				const project = payload.project ? record(payload.project) : undefined;
				const common = record(project?.common);
				const patterns =
					common.patterns !== undefined || common.pattern
						? patternRows(common).map((pattern, existingIndex) => ({
								...pattern,
								existingIndex
							}))
						: undefined;
				next = {
					...next,
					kind: payload.kind === 'project' ? 'project' : 'standard',
					text: str(payload.text),
					langs: composerLanguages(payload.langs),
					sponsored: payload.sponsored === true,
					collectionKeys: Array.isArray(payload.collectionKeys)
						? payload.collectionKeys.filter(
								(v): v is string => typeof v === 'string'
							)
						: [],
					crafts: Array.isArray(payload.crafts)
						? payload.crafts.map(record)
						: undefined,
					project:
						project && patterns
							? {
									...project,
									common: { ...common, pattern: undefined, patterns }
								}
							: project,
					projectUpdateSource:
						project &&
						typeof record(payload.projectUpdateSource).makeUri === 'string' &&
						typeof record(payload.projectUpdateSource).previousUri === 'string'
							? {
									makeUri: str(record(payload.projectUpdateSource).makeUri),
									previousUri: str(
										record(payload.projectUpdateSource).previousUri
									)
								}
							: undefined,
					scheduleBaseline: {
						text: str(payload.text),
						facets: Array.isArray(payload.facets)
							? payload.facets.map(record)
							: [],
						patterns,
						crafts: Array.isArray(payload.crafts)
							? payload.crafts.map(record)
							: undefined
					},
					scheduleId: item.id,
					scheduledAt: item.scheduledAt,
					scheduleLater: true
				};
				if (payload.video) {
					const video = record(payload.video);
					const parts = Array.isArray(video.parts)
						? video.parts.map((id) => str(id))
						: [];
					if (!parts.length)
						throw new UserFacingError('The scheduled video is missing.');
					const files: Blob[] = [];
					for (const id of parts) {
						signal.throwIfAborted();
						files.push(new Blob([await ownedApi.schedules.media(id, signal)]));
					}
					const mime = str(video.mimeType);
					const thumbnail = video.thumbMediaId
						? new Blob(
								[
									await ownedApi.schedules.media(
										str(video.thumbMediaId),
										signal
									)
								],
								{ type: 'image/jpeg' }
							)
						: undefined;
					next.video = {
						id: parts[0],
						scheduledParts: parts,
						scheduledCoverId: str(video.thumbMediaId) || undefined,
						blob: new Blob(files, { type: mime }),
						mime,
						name: 'Scheduled video',
						durationMs:
							typeof video.durationMs === 'number'
								? video.durationMs
								: undefined,
						alt: str(video.alt),
						thumbnail,
						width: typeof video.width === 'number' ? video.width : undefined,
						height: typeof video.height === 'number' ? video.height : undefined
					};
				}
				const media = Array.isArray(payload.media)
					? payload.media.map(record)
					: [];
				next.images = await Promise.all(
					media.map(async (value) => {
						const id = str(value.id);
						const bytes = await ownedApi.schedules.media(id, signal);
						return {
							id,
							scheduledId: id,
							name: 'Scheduled image',
							blob: new Blob([bytes], { type: 'image/jpeg' }),
							mime: 'image/jpeg',
							alt: str(value.alt),
							width: typeof value.width === 'number' ? value.width : undefined,
							height:
								typeof value.height === 'number' ? value.height : undefined
						};
					})
				);
				if (payload.external) {
					const external = record(payload.external);
					next.externalSource = str(external.sourceUri) || undefined;
					next.external = {
						uri: str(external.uri),
						title: str(external.title),
						description: str(external.description)
					};
					if (external.thumbMediaId) {
						const id = str(external.thumbMediaId);
						const bytes = await ownedApi.schedules.media(id, signal);
						next.externalImage = {
							id,
							scheduledId: id,
							name: 'Link preview',
							blob: new Blob([bytes], { type: 'image/jpeg' }),
							mime: 'image/jpeg',
							alt: ''
						};
					}
				}
			} else if (mode === 'edit') {
				if (!did || !rkey || did !== owner)
					throw new InputError('Choose one of your posts to edit.');
				const seed = await ownedApi.posts.editSeed(did, rkey);
				const value = seed.editable;
				next = {
					...next,
					text: str(value.text),
					sponsored: value.sponsored === true,
					crafts: Array.isArray(value.crafts)
						? value.crafts.map(record)
						: undefined,
					reply: seed.post.reply ?? undefined,
					quote: seed.post.quote ?? undefined,
					langs: composerLanguages(value.langs),
					kind: value.project ? 'project' : 'standard',
					project: value.project ? record(value.project) : undefined,
					edit: seed
				};
				next.images = (Array.isArray(value.images) ? value.images : []).map(
					(raw, index) => {
						const image = record(raw);
						const ratio = record(image.aspectRatio);
						return {
							id: crypto.randomUUID(),
							name: 'Published image',
							mime: str(record(image.image).mimeType),
							alt: str(image.alt),
							existingIndex:
								typeof image.existingIndex === 'number'
									? image.existingIndex
									: index,
							remoteUrl:
								seed.post.images?.[index]?.fullsize ||
								seed.post.images?.[index]?.thumb,
							width: typeof ratio.width === 'number' ? ratio.width : undefined,
							height:
								typeof ratio.height === 'number' ? ratio.height : undefined
						};
					}
				);
				const external = record(record(value.embed).external);
				if (external.uri)
					next.external = {
						uri: str(external.uri),
						title: str(external.title),
						description: str(external.description),
						...(external.thumb
							? {
									thumb:
										external.thumb as unknown as import('#lib/api/client.ts').BlobReference
								}
							: {})
					};
			} else if (mode === 'reply' || mode === 'quote') {
				if (!did || !rkey)
					throw new InputError('Choose a post to reply to or quote.');
				const [target, preferences] = await Promise.all([
					ownedApi.posts.get(did, rkey),
					ownedApi.languages.get().catch((error) => {
						void reportFailure(error, 'composer.languages');
						return undefined;
					})
				]);
				if (preferences) next.langs = [preferences.primaryLanguage];
				if (!('author' in target))
					throw new UserFacingError('This post is unavailable.');
				if (mode === 'quote' && target.reply)
					throw new UserFacingError(
						'Replies cannot be quoted. Open the original post to quote it.'
					);
				nextContext = target;
				const ref: StrongRef = { uri: target.uri, cid: target.cid };
				if (mode === 'reply')
					next.reply = { root: target.reply?.root || ref, parent: ref };
				else {
					next.quote = ref;
					next.quoteImageCid = selectedQuoteImage(
						target,
						query.get('imageCid')
					);
				}
			} else {
				const [preferences, profile] = await Promise.all([
					ownedApi.languages.get().catch((error) => {
						void reportFailure(error, 'composer.languages');
						return undefined;
					}),
					next.kind === 'project'
						? ownedApi.profiles.me().catch((error) => {
								void reportFailure(error, 'composer.profile');
								return undefined;
							})
						: Promise.resolve(undefined)
				]);
				if (preferences) next.langs = [preferences.primaryLanguage];
				if (next.kind === 'project') {
					next.project = defaultProject(profile?.crafts);
					const entry = page.state.challengeEntry;
					if (entry && entry.owner === owner && !query.size) {
						const state = { ...page.state };
						delete state.challengeEntry;
						replaceState('', state);
						const started = performance.now();
						const item = await new PublicCraftskyAPI().challenges.detail(
							entry.slug,
							signal
						);
						if (seq !== generation || destroyed || signal.aborted) return;
						if (!entryTime(item, performance.now() - started)) {
							await goto('/feed?challenge=' + encodeURIComponent(entry.slug), {
								replaceState: true,
								state: { challengeDetails: entry.slug }
							});
							return;
						}
						next.text = '#' + item.hashtag;
						next.challengeSlug = item.slug;
						if (item.crafts.length === 1)
							next.project = defaultProject(item.crafts);
					}
				}
			}
			if (seq !== generation || destroyed) return;
			if (saved && (next.reply || next.quote)) {
				const ref = next.reply?.parent || next.quote;
				const parts = ref?.uri.split('/');
				if (parts?.length === 5 && parts[3] === 'social.craftsky.feed.post') {
					const target = await ownedApi.posts.get(parts[2], parts[4]);
					if ('author' in target) nextContext = target;
					if (next.quote && nextContext)
						next.quoteImageCid = selectedQuoteImage(
							nextContext,
							next.quoteImageCid
						);
				}
			}
			if (seq !== generation || destroyed) return;
			if (!next.reply && !next.quote && !next.edit && !next.instagramImport) {
				void ownedApi.schedules
					.list()
					.then((capacity) => {
						if (seq === generation && !destroyed)
							scheduleFull = !next.scheduleId && capacity.items.length >= 3;
					})
					.catch((error) => void reportFailure(error, 'composer.capacity'));
			}
			if (next.kind === 'project' && !next.project) {
				const profile =
					next.instagramImport && !next.pending
						? await ownedApi.profiles.me().catch((error) => {
								void reportFailure(error, 'composer.profile');
								return undefined;
							})
						: undefined;
				if (seq !== generation || destroyed) return;
				next.project = defaultProject(profile?.crafts);
			}
			const updateDID = query.get('updateDid');
			const updateRkey = query.get('updateRkey');
			if (
				!saved &&
				!scheduled &&
				!mode &&
				next.kind === 'project' &&
				updateDID &&
				updateRkey
			) {
				if (updateDID !== owner)
					throw new InputError('Choose one of your own projects to update.');
				const seed = await ownedApi.posts.projectUpdateSource(
					updateDID,
					updateRkey,
					signal
				);
				next.project = seed.project;
				next.projectUpdateSource = seed.update;
			}
			if (next.project && !next.edit && !next.pending)
				next.project = normalizeCrossStitchProject(next.project);
			const baseline = next.edit?.editable ?? next.scheduleBaseline;
			if (
				next.kind === 'standard' &&
				baseline &&
				next.text === baseline.text &&
				next.projectLinks === undefined
			)
				next.projectLinks = restoreProjectLinks(
					next.text,
					baseline.facets as unknown as Facet[]
				);
			if (seq !== generation || destroyed) return;
			context = nextContext;
			if (nextContext && query.get('imageCid') && !next.quoteImageCid)
				notice =
					'The selected image is no longer available. Your quote will use the original post.';
			existingDraft = !!saved;
			if (next.instagramImport) {
				closeDestination = instagramImportDestination;
				closeTarget = closeDestination;
			}
			importedInitialText = next.instagramImport ? next.text : undefined;
			recovery = new ComposerRecovery(owner, next.id, next, !!saved);
			draft = next;
			if ((saved || scheduled) && next.projectUpdateSource && !next.pending)
				void reviewProjectSource();
			externalFrozen =
				!!next.edit &&
				!!next.external &&
				next.external.uri ===
					str(record(record(next.edit.editable.embed).external).uri);
			previews = new ComposerLinkPreviews(
				async (candidate, signal) => {
					const value = await ownedApi.media.linkPreview(
						candidate.identity,
						signal
					);
					if (
						typeof value.title !== 'string' ||
						typeof value.description !== 'string' ||
						!value.title.trim()
					)
						throw new UserFacingError('Invalid link preview response');
					const external = {
						uri: previewNavigation(
							{ ...candidate, fragment: '' },
							value.url || value.uri || candidate.identity
						),
						title: value.title,
						description: value.description
					};
					const image = await previewThumbnail(record(value.thumbnail), signal);
					return { external, image };
				},
				(state) => {
					if (seq !== generation || destroyed) return;
					previewState = state;
					if (loading || busy || closing || draft.pending || retainedExternal)
						return;
					draft.external = state.selected?.external;
					draft.externalImage = state.selected?.image;
					draft.externalSource = state.selected?.sourceIdentity;
					draft.externalResolvedURI = state.selected?.resolvedURI;
				}
			);
			if (next.external && !retainedExternal)
				previews.seed(next.text, {
					external: next.external,
					image: next.externalImage,
					sourceIdentity: next.externalSource,
					resolvedURI: next.externalResolvedURI
				});
			initialized = true;
			showSchedule =
				!!next.scheduleId || next.scheduleLater === true || !!next.scheduledAt;
			scheduleAt = next.scheduledAt ? localDate(next.scheduledAt) : '';
			selectionAfterBlueskyConsent(next, query);
		} catch (e) {
			if (seq === generation && !destroyed && !presentFieldErrors(e))
				error = message(e, 'composer.initialize');
		} finally {
			if (seq === generation && !destroyed) loading = false;
		}
	}
	function localDate(value: string) {
		return scheduledLocalDate(value);
	}
	function changePostText(value: string, edit?: TextEditRange) {
		if (draft.projectLinks)
			draft.projectLinks = shiftProjectLinks(
				draft.text,
				value,
				draft.projectLinks,
				edit
			);
		draft.text = value;
		if (
			pastedProject &&
			value.slice(
				pastedProject.start,
				pastedProject.start + pastedProject.url.length
			) !== pastedProject.url
		)
			pastedProject = undefined;
	}
	function exactProjectAddresses(text: string, links: NamedProjectLink[] = []) {
		const addresses = new Map<string, { did: string; rkey: string }>();
		const urls = [
			...links.map((link) => link.url),
			...Array.from(text.matchAll(/https:\/\/[^\s<>]+/g), ([url]) => url)
		];
		for (const url of urls) {
			const address = canonicalProjectPost(url);
			if (address) addresses.set(projectPostPath(address), address);
		}
		return addresses;
	}
	async function resolveProjectMakes(
		addresses: ReturnType<typeof exactProjectAddresses>,
		signal: AbortSignal,
		confirmed = new Map<string, string>()
	) {
		const ownedApi = api;
		const makes = await Promise.all(
			Array.from(addresses, async ([path, { did, rkey }]) => {
				if (signal.aborted) return;
				const make = confirmed.get(path);
				if (make) return make;
				try {
					return (await ownedApi.posts.projectLinkTarget(did, rkey, signal))
						.makeUri;
				} catch {
					return undefined;
				}
			})
		);
		return new Set(makes.filter((make): make is string => !!make));
	}
	async function unlinkedProjectSuggestions(
		projects: ProjectTarget[],
		signal: AbortSignal
	) {
		if (signal.aborted || !projects.length) return projects;
		const { text, projectLinks } = draft;
		const makes = await resolveProjectMakes(
			exactProjectAddresses(text, projectLinks),
			signal,
			new Map(
				projects.map(({ postRef, makeUri }) => [
					projectPostPath(postRef),
					makeUri
				])
			)
		);
		return projects.filter(({ makeUri }) => !makes.has(makeUri));
	}
	async function applyProjectLink(
		link: NamedProjectLink,
		text: string,
		edit: TextEditRange
	) {
		if (!validateText(text, 2000)) {
			error = 'This project name would exceed the post character limit.';
			return false;
		}
		const previous = draft.text;
		const previousLinks = draft.projectLinks;
		const links = [
			...shiftProjectLinks(previous, text, previousLinks, edit),
			link
		];
		const addresses = exactProjectAddresses(text, links);
		if (addresses.size > maxLinkedProjects) {
			const signal = controller.signal;
			const candidate = canonicalProjectPost(link.url);
			const confirmed =
				candidate && link.makeUri
					? new Map([[projectPostPath(candidate), link.makeUri]])
					: undefined;
			const makes = await resolveProjectMakes(addresses, signal, confirmed);
			if (
				signal.aborted ||
				draft.text !== previous ||
				draft.projectLinks !== previousLinks
			)
				return false;
			if (makes.size > maxLinkedProjects) {
				error = linkedProjectLimitMessage;
				return false;
			}
		}
		changePostText(text, edit);
		draft.projectLinks = links.sort((a, b) => a.start - b.start);
		error = '';
		return true;
	}
	async function handleProjectPaste(value: string, offset: number) {
		const url = value.trim();
		const address = canonicalProjectPost(url);
		if (!address) return;
		const start = offset + value.length - value.trimStart().length;
		const revision = ++pasteRequest;
		const signal = controller.signal;
		pastedProject = undefined;
		try {
			const target = await api.posts.projectLinkTarget(
				address.did,
				address.rkey,
				signal
			);
			if (
				!signal.aborted &&
				revision === pasteRequest &&
				draft.text.slice(start, start + url.length) === url
			) {
				pastedProject = { url, start, target };
			}
		} catch (error) {
			if (
				!signal.aborted &&
				!(error instanceof APIError && error.status === 404)
			)
				void reportFailure(error, 'composer.suggestions');
		}
	}
	async function convertPastedProject() {
		const offer = pastedProject;
		if (
			!offer ||
			draft.text.slice(offer.start, offer.start + offer.url.length) !==
				offer.url
		)
			return;
		const label = offer.target.displayName;
		const end = offer.start + label.length;
		const replacedEnd = offer.start + offer.url.length;
		if (
			!(await applyProjectLink(
				{
					start: offer.start,
					end,
					label,
					url: offer.url,
					makeUri: offer.target.makeUri
				},
				draft.text.slice(0, offer.start) +
					label +
					draft.text.slice(replacedEnd),
				{ start: offer.start, end: replacedEnd }
			))
		)
			return;
		pastedProject = undefined;
		await tick();
		textEditor?.focusAt(end);
	}
	async function chooseProjectUpdate(target: ProjectTarget) {
		if (choosingMake !== undefined || target.postRef.did !== session.did)
			return;
		const signal = controller.signal;
		choosingMake = target.makeUri;
		error = '';
		try {
			const seed = await api.posts.projectUpdateSource(
				target.postRef.did,
				target.postRef.rkey,
				signal
			);
			if (signal.aborted) return;
			draft.project = normalizeCrossStitchProject(seed.project);
			draft.projectUpdateSource = seed.update;
			await tick();
			textEditor?.focusAt(0);
		} catch (cause) {
			if (!signal.aborted) error = message(cause, 'composer.initialize');
		} finally {
			if (!signal.aborted) choosingMake = undefined;
		}
	}
	async function reviewProjectSource(): Promise<boolean> {
		const source = draft.projectUpdateSource;
		if (!source) return true;
		const address = postAddress(source.previousUri);
		if (!address) return false;
		const signal = controller.signal;
		try {
			const latest = await api.posts
				.projectUpdateSource(address.did, address.rkey, signal)
				.catch((error) => {
					const root = postAddress(source.makeUri);
					if (
						!signal.aborted &&
						error instanceof APIError &&
						error.status === 404 &&
						root &&
						source.makeUri !== source.previousUri
					)
						return api.posts.projectUpdateSource(root.did, root.rkey, signal);
					throw error;
				});
			if (
				signal.aborted ||
				draft.projectUpdateSource?.previousUri !== source.previousUri
			)
				return false;
			if (
				latest.update.previousUri === source.previousUri ||
				latest.update.previousUri === draft.projectReviewedThrough
			)
				return true;
			staleProject = latest;
			return false;
		} catch (cause) {
			if (!signal.aborted) error = message(cause, 'composer.initialize');
			return false;
		}
	}
	function chooseStaleProject(refresh: boolean) {
		if (!staleProject) return;
		if (refresh) {
			draft.project = normalizeCrossStitchProject(staleProject.project);
			draft.projectUpdateSource = staleProject.update;
		} else draft.projectReviewedThrough = staleProject.update.previousUri;
		staleProject = undefined;
	}
	function changeSchedule(later: boolean, date: string) {
		if (later) blueskySelected = false;
		showSchedule = later;
		scheduleAt = date;
		draft.scheduleLater = later;
		draft.scheduledAt = later ? scheduledUTCDate(date) : undefined;
	}
	function openBluesky() {
		if (
			!canCrossPost ||
			locked ||
			mediaEdits.length ||
			blueskyBusy ||
			inBlueskyEditor
		)
			return;
		blueskyText =
			draft.blueskyCaption ?? seedBlueskyCaption(draft.text, draft.sponsored);
		blueskyNeedsGrant = false;
		blueskyMessage = '';
		pushState('', { ...page.state, projectDetail: blueskyEditorMarker });
	}
	function closeBluesky() {
		if (inBlueskyEditor) history.back();
	}
	function removeBluesky() {
		if (!blueskyError) draft.blueskyCaption = blueskyText;
		keepOnCraftSky();
	}
	function keepOnCraftSky() {
		blueskySelected = false;
		closeBluesky();
	}
	async function confirmBluesky() {
		if (blueskyBusy || blueskyError || !canCrossPost || !inBlueskyEditor)
			return;
		const seq = generation;
		draft.blueskyCaption = blueskyText;
		if (blueskySelected) {
			blueskyReviewedSponsored = draft.sponsored;
			closeBluesky();
			return;
		}
		blueskyBusy = true;
		blueskyMessage = '';
		try {
			const status = await api.posts.blueskyStatus(controller.signal);
			if (seq !== generation || destroyed || !inBlueskyEditor) return;
			if (status.authorized === true) {
				blueskySelected = true;
				blueskyReviewedSponsored = draft.sponsored;
				closeBluesky();
			} else {
				blueskyNeedsGrant = true;
			}
		} catch (cause) {
			if (seq !== generation || destroyed || !inBlueskyEditor) return;
			void reportFailure(cause, 'composer.bluesky.authorization');
			blueskyMessage = blueskyConsentUnavailable;
		} finally {
			if (seq === generation && !destroyed) blueskyBusy = false;
		}
	}
	function blueskyContinuationKey(intent: string) {
		return `craftsky-bluesky-consent:${intent}`;
	}
	function blueskyContinuationBinding(
		value: Draft,
		revision: string | undefined
	) {
		return JSON.stringify([session.id, value.owner, value.id, revision]);
	}
	function selectionAfterBlueskyConsent(value: Draft, query: URLSearchParams) {
		const intent = query.get('blueskyIntent');
		const outcome = query.get('blueskyConsent');
		if (
			!intent ||
			!outcome ||
			!canCrossPost ||
			value.blueskyCaption === undefined
		)
			return;
		const key = blueskyContinuationKey(intent);
		try {
			if (
				sessionStorage.getItem(key) !==
				blueskyContinuationBinding(value, value.revision)
			)
				return;
			sessionStorage.removeItem(key);
		} catch {
			return;
		}
		if (outcome === 'approved') {
			if (blueskyCaptionError(value.blueskyCaption, value.sponsored)) {
				openBluesky();
				return;
			}
			blueskySelected = true;
			blueskyReviewedSponsored = value.sponsored;
			notice =
				'Bluesky permission granted. Review your project and choose Post when ready.';
		} else {
			notice = blueskyConsentUnavailable;
		}
	}
	async function startBlueskyConsent() {
		if (blueskyBusy || blueskyError || !canCrossPost || !inBlueskyEditor)
			return;
		const seq = generation;
		const account = session.id;
		const intent = crypto.randomUUID();
		const key = blueskyContinuationKey(intent);
		blueskyBusy = true;
		blueskyMessage = '';
		draft.blueskyCaption = blueskyText;
		try {
			const snapshot = $state.snapshot(draft as unknown) as Draft;
			const revision = await checkpoint(snapshot.owner, snapshot);
			if (
				seq !== generation ||
				destroyed ||
				account !== session.id ||
				!inBlueskyEditor
			)
				return;
			const returnTo = `/compose?draft=${snapshot.id}&blueskyIntent=${intent}`;
			const response = await fetch('/api/auth/start', {
				method: 'POST',
				headers: {
					'Content-Type': 'application/json',
					'X-Craftsky-Account-Id': account
				},
				body: JSON.stringify({ kind: 'blueskyCrossPost', returnTo }),
				signal: controller.signal
			});
			if (!response.ok) throw new Error('Bluesky consent unavailable');
			const result = (await response.json()) as { authUrl: string };
			const target = new URL(result.authUrl);
			if (
				target.protocol !== 'https:' &&
				!(
					target.protocol === 'http:' &&
					['127.0.0.1', 'localhost'].includes(target.hostname)
				)
			)
				throw new Error('Invalid authorization target');
			if (
				seq !== generation ||
				destroyed ||
				account !== session.id ||
				!inBlueskyEditor
			)
				return;
			try {
				sessionStorage.setItem(
					key,
					blueskyContinuationBinding(snapshot, revision)
				);
			} catch (cause) {
				throw new UserFacingError(
					'This browser could not save the authorization return. Check your browser storage and try again.',
					{ cause }
				);
			}
			// Browser Back before a provider callback should reopen the saved editor too.
			blueskyLeaving = true;
			const state = { ...page.state };
			delete state.projectDetail;
			replaceState(returnTo + '&blueskyConsent=denied', state);
			window.location.assign(target.href);
		} catch (cause) {
			if (
				seq !== generation ||
				destroyed ||
				(!inBlueskyEditor && !blueskyLeaving)
			)
				return;
			const failure =
				cause instanceof UserFacingError
					? cause.message
					: blueskyAuthorizationStartFailed;
			if (blueskyLeaving) notice = failure;
			blueskyLeaving = false;
			void reportFailure(cause, 'composer.bluesky.authorization');
			blueskyMessage = failure;
		} finally {
			if (seq === generation && !destroyed && !blueskyLeaving)
				blueskyBusy = false;
		}
	}
	function message(e: unknown, operation: DiagnosticOperation) {
		void reportFailure(e, operation);
		if (e instanceof APIError && e.fields) {
			for (const field of Object.keys(e.fields)) {
				const match = /^project\.common\.pattern(?:s\[(\d+)\])?\.url$/.exec(
					field
				);
				if (match) return patternLinkErrorAt(Number(match[1] ?? 0));
			}
			return `${apiErrorMessage(e)} ${Object.entries(e.fields)
				.map(([field, value]) => `${projectValidationLabel(field)}: ${value}`)
				.join(' · ')}`;
		}
		if (e instanceof APIError) return apiErrorMessage(e);
		return userErrorMessage(e);
	}
	async function saveDraft(destination = closeDestination) {
		const lifecycle = recovery,
			seq = generation;
		if (
			!lifecycle?.active ||
			!canSaveDraft ||
			locked ||
			mediaEdits.length ||
			!changed
		)
			return;
		previews?.pause();
		closing = true;
		error = '';
		try {
			await lifecycle.checkpoint($state.snapshot(draft as unknown) as Draft);
			if (seq !== generation || destroyed || recovery !== lifecycle) return;

			stored = 'Draft saved on this device';
			closeDialog.close();
			window.dispatchEvent(
				new CustomEvent('craftsky-draft-saved', {
					detail: { accountId: session.id, did: lifecycle.owner }
				})
			);
			await leaveEditor(destination);
		} catch (e) {
			if (seq === generation && !destroyed && !presentFieldErrors(e))
				error = message(e, 'composer.saveDraft');
		} finally {
			if (seq === generation && !destroyed) closing = false;
		}
	}

	async function addAttachments(files: FileList | null) {
		if (!files || locked) return;
		try {
			const kind = attachmentSelection(Array.from(files));
			if (kind === 'video') {
				if (!canAddVideo)
					throw new InputError('Video cannot be added to this post.');
				await addVideo(files);
			} else if (kind === 'images') await addImages(files);
		} catch (e) {
			error = message(e, 'composer.addAttachments');
		}
	}
	async function addImages(files: FileList | null) {
		if (!files || locked) return;
		const seq = generation;
		busy = true;
		error = '';
		try {
			if (draft.images.length + files.length > 8)
				throw new InputError('Choose up to eight images.');
			const prepared: DraftMedia[] = [];
			for (const file of Array.from(files)) {
				progress = `Preparing image ${prepared.length + 1} of ${files.length}…`;
				prepared.push(await prepareImage(file, file.name));
			}
			if (seq === generation && !destroyed) {
				draft.images = [...draft.images, ...prepared];
				if (!retainedExternal) {
					draft.external = undefined;
					draft.externalImage = undefined;
					draft.externalSource = undefined;
					draft.externalResolvedURI = undefined;
				}
				if (draft.edit?.post.video) draft.embedChanges = null;
			}
		} catch (e) {
			if (seq === generation && !destroyed && !presentFieldErrors(e))
				error = message(e, 'composer.addImages');
		} finally {
			if (seq === generation && !destroyed) {
				busy = false;
				publishing = false;
				progress = '';
			}
		}
	}
	async function addVideo(files: FileList | null) {
		if (!files?.[0] || locked) return;
		const seq = generation;
		busy = true;
		error = '';
		try {
			const value = await inspectVideo(files[0]);
			if (seq === generation && !destroyed) {
				draft.video = value;
				videoDetailsRequest = value.id;
				draft.external = undefined;
				draft.externalImage = undefined;
				draft.externalSource = undefined;
				draft.externalResolvedURI = undefined;
				draft.videoRecovery = 0;
			}
		} catch (e) {
			if (seq === generation && !destroyed && !presentFieldErrors(e))
				error = message(e, 'composer.addVideo');
		} finally {
			if (seq === generation && !destroyed) busy = false;
		}
	}
	async function previewThumbnail(
		thumb: JsonObject,
		signal: AbortSignal
	): Promise<DraftMedia | undefined> {
		if (
			typeof thumb.bytes !== 'string' ||
			!/^(image\/jpeg|image\/png|image\/webp)$/.test(str(thumb.mimeType)) ||
			thumb.bytes.length > 1_333_336 ||
			thumb.bytes.length % 4 !== 0
		)
			return;
		try {
			const decoded = atob(thumb.bytes);
			if (
				decoded.length > 1_000_000 ||
				btoa(decoded) !== thumb.bytes ||
				signal.aborted
			)
				return;
			const image = await prepareImage(
				new Blob([Uint8Array.from(decoded, (char) => char.charCodeAt(0))], {
					type: str(thumb.mimeType)
				}),
				'Link preview'
			);
			return signal.aborted ? undefined : image;
		} catch {
			return;
		}
	}
	function dismissPreview() {
		if (locked) return;
		draft.externalDismissed = true;
		externalFrozen = false;
		draft.external = undefined;
		draft.externalImage = undefined;
		draft.externalSource = undefined;
		draft.externalResolvedURI = undefined;
		if (draft.edit && record(record(draft.edit.editable.embed).external).uri)
			draft.embedChanges = null;
	}
	async function immediateImage(
		image: DraftMedia,
		signal: AbortSignal
	): Promise<void> {
		if (image.uploaded || image.existingIndex !== undefined) return;
		if (!image.blob) throw new UserFacingError('An image file is missing.');
		const result = await api.media.image(image.blob, image.mime, signal);
		image.uploaded = result.blob;
	}
	function checkpoint(owner: string, value: Draft) {
		const lifecycle = recovery;
		return lifecycle?.owner === owner && lifecycle.id === value.id
			? lifecycle.checkpoint(value)
			: Promise.reject(new UserFacingError('This editor has already closed.'));
	}
	async function submit(
		action: 'publish' | 'schedule' | 'publish-now' = 'publish'
	) {
		if (busy || closing || mediaTasks.length || mediaEdits.length || loading)
			return;
		if (
			action === 'publish' &&
			canCrossPost &&
			blueskySelected &&
			(blueskyReviewedSponsored !== draft.sponsored ||
				blueskyCaptionError(draft.blueskyCaption ?? '', draft.sponsored))
		) {
			openBluesky();
			return;
		}
		if (draft.pending) {
			await retry();
			return;
		}
		if (draft.kind === 'project') {
			const common = record(draft.project?.common);
			const index = patternRows(common).findIndex((pattern) =>
				invalidPatternLink(str(pattern.url))
			);
			if (index >= 0) {
				error = patternLinkErrorAt(index);
				focusField(
					findField(projectPatternLabels(str(common.craftType)).title)
				);
				return;
			}
		}
		if (action === 'schedule' && !draft.scheduleId && !premium.allowed()) {
			await premium.require('Scheduled posts');
			return;
		}
		const owner = session.did,
			ownedApi = api,
			seq = generation;
		if (draft.projectUpdateSource) {
			busy = true;
			const ready = await reviewProjectSource();
			if (seq !== generation) return;
			busy = false;
			if (!ready) return;
		}
		publicationController = new AbortController();
		const signal = AbortSignal.any([
			controller.signal,
			publicationController.signal
		]);
		const resolveMention = async (handle: string) =>
			(await ownedApi.search.resolveMention(handle, signal)).did;
		photoError = '';
		const sourcePhotos = draft.images.map((image) => image.blob);
		const working = $state.snapshot(draft as unknown) as Draft;
		// Snapshots clone Blobs. Keep immutable source identities for private upload retries.
		if (action !== 'publish' && working.video && draft.video) {
			working.video.blob = draft.video.blob;
			working.video.thumbnail = draft.video.thumbnail;
		}
		const savedCaption = working.edit?.editable ?? working.scheduleBaseline;
		if (working.text !== savedCaption?.text) {
			const leading = working.text.length - working.text.trimStart().length;
			working.text = working.text.trim();
			if (working.projectLinks)
				working.projectLinks = working.projectLinks.map((link) => ({
					...link,
					start: link.start - leading,
					end: link.end - leading
				}));
		}
		previews?.pause();
		busy = true;
		error = '';
		notice = '';
		try {
			const errors = validateDraft(working, action !== 'publish');
			if (errors.length) {
				const text = findField(
					working.reply
						? `Write your ${responseLabel(working).toLowerCase()}`
						: working.kind === 'project'
							? 'Project description'
							: 'What would you like to share?'
				);
				const textErrors = errors.filter(
					(message) =>
						message === 'Add some text to your post.' ||
						message.startsWith('Posts can contain')
				);
				if (textErrors.length) showFieldError(text, textErrors.join(' '));
				const remaining = errors.filter(
					(message) => !textErrors.includes(message)
				);
				const mapped: string[] = [];
				const groups = new Map<HTMLElement, string[]>();
				const craft = str(record(working.project?.common).craftType);
				const labels: [RegExp, string][] = [
					[/^Choose a primary craft/, 'Primary craft'],
					[/^Choose a project status/, 'Status'],
					[/^Project name/, 'Project name'],
					[
						/^(Pattern |Designer|Publisher|Use up to five patterns)/,
						projectPatternLabels(craft).title
					],
					[/languages/, 'Post languages'],
					[/^Video descriptions/, 'Video description'],
					[/images|Image descriptions|^The video/, 'Photos'],
					[/^Link previews|link preview URL/, 'Link preview']
				];
				for (const message of remaining) {
					const label = /^(Gauge|Fit notes|Project subtype)/.test(message)
						? `${craft ? projectLabel(craft) : 'Craft'} details`
						: labels.find(([pattern]) => pattern.test(message))?.[1];
					const field =
						(label && findField(label)) || findField('Post options');
					if (field) {
						groups.set(field, [...(groups.get(field) || []), message]);
						mapped.push(message);
					}
				}
				for (const [field, messages] of groups)
					showFieldError(field, messages.join(' '));

				for (const message of mapped)
					remaining.splice(remaining.indexOf(message), 1);
				if (!remaining.length) {
					focusField(
						textErrors.length
							? text
							: document.querySelector<HTMLElement>('[aria-invalid=true]') ||
									undefined
					);
					return;
				}
				throw new InputError(remaining.join(' '));
			}
			const facets = await buildDraftFacets(working, resolveMention);
			if (working.kind === 'standard' && !working.reply) {
				const addresses = projectFacetTargets(working.text, facets);
				if (
					addresses.size > maxLinkedProjects &&
					(await resolveProjectMakes(addresses, signal)).size >
						maxLinkedProjects
				)
					throw new InputError(linkedProjectLimitMessage);
			}
			signal.throwIfAborted();
			publishing = true;
			scheduling = action === 'schedule';
			let pending: PendingWrite;
			if (action === 'schedule' || action === 'publish-now') {
				if (action === 'schedule' && !validScheduleDate(scheduleAt))
					throw new InputError(
						'Choose a whole-minute time from five minutes through 28 days from now.'
					);
				const scheduledAt = scheduledUTCDate(scheduleAt);
				const payload = await buildSchedulePayload(
					working,
					api,
					signal,
					(current, total) => {
						if (seq === generation && !destroyed)
							progress = `Saving private media ${current} of ${total}…`;
					},
					facets
				);
				if (action === 'publish-now') {
					if (!working.scheduleId)
						throw new UserFacingError('This post is not scheduled.');
					pending = {
						key: working.id,
						kind: 'schedule-publish',
						body: { payload },
						rkey: working.scheduleId
					};
				} else {
					pending = {
						key: working.id,
						kind: working.scheduleId ? 'schedule-update' : 'schedule-create',
						body: { scheduledAt, payload },
						rkey: working.scheduleId
					};
				}
			} else {
				for (let index = 0; index < working.images.length; index++) {
					progress = `Uploading image ${index + 1} of ${working.images.length}…`;
					const image = working.images[index];
					if (image.uploaded || image.existingIndex !== undefined) continue;
					const bytes = image.blob;
					if (!bytes)
						throw new UserFacingError(
							`Photo ${index + 1} is missing. Please add it again.`
						);
					try {
						const result = await uploadPhoto(
							() => ownedApi.media.image(bytes, image.mime, signal),
							signal
						);
						signal.throwIfAborted();
						if (seq !== generation || destroyed) return;
						image.uploaded = result.blob;
						const original = draft.images[index];
						if (
							original?.id === image.id &&
							original.blob === sourcePhotos[index]
						)
							original.uploaded = result.blob;
					} catch (cause) {
						if (signal.aborted || seq !== generation || destroyed) throw cause;
						const operation = photoOperation(cause);
						// Exhausted network failures would otherwise be treated as ordinary offline events.
						void reportFailure(
							operation === 'composer.photo.connection'
								? new Error('Photo upload retries exhausted', { cause })
								: cause,
							operation
						);
						const help =
							cause instanceof APIError &&
							[401, 403, 429].includes(cause.status)
								? apiErrorMessage(cause)
								: 'Try posting again or replace this photo.';
						photoError = `Couldn’t upload photo ${index + 1}. ${help}`;
						return;
					}
				}
				if (working.externalImage) {
					await immediateImage(working.externalImage, signal);
					if (working.external)
						working.external.thumb = working.externalImage.uploaded;
				}
				if (working.kind === 'project' && working.project) {
					const before = working.edit?.editable;
					working.project = await projectFacets(
						working.project,
						before ? record(before.project) : undefined,
						resolveMention,
						facetHashtags(
							working.text,
							before?.text === working.text ? before.facets : facets
						)
					);
				}
				let body: JsonObject;
				if (working.edit) {
					body = editChanges(working, facets) as unknown as JsonObject;
					if (working.video) {
						const completed = await uploadVideo(
							api,
							owner,
							working.video,
							signal,
							(value) => {
								if (seq === generation && !destroyed) progress = value;
							},
							undefined,
							(working.videoRecovery || 0) === 1
						);
						if ('video' in completed) {
							body.embed = {
								$type: 'app.bsky.embed.video',
								video: completed.video.blob as unknown as JsonObject,
								jobId: completed.video.jobId,
								alt: completed.video.alt,
								...(completed.video.aspectRatio
									? { aspectRatio: completed.video.aspectRatio }
									: {})
							};
							body.images = null;
						}
					}
					if (!Object.keys(body).length) {
						notice = 'There are no changes to save.';
						return;
					}
				} else {
					const payload = postPayload(working, facets);
					if (
						action === 'publish' &&
						blueskySelected &&
						canCrossPostProject(working, false)
					) {
						const text = blueskyCaptionText(
							working.blueskyCaption ?? '',
							working.sponsored
						);
						const captionFacets = await buildBlueskyFacets(
							text,
							resolveMention
						);
						signal.throwIfAborted();
						payload.blueskyCrossPost = {
							text,
							...(captionFacets.length ? { facets: captionFacets } : {})
						};
					}
					if (working.video)
						payload.embed = await uploadVideo(
							api,
							owner,
							working.video,
							signal,
							(value) => {
								if (seq === generation && !destroyed) progress = value;
							},
							undefined,
							(working.videoRecovery || 0) === 1
						);
					body = payload as unknown as JsonObject;
				}
				pending = freezeWrite(body, working);
			}
			if (seq !== generation || destroyed) return;
			working.pending = pending;
			draft = working;
			// Keep an exact durable request before starting an externally visible write.
			try {
				await checkpoint(owner, $state.snapshot(draft as unknown) as Draft);
			} catch (storageError) {
				draft.pending = undefined;
				throw storageError;
			}
			if (seq !== generation || destroyed) return;
			await perform(pending, owner, seq, working.id);
		} catch (e) {
			if (seq === generation && !destroyed && !presentFieldErrors(e))
				error =
					publicationController.signal.aborted && !draft.pending
						? 'Publishing stopped. Your edits are still here; choose Save draft to keep them.'
						: message(e, 'composer.submit');
		} finally {
			if (seq === generation && !destroyed) {
				busy = false;
				publishing = false;
				progress = '';
			}
		}
	}
	async function retry() {
		if (busy || !draft.pending) return;
		publicationController = new AbortController();
		const seq = generation,
			owner = session.did;
		busy = true;
		publishing = true;
		scheduling =
			!!draft.pending.kind?.startsWith('schedule-') &&
			draft.pending.kind !== 'schedule-publish';
		error = '';
		try {
			await perform(
				$state.snapshot(draft.pending as unknown) as PendingWrite,
				owner,
				seq,
				draft.id
			);
		} catch (e) {
			if (seq === generation && !destroyed && !presentFieldErrors(e))
				error = message(e, 'composer.retry');
		} finally {
			if (seq === generation && !destroyed) {
				busy = false;
				publishing = false;
				progress = '';
			}
		}
	}
	async function perform(
		pending: PendingWrite,
		owner: string,
		seq: number,
		draftId: string
	) {
		progress =
			pending.kind === 'schedule-publish'
				? 'Confirming scheduled publication…'
				: scheduling
					? 'Saving schedule…'
					: 'Confirming your post…';
		const lifecycle =
			recovery?.owner === owner && recovery.id === draftId
				? recovery
				: undefined;
		try {
			const result = await executePublication(
				api,
				pending,
				AbortSignal.any([controller.signal, publicationController.signal])
			);
			if (seq !== generation || destroyed) return;
			// The server confirmed the write. Disk cleanup and navigation can finish
			// without holding the publishing dialog open.
			publishing = false;
			notify(result.notice);
			// Historical imports converge through indexed profile/search reads. The
			// ordinary publication overlay prepends to home feeds and profile lists.
			if (result.post && !draft.instagramImport)
				publications?.accept(
					result.post,
					context,
					draft.projectUpdateSource,
					!!pending.body.blueskyCrossPost
				);
			if (result.edit)
				publications?.watchEdit(pending.rkey!, result.edit, () =>
					api.posts.get(pending.did!, pending.rkey!)
				);
			const destination =
				pending.kind === 'edit'
					? result.destination!
					: draft.instagramImport
						? instagramImportDestination
						: pending.body.blueskyCrossPost
							? result.destination || closeDestination
							: origin || result.destination || closeDestination;
			// An accepted public write stays accepted even if local cleanup fails.
			// A retained pending draft can only recheck the original idempotent action.
			await (lifecycle?.complete() ?? Promise.resolve()).catch((error) => {
				void reportFailure(error, 'composer.perform');
			});
			if (seq !== generation || destroyed) return;
			draft.pending = undefined;

			try {
				await leaveEditor(destination);
			} catch {
				error =
					'Your action completed, but the next page could not be opened. Use navigation to continue.';
			}
		} catch (e) {
			if (seq !== generation || destroyed) return;
			const uncertain =
				e instanceof MutationOutcomeUnknownError ||
				(e instanceof APIError &&
					!isDefinitiveWriteFailure(e.code) &&
					!(
						pending.kind === 'schedule-publish' &&
						e.code === 'scheduled_publication_failed'
					) &&
					(e.status === 0 || e.status >= 500));
			if (uncertain) {
				error =
					'This action is still being confirmed. The exact request has been saved. Retry to check the same action; do not create a second post.';
			} else {
				draft.pending = undefined;
				if (
					e instanceof APIError &&
					e.code === 'video_blob_missing' &&
					draft.video
				) {
					draft.videoRecovery = (draft.videoRecovery || 0) + 1;
				}
				await lifecycle?.rejected();
				// Field errors belong to the editor, outside the modal progress dialog.
				publishing = false;
				await tick();
				if (seq !== generation || destroyed) return;
				if (
					e instanceof APIError &&
					e.code === 'instagram_post_already_imported' &&
					draft.instagramImport
				)
					error =
						'This Instagram post already has an import in progress or has been posted. Return to Instagram settings to check its status before trying again.';
				else if (e instanceof APIError && e.status === 409 && draft.edit)
					error =
						'This post changed while you were editing. Your edits are still here. Reload the current post before applying your changes.';
				else if (e instanceof APIError && e.code === 'video_blob_missing')
					error =
						(draft.videoRecovery || 0) < 2
							? 'The video could not be retrieved. Try publishing again to upload a fresh copy.'
							: 'The video could not be restored. Remove it and choose the file again.';
				else if (
					pending.kind === 'schedule-publish' &&
					e instanceof APIError &&
					e.code === 'scheduled_publication_failed'
				)
					error =
						'This post could not be published. Check Scheduled posts for details.';
				else if (
					pending.kind?.startsWith('schedule-') &&
					e instanceof APIError &&
					e.code === 'scheduled_post_publishing'
				)
					error =
						'Publication has already started. Return to Scheduled posts to check its status.';
				else if (e instanceof APIError && e.code === 'project_link_limit')
					error = linkedProjectLimitMessage;
				else if (!presentFieldErrors(e)) error = message(e, 'composer.perform');
			}
		}
	}
	function beforeLeave(event: BeforeUnloadEvent) {
		// The Bluesky provider opens only after the exact draft is checkpointed.
		if (blueskyLeaving) return;
		if ((changed || mediaEdits.length) && !draft.pending) {
			event.preventDefault();
			event.returnValue = '';
		}
	}
</script>

<PublishingOverlay
	active={publishing}
	onstop={() => publicationController.abort()}
	video={!!draft.video}
	fraction={progress.match(/(\d+(?:\.\d+)?)%/)
		? Number(progress.match(/(\d+(?:\.\d+)?)%/)![1])
		: undefined}
	label={progress.startsWith('Uploading') ||
	progress.startsWith('Processing') ||
	progress.startsWith('Saving ') ||
	progress.startsWith('Confirming scheduled')
		? progress
		: draft.edit
			? 'Saving changes…'
			: scheduling
				? 'Scheduling post…'
				: draft.reply
					? `Publishing ${responseLabel(draft).toLowerCase()}…`
					: 'Publishing post…'}
/>
<svelte:window onbeforeunload={beforeLeave} />
<section
	class="composer"
	class:response-composer={composingResponse}
	{@attach composingResponse ? fitResponseViewport : undefined}
	{@attach composingResponse ? dismissResponseKeyboard : undefined}
>
	<header class="composer-heading page-appbar">
		<a
			class="close-composer"
			href={closeDestination}
			aria-label={needsProjectChoice ? 'Close project picker' : 'Close editor'}
			aria-disabled={closing}
			onclick={(event) => {
				event.preventDefault();
				requestClose();
			}}
		>
			<Icon name="close" />
		</a>
		<h1>{title}</h1>
		{#if canSaveDraft && !needsProjectChoice}<button
				class="save-draft"
				type="button"
				onclick={() => saveDraft()}
				disabled={!initialized ||
					!changed ||
					closing ||
					busy ||
					mediaTasks.length > 0 ||
					mediaEdits.length > 0 ||
					!!draft.pending}
			>
				{existingDraft ? 'Save changes' : 'Save draft'}
			</button>{/if}
	</header>
	{#if error && (!initialized || !draft.instagramImport)}<Snackbar
			message={error}
			warning
			onDismiss={() => (error = '')}
		/>{/if}
	{#if notice}<Snackbar message={notice} onDismiss={() => (notice = '')} />{/if}
	{#if loading}<p role="status" class="loading">
			Loading your editor…
		</p>{:else if !initialized}<button
			onclick={() =>
				initialize(
					session.did,
					path.join('/'),
					new URLSearchParams(page.url.search)
				)}
		>
			Try loading the editor again
		</button>{:else if needsProjectChoice}
		<ProjectPicker {api} {choosingMake} onchoose={chooseProjectUpdate} />
	{:else}
		<form
			class:project-composer={draft.kind === 'project'}
			onsubmit={(e) => {
				e.preventDefault();
			}}
		>
			<div class="composer-scroll">
				{#if draft.instagramImport}<p class="notice">
						Imported from Instagram · {new Date(
							draft.instagramImport.createdAt
						).toLocaleDateString()}. This will appear on your profile and in
						search using its original date, without adding it to the home feed.
					</p>
					{#if error}<p class="notice" role="alert">{error}</p>{/if}
				{/if}
				{#if draft.pending}<section class="composer-pending">
						<h2>Waiting for confirmation</h2>
						<p>
							Your original action is saved and editing is paused while its
							outcome is checked.
						</p>
						<button class="primary" disabled={busy} onclick={retry}>
							Check the same action
						</button>
					</section>{/if}
				{#if context}<div class="target-context">
						<ComposerTarget post={context} fullText={!!draft.reply} />
					</div>{/if}
				{#if staleProject}
					<section class="notice" aria-label="Newer project details">
						<p role="status">This project has a newer update.</p>
						<button type="button" onclick={() => chooseStaleProject(false)}>
							Keep draft details
						</button>
						<button type="button" onclick={() => chooseStaleProject(true)}>
							Load latest details
						</button>
					</section>
				{/if}
				<fieldset
					disabled={locked}
					class="editor-fields"
					{@attach composingResponse && !draft.pending
						? scrollToResponseEditor
						: undefined}
				>
					{#snippet attachments()}
						<section
							class="composer-section attachment-section"
							data-field="Photos"
						>
							{#if !draft.video && !retainedVideo && !retainedExternal}<PhotoAttachments
									images={draft.images}
									required={draft.kind === 'project'}
									disabled={locked}
									{canAddVideo}
									onadd={addAttachments}
									onchange={(images) => {
										photoError = '';
										draft.images = images;
									}}
									onBusyChange={mediaBusy}
									onEditingChange={mediaEditing}
								/>{/if}
							{#if draft.video}<VideoAttachment
									media={draft.video}
									customThumbnail={customVideoThumbnail}
									onthumbnail={(image) => {
										if (draft.video) {
											draft.video.thumbnail = image;
											draft.video.scheduledCoverId = undefined;
										}
									}}
									onframe={(percent) => {
										if (draft.video)
											draft.video.thumbnailFramePercent = percent;
									}}
									autoOpen={videoDetailsRequest === draft.video.id}
									disabled={locked}
									onalt={(value) => {
										if (draft.video) draft.video.alt = value;
									}}
									onremove={() => {
										draft.video = undefined;
										draft.videoRecovery = 0;
									}}
								/>{/if}
							{#if retainedVideo && draft.edit?.post.video}
								<div class="video-editor">
									<VideoPlayer
										video={draft.edit.post.video}
										{api}
										did={draft.edit.post.author.did}
										rkey={draft.edit.post.rkey}
									/>
									<label>
										Video description<textarea
											spellcheck="true"
											rows="2"
											maxlength="1000"
											value={str(
												draft.embedChanges?.alt ??
													record(draft.edit.editable.embed).alt
											)}
											oninput={(e) =>
												(draft.embedChanges = { alt: e.currentTarget.value })}
										></textarea>
									</label>
									<button
										type="button"
										class="danger"
										onclick={() => (draft.embedChanges = null)}
									>
										Remove published video
									</button>
								</div>
							{/if}
						</section>
					{/snippet}
					{#if draft.kind === 'project'}{@render attachments()}{/if}
					{#if draft.kind === 'project' && draft.project}<ProjectEditor
							{api}
							owner={session.id + ':' + session.did}
							disabled={locked}
							precedingHashtags={hashtagsInText(draft.text)}
							project={draft.project}
							onchange={(value) => (draft.project = value)}
						/>{/if}
					{#if challenge && draft.project && includesChallenge(draft.text, draft.project, challenge.hashtag)}
						<p class="challenge-entry" role="status">
							<span aria-hidden="true">
								{#if challenge.iconSvg}<span
										class="artwork"
										style:mask={challengeMask(challenge.iconSvg) +
											' center / contain no-repeat'}
									></span>{:else}<Icon name="trophy" size={20} />{/if}
							</span>
							<strong>Entering {challenge.name}</strong>
						</p>
					{/if}
					<div class="post-text-label">
						<FacetTextInput
							bind:this={textEditor}
							{api}
							label={draft.reply
								? `Write your ${responseLabel(draft).toLowerCase()}`
								: draft.kind === 'project'
									? 'Project description'
									: 'What would you like to share?'}
							hint="required"
							value={draft.text}
							onchange={changePostText}
							allowed={linkingProjects
								? ['mention', 'hashtag', 'project']
								: ['mention', 'hashtag']}
							projectLinks={draft.projectLinks}
							filterProjectSuggestions={linkingProjects
								? unlinkedProjectSuggestions
								: undefined}
							onprojectlink={linkingProjects ? applyProjectLink : undefined}
							onprojectpaste={linkingProjects ? handleProjectPaste : undefined}
							rows={draft.reply
								? 5
								: draft.kind === 'project'
									? 6
									: draft.quote
										? 3
										: 5}
							disabled={locked}
							className="post-text"
							placeholder={draft.reply
								? `Add your ${responseLabel(draft).toLowerCase()}…`
								: draft.kind === 'project'
									? `Tell everyone about your project.\n\n${postFormattingHelp}`
									: draft.quote
										? postPrompt
										: `${postPrompt}\n\n${postFormattingHelp}`}
						/>
					</div>
					{#if linkingProjects && pastedProject}
						<div class="project-link-actions" aria-label="Pasted project link">
							<button type="button" onclick={convertPastedProject}>
								Link to project
							</button>
							<button
								type="button"
								aria-label="Keep the original project URL"
								onclick={() => (pastedProject = undefined)}
							>
								Keep URL
							</button>
						</div>
					{/if}
					<p class:over-limit={draftSize > 2000} class="character-count">
						{draftSize}/2000
					</p>
					<div
						class="metadata-controls"
						aria-label="Post options"
						data-field="Post options"
					>
						<LanguagePicker
							owner={session.id + ':' + session.did}
							languages={draft.langs}
							disabled={locked}
							onchange={(value) => (draft.langs = value)}
						/>
						{#if !draft.reply}<SponsoredPicker
								owner={session.id + ':' + session.did}
								value={draft.sponsored}
								disabled={locked}
								onchange={(value) => (draft.sponsored = value)}
							/>{/if}
						{#if linkingProjects}<button
								type="button"
								class="project-link-control"
								aria-label="Link project"
								title="Link project"
								onclick={() => textEditor?.insertProjectTrigger()}
								disabled={locked}
							>
								<Icon name="projectPost" />
							</button>{/if}
						{#if canChooseSchedule && !draft.pending}<SchedulePicker
								owner={session.id + ':' + session.did}
								later={showSchedule}
								value={scheduleAt}
								disabled={locked}
								fixed={!!draft.scheduleId}
								allowed={canSchedule}
								full={scheduleFull}
								onchange={changeSchedule}
							/>{/if}
						{#if canCrossPost}<button
								bind:this={blueskyTrigger}
								type="button"
								class="project-link-control bluesky-control"
								aria-label="Share to Bluesky"
								aria-controls={inBlueskyEditor
									? blueskyEditorId + '-page'
									: undefined}
								aria-pressed={blueskySelected}
								title={blueskySelected
									? 'Sharing to Bluesky'
									: 'Share to Bluesky'}
								onclick={openBluesky}
								disabled={locked || blueskyBusy || mediaEdits.length > 0}
							>
								<span class="bluesky-mark" aria-hidden="true"></span>
								{#if blueskySelected}
									<span class="bluesky-selection-badge" aria-hidden="true">
										<Icon name="check" size={12} bold />
									</span>
								{/if}
							</button>{/if}
						{#if canChooseCollections}
							{@const count = draft.collectionKeys?.length ?? 0}
							<button
								type="button"
								class="project-link-control collections-control"
								bind:this={collectionsTrigger}
								aria-label="Collections"
								title={count ? 'Collections (' + count + ')' : 'Collections'}
								aria-expanded={inCollections}
								aria-controls={inCollections
									? collectionsId + '-page'
									: undefined}
								disabled={locked || blueskyBusy || mediaEdits.length > 0}
								onclick={() =>
									pushState('', {
										...page.state,
										projectDetail: collectionsMarker
									})}
							>
								<Icon name="collections" />
								{#if count}<span class="composer-count-badge">
										{count}
									</span>{/if}
							</button>
						{/if}
					</div>
					{#if inCollections}
						<ComposerDetailPage
							id={collectionsId}
							title="Collections"
							focusTitle
							onback={() => history.back()}
						>
							<CollectionSelector
								{api}
								did={draft.owner}
								selection={draft.collectionKeys}
								change={(keys) => (draft.collectionKeys = keys)}
							/>
						</ComposerDetailPage>
					{/if}
					{#if inBlueskyEditor && canCrossPost}{@render blueskyPage()}{/if}
					{#if showSchedule && draft.video}<p class="schedule-warning">
							Video processing starts at the scheduled time. Your post may
							appear a few minutes later.
						</p>{/if}
					{#if canChooseSchedule && scheduleFull}<p class="schedule-warning">
							You can't schedule another post because you already have 3
							scheduled posts. <a href="/scheduled">Manage scheduled posts</a>
						</p>{/if}
					{#if draft.projectLinks?.length}
						<ul class="project-links" aria-label="Linked projects">
							{#each draft.projectLinks as link, index (`${link.start}:${link.url}`)}
								{@const address = canonicalProjectPost(link.url)}
								<li>
									{#if address}<a href={projectPostPath(address)}>
											{link.label}
										</a>{:else}<span>{link.label}</span>{/if}<button
										type="button"
										aria-label={`Remove link to ${link.label}`}
										onclick={() => {
											draft.projectLinks = draft.projectLinks?.filter(
												(_, entry) => entry !== index
											);
										}}
									>
										<Icon name="close" size={18} />
									</button>
								</li>
							{/each}
						</ul>
					{/if}

					{#if draft.kind === 'standard' && !draft.reply}
						<MultiSelect
							label="Crafts"
							placeholder="Choose up to 3 crafts"
							options={postCrafts}
							maximum={3}
							disabled={locked}
							values={(draft.crafts ?? []).map((c) => str(c.craftType))}
							onchange={(ids) =>
								void (draft.crafts = ids.map(
									(craftType) =>
										draft.crafts?.find((c) => c.craftType === craftType) ?? {
											craftType
										}
								))}
						/>
					{/if}
					{#if draft.external && !draft.images.length && !draft.quote && !draft.video && !retainedVideo}<div
							class="link-preview-section"
							data-field="Link preview"
						>
							<ComposerLinkPreview
								external={draft.external}
								image={draft.externalImage}
								thumbnailUrl={draft.edit?.post.external?.thumb?.url}
								loading={previewState.loading}
								index={retainedExternal ? 1 : previewState.index || 1}
								total={retainedExternal ? 1 : previewState.total || 1}
								disabled={locked}
								onremove={dismissPreview}
								onprevious={() => previews?.move(-1)}
								onnext={() => previews?.move(1)}
							/>
						</div>
					{:else if previewState.loading && !previewSuppressed && !draft.externalDismissed}<p
							role="status"
							class="link-preview-section"
							data-field="Link preview"
						>
							Loading link preview
						</p>{/if}
					{#if draft.externalDismissed && !previewSuppressed}<p
							class="link-preview-section preview-dismissed"
							role="status"
						>
							Link previews hidden <button
								type="button"
								disabled={locked}
								onclick={() => {
									draft.externalDismissed = false;
								}}
							>
								Undo
							</button>
						</p>{/if}
					{#if draft.kind !== 'project'}{@render attachments()}{/if}
				</fieldset>
			</div>
			<footer class="composer-actions">
				{#if photoError}<div class="composer-error" role="alert">
						{photoError}
					</div>
				{:else}<span class="muted" role="status">
						{progress || stored}
					</span>{/if}
				<div class="toolbar">
					{#if draft.scheduleId && !draft.pending}<button
							type="button"
							onclick={() => submit('publish-now')}
							disabled={busy}
						>
							Publish now
						</button>{/if}<button
						class="primary"
						type="button"
						onclick={() => submit(showSchedule ? 'schedule' : 'publish')}
						disabled={busy ||
							closing ||
							mediaTasks.length > 0 ||
							mediaEdits.length > 0 ||
							(showSchedule && scheduleFull) ||
							loading}
					>
						{busy
							? 'Working…'
							: draft.pending
								? 'Check action'
								: showSchedule
									? 'Save schedule'
									: draft.edit
										? 'Save changes'
										: draft.reply
											? responseLabel(draft)
											: 'Post'}
					</button>
				</div>
			</footer>
		</form>
	{/if}
</section>

<dialog
	bind:this={closeDialog}
	class="composer-close-dialog"
	aria-label={canSaveDraft ? 'Save your draft?' : 'Discard draft?'}
	oncancel={(event) => {
		if (closing) event.preventDefault();
	}}
>
	<h2>{canSaveDraft ? 'Save your draft?' : 'Discard draft?'}</h2>
	<p>
		{canSaveDraft
			? 'You can save this work on this device before closing.'
			: "Your changes won't be saved."}
	</p>
	{#if draft.pending}<p>
			Check the original action before discarding this draft.
		</p>{/if}
	{#if mediaEdits.length || mediaTasks.length || busy}<p>
			Finish or cancel your media edit before closing.
		</p>{/if}
	<div class="composer-close-actions">
		<button type="button" disabled={closing} onclick={keepEditing}>
			Keep editing
		</button><button
			type="button"
			class="danger"
			disabled={locked || mediaEdits.length > 0}
			onclick={discardDraft}
		>
			{existingDraft ? 'Discard changes' : 'Discard'}
		</button>{#if canSaveDraft}<button
				type="button"
				class="primary"
				disabled={locked || mediaEdits.length > 0 || !changed}
				onclick={() => saveDraft(closeTarget)}
			>
				{existingDraft ? 'Save changes' : 'Save draft'}
			</button>{/if}
	</div>
</dialog>

{#snippet blueskyPage()}
	<ComposerDetailPage
		id={blueskyEditorId}
		title={blueskyNeedsGrant
			? 'Allow CraftSky to post to Bluesky?'
			: 'Share to Bluesky'}
		onback={closeBluesky}
		focusTitle={blueskyNeedsGrant}
		describedby={blueskyNeedsGrant ? 'bluesky-consent-description' : undefined}
	>
		{#if blueskyNeedsGrant}
			<div class="bluesky-consent">
				<p id="bluesky-consent-description">
					Approve permission to create a Bluesky post from this account. You’ll
					return here to publish your project.
				</p>
				{#if blueskyMessage}<p role="alert">{blueskyMessage}</p>{/if}
			</div>
		{:else}
			<div class="bluesky-editor">
				<div class="bluesky-caption-field">
					<FacetTextInput
						{api}
						label="Bluesky caption"
						rows={3}
						value={blueskyText}
						onchange={(value) => (blueskyText = value)}
						describedby={blueskyError
							? 'bluesky-caption-count bluesky-caption-error'
							: 'bluesky-caption-count'}
						invalid={!!blueskyError}
						disabled={blueskyBusy}
					>
						{#snippet betweenLabelAndField()}
							{#if draft.sponsored}<p>{blueskySponsorship}</p>{/if}
						{/snippet}
					</FacetTextInput>
					<p id="bluesky-caption-count" class="bluesky-count" role="status">
						{textLength(finalBlueskyText)} of {blueskyCaptionLimit} characters
					</p>
					{#if blueskyError}<p role="alert" id="bluesky-caption-error">
							{blueskyError}
						</p>{/if}
				</div>
				<BlueskyCardPreview
					title={str(record(draft.project?.common).title)}
					description={draft.text}
					cover={draft.images[0]}
				/>
				{#if blueskySelected}
					<div class="composer-close-actions bluesky-remove">
						<button type="button" onclick={removeBluesky}>
							Remove Bluesky
						</button>
					</div>
				{/if}
				{#if blueskyMessage}<p role="status">{blueskyMessage}</p>{/if}
			</div>
		{/if}
		{#snippet actions()}
			{#if blueskyNeedsGrant}
				<div class="composer-close-actions bluesky-consent-actions">
					<button type="button" onclick={keepOnCraftSky}>
						Keep CraftSky only
					</button>
					<button
						type="button"
						class="primary"
						disabled={blueskyBusy}
						onclick={startBlueskyConsent}
					>
						{blueskyBusy ? 'Working…' : 'Continue to authorization'}
					</button>
				</div>
			{:else}
				<ComposerDetailAction
					label={blueskyBusy ? 'Working…' : 'Use this caption'}
					disabled={blueskyBusy}
					disablePrimary={!!blueskyError}
					ondone={() => void confirmBluesky()}
				/>
			{/if}
		{/snippet}
	</ComposerDetailPage>
{/snippet}

<style>
	.challenge-entry {
		display: flex;
		align-items: center;
		gap: 8px;
		overflow-wrap: anywhere;
	}
	.challenge-entry > span {
		display: flex;
		flex: none;
	}
	.artwork {
		width: 20px;
		height: 20px;
		background: currentColor;
	}

	.collections-control,
	.bluesky-control {
		position: relative;
		color: var(--ink);
	}
	.bluesky-control[aria-pressed='true'] {
		background: var(--primary-soft);
		box-shadow: inset 0 0 0 1px var(--primary);
	}
	.bluesky-mark {
		width: 22px;
		height: 22px;
		background: currentColor;
		mask: url('/atmosphere/bluesky-outline.svg') center / contain no-repeat;
	}
	.bluesky-selection-badge {
		position: absolute;
		inset-block-start: 4px;
		inset-inline-end: 4px;
		width: 16px;
		height: 16px;
		display: grid;
		place-items: center;
		border-radius: 50%;
		background: var(--primary);
		color: var(--on-primary);
		pointer-events: none;
	}
	.bluesky-selection-badge :global(svg) {
		width: 12px;
		height: 12px;
	}
	.bluesky-editor {
		display: grid;
		gap: 16px;
	}
	.bluesky-caption-field {
		display: grid;
		gap: 8px;
	}
	.bluesky-caption-field :global(textarea) {
		min-height: 104px;
	}
	.bluesky-editor p,
	.bluesky-consent p {
		margin: 0;
	}
	.bluesky-count {
		justify-self: end;
		color: var(--ink-2);
		font-size: 14px;
	}
	#bluesky-caption-error {
		color: var(--red-ink);
		font-size: 13px;
	}
	.bluesky-remove {
		justify-content: flex-start;
	}
	.bluesky-consent p + p {
		margin-top: 12px;
	}
	.bluesky-consent-actions {
		position: absolute;
		inset-inline: 16px;
		bottom: calc(16px + env(safe-area-inset-bottom));
	}
	.project-link-control {
		display: grid;
		place-items: center;
		width: 44px;
		height: 44px;
		padding: 8px;
		border: 0;
		background: transparent;
		box-shadow: none;
	}
	.project-link-actions {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.project-links {
		display: flex;
		flex-wrap: wrap;
		gap: 4px;
		padding: 0;
		margin: 0;
		list-style: none;
	}
	.project-links li {
		display: flex;
		align-items: center;
		gap: 4px;
		max-inline-size: 100%;
		padding-inline: 12px 8px;
		border: 1.5px solid var(--ink);
		border-radius: 999px;
		background: var(--surface);
		color: var(--ink);
		font-size: 13px;
		font-weight: 600;
		line-height: 1.3;
	}
	.project-links :is(a, span) {
		min-inline-size: 0;
		overflow-wrap: anywhere;
		color: inherit;
		text-decoration: none;
	}
	.project-links a:hover {
		text-decoration: underline;
	}
	.project-links button {
		flex: none;
		inline-size: 32px;
		min-block-size: 32px;
		padding: 0;
		border: 0;
		background: transparent;
		box-shadow: none;
	}
</style>
