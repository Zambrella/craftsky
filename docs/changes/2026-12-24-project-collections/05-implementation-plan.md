# TDD implementation plan — Collections

## Inputs
[Requirements](01-requirements.md) · [Tests](02-acceptance-tests.md) · [Review](03-document-review.md) · [Plan](04-coding-plan.md)

## Implementation rules
One focused failure, minimal change, rerun and record evidence per case. No deployment or provider mutations.

## Test order
| Step | ID | Requirements | Criteria | Behaviour | Status |
|---|---|---|---|---|---|
| 1 | UT-005 | RULE-002 | AC-015 | Distinct membership | Passed |
| 2 | UT-004 | RULE-001 | AC-014 | Unicode and links (ASM-002) | Partial |
| 3 | IT-010 | NFR-001 | AC-016 | Worst-case capacity | Partial |
| 4 | IT-009 | NFR-001, RULE-005 | AC-016 | Repository rebuild | Partial |
| 5 | IT-016 | RULE-006, NFR-001 | AC-011, AC-016 | External records | Partial |
| 6 | IT-020 | NFR-001 | AC-016 | Tied order | Partial |
| 7 | IT-001 | FR-002, RULE-002 | AC-002, AC-015 | Mutation boundary | Partial |
| 8 | IT-002 | RULE-004 | AC-009 | Entitlements | Partial |
| 9 | IT-008 | FR-012, NFR-005 | AC-013 | Deletion boundary | Partial |
| 10 | IT-012 | NFR-003 | AC-018 | Ambiguous save (EC-005) | Partial |
| 11 | IT-013 | NFR-003 | AC-018 | Interrupted profile order | Not run |
| 12 | IT-014 | NFR-005 | AC-020 | Owner and consent | Partial |
| 13 | IT-017 | FR-013, RULE-002, NFR-003 | AC-008, AC-015, AC-018 | Prior revision | Partial |
| 14 | IT-019 | RULE-004, NFR-001 | AC-009, AC-016 | Equal treatment | Partial |
| 15 | REG-004 | FR-012, NFR-005 | AC-013 | Account lifecycle | Partial |
| 16 | AT-012 | RULE-004 | AC-009 | Downgrade without losing work | Partial |
| 17 | AT-018 | FR-012, NFR-005 | AC-013 | Delete only the collection | Partial |
| 18 | AT-021 | NFR-003 | AC-018 | Resolve a concurrent edit | Partial |
| 19 | AT-026 | RULE-004, NFR-001 | AC-009, AC-016 | Honour externally created collections | Partial |
| 20 | UT-001 | FR-007 | AC-006 | Automatic selection (ASM-001) | Passed |
| 21 | UT-002 | FR-007 | AC-006 | Image identity (EC-001) | Passed |
| 22 | UT-007 | NFR-002 | AC-017 | Sparse pages | Passed |
| 23 | IT-005 | FR-013, RULE-003, RULE-006 | AC-008, AC-011 | Viewer isolation (EC-002) | Partial |
| 24 | IT-006 | FR-009, RULE-006 | AC-011 | Policy matrix | Partial |
| 25 | IT-011 | NFR-002 | AC-017 | Read cost | Not run |
| 26 | IT-015 | NFR-005 | AC-020 | Diagnostic sinks | Not run |
| 27 | AT-015 | FR-009, FR-014, RULE-006 | AC-011 | Report a collection | Partial |
| 28 | IT-003 | FR-004, NFR-003 | AC-004 | Write sequence | Partial |
| 29 | IT-004 | FR-004, NFR-003 | AC-004 | Scheduled publishing (ASM-004) | Partial |
| 30 | IT-018 | FR-004, NFR-003 | AC-004 | Restart boundaries | Partial |
| 31 | REG-002 | FR-004, RULE-005 | AC-004, AC-006 | Existing publishing | Partial |
| 32 | AT-005 | FR-004, NFR-003 | AC-004 | Recover a partial publication | Partial |
| 33 | AT-006 | FR-004, NFR-003 | AC-004 | Handle a changed target (EC-003) | Partial |
| 34 | AT-025 | FR-004, NFR-003 | AC-004 | Recover after scheduled publication | Not run |
| 35 | AT-002 | FR-002, RULE-002 | AC-002 | Preview before publishing | Partial |
| 36 | AT-003 | FR-002, RULE-002 | AC-002 | Edit a published collection | Not run |
| 37 | AT-004 | FR-003 | AC-003 | Organise from a project | Partial |
| 38 | AT-019 | RULE-001 | AC-014 | Enter collection details | Partial |
| 39 | AT-020 | RULE-002 | AC-015 | Reach the project limit | Partial |
| 40 | AT-024 | FR-013, RULE-002 | AC-008, AC-015 | Edit around an unavailable project | Partial |
| 41 | AT-028 | FR-002, FR-003, FR-004, RULE-002 | AC-002, AC-003, AC-004, AC-015 | Add a video from each entry point | Not run |
| 42 | UT-003 | FR-008 | AC-007 | Cover crop | Partial |
| 43 | AT-010 | FR-008 | AC-007 | Position a cover | Partial |
| 44 | AT-001 | BR-001, FR-001 | AC-001 | Arrange a profile | Partial |
| 45 | AT-007 | FR-005, FR-006 | AC-005 | Browse the gallery and return | Partial |
| 46 | AT-008 | FR-005, FR-006 | AC-005 | Follow the whole project | Partial |
| 47 | AT-009 | FR-007, RULE-005 | AC-006 | Keep a favourite photograph | Partial |
| 48 | AT-011 | FR-013, RULE-003 | AC-008 | Restore an empty collection | Partial |
| 49 | AT-022 | NFR-004 | AC-019 | Recover without destructive changes (EC-005) | Not run |
| 50 | AT-023 | NFR-004 | AC-019 | Operate without dragging | Not run |
| 51 | REG-001 | BR-001, FR-006 | AC-001, AC-005 | Profile and feed | Partial |
| 52 | MAN-003 | NFR-004 | AC-019 | Assistive technology | Not run |
| 53 | AT-013 | BR-002, FR-009 | AC-010 | Keep a shared link working | Partial |
| 54 | AT-014 | FR-009, FR-014, RULE-006 | AC-011 | Restrict guest viewing | Partial |
| 55 | MAN-001 | BR-002, FR-009 | AC-010 | Real link delivery | Not run |
| 56 | AT-016 | FR-010, FR-011 | AC-012 | Share a custom card | Partial |
| 57 | AT-017 | FR-010, FR-011 | AC-012 | Revalidate before export (EC-004) | Partial |
| 58 | AT-027 | FR-010, NFR-005 | AC-012, AC-020 | Protect an in-progress card export | Partial |
| 59 | IT-007 | FR-010, FR-011 | AC-012 | Validate real files | Partial |
| 60 | IT-021 | FR-010, NFR-005 | AC-012, AC-020 | Delayed rendering | Partial |
| 61 | UT-006 | FR-010, FR-011 | AC-012 | Card layout (ASM-003) | Partial |
| 62 | REG-003 | FR-009, FR-010 | AC-010, AC-012 | Existing sharing | Partial |
| 63 | MAN-002 | FR-010, FR-011 | AC-012 | Export legibility | Not run |

