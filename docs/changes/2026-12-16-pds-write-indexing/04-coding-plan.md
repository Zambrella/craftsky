# Coding plan · Indexing on PDS acceptance

17 December 2026 · High risk · Proposed implementation design · One coordinated release

## 1. Inputs

- [Requirements](01-requirements.md) including the evidence rules, six caller outcomes and single-cutover contract.
- [Acceptance tests](02-acceptance-tests.md) with 43 cases across 13 criteria.
- [Document review](03-document-review.md) approved with notes. DR-001 through DR-005 are resolved in the specification. This plan addresses GAP-001 and GAP-002. GAP-003 and GAP-004 require measurements and a release-pair rehearsal.
- [Current architecture](../../architecture.md), [Tap durability](../../tap-ingestion-durability-flow.md), [ADR 022](../../adr/022-published-post-editing.md), [ADR 030](../../adr/030-project-update-identity-and-post-links.md) and [diagnostic policy](../../development/logging-error-reporting.md).

## 2. Implementation strategy

The first eligible follower GET must work when the publish request returns ordinary success with Tap disconnected. Preserve PDS authority. Separate durable proof of remote acceptance from readiness of the local read model. Feed confirmed changes and stream inputs through the same transactional indexers. Let the request drive core projection immediately, with a worker able to finish after a crash. A delayed receipt never holds up a successful read.

Keep the existing command journal, owner fences, retained sources, projection jobs, repository repair and notification machinery. Introduce a durable link between a command step and its indexing outcome. Avoid a second set of domain writers or a queue that sorts stream events. Build in testable increments and enable all producers in the same release.

## 3. Affected areas and traceability

The work IDs below also identify the requirements and tests for the file and interface inventory. Each row inherits the specified acceptance criteria.

| Work | Change | Requirements | Criteria | Tests |
|---|---|---|---|---|
| W1 | Shared reads before completion | BR-001, FR-002, RULE-002 | AC-001 | IT-001, AT-001, REG-001, MAN-001 |
| W2 | Receipt validation and compound visibility | FR-001, FR-008, RULE-001 | AC-002 | UT-001, IT-002, IT-003, IT-021, AT-002 |
| W3 | Durable intake and one set of effects | FR-003, FR-007, RULE-003, RULE-005, RULE-006 | AC-003 | IT-004, IT-005, AT-003, REG-002, MAN-001 |
| W4 | Revision, deletion and stream isolation | FR-004, FR-007, RULE-004, RULE-006, RULE-008 | AC-004, AC-008 | UT-002, UT-003, IT-006, IT-010, REG-004 |
| W5 | Recoverable command outcomes | FR-002, RULE-001, RULE-002, RULE-007 | AC-005, AC-006 | AT-004, AT-007, IT-007, IT-008, IT-022, IT-023 |
| W6 | Visibility and lifecycle | FR-005, FR-007, RULE-003, RULE-008 | AC-007, AC-011 | AT-005, IT-009, IT-015, REG-003 |
| W7 | Receipt checks and bounded repair | FR-006, NFR-001, RULE-005, RULE-007 | AC-009, AC-010 | UT-004, IT-011, IT-012, IT-013, IT-014, IT-020 |
| W8 | Producer inventory and cutover | BR-002, FR-008, RULE-009 | AC-012 | AT-006, IT-016, IT-017, IT-025, MAN-002 |
| W9 | Sentry metrics, traces and alerts | NFR-002 | AC-013 | IT-018, IT-019, IT-024, MAN-003 |

## 4. Files and modules

Paths below are relative to `appview/internal/` unless otherwise specified. New names are proposals. Keep tests alongside the packages that own the behaviour.

