# Coding plan — Collections

## 1. Inputs

[Approved requirements and amendments](01-requirements.md) · [Acceptance specification](02-acceptance-tests.md) · [Repeat review](03-document-review.md), approved with notes. High risk. This is a design for one coordinated feature across AppView, Flutter and SvelteKit. Names and routes below are proposed. No schema, API, deployment or production change has been made.

## 2. Implementation strategy

Keep curation on the owner's PDS, derive the visible gallery in AppView and keep pending publication work private in Postgres. Build the smallest useful path first. Prove whether a proposed edit may retain an unavailable make and whether 200 entries fit. Then exercise writes, replay and viewer-specific reads before connecting both clients. Use the same fixtures on web and mobile. Ship all three entry points, manual ordering at both levels, links and cards together.

Follow the [architecture overview](../../architecture.md), [project identity decision](../../adr/030-project-update-identity-and-post-links.md), [consent decision](../../adr/017-granular-oauth-consent.md), [public web decision](../../adr/024-public-server-rendered-web-client.md), [API conventions](../../superpowers/specs/2026-04-21-appview-api-architecture-design.md) and [diagnostic guide](../../development/logging-error-reporting.md).

## 3. Affected areas

The work packages below identify the implementation owners of the tests. A case can exercise several layers. The matrix joins each package to the requirements and criteria of its assigned tests. Section 9 gives the initial failure and fixtures.

| Package | Requirements | Criteria | Primary tests |
|---|---|---|
| P1 Rules and encoding | RULE-001, RULE-002, NFR-001 | AC-014, AC-015, AC-016 | UT-005, UT-004, IT-010 |
| P2 Index and replay | RULE-005, RULE-006, NFR-001 | AC-011, AC-016 | IT-009, IT-016, IT-020 |
| P3 Authority and commands | FR-002, FR-012, FR-013, RULE-002, RULE-004, NFR-001, NFR-003, NFR-005 | AC-002, AC-008, AC-009, AC-013, AC-015, AC-016, AC-018, AC-020 | IT-001, IT-002, IT-008, IT-012, IT-013, IT-014, IT-017, IT-019, REG-004, AT-012, AT-018, AT-021, AT-026 |
| P4 Read policies and media | FR-007, FR-009, FR-013, FR-014, RULE-003, RULE-006, NFR-002, NFR-005 | AC-006, AC-008, AC-011, AC-017, AC-020 | UT-001, UT-002, UT-007, IT-005, IT-006, IT-011, IT-015, AT-015 |
| P5 Publication | FR-004, RULE-005, NFR-003 | AC-004, AC-006 | IT-003, IT-004, IT-018, REG-002, AT-005, AT-006, AT-025 |
| P6 Editing and selection | FR-002, FR-003, FR-004, FR-008, FR-013, RULE-001, RULE-002 | AC-002, AC-003, AC-004, AC-007, AC-008, AC-014, AC-015 | AT-002, AT-003, AT-004, AT-019, AT-020, AT-024, AT-028, UT-003, AT-010 |
| P7 Profile and gallery | BR-001, FR-001, FR-005, FR-006, FR-007, FR-013, RULE-003, RULE-005, NFR-004 | AC-001, AC-005, AC-006, AC-008, AC-019 | AT-001, AT-007, AT-008, AT-009, AT-011, AT-022, AT-023, REG-001, MAN-003 |
| P8 Links and guest pages | BR-002, FR-009, FR-014, RULE-006 | AC-010, AC-011 | AT-013, AT-014, MAN-001 |
| P9 Share cards | FR-009, FR-010, FR-011, NFR-005 | AC-010, AC-012, AC-020 | AT-016, AT-017, AT-027, IT-007, IT-021, UT-006, REG-003, MAN-002 |

## 4. Files and modules

Paths are relative to the repository root. New names indicate proposed modules. Each row inherits the requirement, criterion and test IDs of its packages in §3.

