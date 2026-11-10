# Requirements: Project Linking and Updates

## 1. Initial Request

Enable members to link existing makes from regular posts and publish successive project posts about the same make without repeatedly entering its details. Provide project URL previews, project selection from within the composer, and an update action on existing project posts. Group updates for project discovery and counting while retaining individual social posts and navigable history.

Feedback source: [Could we link existing projects to regular posts?](https://userinput.app/d/did:plc:7guflfpkmnk7efz5wz67ofou/3mz6vjpmbgd27). The original discussion and all seven comments were retrieved during discovery on 2026-11-10 through public AT Protocol records and UserInput's public thread endpoint.

This document records requirements only. It authorizes no implementation, schema publication, migration, commit, or deployment.

## 2. Current Codebase Findings

- Relevant files: `app/lib/projects/widgets/project_composer_sheet.dart`, `app/lib/projects/composer/`, `app/lib/feed/widgets/post_composer_sheet.dart`, `app/lib/feed/composer/`, `app/lib/search/providers/project_search_provider.dart`, `app/lib/shared/link/external_link.dart`, `app/lib/shared/sharing/record_links.dart`, `web-client/src/lib/features/social/MemberPost.svelte`, `web-client/src/lib/api/types.ts`, `lexicon/social/craftsky/feed/post.json`, and `lexicon/social/craftsky/project/defs.json`.
- Existing patterns: a single public post record optionally carries project metadata; project status describes the make at the time of posting. Quote hydration resolves current visible content by record URI. Public records and blobs belong on the owner's PDS, with searchable projections in AppView.
- Current behavior: there is no project-group identity or previous-project-update relationship in the inspected post/project schemas. Copying metadata alone therefore cannot identify two posts as the same make. Published edits retain post identity and original publication time; there is no immutable edit-history archive.
- Embed constraint: quote, external-card, and video variants share one embed union. Project relationships must not consume that slot in a way that excludes supported media or other existing attachments.
- Internal navigation: the current Flutter shared link helper already routes canonical `app.craftsky.social` links internally. The historical feedback about links opening externally is not proof of a remaining defect in this checkout; verify all new entry points and relevant renderers.
- Architectural references: `docs/architecture.md`; ADR 001 (project post extensibility), ADR 009 (external cards), ADR 020 (project evolution and discovery), ADR 022 (published post editing), and ADR 023 (quote previews). The product vision describes structured project sharing, portable data, and chronological social feeds.
- Verification commands for later stages: focused Flutter tests through the checked-in test recipes, host Go tests via `just test` against compose PostgreSQL, web-client package check/test scripts, and `just lexgen` / `just lexgen-check` when schemas change. No product tests were run for this requirements-only stage.

## 3. Clarifying Questions And Decisions

### D1: How should users select a project from a regular post?

Confirmed: provide a visible **Link project** action opening a searchable picker. The user subsequently removed the text shortcut from scope; typing a prefix such as `!` shall not invoke project selection. Pasted project URLs remain supported.

### D2: Can a regular post link multiple projects?

Confirmed: yes, in the initial release. This supports outfits containing several handmade items.

### D3: What should discovery, history, and counting show?

Confirmed: project grids and project search show one card per make, represented by its latest project update. Opening a project provides all associated posts, including project updates and linked regular posts. Social timelines retain individual posts chronologically. Project counts count distinct makes. Older updates provide access to the latest update and history.

### D4: Which project details determine search matches?

Confirmed: current details, with history accessible from each result. Historical metadata must not independently make a project match a current-details project filter.

### D5: Which grouping approach should requirements use?

Discovery recommends a stable identity per make, with previous-update relationships between its project posts. This document carries that direction forward as ASM-001. The user expressly confirmed the presentation/search decisions above; the exact public record representation has not been selected.

### D6: Should update composition reuse previously uploaded media?

Confirmed: no. Prefill structured project details only; provide no selection or reuse of media from earlier posts. Authors may attach media through the normal upload flow. Project-card thumbnails may still display linked project media; they are not attachments on the new post.

## 4. Candidate Approaches

### Option A: Stable make identity with linked project updates — recommended

Each project post remains a self-contained snapshot, belongs to one make, and can identify a preceding update. Regular posts reference one or more makes.

- Pros: fits existing project-post records; enables distinct counts, current-details discovery, history, and links that survive an interrupted chain.
- Cons: requires public relationship metadata and consistent AppView grouping/latest selection.
- Risks: concurrent publication, invalid relationships, and source deletion require explicit handling.

### Option B: Copy details and rely solely on previous-post links

- Pros: smaller conceptual addition and straightforward prefilling.
- Cons: grouping depends on traversing a potentially incomplete chain; branching and deletion complicate stable links and counting.
- Risks: duplicate project results or fragmented groups. Does not adequately satisfy the agreed resilience requirements on its own.

### Option C: Separate project record with associated posts

- Pros: permanent project home and an independent current-details record.
- Cons: introduces a separate public entity and lifecycle alongside the existing project snapshot model.
- Risks: additional authoring, consistency, and migration decisions. Not selected for this scope unless architectural review establishes a compelling need.

## 5. Recommended Direction

Use one stable identity per make and retain full project details on each project update. The latest published project update supplies current project details. Regular posts may link multiple makes without becoming project updates. AppView derives grouping, history, counts, and current search results from public owner-authored relationships.

Preserve WIP and finished statuses. Keep **Edit post**, **Post an update**, and copying details into a **new make** distinct. Support this behavior in Flutter on iOS/Android and the Svelte web client.

## 6. Problem / Opportunity

Members repeatedly share the same make: WIP progress, completion, alternative photos, styling, and later wear. Today they must repeat structured information or send readers elsewhere for details. Treating every detailed post as a separate make inflates project counts. Grouping these posts reduces authoring friction and makes a project's ongoing story discoverable.

## 7. Goals

- G-001: Link makes while composing, without leaving and reopening the post.
- G-002: Reuse existing project details for new posts about the same make.
- G-003: Present one discoverable project per make while preserving its social history.
- G-004: Keep relationships portable and enforce existing visibility and ownership boundaries.

## 8. Non-Goals

- NG-001: Remove WIPs, change the status vocabulary, or introduce a separate finished-project statistic.
- NG-002: Automatically merge existing posts by title, hashtag, pattern, or visual similarity; bulk retrospective linking or regrouping tools.
- NG-003: Introduce immutable edit revisions, aggregate likes/comments across posts, or rewrite earlier snapshots when an update is published.
- NG-004: Collaborative ownership, project forks, cross-owner project updates, or automatic propagation of another maker's details.
- NG-005: Search historical project metadata as current metadata; collapse social timelines to latest-only entries.
- NG-006: Replace the existing media, OAuth, moderation, or deployment architecture.
- NG-007: Add desktop Flutter targets or expand existing quote/draft/scheduling capabilities unrelated to project relationships.
- NG-008: Text-prefix shortcuts for linking projects in post composers; use the visible Link project action or paste a project URL.
- NG-009: Selecting, copying, or attaching previously uploaded project media to a new update by reference. This does not remove linked-project preview images or change existing published-post editing behavior.

## 9. Users / Actors

| Actor | Description | Needs |
|---|---|---|
| Project owner | Member sharing one physical make over time | Reuse details, publish updates, keep accurate counts |
| Post author | Member composing a regular post | Link several makes without interrupting composition |
| Reader | Member or an eligible anonymous viewer | See project previews, current details, and associated posts |
| AppView | Public-record writer and projection/read service | Authorize relationships and derive consistent visible results |
| External client | Another writer/reader of public PDS records | Portable relationships with documented validation semantics |

## 10. Current Behavior

Project metadata is attached to individual posts. The inspected schemas do not distinguish another post about the same make from a different make with similar details. Existing quotes and links can point to a post, but do not provide the agreed make grouping and composer-selection experience. Historical feedback reports repeated entry, inflated counts, and an inconvenient copy-link workflow.

## 11. Desired Behavior

A member can compose an outfit post, select several existing projects, attach their own photos or video, and publish project cards alongside the post. Each card opens the linked make's current project presentation, from which the reader can find all associated posts.

An owner can choose **Post an update** on a project or explicitly select an existing project in the project composer. The composer identifies the make and prefills its latest structured details for review, with fresh text and no media copied from earlier posts. Authors add attachments through the normal upload flow. Publication creates a new social post within that make. Discovery now represents the make using the new update, while earlier posts retain their own text, details, media, timestamps, and interactions.

## 12. Requirements

Sources: **Prompt** = initial user proposal; **Feedback** = discussion/comments; **D1–D6** = decisions above; **Codebase** = section 2 and repository guidance; **Assumption** = section 20.

| ID | Type | Priority | Requirement | Rationale | Source | Acceptance Criteria |
|---|---|---|---|---|---|---|
| BR-001 | Business | Must | Members shall link existing makes without leaving the active regular-post composer. | Remove copy-link interruption. | Feedback, D1 | AC-001, AC-002 |
| BR-002 | Business | Must | Owners shall publish several detailed project posts about one make without entering all structured details again. | Support recurring sharing. | Prompt, Feedback | AC-004, AC-005 |
| BR-003 | Business | Must | Readers shall discover one project per make and access its associated posts. | Combine accurate discovery with history. | D3 | AC-008, AC-009, AC-010 |
| FR-001 | Functional | Must | Regular-post composers shall provide a visible Link project action and an in-composer name-search picker for the author's existing projects, with thumbnail when available, display name, and status when present. Selection shall retain existing composer content. | Discoverable selection with disambiguation. | D1, Discovery | AC-001 |
| FR-002 | Functional | Must | The picker shall support linking at least two distinct projects in one regular post in the initial release; authors shall be able to remove each selected link independently. Re-selecting the same make shall not create another link. | Outfit combinations and correction. | D2 | AC-002 |
| FR-003 | Functional | Must | Pasting a supported CraftSky project-post URL shall offer or create a rich project preview associated with that make; selection and pasted URLs shall resolve consistently and deduplicate by make identity. | Equivalent URL and picker workflows. | Prompt, D1 | AC-003 |
| FR-004 | Functional | Must | Project cards shall expose the make's current display name, status and preview image when available, plus an accessible way to open it. Following the card or a supported CraftSky post link shall navigate within the active client. | Useful previews and coherent navigation. | Prompt, Feedback | AC-003, AC-012 |
| FR-006 | Functional | Must | An owner's project context menu shall offer Post an update; the project composer shall also support explicit selection of an existing make through project-name search. Both paths shall identify the selected make and prefill its latest available structured project details, editable before publication. | Equivalent update entry points. | Prompt, Feedback | AC-004 |
| FR-007 | Functional | Must | Update composition shall start with fresh post text and no attachments from earlier posts. Authors shall add media through the normal upload flow; no control shall select or attach previously uploaded project media by reference. Selecting an existing project shall preserve media already added to the active composer. | Keep update composition simple while retaining normal attachments. | D6 | AC-005 |
| FR-008 | Functional | Must | The authoring flow shall distinguish posting about the same make from using copied details for a new make. A matching name alone shall never join two makes. | Avoid accidental grouping. | Discovery, ASM-001 | AC-006 |
| FR-009 | Functional | Must | Each project update shall retain the make identity and a previous-update relationship where applicable; an initial project post shall form its own make. Missing historical posts shall not prevent remaining valid posts from being grouped. | Stable grouping and history. | D5, Assumption | AC-007, AC-014 |
| FR-010 | Functional | Must | Project grids and project search shall return at most one card per eligible make, represented by its latest project update. Project metadata filters and project-field relevance shall use that update's current details, not earlier snapshots or linked regular-post metadata. | Agreed discovery contract. | D3, D4 | AC-008 |
| FR-011 | Functional | Must | A project presentation shall provide All posts about this project, containing eligible project updates and linked regular posts, with each post appearing once. | Make the complete story reachable. | D3 | AC-009 |
| FR-012 | Functional | Must | Earlier project updates shall provide access to the latest available update, preceding update when available, and project history. Existing direct post URLs shall continue to open the referenced post. | Navigate forward without losing historical context. | D3 | AC-010 |
| FR-013 | Functional | Must | Social timelines shall retain individual eligible posts in their existing chronological order. Publishing an update shall not change earlier publication timestamps or combine their comments, likes, or reposts. | Preserve social behavior. | D3, Codebase | AC-011 |
| FR-014 | Functional | Must | Existing supported save/reopen, retry, and scheduled-publication paths for affected post types shall preserve selected make links, update identity, previous-update context, and reviewed prefills. Drafts shall not affect published counts, history, or latest selection. | Avoid relationship loss and phantom updates. | Codebase, Assumption | AC-013 |
| NFR-001 | Non-functional | Must | All Must user-facing behavior shall be available in Flutter iOS/Android and Svelte web, with keyboard/screen-reader operable selection, removal, previews, and history navigation. | Supported-client parity and accessibility. | Codebase | AC-019 |
| NFR-002 | Non-functional | Must | Public make/update relationships shall be persisted in owner PDS records and remain sufficient to reconstruct grouping in AppView without private-only authoritative relationship state. Existing optional and unknown public fields shall survive affected record round trips. | Data ownership and federation. | Codebase | AC-015 |
| NFR-003 | Non-functional | Must | Publication retries and duplicate/out-of-order ingestion shall converge to one consistent grouping, latest update, and count; paginated results shall not duplicate makes because multiple matching updates exist. | Reliable derived views. | Codebase, Discovery | AC-016 |
| NFR-004 | Non-functional | Must | Existing posts without relationship metadata shall remain readable, editable under existing rules, and independently discoverable as standalone makes when they contain project metadata. Non-project posts shall remain non-project posts when linked. | Preserve existing content. | Codebase | AC-017 |
| RULE-001 | Business rule | Must | A project update may belong to exactly one make owned by its author. Regular-post links do not confer ownership and shall not advance a make's latest update. Invalid external relationships shall not merge unrelated owners or create cyclic history. | Integrity and ownership. | Discovery, Codebase | AC-007, AC-020 |
| RULE-002 | Business rule | Must | Project counts shall count distinct eligible makes rather than project posts; another update or regular-post link shall not increase that count. This feature shall not introduce a new rule excluding WIP-only makes. | Accurate counts without redefining WIP policy. | D3, ASM-004 | AC-021 |
| RULE-003 | Business rule | Must | Publishing a project update shall create a new post. Editing a published post shall retain its post and make identity and original publication time, shall not silently regroup it, and shall not make an older update the latest merely because it was edited. Earlier snapshots shall not be rewritten by later updates. | Distinguish correction from new sharing. | Discovery, ADR 022 | AC-022 |
| RULE-004 | Business rule | Must | Every picker result, preview, project result, count, and history item shall respect applicable moderation, block, mute, owner-lifecycle, anonymous-access, and media-visibility policy. Linking shall not grant access to unavailable content or substitute historical content to bypass a current restriction. | Preserve established access controls. | Codebase | AC-023 |
| RULE-005 | Business rule | Must | Project links shall coexist with supported text, images, video, and existing embed behavior; linking a project shall not silently discard another attachment. Unsupported combinations shall use existing explicit validation rather than data loss. | Outfit media and attachment integrity. | Discovery, Codebase | AC-024 |

## 13. Acceptance Criteria

| ID | Requirement IDs | Acceptance Criterion |
|---|---|---|
| AC-001 | BR-001, FR-001 | Given a regular-post composer with text and media, when the author opens Link project and searches a name, then matching owned projects are identifiable and selection preserves the text/media without leaving composition. No-result and failed-search states retain composition and allow recovery. |
| AC-002 | BR-001, FR-002 | Given two different makes, when the author selects both, re-selects one, and removes the other, then exactly one link remains; publishing with both selected produces two independently navigable project cards. |
| AC-003 | FR-003, FR-004 | Given a supported URL to a current or earlier project post, when pasted into composition, then its make can be linked with a rich preview; selecting that make again via the picker creates no duplicate. An unrelated or malformed URL does not become a project relationship. |
| AC-004 | BR-002, FR-006 | Given an owned make with several updates, when Post an update or composer project selection is used, then both select that make and prefill its latest structured common/craft-specific details; changing a prefilled value before publication is reflected in the new post. |
| AC-005 | BR-002, FR-007 | Given a new update composer, then previous post text and media are not copied and no prior-media selection control is offered; when the author adds media, it follows the normal upload flow. Selecting a project after adding media preserves those active attachments. Linked-project card thumbnails remain previews rather than new-post attachments. |
| AC-006 | FR-008 | Given identical names or copied details, when the author chooses a new make, then publication creates a distinct make; choosing an existing make explicitly instead creates an associated update. |
| AC-007 | FR-009, RULE-001 | Given an initial project and two successive valid updates, when indexed, then all share one make, the updates have the appropriate previous relationship, and the initial post has no required predecessor. A regular post linking that make does not become its latest update. |
| AC-008 | BR-003, FR-010 | Given an older WIP update with metadata X and a later finished update with metadata Y, when browsing/searching projects, then the make appears once using the later update; project-field filters match Y and do not match solely because X occurred in history. Editing the current update's details refreshes this projection. |
| AC-009 | BR-003, FR-011 | Given project updates and regular posts linking one or several makes, when All posts about this project is opened, then each eligible associated post appears once and can be opened. A multi-project regular post is reachable from each linked make. |
| AC-010 | BR-003, FR-012 | Given an older update's direct URL, when opened, then that post remains the destination and the reader can navigate to the latest update, available predecessor, or complete history. |
| AC-011 | FR-013 | Given existing project posts with comments/likes and a new update, when viewing social timelines, then eligible posts remain individual chronological entries and earlier timestamps/interactions are unchanged. |
| AC-012 | FR-004 | Given visible linked project content, when a card or supported canonical post URL is activated in either client, then it opens an internal destination; missing optional title/status/image has a useful fallback without a broken control. |
| AC-013 | FR-014 | Given an affected post type's supported draft or scheduled flow, when relationships are saved and reopened or published later, then they and the reviewed details survive. A failed/retried publication does not lose them or create an extra logical update, and an unpublished draft does not affect public projections. |
| AC-014 | FR-009 | Given valid updates whose initial or intermediate post is unavailable/deleted, when the remaining records are indexed or read, then their shared identity still groups them and history navigation handles the gap without a loop or broken whole-project view. Content restrictions still apply. |
| AC-015 | NFR-002 | Given public project relationships written through AppView or ingested from another client, when rebuilding projections from valid available records, then grouping and links are recovered; affected edit/publish round trips retain permitted unknown fields. |
| AC-016 | NFR-003 | Given retries, duplicate events, reversed delivery order, concurrent update candidates, and multiple search pages, when processing settles, then latest selection is deterministic, counts agree, and no make is duplicated due to its updates. Concurrent composition must not silently overwrite an existing post or the author's reviewed details. |
| AC-017 | NFR-004 | Given legacy project posts without grouping metadata and ordinary posts, when reading/editing/discovering them, then legacy project posts remain standalone makes and regular posts remain regular even after linking makes. No title-based automatic merge occurs. |
| AC-019 | NFR-001 | Given each Must journey, when exercised on iOS, Android, and web, then its outcome agrees across clients; keyboard and assistive-technology users can search/select/remove links and navigate cards/history with meaningful labels and focus. |
| AC-020 | RULE-001 | Given attempted cross-owner updates, duplicate/self/cyclic references, or references to non-project records, when submitted or ingested, then they cannot corrupt valid make grouping or ownership. An unrelated member's regular link cannot change the project's current details. |
| AC-021 | RULE-002 | Given one eligible make and several updates/regular links, when project counts are read, then it contributes one; a separate make adds one, and WIP status alone does not newly exclude a make. |
| AC-022 | RULE-003 | Given an older update, when edited, then its identity, make, original publication time, and position as an older update remain; a new update instead creates a new post and leaves the earlier snapshot untouched. |
| AC-023 | RULE-004 | Given a restricted or unavailable target/history item and viewers with different access, when searching, rendering cards, counting, or reading history, then established policy applies without leaking protected text/media or exposing a hidden latest update through an older snapshot. |
| AC-024 | RULE-005 | Given links to several projects and otherwise valid image/video/embed content, when composed, reopened where supported, and published, then links and supported attachments survive together; any pre-existing invalid combination receives explicit validation without silent attachment loss. |

## 14. Edge Cases

| ID | Case | Expected Behavior | Requirement IDs |
|---|---|---|---|
| EC-001 | Identical, absent, or renamed project titles | Stable identity determines grouping; picker has useful disambiguation/fallbacks. | FR-001, FR-008 |
| EC-002 | Old and current URLs for the same make | One association; historical direct links still open their original posts. | FR-003, FR-012 |
| EC-003 | Two update drafts or scheduled updates based on the same predecessor | Preserve reviewed content, avoid overwrites, and converge to one deterministic latest update; exact conflict interaction is a planning decision. | FR-014, NFR-003 |
| EC-004 | Initial/intermediate/latest record deleted | Preserve valid remaining group identity; show unavailable history gaps. Latest deletion fallback follows ASM-005 and must not bypass moderation. | FR-009, RULE-004 |
| EC-005 | Latest update blocked, hidden, or filtered | Apply existing policy; do not silently promote older snapshots to circumvent restrictions. | RULE-004 |
| EC-006 | Same regular post links several makes | One history entry per linked make and no extra project counts. | FR-002, FR-011, RULE-002 |
| EC-007 | Picker cancelled, slow, empty, or failing | Preserve composer and selected links; offer meaningful recovery. | FR-001 |
| EC-008 | Existing project selected after the author adds media | Preserve the active attachments without copying or selecting media from the previous project post. | FR-006, FR-007 |
| EC-009 | Published relationship edited by an external client | Recompute valid projections idempotently; enforce ownership, prevent loops, and avoid corrupting unrelated makes. First-party regrouping is out of scope. | NFR-002, NFR-003, RULE-001 |

## 15. Data / Persistence Impact

- New public concepts: stable make identity, regular-post associations to multiple makes, and previous-project-update references. Exact field names, reference forms, limits, and record location belong to the ADR/coding design, not this document.
- Changed projections: latest-update lookup, current-details project discovery, associated-post retrieval, distinct project counts, and relevant draft/scheduled payloads.
- Snapshot semantics: current project metadata is derived from the latest project update; earlier post metadata is not rewritten. Post edits continue following ADR 022.
- Migration required: expected AppView projection/storage changes; exact migration/backfill strategy is deferred. Existing project posts have standalone identity semantics without requiring public PDS rewrites.
- Compatibility: preserve existing records and unknown fields; public additions require the atproto-lexicon skill, an ADR, generated types/schema catalog updates, and normal schema/release review. No migration or publication is authorized here.

## 16. UI / API / CLI Impact

- UI: both clients gain visible project selection, multi-project cards/removal, update entry points, explicit same/new-make selection, and history/latest navigation.
- API: expected support for project lookup, make relationships on authoring, hydrated previews, current project results, and paginated associated posts. Preserve `/v1/`, camelCase JSON, session authorization, error envelope, and opaque cursors. Read the API architecture spec before defining routes.
- CLI: none required for the user journey.
- Background jobs: existing indexing, scheduled publication, and retry paths must carry relationships consistently; no separate recurring job is prescribed.

## 17. Security / Privacy / Permissions

- Authentication: retain existing member/anonymous read boundaries and authenticated authoring requirements.
- Authorization: only the owner can publish a project update for a make. A reference never conveys ownership or access rights.
- Sensitive data: private drafts and scheduled media remain private until publication. Public relationship records are public PDS data; do not include credentials or private payloads.
- Abuse cases: validate public references and ownership; bound queries and relationship traversal; reject/isolate malicious cycles and cross-owner claims without damaging valid groups. Exact public limits require design review.
- OAuth and media: no broader credential handoff or permission expansion is assumed. New update attachments use the existing upload and publication rules; this feature introduces no prior-media reuse capability.

## 18. Observability

- Events: no new product-analytics event is required.
- Logs: use existing classified error/reporting paths for lookup, relationship validation, projection, and publication failures. Any new diagnostics must follow `docs/development/logging-error-reporting.md`, including protected-value canary verification.
- Metrics: use existing request/indexing/job health where applicable; no new dashboard is required.
- Alerts: none identified beyond existing operational coverage.

## 19. Risks

| ID | Risk | Impact | Mitigation |
|---|---|---|---|
| RISK-001 | Public identity/reference choice becomes difficult to evolve | Broken portable grouping or costly schema changes | Review ADR and Lexicon design before implementation. |
| RISK-002 | Latest-only results hide an earlier photo a reader expects | Reduced discoverability of associated posts | Clearly expose all associated posts; use current metadata consistently. |
| RISK-003 | Concurrent/stale updates and unordered events disagree on latest | Unstable search, counts, or history | Deterministic projection and explicit publication-conflict handling. |
| RISK-004 | Existing embed slot conflicts with multi-project links/media | Attachment loss or missing feature combinations | Represent project association independently enough to preserve supported combinations. |
| RISK-005 | Deletion or moderation resurrects restricted historical content | Visibility-policy breach | Test unavailable/latest cases and prohibit fallback that bypasses restrictions. |
| RISK-006 | Draft, schedule, or client paths omit relationship metadata | Misgrouped or duplicate makes after publication | End-to-end payload/round-trip coverage across supported paths and clients. |

## 20. Assumptions

| ID | Assumption | Impact If Wrong |
|---|---|---|
| ASM-001 | Stable make identity plus snapshot posts is accepted as the requirements basis; no separate mutable project record is required. | Revisit data design and update semantics before coding. |
| ASM-003 | Picker searches the author's own makes. Pasted URLs may reference another visible maker's project as an ordinary link, without authorizing updates or copying private information. | Adjust selection scope and cross-owner link acceptance before test design. |
| ASM-004 | Existing WIP inclusion policy remains; only duplicate counting changes. | A finished-only count would need a separately agreed requirement. |
| ASM-005 | Deleting the latest post allows the latest surviving valid project update to represent the make; deleting the last project update leaves no discoverable/countable project, although surviving regular posts retain unavailable references. Hiding/restricting a post is not equivalent to deletion. | Deletion-related tests and projections need a different lifecycle policy. |
| ASM-006 | First-party edits may add/remove regular-post links, but do not reassign a published project update to another make or merge existing makes. | Requires an additional regrouping/correction journey. |

## 21. Open Questions

No blocking product question prevents this draft from being reviewed. Resolve assumptions before treating affected acceptance tests as approved.

- Non-blocking: confirm ASM-001 and ASM-003–ASM-006 during requirements review.
- Non-blocking: select the finite maximum number of linked projects; the maximum must allow multiple projects and be consistent across clients, API, and public schema.
- Non-blocking for requirements, required before coding: define deterministic latest ordering, stale-draft/conflicting-predecessor handling, and tie-breaking for externally authored records. Do not silently replace reviewed content.
- Non-blocking: choose history ordering and navigation presentation. Discovery and social timeline ordering remain as specified regardless.
- Non-blocking for requirements, required before coding: decide the stable public reference representation and whether any new collection/OAuth permission is actually necessary; prefer existing boundaries where sufficient.

## 22. Review Status

Status: Draft

Risk level: Medium — user-visible behavior and public data relationships across clients, authoring, and projections. Existing security policies are preserved; review any unexpected permission or destructive migration expansion separately.

Review recommended: Yes; the user may explicitly skip requirements review.

Reviewer: Pending user review.

Date: 2026-11-10.

Notes: User-confirmed decisions are D1–D4 and D6. Technical recommendation D5 and additional lifecycle assumptions remain explicitly identified. The user removed text shortcuts from scope. FR-005, AC-018, and ASM-002 are retired; remaining IDs are preserved. No implementation or stage commit has been requested.

## 23. Handoff To Test Design

- Requirements file: `docs/changes/2026-11-10-project-linking-and-updates/01-requirements.md`.
- Next test specification: `02-acceptance-tests.md` in this folder, using `write-acceptance-tests` after review or an explicit review skip.
- Must-cover requirement IDs: BR-001–BR-003, FR-001–FR-004, FR-006–FR-014, NFR-001–NFR-004, RULE-001–RULE-005.
- Suggested test levels: public-record/schema round trips; Go integration tests for ownership, ingestion, current search, count and pagination; Flutter/widget and web component tests for composer state and cards; supported-client journeys covering multi-project publication, updates, drafts, history, and visibility.
- Blocking open questions: none for drafting. Ratify applicable assumptions before final test expectations; resolve the identified design decisions before implementation.
- Coverage checks: every Must requirement has an acceptance reference; every acceptance criterion maps to declared requirements. Automated test creation, migrations, schema changes, and production actions remain later work.