| Work | Existing entry points | Planned work |
|---|---|---|
| W1, W2, W5 | `pdscommands/{store,state,retention,compaction_processor,pds_transport}.go`, `auth/pds_client_indigo.go` | Add command application status, write-result mapping and replay checks. Keep terminal command transitions intact. |
| W1–W4, W6 | `ingestion/{service,store,workers,post_publication,post_notifications}.go`, `index/{transactional_dispatcher,transactional_projectors}.go`, `postpublication/accepted_create.go` | Extract shared source decision and transaction-scoped projection. Add `ingestion/observation.go` and `ingestion/accepted_group.go`. |
| W2–W5, W7, W8 | Repository-root `appview/migrations/`, `appview/queries/`, generated database package | Next free migration pair (000148 if still free), sqlc queries for new evidence, leases and readiness. Preserve existing source/job constraints during conversion. |
| W3, W4, W6, W7 | `tap/consumer.go`, `ingestion/{reconciliation,repository_repair,repository_jobs,quarantine}.go`, `app/tap_repository.go` | Keep ACK ownership in Tap. Add `ingestion/write_verification.go` for read-only due work. Distinguish replay, historical intake and repair. |
| W1, W5, W7, W8 | `app/{deps,deps_tap,deps_pds,deps_scheduled}.go`, `appview/cmd/appview/main.go` | Compose projection and recovery dependencies once. Register a cancellable worker with the existing worker lifecycle. |
| W1, W2, W5, W6, W8 | Producers in §5, `api/{command_response,set_command_replay}.go`, Flutter and web files in §6 | Gate ordinary responses and stored replays. Preserve owner-bound retry identity and refresh actual shared state. |
| W9 | `observability/{metric_recorder,sentry,pds}.go`, existing observer interfaces and diagnostic tests | Add bounded measurements and transaction filtering. Update maintained diagnostic catalogue through its existing generator if symbols change. |
| W8, W9 | Repository-root `docs/architecture.md`, `docs/tap-ingestion-durability-flow.md`, `docs/operations/production-render.md` | At implementation time document the new durability boundary, monitoring and recovery drill. Refresh change evidence and generated indexes. |

## 5. Services, interfaces and data flow

### 5.1 Producer map · GAP-001

Freeze this inventory as table-driven integration fixtures before broadening the first vertical slice. For each entry record the actual route or worker, command kind, authorised operation, previous evidence, response and effect owner. Assert equality with the ten registered collections in `app/deps.go`. Exercise both clients wherever supported. Include unregistered writes only as negative scope checks.

| Producer and entry points | Evidence to capture | Completion and recovery |
|---|---|---|
| Post, project, reply, quote, update and integrated import creation · `api/post_create.go`, `pdscommands/append_command_service.go` | Frozen selected URI, actual create result and commit. The existing ApplyWrites then GetRecord sequence loses exact commit identity. Prefer receipt-capable dispatch and compare canonical content. | Preserve accepted publication facts, import source/operation and optional cross-post reservation once. Core post, references, counts, feed and search reads precede success. A retry cannot repeat an import or external share. |
| Scheduled and manual publishing · `scheduledposts/{publication_processor,publication_store,manual_publication,worker}.go`, `pdscommands/already_fenced_command_executor.go` | Same append evidence, frozen schedule and job identity. No expected event for creating a private schedule. | Preserve scoped execution. After the guarded operation exits, drive readiness before settling the publication job. Recover by command ID on lease expiry without a user retry. Never reupload or republish a confirmed result. |
| Post edit and existing authorised removal · `api/{post_edit,post_delete_commands}.go`, `pdscommands/addressed_command_service.go` | Preserve strict expected CID and write receipt. Extend receipt capture to applicable non-strict and removal paths. Bind deletion to the exact dispatched step. | Keep identity, original timestamp and reference policy. Retain deletion evidence. Replay checks the latest version before returning an eligible result. No new deletion authority. |
| Likes, reposts, follows and blocks · `api/{post_like_commands,post_repost_commands,follow,block_commands}.go`, `pdscommands/{set_command_service,authoritative_set_command}.go` | Record every actual create or removal in the winning plan, including multiple URIs for one logical edge. Single-record swap fallback uses verified observation when receipt metadata is unavailable. | Maintain `pds_set_sources` and aggregate membership. Change counts and effects on logical transitions only. A proven already-satisfied request reconciles existing state without inventing a dispatch or receipt deadline. Preserve block restrictions before returning. |
| Onboarding, CraftSky profile, shared Bluesky profile and links · `pdscommands/{onboarding_profile,compound_command_service,guest_visibility}.go`, `api/profile.go` | Capture each changed member of the accepted plan, including link removal. Keep observed unchanged records separate. | Apply profile lifecycle transitions and guest restrictions using existing participants. Resolve known groups as described below. Resume onboarding only under the correct owner/session lifecycle. |
| Business profile and events · `api/{business_profile,business_event}.go` | Addressed put/delete for profiles and existing events, append for new events. Preserve business eligibility and actual owner. | Use the same group readiness check. Re-evaluate dependent events after profile or image changes. Keep existing independent collection handling. |
| Owner-approved account deletion · `accountdeletion/pds_deleter.go`, `app/deps_account_deletion.go` | This dedicated worker uses delete calls and empty scans. Preserve terminal owner evidence and verified absence under the existing workflow. Never fabricate commit revisions. | Terminal restrictions take precedence immediately. Purge protected evidence under existing lifecycle rules, cancel obsolete checks and preserve safe denial on replay. Keep the existing worker's narrow collection allowlist and reauthentication. |
| Outside CraftSky and compatibility paths | Tap live, historical and identity events remain independent. Audit `pdseffects/{executor,guarded}.go` and direct handler fallback branches against production wiring. | Route any reachable supported mutation around the command services through the same acceptance contract. Exercise stub-only paths as test fixtures. Blobs, private data and the external Bluesky post itself create no CraftSky write expectation. |