## Implementation steps

- UT-005 — go test ./internal/collections -run TestValidateEditRejectsDuplicateMake failed on duplicate snapshots, then passed with make identity and owner checks.
- UT-004 — Partial. Go TestCollectionText, Flutter record_text_limits_test and web limits.test failed on oversized input then passed. Editor safe-link wiring remains.
- IT-010 — Partial. TestCollectionCapacity measured 94687 and 905521 bytes for 32 and 2048 byte DIDs. Full URI exceeded a local 100000 byte regression budget. Relative TID keys used 68557 bytes and round-tripped. Synthetic CID padding only. Generated schema and provider verification pending. IT-017 pure checks moved forward per section 10 while awaiting the ADR prerequisite.
- IT-017 — Partial. TestRetainedEntry initially rejected editing around lost media. Focused and package tests passed after matching retained identities. Database revision fencing and media validation pending. IT-001 domain bounds next before persistence.
- IT-001 — Partial. TestSelectionBounds failed for zero on create and 201 on create and edit. Passed after guard changes. API integration pending. Independent media tests advanced before schema work.
- UT-001 — TestAutomaticMedia initially returned nothing. Passed for current, historical, video and unavailable states after ordered fallback.
- UT-002 — TestSelectedPhotoIdentity failed to retain the reordered historical photo. Passed after exact source and CID comparison and package rerun. Crop geometry advanced ahead of schema work.
- UT-003 — Partial. Focal offset failed at 6250 then passed on both clients. Visual crop and reorder pending. Returning to P1 codec and P2 ingestion.
- IT-009 — Partial. TestCollectionBeforePosts failed unsupported collection then passed with schema registration. TestCollectionReplay failed missing table then passed on disposable PostgreSQL for duplicate, delete, stale update and recreation. Generated 200-photo fixture passed at 28759 CBOR and 31808 JSON bytes. Auth and deletion registry suites passed after updating grants and preserving required deletion tail. Full replay across actual provider pending.
- IT-016 — Partial. TestCollectionExternalReferences already passed for foreign keys and duplicate makes under generated schema and semantic rules. Cross-make media checks and excess visibility pending.
- IT-020 — Partial. TestCollectionTiedOrder returned b then a for reverse insertion. Ordering by position and canonical URI passed both directions with real Postgres. Client checks pending.
- IT-002 — Partial. TestFinalSlot initially granted two last slots. Five runs passed with a transaction lock and in-flight accounting. Dispatch integration pending.
- IT-008 — Partial. TestDeleteCollectionBoundary returned 404 before implementation, then passed for owner, foreign DID, wrong path and wildcard precondition. Route and suspension inventory tests pass. No live deletes. Moved viewer checks before remaining command tests to reuse the same media eligibility policy.
- IT-005 — Partial. TestCollectionGuestIsolation failed on absent owner result then passed for owner, restricted guest and owner against real migrated Postgres. SSR checks pending. Returning to mutation paths.
- IT-012 — Partial. TestCollectionCreateCommand initially returned 404. Invalid empty and absent projects now fail before dispatch. Fake ambiguous create yields 202 with quota guard. Real lost-response replay still pending.
- IT-006 — Partial. Guest exclusion and empty visibility tests pass. Route suite passes. Full moderation matrix outstanding.
- AT-013 — Partial. Public web path and Flutter guest routing initially rejected collection URLs. Focused tests pass after mapping both audiences. Svelte check passes for SSR and owner editor. OS delivery unverified.
- AT-004 — Partial. Project membership guest fixture failed with no contains flag then passed against the eligible make. Both clients now offer owner checklists and creation from a selected project. Manual multi-save and conflict checks outstanding.
- UT-006 — Partial. Web and Flutter layout tests initially failed on missing helpers then passed for one to four images at both sizes. Web rejects changed revision, missing tile and foreign owner. Device raster, file and QR verification outstanding. Collection hide failed on the old SQL constraint then passed under migration 159.

