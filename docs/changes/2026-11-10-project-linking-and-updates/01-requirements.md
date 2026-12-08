# Requirements: Project Linking and Updates

## 1. Initial Request

Enable members to link existing makes from regular posts and publish successive project posts about the same make without repeatedly entering its details. Provide clickable project names in regular posts, an optional project-name label for pasted update URLs, and a Project update action in New post and on owned project cards. Group updates for project discovery and counting while retaining individual social posts and navigable history.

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

Type `!` at the start of a regular post or immediately after a space to open owned-project suggestions. A project icon beside Schedule inserts the trigger at the cursor and opens the same suggestions. Suggestions start newest first by publication time of each make’s latest project update. Selection replaces the search token with the make’s clickable display name and binds it to the selected update’s canonical post URL.

### D2: Can a regular post link multiple projects?

Confirmed: yes, in the initial release. This supports outfits containing several handmade items.

### D3: What should discovery, history, and counting show?

Confirmed: project grids and project search show one card per make, represented by its latest project update. Opening a project provides all associated posts, including project updates and linked regular posts. Social timelines retain individual posts chronologically. Project counts count distinct makes. Older updates provide access to the latest update and history.

### D4: Which project details determine search matches?

Confirmed: current details, with history accessible from each result. Historical metadata must not independently make a project match a current-details project filter.

### D5: Which grouping approach should requirements use?

Confirmed: use a stable identity per make and retain structured project snapshots on individual posts. Previous-update references record the update the author continued from; concurrent posts may share a predecessor. Grouping must not require a perfectly linear list or an available original post. No separate mutable project record is required.

### D6: Should update composition reuse previously uploaded media?

Confirmed: no. Prefill structured project details only; provide no selection or reuse of media from earlier posts. Authors may attach media through the normal upload flow. Project-card thumbnails may still display linked project media; they are not attachments on the new post.

### D7: What is the maximum number of linked projects?

Confirmed: a regular post may link at most **10 distinct makes**. Count named and ordinary canonical links together when their targets resolve to eligible project posts. Different update URLs for one make count once and keep their individual destinations. Ordinary non-project links and unresolved targets consume no slot. AppView applies the same rule to create, edit, and schedule validation, including validation at scheduled publication.

### D8: Whose projects can be linked?

Confirmed: the picker searches the author’s own makes. A pasted URL can link to another maker’s visible project post. The link grants no permission to update that make.

### D9: What contributes to the project count?

Confirmed: count each distinct eligible make once, regardless of WIP/finished status, number of updates, or number of linked regular posts. A change in status does not create another make.

### D10: What happens when project posts are deleted?

Confirmed: deleting the latest project update lets the latest surviving valid update represent the make in project views. Each regular-post link opens its specific update and becomes unavailable if that target is deleted. The regular post stays in the make’s history only if another qualifying link remains. Deleting the last update removes the make from project discovery and counts. Apply existing moderation and visibility policy separately from deletion.

### D11: Can published relationships be edited?

Confirmed: authors may add/remove regular-post project links when editing. A published project update's make identity stays fixed. Moving updates between makes and merging makes are out of scope.

### D12: How is the latest update selected?

Confirmed: use publication order, never edit time or indexing arrival time. A deterministic technical tie-breaker for simultaneous/external records must be specified in the coding plan.

### D13: What happens to stale drafts and concurrent updates?

Confirmed: when newer project information exists, show this in interactive draft composition and let the author keep their draft details or explicitly load the latest structured details. Never silently replace their work. Scheduled updates publish their saved snapshot without silently refreshing it. Two posts based on the same predecessor both remain valid posts of the same make; the later publication determines current details.

### D14: How should history be presented?

Confirmed: Opening a project post shows its history around the full post in a newest-first timeline. The three nearest newer posts appear above it and the three nearest older posts appear below it when available. Both groups include eligible project updates and regular posts with a qualifying link to an eligible update of the make. Compact entries show their type and publication date and open their own post. Project updates display a Finished or WIP badge when available and up to one line of caption. Linked posts display up to two lines of post text. Readers can load three more at either end when available. The post in details appears once and can still qualify a linked regular post for history. Readers use timeline entries to open other updates, including the latest available update and the recorded predecessor when visible.

### D15: What public reference approach should technical design start with?

