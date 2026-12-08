# Coding Plan: Project Linking and Updates

## 1. Inputs

- [Requirements](01-requirements.md), including D1–D18 and the optional name rule.
- [Acceptance test specification](02-acceptance-tests.md), including AT-020 and UT-015.
- [Document review](03-document-review.md), follow-up **Approved with notes**. DR-001–DR-005 are closed in the revised inputs. Medium risk.
- Repository architecture, ADRs 001 and 020 on project records and discovery, ADR 022 on published post editing, ADR 024 on public web and ADR 025 on browser handoff, the AppView API architecture and wire conventions, and the logging and error-reporting guide.

This plan proposes contracts for implementation review. The test specification has 31 requirements, 29 criteria and 64 planned cases.

## 2. Implementation Strategy

Keep structured project snapshots on CraftSky posts. An optional public update reference supplies the make identity and previous update. A standard link facet in a regular post points to an exact project-post URL. AppView indexes these relationships and derives current project views, history and counts from public records. Flutter and Svelte reuse their existing authoring and publication flows.

Use the existing post URL for any shared link. Open history from an exact project post. The core delivers inline links and project summaries in pickers. A supplemental published preview remains an open product choice, with viewer checks and exact-target behavior defined if it is added.

## 3. Affected Areas

| Area | Existing pattern | Planned change | Requirements / criteria | Tests |
|---|---|---|---|---|
| Public records and indexing | Generated post/project types, raw public JSON, Tap and coordinated write-through | Add optional update refs and rebuildable project/link projection | FR-008–FR-010, NFR-002–NFR-004, RULE-001, RULE-006–RULE-007 / AC-006–AC-008, AC-014–AC-017, AC-020, AC-027–AC-028 | UT-006, UT-009–UT-010, UT-012, IT-005–IT-007, IT-012–IT-016 |
| Discovery, counts and history | Member and guest queries, policy gates and opaque cursors | Select one current snapshot, count makes and page mixed history | BR-003, FR-010–FR-013, RULE-002, RULE-004, RULE-007 / AC-008–AC-011, AC-021, AC-023, AC-028 | AT-007–AT-010, AT-015–AT-016, IT-006–IT-009, IT-012, IT-017–IT-018 |
| Inline links | Standard facets and exact post routes | Owned suggestions, named spans, paste labelling and 10 distinct makes | BR-001, FR-001–FR-005, FR-016–FR-017, RULE-005 / AC-001–AC-003, AC-012, AC-018, AC-024, AC-026, AC-029 | AT-001–AT-003, AT-009, AT-013, AT-017, AT-019–AT-020, UT-001–UT-004, UT-011, UT-013–UT-015, IT-001–IT-003, IT-014, IT-019 |
| Updates, drafts, scheduling and edits | Existing project form, coordinated commands, draft storage and publication worker | Add owned update entry points, reviewed source state and immutable PDS relationships | BR-002, FR-006–FR-009, FR-014–FR-017, RULE-001, RULE-003, RULE-006 / AC-004–AC-007, AC-013–AC-014, AC-020, AC-022, AC-025–AC-027, AC-029 | AT-004–AT-006, AT-011–AT-014, AT-020, UT-005–UT-009, UT-014–UT-015, IT-004–IT-005, IT-010–IT-016 |
| Client parity and accessibility | Flutter semantics and device journeys, Svelte keyboard and Playwright | Accessible pickers, insertion, history and publication on all supported clients | NFR-001 / AC-019 | AT-018, MAN-001–MAN-002 |

## 4. Files And Modules

Paths for new code are proposed. Grouped paths refer to their component's existing source tree.

