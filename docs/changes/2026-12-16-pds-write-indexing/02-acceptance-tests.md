# Acceptance tests for indexing on PDS acceptance

17 December 2026 · [Requirements](01-requirements.md) · High risk · Test design only

## 1. Test strategy

The decisive check is a follower’s **first fresh read** after ordinary success while Tap is disconnected. Use a second authenticated session, clear local caches, capture the first network response and forbid polling or retrying that assertion. A synthetic create response, optimistic UI or direct SQL query cannot establish success. Assert eventual recovery separately using controlled worker steps.

All cases are required for one release. Automate AT, UT, IT and REG cases. MAN covers external verification. Use an isolated AppView with migrated PostgreSQL, a controllable PDS and Tap connection, deterministic time and captured outbound effects. Keep the real command, validation, indexing and read paths. Record each variant as passed, failed, blocked or unrun with build, fixture, evidence and responsible test ID. A skipped variant leaves the release evidence incomplete.

## 2. Requirement coverage matrix

Each row links the criterion to every contributing rule and requirement. The case definitions below specify the individual assertions. Automation is planned for every row.

| Criterion | Requirements | Automated tests | Additional evidence |
|---|---|---|---|
| AC-001 | BR-001, FR-002, RULE-002 | AT-001, IT-001, REG-001 | MAN-001 |
| AC-002 | FR-001, FR-008, RULE-001 | AT-002, UT-001, IT-002, IT-003, IT-021 | — |
| AC-003 | FR-003, FR-007, RULE-003, RULE-005, RULE-006 | AT-003, IT-004, IT-005, REG-002 | MAN-001 |
| AC-004 | FR-004, RULE-004, RULE-006 | UT-002, IT-006 | — |
| AC-005 | FR-002, RULE-001, RULE-007 | AT-004, IT-007, IT-022 | — |
| AC-006 | FR-002, RULE-002 | AT-004, AT-007, IT-008, IT-023 | — |
| AC-007 | FR-005, RULE-003 | AT-005, IT-009, REG-003 | — |
| AC-008 | FR-004, FR-007, RULE-004, RULE-008 | UT-003, IT-010, REG-004 | — |
| AC-009 | FR-006, RULE-005, RULE-007 | UT-004, IT-011, IT-012, IT-020 | — |
| AC-010 | FR-006, NFR-001, RULE-007 | IT-013, IT-014 | — |
| AC-011 | FR-005, FR-007, RULE-008 | IT-015 | — |
| AC-012 | BR-002, FR-008, RULE-009 | AT-006, IT-016, IT-017, IT-025 | MAN-002 |
| AC-013 | NFR-002 | IT-018, IT-019, IT-024 | MAN-003 |

## 3. Acceptance scenarios

Target the Flutter critical journeys and web Playwright live journey suites against the same isolated backend. Use iOS and Android for each Flutter role. Keep the alternate client signed in as the maker in one session and the follower in another. Use independent fixture state for each example.

### AT-001 · Publish and collaborate through a relay outage

BR-001, FR-002, RULE-002 · AC-001 · TD-001

```gherkin
Scenario Outline: A project is available across clients without Tap
  Given Tap is disconnected and the follower already follows the maker
  When the maker publishes a uniquely named eligible project in <writer>
  Then the maker and follower can open its URI on first read in <reader>
  And the maker profile, eligible chronological feed and matching search each contain it once
  When the follower replies in <reader>
  Then the maker sees one reply and the updated count in <writer>
  When the maker edits the description and publishes a linked update
  Then the follower sees the edit at the original URI and the update linked once
  And the original keeps its publication time and feed position
  And Tap has delivered no events

  Examples:
    | writer  | reader  |
    | Flutter | Web     |
    | Web     | Flutter |
```

### AT-002 · Save a profile and its link together

FR-001, FR-008, RULE-001 · AC-002 · TD-002