### 5.2 Evidence and storage · W2–W5, W7

Use existing command, step and dispatch identities. Store the actual successful attempt and plan version, never the most recent failed swap. Keep indigo typed identifiers through the service boundary. Preserve the raw bounded JSON needed by validation and reuse canonical matching for equivalent encodings. Verify returned record identity against the exact submitted content using repository encoding where available. Re-read authoritatively on a mismatch. Never assume an HTTP success or JSON hash alone proves a specific CID.

- **Application group.** Add a row per accepted command needing local work, unique by command ID with accepted dispatch reference when present, owner generation, acceptance evidence kind/time, application state, due time, lease token/expiry, attempts and bounded reason. Keep readiness separate from terminal `pds_commands.state`. Store durable due work with acceptance, even if the caller disconnects.
- **Per-step evidence.** Key by command ID, winning plan version and ordinal. Persist URI, action, repository history context, nullable actual commit CID/revision, record CID where applicable, observation bound, application outcome/time, exact live receipt time and independent verification outcome/time. Derive the immutable body from the frozen step or validated record. Do not duplicate private command payloads. An observed no-op has no fabricated write step.
- **Tap-first evidence.** Retain a compact lookup of actual live deliveries by owner/history, URI, revision, effective action and nullable CID, with first durable intake time. Preserve the Tap fingerprint for delivery deduplication. Match both on intake and on acceptance under the same per-URI serialization so simultaneous transactions cannot miss each other. A stale event still contributes evidence. A historical delivery or synthetic repair cannot satisfy exact live matching.
- **Source and job identity.** Current `source_event_id` is positive and participates in lease checks. Introduce an internal source version token shared by source, job and expected-version checks. Backfill existing associations preserving stale-job mismatches. Make Tap ID optional for new non-stream sources and keep it for diagnostics only. Migrate every reader including quarantine, repair, accepted-create wakeups, notification jobs and transactional projectors together. Never mint a Tap envelope for a local write. Preserve the immutable wire fingerprint independently of content equality.
- **Indexes and retention.** Add indexed due scans for unfinished application and verification, unique step identities and bounded lookups for active URI dependencies. Use database leases with expiry and checked completion. Exclude unresolved groups, related dispatches and required evidence from ordinary command compaction. Keep minimal deletion/version protection after payload cleanup. Historical rows carry unknown provenance unless proved. No retrospective timer for completed legacy writes. Preserve pending pre-cutover commands and jobs.

### 5.3 Transaction boundaries · W1–W6

Proposed seam, with names illustrative. The command package owns the small interface. Wire an adapter in `app` to the ingestion service. Avoid an import cycle with `index`, which already imports `ingestion`.

```text
StageAccepted(tx, command, winningPlan, receiptOrObservation) → durable group
EnsureApplied(ctx, commandID) → ready | held | superseded | pending
ObserveTx(tx, validatedObservation) → decision and current source token
ProjectCurrentTx(tx, sourceToken, projector) → visibility, dependencies and effect work
```