Confirmed: use the original project post’s stable AT URI as the starting approach for the make’s internal identity. Later project updates carry that identity even if the original record is deleted. Reuse existing canonical post URLs for public navigation. Keep existing post collections and OAuth permissions as the starting point for technical design.

### D16: What happens when someone pastes a URL to a specific project update?

Confirmed: offer **Link to project** for a pasted canonical URL to a visible project post. Accepting replaces the displayed URL with the project name and keeps the same destination. Dismissing leaves the original URL as a normal link. Both forms qualify for associated history when the exact target is an eligible project post.

### D17: Where do owners start a project update?

In **New post**, **Project update** is the third option. It opens a searchable list of the author’s own makes, newest first by latest project-update publication. Selecting a make opens the update composer. **Project update** in the context menu of an owned project card opens the same composer for that make directly, including from an earlier update.

### D18: Do projects need a name?

Confirmed: **Project name** stays optional for initial posts and updates. Both clients use the label **Project name**.

Use the chosen post’s nonblank project name, then its nonblank pattern name, then the craft label and short publication date, for example **Knitting project · 4 Dec**. Both pickers use the same rule. A newly inserted link uses the label of its exact target post. Thumbnails and status help distinguish similar results when available.

## 4. Candidate Approaches

### Option A: Stable make identity with linked project updates — selected

Each project post remains a self-contained snapshot, belongs to one make, and can identify the update it continued from; concurrent updates may share a predecessor. Regular posts reference specific updates through inline links. AppView can identify the make from each available target.

- Pros: fits existing project-post records and URLs. Supports distinct counts, current-details discovery, and grouping that survives missing updates.
- Cons: requires public update metadata and consistent AppView projection of make identity, latest updates, and eligible linked posts.
- Risks: concurrent publication, invalid relationships, and source deletion require explicit handling.

### Option B: Copy details and rely solely on previous-post links

- Pros: smaller conceptual addition and straightforward prefilling.
- Cons: grouping depends on traversing a potentially incomplete chain. Branching and deletion complicate history and counting.
- Risks: duplicate project results or fragmented groups. Does not adequately satisfy the agreed resilience requirements on its own.

### Option C: Separate project record with associated posts

- Pros: permanent project home and an independent current-details record.
- Cons: introduces a separate public entity and lifecycle alongside the existing project snapshot model.
- Risks: additional authoring, consistency, and migration decisions. Not selected for this scope unless architectural review establishes a compelling need.

### Regular-post link representation

- **Proposed standard link facet.** Annotate the selected project name with the target update’s existing canonical HTTPS post URL. Use the same link recognition for named links and URLs left in the post text as ordinary link facets. Track the label and destination through surrounding text edits. Hydrate any project preview from the exact target under existing viewer policy.
- **CraftSky-specific facet or separate reference data.** A dedicated field would carry independent association metadata and add a public schema choice and synchronization work. A strong ref could identify a particular record revision through its CID. The agreed behavior needs the existing post URL, which keeps pointing to that post across its edits.
- **Quote repost.** The existing quote embed can point to one project update and shares its slot with video and external cards. It suits sharing a specific update. Inline links support the required combinations of projects and attachments.

## 5. Recommended Direction

Use one stable identity per make and retain each project update’s structured snapshot. The latest published update supplies current project details. Regular posts link to specific updates using existing canonical post URLs. AppView derives each eligible regular-post history association by resolving those targets to their make identities.

Preserve WIP and finished statuses. Keep **Edit post**, **Project update**, and starting a **Project post** distinct. Support this behavior in Flutter on iOS/Android and the Svelte web client.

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
- NG-008: A separate public URL for each make, auto-retargeting a link to a newer update, and inferring associations from unannotated URL strings in externally authored records.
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

A member can compose an outfit post, link several projects by name within the text, and attach photos or video. Each link opens its exact project update, where the timeline provides further navigation. Link to project gives a pasted update URL a readable project name and preserves its destination.

An owner can choose **Project update** as the third option under **New post** and select an owned make, or open **Project update** directly from their own project card’s context menu. The composer identifies the make and prefills its latest structured details for review, with fresh text and no media copied from earlier posts. Authors add attachments through the normal upload flow. Publication creates a new social post within that make. Discovery now represents the make using the new update, while earlier posts retain their own text, details, media, timestamps, and interactions.

## 12. Requirements

Sources: **Prompt** = initial user proposal; **Feedback** = discussion/comments; **D1–D18** = product decisions above; **Codebase** = section 2 and repository guidance.