| Path / module | Action | Purpose | Coverage |
|---|---|---|---|
| `lexicon/social/craftsky/project/defs.json`, `docs/adr/`, `appview/internal/lexicon/` | ADR, additive change and regenerate | Optional update ref on the project wrapper. Retain standard facets and optional title | FR-009, NFR-002 / AC-007, AC-014–AC-015 / UT-009, IT-005, IT-013 |
| `appview/internal/projectlinks/` (proposed), `internal/postutil/`, `internal/sourcevalidation/` | Create and extend | Canonical URL extractor, identity rules, label and cap contracts | FR-002–FR-004, FR-009, FR-017, RULE-001 / AC-002–AC-003, AC-007, AC-012, AC-020, AC-029 / UT-002–UT-004, UT-009–UT-010, UT-012, UT-015, IT-002–IT-003, IT-016 |
| `appview/migrations/`, `internal/index/craftsky_post.go`, `internal/index/transactional_projectors.go`, `internal/ingestion/` | Extend | Update refs, reverse facet edges, accepted-source replay and cleanup | FR-009, NFR-002–NFR-004, RULE-006–RULE-007 / AC-007, AC-014–AC-017, AC-027–AC-028 / IT-005, IT-012–IT-016, REG-002 |
| `appview/internal/api/{post_request,post_create,post_edit,post_edit_editable,scheduled_post,scheduled_post_request}.go`, `internal/pdscommands/append_command_service.go`, `internal/scheduledposts/{payload,publication_processor,store_publication_state}.go`, `internal/app/deps_scheduled.go` | Extend | Carry update refs and facets, validate new writes and retain replay | FR-002, FR-006–FR-009, FR-014–FR-016, RULE-003, RULE-005 / AC-002, AC-004–AC-007, AC-013, AC-022, AC-024–AC-026 / IT-002, IT-004–IT-005, IT-010–IT-011, IT-014, IT-019, REG-003–REG-004, REG-006 |
| `appview/internal/api/{post_lookup_store,search_project_store,search_matching_store,post_author_feed_store,profile_store,public_reads,public_read_handlers,public_pages_store,read_audience}.go`, `internal/routes/` | Extend | Bounded picker, post-link target and history. Grouped query and count policy | FR-001, FR-003–FR-004, FR-010–FR-012, RULE-002, RULE-004 / AC-001, AC-003, AC-008–AC-010, AC-012, AC-021, AC-023 / IT-001, IT-003, IT-006–IT-008, IT-017–IT-018, REG-008 |
| `app/lib/shared/rich_text/`, `feed/widgets/{post_composer_sheet,composer_metadata_controls}.dart`, standard draft snapshot adapter and manifest codec | Extend | Named spans, editor facets and regular draft/schedule/edit state | FR-001–FR-005, FR-014, FR-016 / AC-001–AC-003, AC-012–AC-013, AC-018, AC-026 / AT-001–AT-003, AT-011, AT-013, AT-019, UT-001–UT-004, UT-013–UT-014, REG-005 |
| `app/lib/feed/widgets/{post_type_chooser,post_card}.dart`, `projects/widgets/project_composer_sheet.dart`, `projects/composer/`, `feed/pages/post_thread_page.dart`, `shared/browsing/public_read_transport.dart` | Extend | Shared picker, typed seed, navigation, guest reads and optional name | FR-006–FR-009, FR-011–FR-012, FR-015, FR-017, NFR-001 / AC-004–AC-007, AC-009–AC-010, AC-019, AC-025, AC-029 / AT-004–AT-006, AT-008–AT-009, AT-012, AT-018, AT-020, UT-005–UT-008, UT-015, MAN-001 |
| `web-client/src/lib/features/composer/{ComposerWorkspace,FacetTextInput,ProjectEditor}.svelte`, `composer/{facet-input,model,recovery,publication}.ts`, `features/drafts/store.ts` | Extend | Svelte editor spans, update seed, store, payload and optional name | FR-001–FR-008, FR-014–FR-017 / AC-001–AC-006, AC-013, AC-018, AC-025–AC-026, AC-029 / AT-001–AT-006, AT-011–AT-013, AT-019–AT-020, UT-001–UT-008, UT-013–UT-015 |
| `web-client/src/lib/features/{shell,social}/`, `src/lib/api/`, `src/lib/server/auth/routes.ts`, `src/lib/public.ts` | Extend | New post menus, card action, thread history and member/guest reads | FR-004, FR-006, FR-010–FR-013, NFR-001, RULE-004 / AC-004, AC-008–AC-012, AC-019, AC-023 / AT-004, AT-007–AT-010, AT-016, AT-018, MAN-002, REG-007–REG-008 |