```gherkin
Scenario: Other readers see a coherent profile
  Given both link versions remain eligible and a viewer can open the existing profile and its link
  When the owner saves a replacement link and profile while Tap is disconnected
  Then each fresh read during the save resolves either the complete old or complete new pair
  And the first read after success resolves the new pair
  When the PDS rejects a subsequent replacement
  Then the viewer still sees the previously accepted pair
```

### AT-003 · Reconnect without repeating activity

FR-003, RULE-006 · AC-003 · TD-001

```gherkin
Scenario: Delayed delivery does not repeat a social action
  Given an eligible recipient with notifications enabled
  And a like, a reply and a separate mention have been applied without Tap
  When Tap reconnects and redelivers the three changes twice
  Then the recipient has one notification for each eligible action
  And the like and reply counts each rose by one in total
  And a fresh read on the other client agrees
```

### AT-004 · Recover a publication with an interrupted response

FR-002, RULE-001, RULE-002, RULE-007 · AC-005, AC-006 · TD-003

```gherkin
Scenario: Recover the original action on each client
  Given the PDS accepted a publication and local completion is interrupted
  When the client loses the response and resumes the same action
  Then it does not report a definitive rejection or start another publication
  And it does not claim shared reads are ready while recovery is incomplete
  When AppView restarts and verifies the result without Tap
  Then the original URI opens on both clients with a single publication
```

### AT-005 · A safety hold survives replay

FR-005, RULE-003 · AC-007 · TD-004

```gherkin
Scenario: A superseded image cannot become visible
  Given image A is held for scanning and the maker replaces it with B
  When approval for A arrives and Tap replays A
  Then no viewer can retrieve A through CraftSky detail, preview, feed or search
  When B passes its own checks
  Then only eligible viewers see B and guest restrictions still apply
```

### AT-006 · Background publishers share the same release

BR-002, FR-008, RULE-009 · AC-012 · TD-005

```gherkin
Scenario: Scheduled and imported posts appear while Tap is offline
  Given one future scheduled post and a ready Instagram import
  When the import publishes before the scheduled time
  Then the follower sees only the imported post of the two
  When the clock reaches the scheduled time and publication succeeds
  Then the follower sees both posts once on the first fresh read
  And replay and worker restart preserve their URIs, chronology and import linkage
```

### AT-007 · A pending response reaches the client

FR-002, RULE-002 · AC-006 · TD-003

```gherkin
Scenario Outline: The original action resumes after a local failure
  Given <client> submitted a keyed publication and the PDS accepted it
  And core indexing fails while the request connection stays open
  When AppView returns the pending response specified in requirements section 16
  Then the client reports neither rejection nor completion
  And any retry waits for Retry-After and preserves the same key, owner and payload
  When AppView restarts and completes local recovery without Tap
  Then resuming the action resolves the original URI once
  And the first eligible follower read succeeds without another remote write

  Examples:
    | client  |
    | iOS     |
    | Android |
    | Web     |
```

Repeat with an external edit and an authorised removal before recovery. Inspect the visible result and client cache after replay. Neither client may restore the stale content.

## 4. Unit test cases

Use table-driven Go tests in the named AppView internal packages. Revision numbers below stand for valid ordered repository revisions.

| ID | Requirements | Criterion | Input and action | Expected result | Target |
|---|---|---|---|---|---|
| UT-001 | FR-001, RULE-001 | AC-002 | Vary owner, URI, record CID, action, commit CID and revision individually in a valid receipt. Include rejection, timeout, incomplete batch and removal without record CID. | Accept only correctly bound evidence. Missing order requires verification. A removal needs no invented content CID. | pdscommands |
| UT-002 | FR-004, RULE-004, RULE-006 | AC-004 | Fold A1 → B2 → A3, duplicate A3, conflicting C3, deletion 4, stale B2 and legitimate recreation 5. | A3 advances despite repeated CID. Duplicate is inert, conflict requests verification, deletion survives stale input and 5 succeeds. | ingestion |
| UT-003 | FR-004, FR-007, RULE-004 | AC-008 | Change delivery IDs and checkpoint values independently of record revisions. Compare different URIs, DIDs and incomparable histories. | Equivalent evidence gives identical decisions. Unrelated records progress independently. Incomparable histories require verification. | ingestion |
| UT-004 | FR-006, RULE-005, RULE-007 | AC-009 | Enable early checks. Vary later live revision on same DID, different DID, higher stream ID only, filtered event, historical replay and superseded write. | Only a comparable live advance supports the early signal. Suppress redundant checks. No signal fabricates receipt or proves loss. | ingestion |