| ID | Type | Priority | Requirement | Rationale | Source | Acceptance Criteria |
|---|---|---|---|---|---|---|
| BR-001 | Business | Must | Members shall link existing makes without leaving the active regular-post composer. | Remove copy-link interruption. | Feedback, D1 | AC-001, AC-002 |
| BR-002 | Business | Must | Owners shall publish several detailed project posts about one make without entering all structured details again. | Support recurring sharing. | Prompt, Feedback | AC-004, AC-005 |
| BR-003 | Business | Must | Readers shall discover one project per make and access its associated posts. | Combine accurate discovery with history. | D3 | AC-008, AC-009, AC-010 |
| FR-001 | Functional | Must | Regular-post composers shall provide name suggestions for the author’s existing makes. List each make once, newest first by publication time of its latest project update, with a display name and available thumbnail and status. Typing narrows the list by display label, including a pattern-name fallback. Selecting a result replaces the active search token with a clickable project name bound to the selected update’s canonical post URL. Surrounding text and attachments are preserved. | Discoverable inline selection. | D1, D8, D12 | AC-001 |
| FR-002 | Functional | Must | A regular post shall support up to 10 distinct makes resolved from eligible canonical post links, including named links and ordinary pasted links. Multiple eligible targets in the same make consume one slot and retain any independently authored destinations. Re-selecting a linked make in the picker shall avoid duplicate insertion. Authors can remove links individually. Both clients apply the limit, and AppView validates create, edit, and scheduled writes. | Limit distinct makes across both authoring paths. | D2, D7 | AC-002 |
| FR-003 | Functional | Must | For a pasted canonical URL to a visible CraftSky project post, offer Link to project. Accepting inserts the target’s display label and retains the exact post URL. Dismissing keeps the pasted URL as an ordinary link. Both forms qualify for history and the distinct-make limit. Links to other makers’ visible posts grant no update permission. | Preserve the selected post and offer readable text. | D1, D8, D16 | AC-003 |
| FR-004 | Functional | Must | Inline project links shall be accessible and open the referenced post in the active client. Publishing another update shall leave each existing link pointed at its selected post. If that post becomes unavailable, use the existing unavailable-post behavior. Any displayed preview uses available name, thumbnail, and status from that exact post under existing visibility rules. | Predictable in-client navigation. | Prompt, Feedback, D10, D15, D16 | AC-003, AC-012 |
| FR-005 | Functional | Must | In the regular-post composer, typing an exclamation mark at the start of the post or immediately after a space shall open project suggestions. A project icon beside Schedule shall insert a valid trigger at the cursor and open the same suggestions. Dismissing suggestions shall preserve ordinary punctuation and existing composer content. | Fast inline entry and a visible control. | D1 | AC-018 |
| FR-006 | Functional | Must | The third New post option shall be Project update and shall open a full-screen composer sheet. A search field directly below the app bar filters a scrollable list of the author’s own makes shown in the compact saved-post style, one per make and newest first by latest project-update publication time. Selecting a make opens the update composer. Project update on an owned project card shall open that composer directly. Both paths prefill the selected make’s latest structured details, editable before publication. | Equivalent update entry points. | Prompt, Feedback, D12, D17 | AC-004 |
| FR-007 | Functional | Must | Update composition shall start with fresh post text and no attachments from earlier posts. Authors shall add media through the normal upload flow; no control shall select or attach previously uploaded project media by reference. Selecting an existing project shall preserve media already added to the active composer. | Keep update composition simple while retaining normal attachments. | D6 | AC-005 |
| FR-008 | Functional | Must | Starting a Project post shall create a distinct make, even if the details match an existing make. Project update shall continue the explicitly selected make. | Avoid accidental grouping. | D5 | AC-006 |
| FR-009 | Functional | Must | Each project update shall retain the make identity and identify the update it continued from where applicable; concurrent updates may share a predecessor without invalidating the make or its posts; an initial project post shall form its own make. Missing historical posts shall not prevent remaining valid posts from being grouped. | Stable grouping and history. | D5, D10, D13 | AC-007, AC-014 |
| FR-010 | Functional | Must | Project grids and project search shall return at most one card per eligible make, represented by its latest project update. Project metadata filters and project-field relevance shall use that update's current details, not earlier snapshots or linked regular-post metadata. | Agreed discovery contract. | D3, D4 | AC-008 |
| FR-011 | Functional | Must | Project details shall show the full viewed update once in a newest-first timeline. Show the three nearest eligible posts above and the three nearest below in compact rows with their type and publication date. Include other eligible updates and eligible regular posts with named or ordinary canonical links to an eligible update of the make. Load up to three more independently at each end. | Make project history available from each update. | D3, D10, D14, D16 | AC-009 |
| FR-012 | Functional | Must | Readers shall open other eligible updates from the project timeline and may page in either direction to find them. Existing direct post URLs shall continue to open the referenced post. | Navigate forward without losing historical context. | D3, D14 | AC-010 |
| FR-013 | Functional | Must | Social timelines shall retain individual eligible posts in their existing chronological order. Publishing an update shall not change earlier publication timestamps or combine their comments, likes, or reposts. | Preserve social behavior. | D3, Codebase | AC-011 |
| FR-014 | Functional | Must | Existing supported save/reopen, retry, and scheduled-publication paths for affected post types shall preserve inline project labels and destinations, update identity, previous-update context, and reviewed prefills. Drafts shall not affect published counts, history, or latest selection. | Avoid relationship loss and phantom updates. | Codebase, D13 | AC-013 |
| FR-015 | Functional | Must | When a newer project update exists than an interactive draft's source, the composer shall inform the author and let them retain draft details or explicitly load the latest structured details without losing draft text or active attachments. Scheduled updates shall publish the saved snapshot without silently refreshing it. | Preserve reviewed work while making staleness visible. | D13 | AC-025 |
| FR-016 | Functional | Must | Authors shall be able to add/remove project links on an existing regular post through its supported edit flow, subject to the same 10-make limit and visibility rules. Published project updates shall not offer reassignment to another make. | Allow corrections without introducing regrouping. | D11 | AC-026 |
| FR-017 | Functional | Must | Initial project posts and updates shall publish with or without a project name. Label the field **Project name** on both clients. In both project pickers and when inserting a named inline link, use the target post’s nonblank project name, otherwise its nonblank pattern name, otherwise its craft label and short publication date. Search both pickers by the displayed label. Treat whitespace-only names as absent. Compute the fallback for display without storing it as the project name. Naming or renaming a make preserves its identity, published link destinations, and history. | Keep quick publishing available and give unnamed makes useful labels. | D18 | AC-029 |
| NFR-001 | Non-functional | Must | All Must user-facing behavior shall be available in Flutter iOS/Android and Svelte web. The project icon, suggestions, inline links, conversion, removal, and history navigation shall support keyboard and screen-reader operation. | Supported-client parity and accessibility. | Codebase | AC-019 |
| NFR-002 | Non-functional | Must | Public post records shall carry the make identity and update relationships needed to rebuild grouping. Rebuild regular-post history from published canonical link facets and their available targets, including qualifying facets published before the feature. Preserve permitted optional and unknown public fields through affected writes and round trips. | Data ownership and reproducible projections. | Codebase, D15, D16 | AC-015 |
| NFR-003 | Non-functional | Must | Publication retries and duplicate/out-of-order ingestion shall converge to one consistent grouping, latest update, and count; paginated results shall not duplicate makes because multiple matching updates exist. | Reliable derived views. | Codebase, Discovery | AC-016 |
| NFR-004 | Non-functional | Must | Existing posts without relationship metadata shall remain readable, editable under existing rules, and independently discoverable as standalone makes when they contain project metadata. Non-project posts shall remain non-project posts when linked. | Preserve existing content. | Codebase | AC-017 |
| RULE-001 | Business rule | Must | A project update may belong to exactly one make owned by its author. Regular-post links do not confer ownership and shall not advance a make's latest update. Invalid external relationships shall not merge unrelated owners or create cyclic history. | Integrity and ownership. | Discovery, Codebase | AC-007, AC-020 |
| RULE-002 | Business rule | Must | Project counts shall count each distinct eligible make exactly once, regardless of WIP/finished status, number of project updates, or regular-post links. A change of status shall not change the make identity or increase the count. | Count makes rather than posts or statuses. | D3, D9 | AC-021 |
| RULE-003 | Business rule | Must | Publishing a project update shall create a new post. Editing a published post shall retain its post and make identity and original publication time, shall not reassign it to another make, and shall not make an older update the latest merely because it was edited. Earlier snapshots shall not be rewritten by later updates. | Distinguish correction from new sharing. | D11, D12, ADR 022 | AC-022 |
| RULE-004 | Business rule | Must | Apply existing moderation, block, mute, owner lifecycle, anonymous access, and media visibility rules to lookup, preview, direct navigation, discovery, counts, and history. A visible regular post retains its authored link label and destination under that post’s policy. Hydration and history membership independently check each exact target for the viewer. A restricted target contributes no metadata or history association through that link. Apply existing policy to project views without treating restriction as deletion or exposing a hidden update through an older one. | Preserve existing visibility at both ends of a link. | Codebase, D10, D16 | AC-023 |
| RULE-005 | Business rule | Must | Project links shall coexist with supported text, images, video, and existing embed behavior; linking a project shall not silently discard another attachment. Unsupported combinations shall use existing explicit validation rather than data loss. | Outfit media and attachment integrity. | Discovery, Codebase | AC-024 |
| RULE-006 | Business rule | Must | Latest project selection shall follow publication order, independent of edit time and event arrival order; simultaneous/external records shall have a deterministic tie-breaker defined in technical design. Concurrent valid updates sharing a predecessor shall remain grouped and eligible. | Stable current details without forced linear history. | D5, D12, D13 | AC-027 |
| RULE-007 | Business rule | Must | Deleting the latest project update leaves the latest surviving valid update as the make’s representative. Deleting the exact target of a regular-post link leaves the link on the regular post as an unavailable destination and removes its history contribution. A separate qualifying link can keep that post in the same make’s history. When no project updates remain, the make leaves discovery and counts. | Separate deletion of a post from deletion of a make’s remaining representation. | D10 | AC-028 |

