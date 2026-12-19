# TDD execution · PDS write indexing

[Requirements](01-requirements.md) · [Tests](02-acceptance-tests.md) · [Review](03-document-review.md) · [Coding plan](04-coding-plan.md)

Use one red, green and refactor loop per behaviour. First establish a failing follower read without Tap. Preserve a single release. Record external checks separately.

## Test order

| Step | Case | Requirements | Criteria | State |
|---|---|---|---|---|
| 1 | IT-001 | BR-001, FR-002, RULE-002 | AC-001 | Partial · post and project reads, edit, reply count and history |
| 2 | REG-001 | BR-001, FR-002 | AC-001 | Partial · conditional edits and fresh follower detail |
| 3 | UT-001 | FR-001, RULE-001 | AC-002 | Passed · typed action, owner, key, CID, revision, batch, refusal and timeout |
| 4 | IT-002 | FR-001, RULE-001 | AC-002 | Partial · lost response and fallback removal |
| 5 | IT-020 | FR-006, RULE-005, RULE-007 | AC-009 | Partial · backfill then repeated live |
| 6 | UT-002 | FR-004, RULE-004, RULE-006 | AC-004 | Passed · repeated CID sequence, conflict and tombstone |
| 7 | UT-003 | FR-004, FR-007, RULE-004 | AC-008 | Partial · independent source and delivery IDs |
| 8 | AT-002 | FR-001, FR-008, RULE-001 | AC-002 | Passed · reader interleaving, signed-in and guest, rejected replacement |
| 9 | IT-003 | FR-008, RULE-001 | AC-002 | Partial · profiles and referenced link replacement |
| 10 | IT-021 | FR-008, FR-001, RULE-001 | AC-002 | Partial · profile first, link first, signed repair, leased worker and interrupted pair recovery, recovery without replay and superseding edits |
| 11 | IT-007 | FR-002, RULE-001, RULE-007 | AC-005 | Partial · lost append and compound responses including worker recovery |
| 12 | IT-008 | FR-002, RULE-002 | AC-006 | Partial · recovery worker |
| 13 | IT-022 | FR-002, RULE-001, RULE-007 | AC-005 | Passed · expired lease, edit, removal and crash without proof |
| 14 | IT-023 | FR-002, RULE-002 | AC-006 | Partial · keyed 202, replay and stable absence for post and business profile deletes |
| 15 | AT-004 | FR-002, RULE-001, RULE-002, RULE-007 | AC-005, AC-006 | Partial · handler recovery without client runs |
| 16 | AT-007 | FR-002, RULE-002 | AC-006 | Partial · keyed 202 and recovery in AppView |
| 17 | IT-004 | FR-003, RULE-003, RULE-006 | AC-003 | Partial · both arrival orders and historical-to-live notification activation |
| 18 | IT-005 | FR-003, FR-007, RULE-005 | AC-003 | Passed · ACK boundary, redelivery and outstanding application |
| 19 | IT-006 | FR-004, RULE-004, RULE-006 | AC-004 | Partial · stale follow after restart |
| 20 | IT-010 | FR-004, FR-007, RULE-004, RULE-008 | AC-008 | Passed · create, two edits, delayed echoes, stale notification job and independent URI |
| 21 | REG-002 | FR-003, RULE-006 | AC-003 | Passed · one mention and one push after repeated job replay |
| 22 | REG-004 | FR-007, RULE-008 | AC-008 | Passed · concurrent backfill and live ACKs before projection |
| 23 | AT-003 | FR-003, RULE-006 | AC-003 | Partial · delayed edit mention, push and reply count |
| 24 | IT-009 | FR-005, RULE-003 | AC-007 | Partial · quarantine, existing block, pending unblock and absent like |
| 25 | IT-015 | FR-005, FR-007, RULE-008 | AC-011 | Partial · departed owner during recovery and verification cancellation through compaction |
| 26 | REG-003 | FR-005, RULE-003 | AC-007 | Passed · guest opt-out and held-image replay |
| 27 | AT-005 | FR-005, RULE-003 | AC-007 | Passed · old approval, replay, replacement approval and guest opt-out |
| 28 | UT-004 | FR-006, RULE-005, RULE-007 | AC-009 | Passed · different owner, equal revision, filtered record, backfill and supersession |
| 29 | IT-011 | FR-006, RULE-005, RULE-007 | AC-009 | Passed · restart, deadline including blocked and denied jobs, early read in flight and just-in-time echo |
| 30 | IT-012 | FR-006, RULE-005, RULE-007 | AC-009 | Partial · early hint and stable reads |
| 31 | IT-013 | FR-006, NFR-001, RULE-007 | AC-010 | Partial · concurrent owner checks, queued repair and provider cooldown |
| 32 | IT-014 | FR-006, RULE-007 | AC-010 | Passed · signed snapshot, intervening edit and removal, interrupted repair and retry |
| 33 | IT-018 | NFR-002 | AC-013 | Partial · commit failure, denial, blocked projection, retry and bounded labels |
| 34 | IT-019 | NFR-002 | AC-013 | Partial · serialized Sentry transport, sampling and independent signal gates |
| 35 | IT-024 | NFR-002 | AC-013 | Partial · order and interval labels |
| 36 | IT-016 | BR-002, FR-008, RULE-009 | AC-012 | Partial · scheduled, import, profile and interactive fixtures |
| 37 | AT-001 | BR-001, FR-002, RULE-002 | AC-001 | Partial · two-owner AppView journey |
| 38 | AT-006 | BR-002, FR-008, RULE-009 | AC-012 | Partial · scheduled and imported posts tested independently |
| 39 | IT-017 | BR-002, RULE-009 | AC-012 | Partial · schema round trip and rollback guard |
| 40 | IT-025 | BR-002, FR-008, RULE-009 | AC-012 | Partial · mismatched historical completion, stale lease revocation and expiry with outstanding receipt |
| 41 | MAN-001 | BR-001, FR-003, FR-007 | AC-001, AC-003 | Pending |
| 42 | MAN-002 | BR-002, RULE-009 | AC-012 | Pending |
| 43 | MAN-003 | NFR-002 | AC-013 | Pending |

