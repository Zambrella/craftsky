# Indexing CraftSky writes on PDS acceptance

**Proposed architecture and requirements · revised 17 December 2026 · One coordinated release**

A maker publishes a project while the relay is hours behind. They refresh on another device, a follower opens the project and replies, and the maker edits the description. All three changes should work before Tap reconnects. When it does, the original description must stay in history and the reply must generate only one notification.

## Architecture rules

All rules are mandatory. The acceptance criteria below identify how to verify each one.

| Rule | Decision and reason | Verification |
|---|---|---|
| RULE-001 | **The owner's PDS decides what was written.** Only a confirmed write or verified repository observation can change shared record state. A submitted request or timeout proves nothing. | AC-002, AC-005 |
| RULE-002 | **CraftSky owns read availability.** For a confirmed, eligible write, make the core change readable before returning ordinary success. A relay outage alone cannot delay it. | AC-001, AC-006 |
| RULE-003 | **Use one set of indexing rules.** Local writes, live Tap events, backfill and repair share validation, ordering, visibility and projection logic. Preserve origin so historical replay cannot impersonate live activity. | AC-003, AC-007 |
| RULE-004 | **Respect stream order and compare versions per record.** Compare trustworthy revisions for the same URI in the same repository history. A CID identifies content. A local write tells us nothing about missing changes to other records. | AC-004, AC-008 |
| RULE-005 | **Keep evidence separate.** PDS acceptance, local application, observation through Tap and current-state verification answer different questions. Only actual Tap deliveries receive Tap acknowledgements. | AC-003, AC-009 |
| RULE-006 | **Apply each logical change once.** Either path can arrive first. Replays cannot repeat effects, undo edits or resurrect deleted content. | AC-003, AC-004 |
| RULE-007 | **Repair by reading.** Resolve uncertainty against the current authoritative PDS. Never repeat a publication or modify a repository to fix the index. | AC-005, AC-009, AC-010 |
| RULE-008 | **Keep Tap active.** It brings in external changes, identity and account events, missing records and backfill, even when all local writes are current. | AC-008, AC-011 |
| RULE-009 | **Switch every supported write path together.** The same guarantees apply to both clients and background publishers at cutover. | AC-012 |

### What the stream guarantees

Rely on each provider’s documented ordering within its own stream. Do not build a general-purpose event reordering queue. Keep delivery IDs, acknowledgements and checkpoints in the stream adapter. The shared index makes the same decision for equivalent record evidence regardless of transport.