## 13. Acceptance Criteria

| ID | Requirement IDs | Acceptance Criterion |
|---|---|---|
| AC-001 | BR-001, FR-001 | Given a regular-post composer with text and media, opening project suggestions shows each eligible owned make once, newest first by latest update publication. Typing narrows the results. Selecting a result replaces the search token with a clickable project label and preserves surrounding text and media. No-result and failed-search states retain composition and allow recovery. |
| AC-002 | BR-001, FR-002 | Authors can add and remove links independently. Selecting the same make twice through the picker adds no duplicate. Named and ordinary links to 10 distinct makes are accepted. Two different updates of one make keep both destinations and consume one slot. Non-project URLs and unresolved targets consume no slot. The eleventh distinct make gets clear client feedback and AppView rejects it on create, edit, schedule save, or scheduled publication without silently discarding links. |
| AC-003 | FR-003, FR-004 | A pasted canonical URL to a visible project update offers Link to project, including on another maker’s post. Accepting displays the project label with the same destination. Dismissing keeps the URL as the link text. Either form qualifies for history and the limit. Unrelated or malformed URLs use ordinary link handling. |
| AC-004 | BR-002, FR-006 | Given several owned makes, the third New post option opens a full-screen Project update sheet with search directly below its app bar. Its scrollable list uses compact saved-post summaries and shows the latest update per make, newest first. Selecting a make, or choosing Project update on its own project card including an earlier card, opens the same composer with the latest structured common and craft-specific details. Editing those details before publishing changes the new snapshot. Another author’s card has no update action. |
| AC-005 | BR-002, FR-007 | Given a new update composer, then previous post text and media are not copied and no prior-media selection control is offered; when the author adds media, it follows the normal upload flow. Selecting a project after adding media preserves those active attachments. Any linked-project thumbnail is part of its preview and stays separate from the new post’s attachments. |
| AC-006 | FR-008 | Given identical names or other project details, publishing through Project post creates a distinct make and publishing through Project update continues the selected make. |
| AC-007 | FR-009, RULE-001 | Given an initial project and two successive valid updates, when indexed, then all share one make, the updates have the appropriate previous relationship, and the initial post has no required predecessor. A regular post linking that make does not become its latest update. |
| AC-008 | BR-003, FR-010 | Given an older WIP update with metadata X and a later finished update with metadata Y, when browsing/searching projects, then the make appears once using the later update; project-field filters match Y and do not match solely because X occurred in history. Editing the current update's details refreshes this projection. |
| AC-009 | BR-003, FR-011 | Project details show up to three adjacent newer posts above the viewed update and up to three adjacent older posts below. Each compact entry appears once in newest-first order and opens its exact post. Load more advances only its own side and keeps the current viewport anchored when adding rows above. A regular post linking to the viewed update still appears when eligible. Multiple links to updates of the same make contribute one entry, and one regular post can appear in several makes’ histories. |
| AC-010 | BR-003, FR-012 | Given an older update's direct URL, when opened, then that post remains the destination and the reader can open related updates from the timeline, paging to them when necessary. |
| AC-011 | FR-013 | Given existing project posts with comments/likes and a new update, when viewing social timelines, then eligible posts remain individual chronological entries and earlier timestamps/interactions are unchanged. |
| AC-012 | FR-004 | An existing link to update A opens A in the active client even after update B is published. A's timeline lets the reader open B when available. Deleting A leaves its link unavailable. Any displayed preview uses available information from A under existing viewer policy. |
| AC-013 | FR-014 | Given an affected post type's supported draft or scheduled flow, when relationships are saved and reopened or published later, then they and the reviewed details survive, including each inline label and its destination. A failed/retried publication does not lose them or create an extra logical update, and an unpublished draft does not affect public projections. |
| AC-014 | FR-009 | Given valid updates whose initial or intermediate post is unavailable/deleted, when the remaining records are indexed or read, then their shared identity still groups them and history navigation handles the gap without a loop or broken whole-project view. Content restrictions still apply. |
| AC-015 | NFR-002 | Rebuilding from available public records recovers make grouping and the same history associations as normal indexing. A pre-feature public link facet to an eligible project post contributes history. A canonical link to a non-project post does not. A missing target cannot supply an association. Affected write round trips retain permitted unknown fields. |
| AC-016 | NFR-003 | Given retries, duplicate events, reversed delivery order, concurrent update candidates, and multiple search pages, when processing settles, then latest selection is deterministic, counts agree, and no make is duplicated due to its updates. Concurrent composition must not silently overwrite an existing post or the author's reviewed details. |
| AC-017 | NFR-004 | Given legacy project posts without grouping metadata and ordinary posts, when reading/editing/discovering them, then legacy project posts remain standalone makes and regular posts remain regular even after linking makes. No title-based automatic merge occurs. |
| AC-018 | FR-005 | Typing an exclamation mark at the start of a post or after a space opens owned-project suggestions. Typing it immediately after a non-space character leaves it as ordinary punctuation. Using the project icon beside Schedule opens the same suggestions at the cursor with a valid trigger. Dismissing suggestions preserves the text and attachments. |
| AC-019 | NFR-001 | Each required journey has the same outcome on iOS, Android, and web. Keyboard and assistive technology users can use the project icon, search and select suggestions, open or remove links, accept or dismiss conversion, and navigate history. Controls have meaningful labels and predictable focus. |
| AC-020 | RULE-001 | Given attempted cross-owner updates, duplicate/self/cyclic references, or references to non-project records, when submitted or ingested, then they cannot corrupt valid make grouping or ownership. A regular link to another maker’s visible project cannot change its current details. |
| AC-021 | RULE-002 | Given one eligible make and several updates/regular links, when project counts are read, then it contributes one; a separate make adds one, whether the make is WIP or finished. Changing its status does not change its contribution of one. |
| AC-022 | RULE-003 | Given an older update, when edited, then its identity, make, original publication time, and position as an older update remain; a new update instead creates a new post and leaves the earlier snapshot untouched. Reassigning that published update to another make is unavailable in first-party editing. |
| AC-023 | RULE-004 | Given visible regular post R linking to restricted update B and visible update A of the same make, R retains its authored label and destination under R’s policy. No hydrated fields from B or history entry based solely on that link are shown to the restricted viewer. Adding a separate link to eligible A makes R appear once. Other viewers receive the applicable owner, member, or guest results. |
| AC-024 | RULE-005 | Given links to several projects and otherwise valid image/video/embed content, when composed, reopened where supported, and published, then links and supported attachments survive together; any pre-existing invalid combination receives explicit validation without silent attachment loss. |
| AC-025 | FR-015 | Given a draft based on update A and a newer published update B, when the draft is composed/reopened, then the author sees that newer information exists and can keep their draft details or explicitly load B's structured details without losing draft text/attachments. When a scheduled snapshot based on A publishes after B, it publishes its saved details without automatic refresh. |
| AC-026 | FR-016 | Given an owned regular post, when its project links are added, removed, or shifted by editing surrounding text and saved, then their labels and correct destinations survive readback, the link count obeys the 10-make limit, and the appropriate associated-post histories update without creating project updates. Published project-post editing offers no reassignment to another make. |
| AC-027 | RULE-006 | Given updates B and C published in that order from the same predecessor A, when they arrive at AppView in either order or A/B is later edited, then both remain in the make, both retain A as predecessor, and C remains latest. For equal publication ordering values, the documented deterministic technical tie-breaker selects the same latest post after reindexing. |
| AC-028 | RULE-007 | Deleting the latest update leaves the latest valid survivor representing the same make and keeps its distinct count unchanged. Deleting a link’s exact target leaves the source post and its URL intact, makes the destination unavailable, and removes the source from history if that link was its only qualifying one. If another qualifying link survives, the source still appears once. Deleting the last update removes the make from results and counts. |
| AC-029 | FR-017 | An author can publish or update a make with the name blank, including with no pattern name. A named make uses its project name. An unnamed make with a named pattern uses the pattern name. If both are absent or blank, the label follows the craft-and-publication-date format, such as Knitting project · 4 Dec. Both pickers use the same label for the same displayed update, and an inserted link uses the label of its exact target. Fallback rendering does not create a stored name. Naming or renaming the make later leaves pre-existing link destinations, grouping, history, and counts intact. |