## Execution

IT-001 reproduced a 404 after a 201 with one dispatch. The migrated integration fixture now reads the post through a separate follower before any echo. UT-001 rejected incomplete, foreign and mismatched results after validation was added. UT-002 caught JSON key-order sensitivity. IT-020 initially missed the live receipt. Focused Go checks passed after each fix.

- IT-008 and IT-023 reproduced missing recovery after an injected projector error. The worker now completes the stored write before keyed replay. The fixture asserts HTTP 202, Retry-After, one remote call and the follower read.
- IT-003 reproduced a successful profile response with zero of two changed steps applied. Both are now applied together in the happy path.
- IT-011 checks no targeted read at 59m59s, exactly one at 60m, separate verification evidence and a subsequent real live echo. The test injects the network result.
- IT-018 checks a positive metric stage and rejects arbitrary canary values. Live Sentry delivery and trace export remain unverified.
- Existing client suites passed for the Flutter contract, operation controller and retry policy (22 tests) and the web API client and composer model (72 tests). These do not exercise deployed clients.

## Additional local evidence

The [API integration tests](../../../appview/internal/api/pds_write_indexing_integration_test.go) use a migrated PostgreSQL schema, deterministic PDS responses and the production command handlers. They exercise the transactional indexers with a test dispatcher.

- IT-002 and IT-007 caught a successful keyed replay followed by a missing post and a lost profile response with no applied steps. Recovery now checks the frozen plan against a stable head. A fallback removal proves absence separately from a write receipt.
- IT-004 and IT-021 caught a claimable early half of a profile write. The fixture releases the remote guard to model a lost request. With the actual guard held, the consumer waits for the owner fence. The happy path also asserts that ordinary projection runs outside the remote operation.
- IT-009 caught both a false 201 and a fabricated quarantine receipt after local validation failure. The keyed response now stays pending. The fixture also checks independent delivery IDs and source tokens.
- IT-012 and IT-013 cover later live activity, historical backfill and grouping of multiple deletions. The [verification tests](../../../appview/internal/ingestion/write_verification_test.go) exercise stable reads, moving heads, record identity and content mismatches, malformed commits, typed absence and an ambiguous HTTP 404.
- IT-016 checks that a pending OAuth profile cannot be made visible by the worker before activation. The fixture models the OAuth callback by inserting its projected CID in the activation transaction.
- IT-017 and IT-025 cover the [migration](../../../appview/internal/db/pds_write_indexing_migration_test.go) on a populated disposable schema. A previous worker lease was initially retained. The migration now revokes it while preserving an intentionally mismatched source and job. A separate test shows that rollback refuses to discard recovery evidence.
- IT-018, IT-019 and IT-024 have [recorder tests](../../../appview/internal/observability/metrics_test.go) for bounded dimensions, distinct queues, either arrival order, equal timestamps and missing timestamps. They exercise in-memory recording.