1. **Before dispatch** persist intent, selected identity, exact plan and attempt. Use the same idempotency and compare-and-swap guards. Register affected compound URIs before dispatch so an early half can be recognised. Do not put an HTTP call inside a new database transaction.
2. **At acceptance** extend `completeDispatchAndCommand`, observed recovery and command-only completion paths. In one transaction retain actual evidence, stage local work and run existing acceptance hooks exactly once. Internal acceptance remains terminal for dispatch. If a callback or database commit fails after remote success, leave the prior durable attempt recoverable. When proof is uncertain, resolve with read-only evidence. Never redispatch a possibly completed create to fix local visibility.
3. **After the remote guard exits** the response boundary calls EnsureApplied immediately. A recovery worker uses the same routine. Lock owner states before post fences, then affected source and job rows in stable URI order, then recheck group claim, generation and current source. Keep lease acquisition short and separate. Do not reacquire an exclusive lifecycle fence while holding a scoped scheduled or OAuth guard. Use the existing lifecycle transition path for membership changes. Abort stale claims without applying effects.
4. **Project** by extracting the transaction-scoped core of `Store.project`, preserving eligibility, safety, dependency wakeup and `dispatcher.Project`. The ordinary worker retains lease validation. A synchronous caller coordinates with existing claims under the same source/job locks and invalidates superseded leases. Reuse completed current work. Commit related serving rows, counts, durable notification work and readiness together. Never wait for push delivery. A blocked dependency alone does not justify success unless a durable policy decision permits that response.
5. **Respond or recover** through the common readiness check before any stored success escapes, including `LookupCommand`, `Result`, replay short circuits, profile callbacks, set restoration, scheduled settlement and import/cross-post completion paths. Separate internal result access from caller-visible access. Revalidate owner and payload before replay. Use bounded request time. If the worker wins or storage is temporarily unavailable, re-read readiness or return pending. The durable worker remains responsible even without another request.

### 5.4 Ordering, relationships and effects · W2–W6

Keep `validateRecordEvent` and ACKs on the real Tap boundary. Move common validation below it. Carry origin explicitly through projection. A direct write, live event, historical event and verified snapshot have different evidence and notification eligibility. Replace the repair path's generated event as proof of delivery. Preserve actual ACK after durable intake, including conflicts and quarantined outcomes under existing policy.

Compare only trusted revisions in the same history for the same URI. Extend `selectSourceVersion` to distinguish write version from verified observation bound. Compare canonical record identity, action and CID for equal write revisions. Never use differing JSON formatting, arrival time, source token or a repository-wide high-water mark to pick a winner. Same evidence resumes unfinished work. Older observations cannot mutate current content. Conflicts or migration races trigger verification. A later verified snapshot protects against stale replay without rewriting original write identity. Recheck the token on every deferred completion, including scans.

For a known compound save, retain incoming evidence and ACK it after durable storage even if display waits. Keep the complete prior eligible view until the entire new view can commit. Immediately hide unsafe or removed relationships. On rejection, supersession or unresolved dispatch, release unrelated external changes through current ownership and dependency checks. Resolve from complete local proof without waiting for Tap. For unknown external batches validate the referenced target whenever either side changes. Never assume an end marker.

Keep acceptance facts and index effects distinct. Use existing publication facts for original chronology, mentions and edit policy. Reconcile logical set transitions under aggregate locks. Enqueue effects atomically with the eligible transition and deduplicate by action occurrence, recipient and effect kind using existing uniqueness where sufficient. A later genuine re-like is a new occurrence. Historical-only data cannot create fresh alerts. If backfill arrives first, a proven eligible live action can still schedule its missing effect once. Count projection completion and effect completion independently.

### 5.5 Missing receipts and repair · W7

Use a cancellable due worker with an injected clock. Separate immediate application retries from missing-observation deadlines. Index the one-hour deadline from acceptance or first durable proof when reconstructed. A later comparable live revision from the same owner can trigger an earlier targeted read after considering filters, historical replay and supersession. A stream sequence alone cannot. Coalesce checks per URI and owner. Recheck unresolved status before remote I/O and after reacquiring the generation and source guards.

Use the existing authoritative directory and bounded read clients. Preserve the stable-head observation technique in `pds_transport.go` without treating the head as the original commit. Ambiguous absence, unauthorised reads and provider failures never create a tombstone. Escalate uncertain history to the existing verified repository snapshot path, one active repair per DID. Reuse repository job leases and bounded parallelism, respect provider retry times and reserve capacity for ordinary writes. Apply snapshot differences against fresh source versions. Use no write-capable recovery credential.

Close checks on exact live match, verified current state or proven supersession. Preserve the reason and first timestamps separately. An eventual exact receipt adds evidence only. Retry transient work with bounded backoff and alert on persistent failure. Do not queue a full download per overdue write during a relay outage.

## 6. State, providers and dependency injection

