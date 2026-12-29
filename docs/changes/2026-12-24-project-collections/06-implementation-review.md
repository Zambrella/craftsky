# Implementation Review: Collections

## Verdict
Status: Changes required

Reviewer: Codex, 24 December 2026. High risk.

## Summary
Local review of the implementation following b03ac94f1. The first pass found data preservation and visibility changes that existing happy-path fixtures missed.

## Findings
| ID | Severity | Area | Finding | References | Required action |
|---|---|---|---|---|---|
| IR-001 | Critical | Writes | Editing through collection_commands.go reserializes a typed subset, losing external extensions on retained entries. | NFR-001, IT-016 | Merge owned fields by make identity, retaining unknown values. |
| IR-002 | Important | Paging | collection_reads.go offsets can skip or repeat makes if moderation changes visibility without a new collection CID. | RULE-006, UT-007 | Bind continuation to visible order and audience. |
| IR-003 | Important | Editors | A lost cover source falls back to another photo on the same make with stale coordinates. Both editors disagree with the published first eligible tile. | FR-008, AT-010 | Require an exact cover match before applying the crop. |
| IR-004 | Important | Evidence | Live grants, lifecycle interruption, device delivery and manual accessibility are unproven. | IT-014, IT-018, MAN-001–003 | Keep release gated on independent evidence. |

## Requirement and test traceability
See the per-case matrix in 05-implementation-plan.md. Partial rows are narrower than the approved journeys.

## Test evidence
Prior local results are recorded in 05. Repeat focused checks after corrections.

## Risk review
Failure recovery, client parity and audience separation reviewed on the collection paths. This is a focused local review. Full file-by-file coverage of the surrounding application and provider behavior remains unverified.

## UI polish recommendation
Keep fallback crops centered and identify a missing selection explicitly.

## Handoff back to TDD builder
Reproduce IR-001–003 with focused tests and repeat the review.

## Second review

- IR-005, important, RULE-006 and IT-005. Guest summary pagination exposed a hidden record key and position when every row was excluded. Reproduced with 22 empty records. Require visible lookahead.
- IR-006, important, NFR-003 and IT-012. An uncertain save allowed draft changes and a fresh operation key. Keep the same intent and key through retry.
- IR-007, important, AT-021. Conflict copy suggested reopening without invalidating the stale mobile provider. Provide an explicit discard and reload action on both clients.

## Correction results and final focused review

| Finding | Outcome | Regression evidence |
|---|---|---|
| IR-001 | Fixed | TestCollectionPreserveExtensions checks unknown large integers, reordered item metadata and clearing known description fields. |
| IR-002 | Fixed | TestCollectionPagesChangedVisibility failed when a visible item disappeared. Continuation now rejects a changed ordered make set, audience, identity or revision. |
| IR-003 | Fixed | Both editors distinguish an exact eligible photo from automatic fallback. The missing source loses its crop, while saved identity survives unrelated edits. Flutter cover and web model tests passed. |
| IR-004 | Open release evidence | Neither local fixtures nor simulated conflicts establish live PDS, Tap, operating-system or assistive-technology behaviour. |
| IR-005 | Fixed | TestCollectionHiddenProfileHasNoCursor first returned an encoded hidden URI. The handler now looks ahead to a visible result before emitting a cursor. |
| IR-006 | Fixed within an open editor | Flutter editor_test.dart and authenticated-collections.spec.ts compared the request body and operation key on the original and retried writes. Closing the editor or terminating the client is outside these tests. |
| IR-007 | Fixed | Both clients offered explicit discard and reload after a simulated conflict. Reapplying changes remains a manual edit against the refreshed version. |

The failure pass checked that a changed selection cannot silently reuse a previous continuation. The client pass compared owner retries and stale cover previews. The visibility pass checked guest suppression versus owner access. No further defect was identified in the corrected paths. These passes do not establish exhaustive acceptance.

The latest focused Flutter run passed ten tests and static analysis. Web checks included 791 unit tests, four guest projects, the authenticated editor and card test, static checks, lint and a production build. The owner scenario was rerun after the retry change. Tests use fixture API responses.

Before release, finish IR-004 and the partial cases in 05, including diagnostic sink checks, cost measurements with long histories and real account transitions. Sparse profiles can require scanning several batches. The clients still fetch gallery pages eagerly.

The disposable disk-backed database rerun was interrupted during slow migrations. A complete rerun on a fresh RAM-backed PostgreSQL instance passed, including the 22-record fixture. The guest received neither rows nor a cursor. The owner received 20 then two distinct records without a trailing cursor. Both temporary databases were removed.

## December 29 follow-up

- The Flutter project composer retains destinations through draft restoration, dirty checks and immediate video publication. Membership loading failures expose a retry on both clients.
- Previously dispatched creation commands can reconcile after a project disappears. Prepared commands still check eligibility. Publication retries use the original operation and CID after transient failures. The sixth failed attempt exposes owner recovery when the database is writable.
- Profile membership lookups for visitors use the indexed make reference. The compact gallery returns one display image per eligible make and retains unavailable placeholders for the owner. The owner editor requests historical choices separately. Existing cursor reads remain supported.
- Web arrangement loads the remaining pages before accepting a move. Report success uses the shared confirmation. Failed reports retain the form.
- The product decisions in FR-002, FR-008, FR-010 and FR-011 supersede the earlier manual cover, export warning and QR proposals. The record format stays unchanged.

Local tests do not establish live PDS interoperability, production grant availability or physical device delivery.