- IT-015 caught a cancelled projection replaying as success. The test changes the owner generation between local failure and worker recovery and checks the replay gate.
- UT-002 runs the full A1, B2, A3, duplicate, conflict, delete, stale and recreate sequence in [ordering tests](../../../appview/internal/ingestion/write_index_test.go). The [receipt tests](../../../appview/internal/pdscommands/write_receipt_test.go) exposed a malformed revision and an untyped delete accepted as evidence. Both are now rejected.
- IT-013 reproduced a second targeted read while a repair was already queued for the same DID. The verifier skips pending and active repairs for that DID. A pending repair for another owner leaves the due check eligible.

- IT-006 recreates the ingestion service after two local follow deletions. A delayed create with delivery ID 99 remains absent. The newer revision with delivery ID 4 restores the relationship. Stale and duplicate deliveries create no further jobs, and the aggregate remains visible once.

## Follow-up TDD evidence

- IT-001 checks the current URI and CID once on the follower’s timeline, author profile and search immediately after creation and two successive edits. The handler fixture uses the default content-language policy. AT-001 publishes a project, checks the matching profile tab, timeline and project search, then posts a reply from a second account and a linked update from the maker. The original time, reply count and history links survive two deliveries per record. The separate edit test uses an ordinary post. The combined Flutter and web journey remains open.
- AT-002 reproduced an original display name paired with a replacement link. A PostgreSQL query tracer runs the compound save between the two reads. The [authenticated profile](../../../appview/internal/api/profile_store.go) and [guest page](../../../appview/internal/api/public_pages_store.go) read these fields in one repeatable-read snapshot. The next request sees the complete new pair. A repository swap rejection leaves it unchanged.
- AT-005 submits a held image through the create handler and replaces it through external ingestion. Releasing the superseded scan and replaying its record expose neither image. After the replacement clears, only that image appears in detail, timeline, search and anonymous preview. A profile opt-out then blocks the preview. Scan outcomes are injected locally.
- AT-006 checks the real import reservation, accepted URI, original timestamp, provenance and keyed replay. The scheduled recovery fixture runs separately. A shared timeline across both producers remains open.

- IT-010 and REG-002 initially left both earlier edits waiting for verification. Only successful core projection of a newer revision for the same URI and active generation closes those checks. Matching live echoes still record their own delivery. The [API fixture](../../../appview/internal/api/pds_write_indexing_integration_test.go) resumes a stale auxiliary job and checks a separate, lower revision on a second URI through creation, edit and deletion. An edit adds a mention and the next edit retains it. Two forced notification retries leave one mention and one push.
- IT-005 combines a failed local projection followed by duplicate live intake with the socket disconnect and retry tests. REG-004 uses two local [WebSocket connections](../../../appview/internal/ingestion/consumer_integration_test.go) and checks durable rows at each ACK while projection is paused.
- IT-011 restarts the verifier around the one-hour deadline. IT-013 reproduced two workers checking the same repository and a 15-minute provider deadline ignored after five minutes. [Targeted verification](../../../appview/internal/ingestion/write_verification.go) now reserves a repository across workers and persists the longer cooldown. Load, global limits and provider-wide budgets still need evidence.
- IT-014 initially produced 101 synthetic receipts and left 107 delivery IDs on repaired sources. The [signed snapshot test](../../../appview/internal/ingestion/repository_repair_integration_test.go) checks both counts remain zero for repairs, preserves newer live state and verifies one projection per changed URI across retries.
- IT-022 caught finalization before local readiness. The [scheduled worker test](../../../appview/internal/scheduledposts/write_index_recovery_test.go) rebuilds the command service without session access after durable acceptance. It also tests an intervening edit, a tombstone and a lost result with no matching record. Each case issues one write. IT-025 checks that compaction at 24 hours keeps unresolved evidence and retains a tombstone after settlement.
- REG-003 extends the [guest opt-out](../../../appview/internal/ingestion/guest_visibility_integration_test.go) and [image replay](../../../appview/internal/ingestion/image_safety_replay_integration_test.go) suites. IT-019 checks serialized events from the SDK mock transport with traces and metrics independently enabled, zero sampling and protected canaries. Broken export and end-to-end business outcome parity remain open.