**AppView · W1–W8.** `deps.go` already creates ingestion storage and Tap dependencies before PDS effects. Expose the shared application service through `tapDependencies` and pass it to the PDS composition root. Keep the service available when the socket is offline. Preserve `dispatcher.Project` as the injected function since `index` depends on `ingestion`. The dispatcher currently reconstructs a Tap event from `SourceEventID`. Split the domain projection input from delivery metadata here as well. Supply observation and application callbacks to command services. Never capture a request-scoped PDS client in the worker. Register start, cancellation, lease expiry and shutdown alongside existing projection and repository workers. Use existing lifecycle participants for activation and departure.

**Flutter · W1, W2, W5, W6.** Extend the existing generated Riverpod controllers and their tests. No new provider hierarchy or persistence of credentials.

- `app/lib/shared/api/pds_mutation_contract.dart` → repository → `createPostProvider`, `editPostProvider`, `saveProfileProvider` and existing social, business, guest visibility and onboarding controllers. Keep `postRepositoryProvider`, `profileRepositoryProvider` and `businessRepositoryProvider` as the data boundaries.
- Preserve the operation token, frozen intent and owner scope through `pdsRecordOperationControllerProvider` in `shared/mutations/pds_record_operation_controller.dart`. Check retry ownership after every await. On expiry or account change prevent the old result entering the next account's cache. Test controller disposal and resumption from existing pending stores.
- Reuse `postEditRefreshProvider`, `profileMutationPublicationProvider` and create-post invalidations for detail, replies, quotes, timelines, profile lists and project search. On resumed success re-read authoritative AppView state before allowing a saved payload to win over an edit or removal. Remove stale optimistic entries on absence or lost visibility.

**Web · W1, W2, W5, W6.** Keep `web-client/src/lib/api/transport.ts` as the keyed 202 parser. Exercise `features/composer/publication.ts` with `features/drafts/store.ts` and the existing `PendingWrite`. Audit `features/social/work.svelte.ts`, `MemberPost.svelte`, settings and business saves for a fresh key on retry, premature cache insertion or discarded pending state. Reconcile server-loaded detail and lists after recovery using current invalidation paths. Preserve session boundaries on tab changes and reject stale completions.

## 7. User-facing surfaces and observability

Keep existing routes, forms and command keys. No new publishing surface, protocol, Lexicon or general delete endpoint. Review composer submit listeners, edit/save controllers, profile link editor and action buttons on both clients. Preserve input and current pending presentation during a recoverable result. Prevent a second submission while a retry is active. Navigate or show completion only when the existing action permits it. For policy-held results do not promise visibility. An absent superseded post follows existing unavailable handling. No new live-refresh requirement for unrelated open screens.

**Sentry · W9.** Extend `observability/tap.go`, PDS observers and metric recorder using existing independent gates, bounded names and approved fields. Measure command start to direct acceptance, acceptance to committed core readiness, intake to projection, receipt order and absolute gap. Persist first timestamps in the relevant transactions. Derive samples only on state transitions after commit. Report unknown for reconstructed or incomparable timing, omit unavailable durations and never treat a missing receipt as zero. Distinguish Tap-first from delay. Separate gauges for pending applications and overdue unresolved observations, with oldest age. Count supersession, divergence, throttling and repair failures. Use bounded stage, operation, origin, order and outcome values. No IDs as dimensions.

End the request trace at response. Attach validation, ordering, projection and commit spans to the active operation. Give Tap, verification and repair separate traces, retaining approved correlation only where available. No credentials, record bodies, raw URLs or persistent untrusted trace headers. Keep cause ownership and failure handling per the diagnostic guide. Test serialized output and broken exports against the same business fixtures. Specify sustained-backlog and repeated-failure alert checks in the runbook. Production gate changes and remote alert creation require separate operational authorisation.

## 8. Error, loading, empty and edge states