| Packages | Existing files or directories to change | Additions and responsibility |
|---|---|---|
| P1 | `lexicon/social/craftsky/`, `appview/cmd/lexgen/`, `docs/adr/` | New `appview/internal/collections/` for pure rules. New project collection record and ADR after capacity proof. Generate types and embedded schema through repository tooling. |
| P2 | `appview/internal/app/deps.go`, `internal/index`, `internal/ingestion`, `internal/sourcevalidation` under AppView, `docker-compose.yml`, `render.yaml` | Add collection indexer, paired migrations, `appview/queries/collections/` and feature sqlc config following `sqlc.guestvisibility.yaml`. Register ingestion, validation, backfill and Tap filters. |
| P3 | `appview/internal/{api,pdscommands,pdseffects,ownerlifecycle,accountdeletion}`, `lexicon/social/craftsky/authFull.json`, `AGENTS.md` | New collection command adapter, quota reservation and revision checks. Extend scoped consent and deletion registry only after ADR and rule change. |
| P4 | `appview/internal/api/{project_targets.go,profile_pin_store.go,report_store.go}` as precedents, `appview/internal/routes/{routes.go,policy.go,routes_public_pages.go,diagnostic_manifest.json}` | New `collection_store.go`, handlers and `routes_collections.go`. Batch reads, owner selection, report subject, guest visibility, moderation and diagnostics. Preserve pin semantics. |
| P5 | `appview/internal/{pdscommands,scheduledposts,api}`, especially `publication_processor.go`, `store_queries.go` and `tombstone.go` | Private publication intent and target outcome queries, accepted-result handoff, retry service and cleanup. |
| P6–P9 | `app/lib/projects/{data,providers,widgets}`, `app/lib/feed/{widgets/post_composer_sheet.dart,pages/post_thread_page.dart}`, `app/lib/profile/pages/profile_page.dart` | New `app/lib/collections/{data,models,providers,pages,widgets,sharing}/` and localisations. Reuse project picker, actions, profile slivers and share-card infrastructure. |
| P6–P9 | `web-client/src/lib/api/{types.ts,client.ts,public-client.ts,public-path.ts,public-report-path.ts}`, `lib/server/auth/routes.ts`, `routes/api/appview/[...path]/+server.ts` under web src | Typed member and anonymous clients, exact proxy paths, guest reporting and SSR. Add `lib/features/collections/` and compose into `social/{Profile,Thread,MemberPost,ShareCardDialog}.svelte` and `composer/{ComposerWorkspace,ProjectPicker,ProjectEditor}.svelte`. |
| P8–P9 | `app/lib/router/{router.dart,route_locations.dart}`, `app/lib/shared/{browsing/guest_session.dart,sharing/record_links.dart}`, `web-client/src/routes/profiles/[handleOrDid]/` | Add typed destination, strict external parsing, guest recovery and nested web page. Reuse existing QR, export and crop utilities where suitable. |

## 5. Services, interfaces and data flow

### 5.1. Domain and record budget (P1)

Propose `social.craftsky.project.collection` keyed by TID. Owner comes from repository DID. No change to feed.post or project updates. Use an ordered array of at most 200 objects and permit zero in the schema for later empty collections. Require at least one eligible item at first-party creation. Reject blank names, enforce 50/500 graphemes, emoji-safe byte limits per [ADR 019](../../adr/019-text-input-lexicon-limits.md), safe existing description link parsing and unique make identity. Titles need not be unique.

Proposed public fields are name, optional description, createdAt, profile position, items and optional cover. Each item identifies one make plus an optional photo choice by source update and blob CID. Cover identifies an included make and source photo with integer focal coordinates from 0 to 10000 on each axis. Automatic cover follows the first eligible tile. Persist no signed URLs, derived media or viewer decisions. Do not pin the make to a post revision. Use typed DID, ATURI, RecordKey and CID boundaries and verify that the referenced blob still belongs to the exact post and make.