## 5. Services, Interfaces, And Data Flow

### Public record and ordering

Propose optional `project.update` on the existing project wrapper as a ref to `#projectUpdate`, with two required fields within that new object, `makeUri` and `previousUri`. Both use DID-based AT URIs in the existing CraftSky post collection. Initial posts omit `update` and derive their identity from their own URI. An update stores the original make URI and the post it actually continued from. These are references to posts across edits. Existing strong refs continue to serve replies and quotes. The ADR must describe this contract, the missing-source behavior and the alternatives before the Lexicon changes. Use the existing ADR format and generated record workflow. Preserve source JSON and unknown extensions during round trips.

Use the immutable time component of the validated post record TID as the publication-order key for grouping and history, then exact canonical post URI in descending byte order (`COLLATE "C"`). Persist the time as an integer at the source precision for ordering and cursors. The create and scheduled command paths already assign and freeze the key during publication preparation. For external records this is an author-chosen timestamp, not verified real-world chronology. Keep `createdAt` for displayed dates and existing social ordering. This prevents an out-of-band edit to `createdAt` from reordering project history after rebuild. In an equal-time fixture, use TIDs with the same time component but different clock IDs and expect the bytewise greater URI to win. Never use ingest time or edit time as a tie-breaker.

For first-party update creation, send the selected source post address. Resolve its make server-side and check ownership and project eligibility. The owner seed returns the resolved pair for drafts. At schedule save, validate against the eligible source and store the pair in the private schedule payload. On immediate submission, re-resolve from the available source or ask the author to reopen the update from a surviving post when that source is gone. An already-validated scheduled update may retain a missing predecessor when a valid same-owner make survives. If no update survives, report an actionable source-unavailable error before a new schedule write. An edit retains both refs from the authoritative record and rejects attempts to replace them. Two updates can use the same predecessor and stay distinct.

For ingestion, require same-owner well-formed post identifiers and reject self refs. Require structurally earlier root and predecessor keys for declared relationships, using the same stable publication tuple. Keep legitimate relationships when the root or predecessor has not arrived or was deleted. If a live declared root is itself an update or not a valid project, treat the declaration as invalid and the affected post as standalone. Expose a predecessor only if it is earlier, live, eligible and in the same effective make. Use read-time membership checks for present versus missing dependencies to make reversed arrival, deletion and rebuild agree. Preserve otherwise valid raw records even when their grouping declaration is ignored.

### Projection, representative and visibility

Extend `craftsky_project_posts` with optional declared make and previous URIs and an index on the declared-root-or-own-URI candidate key. Resolve effective membership from current root validity rather than storing a stale effective group. Do not add a root or predecessor FK. Keep the validated publication key on posts needed by the mixed-history query. Add a derived edge table keyed by `(source_uri, target_uri)` with a source FK and a reverse index on target. Store syntactically canonical exact targets even when the target has yet to arrive. Replace the edge set in the same accepted-source projection transaction as the source post. A live target join handles target edits, deletion and late arrival without mass updates to source records. Extend the shared projector and immediate/synthetic response seams consistently so reads after authoring agree with Tap. Keep lifecycle, revision and deletion fences in place.

Backfill the derived state from public record JSON already in AppView using the same extractor. Use bounded batches and revision checks, so an older backfill batch cannot resurrect stale edges or deleted posts. Establish parity between incremental projection and clean replay. Confirm query plans for grouped search, profile counts and reverse-history lookup against multi-update fixtures. Never rewrite existing public PDS posts for this backfill.