| Case | Handler contract | Work and tests |
|---|---|---|
| Definitive rejection or invalid intent | Existing error, no projection or expectation. Only proven no-write swap conflicts follow existing retry rules. | W2 · IT-002 |
| Timeout, lost response or missing proof | Preserve dispatch identity. Use read-only verification. Keep uncertainty where the original occurrence cannot be established. A matching current body alone cannot prove authorship of that write. | W5 · AT-004, IT-007 |
| Accepted but not locally ready | For keyed callers able to receive a response, HTTP 202, exactly `{"status":"ambiguous"}` and integer `Retry-After` of 1–5 seconds. Keep confirmed acceptance internally. Repeat same key and payload. Never claim reads are ready on an uncommitted transaction. | W5 · AT-007, IT-023 |
| Durable hold or denial | Persist restrictions and follow-up before the endpoint's policy-safe result. Keep held media, dependent links and counts out of forbidden views. | W6 · AT-005, IT-009 |
| Ready or superseded | Return ordinary endpoint success after local completion. Preserve original action identity under current permissions. Refresh the latest version or absence. Never reinsert removed content. | W1, W5 · IT-001, IT-022, IT-023 |
| Tap delivered first, projection failed | Acknowledge only durable intake, attach matching evidence later, continue projection recovery independently. Never wait an hour for failed core work. | W3, W7 · IT-005, IT-020 |
| Throttling, ambiguous missing record, changed host | Keep last safe state, back off, re-resolve authority and require reliable evidence of removal. Invalidate old-generation work. | W6, W7 · IT-012, IT-013, IT-015 |

## 9. Test implementation plan

### Shared fixture · GAP-002

Start with `appview/internal/api/pds_write_indexing_integration_test.go` in `api_test`. Reuse `testdb.WithMigratedSchema(t)`, membership seeds and HTTP request setup from `post_edit_immediate_test.go`. Replace the recording command stub for this suite with actual command services, store, transactional dispatcher, registered projectors and read handlers. Seed a follower, active owner generations and permissive baseline policy before isolating delivery. Use separate database connections and sessions. Assert the PDS journal contains the publication before interpreting a missing GET as the intended failure.

Build a reusable test-only fixture under `appview/internal/testdb/` for database setup and a separate test-support package for the controllable provider and barriers. Keep support imports acyclic. Give the simulated PDS a journal independent of AppView restarts with real-shaped ordered results, conditional conflicts, stable record keys, controlled repository heads, snapshot fixtures and response-loss controls. Use valid repository fixtures for snapshot verification. Never disable validation to make an assertion pass.

Drive a controllable Tap connection through the real consumer for ACK tests. Record first intake, duplicate delivery, historical mode and disconnect. Expose test-only barriers after remote commit, before and after local durable acceptance, before serving commit, before ACK and during lease takeover. Advance injected clocks and call worker iterations deterministically. Use process restart for crash cases where cancellation alone could mask a durability bug. Capture notification jobs, push dispatch attempts and telemetry separately. No production test endpoints.

For AT scenarios run one isolated AppView stack against these same synthetic accounts, with a test-only coordinator outside the production router. Give Flutter and web separate sessions, a shared run identifier and explicit step barriers. Record the first real network response per fresh session with polling disabled for that assertion. Reverse writer and reader roles on both mobile platforms. Keep mocked UI tests as supporting coverage. Register the shared journey explicitly in the live Playwright configuration if it sits outside the currently selected smoke file. MAN-001 remains separate real-provider evidence.

### Red, green, refactor order

Each row starts with the smallest failing assertion. Run existing protections before and after the minimal fix. Record actual failures, changes and green evidence in the execution document. An already-green contract is a regression test. Move to the next uncovered variant without manufacturing a failure.

| Order | Tests | Target and data | Initial failure to look for |
|---|---|---|---|
| 1 | IT-001, REG-001 | API integration, TD-001, ordinary eligible post then project | Independent follower GET missing after success without Tap |
| 2 | UT-001, IT-002, IT-020, UT-002, UT-003 | pdscommands and ingestion, TD-002/006 | Read-back treated as exact proof, repeated CID misbound or stale projection wins |
| 3 | AT-002, IT-003, IT-021 | profilelinks and API, TD-002 | Partial profile pair or unresolved dependency after local completion |
| 4 | IT-007, IT-008, IT-022, IT-023, AT-004, AT-007 | API, scheduled worker, Flutter controller/widget and web transport and publication suites, TD-003/004/005 | Cached success escapes early, retry changes key or lease repeats publication |
| 5 | IT-004, IT-005, IT-006, IT-010, REG-002, REG-004, AT-003 | ingestion, Tap, notifications and post-edit tests, TD-001/002 | Duplicate effect, mistaken ACK or stale job reinstates content |
| 6 | IT-009, IT-015, REG-003, AT-005 | lifecycle, guest and scan replay suites, TD-004 | Visibility differs by origin or delayed old owner work becomes visible |
| 7 | UT-004, IT-011, IT-012, IT-013, IT-014 | ingestion repository repair and worker suites, TD-006 | Duplicate due work, timer reset or late snapshot overwrite |
| 8 | IT-018, IT-019, IT-024 | observability metrics, Tap and Sentry tests, TD-007 | Missing bounded measurements, false lag, unsafe serialized data or export affecting business state |
| 9 | IT-016, AT-001, AT-006 | registry and producer integration matrix, Flutter critical journeys and web live suite, TD-001/005 | Missing producer, stale independent reads or duplicate background publication |
| 10 | IT-017, IT-025, MAN-001, MAN-002, MAN-003 | disposable upgrade and recovery stack, authorised provider and Sentry environments, TD-005/007 | Stale worker commits, missing release evidence or provider discrepancy |