Before freezing the ADR, encode maximum-size fixtures using the actual repository encoding and test provider round trips. Compare full DID-based AT URIs with owner-relative record keys for make and source references. Prefer full URIs if the full supported envelope fits. Otherwise propose owner-relative keys in the ADR, reconstructing the canonical AT URI from repository DID and the fixed post collection. Measure both normal and longest **supported** keys, maximum Unicode bytes, 200 distinct overrides and a cover. Record byte counts, supported identifier domain and provider limits. Never silently narrow valid projects, truncate data or lower 200. Stop for a schema decision if neither encoding fits. Use the project lexicon skill and ADR workflow before editing any schema. Regenerate with `just lexgen` and verify `just lexgen-check`.

Proposed pure boundary, independent of HTTP and SQL:

```text
ValidateEdit(owner, priorRevision, orderedChoices, resolvedFacts) → validated changes or field errors
ResolveTile(viewerEligibleMake, eligibleHistory, choice) → tile or unavailable
```

Compare against the current authoritative base. Reject duplicate updates of one make, other owners, non-projects and new media-free additions. Preserve an unchanged unavailable member, count its slot, allow moving or removing it and validate every changed photo separately. Removal ends retention. Validate the saved revision before applying any difference. Retain safe unknown extension fields on supported edits.

### 5.2. Projection and reads (P2, P4)

- Add collection headers keyed by canonical URI with owner, rkey, current CID, profile position, metadata and cover choice. Store ordered entries keyed by (collection URI, ordinal), indexed by (owner, make URI, collection URI). Keep unresolved references independent of a post foreign key. Enforce structural uniqueness for accepted content. Malformed external entries must never confer access or multiply tiles.
- Register one indexer in the existing dispatcher. Apply accepted writes and Tap events through the shared ingestion path. Replace header and children transactionally. Use existing source revision and deletion checks, never CID lexical order. Replaying old events must not resurrect deletes. Test empty rebuild, duplicate deliveries, late roots and surviving updates. Preserve valid excess records. Reconcile after filter enablement and backfill.
- Resolve through project membership and current-project projections by owner plus make identity. Batch load eligible historical choices, current media and maker details. Check policy for the collection, account, current destination and source update independently. Do not require the original post to survive. Default to current first eligible photo, newest eligible historical photo, then eligible video thumbnail. Mark video tiles. A lost choice falls back within its make. A lost cover falls back to the first eligible tile. Never substitute a photo by old array position.
- Filter before counts, cover, Part of, paging and preview metadata. Exclude a viewer-empty result from visitor surfaces. Keep retained entries with safe status in the owner editor only. Use bounded keyset reads with opaque scope-bound cursors carrying collection revision and ordinal. Restart a changed traversal rather than merging incompatible pages. Order profiles by position then canonical URI in stable byte order. Batch summary reads and paginate externally oversized lists. Check query counts and plans for 1 and 200 items.
- Add a canonical collection report subject, resolve the precise DID/rkey, snapshot only permitted information, integrate guest proxy, member submission, moderator lookup and collection hold. Re-evaluate on fresh reads and after policy changes. No feed insertion, automatic notifications about curation, indexing in search or edits to project content.

### 5.3. Mutations (P3)

Use AppView command adapters over the append and addressed command services. Bind operation key, owner generation and intent to the request. Use a stable record key per create attempt. Load the authoritative record, require strict expected CID for edits and deletion, and use existing conditional writes and reconciliation. A timeout is an unknown result. Recover the same operation before dispatching again. Preserve conflicts for user-assisted reapply. Never replace a whole record from stale projection data.

Serialise last-slot decisions per DID. Under the existing owner lifecycle protocol, atomically check current entitlement and reserve capacity in Postgres keyed by operation. Count distinct valid owned records plus unresolved creates not already counted. Reconcile accepted but unprojected writes and releases so no double counting or open slot appears during lag. Keep ambiguous reservations until verified, release confirmed failures and count empty records. No transaction held across remote I/O. Free allows three and Plus or Business twenty. Gate creation only. Third-party writes cannot be prevented. Once observed, count them exactly like records surviving downgrade.