## 14. Edge Cases

| ID | Case | Expected Behavior | Requirement IDs |
|---|---|---|---|
| EC-001 | Identical, absent, or renamed project names | Use the agreed display fallback and available thumbnail/status. Stable identity distinguishes makes with identical labels and preserves grouping and links through renames. | FR-001, FR-008, FR-017 |
| EC-002 | Named and ordinary links to updates of one make | Links keep their exact post targets. Both forms qualify when their targets are eligible. Multiple targets in the same make consume one slot and contribute one history entry per source post. | FR-002, FR-003, FR-011, FR-012 |
| EC-003 | Two update drafts or scheduled updates based on the same predecessor | Show newer information in interactive drafts with explicit keep/load choices; schedules retain saved details. Allow concurrent posts with a shared predecessor and determine latest by publication order. | FR-014, FR-015, RULE-006 |
| EC-004 | Initial, intermediate, or latest update deleted | Preserve surviving grouping. Exact links to the deleted update become unavailable. Keep the regular post in history only if another link still qualifies. | FR-009, FR-011, RULE-007 |
| EC-005 | Regular post links to a restricted update while another update is visible | Keep the source post’s authored text and links under its usual policy. Withhold target hydration and omit history membership through the restricted target. An independently eligible link still qualifies. | RULE-004 |
| EC-006 | Same regular post links several makes | One history entry per linked make and no extra project counts. | FR-002, FR-011, RULE-002 |
| EC-007 | Picker cancelled, slow, empty, or failing | Preserve composer and selected links; offer meaningful recovery. | FR-001 |
| EC-008 | Existing project selected after the author adds media | Preserve the active attachments without copying or selecting media from the previous project post. | FR-006, FR-007 |
| EC-009 | Published relationship edited by an external client | Recompute valid projections idempotently; enforce ownership, prevent loops, and avoid corrupting unrelated makes. First-party regrouping is out of scope. | NFR-002, NFR-003, RULE-001 |