Select the latest valid surviving representative of each make before applying current project filters, relevance and viewer policy. A hidden latest update must not make an older one masquerade as current. Use the representative for profile grids, Projects discovery and search and make counts. Keep each post independent in chronological social reads and its own discussions and interactions. Keep operational metrics explicitly named `projectPosts` counting posts. Preserve the stored exact project-pin URI and coalesce it to the representative for the grouped grid without double insertion. Ordinary post detail still uses the pinned post's exact address.

History starts from a visible exact project post. Resolve its effective make internally. Union eligible project updates and regular sources that have at least one eligible live exact target of that make. Evaluate current member/guest policy on anchor, source and target independently. Deduplicate by source URI before paginating. A blocked or missing target cannot disclose its make through returned navigation, preview or membership. A regular post's authored label and link stay subject to its own visibility rules. Test permitted positive states and distinct protected canaries across API envelopes and optional hydration.

### Exact link extraction and write admission

Create one neutral extractor and bounded lookup. Recognize the canonical HTTPS app origin and exact `/posts/{did}/{rkey}` path, normalize canonical percent-encoding, reject ambiguous paths, user info, non-default ports and lookalike origins. A query or fragment outside the canonical route is not an association. In particular, leave reply `focus` links in existing ordinary handling. Parse DID and record key once. Read only recognized `app.bsky.richtext.facet#link` features on valid top-level UTF-8 spans. Validate character boundaries and ignore unusable spans individually so unrelated future union members do not hide legitimate links. Retain every authored destination. Neither free text nor a nested pattern facet is a relationship. Never fetch pasted metadata from the public network for canonical project recognition.

Resolve unique target URIs locally in one bounded query. Count distinct eligible makes across both authored link forms. Enforce 10 on existing create, effective merged edit, schedule save/edit, and new scheduled/manual publication dispatch. An unavailable target consumes no slot. Use the existing field error envelope with proposed code `project_link_limit` and field `facets`. Scheduled failures should use the existing needs-attention path and retain private payload/media. Infrastructure failures stay retryable. External records keep their authored facets and normal projection semantics. The cap is a first-party write admission rule.

Separate new admission from reconciliation of a prepared write. Add an optional pre-dispatch policy callback at the existing append command branch after settled/possibly accepted operations have been reconciled, immediately before dispatch of an absent prepared operation. A lost response must still return the accepted result if policy later changes. Apply the same principle at schedule save operation replay and publication worker recovery. Keep request digests, managed lifecycle checks and timestamp/key freezing in their existing paths. Do not add new notification events for links or relationship-only edits.

### Proposed API contracts

```text
PostAddress { uri, did, rkey }
ProjectUpdateRef { makeUri, previousUri }
ProjectTarget { postRef, makeUri, displayName, craftType, status?, thumbnail?, publishedAt }
ProjectNavigation { previousPost?, latestPost?, hasHistory }
ProjectHistoryItem { kind: projectUpdate | linkedPost, post }
```

| Surface | Design |
|---|---|
| `GET /v1/profiles/me/project-suggestions?q=&limit=&cursor=` | Session-scoped owned lookup for both pickers. Each row has the current target, label, optional thumbnail/status and ordering value. The full-screen update picker passes `includePost=true` to receive each target’s post projection for its saved-post summary. Filter by displayed label. Batch targets and paginate newest first. |
| `GET /v1/posts/{did}/{rkey}/project-link-target` | Member authoring lookup for a visible exact post. Supports another owner's project. Response has only eligible summary fields. Reuse the same canonical address and label for insertion. No edit authority conferred by a read. |
| `GET /v1/posts/{did}/{rkey}/project-history` and corresponding `/v1/public/posts/{did}/{rkey}/project-history` | Use `direction=newer` or `direction=older` with `limit=3` for the timeline. Return the nearest page in that direction as newest-first typed `items` plus an optional opaque cursor bound to the exact update and direction. Exclude the requested update before pagination and keep it eligible as a link target. Queries without a direction use the existing newest-first history order. |
| Create and scheduled draft/publication, existing edit PATCH | Carry typed chosen update source in create/schedule input, validate and derive immutable record refs. Pass standard facets using current bodies. Preserve PATCH operation fencing and allow a facet-only change. |
| `GET /v1/posts/{did}/{rkey}/project-update-source` | Owner-only seed read. Use the exact anchor to resolve the current eligible source for the make and the existing authoritative record reader to obtain its project snapshot. Return source refs and structured project data with immutable update refs kept separate. Preserve permitted unknown fields in the snapshot. The published-edit response adds indexed patch wrappers and filters unknown variants, so reuse its underlying reader and authorization rather than its response shape. |

