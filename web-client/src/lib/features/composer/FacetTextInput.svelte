<script lang="ts">
	import { textareaPresentation } from './textarea-presentation';
	import { reportFailure } from '../diagnostics/client.ts';
	import { expectedFailure } from '../diagnostics/privacy.ts';
	import Avatar from '#lib/Avatar.svelte';
	import type { Author, ProjectTarget } from '#lib/api/types.ts';
	import {
		projectPostURL,
		type NamedProjectLink,
		type TextEditRange
	} from '#lib/project-links.ts';
	import Icon from '../shell/Icon.svelte';
	import FieldCounter from './FieldCounter.svelte';
	import { limitText, recordTextLimit } from './text-limit';
	import { onDestroy, tick, untrack, type Snippet } from 'svelte';
	import type { CraftskyAPI } from '#lib/api/client.ts';
	import {
		activeFacetToken,
		replaceFacetToken,
		type ActiveFacetToken
	} from './facet-input.ts';
	let {
		api,
		label,
		value,
		onchange,
		rows = 1,
		placeholder = '',
		disabled = false,
		allowed = ['mention', 'hashtag'],
		className = '',
		hint = '',
		describedby,
		invalid,
		betweenLabelAndField,
		precedingHashtags = [],
		maximum,
		maximumBytes,
		projectLinks = [],
		filterProjectSuggestions,
		onprojectlink,
		onprojectpaste,
		onsubmit = () => {}
	}: {
		api: CraftskyAPI;
		label: string;
		value: string;
		onchange: (value: string, edit?: TextEditRange) => void;
		rows?: number;
		placeholder?: string;
		disabled?: boolean;
		allowed?: ActiveFacetToken['kind'][];
		className?: string;
		hint?: string;
		describedby?: string;
		invalid?: boolean;
		betweenLabelAndField?: Snippet;
		precedingHashtags?: string[];
		maximum?: number;
		maximumBytes?: number;
		projectLinks?: NamedProjectLink[];
		filterProjectSuggestions?: (
			projects: ProjectTarget[],
			signal: AbortSignal
		) => Promise<ProjectTarget[]>;
		onprojectlink?: (
			link: NamedProjectLink,
			text: string,
			edit: TextEditRange
		) => Promise<boolean>;
		onprojectpaste?: (text: string, start: number) => void;
		onsubmit?: () => void;
	} = $props();
	const uid = $props.id();
	let caret = $state({ left: 0, top: 0 });
	let editor = $state<HTMLTextAreaElement>();
	let focused = $state(false);
	let composing = $state(false);
	let token = $state<ActiveFacetToken>();
	let choices = $state<
		{
			value: string;
			name: string;
			description?: string;
			author?: Author;
			project?: ProjectTarget;
		}[]
	>([]);
	let projectCursor = $state<string>();
	let active = $state(0);
	let loading = $state(false);
	let failed = $state(false);
	let failureReported = false;
	let timer: ReturnType<typeof setTimeout> | undefined;
	let controller: AbortController | undefined;
	let generation = 0;
	let dead = false;
	let dismissed = '';
	let pendingEdit: (TextEditRange & { source: string }) | undefined;
	const choiceCount = $derived(choices.length + (projectCursor ? 1 : 0));
	const open = $derived(
		focused &&
			!disabled &&
			!composing &&
			!!token &&
			(loading || choices.length > 0 || failed || token.kind === 'project')
	);
	function close() {
		generation++;
		clearTimeout(timer);
		controller?.abort();
		choices = [];
		projectCursor = undefined;
		loading = false;
		failed = false;
		token = undefined;
	}
	onDestroy(() => {
		dead = true;
		close();
	});
	$effect(() => {
		if (disabled) untrack(close);
	});
	$effect(() => {
		void api;
		untrack(close);
	});
	function update() {
		if (!editor || disabled || composing) return;
		const current = activeFacetToken(
			editor.value,
			editor.selectionStart,
			editor.selectionEnd,
			!!onprojectlink
		);
		if (
			!current ||
			(current.kind !== 'project' && !current.query) ||
			!allowed.includes(current.kind)
		) {
			close();
			dismissed = '';
			return;
		}
		const identity = `${current.kind}:${current.start}:${current.end}:${current.query}`;
		if (identity === dismissed) return;
		if (
			token &&
			current.kind === token.kind &&
			current.start === token.start &&
			current.end === token.end &&
			current.query === token.query
		)
			return;
		close();
		token = current;
		active = 0;
		loading = true;
		const revision = ++generation;
		controller = new AbortController();
		const signal = controller.signal;
		timer = setTimeout(() => {
			if (current.kind === 'project') {
				void loadProjectSuggestions(current, revision, signal);
				return;
			}
			void (
				current.kind === 'mention'
					? api.search
							.mentionSuggestions(current.query, 10, signal)
							.then((result) =>
								result.items.map((person) => ({
									value: person.handle,
									name: person.displayName || `@${person.handle}`,
									description: `@${person.handle}`,
									author: person
								}))
							)
					: api.search
							.hashtagSuggestions(current.query, 10, signal)
							.then((result) =>
								result.items.map((tag) => ({
									value: tag.tag,
									name: `#${tag.tag}`,
									description: `${tag.postCount ?? 0} ${(tag.postCount ?? 0) === 1 ? 'post' : 'posts'}`
								}))
							)
			)
				.then((items) => {
					if (!dead && revision === generation) {
						choices = items;
						loading = false;
						failureReported = false;
					}
				})
				.catch((error) => suggestionsFailed(error, revision, signal));
		}, 220);
	}
	function suggestionsFailed(
		error: unknown,
		revision: number,
		signal: AbortSignal
	) {
		if (dead || revision !== generation || signal.aborted) return;
		const unexpected = !expectedFailure(error);
		if (!unexpected || !failureReported)
			void reportFailure(error, 'composer.suggestions');
		if (unexpected) failureReported = true;
		loading = false;
		failed = true;
	}
	async function loadProjectSuggestions(
		current: ActiveFacetToken,
		revision: number,
		signal: AbortSignal,
		cursor?: string
	) {
		try {
			const page = await api.profiles.projectSuggestions(current.query, {
				limit: 20,
				signal,
				cursor
			});
			if (signal.aborted) return;
			const projects = await (filterProjectSuggestions?.(page.items, signal) ??
				page.items);
			if (signal.aborted || dead || revision !== generation) return;
			const existing = new Set(
				choices.map((option) => option.project?.makeUri)
			);
			const additions = projects.filter(
				(project) => !existing.has(project.makeUri)
			);
			const firstNew = choices.length;
			choices = [
				...choices,
				...additions.map((project) => ({
					value: project.displayName,
					name: project.displayName,
					description: project.status?.endsWith('#finished')
						? 'Finished'
						: project.status?.endsWith('#wip')
							? 'In progress'
							: undefined,
					project
				}))
			];
			projectCursor = page.cursor ?? undefined;
			loading = false;
			failureReported = false;
			if (cursor) {
				active = Math.max(0, Math.min(firstNew, choiceCount - 1));
				void scrollActive();
			}
		} catch (error) {
			suggestionsFailed(error, revision, signal);
		}
	}
	function loadMoreProjects() {
		if (!projectCursor || !controller || loading || token?.kind !== 'project')
			return;
		loading = true;
		failed = false;
		void loadProjectSuggestions(
			token,
			generation,
			controller.signal,
			projectCursor
		);
	}
	async function scrollActive() {
		await tick();
		document
			.getElementById(`${uid}-option-${active}`)
			?.scrollIntoView({ block: 'nearest' });
	}
	async function choose(index: number) {
		if (!editor || !choices[index] || !token) return;
		const current = activeFacetToken(
			editor.value,
			editor.selectionStart,
			editor.selectionEnd,
			!!onprojectlink
		);
		if (
			!current ||
			current.start !== token.start ||
			current.query !== token.query ||
			current.kind !== token.kind
		)
			return;
		const choice = choices[index];
		const next = replaceFacetToken(editor.value, current, choice.value);
		if (choice.project && onprojectlink) {
			const label = choice.name.trim();
			if (
				!(await onprojectlink(
					{
						start: current.start,
						end: current.start + label.length,
						label,
						url: projectPostURL(choice.project.postRef),
						makeUri: choice.project.makeUri
					},
					next.text,
					current
				))
			)
				return;
		}
		close();
		if (!choice.project)
			onchange(
				maximum
					? limitText(next.text, {
							graphemes: maximum,
							bytes: maximumBytes ?? maximum * 10
						})
					: next.text,
				current
			);
		await tick();
		if (dead || !editor) return;
		editor.focus();
		editor.setSelectionRange(next.caret, next.caret);
	}
	export async function insertProjectTrigger() {
		if (!editor || disabled || !onprojectlink) return;
		const { selectionStart: start, selectionEnd: end, value: current } = editor;
		const prefix = start === 0 || current[start - 1] === ' ' ? '' : ' ';
		const suffix = end < current.length && current[end] !== ' ' ? ' ' : '';
		const caret = start + prefix.length + 1;
		onchange(
			current.slice(0, start) + prefix + '!' + suffix + current.slice(end),
			{ start, end }
		);
		dismissed = '';
		await tick();
		focusAt(caret);
		update();
	}
	export function focusAt(caret: number) {
		editor?.focus();
		editor?.setSelectionRange(caret, caret);
	}
	function rememberEdit(field: HTMLTextAreaElement) {
		pendingEdit = {
			start: field.selectionStart,
			end: field.selectionEnd,
			source: field.value
		};
	}
	function input(event: Event & { currentTarget: HTMLTextAreaElement }) {
		const next = event.currentTarget.value;
		const previous = pendingEdit;
		pendingEdit = undefined;
		dismissed = '';
		let range: TextEditRange | undefined;
		if (previous?.source === value) {
			let { start, end } = previous;
			const deleted = value.length - next.length;
			if (start === end && deleted > 0 && event instanceof InputEvent) {
				if (event.inputType.endsWith('Backward')) start -= deleted;
				if (event.inputType.endsWith('Forward')) end += deleted;
			}
			range = { start, end };
		}
		onchange(next, range);
		update();
	}
	function keydown(event: KeyboardEvent) {
		if (composing || event.isComposing) return;
		if (open && failed && token?.kind === 'project' && event.key === 'Enter') {
			event.preventDefault();
			if (projectCursor) loadMoreProjects();
			else {
				close();
				update();
			}
			return;
		}
		if (open && choiceCount && ['ArrowDown', 'ArrowUp'].includes(event.key)) {
			event.preventDefault();
			active =
				(active + (event.key === 'ArrowDown' ? 1 : -1) + choiceCount) %
				choiceCount;
			void scrollActive();
			return;
		}
		if (open && choiceCount && event.key === 'Enter') {
			event.preventDefault();
			if (active === choices.length) loadMoreProjects();
			else void choose(active);
			return;
		}
		if (rows === 1 && event.key === 'Enter') {
			event.preventDefault();
			onsubmit();
		}
		if (event.key === 'Escape' && token) {
			event.preventDefault();
			dismissed = `${token.kind}:${token.start}:${token.end}:${token.query}`;
			close();
		}
	}
