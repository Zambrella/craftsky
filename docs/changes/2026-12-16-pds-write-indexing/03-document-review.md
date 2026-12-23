# Document review · Indexing on PDS acceptance

## Verdict

**Approved with notes** · High risk · Codex · 17 December 2026

## Summary

The [requirements](01-requirements.md) and [acceptance specification](02-acceptance-tests.md) agree on one release, immediate eligible reads, per-record ordering, continuing Tap ingestion and read-only recovery. The revised documents resolve all five original findings at the specification level. The original review is retained below for context.

## Re-review · 17 December 2026

| Original finding | Resolution checked | Verification in the revised specification |
|---|---|---|
| DR-001 · Closed | Diagram C distinguishes exact live delivery from current-state proof. A snapshot at 20 cannot supply a missing write revision at 12. Verification closes further checks without fabricating a receipt. | AC-009, IT-020 test repeated CIDs, late delivery, deletion, recreation and missing evidence. |
| DR-002 · Closed | §16 separates six outcomes. The keyed 202 body and retry interval agree with the server and both client parsers. Accepted work never requires a second publication. | AT-007 and IT-022/023 cover an open connection, lease expiry, loss of proof and supersession. |
| DR-003 · Closed | Diagram B protects known atomic groups and suppresses unsafe references even before the next event. External changes need no batch marker. | AT-002 and IT-021 distinguish eligible saves from removals and exercise both arrival orders, restart and later changes. |
| DR-004 · Closed | §18 distinguishes Tap-first, simultaneous, delayed and unknown timing. A failed projection has separate recovery evidence. | IT-018/019/024 check timing, trace boundaries, privacy and independent signal controls. |
| DR-005 · Closed | §§15 and 22 require a reproducible single cutover and distinguish design review from implementation approval. | IT-016/017/025 and MAN-002 require variant evidence, budgets, cleanup and old-worker protection. |

The recheck caught two ambiguities. Receipt matching now requires equal revisions within comparable history. Recovery scenarios distinguish a crash after durable acceptance from a crash where evidence is still unavailable. The latter cannot assert success without further proof.

## Original findings · resolved in the revision

### DR-001 · Critical · What counts as confirmation

**References** — RULE-004, RULE-005, FR-001, FR-006, diagrams B–C, EC-001/002, UT-002, IT-002/011/012.

A write at revision 10 can still be visible in a snapshot at 20. The [PDS transport](../../../appview/internal/pdscommands/pds_transport.go) distinguishes the observation bound from the write revision. [Repository repair](../../../appview/internal/ingestion/repository_repair.go) constructs a Tap-shaped event with a generated ID and snapshot revision. A real [Tap event](../../../appview/internal/tap/consumer.go) carries a record CID and revision but no commit CID. “Matching” is underspecified. Matching on URI and CID could confirm the wrong A in A → B → A. Requiring a commit CID from Tap would leave genuine deliveries unmatched.

**Required change** — Define direct acceptance, verified current state and actual delivery separately. For a confirmed commit, match live evidence by owner and URI, comparable commit revision, compatible operation and record CID when applicable. Specify removal matching and the fallback when write metadata is absent. Track historical delivery separately from confirmation of an exact mutation. Never derive a write revision or a Tap receipt from a repair snapshot. Allow verification to close recovery without inventing a receipt or scheduling perpetual rechecks.

**Prove it** — Add a case with A10, B11, A12 and a snapshot at 20 after an unrelated write. Deliver only A12 through backfill, then a delayed live A10. Assert both the visible version and each write's evidence, timestamps and pending work after each step. Repeat with a removal and recreation. A synthetic repair must produce no Tap ACK. Preserve independent application of other URIs.

### DR-002 · Critical · Accepted remotely, incomplete locally

**References** — RULE-002, FR-002, AC-005/006, §§16 and 20, AT-004, IT-007/008, GAP-001.

The documents promise a recoverable response while leaving its meaning open. The [server](../../../appview/internal/api/command_response.go) emits 202 for an ambiguous command. [Flutter](../../../app/lib/shared/api/pds_mutation_contract.dart) and [web](../../../web-client/src/lib/api/transport.ts) recognise a specific ambiguous body and retry header. Remote acceptance can be certain even while the shared read fails. A returned terminal result could tell both clients the write is ready too soon. AT-004 loses the response entirely, so it cannot catch a premature success response that actually reaches the client.