For profile moves use spaced integer positions. Update the moved record between neighbours when possible. On ties or exhausted gaps, re-space affected records deterministically with checked bounds, per-record expected CIDs and recoverable sub-operations. On interruption reload actual order, show remaining work and retry against fresh bases. Item order changes are one conditional record replacement. Multi-collection checklist changes return per-destination results. Never roll back a successful sibling.

Deletion requires a narrow rule amendment, ADR and authenticated owner confirmation. Derive the exact record URI server-side, validate lifecycle and expected CID, permit only this NSID and return idempotent absence for an already removed target. Remove projections and pending actions for that target without touching posts or blobs. Register separately in permanent account deletion and protect other namespaces. No generic deletion endpoint.

### 5.4. Publication recovery (P5)

Persist selected destination identities in private owner-scoped command intent or scheduled payload before publication. Include selections in idempotency checks but exclude them from the public post. In the durable acceptance path associate the published make and operation with one recovery row per destination. Make handoff recoverable from the accepted journal before schedule cleanup, including a crash after remote acceptance. The existing publication tombstone alone cannot carry this work. Cancellations and unsuccessful publications create no memberships.

Process after acceptance through the same validated owner add operation. If the make is awaiting projection, defer resolution. Recheck owner generation, grants, membership, eligibility, target revision and capacity. A previously accepted addition consumes no extra slot. Give each target a stable child operation identity. Reconcile ambiguous results before retry and never re-add an intentionally removed item after a completed operation. Persist pending, succeeded, retryable or unavailable outcomes privately. A successful publication stays successful even if all additions fail. A missing grant requires owner recovery, never unattended impersonation.

Show outstanding work only to that owner on the published project across clients. Retry unresolved destinations alone. For full or deleted collections, allow resolving the stale selection and choosing another via existing project actions. Clear completed notices, retain minimal deduplication evidence for the existing command replay period and purge private state through owner lifecycle cleanup. No failure details in public DTOs or guest HTML.

### 5.5. Proposed HTTP contract (P3–P9)

All paths below follow `/v1`. Keep camelCase JSON, typed identifiers, existing mutation operation headers, error envelopes and rate classes. Register method and access policy, body limits, diagnostic manifest, web proxy and guest allowlists together. Use separate public response builders and ignore ambient member credentials on public reads.

| Surface | Contract |
|---|---|
| GET `/profiles/{handleOrDid}/collections`, `/collections/{did}/{rkey}` | Member summary pages and header with paged tiles. Mirror under `/public` with guest-safe DTOs. Canonical DID and rkey, creator, title, cover, visible count, description on detail, cursor. Tile includes make identity, current post address, thumbnail, dimensions, alt label, media type and safe warning state. |
| GET `/posts/{did}/{rkey}/collections` and public equivalent | Resolve update to make, then return only visible Part of links. Fetch in detail views only. |
| GET `/profiles/me/collection-options`, `/collections/{did}/{rkey}/editor` | Owner checklist, quota, expected revisions, selected memberships and bounded editor entries including unavailable flags. Keep private options separate from profile reads. |
| GET `/profiles/me/project-suggestions` and proposed `/profiles/me/collection-media` | Extend suggestions opt-in for craft filter, eligible video and compact tile fields. Page eligible source choices for an owned make. Keep ordinary link-picker defaults. |
| POST `/collections`, PUT or DELETE `/collections/{did}/{rkey}` | Create, replace editable fields or remove one confirmed target. Return authoritative revision on save. Bind expected CID through the mutation precondition, including for bodyless deletion. |
| POST `/profiles/me/collection-moves`, `/profiles/me/collection-memberships` | Move relative to stable neighbours or apply explicit target changes for one make. Validate bases and return per-target outcomes. |
| Existing project creation and schedule commands | Optional selected destination keys for new makes only. Return publication result independently from additions. Updates follow the make automatically. |
| GET `/profiles/me/collection-recovery`, POST `/profiles/me/collection-recovery/{id}/retry` or `/resolve` | Owner-only lookup by published make and actions on pending targets. Reject foreign or retired operations. |
| POST `/collections/{did}/{rkey}/reports` plus existing guest report mechanism | Resolve precise collection target and enforce existing report controls. |
| POST `/collections/{did}/{rkey}/card-preview` | Owner-only resolution of up to four permitted image references and attribution. Revalidate before delivery. Render locally with existing card tools. No persistent image export or public rendering API. |