## 5. Integration test cases

Use Go tests with `testdb.WithMigratedSchema(t)`, real HTTP handlers and independent database connections for concurrent reads. Pause workers at explicit boundaries. Check both the committed state and externally observable outcome after each step. Record PDS write attempts separately from successful commits. Targets below are relative to `appview/internal/`.

| ID | Requirements | Criterion | Setup and action | Required observations | Target |
|---|---|---|---|---|---|
| IT-001 | BR-001, FR-002, RULE-002 | AC-001 | TD-001. Disable Tap, create via the actual command service, immediately GET as follower. Repeat for edit, reply and project update. | First detail, profile, matching feed, search and applicable counts agree with the accepted version. No Tap receipt or stream progress manufactured. | api |
| IT-002 | FR-001, RULE-001 | AC-002 | TD-002. Accept, reject, time out before commit and time out after commit. Replace A with external B between acceptance and read-back. | Match exact owner, operation, URI, content and commit evidence. No speculative row. B is never recorded as A's result. Verify incomplete evidence or retain uncertainty. | pdscommands |
| IT-003 | FR-008, RULE-001 | AC-002 | Pause compound save between local steps. Read concurrently, force rollback, then recover. Also try authorised reference removal with record removal and a foreign link. | Old or new complete state only. Preserve foreign records. Removal never leaves a published dangling reference. | api, profilelinks |
| IT-004 | FR-003, RULE-003, RULE-006 | AC-003 | TD-001. For each AT-003 action run Tap first, local first, simultaneous commit attempts, retry and historical-only ingestion. Drain effects twice. | One logical interaction, count delta where applicable and one notification and push job per eligible live action. Historical-only ingestion emits no fresh alert. | ingestion, notifications |
| IT-005 | FR-003, FR-007, RULE-005 | AC-003 | Break intake before commit, after commit before ACK, and after ACK before projection. Redeliver where unacknowledged. Match an accepted write with failed local work. | No ACK before durable intake. Redelivery is safe. Receipt closes observation tracking while durable projection still resumes exactly once. | tap, ingestion |
| IT-006 | FR-004, RULE-004, RULE-006 | AC-004 | TD-002. Retain a deletion, restart, release older jobs in reverse, replay stale snapshot, then deliver a valid later recreation. Inject equal revision with different content separately. | No reappearance before recreation or repeated effects. Conflict retains safe state and queues reconciliation. | ingestion |
| IT-007 | FR-002, RULE-001, RULE-007 | AC-005 | TD-003. Crash after remote commit before local commit and after local commit before response. Restart without Tap. Retry same identity with verification initially unavailable, then restored. | Pending uncertainty survives. Supply proof of the original commit for the successful recovery variant. Exactly one remote publication, URI and logical effect set. Read-only recovery issues no mutation. Recovered command returns the original result. | pdscommands, api |
| IT-008 | FR-002, RULE-002 | AC-006 | Stop push and enrichment workers, then separately fail core storage after acceptance. Resume workers and storage. | Deferred jobs survive ordinary success. Core failure retains recoverability with no premature success. Resume only outstanding work. | api, ingestion |
| IT-009 | FR-005, RULE-003 | AC-007 | TD-004. Run each restriction via confirmed local evidence, live, backfill and snapshot repair on clean databases. Replace held content before releasing its dependency. | Compare against policy fixtures at every step. No forbidden read, count leak or notification. Quarantine invalid inputs and only release current eligible content. | ingestion, api |
| IT-010 | FR-004, FR-007, RULE-004, RULE-008 | AC-008 | Apply A, B, C locally. Deliver A, B, C in order with duplicates, changed delivery IDs and paused A job. After local X100 deliver Y99 for same owner then external Y edit and removal. | Read C after every step. Y progresses independently. Only real stream deliveries affect stream state. | ingestion, tap |
| IT-011 | FR-006, RULE-005, RULE-007 | AC-009 | TD-006. Disable optional early checks. Tick to 59:59, 60:00 and 60:01 after acceptance and restart scheduler. Repeat with an early check in flight, already resolved, or an echo just before deadline. | No premature deadline work. At first due sweep one outstanding verification per unresolved write, none duplicated or scheduled for resolved items. Restart never resets age. | ingestion |
| IT-012 | FR-006, RULE-005, RULE-007 | AC-009 | Trigger early verification with later same-owner live activity. Return match, proven newer edit, verified deletion, ambiguous missing response or timeout. Then inject late echo. | Respectively verify, supersede, apply removal, or keep the last two pending. Only actual echo records delivery. No repeated effects or rollback. | ingestion |
| IT-013 | FR-006, NFR-001, RULE-007 | AC-010 | TD-006. Exceed configured concurrency across owners, submit repeated same-owner discrepancies, throttle providers, restart workers and publish for a healthy owner. | At most one active repository repair per DID, global limit respected, no retry before provider deadline, bounded queue and successful normal publication during backlog. No PDS writes from repair. | ingestion |
| IT-014 | FR-006, RULE-007 | AC-010 | Force an unclear history. Pause snapshot after fetch, apply newer live edit and removal, resume snapshot with unrelated missing records. | Revalidate changed sources, keep newer state and tombstones, recover missing records and converge without repeated alerts. | ingestion |
| IT-015 | FR-005, FR-007, RULE-008 | AC-011 | TD-004. With pending jobs, migrate host, race local and external edits and release old-host response. Separately deactivate, reactivate and complete authorised account deletion. | Resolve current host and history. Stale work cannot restore access. Reapply existing reactivation rules. Terminal deletion survives replay. Repair never deletes PDS data. | ownerlifecycle, ingestion |
| IT-016 | BR-002, FR-008, RULE-009 | AC-012 | TD-005. Run the inventory below against one candidate with Tap offline, after reconnect and with external-only input. | Each supported path passes its row. Fail coverage on an unclassified registry entry or missing producer. No collection-specific switch. | app, api, scheduledposts, instagram |
| IT-017 | BR-002, RULE-009 | AC-012 | TD-005. Upgrade a populated previous schema once. Interrupt recovery with pending jobs. Rehearse rollback if safe or stop incompatible workers and recover forward. | Preserve accepted commands, receipts, outstanding work, restrictions, tombstones and Tap progress. No historical receipt storm, stale worker write or destructive rebuild. | testdb, ingestion |
| IT-018 | NFR-002 | AC-013 | TD-007. Independently stall PDS, core projection, Tap with moving cursor and deferred projection. Include Tap-first, supersession, divergence, throttling and repair failure. | Metrics isolate each interval, backlog size and oldest age. Preserve Tap-first ordering. Sustained faults trigger configured alerts. Request trace ends at response and contains PDS, validation, ordering, projection and commit. Tap, verification and repair have separate safely correlated traces. | observability |
| IT-019 | NFR-002 | AC-013 | TD-007. Inspect serialized sinks with full sampling, zero trace sampling, each signal disabled independently and broken export. | Allowed stage and outcome fields survive when enabled. No protected canaries, payloads or raw URLs. Metric labels exclude IDs. Disabling traces preserves enabled metrics. Identical publication, ACK and repair outcomes throughout. | observability |
| IT-020 | FR-006, RULE-005, RULE-007 | AC-009 | TD-002, TD-006. Run the evidence variants below in both arrival orders. | Assert the current projection, exact receipt time, resolution basis, pending work and ACKs independently after each step. | ingestion, tap |
| IT-021 | FR-008, FR-001, RULE-001 | AC-002 | TD-002. Pause the PDS response after commit. Deliver just the profile or just the link first. Read as another viewer, release the PDS response, crash after durable acceptance before local application, recover the accepted batch with Tap offline, then replay both events. | Complete safe old or new pair throughout an eligible save. Complete new pair before ordinary success. Run removal, racing replacement and external cases below. | api, profilelinks, ingestion |
| IT-022 | FR-002, RULE-001, RULE-007 | AC-005 | TD-003, TD-005. Restart the scheduled publisher after durable acceptance before local application, expire its lease and let a second worker recover without a client. Repeat with an intervening edit and removal. | Same job, command and URI. One remote commit for the publication, one settlement and no duplicated effects. Preserve the newer state or tombstone. Separately crash before acceptance is recorded. Without proof, keep the job unresolved and issue no second publication. | scheduledposts, pdscommands |
| IT-023 | FR-002, RULE-002 | AC-006 | TD-003, TD-004. Keep HTTP open and run every §16 state with identical retries across restart. Inject a local failure after the remote result is known. | Assert status, exact body, retry header, persisted evidence and reads against the response cases below. A replayed result cannot bypass readiness. | api, pdscommands |
| IT-024 | NFR-002 | AC-013 | TD-007. Control durable live intake and direct acceptance times in seconds as (2,7), (7,2), (5,5), missing and reconstructed. Duplicate delivery. Fail a projection, then recover it. | Respectively emit tap_first 5, acceptance_first 5, same_time 0, or unknown without a duration for the last two. No duplicate samples or spurious receipt alert. A failed projection is visible in the trace, its retry is separate and only eventual readiness counts as success. | observability |
| IT-025 | BR-002, FR-008, RULE-009 | AC-012 | TD-005. Retain pre-upgrade claims. Apply a newer edit and tombstone on separate URIs. Attempt old-worker completion or verify shutdown before candidate writes. Run cleanup at retention boundaries and replay old records. | No stale commit, resurrection or lost work. Capture the release record below. Missing variants, incompatible active workers or exceeded budgets fail rehearsal. | testdb, ingestion |

