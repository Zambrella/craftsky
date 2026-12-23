---
{
  "id": "2026-12-16-pds-write-indexing",
  "title": "Index CraftSky writes on PDS acceptance",
  "source": "docs/changes/2026-12-16-pds-write-indexing",
  "implementation": "partial",
  "archive": "active",
  "components": ["appview", "app", "web-client"],
  "topics": ["mutations", "ingestion", "idempotency"],
  "keywords": ["write-through", "Tap", "read-after-write", "repository repair", "Jetstream v2", "stream ordering"],
  "summary": "Implements part of the path to immediate shared reads for confirmed writes, Tap observation and bounded reconciliation in one release.",
  "currentDocs": ["docs/architecture.md", "docs/tap-ingestion-durability-flow.md"],
  "code": ["appview/internal/pdscommands", "appview/internal/ingestion", "appview/internal/api", "appview/internal/scheduledposts", "appview/internal/observability"],
  "evidence": ["docs/changes/2026-12-16-pds-write-indexing/01-requirements.md", "docs/changes/2026-12-16-pds-write-indexing/02-acceptance-tests.md", "docs/changes/2026-12-16-pds-write-indexing/03-document-review.md", "docs/changes/2026-12-16-pds-write-indexing/04-coding-plan.md", "docs/changes/2026-12-16-pds-write-indexing/05-implementation-plan.md", "docs/changes/2026-12-16-pds-write-indexing/06-implementation-review.md"],
  "supersededBy": [],
  "followUps": ["Complete the remaining producer, recovery, ordering, privacy and telemetry scenarios in the execution checklist. Verify release budgets and worker compatibility before cutover."]
}
---

The [draft](../2026-12-16-pds-write-indexing/01-requirements.md) proposes extending the
[existing command lifecycle](2026-09-17-unified-pds-record-mutations.md) to advance shared
reads on confirmed writes. It separates stream delivery order from per-record revision
checks and allows early verification when the same repository advances.
It specifies Sentry application metrics and traces for the write and recovery paths. The [acceptance specification](../2026-12-16-pds-write-indexing/02-acceptance-tests.md) covers one coordinated release. The [execution checklist](../2026-12-16-pds-write-indexing/05-implementation-plan.md) tracks partial local implementation and test evidence. Local tests cover concurrent profile and link reads, delayed deliveries, image holds, scheduled recovery, targeted verification, signed snapshot repair, stable absence on deletes, lost-response recovery without replay, historical notification suppression, verification cancellation after owner changes, mixed profile saves, late receipt validation and bounded cleanup of live observations. Cross-client journeys and operational rehearsal remain release gates.

The [document review](../2026-12-16-pds-write-indexing/03-document-review.md) records the five original findings and their resolution. The [coding plan](../2026-12-16-pds-write-indexing/04-coding-plan.md) maps producer recovery, shared fixtures and the single cutover to the acceptance cases.