## 6. State, providers, controllers and dependency injection

**Go.** Assemble collection read store, command service and publication recovery in `appview/internal/app/deps.go`. Inject narrow interfaces for projection reads, current entitlement, authoritative record access, command dispatch, clock and operation IDs. Keep HTTP parsing and response mapping in api. Keep validation independent of pgx. Use existing owner fencing, avoiding recursive lock acquisition in scheduled finalisation. Use generated sqlc queries with transaction-scoped stores. Wire the indexer and recovery processor into existing startup and cancellation paths.

**Flutter.** Follow [project repository wiring](../../../app/lib/projects/providers/project_repository_provider.dart) and [audience-aware lists](../../../app/lib/projects/providers/user_projects_provider.dart). Proposed generated Riverpod graph:

```text
dioProvider → collectionApiClientProvider → collectionRepositoryProvider
browsingContextProvider + repository → profileCollectionsProvider(did, audience)
                                    → collectionGalleryProvider(did, rkey, audience)
                                    → projectCollectionsProvider(post, audience)
owner session + repository → collectionEditorProvider(owner, key or creation session)
                           → collectionMembershipsProvider(owner, make)
                           → collectionRecoveryProvider(owner, make)
editor or gallery selection → collectionCardProvider(owner, key, revision)
```

Use keep-alive Provider instances only for stateless transport and repository adapters. Implement paged lists, editor and mutation state as generated AsyncNotifier families, simple read snapshots as FutureProvider families and transient card choices as auto-disposed Notifier state. Use ContentReadGuard before and after awaits, guest read routing, locale and language dependencies where applicable. Preserve dirty edits on conflict. Invalidate affected profile, gallery, membership, Part of and recovery families only after confirmed results. Drop sensitive state on account or audience changes. Guard image completion and final file handoff independently. Regenerate Riverpod, DTO and typed routes with the pinned SDK.

**Web.** Add collection types to the existing API layer and keep request data scoped to the server load or signed-in session. Build the nested profile route with `+page.server.ts`, `+page.ts` and `+page.svelte` following neighbouring profile routes. Use request-scoped loading for guest HTML and metadata. Keep editor base revision, dirty selections, order and pending actions in a page-local controller. Abort or discard stale requests on navigation, account change and visibility invalidation. Refresh matching derived views after mutations. Never reuse owner HTML or cached preview bytes across audiences.

## 7. UI, routes and sharing

- **P6.** Add CollectionEditor, ProjectMultiPicker, PhotoChooser and CoverCrop controls on both clients. Separate draft selection from committed data. Allow cancel before first save without creating a public record. Surface limits, duplicate names, safe description links, flags and retry. Add Add to collections on own projects with preselection, and an optional Collections selector on new-project composition. Restore private selections for scheduled editing. Do not prompt for membership on updates. Both clients show the owner-only recovery panel on the published project.
- **P7.** Insert CollectionStrip below profile information before tabs. Title the covers, provide owner create and reorder actions, omit empty visitor strips. Show collection title, description, linked maker, share, reporting and permitted owner actions. Place Part of only on project detail. Use compact eligible media, safe alt labels and a video play indicator. Open the current project route and preserve scroll on return.
- **P7.** Use deterministic shortest-column placement from intrinsic dimensions, ties to the first column in reading direction. Two columns on phones and more with available width. Retain original item order in focus and semantics. Compute positions for at most 200 lightweight entries, lazy-load images and reserve their aspect ratios. Recompute on resize without losing the visible anchor. Use server-rendered ordered links and usable fallback grid before web enhancement. Verify crop and reading order across clients. Offer explicit move earlier/later and accessible focal controls alongside dragging.
- **P8.** Share `https://app.craftsky.social/profiles/{did}/collections/{rkey}`. Use one canonical builder per client. Add typed CollectionRoute and strict parsing for external links, guest session allowlist, sign-in return and existing in-app link handling. Validate the exact segment count, DID and key. Current platform associations cover the prefix. Verify actual startup and resume on both OSes. Public page metadata uses fresh guest-safe reads even when the maker is signed in. Restricted pages get safe sign-in metadata. Reuse no-store policy.
- **P9.** Reuse Flutter project/profile sharing and web ShareCardDialog patterns, existing qr_flutter and qrcode dependencies. Default to up to four eligible tiles. Allow replacement and reorder for one export only. Compose adaptive 1–4 photo layouts at 4:5 and 9:16 with maker identity, handle, avatar fallback, title, branding and QR quiet zone. Use existing file delivery or web download fallback. Explain exported visibility when guest access is disabled. Check active DID, revision, source eligibility and current selection again before handoff. Discard changed renders and refresh preview. Clean up local temporary artifacts. Sharing the URL stays available to eligible guests and members.