## Reproduction

Run these commands from the worktree root with the isolated Compose PostgreSQL and bootstrapped MinIO services available.

```sh
./scripts/appview-test focused ./internal/api ./internal/scheduledposts ./internal/db ./internal/ingestion ./internal/observability ./internal/pdscommands -run 'Test(PDSWriteIndexing|WriteIndex|WriteVerification|AcceptedVersionOrdering|WriteReceipt|RepositoryRepairVerifiedSnapshot|CommitBeforeAck|GuestVisibilityInitializes|ImageSafetyReplay|S3ObjectStoreAgainstMinIO)'
(cd app && fvm flutter test test/shared/api/pds_mutation_contract_test.dart test/shared/mutations/pds_record_operation_controller_test.dart test/shared/mutations/pds_record_operation_retry_test.dart)
(cd web-client && npm test -- src/lib/api/client.test.ts src/lib/features/composer/model.test.ts)
just docs-check
```

## Local validation

The complete Go package suites passed for API, indexing, commands, ingestion, observability, application wiring, authentication, scheduled posts, profile links, record JSON and Tap. Focused tests also covered migration 155 and the additional API journeys. Go vet passed for the changed core packages. The Flutter and web contract runs passed 22 and 72 tests respectively. These client runs use local doubles. They do not establish a shared end-to-end session.

## Release status

Keep one coordinated release. Partial means that only the listed cases have evidence. No production deployment, external PDS, live relay, Sentry export or device run is implied. The full cross-client fixture, complete producer and privacy matrix, sustained fault and load budgets, operational alerts and previous-binary rehearsal remain release gates. Review the initial three-second interactive application timeout, worker reservation intervals and verification backoff against measured budgets before release.

## Implementation review follow-up

The [review](06-implementation-review.md) records the pre-fix findings. The cases below extend the [AppView integration fixture](../../../appview/internal/api/pds_write_indexing_integration_test.go) unless linked separately.

| Finding and scenarios | Failure reproduced | Change and local evidence |
|---|---|---|
| IR-001 · IT-021, AT-002 | A pre-existing worker lease published an early profile. [Signed repair](../../../appview/internal/ingestion/repository_repair_integration_test.go) also published a snapshot create for a planned update, then refused to apply the accepted pair. | Claim and publication guards cover the ordinary worker, repair and competing commands. Snapshot presence compares by content while exact receipt matching retains the action. Tests read the old pair on link-first and profile-first delivery, interrupt between projections, recover offline and replay without another dispatch. |
| IR-002 · IT-009, IT-016 | The block endpoint returned 200 without an active aggregate. A queued Tap tombstone could leave it active after a 204 unblock. | A stable collection head and the affected local scope drive transactional reconciliation after the remote guard. Tests check existing block and like, pending unblock and absent unlike with zero writes and zero synthetic steps. |
| IR-003 · IT-025 | A completed job for another source token produced a follower 404 after recovery. | Application rebinds stale jobs to the current source and checks revision, ordering, generation and job token before readiness. The same follower read succeeds. |
| IR-004 · IT-011 | A denied projection had zero checks at one hour. | Blocked and denied fixtures restart between 59:59 and 60:00. Both verify exactly once and remain unapplied. Only retryable work retains an application deadline. |
| IR-005 · IT-022 | [Scheduled recovery](../../../appview/internal/scheduledposts/write_index_recovery_test.go) detected the remote or publishing guard inside projection. | Initial publication and restart use the journal outside both guards. Finalization checks the owner generation and lease. Unchanged, edited, removed and unproven cases passed. |
| IR-006 · IT-018, IT-024 | A deferred PostgreSQL constraint failed the commit while telemetry reported readiness. Denial also reported successful projection. | Buffer transaction-dependent signals through savepoints and the outer commit. A failed commit followed by two retries produces one ready sample, one successful projection and one PDS write. Blocked and denied outcomes do not report success. |
| IR-007 · release evidence | Local coverage does not exercise an external PDS, live relay, shared client session or test Sentry project. | Keep the remaining partial cases and MAN-001–003 open. No release approval follows from the local tests. |

