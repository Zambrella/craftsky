# Implementation Review: PDS write indexing

## Verdict

Status: Changes required  
Reviewer: Codex  
Date: 18 December 2026  
Risk level: High

## Summary

The [execution record](05-implementation-plan.md#review-and-correction-cycles-410) now includes all nine corrections from IR-015 through IR-023. The previous IR-012–014 examples also have passing local regressions. The review found no further reproducible blocker in the exercised backend paths. The coordinated release remains on hold for IR-007.

## Open finding

**IR-007 · Release evidence.** Partial scenarios cover only the variants listed in the execution record. Complete the outstanding producer and privacy matrix, cross-client shared session, previous-binary and stale-worker rehearsal, fault and throughput budgets, live PDS and relay checks and test Sentry export and alerts. Keep MAN-001–003 pending until observed. The new receipt check adds content hashing to live intake, so include it in the throughput rehearsal.

## Third pass · historical findings

Paths are relative to appview/internal. The [third correction cycle](05-implementation-plan.md#third-review-follow-up) supersedes the statuses in this table.

| ID | Severity | Area | Finding | References | Required action |
|---|---|---|---|---|---|
| IR-012 | Critical | Independent recovery | A lost-response group with one pending member and a blocked sibling can monopolise recovery across owners. The query selects the oldest pending member with LIMIT 1. When the sibling cannot complete, the savepoint rolls back the first member and its scheduling changes. The next poll selects the same group. Ordinary workers exclude the other held groups. Continuous due accepted work also prevents this query from running. | FR-007, FR-008, IT-007, IT-021 · ingestion/workers.go:60–68, ingestion/write_index.go:195–215, 281–292, 479–540 | Give live recovery bounded independent capacity and reserve attempts with durable backoff outside the group savepoint. Queue two lost saves for different owners. Block the older one, restart, drain and assert the second publishes atomically while the first stays hidden. Repeat with accepted work continuously due. |
| IR-013 | Critical | Later independent edits | After live recovery the command deliberately remains ambiguous. Its guard still matches any later occurrence of the planned CID or deletion while accepted_revision is null. For example, publish the pair at R1, edit one member at R2, then restore its original bytes at R3 without touching its sibling. The ordinary worker excludes R3. Recovery cannot use R1 because the changed source is now R3, and the sibling at R1 fails the R3 completeness test. The reader remains at R2. The guard also lacks the generation constraint used by recovery. | FR-004, FR-005, FR-007, IT-010, IT-015, IT-021 · ingestion/write_index.go:237–247, 317–337, 479–540, ingestion/store.go:683–690, 993–1001 | Bound the hold to its owner generation and occurrence. Persist that the group was safely published independently of command acceptance. Extend LostProfile with R1 → R2 → R3 before client retry, then repeat across reactivation. Assert fresh reads and no invented acceptance. Preserve protection for a genuinely incomplete pair. |
| IR-014 | Important | Duplicate live creates | When repairing an existing source, ReconcileSource stores present records as update. A matching live create compares equal because the source is historical. Promotion sets live=true but leaves action=update. On redelivery both inputs are live, so the same create conflicts, marks ordering uncertain and blocks projection jobs. The current historical post test starts with create on both sides. | FR-003, FR-004, IT-004, IT-005 · ingestion/reconciliation.go:105–113, ingestion/store.go:125–136, 204–219, 332–345, 461–480, ingestion/post_notifications.go:65–79, index/post_notification_projection_test.go:312–329 | Preserve the proven live action consistently with source identity while retaining strict conflict detection for genuinely inconsistent live events. Repair an existing tombstone to present, then deliver the matching create twice with distinct delivery IDs before draining. Require authoritative ordering, no unnecessary repair and one eligible notification and push. |
| IR-007 | Important | Release evidence | The execution record still marks partial and manual cases open. | IT-016–017, IT-025, MAN-001–003 · 05-implementation-plan.md | Complete the remaining producer, privacy, cross-client, operational, live relay and Sentry checks before cutover. |

### Second review findings · historical

The following table records the previous examples. The third pass supersedes their status. AlreadyDeleted and UnchangedProfile cover IR-008. LostProfile and SupersededLostProfile cover IR-009 for a single group through first publication. AbsentLike, HistoricalPostThenLive and signed repair cover the IR-010 examples. GenerationRetention covers IR-011. These tests do not close the full acceptance scenarios.

| ID | Severity | Area | Finding | References | Required Action |
|---|---|---|---|---|---|
| IR-008 | Critical | Read after deletion | An externally deleted post can still be visible in AppView. When the owner sends a fresh keyed delete, RecordNotFound on a prepared command calls accept without staging a tombstone. Apply returns ready for zero steps. The endpoint returns 204 and keyed replay never corrects the stale post while Tap is offline. Fresh all-matching compound saves also bypass projection through acceptRecords. | FR-002, FR-008, IT-016, IT-023 · api/post_delete_commands.go:70–88, pdscommands/addressed_command_service.go:300–305 and 660–667, pdscommands/compound_command_service.go:241–249 and 415–430, ingestion/write_index.go:42–71 | Verify absence at a stable head and reconcile the authoritative state with ordering and owner checks before success. Cover post and business deletes, an unchanged profile with stale reads, and recreation during verification. Avoid synthetic dispatches and live receipts. |
| IR-009 | Critical | Compound recovery | A lost response can leave a dispatch ambiguous with no acceptance timestamp. The group guard holds matching source jobs even after both live members arrive. Only accepted steps get an application deadline, the verifier requires acceptance and repair respects the hold. Without a client retry, the prior pair can remain visible indefinitely. If one member has since changed, even a retry can return unresolved because allMatch is false. | FR-004, FR-007, FR-008, IT-007, IT-021 · ingestion/write_index.go:232–247, 277–282 and 311–329, ingestion/write_verification.go:32–35, pdscommands/compound_command_service.go:241–252 and 314, coding plan §5 | Give held groups a durable read-only recovery path independent of replay. Reconcile a coherent current pair from complete evidence, including a superseding external member. Preserve unknown command status where original acceptance is unproven. Never publish an arbitrary half on timeout. |
| IR-010 | Important | Historical notifications | A recent historical like can activate the set and create a pending push. ReconcileSet marks its event non-live, but applyInteractionSetChanges invokes notification activation without passing origin. The push deadline uses author time, so a recent backfill passes the cutoff. A later matching live event takes the duplicate path. Simply suppressing historical activation would lose that live effect. | FR-003, RULE-003, AC-003, IT-004 · ingestion/write_index.go:110, ingestion/store.go:202–211, index/transactional_projectors.go:100–168, notifications/set_transition.go:18–32, notifications/service.go:158–187 | Separate aggregate state from live notification eligibility. Test a recent historical-only like with an eligible subscription, then matching live proof twice. Require no fresh historical alert and one eligible live effect. Repeat for replies and mentions. |
| IR-011 | Important | Retention | An applied write missing its receipt can survive an owner generation change indefinitely. The verification claim requires the original active generation. The application worker only cancels unapplied work, and compaction excludes the remaining verification deadline. The observation queue can therefore report a permanently growing age. | FR-005, FR-006, IT-015, IT-025 · ingestion/write_verification.go:32–35, ingestion/write_index.go:277–296 and 339–341, pdscommands/store.go:342–369 | Close obsolete verification work under a lifecycle fence with an explicit cancellation basis. Preserve evidence and distinguish cancellation from a receipt. Test departure and reactivation after application but before observation, through retention expiry. |
| IR-007 | Important | Release evidence | The execution record has 13 passed, 27 partial and three pending manual cases. Partial coverage establishes only the recorded variants. | IT-016–017, IT-025, MAN-001–003 · 05-implementation-plan.md | Finish the producer and privacy matrix, cross-client session, previous-binary rehearsal, load budgets, live PDS and relay checks and test Sentry export and alerts before cutover. |

## Requirement And Test Traceability

The [execution record](05-implementation-plan.md) maps the original fixes to the [acceptance scenarios](02-acceptance-tests.md). IR-001 now covers signed repair, existing leases and both arrival orders during a known save. IR-002 covers present and absent sets. IR-003 checks current projection tokens. IR-004 separates the verification deadline from projection readiness. IR-005 moves scheduled application outside the guards. IR-006 buffers committed telemetry through rollback. The new findings cover different inputs and lifecycle states. No new UI, Lexicon or public route was identified.

### Original findings from 17 December

This table preserves the original review cited by the execution record. The open list above supersedes its status.

| ID | Severity | Area | Finding | References | Required Action |
|---|---|---|---|---|---|
| IR-001 | Critical | Related records | The ordinary worker excludes a held compound write. Repository repair independently claims a pending or blocked source through the snapshot revision and projects it alone. A matching profile or link delivered first can therefore become visible before its sibling. The inline claim also lacks a check for another command's hold. | FR-001, FR-008, IT-021, AT-002 · ingestion/store.go:672, ingestion/repository_repair.go:152–158 and 297–315, ingestion/write_index.go:127–131 and 258–269 | Enforce the group hold across all claim paths and recheck before publishing. Allow the owning group to apply atomically. Preserve newer changes and immediate safety restrictions. Race repair and an existing lease against each half of a save. |
| IR-002 | Critical | Relationship visibility | A fresh request with an existing matching PDS record or no remaining removal targets accepts without a step. Application returns ready for an empty plan. For example, an external block already present at the PDS can still be missing locally after a successful block response. | FR-005, FR-008, IT-009, IT-016 · pdscommands/set_command_service.go:209–213 and 259–300, ingestion/write_index.go:40–68, coding plan § producer inventory | Reconcile the authoritative set and aggregate restrictions before success. Test existing block and absent unlike with stale local state and Tap paused. Assert no remote mutation, invented receipt, or duplicate effect. |
| IR-003 | Important | Readiness | Application accepts a completed job by URI and projection kind alone. The source token check during projection never runs for an already completed job. A mismatched historical completion can certify the wrong source if intake leaves that job intact. | FR-002, IT-017, IT-025 · ingestion/write_index.go:127–151, ingestion/store.go:936–987, db/pds_write_indexing_migration_test.go | Require completion for the authoritative source token and generation, or prove supersession. Seed mismatched completed and pending jobs through upgrade and replay the same source. Verify repair or a pending response until current completion. |
| IR-004 | Important | Verification and recovery | The due query requires applied_at. An accepted write blocked for over an hour cannot receive its due check. A permanently denied job also fails the complete-only test and keeps scheduling application every five seconds. | FR-006, AC-009, IT-011, IT-012 · ingestion/write_verification.go:31–35, ingestion/write_index.go:139–165 and 221–253, ingestion/store.go:1063 | Schedule verification from acceptance independently of readiness. Keep a verified but blocked write unavailable. Handle permanent denial explicitly without perpetual application retries. Exercise 59:59 and 60:00 with the core job blocked across restart. |
| IR-005 | Important | Scheduled publication | The scheduled append runs inside WithGuardedCommands. Its already-fenced path omits the interactive deferral, so Result can run local projection while the remote effect guard is held. This extends the guard through local work and defeats the planned lock boundary. | RULE-001, IT-022, coding plan step “After the remote guard exits” · scheduledposts/publication_processor.go:300–398, pdscommands/append_command_service.go:134–196, pdscommands/store.go:984–1026 | Persist acceptance under the guard, leave it before application, then revalidate the publication lease and owner before finalization. Test paused application with concurrent revocation and restart without a session. |
| IR-006 | Important | Sentry accuracy | A nil projection error records success even for blocked or permanently denied outcomes. A sibling can then roll back the savepoint. Readiness timing is emitted before the outer transaction commits, so a failed commit can report a ready write. | NFR-002, IT-018, IT-019, IT-024 · ingestion/write_index.go:133–168, ingestion/store.go:1002–1063, pdscommands/store.go:984–1026 | Separate attempt outcomes from committed readiness. Emit committed milestones after transaction success. Capture blocked, rolled back, failed commit and successful retry with a recording sink. Assert one readiness sample and verify protected-value canaries. |
| IR-007 | Important | Acceptance evidence | The execution record leaves 27 cases partial and three manual cases pending. Client doubles cannot establish a shared session or independent viewer visibility. The one-release upgrade and operational budgets remain unproven. | FR-008, NFR-001, AC-012, IT-016–017, IT-025, MAN-001–003 · 05-implementation-plan.md | Complete the producer and privacy matrix, cross-client journeys, previous-binary and stale-worker rehearsal, load and fault budgets, live evidence and alert checks. Record per-case results and retain external checks as pending until observed. |

## UI polish recommendation

No UI change is needed for these backend findings.

## Review history

The following entries preserve the failure hypotheses that drove each regression. The execution record above reports their outcomes.

## Fourth pass · candidate regressions

The third review examples have targeted passing fixtures in the execution record. Two additional cases warrant tests before sign-off.

- IR-015 · FR-005, IT-015, IT-023. WriteIndex.Apply checks replay generation through accepted steps. A no-dispatch observation has no steps. Check the result after departure and reactivation.
- IR-016 · FR-007, IT-007, IT-021. The ordinary worker excludes held groups. The live recovery query selects only pending jobs, so expired processing leases may leave a complete pair with no eligible worker. Test both jobs leased and abandoned across restart.

## Fifth pass · retention

IR-015 and IR-016 reproduced and passed after correction. IR-017 · FR-005, FR-006, IT-015, IT-025. Permanent denial stops application retries. Check whether a subsequent generation change leaves verification permanently pending because the cancellation query only selects applied steps.

## Sixth pass · verification evidence

IR-017 now passes. IR-018 · FR-006, IT-011, IT-012. Test syntactically plausible but undecodable head CIDs and over-limit response bodies. Neither should settle a verification.

## Seventh pass · compound reads

IR-019 · FR-001, FR-008, IT-021. A profile save can include a member already changed externally while Tap is offline. The remote dispatch omits the unchanged member. Verify the follower sees both values on success, including after a lost response, without sending a redundant write or fabricating receipt evidence.

## Eighth pass · full AppView suite

- IR-020 · IT-025, FR-008. The persistence boundary test still expects the original step columns. The migration 73 round-trip test must unwind migration 153 before removing its parent and restore dependencies in order.
- IR-021 · IT-015, IT-025, FR-005. The terminal inventory lacks verification leases. Command steps now have an unbounded child relation. Both direct step deletion and deletion through a command must first drain observations under the existing row limit.

## Ninth pass · recorded observation bound

IR-022 · FR-006, IT-020. Verification stores the time and reason but drops the head revision. Check both the accepted and observed revisions through a late matching receipt.

## Tenth pass · conflicting receipt

IR-023 · FR-003, IT-020. Deliver an older event with the right URI, revision and claimed CID but different bytes before the genuine echo. Check that it cannot confirm the command or disturb the newer read.

## Final local review · 18 December

IR-015–023 were reproduced and corrected. The [verification record](05-implementation-plan.md#verification-after-corrections) distinguishes the full suite from checks repeated after the last two edits. No additional implementation correction emerged from the final local pass. IR-007 remains the release decision. The current checklist has 13 passed scenarios, 27 with partial evidence and three pending manual runs. Partial evidence does not establish a defect.