### Evidence variants for IT-020

1. Confirm A10, B11, A12 on one URI with the same CID for both A versions. Receive only final A through historical backfill. ACK that delivery after persistence, with no exact live receipt for any write. Keep A12 visible.
2. Verify A at snapshot revision 20 after an unrelated change. A10 and B11 are superseded. A12 is verified, its original write revision remains 12 and the observation bound is 20. No new Tap ACK or checkpoint advance. Two later hourly sweeps schedule no more work.
3. Inject delayed live A10 as a separate replay fixture. Only A10 gains its exact receipt. A12 remains current. Repeat with live evidence arriving before local acceptance, preserving the original intake timestamp. No repeated activity.
4. Repeat with a delete at 13 and recreation at 14. Match a live delete without a record CID only to 13. Reject wrong action, owner, URI, revision and conflicting CID as matches. The recreation survives.
5. Omit write metadata. A stable current read can resolve verification but cannot supply the original revision or prove an unknown dispatch. A repair-generated event never counts as live, even when its content matches. Keep a failed projection recoverable independently of receipt closure.

### Related records for IT-021

Repeat the interruption for unlinking and removal. As soon as the old target becomes unsafe, hide the relationship on all reads, including previews. Race a newer replacement against recovery and assert the newer pair survives. For external changes without a known batch, apply independent fields, suppress dangling or foreign links and re-evaluate on either arrival without a batch-end marker. Run each order as a distinct fixture without reordering a single live stream.