### Verification after fixes

- Focused Go tests passed in api, ingestion, db, scheduledposts, pdscommands and observability with PostgreSQL 16 and private disposable MinIO. This included the migration and S3 object-store checks. Go vet passed for the five changed runtime packages.
- The race detector passed the new AppView, signed repair and scheduled recovery regressions. The broader 11-package run had nine top-level failures in four packages, all during schema cleanup with PostgreSQL SQLSTATE 53200. All nine passed when rerun with `go test -p 1`. The entire suite was not rerun serially.
- Flutter passed 22 contract tests and web passed 72. The documentation catalogue checks and git diff whitespace check passed. These are local results only.

## Second review follow-up

The second [review](06-implementation-review.md) identified four regressions. These local checks use migrated PostgreSQL and controlled PDS and stream inputs.

| Finding and scenarios | Failure reproduced | Change and local evidence |
|---|---|---|
| IR-008 · IT-016, IT-023, IT-021 | A fresh delete returned 204 while a post remained visible. | AlreadyDeleted covers posts and business profiles. A changing head preserves the serving row. Stable absence removes it before 204 and replay without dispatch or synthetic steps. UnchangedProfile reconciles a newer external profile before success. |
| IR-009 · IT-007, IT-021 | A lost compound response left both live records unpublished after restart until client replay. | LostProfile and SupersededLostProfile drain the worker without client intervention. A matching group or authoritative newer sibling allows atomic projection while the command outcome remains separate. |
| IR-010 · IT-004 | A historical like raised an alert. Signed snapshot repair also carried live eligibility across a changed record. | AbsentLike checks zero historical notifications and pushes, then one of each after repeated live proof. WriteIndexHistoricalPostThenLive covers replies and mentions. RepositoryRepairVerifiedSnapshotConvergesThroughDurableProjection checks changed snapshot content. |
| IR-011 · IT-015, IT-025 | A pending verification prevented compaction after departure and reactivation. | GenerationRetention checks cancellation under the owner lock, no fabricated receipt or verification and eventual compaction. |

The full ingestion, pdscommands, index, notifications and postpublication suites passed. Focused API, migration, scheduled recovery and observability checks passed. Go vet passed for api, index, ingestion, pdscommands and postpublication. Focused API, index and ingestion regressions passed with the race detector.

IR-007 remains open. These checks inspect local serving state and queued pushes. External PDS and relay delivery, cross-client journeys, Sentry delivery and the operational release rehearsal still need evidence. Keep partial cases and MAN-001–003 open.

## Third review follow-up

The third [review](06-implementation-review.md) led to the following local regression tests. The scenario totals above are unchanged.

| Finding and scenarios | Failure reproduced | Change and local evidence |
|---|---|---|
| IR-013 · IT-010, IT-015, IT-021 | LostProfile published the pair, then a second viewer saw knitting after a standalone edit restored quilting. | Successful live group publication records application atomically without accepting the command. Later acceptance rechecks readiness. The viewer sees both edits before client replay. LostProfileReactivation checks that an incomplete hold from a previous owner generation cannot block a new edit. |
| IR-012 · IT-007, IT-021 | IndependentLostProfiles left a second owner unpublished when the oldest group had a blocked sibling. | Each poll attempts one due accepted batch and one due live batch. The latter persists a five-second delay for matching pending members after rollback. The test checks both retry deadlines, restarts the worker, makes independent accepted work due on each poll and verifies that the blocked pair stays hidden while the other owner progresses. |
| IR-014 · IT-004, IT-005 | RepairedCreateRedelivery hit an ordering conflict on an identical second live create. The conflict handler also treated two affected jobs as a missing job. | Live promotion stores the proven action and matching fingerprint. Reconciliation retains an existing exact live action. Two delivery IDs before projection leave authoritative ordering and no repair. A subsequent conflicting action blocks the serving and auxiliary jobs and requests one repair. |

The [notification test](../../../appview/internal/index/post_notification_projection_test.go) separates eligible and deleted publication histories. The eligible repaired mention produces one notification and one queued push. The existing deletion rule in [publication facts](../../../appview/internal/postpublication/facts.go) keeps a deleted publication silent, including after repair. This refines the review’s suggested push assertion and preserves RULE-006.

