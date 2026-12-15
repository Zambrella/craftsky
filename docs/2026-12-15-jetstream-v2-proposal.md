# Should CraftSky replace Tap with Jetstream v2?

**Proposal, 15 December 2026.** Keep Tap on the European relay while we
test a collection-filtered Jetstream consumer alongside it. The first
question is whether we can receive every change CraftSky needs from
Frankfurt without maintaining a list of account IDs on the subscription.

## Why consider a change?

During the December indexing incident, Tap stayed connected and advanced
its cursor while falling more than three hours behind. In one sample it
skipped 65,743 of 65,787 incoming events. The European relay restored live
delivery and AppView indexed all 153 accepted writes we checked. It still
returns HTTP 404 for Tap's periodic profile directory scan. The live profile
signal continues to work, but a newly rebuilt Tap disk could miss existing
members. See the [recovery runbook](operations/production-render.md#european-relay-and-recovery).

[Jetstream v2](https://bsky.network/docs/jetstream/) can filter records
before they reach AppView. Using a hosted instance could eventually remove
the Tap service and its SQLite disk. AppView would take responsibility for
checkpoints, discovery, ordering and recovery. We would still depend on an
upstream stream, so we need to measure delivery lag through outages.

## Start with one subscription

Connect a Go consumer in AppView to a hosted v2 endpoint. Request these
collections without a DID filter.

| Filter | What AppView would do |
| --- | --- |
| `social.craftsky.*` | Discover profiles across the network and dispatch supported CraftSky records through the existing indexers. Ignore unregistered collections. |
| `app.bsky.actor.profile` and `app.bsky.actor.link` | Refresh shared profile data for tracked accounts. |
| `app.bsky.graph.follow` and `app.bsky.graph.block` | Apply graph changes using the same repository scope as Tap. |

The four shared collections bring in changes from the whole network.
Filter locally using a set of tracked DIDs rebuilt from durable state.
Collection filters only constrain commits. Handle identity, account and
sync events separately for relevant accounts. Measure their volume too.
If shared traffic is expensive, split those subscriptions by DID while
keeping global CraftSky discovery.

When a profile first appears, enqueue a verified PDS snapshot. This recovers
earlier follows, blocks and other records that arrived before we tracked
the account. Coordinate the snapshot with newer live revisions so a late
backfill cannot overwrite a newer record or resurrect a deletion.

## What needs to be reliable before cutover?

- **Trust.** Jetstream JSON lacks the repository proofs available to
  [Tap](https://github.com/bluesky-social/indigo/tree/main/cmd/tap).
  Decide explicitly which events can be trusted from a hosted operator.
  Treat uncertain deletes, account changes and sync discontinuities as
  triggers for [verified repository repair](../appview/internal/ingestion/repository_repair.go).
  Require authoritative evidence before removing data. A failed fetch or
  an incomplete archive is insufficient.
- **Delivery.** Adapt events to the existing [durable ingestion flow](tap-ingestion-durability-flow.md).
  Advance a PostgreSQL checkpoint only through events whose outcomes are
  durable. Resume inclusively, tolerate duplicates and preserve revision
  ordering. Keep replay from generating duplicate notifications. Jetstream
  checkpoints and Tap relay cursors belong to separate streams.
- **Recovery.** Use live lookback for short interruptions. Test
  [network replay](https://bsky.network/docs/jetstream-replay/) for longer
  gaps and historical profile discovery. Confirm API key access, metering
  and coverage before depending on the hosted archive. Retain PDS
  reconciliation for gaps and conflicting revisions.
- **Monitoring.** Track checkpoint progress, reconnects, replay age and
  time from accepted writes to indexed records. An idle filtered stream
  can be healthy. Test the difference between quiet traffic and a stalled
  connection.

## How to decide

1. Run a read-only comparison from Frankfurt against both hosted v2 regions.
   Keep Tap as the only writer. Compare record URIs, actions, revisions,
   CIDs and delivery times against AppView receipts. Report aggregates
   without logging record bodies or user identifiers.
2. Exercise reconnects, duplicate delivery, new members, historical replay,
   deletes and account transitions. Compare bandwidth, CPU, recovery time
   and archive costs with Tap. Investigate every unexplained missing event.
3. Proceed only after demonstrating complete recovery and agreeing on the
   verification policy. Record the decision in an ADR updating
   [ADR 016](adr/016-render-managed-production-infrastructure.md). Switch
   to one active writer with a tested rollback path. Preserve Tap's disk
   and verify its replay window before retiring it.

The PDS remains authoritative for public records. Flutter and the web
client would continue reading and writing through AppView.