## 15. Data / Persistence Impact

- Public data uses the original project post’s AT URI as the starting internal identity. Update relationships live in public post records. Standard link facets are the proposed representation of named and ordinary links to existing canonical post URLs. AppView resolves these links to their available post targets and derives make history. Existing public facets can participate without rewriting PDS records.
- Changed projections include latest-update lookup, current-details discovery, one count per make, and associated-post retrieval. Rebuilds apply the same history eligibility rules to existing canonical link facets. Backfill uses the public records available to AppView.
- Snapshot semantics: current project metadata is derived from the latest project update; earlier post metadata is not rewritten. Post edits continue following ADR 022.
- Migration required: expected AppView projection/storage changes; exact migration/backfill strategy is deferred. Existing project posts have standalone identity semantics without requiring public PDS rewrites.
- Compatibility: preserve existing records and unknown fields; public additions require the atproto-lexicon skill, an ADR, generated types/schema catalog updates, and normal schema/release review. No migration or publication is authorized here.

## 16. UI / API / CLI Impact

- UI: both clients gain inline project suggestions, a project icon beside Schedule, clickable labels for pasted update links, two Project update entry points, and navigation between updates through the project timeline.
- API design should cover owned-project lookup, recognition of canonical post links, optional previews, current project results, and paginated associated posts. Reuse existing post destinations and write validation where possible. Preserve the project’s existing API conventions.
- CLI: none required for the user journey.
- Background jobs: existing indexing and scheduled publication preserve and validate links. Schedule save and scheduled publication use the same distinct-make rule. A link whose target is unavailable does not consume a slot and retains its authored destination. An over-limit scheduled write reports an explicit validation failure before publication.