### Response cases for IT-023

- Definitive rejection returns the endpoint rejection and preserves previous reads. Unknown dispatch and accepted-but-incomplete both return 202 with exactly `{"status":"ambiguous"}` and integer `Retry-After` from 1 to 5 seconds. Only the latter has proven acceptance. Inspect the journal as well as the response.
- Hold an accepted record for scanning. Confirm durable restrictions and follow-up before returning the endpoint’s accepted result. No public exposure or resubmission. For an eligible ready result assert ordinary success and immediate reads.
- For proven supersession, return the original action identity under current access rules after the latest state is applied. Check an edit and a removal separately. A different owner cannot resume the action. An intentional new action uses a new key.

### IT-016 · Required inventory

Expand each row into named variants for every supported producer and authorised operation. For local writes run success, rejection, ambiguous result, Tap-first and local-first with delayed replay, plus applicable holds and interruption points from IT-007. For external-only changes run live, historical and repaired input. Record an explicit reason for each inapplicable combination. Use the [registry](../../../appview/internal/app/deps.go) and actual producer permissions at release. No new delete capability is implied.

| Collection | Exercise | Check on fresh reads and after replay |
|---|---|---|
| social.craftsky.feed.post | Standard, project, reply, quote, update, edit, scheduled and imported publication | Detail, timeline, profile, search, original chronology, references and counts |
| social.craftsky.feed.like | Eligible interaction and supported reversal | Viewer state, total and notification eligibility |
| social.craftsky.feed.repost | Share and supported reversal | Feed uniqueness, latest referenced content and visibility |
| social.craftsky.actor.profile | Onboard, edit, pin, change guest access | Membership, pin and guest access agree |
| app.bsky.actor.profile | Shared profile fields and compound link changes | Public identity and references resolve together |
| app.bsky.actor.link | Save, replace and authorised removal | Correct owner, no dangling reference or unrelated removal |
| social.craftsky.business.profile | Business details and eligibility transition | Correct eligible details and safety restrictions |
| social.craftsky.business.event | Event changes and dependency holds | Eligible listing once, current details after release |
| app.bsky.graph.follow | Follow and supported reversal | Both graph directions, counts and feed membership |
| app.bsky.graph.block | Block and supported reversal | Restricted reads, feed exclusion and interaction checks |