Picker/history use a keyset of publication value and exact URI, scoped to query and owner or authorized anchor. Grouped project queries retain their current ranking modes over representatives and a stable group tie-breaker, with cursor fields matching the chosen query order. Test complete stable-dataset traversal, sparse results and the existing invalid-cursor reset behavior. Use bounded per-page sizes and restrict member data from guest cache/transport fields.

Centralize optional name resolution for exact target and picker queries. Choose trimmed title, then trimmed pattern name, then craft catalog label and short publication date. Treat whitespace-only fields as absent. For the supported English UI use the UTC publication date in day/short month form, matching **Knitting project · 4 Dec**, and a generic Project label if the catalog has no craft label. The existing publication date remains the visible date and the TID order key remains private implementation detail. Use one server-side label expression/contract for server filtering across all eligible pages and render the returned label in both clients. Fallback rendering does not fill the stored title.

## 6. State, Providers, Controllers, Or DI

### Flutter

Use existing authenticated and guest transports and account-scoped Riverpod repositories. Proposed `projectLinksApiProvider` and `projectLinksRepositoryProvider` back a sheet-scoped auto-disposed `ownedProjectSuggestionsProvider` AsyncNotifier for query and cursor. Use a family keyed by exact source for the update seed and an AsyncNotifier family keyed by exact anchor and audience for history. Add explicit guest paths to the closed `PublicReadRequest.resolve` allowlist and map only allowed fields. Keep working text anchors within the composer/controller lifetime.

Extend the existing `FacetAutocompleteEditor`, `FacetAutocompleteController`, `FacetTextEditingController` and generator. Enable project suggestions only in eligible regular-post composer contexts. The toolbar issues an explicit insert/open action at the caret. Reuse debounce, account lease, overlay focus and stale-token checks. Named spans use editor UTF-16 positions. Shift intact ranges after edits and remove metadata from overwritten ranges while retaining authored text. At submission rebase for trimmed text, verify the label at its range, convert to UTF-8 and merge with unaffected mention/tag/URL facets. Hydrate from the existing edit seed and schedule payload. Compare link facets separately in the edit path so a facet-only change is sent. Extend `StandardDraftContent` and the manifest adapter additively, and keep source refs in `ProjectDraftContent` and its snapshot adapter.

Keep timeline overlays by post URI. Update `profile_post_stats_overlay.dart` so publishing another update cannot increment project count. Keep existing per-post activity semantics. Reconcile or invalidate grouped projects, counts, owned suggestions, latest navigation and history by make after accepted write/delete. Update `create_post_provider.dart` mutation invalidation and project/profile providers. Favor refreshed grouped responses when the client cannot safely infer the new representative.

### SvelteKit

Opt into project triggers in `FacetTextInput.svelte` and `facet-input.ts` from `ComposerWorkspace.svelte`. Reuse textarea caret, keyboard/IME handling and request cancellation. Maintain named ranges in workspace state and use the existing UTF-8 boundary mapping in `social/model.ts` for hydration. Merge named spans with generated facets in `model.ts`, and compare facets in `editChanges` independently of text. Extend `drafts/store.ts` and recovery fingerprints so named spans and update source survive reload. Hydrate schedule facets and preserve `freezeWrite` replay. Keep the existing form field error mapping when changing copy to Project name.

Add member methods and explicit server allowlist entries in the existing API and Worker auth modules. Add guest routes and safe shape conversion to `api/public-path.ts`, `api/public-client.ts` and `lib/public.ts`. Key history state and requests by exact route and viewer. Discard stale pages on navigation or account change. Use the AppView grouped result and count in profile/search rather than recomputing them from loaded pages.