## 17. Security / Privacy / Permissions

- Authentication: retain existing member/anonymous read boundaries and authenticated authoring requirements.
- Authorization: only the owner can publish a project update for a make. A reference never conveys ownership or access rights.
- Sensitive data: private drafts and scheduled media remain private until publication. Public relationship records are public PDS data; do not include credentials or private payloads.
- Abuse cases: validate project-update ownership and guard against cycles. Link resolution must recognize supported canonical post URLs and apply viewer policy to each target before preview hydration or history inclusion.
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
| RISK-004 | Inline link labels detach from their URLs during editing or draft restore | Wrong destination or missing project history | Test edits on both sides of link spans, including multibyte text, plus save/reopen and publish readback. |
| RISK-005 | Target restrictions or deletion leave stale history or preview data | Hidden metadata or relationships can leak through a visible link | Verify target gating, deletion, replay, and rebuild. Track authored text and hydrated metadata separately in tests. |
| RISK-006 | Draft, schedule, or client paths omit relationship metadata | Misgrouped or duplicate makes after publication | End-to-end payload/round-trip coverage across supported paths and clients. |

## 20. Assumptions

None identified. Earlier assumptions were resolved in D5 and D8–D16. Use existing public canonical link facets during reindex. Unannotated text in externally authored records is out of scope for history inference.