## Local verification and remaining work

The notes above record intermediate runs. This section supersedes earlier pending notes where later tests ran. Partial means that a related assertion ran with a narrower fixture or audience. It does not establish the entire scenario. Not run means that the specified journey or measurement still needs a dedicated run. Several cases share a fixture and were verified together, without an individual failing test for every row.

- **Identity and projection** (UT-001–005, UT-007, IT-009–010, IT-016–017, IT-020, AT-008–010, AT-020, AT-024). Generated Go types round-trip a 200-project record including photo choices and a cover. The sparse-page test traverses the remaining 156 items in order and rejects a changed revision. Postgres exercises filtering before cover and count selection. Clients use focal coordinates and existing rich-text renderers. Full mixed-history, external rebuild, unavailable-entry editing and malicious link journeys remain open.
- **Writes and lifecycle** (IT-001–002, IT-008, IT-012–014, IT-019, REG-004, AT-001, AT-012, AT-018, AT-021, AT-026). The quota race, accepted write before projection, projected record deduplication, downgrade, revision tombstone and dispatch authorization passed against local Postgres. Replaying an accepted create after removing its image first returned 400. Passing terminal retries through the command service restored the recorded result. Conditional deletion tests use a command double. Real consent loss, interrupted ordering, cross-client conflicts, external excess records and scoped provider deletion remain unverified.
- **Publication** (IT-003–004, IT-018, REG-002, AT-004–006, AT-025). Private targets are queued in acceptance transactions. TestPublicationTargetsSurviveReplay and TestCollectionPublicationIndependentTargets exercise replay and one successful addition alongside a missing target without repeating the successful write. Scheduled finalization and lifecycle tests ran. Real interrupted provider writes, worker restarts, account switching and scheduled recovery through the clients remain open.
- **Presentation and safety** (IT-005–006, IT-011, IT-015, REG-001, AT-002–003, AT-007, AT-011, AT-013–015, AT-019, AT-022–023, AT-028). Guest visibility, hidden collections, guest moderation case creation, membership, owner controls and routing have focused coverage. The owner web fixture previews and saves a project, then opens the gallery. Guest Playwright covers metadata, profile navigation and opening a project. The original guest regression suite caught an extra browser profile request. Server-rendered summaries now seed the strip. The full visibility matrix, diagnostic canaries, screen readers and 200-project cost measurements remain open. Detail clients currently follow remaining pages eagerly. The server resolves media for the collection before slicing visible results.
- **Export** (UT-006, IT-007, IT-021, REG-003, AT-016–017, AT-027). Web and Flutter layout tests exercise one to four images and both sizes. Closing a web preview during image loading originally allowed a stale result. The browser test now checks dismissal, reopening, actual PNG dimensions at 1080 × 1350 and 1080 × 1920, and blocked download after a changed maker response. It uses intercepted API and photo responses. It does not exercise a live account switch, native sharing, QR scanning or third-party caches.