### Shared update state

Give each project composer an explicit fresh/update/edit mode. Update mode comes from a typed seed containing the selected make, source and permitted structured fields. Starting from an older owned card loads the current eligible structured snapshot. A new update opens without earlier text or media. Preserve any text or attachments already added in the active composer. On interactive resume and before new write admission, compare the saved source to the latest eligible update URI. **Keep draft details** retains the working fields and source. **Load latest details** replaces structured fields explicitly and advances the source to the snapshot actually loaded. Preserve text and active media on both actions. Persist the choice in drafts and schedules, and use the saved fields and source at scheduled publication. A copy-as-new path clears the update source.

## 7. UI, Widgets, Routes, Or User-Facing Surfaces

- Add **Project update** third to both Flutter chooser variants and both Svelte New post menus. The owned project-card context menu launches the same update flow directly. Reuse current owner and account-switch guards. Preserve the standard publication result and refresh behavior.
- Put the project icon beside Schedule in regular composition. Typed `!` opens at the first character or after a literal space. The icon seeds a valid trigger at the caret. Show owned makes newest first and narrow with search. Selection inserts a clickable label. Pasting a visible exact project URL offers **Link to project** and changes only its displayed label on acceptance.
- Use the existing Flutter `PostThreadRoute` and Svelte post thread for the exact destination. Open other updates from the compact timeline rows above and below the viewed post. Key the timeline to the exact post and preserve back and focus behavior. Guest hydration uses only authorized public data.
- Label **Project name** as optional and use the agreed hint. Include thumbnails and status where available to help distinguish duplicate labels. Verify menu, picker, insertion, removal, status and history controls with screen readers and keyboard.

## 8. Error, Loading, Empty, And Edge States

| State | Planned handling | Coverage |
|---|---|---|
| Blank trigger, rapid typing, empty query result or failure | Open initial recents. Preserve working text and selection, announce state and discard stale query/account responses | FR-001, FR-005, NFR-001 / AC-001, AC-018–AC-019 / AT-001, AT-018–AT-019, UT-001, UT-013 |
| Exact target unavailable or restricted | Show the existing unavailable navigation. Preserve authored link and omit restricted hydration and membership. An independently eligible target can still qualify | FR-004, FR-011, RULE-004, RULE-007 / AC-009, AC-012, AC-023, AC-028 / AT-009, AT-015–AT-016, IT-012, IT-017–IT-018 |
| Over cap or changed scheduled eligibility | Reject an eleventh eligible make visibly. Retain working and scheduled payloads and use existing recovery controls | FR-002, FR-014, FR-016 / AC-002, AC-013, AC-026 / AT-002, AT-011, AT-013, UT-002, IT-002, IT-011 |
| Stale work, sibling update or lost response | Show explicit choices, permit valid siblings, reconcile frozen operations before new validation | FR-014–FR-015, NFR-003, RULE-006 / AC-013, AC-016, AC-025, AC-027 / AT-011–AT-012, AT-014, UT-007–UT-010, IT-010–IT-011, IT-015 |
| Ownership/source conflict or invalid refs | Existing authorization/error envelopes. Isolate malformed external relationships while keeping valid missing-root groups | FR-006, FR-009, RULE-001 / AC-004, AC-014, AC-020 / IT-004–IT-005, IT-012, IT-016 |
| Empty or duplicate name, or invalid history cursor | Show the agreed label fallback and usable row context. Restart paginated reads after the existing invalid-cursor response | FR-001, FR-011–FR-012, FR-017 / AC-001, AC-009–AC-010, AC-029 / AT-001, AT-008–AT-009, AT-020, UT-015, IT-007–IT-008 |

## 9. Test Implementation Plan

Run the named tests red, make the smallest corresponding change, run green, and refactor after each slice. Keep real PostgreSQL and controlled PDS adapter integration separate from UI fixtures. These targets are planned.