**Required change** — Add an outcome table for rejection, uncertain dispatch, confirmed but locally incomplete, policy-held, ready and superseded. Define what each caller sees, which identity it retains and what permits ordinary success. Prefer reusing the existing pending wire format where compatible while preserving confirmed acceptance internally. Specify safe resumption for background publishers and recovery without another PDS write. Keep policy holds distinct from retryable storage failures.

**Prove it** — Keep the connection open, fail local completion after PDS acceptance and inspect the actual response and subsequent same-key retries on both clients. Restart between retries. Assert one remote commit and no premature success. Repeat with a newer external edit or removal before recovery. The final read must respect the newer state. Include a scheduled publication whose worker restarts without a client retry.

### DR-003 · Important · Partial delivery of a compound change

**References** — FR-008, AC-002, AT-002, IT-003/016, diagram B.

The proposed decision flow processes one URI at a time. IT-003 pauses local steps but never delivers half of a compound change through Tap before the command returns. The [compound service](../../../appview/internal/pdscommands/compound_command_service.go) reads back individual records. Per-repository ordering cannot make several independent reads or projections atomic. A profile could point to a missing link, or the complete new pair could become visible only after the next Tap event.

**Required change** — Define visibility while related records are incomplete, including existing safety restrictions. Retain a safe complete view or suppress the unresolved relationship. Never retain a reference that has become forbidden. Clarify AT-002's old-or-new guarantee for an authorised local save versus external changes where the full operation set is unknown. Do not wait for Tap once the complete accepted local result is available.

**Prove it** — Deliver the profile first and the link first as separate variants. Pause before the second delivery, read from another session, crash, recover from the accepted batch with Tap offline, then replay both records. Repeat for reference removal and a racing replacement. Assert no dangling or forbidden relationship at any boundary and no stale restoration. Do not assume a stream batch-end marker.

### DR-004 · Suggestion · Separate elapsed time from lag

**References** — NFR-002, §18, IT-018, IT-019.

Define the timing origin when Tap arrives before the command response or acceptance is reconstructed later. Use a bounded arrival-order label and a known non-negative interval, with unknown timing kept separate. Test that a healthy Tap-first race cannot generate a false backlog alert. Include a trace of a failed projection as well as a delayed one.

### DR-005 · Suggestion · Make release evidence reproducible

**References** — BR-002, AC-012, IT-016/017, GAP-003/004, requirements §22.

Keep the single cutover. Expand the ten-row inventory into producer and permitted operation variants before release, including exclusions with reasons. Record which old-worker writes are prevented during recovery. Set measured budgets before running the release comparison. Update the stale “approval required before test design” note to record that the owner requested test design and review, with implementation still awaiting approval.

## Traceability review

- The initial request and later decisions are reflected in RULE-001 through RULE-009, FR-006/007 and NFR-002. Jetstream remains a possible future adapter.
- Compared the 13 criterion rows against the test matrix. All 9 rules, 2 business, 8 functional and 2 non-functional requirements appear. Each matrix entry refers to defined tests with corresponding criterion and requirement references.
- All 43 test IDs are represented, including 7 acceptance, 4 unit, 25 integration, 4 regression and 3 manual cases. The ten named collections match the [current registry](../../../appview/internal/app/deps.go). Each criterion’s linked tests collectively cover its listed requirement IDs. The resolution table records the behavioural checks beyond ID matching.

## Coverage review

The strongest checks are the follower's first fresh GET, ordered replay after newer local edits, leased work after restart, bounded recovery, and serialized Sentry output. The added cases now cover evidence, pending responses and compound races. MAN-001 through MAN-003 supplement automated cases with real provider, operator and Sentry evidence. No criterion relies solely on manual inspection. No proposed tests were executed in this review.

## Risk and approval review

High risk because a wrong decision can disclose restricted state, repeat a publication or silently lose recovery work across every producer at once. The owner authorised this review. No implementation, migration or deployment approval is implied.

## Coding plan readiness

**Ready for coding planning — Yes.** No open document blockers. During planning, map each producer to its evidence and recovery mechanism (GAP-001) and design the shared fixture (GAP-002). Existing client parsing alone does not establish retry behaviour. Confirm budgets and actual release-pair compatibility before release (GAP-003/004).

## Notes for next stage

Keep IT-001 as the first failing integration test. Follow with the three race cases before broadening the inventory. No general reordering queue or phased rollout is needed.