## 21. Open Questions

Preview presentation still needs a decision. A compact, author-selected preview is proposed. Confirm its default behavior and how many previews a post can show.

Technical design should specify:

- Publication-order representation and deterministic tie-breaking for simultaneous/external records, independent of ingestion arrival or edit time.
- Exact public update fields and canonical post URL recognition. Confirm use of standard link facets and define how both editors preserve labels and link spans through editing and draft restore. Specify AppView validation for create, edit, and scheduled publication, including how it identifies and deduplicates available targets.
- API, pagination, projection/migration design, and detailed UI layout for newest-first history and the approved draft review choices.
- Confirm existing post collections/OAuth scope are sufficient; bring any demonstrated need for a new collection or broader permission back for architectural review.

## 22. Review Status

Status: Revised to address the document review. Existing canonical post URLs are the agreed public destination.

Risk level: Medium — user-visible behavior and public data relationships across clients, authoring, and projections. Existing security policies are preserved; review any unexpected permission or destructive migration expansion separately.

Review follow-up: this revision and the updated test specification address DR-001–DR-005 in `03-document-review.md`.

Decision source: the user confirmed the existing-post-URL approach and requested that the review findings be applied to both documents.

Date: 2026-12-04.

Notes: FR-005 and AC-018 cover the shortcut and project icon. Standard link facets remain the proposed public representation for links. Preview presentation and exact public update fields remain design questions.

## 23. Handoff To Test Design

- Requirements file: `docs/changes/2026-11-10-project-linking-and-updates/01-requirements.md`.
- Next test specification: `02-acceptance-tests.md` in this folder covers the revised product behavior and records pending design decisions.
- Must-cover requirement IDs: BR-001–BR-003, FR-001–FR-017, NFR-001–NFR-004, RULE-001–RULE-007.
- Suggested test levels: public-record/schema round trips; Go integration tests for ownership, ingestion, current search, count and pagination; Flutter/widget and web component tests for composer state and cards; supported-client journeys covering multi-project publication, updates, drafts, history, and visibility.
- The acceptance specification includes exact destinations, history parity, mixed-link limits, viewer policy, and rebuild of existing facets. Finalize optional preview behavior and ordering and reference fixtures during design.
- Coverage checks: every Must requirement has an acceptance reference; every acceptance criterion maps to declared requirements. Automated test creation, migrations, schema changes, and production actions remain later work.