| Order | Test IDs | Target and fixture | Initial expected failure |
|---|---|---|---|
| 1 | IT-005, UT-009, UT-010, UT-012, IT-015, IT-016, REG-002 | New `appview/internal/index/project_updates_test.go` using `testdb` and the transactional post projector. Project A has no update field, B declares A, and a later regular post links to B. Add round trips in the generated record suite, equal-TID-time fixtures and reversed arrival. | A and B are separate project rows and B cannot be selected as the one current representative. The later linked post must never become representative. |
| 2 | AT-007, AT-010, AT-014–AT-016, IT-006–IT-009, IT-012–IT-013, IT-017–IT-018, REG-001, REG-008 | AppView project discovery/profile and new history integration tests with actual rows. Use historical-only and current-only fields, multiple cursor pages, pre-feature facets, restricted target and independent visibility canaries. | Search or counts duplicate makes, history is absent, a hidden target or a deleted-only target cannot be filtered, or replay differs from incremental indexing. |
| 3 | AT-002–AT-003, AT-009, AT-011–AT-013, AT-017, UT-002–UT-004, UT-007–UT-008, UT-011, UT-014, IT-002–IT-003, IT-010–IT-011, IT-014, IT-019, REG-003–REG-004, REG-006–REG-007 | AppView create/edit/schedule tests and controlled PDS adapter. Use 10/11 makes, two exact posts of one make, raw optional fields, caps across scheduled dispatch, and a lost response followed by a visibility change. Run component scenarios as corresponding UI is introduced. | Link cap admits an eleventh make, a facet-only edit fails to persist, scheduled source or span is lost, or replay evaluates new policy before resolving the accepted operation. |
| 4 | AT-001, AT-004–AT-006, AT-008, AT-018–AT-020, UT-001, UT-005–UT-006, UT-013, UT-015, IT-001, IT-004, REG-005, MAN-001–MAN-002 | Flutter rich-text editor/generator, chooser, composer, draft snapshot and post-thread suites. Reuse Svelte facet-input/model/recovery, drafts/store, body/navigation and authenticated and guest Playwright suites. Cover strict trigger boundaries, empty suggestions, localized example labels, owner account changes, historical-card start and all supporting visible interactions. | No third composer option or owned update action, project labels act like plain text after reload, or picker/history actions lack equivalent client and accessibility behavior. |

Flutter anchors for new cases include `app/test/shared/rich_text/`, `app/test/feed/widgets/{post_type_chooser_test,post_composer_sheet_facets_test}.dart`, `app/test/feed/pages/post_thread_page_test.dart`, `app/test/projects/widgets/project_composer_sheet_test.dart`, `app/test/projects/composer/project_draft_snapshot_adapter_test.dart`, and the scheduled-post composer suite. Add picker/history repository and scoped provider tests alongside the feature. Extend `app/integration_test/critical_journeys_test.dart` with the existing support harness on iOS and Android. Record platform-specific keyboard, semantics and screen-reader results separately.

For web, extend `features/composer/{facet-input,model,recovery,link-preview}.test.ts`, `features/drafts/store.test.ts`, social body/navigation models and member and guest API allowlist tests. Add focused `tests/authenticated-project-linking.spec.ts` and `authenticated-project-updates.spec.ts` with existing fake AppView. Extend guest detail/history checks in the guest suite. Controlled browser and native fixtures prove client behavior. The Go integration suite separately proves the AppView gates, database effects and coordinated write behavior.

## 10. Sequencing And Guardrails

1. Review the ADR design and bind the schema fixture for IT-005. Run its failing grouping assertion before implementing the public type and projector slice. Generate types and embedded schema with `just lexgen` after any Lexicon edit.
2. Extend transaction projection, derivation/backfill, grouped reads and history together. Test source/target lifecycle and guest/member policy before wiring history UI.
3. Add authoring lookup, admission checks and schedule/replay handling. Prove one authoritative record for uncertain outcomes and confirm ordinary links and media remain intact.
4. Implement both clients against the same validated API shapes. Add named span restoration, owner update entry points, history and the optional-title fallback. Exercise one complete loop on each supported client.
5. Run the full relevant gates and bounded query-plan checks. Report product execution separately for AppView, Flutter iOS, Flutter Android and web. Run any live checks only under separate authorization.