- [Tap](https://github.com/bluesky-social/indigo/blob/main/cmd/tap/README.md#per-repo-ordering-rules) orders live deliveries per repository with acknowledgements enabled. Historical records may arrive concurrently between live events. Different repositories progress independently. CraftSky acknowledges durable intake before background projection finishes.
- A future [Jetstream v2](https://bsky.network/docs/jetstream/) adapter would handle inclusive reconnects and [replay in sequence order](https://bsky.network/docs/jetstream-replay/). Its sequence numbers belong to that stream. Never compare them with repository revisions or Tap IDs. This release keeps Tap.

Both sources can redeliver events. Neither orders delivery against direct PDS responses, snapshot repair or completion of local jobs. If CraftSky already shows edit C, a perfectly ordered stream of A, B and C must leave C visible throughout.

## How it works

### A. Publishing while Tap is delayed

The solid dependency for publication ends at the shared index. The final messages can arrive hours later, or even before the PDS response reaches AppView.

```mermaid
sequenceDiagram
    actor Maker
    participant API as AppView
    participant PDS as Owner PDS
    participant Index as Shared index
    actor Follower
    participant Tap as Relay and Tap
    Maker->>API: Publish project
    API->>Index: Persist command identity and intent
    API->>PDS: Authorised conditional write
    PDS-->>API: Accepted with commit and record identity
    API->>Index: Validate, order and apply eligible change
    Index-->>API: Core reads ready, remaining work durable
    API-->>Maker: Published
    Follower->>API: Open project
    API->>Index: Read with viewer permissions
    API-->>Follower: Current visible project
    PDS-->>Tap: Repository change
    Tap->>API: Deliver matching event
    API->>Index: Record observation without repeating effects
    Index-->>API: Durable
    API-->>Tap: Acknowledge delivery
```

### B. Deciding what to apply

The comparison happens again when delayed work runs. A queued job for an older version cannot overwrite a newer decision.

```mermaid
flowchart TD
    A[Confirmed CraftSky write] --> D
    B[Live Tap or backfill] --> D
    C[Verified repair] --> D
    D{Valid source and owner context?}
    D -->|No| E[Restrict or quarantine under existing policy]
    D -->|Yes| F{Compare with retained URI state}
    F -->|Same change| G[Attach evidence and resume any outstanding work]
    F -->|Older| H[Keep newer state and record any exact late receipt]
    F -->|Uncertain or conflicting| I[Recheck repository and protect restricted state]
    F -->|New or newer| J[Retain record or deletion and apply safety rules]
    J --> K{Eligible and related records consistent?}
    K -->|Yes| L[Update shared reads and schedule effects once]
    K -->|No| M[Enforce restrictions and track recoverable work]
```

#### Visibility of related records · FR-008

For a known atomic profile and link save, readers see a complete old or complete new pair while both versions remain permissible. Apply the same rule when part of the commit arrives via Tap first. Use the known command scope and confirmed results to resolve the group without waiting for another delivery. Recheck each member against newer changes before exposing the group. A removal, block or safety restriction immediately overrides retention of the old pair. Suppress any unsafe or unresolved relationship, even on a cached preview.

For external changes there may be no known operation list or batch-end marker. Apply independent fields normally, expose a link only when the current profile references a valid, eligible target owned by that DID and re-evaluate when either side changes. Never restore a stale pair to complete a superseded command.

### C. Checking for a missing observation

The clock measures how long a write has gone unobserved. It never controls publication. During a general outage, group work by owner and limit concurrency before contacting PDSes.

```mermaid
flowchart TD
    A[Accepted write] --> B{Exact live Tap receipt?}
    B -->|Yes| C[Mark observed]
    B -->|No| P{Already verified or superseded?}
    P -->|Yes| Q[Stop checks and retain resolution basis]
    P -->|No| N{Later comparable live revision for same DID?}
    N -->|Yes| O{Earlier check warranted after filtering and replay checks?}
    O -->|Yes| F
    O -->|No| D
    N -->|No| D{Still unresolved at one hour?}
    D -->|No| E[Monitor until new evidence or deadline]
    E --> B
    D -->|Yes| F[Group by DID and check current record]
    F --> G{Authoritative result}
    G -->|Matches| H[Mark verified independently of Tap]
    G -->|Later version or proven removal| I[Apply current state and mark earlier write superseded]
    G -->|History unclear or wider gap| J[Queue one repository repair for this DID]
    G -->|Unavailable or rate limited| K[Back off, retry and alert on persistent failure]
    J --> L[Compare snapshot and apply differences through shared index]
```

#### Evidence and closure · FR-001, FR-003, FR-006

Track each affected URI separately, including when several share a commit. Record evidence in either arrival order, independently of whether a projection changes.

| Evidence | What it establishes |
|---|---|
| Direct PDS result | Bind owner, operation and each result to the command. Retain the actual commit CID and revision when supplied. A later head cannot fill in missing write metadata. |
| Exact live Tap receipt | Require the same owner, URI, identical write revision within the same repository history and compatible action. Match create to create, update to update and delete to delete. For an upsert require evidence of the effective action. Match the record CID for creates and updates. A delete needs no content CID. Tap need not supply the commit CID. Conflicting evidence requires verification. |
| Historical Tap delivery | Persist and acknowledge real intake under normal durability rules. Track backfill separately. It can supply current records without confirming an intermediate write or creating new activity. |
| Verified read or repair | A trusted observation establishes state as of its verified revision. Preserve that bound separately from the original write revision. A repair-generated event ID can never establish Tap delivery, advance its checkpoint or receive a Tap ACK. |

If the exact write revision or binding is missing, verify current state without inventing an exact match. A later snapshot showing the same content proves its presence at that point only. It cannot identify which occurrence produced it. A proved newer change or authoritative removal supersedes an earlier expectation. A matching verified state closes the need to check again. Neither outcome requires another hourly check. Leave exact receipt time empty until matching live evidence arrives. A late receipt adds evidence without reopening resolved work or rolling back the projection. A receipt alone cannot complete a failed local projection. Verification of current state alone cannot turn an unknown command outcome into proven acceptance.

## 1. Initial request

Index confirmed PDS writes immediately. Use Tap to observe those writes and to ingest external changes. Investigate missing observations after about an hour. Deliver the change in one release.

## 2. Current codebase findings

- [Architecture](../../architecture.md) and the [earlier command design](../catalog/2026-09-17-unified-pds-record-mutations.md) establish PDS authority, durable commands and Tap-derived shared state. This proposal changes when shared state may advance.
- [Post creation](../../../appview/internal/api/post_create.go) can construct a response before ingestion. [Publication facts](../../../appview/internal/postpublication/accepted_create.go) and [immediate editing](../../../appview/internal/api/post_edit_immediate_test.go) already cover parts of the author's experience.
- [Append commands](../../../appview/internal/pdscommands/append_command_service.go) read the record back. [Strict conditional updates](../../../appview/internal/pdscommands/addressed_command_service.go) can retain the actual write receipt. A later read can describe a different commit.
- [Tap durability](../../tap-ingestion-durability-flow.md) separates acknowledgement from projection. [Repository repair](../../../appview/internal/ingestion/repository_repair.go) already compares snapshots. Preserve both capabilities.
- [December incident notes](../../2026-12-15-jetstream-v2-proposal.md) report over three hours of lag with a moving cursor. Connectivity alone cannot establish freshness.

## 3. Decisions

The owner chose immediate shared indexing and one coordinated rollout. The one-hour check is a starting policy. Earlier warnings and targeted reads can be tuned using measured lag. No separate rollout by collection, client or cohort.

## 4. Candidate approaches

| Approach | Benefit | Limitation |
|---|---|---|
| Wait for Tap | One input for shared reads | Relay delay affects all readers |
| [Bluesky author read repair](https://atproto.com/guides/writing-data) | Author sees recent writes | Followers may still see stale data |
| Shared write-through indexing | All eligible readers benefit | Requires ordering and duplicate protection across inputs |

## 5. Recommended direction

Use the third approach. [Arabica's write-through change](https://tangled.org/arabica.social/arabica/commit/b175d20fb1cc885ee344c550e0e0188f127630ce) illustrates immediate local updates. [Tap's recovery model](https://github.com/bluesky-social/indigo/blob/main/cmd/tap/README.md) remains useful for convergence. A snapshot can establish present state without replaying every edit.

## 6. Problem

A successful publish response can be followed by an empty profile, missing project link or stale feed on a fresh read. Client caching alone cannot fix another person's view.

## 7. Goals

- G-001 Keep eligible CraftSky interactions usable during relay delays.
- G-002 Converge after replay, crashes and external edits without duplicate effects.
- G-003 Distinguish publication, indexing and federation delays operationally.

## 8. Non-goals

Replacing Tap, guaranteeing immediate visibility in other apps, changing ranking or moderation, adding deletion rights, indexing private data, changing Lexicons or introducing a new client publishing flow.

## 9. Actors

Makers and followers use Flutter and web. Guests retain existing access limits. AppView also publishes scheduled and imported records. External writers can change the same repository. Operators need to identify which part of delivery is delayed.

## 10. Current behaviour

An accepted command and a visible shared row can become available at different times. Some owner operations bridge that gap. Tap can acknowledge retained work before serving tables update.

## 11. Desired behaviour

For a healthy AppView, the first fresh eligible read after ordinary success reflects that write or a later valid change. This includes detail, profile, chronological feeds, relationship state, counts and existing database-backed search where applicable. Existing filters, safety holds and dependency rules still apply. Push delivery and expensive enrichment can finish later. Already open screens need no new real-time refresh mechanism.

## 12. Requirements

All rows are **Must** for the same release. The final column gives the source and verification for each decision.

| ID | Required outcome | Reason and trace |
|---|---|---|
| BR-001 | A maker and another eligible reader can complete the opening scenario with Tap unavailable. | G-001 · AC-001 |
| BR-002 | Release all supported paths together with a rehearsed whole-release recovery procedure. | Owner decision · AC-012 |
| FR-001 | Capture owner, operation, URI, accepted content identity where applicable and trustworthy commit evidence for each affected record. Resolve incomplete evidence before asserting order. | RULE-001 · AC-002 |
| FR-002 | Apply core reads before ordinary success and durably schedule deferred work. Preserve accepted outcomes during local failure and recover without resubmission. | RULE-002 · AC-001, AC-005, AC-006 |
| FR-003 | Match observations in either arrival order. Deduplicate effects at the logical action level, including across retries and backfills. | RULE-005, RULE-006 · AC-003 |
| FR-004 | Check the retained revision and deletion marker for the affected URI when applying any input or deferred job. Reject stale work, reconcile incomparable histories and preserve unrelated changes. | RULE-004 · AC-004, AC-008 |
| FR-005 | Enforce the same validation, owner lifecycle, moderation, image safety, membership, relationship and guest restrictions for every input. | RULE-003 · AC-007, AC-011 |
| FR-006 | Track missing observations from acceptance. A later comparable live revision from the same DID can prompt an early targeted read after accounting for filters, backfill and superseding writes. This signal alone proves neither delivery nor loss. At one hour ensure bounded verification is scheduled for unresolved writes without duplicating pending work. Close resolved work and retain the actual basis for resolution. | RULE-007 · AC-009, AC-010 |
| FR-007 | Keep stream-specific delivery state outside shared record ordering. Continue durable Tap ingestion, including unsolicited changes and actual delivery acknowledgements, independently of local command status. | RULE-008 · AC-003, AC-008, AC-011 |
| FR-008 | Cover every supported producer and operation, including atomic multi-record writes. Readers must never see an invalid intermediate relationship. | RULE-009 · AC-002, AC-012 |
| NFR-001 | Bound concurrent repair and queued duplicate work per owner. Honour provider retry delays and preserve capacity for normal writes. | G-002 · AC-010 |
| NFR-002 | Use Sentry application metrics and sampled AppView traces to distinguish delays across the write, indexing and reconciliation flow. Alert on sustained faults without exposing credentials, private content or high-cardinality identifiers. | G-003 · AC-013 |

## 13. Acceptance criteria

| ID | Requirements | Observable result |
|---|---|---|
| AC-001 | BR-001, FR-002, RULE-002 | Disconnect Tap. Publish a project on Flutter, refresh from web, open as a follower, reply, edit and link an update. Repeat with clients reversed. First fresh eligible reads agree across applicable surfaces in §11 without waiting for Tap. |
| AC-002 | FR-001, FR-008, RULE-001 | Exercise accepted, rejected and ambiguous writes, including a compound profile save. Only proven changes become shared. A concurrent edit between write and read-back is never attributed to the earlier command. Run both partial delivery orders and the external case in diagram B’s visibility rules. No dangling profile link appears. |
| AC-003 | FR-003, FR-007, RULE-003, RULE-005, RULE-006 | Deliver Tap first, last and repeatedly for a like, reply and mention. Observe one logical count change, notification and push job per eligible action. Historical backfill alone generates no fresh alert. Crash before durable receipt and verify redelivery. A matching event still completes outstanding work. |
| AC-004 | FR-004, RULE-004, RULE-006 | Apply create, edit and authorised removal where supported, then replay older events in stream order and release paused jobs in reverse. No rollback or resurrection occurs. A genuine later re-creation is handled normally. Equal revision with contradictory content triggers reconciliation. |
| AC-005 | FR-002, RULE-001, RULE-007 | Interrupt after PDS acceptance before local commit, then after local commit before response. Restart and retry the same command. Recover one publication and its effects. Unknown outcomes remain unresolved until proven. No second publication or false rejection occurs. Repeat without client intervention for scheduled work and with an intervening external change. |
| AC-006 | FR-002, RULE-002 | Stall push and enrichment workers. Core eligible reads still succeed. If core storage fails, preserve or recover command identity and expose the existing recoverable outcome without claiming reads are ready. Assert the §16 response on an open connection and same-key retries on both clients. |
| AC-007 | FR-005, RULE-003 | Compare local, live and repaired versions of blocked, guest-restricted, invalid, scan-pending and dependency-blocked records. Visibility and eligibility match, including while pending. Releasing a hold applies only the latest eligible state. |
| AC-008 | FR-004, FR-007, RULE-004, RULE-008 | Index A, B and C locally, then deliver A, B and C in order with duplicates and a delayed job for A. C stays visible throughout. Repeat with different delivery IDs and the same record evidence. After local revision 100, deliver revision 99 for a different URI, then an external edit and removal. All valid changes take effect. Local acceptance never advances Tap's cursor or implies repository completeness. |
| AC-009 | FR-006, RULE-005, RULE-007 | With a controlled clock, deliver a later live revision for an unrelated URI on the same DID. Verify early targeted checking is possible without marking the missing event received or lost. A different DID or a higher stream sequence alone cannot trigger that inference. Advance through one hour with no echo, both with and without a check in flight. Verify one outstanding check per unresolved write. Verify matching state, superseding edit, proven absence and ambiguous absence separately. Only proven outcomes close work. A late echo records actual delivery without repeating effects. Verify diagram C’s evidence rules across repeated CIDs, removals, recreation and missing commit metadata. |
| AC-010 | FR-006, NFR-001, RULE-007 | Simulate widespread lag, repeated writes per DID, throttling and restart. One active repository repair per DID at most, bounded global concurrency, retries respect backoff, ordinary writes progress and later live changes survive snapshot completion. |
| AC-011 | FR-005, FR-007, RULE-008 | Process a migration, deactivation and account deletion during pending work. Resolve the current host, invalidate stale owner work and prevent forbidden reappearance. Preserve existing identity and reactivation policy. |
| AC-012 | BR-002, FR-008, RULE-009 | Rehearse one upgrade with existing rows, queued jobs and in-flight commands. Demonstrate every applicable §15 path with Tap offline and after replay. Rehearse whole-release recovery preserving accepted writes, tombstones, outstanding work and Tap progress. Complete the §15 release record. |
| AC-013 | NFR-002 | Independently delay PDS, Tap and projection, including a moving cursor with stale events. Operators can distinguish each fault. Verify §18 arrival-order and unknown-time cases, including a failed projection. With Sentry enabled and test sampling forced on, check serialized metrics, traces and logs for the expected stages and absence of protected-value canaries. Repeat with each signal disabled and with export failing. Publication, Tap acknowledgements and repair outcomes remain unchanged. |

## 14. Edge cases

| ID | Case | Expected outcome |
|---|---|---|
| EC-001 | Content changes A → B → A | Distinct revisions remain distinct even when content CIDs repeat (FR-004). |
| EC-002 | Backfill contains only the final edit | Earlier versions can be superseded without fabricated receipts (FR-006). |
| EC-003 | PDS is unreachable or returns an ambiguous missing record | Retry safely. Do not infer deletion from transport failure or one inconclusive response (FR-006). |
| EC-004 | Tap confirms a write whose projection failed | Stop chasing the echo and continue local recovery (FR-002, FR-003). |
| EC-005 | Local and external changes race during migration | Revalidate current repository history before comparing revisions (FR-004, FR-005). |

## 15. Data, scope and cutover

Use the [indexer registry](../../../appview/internal/app/deps.go) as the coverage inventory. For each row, exercise each currently authorised create, update and removal, plus external ingestion. Inventory changes before release must be reflected in the evidence.

| Collections | Paths and observable effects |
|---|---|
| social.craftsky.feed.post | Posts, projects, updates, replies, quotes, edits, scheduled publication and integrated imports. Preserve original chronology and references under [ADR 022](../../adr/022-published-post-editing.md) and [ADR 030](../../adr/030-project-update-identity-and-post-links.md). |
| social.craftsky.feed.like, social.craftsky.feed.repost | Viewer action state, counts, feeds and eligible notifications |
| social.craftsky.actor.profile, app.bsky.actor.profile, app.bsky.actor.link | Onboarding, profile changes, pins, links and guest policy |
| social.craftsky.business.profile, social.craftsky.business.event | Business details, events and their eligibility |
| app.bsky.graph.follow, app.bsky.graph.block | Relationship state, counts, access and feed filtering |

Include owner-approved account deletion under existing safeguards. External-only writes such as a Bluesky cross-post outside this registry retain their existing handling. No new collection or PDS permissions are implied.

Persist command correlation, record and commit evidence, origin, acceptance time, projection outcome and time, actual Tap observation time, verification outcome and retry state. Reuse existing ledgers where possible. Keep delivery IDs distinct from internal work identifiers. Preserve durable recovery across the gap between remote acceptance and local commit.

Expect a database migration. Preserve existing rows and jobs, reconcile outstanding commands and avoid creating overdue expectations for historical data. No destructive rebuild. A rollback must retain new evidence and prevent older workers from applying stale changes. If the prior binary cannot do that, pause conflicting workers and recover forward before resuming them.

### Release record · BR-002

Before release, bind evidence to the previous and candidate builds, schema versions, fixture snapshot and agreed budgets. Enumerate collection × producer × authorised operation × applicable failure or replay variant. Include interactive Flutter and web, scheduled and manual publication, imports, compound saves, account deletion and external intake where applicable. Record test ID, result, evidence and reason for each exclusion. Reconcile against both the registry and actual producer entry points. A missing variant, unapproved budget, failed rehearsal or unsafe worker blocks the single cutover.

Compare latency under identical load. Record concurrency, retention and alert settings and verify deletion protection across cleanup. Exercise a stale worker holding pre-upgrade work against a newer edit and deletion. Prove incompatible workers are stopped or prevented from committing before recovery resumes. Record before and after counts and identities for commands, pending work, tombstones and stream progress.

## 16. UI, API and operations

### Command outcomes · FR-002

For keyed mutations, reuse the [existing pending response](../../../appview/internal/api/command_response.go) understood by [Flutter](../../../app/lib/shared/api/pds_mutation_contract.dart) and [web](../../../web-client/src/lib/api/transport.ts). When AppView can respond, pending means HTTP 202 with exactly `{"status":"ambiguous"}` and an integer `Retry-After` of 1–5 seconds. It describes an unfinished caller result. Keep the actual PDS outcome separately. Apply this check before replaying a cached terminal response.

| Outcome | Caller and recovery behaviour |
|---|---|
| Definitive rejection | Return the existing rejection. Preserve prior shared state. Do not retry as a pending publication. |
| Dispatch uncertain | Return pending. Recover using the original owner, command key, payload and selected record identity. Seek proof before deciding the outcome. |
| Accepted, local application incomplete | Return pending until core application or a durable policy decision completes. Recover local work only. If storage failed before recording acceptance, use the pre-dispatch journal to verify the original action. Never send a second publication to repair it. |
| Accepted, held by policy | Once restrictions and any follow-up are durable, finish with the endpoint’s existing accepted result under its visibility rules. Do not imply public availability, retry publication or bypass the hold. |
| Ready | Return the endpoint’s ordinary success after core reads and durable scheduling. Deferred enrichment and push may remain pending. |
| Proven acceptance superseded before recovery | Complete the original action once the newer eligible state or removal is applied. Preserve its original result identity under current access rules. Clients refresh current state and must not reinsert the old result over a newer version or removal. |

Both clients retain the same key for the same action across pending responses or lost connections, honour the retry interval and resume with the original payload. A new user action requires a new key. Preserve authentication and owner checks on retries. Background jobs retain their original job and command identity through lease expiry, reconcile without client intervention and settle once. For job-based endpoints keep the existing job response and apply these distinctions to the underlying publication. No new endpoint or CLI is proposed.

## 17. Security and privacy

Keep OAuth credentials server-side. Validate the authoritative host and owner, record identity and content before indexing. Apply existing lifecycle and visibility checks even during outages. Preserve quarantine and retention rules. A missing receipt grants no additional access or deletion rights.

## 18. Observability

**Sentry application metrics.** Measure command-to-acceptance, acceptance-to-core-readiness, Tap arrival relative to acceptance including Tap-first cases, and ingestion-to-projection delay. Track pending volume, oldest age, superseded versions, divergent records, throttling and failed repairs. Separate missing observations from blocked local work. Follow the [diagnostic guide](../../development/logging-error-reporting.md).

Measure the gap between the first durable live observation and the first direct acceptance response observed by AppView, using comparable timestamps. Use the absolute interval and a bounded order dimension (`tap_first`, `acceptance_first`, `same_time`, `unknown`). If either timestamp is unavailable or acceptance is reconstructed, omit the interval and report unknown timing. Preserve original timestamps on replay. Only an unresolved missing receipt contributes to pending age, never a zero sample. Only overdue unresolved observations contribute to receipt backlog alerts. A Tap-first race cannot by itself indicate lag. When the acceptance time is unavailable, schedule recovery from the first durable evidence of acceptance without attributing a fabricated duration to the PDS.

**Sentry traces.** Trace the AppView command through the PDS call, validation, ordering, core projection and commit. Trace Tap processing, targeted verification and repository repair as separate operations. Correlate them with the original write where safe context exists. End the request trace when the request finishes, even if the Tap event arrives hours later.

Keep metrics independent of trace sampling. Use bounded dimensions such as operation, source and outcome. Keep record URIs, DIDs, CIDs and correlation IDs out of metric labels. Exclude record bodies, credentials and raw URLs from telemetry. Respect the existing independent metrics and tracing settings. Sentry availability must never affect the write or recovery path.

Suggested starting points are a delay metric at one minute, a pipeline health check at five, targeted checks at fifteen when useful, and unresolved-work escalation at sixty. Alert on sustained backlog or repeated failure. Suppress redundant provider traffic during widespread incidents.

## 19. Risks

| ID | Failure | Mitigation |
|---|---|---|
| RISK-001 | Early visibility bypasses safety checks | Shared eligibility decisions and parity checks before release |
| RISK-002 | Replay overwrites current state or repeats notifications | Per-record ordering, durable effect identity and replay tests |
| RISK-003 | One release exposes all paths to the same fault | Full outage rehearsal, migration checks and whole-release recovery |
| RISK-004 | Added synchronous work increases latency | Measure before and after under load, defer nonessential processing |

## 20. Assumptions

- ASM-001 Some PDS responses may lack reliable commit evidence. Verification can delay those individual writes.
- ASM-002 The pending envelope in §16 is reusable for keyed commands. Verify every producer against that contract during planning and flag any incompatible caller before implementation.
- ASM-003 One hour is the initial unresolved-work threshold. It is independent of a successful write's visibility.

## 21. Open questions

No blocking product questions. Before release, set concurrency, retention, alert and latency budgets from measurements. Before implementation, map the §16 recovery contract to each caller and how each producer establishes ordering evidence.

## 22. Review status

Revised 17 December 2026 after owner-requested test design and review. High risk because shared visibility, lifecycle restrictions and duplicate prevention change together. Implementation still requires explicit approval.

## 23. Handoff to test design

Use this file as the baseline for `02-acceptance-tests.md`. Cover all rules and requirements via AC-001 through AC-013. Cross the §15 inventory with applicable producers, arrival orders, held dependencies and failure boundaries. Include unit ordering cases, PostgreSQL integration via `just test`, controlled PDS and Tap failures, Flutter and web reads, and upgrade and recovery rehearsals. Record external verification separately from simulated results.