## 10. Sequencing and guardrails

1. Establish IT-001 against the current schema. Add schema and test helpers as the first failing slice requires. Recheck the migration head immediately before numbering. Generate sqlc bindings through the repository workflow. Check existing pending jobs and retention logic alongside new rows.
2. Build the shared transaction boundary, then prove receipt, compound and retry races before applying it to every producer. Test concurrent requests, crashes, reordered job completion and stale leases with the race detector. Include no-op, pre-existing legacy replay and owner changes. No per-collection release switches.
3. Finish client recovery checks, bounded repair, telemetry and operational docs. Run the complete §5 matrix on one candidate. Verify every authorised operation, including externally originated actions. Record reasons for exclusions and distinguish blocked, unrun and failed tests.
4. Rehearse the actual previous-to-candidate transition on a disposable populated stack. Drain or stop incompatible writers before changing source identity semantics. Revoke stale leases and prove old claims cannot commit. Preserve receipts, open attempts, tombstones and work without generating historical deadlines. Compare pre/post counts and identities and account for deltas. Run cleanup and replay. Exercise the documented forward-recovery option if the old binary cannot interpret new evidence. A destructive down migration is never the production rollback plan.
5. Capture build and schema IDs, fixture snapshot, previous and candidate latency under equal load, concurrency, oldest work, retry and alert behaviour. Approve measured budgets before release comparison. No deployment, provider mutation, production fault injection or Sentry configuration changes in this plan.

## 11. Risks and open questions

| ID | Status | Risk and resolution |
|---|---|---|
| CPQ-001 | Per-producer implementation guard | Some PDS responses omit result metadata, especially removals. Validate actual response shape and step ordering with UT-001. Authoritative observation can settle state, never fabricate commit identity. Escalate any path unable to satisfy §16 before enabling the candidate. |
| CPQ-002 | Integration prerequisite | Existing UI fixtures cannot establish cross-client freshness. Build the shared fixture in §9. Verify account isolation, controllable delivery and network capture before counting AT results. |
| CPQ-003 | Release prerequisite | Numeric latency, concurrency, retention and sustained-alert budgets remain unmeasured. Record approved limits and repeat IT-013/017/018/025. A documentation pass cannot establish runtime performance. |
| CPQ-004 | Release prerequisite | Recheck registry, direct-write reachability, pending client behaviour and binary compatibility against the actual release pair. Any uncovered path, unsafe rollback without forward recovery or failed external check blocks release. |

No open product decision blocks the first local test. The proposed internal interfaces and schema are design choices subject to TDD feedback. Preserve the agreed outcomes if implementation details change.

## 12. Handoff to TDD builder

On approval, create `05-implementation-plan.md` alongside this file. Start with the proposed test `TestPDSWriteIndexingFollowerReadsBeforeTap`. From the repository root run:

```sh
./scripts/appview-test focused ./internal/api -run '^TestPDSWriteIndexingFollowerReadsBeforeTap$' -v
```

Confirm the named test actually ran. A missing test, failed service setup or unrelated error is not the intended red result. Then expand to the affected packages and use `just test` and `just appview-check` for backend coverage. Use `just app-test` and `just app-test-integration DEVICE` for Flutter. In `web-client/` run `npm test`, `npm run check`, `npm run test:e2e:app`, `npm run test:e2e:live` with isolated configuration and `npm run test:release`. Refresh the catalogue and run `just docs-index` and `just docs-check` after evidence changes.

These are future execution targets. The plan records no implemented tests, migration, provider proof or release.