### Release record for IT-016, IT-017, IT-025 and MAN-002

Use one row per collection, producer, operation and variant. Include Flutter, web, scheduled and manual publishing, imports, compound operations, account deletion and external intake where supported. Reconcile with producer entry points as well as the registry. Attach the previous and candidate build IDs, schema versions, fixture snapshot, test IDs, outcome and evidence path or justified exclusion. A missing row fails coverage.

Record baseline and candidate latency under identical load against pre-agreed latency, concurrency, retention and alert budgets. Compare counts and identities of commands, unresolved jobs, tombstones and checkpoints before and after recovery. Explain every delta. Attach the stale-worker rejection or shutdown evidence, chosen recovery direction and evidence of resumed processing. No release pass until all required variants and budgets pass.

## 6. Regression tests

| ID | Requirements | Criterion | Existing behaviour and proposed automation |
|---|---|---|---|
| REG-001 | BR-001, FR-002 | AC-001 | Extend [immediate editing](../../../appview/internal/api/post_edit_immediate_test.go) with a fresh follower read. Keep original project identity, conditional edit protection and quote resolution. |
| REG-002 | FR-003, RULE-006 | AC-003 | Extend [edit notifications](../../../appview/internal/api/post_edit_notification_test.go) across replay. Existing mentions stay quiet and each eligible new mention fires once. |
| REG-003 | FR-005, RULE-003 | AC-007 | Extend guest and image safety ingestion suites. A replay after opt-out never restores guest previews or exposes held media. |
| REG-004 | FR-007, RULE-008 | AC-008 | Extend [consumer coverage](../../../appview/internal/ingestion/consumer_integration_test.go) with concurrent historical records followed by live delivery. Retain durable intake before ACK without waiting for deferred projection. |

## 7. Test data