- Preserve owner authority at AppView/PDS, current account fencing, unchanged post and blob ownership, and standard reply/quote/edit semantics. History associations are read-side projections, not authorization.
- Keep externally authored malformed relations from corrupting valid rows. Preserve unknown public data and the original facet JSON where existing edit contracts require it.
- Use existing error sinks. Keep bounded public diagnostics with typed causes and allowed operation/request references. Test serialized sink canaries if adding diagnostics. Avoid logging link destinations, draft payloads or credential material.
- Out of scope: a make permalink, public collection or new OAuth scope, origin-post rewrites, live migration execution, releases, production deploys, new edit revision history, prior media reuse and supplemental published preview presentation.

## 11. Risks And Open Questions

| ID | Type | Description | Impact | Resolution |
|---|---|---|---|---|
| CPQ-001 | Before Lexicon work | Optional `project.update` contract, TID ordering and missing-ancestor rules | Permanent public shape and reindex behavior | Confirm this plan and record the choice in the ADR. The repository Lexicon skill calls for an ADR authoring skill that is unavailable in this checkout's listed skill set. Use the existing repository ADR format as in ADR 022, subject to maintainer approval of the plan. |
| CPQ-002 | Non-blocking product question | Supplemental published preview placement, selection and count are undecided | Changes visual behavior only | Ship inline links and picker summaries in the scoped implementation. Return to preview UX separately. Any future preview must hydrate its exact eligible target and coexist with current attachments. |
| CPQ-003 | Before projection release | Backfill scale, grouped query plans, and current versus hidden snapshot behavior | Risk of slow reads, stale counts or inappropriate older content | Prove with synthetic data and replay, run EXPLAIN on representative query sizes, and decide maintenance/release sequencing using measured evidence. |
| CPQ-004 | Before enabling authoring | Update seed must preserve project fields independently of edit-patch wrappers. Accepted write may race policy changes | Risk of data loss or rejected repeat publication | Test owner-only seed payload fidelity and unknown-field round trips against the authoritative record. Put dynamic checks behind existing reconciliation and cover lost-response and schedule replay. |
| CPQ-005 | Verification dependency | Device accessibility, shared guest paths and local PDS adapters require separate evidence | Passing one client or a mock misses cross-platform and live effects | Exercise both native runners where available and browser guest/member suites, and separately report any device or production verification gap. |
| CPQ-006 | Documented constraint | TID gives durable declared ordering, and cursor pages are a live view | External records can declare misleading dates and cross-page mutations can change results | Test deterministic order and keyset pagination on a stable dataset. Keep existing refresh handling and do not promise cross-request snapshots or verified external post time. |

## 12. Handoff To TDD Builder

- Coding plan: `04-coding-plan.md`. Next execution artifact: `05-implementation-plan.md` using implement-tdd after plan approval.
- First red: IT-005, proposed `TestProjectUpdateGroupsLegacyRoot` in `appview/internal/index/project_updates_test.go`. Bind A, B and the later regular link to the reviewed public contract. Assert one make with B current and no project-update membership or current advancement from the regular post itself. Add history association coverage once exact edges are projected.
- Focused command from the repo root after starting the authorized local test stack with `just dev-d`: `./scripts/appview-test focused ./internal/index -run '^TestProjectUpdateGroupsLegacyRoot$' -v`.
- Subsequent gates: `just lexgen-check`, affected AppView focused packages and `just appview-check`, `just app-analyze`, `just app-test`, and `just app-test-integration DEVICE` on both available platforms. For web use focused Vitest and authenticated/guest Playwright plus `just web-client-check`. Use the checked-in commands noted in the acceptance spec and report results against the actual changed scope.
- Test commands above describe later execution. This planning stage checks source seams and document traceability.