## 8. Error, loading, empty and edge states

| Case | Handling | Requirements | Tests |
|---|---|---|---|
| Lost image or viewer-empty result | Resolve by identity and fall back within the make. Hide visitor-empty galleries. Keep owner flags, URL, quota and unrelated editing. | FR-007, FR-013, RULE-003, RULE-006 | UT-002, AT-011, AT-024, IT-005 |
| Conflict or uncertain response | Preserve local work, reconcile operation, show reload and reapply. Never display success based on a timeout. | NFR-003 | AT-021, IT-012, IT-013 |
| Full or deleted publication target | Show published status and private recovery. Retry only applicable targets. | FR-004 | AT-005, AT-006, AT-025 |
| Stale session, consent or export | Discard unsafe results. Recover missing grants as the original owner. No file handoff on mismatch. | FR-010, NFR-005 | AT-017, AT-027, IT-014, IT-021 |
| Slow page or network loss | Distinct skeleton, truly empty, retry and load-more states. Retain permitted same-audience content only while safe. Announce errors. | NFR-004 | AT-022, AT-023 |
| Operational failure | Use existing classified diagnostics with bounded outcome, latency and operation reference. Separate publish, membership, lag, conflict and export. No tokens, raw text, media, destinations or private payloads. | NFR-005 | IT-015 |

## 9. Test implementation plan

Each package starts red. Run the smallest listed case, implement enough to pass and refactor before broadening. §3 lists the complete case set per row. TD references point to the test specification fixtures.

| Order | Initial test and proposed target | Setup and expected first failure |
|---|---|---|
| P1 | UT-005, `appview/internal/collections/membership_test.go`, then IT-017 and IT-010 | TD-002, TD-003. Two updates of one make incorrectly pass as distinct. Exercise retention on authoritative snapshots and measure the complete record before freezing schema. Finish database-backed IT-017 in P3. |
| P2 | IT-009, `appview/internal/index/collection_test.go` | TD-004. Reverse replay cannot yet reconstruct orders, missing roots and deletions. Add isolated Postgres, migration, generation and provider round-trip checks. |
| P3 | IT-002, `appview/internal/api/collection_commands_test.go` and pdscommands integration suites | TD-003, TD-004. Race two final creates using a barrier. Record every fake PDS operation, inject delayed responses and compare disposable repository snapshots for deletion. |
| P4 | IT-005, `appview/internal/api/collection_reads_test.go`, routes and observability suites | TD-001, TD-005. Public reads cannot yet isolate hidden choices. Adapt publicReadFixture, assert canary absence, count queries, check cursors and moderation targets. |
| P5 | IT-003, `appview/internal/scheduledposts/collection_recovery_test.go` and immediate publish tests | TD-004. Inject process boundaries and replay with deterministic clock. Outstanding work is initially lost after schedule cleanup. |
| P6 | AT-002, `app/test/collections/` repository, provider and editor tests, `web-client/tests/authenticated-collections.spec.ts` | TD-001–TD-004. Fake HTTP responses, override providers, race revisions and assert no write on cancel. Exercise three entry points and recovery on both clients. |
| P7 | AT-001, Flutter profile and gallery widgets, web component and authenticated Playwright tests | TD-001, TD-002. Missing strip and profile ordering. Compare positions, semantic order, exact destinations and fallback controls at phone and desktop widths. |
| P8 | AT-013, Flutter router and guest integration suites, web `public-pages.spec.ts` and proposed `guest-collections.spec.ts` | TD-001, TD-005. Nested link initially falls outside guest routing. Inspect raw SSR HTML, proxy permissions and external delivery separately. |
| P9 | UT-006 and IT-007, Flutter raster and web canvas tests, both device journeys | TD-005. Decode exported bytes, verify landmarks and QR destination. Delay export while switching accounts. Finish MAN cases with actual OS, camera and accessibility evidence. |