| ID | Fixture | Used by |
|---|---|---|
| TD-001 | Active maker, follower, independent mention recipient, opted-in push targets, known initial counts and unique project search token | AT-001, AT-003, IT-001, IT-004 |
| TD-002 | Valid signed test history with independent URIs, repeated content CID, later removal, contradictory input isolated from valid history, owned and foreign links | AT-002, IT-002, IT-003, IT-006, IT-020, IT-021 |
| TD-003 | Stable command identity, durable simulated PDS commit journal, controllable response loss and local commit barriers | AT-004, AT-007, IT-007, IT-008, IT-022, IT-023 |
| TD-004 | Guest, member, blocked viewer, inactive owner, migrated host, moderator hold, guest opt-out, invalid record, pending scans and missing parent | AT-005, IT-009, IT-015, IT-023 |
| TD-005 | Disposable pre-upgrade database with historical rows, pending commands, deletion evidence, queued work, scheduled post, import and all registry fixtures | AT-006, IT-016, IT-017, IT-022, IT-025 |
| TD-006 | Fake clock, configurable concurrency, many owners, duplicate pending work, provider retry deadline and controlled repository snapshots | IT-011 through IT-014, IT-020 |
| TD-007 | Capturing Sentry transport and local logs, distinct fake secrets, private text, capability URL, record IDs, known timing offsets and safe operation names | IT-018, IT-019, IT-024 |

## 8. Manual checks

Use only authorised disposable environments. Retain redacted evidence separately from simulated results. Until performed, label each external check unverified.

| ID | Requirements | Criteria | Steps and pass evidence |
|---|---|---|---|
| MAN-001 | BR-001, FR-003, FR-007 | AC-001, AC-003 | Run AT-001 and AT-003 with a real test PDS and Tap, withholding delivery only to the isolated consumer. Capture first reads, delayed delivery, ACK and stable counts on reconnect. |
| MAN-002 | BR-002, RULE-009 | AC-012 | Operator rehearses the candidate upgrade and recovery runbook on a disposable populated stack. Compare before and after inventories and queue progress. Record whether rollback or forward recovery was safe and why. |
| MAN-003 | NFR-002 | AC-013 | In a test Sentry project locate the synthetic slow write, delayed Tap processing and repair. Check independent metrics, trace boundaries, safe correlations and sustained-fault alert. Record redacted evidence. |

## 9. Test gaps and risks

| ID | Affected requirements | Required follow-up |
|---|---|---|
| GAP-001 | FR-001, FR-002, FR-008 | During planning, map each producer to the evidence and §16 response cases in IT-020 and IT-023. Flag incompatible callers before implementation. |
| GAP-002 | BR-001, FR-007 | Existing isolated client fixtures alone cannot prove shared reads. Establish a shared backend fixture with deterministic delivery and crash controls. Keep actual provider evidence separate. |
| GAP-003 | NFR-001, NFR-002, BR-002 | Before release, measure baseline and candidate latency under identical load, approve concurrency, retention, latency and alert budgets, then repeat IT-013, IT-017 and IT-018 against those limits. Check retained deletion protection across cleanup. |
| GAP-004 | BR-002, RULE-009 | Confirm supported producer and operation inventory and worker compatibility against the actual release pair. Any missing variant or unsafe recovery path blocks release. |

## 10. Out of scope

Jetstream deployment, generic event reordering, external app freshness, new PDS permissions, changes to Lexicons, live production fault injection and guaranteed device push delivery. Verify one eligible push job at the application boundary.

## 11. Handoff to document review

Review [requirements](01-requirements.md) and [this specification](02-acceptance-tests.md) together in `03-document-review.md`. The revised cases address DR-001 through DR-005. High risk requires explicit approval before implementation.

Start with IT-001 using the existing post command and an independent follower GET while Tap is absent. Verify the initial failure is a missing shared result despite successful publication. If already green, use the first uncovered inventory variant. Then run IT-020 through IT-023 and AT-007 before broader ordering, concurrency and recovery, eligibility, effects, repair, telemetry, client journeys and the whole-release rehearsal. This order organises test development only.

Existing entry points for later execution from the repository root:

- `just test` for AppView with real test dependencies. The unit-only recipe skips PostgreSQL. Use `just appview-check` for the release check.
- `just app-test` and `just app-test-integration DEVICE` for Flutter. Extend `app/integration_test/critical_journeys_test.dart` with the shared fixture.
- In `web-client/`, use `npm run test:e2e:app` for fixture regressions and `npm run test:e2e:live` for the configured live suite in an isolated environment. Extend `tests/live/smoke.spec.ts` or explicitly register new cases in the live configuration.

These commands describe existing entry points. They do not establish that the proposed cases have been implemented or passed.