## Checks and release boundary

- AppView passed the host Go package suite with database checks separately targeted at a disposable Postgres instance. Lexicon generation and drift checks ran. The feature SQL was generated with sqlc. No production migrations were applied.
- Flutter passed 170 focused tests with the pinned SDK and analysis of changed sources. No full mobile suite or signed-device verification. New collection copy is currently English. Local draft restoration of collection selections still needs coverage.
- Web passed Svelte checks, lint, 790 unit tests, production build, all 224 guest Playwright checks across four browser configurations and the authenticated Collections Playwright fixture. The complete authenticated browser suite was not run.
- MAN-001–003 require real external links on cold start and resume, export legibility, QR delivery, assistive technology and keyboard checks. Verify isolated PDS interoperability, grants, Tap filters and backfill before enabling writes. No provider mutation, Lexicon publication or deployment was performed.

## Review corrections

[Implementation review](06-implementation-review.md) records the correction cycles. The later runs here supplement the earlier evidence.

- IT-016, UT-007. Added external field and shifting visibility tests. Original cursor logic skipped a make when an earlier item disappeared. The new cursor binds the ordered sequence, audience, collection and revision. Editing preserves unknown fields using make and photo identities.
- AT-010. Missing exact photo tests failed on both clients before implementation. Previews now match the published fallback without borrowing a stale crop.
- IT-005. An empty guest page disclosed a hidden identifier via a continuation token. The new database test covers visitor suppression and owner pagination.
- IT-012, AT-021. The browser initially offered no same-request retry. Flutter and Playwright now simulate an uncertain result, compare both request bodies and keys and exercise conflict reload. The fixtures do not represent simultaneous live clients.

## Composer consistency, 27 December 2026

AT-002 and AT-019 remain partial. Flutter now uses the shared modal route, branded inputs, keyboard-aware form action and destructive confirmation. The editor and shared form tests passed (17 tests), including counter updates, keyboard dismissal without saving, preview and retry. Analysis passed and the running iPhone simulator accepted a hot reload. The editor was not visually inspected on a device.

The web editor uses the shared composer styles, record fields and confirmation dialog. The authenticated browser fixture verified required and optional fields, counters, the disabled empty save action and preview at 375 × 667 before saving at desktop size. Web checks, lint, build and 791 unit tests passed.

Both editors ask before discarding changes to collection details, ordered projects, tile photos or cover settings. Flutter widget tests covered Back, keeping a description edit, discarding from preview and exiting after reverting a name. The authenticated web test covered Escape, Cancel, reverting project selection and staying on the page after a browser reload warning.

The Projects row now opens the shared composer detail screen for selection, ordering and photo choices. Flutter widget tests verified that Back and Done retain selections without writing. The web fixture checked Escape, browser Back, focus restoration, search submission, Done and the 375 × 667 layout. The existing scheduled knitting project browser test also passed with the shared detail components.

The picker now shows each project once, with selected projects in collection order above the remaining suggestions in publication order, newest first. Flutter and web tests at 375 logical pixels wide covered craft filtering, selection, ordering, photo options and deselection. The Flutter test also verified that clearing a search restores selected projects in order.

### Project photo selection, 27 December 2026

The revised picker supersedes the manual cover and crop UI in FR-008, AC-007 and AC-019 for now. Owners tap Choose photo and select a thumbnail in the grid. The first visible project's displayed image supplies the cover. Existing manual settings remain in the record and the controls are hidden. Flutter and web tests checked switching photos at phone width. AppView tests checked reordering, hidden projects and preserved settings.