IR-007 remains open. These tests use a local database and simulated PDS and Tap inputs. Live PDS, relay, cross-client, Sentry and operational checks remain outside this evidence.

A final IT-007 replay assertion caught two leftover application deadlines after a successful client retry. Stable observation now clears the provisional application timestamp when staging acceptance, so readiness checks run and clear both deadlines in the same flow.

Local verification passed against disposable PostgreSQL 16. Full Go suites covered ingestion, pdscommands, index, notifications and postpublication. Focused race checks covered API, index, ingestion and pdscommands. Go vet covered those four packages. After the replay correction the full pdscommands suite, focused API and pdscommands race checks and vet were repeated successfully. Documentation catalogue and whitespace checks passed.

## Review and correction cycles 4–10

The cases below extend the [write indexing integration suite](../../../appview/internal/api/pds_write_indexing_integration_test.go). All runs used a disposable PostgreSQL 16 instance, simulated remote writes and controlled delivery order.

| Finding and cases | Failure observed | Correction and evidence |
|---|---|---|
| IR-015 · IT-015, IT-023 | Both AlreadyDeleted variants replayed success after departure because the command had no dispatch steps. | Read the lifecycle from the command and use an activation generation when applicable. Post and business profile replays refuse the old generation after departure and reactivation. |
| IR-016 · IT-007, IT-021 | LostProfileExpiredLeases could not publish after both workers abandoned their leases. | Live recovery selects expired claims alongside pending jobs. The test preserves unexpired leases and checks both members at the deadline. |
| IR-017 · IT-015, IT-025 | DeniedRetention compacted zero commands after reactivation. The denied step had no application retry and never reached verification. | The verification sweep cancels obsolete work without a scheduled application. Retention expires with no network call or invented receipt. |
| IR-018 · IT-011, IT-012, UT-001 | An undecodable commit CID, malformed revision and an invalid suffix beyond the read limit could pass separate evidence checks. | [Verification tests](../../../appview/internal/ingestion/write_verification_test.go) and [command tests](../../../appview/internal/pdscommands/write_receipt_test.go) now require decodable heads, valid revisions and bounded complete responses. Updated fake repository heads accordingly. |
| IR-019 · IT-021 | MixedProfile returned 200 but showed the old display name alongside the new crafts in both the normal and lost-response cases. | Retain the complete profile result on recovery. Apply the unchanged sibling from the persisted result in the same transaction as changed records. Both variants verify a second viewer, one remote mutation per save and no synthetic dispatch for the sibling. |
| IR-020 · IT-025 | The full suite found an outdated exact column list and a dependency on steps during rollback of migration 73. | [Migration tests](../../../appview/internal/db/unified_pds_record_mutations_migration_test.go) check all current columns and unwind and restore migration 155 in dependency order. No migration change was needed. |
| IR-021 · IT-015, IT-025 | The terminal inventory omitted verification leases and the step cascade. A one-row budget removed all three observations through command deletion. | Register leases for existing terminal cleanup. [TerminalPDSObservationDrainBudget](../../../appview/internal/ownerlifecycle/terminal_inventory_integration_test.go) checks both command and direct step cleanup leave two observations after one row. |
| IR-022 · IT-020 | A matching targeted read retained no observation revision. | Retain the head bound for stable verification, supersession and verified snapshots. FollowerReadsBeforeTap checks a write at revision 4, verification at 5, historical delivery and a late exact live echo. |
| IR-023 · IT-020 | OrderedEdits confirmed a stale event carrying the correct claimed CID with a different body. | Recompute the content CID before correlating live records. The conflicting replay leaves receipt time empty, later genuine events confirm all three writes and the latest read remains unchanged. |

The client contract checks passed with 22 Flutter and 72 web tests. These use local doubles. IR-007 and the partial cases above remain open.

### Verification after corrections

The first full AppView run reported four failures in db and ownerlifecycle. After IR-020 and IR-021, `go test -p 4 -count=1 -timeout 20m ./...` passed all 55 packages with tests. That run began before the final observation-bound and content checks. After those edits, `go vet ./...`, the full ingestion suite and focused API and ingestion race tests passed. The earlier focused race run also passed across api, index, ingestion, pdscommands, ownerlifecycle, scheduledposts and db. All changed Go files passed the formatting check. The catalogue checks and `git diff --check` passed.