</script>

<div class="facet-input">
	<label for={uid}>
		{label}{#if hint}<span
				class="facet-hint"
				class:required={hint.toLowerCase() === 'required'}
				id={uid + '-hint'}
				aria-hidden="true"
			>
				{hint}
			</span>{/if}
	</label>
	{@render betweenLabelAndField?.()}
	<textarea
		spellcheck="true"
		id={uid}
		name={className === 'post-text' ? 'text' : undefined}
		aria-required={hint.toLowerCase() === 'required'}
		bind:this={editor}
		use:textareaPresentation={{
			value,
			projectLinks,
			precedingHashtags,
			position: (next) => {
				if (next.left !== caret.left || next.top !== caret.top) caret = next;
			}
		}}
		use:recordTextLimit={maximum
			? { graphemes: maximum, bytes: maximumBytes ?? maximum * 10 }
			: undefined}
		class={className}
		{value}
		{rows}
		wrap={rows === 1 ? 'off' : 'soft'}
		{placeholder}
		{disabled}
		aria-describedby={[hint ? uid + '-hint' : undefined, describedby]
			.filter(Boolean)
			.join(' ') || undefined}
		aria-invalid={invalid}
		aria-autocomplete="list"
		aria-controls={open ? `${uid}-suggestions` : undefined}
		aria-activedescendant={open && choiceCount
			? `${uid}-option-${active}`
			: undefined}
		aria-haspopup="listbox"
		autocomplete="off"
		onbeforeinput={(event) => rememberEdit(event.currentTarget)}
		oninput={input}
		onpaste={(event) => {
			rememberEdit(event.currentTarget);
			onprojectpaste?.(
				event.clipboardData?.getData('text/plain') ?? '',
				event.currentTarget.selectionStart
			);
		}}
		onfocus={() => {
			focused = true;
			update();
		}}
		onblur={() => {
			focused = false;
			close();
		}}
		onselect={update}
		onclick={update}
		onkeyup={(e) => {
			if (!['ArrowUp', 'ArrowDown', 'Escape', 'Enter'].includes(e.key))
				update();
		}}
		onkeydown={keydown}
		oncompositionstart={() => {
			composing = true;
			close();
		}}
		oncompositionend={() => {
			composing = false;
			update();
		}}></textarea>
	{#if maximum}<FieldCounter {value} {maximum} />{/if}
	{#if open}<div
			class="facet-popup"
			style:left={caret.left + 'px'}
			style:top={caret.top + 'px'}
		>
			<div
				id={`${uid}-suggestions`}
				role="listbox"
				aria-label={token?.kind === 'mention'
					? 'Account suggestions'
					: token?.kind === 'project'
						? 'Project suggestions'
						: 'Hashtag suggestions'}
			>
				{#each choices as choice, index}<div
						role="option"
						tabindex="-1"
						id={`${uid}-option-${index}`}
						aria-selected={active === index}
						class:current={active === index}
						onpointerdown={(e) => {
							e.preventDefault();
							void choose(index);
						}}
					>
						<span class="suggestion-avatar">
							{#if choice.author}<Avatar
									author={choice.author}
								/>{:else if choice.project}<span
									class="hashtag-symbol"
									aria-hidden="true"
								>
									{#if choice.project.thumbnail?.thumb || choice.project.thumbnail?.url}<img
											src={choice.project.thumbnail.thumb ||
												choice.project.thumbnail.url}
											alt=""
											loading="lazy"
										/>{:else}<Icon name="projectPost" />{/if}
								</span>{:else}<span class="hashtag-symbol" aria-hidden="true">
									#
								</span>{/if}
						</span><span class="suggestion-copy">
							<strong>{choice.name}</strong>{#if choice.description}<small>
									{choice.description}
								</small>{/if}
						</span>
					</div>{/each}
				{#if projectCursor}<div
						role="option"
						tabindex="-1"
						id={`${uid}-option-${choices.length}`}
						aria-selected={active === choices.length}
						class:current={active === choices.length}
						onpointerdown={(event) => {
							event.preventDefault();
							loadMoreProjects();
						}}
					>
						Load more projects
					</div>{/if}
			</div>
			{#if loading || failed || (token?.kind === 'project' && !choiceCount)}<p
					class="facet-hint"
					role="status"
				>
					{loading
						? 'Finding suggestions…'
						: failed
							? token?.kind === 'project'
								? 'Projects could not load. Press Enter to retry.'
								: 'Suggestions could not load. You can keep typing.'
							: 'No matching projects.'}
				</p>{/if}
		</div>{/if}
</div>

<style>
	.suggestion-copy {
		display: grid;
		gap: 2px;
		min-width: 0;
	}
	.suggestion-copy strong {
		font-size: 14px;
		color: var(--ink);
	}
	.suggestion-avatar {
		flex: none;
	}
	.hashtag-symbol {
		display: grid;
		place-items: center;
		width: 41px;
		height: 41px;
		font-size: 24px;
		color: var(--primary);
	}
	.hashtag-symbol img {
		width: 100%;
		height: 100%;
		object-fit: cover;
		border-radius: 6px;
	}

	.facet-input {
		position: relative;
		display: grid;
		gap: var(--field-label-gap);
		min-width: 0;
	}
	.facet-input :global(.facet-text-paint) {
		z-index: 1;
	}
	.facet-input textarea::placeholder {
		color: var(--ink-3);
		-webkit-text-fill-color: var(--ink-3);
	}
	.facet-input label {
		pointer-events: none;
		display: flex;
		flex-direction: row;
		flex-wrap: wrap;
		align-items: baseline;
		gap: 8px;
		line-height: 1.3;
	}
	.facet-input label .facet-hint {
		font-size: 12px;
		font-weight: 400;
	}

	.facet-input label .facet-hint.required {
		font-weight: 600;
		letter-spacing: 1.68px;
	}
	.facet-input textarea {
		width: 100%;
		font: inherit;
		font-size: 16px;
		resize: vertical;
		color: transparent;
		caret-color: var(--ink);
		-webkit-text-fill-color: transparent;
	}
	.facet-input textarea[rows='1'] {
		min-height: var(--field-min-height);
		resize: none;
		overflow: hidden;
	}
	.facet-popup {
		position: absolute;
		width: min(320px, 100%);
		z-index: 30;
		border: 1px solid var(--ink);
		background: var(--surface);
		border-radius: 10px;
		box-shadow: 2px 3px 0 var(--shadow);
		padding: 5px;
		max-height: 280px;
		overflow: auto;
	}
	.facet-popup [role='option'] {
		padding: 9px 12px;
		display: flex;
		align-items: center;
		border-radius: 6px;
		cursor: pointer;
		gap: 12px;
	}
	.facet-popup [role='option'].current,
	.facet-popup [role='option']:hover {
		background: var(--primary-soft);
	}
	.facet-popup small,
	.facet-hint {
		font-size: 0.85rem;
		color: var(--ink-3);
	}
	.facet-popup p {
		padding: 7px 12px;
	}
</style>