## 10. Sequencing and guardrails

1. Run P1 pure checks and capacity experiment. Record the schema, ordering, deletion and rollout decisions before enabling real writes. Run code generation and drift checks. Do not publish as part of development.
2. Build P2 projections, P3 commands and P4 reads. Add down/up migration checks on disposable databases, route policies and diagnostic inventory checks. Prove P5 recovery before connecting the composer. Run cross-layer tests again once dependent routes exist.
3. Build P6–P9 as paired mobile and web journeys. Check existing feed chronology, pinning, sharing, publishing, account isolation and permanent deletion. No new search category, collaboration, standalone cover upload or automatic feed post.
4. Before release, validate the Blueprint and review filter changes. Prepare compatible readers, migrations, Tap ingestion and reconciliation before enabling authoring. Publish and verify schema and permission-set changes only under separate authorisation. Account for provider cache delay and refreshed grants. Verify old sessions, real consent recovery, signed links, worker recovery and guest previews. Follow the repository release runbook for exact-tag deployment. No infrastructure or release action is authorised here.
5. If rollout fails, suspend new authoring and preserve published records and private pending work. Reconcile accepted attempts before resuming. Keep reads and ingestion compatible with existing records. Never use destructive rollback or quota enforcement to clean repositories.

## 11. Risks and open questions

| ID | Gate | Resolution |
|---|---|---|
| CPQ-001 | Before schema freeze | IT-010 must prove the 200-item envelope. Document actual bounds, reference encoding, profile position range and tie order. No reduction of the product limit without a decision. |
| CPQ-002 | Before owner deletion implementation | Record the narrow exception in AGENTS.md and ADR. Confirm that deletion authority cannot be extended to arbitrary records. |
| CPQ-003 | Before enabling publication | Prove recovery across accepted remote writes, cleanup, lost grants and lifecycle changes. Verify acknowledgement and projection lag cannot open an extra creation slot. |
| CPQ-004 | Before release | Provider, Tap, OS link, card delivery and accessibility evidence remains external to local test passes. Track each platform separately. |

No product question blocks starting local test design execution. Proposed names, relative key encoding and position spacing are implementation decisions subject to the above checks.

## 12. Handoff to TDD builder

Use `04-coding-plan.md` and record execution in `05-implementation-plan.md`. After implementation approval, create UT-005 as `TestValidateEditRejectsDuplicateMake` and run from the repository root:

```sh
(cd appview && go test ./internal/collections -run '^TestValidateEditRejectsDuplicateMake$' -count=1)
```

The package and test are proposed. Establish a failing assertion for two update URIs resolving to one make before adding the rule. Pair with an independent second collection that may contain that make.

For broader checks use `just test` against the local Compose database, `just lexgen-check`, the feature sqlc generation check and `just web-check`. In `app/` use the pinned FVM SDK to regenerate code, run analysis and run the repository Flutter test recipes through FVM with the checkout's native setup. Run critical and guest integration suites on iOS and Android. From `web-client/` run `npm run test:e2e:guest` and `npm run test:e2e:app`. Record failures, fixes, evidence type and remaining gaps by test ID. Do not equate mock passing results with provider or device evidence.
