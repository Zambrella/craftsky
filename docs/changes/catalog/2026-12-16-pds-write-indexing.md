---
{
  "id": "2026-12-16-pds-write-indexing",
  "title": "Index CraftSky writes on PDS acceptance",
  "source": "docs/changes/2026-12-16-pds-write-indexing",
  "implementation": "proposed",
  "archive": "active",
  "components": ["appview", "app", "web-client"],
  "topics": ["mutations", "ingestion", "idempotency"],
  "keywords": ["write-through", "Tap", "read-after-write", "repository repair", "Jetstream v2", "stream ordering"],
  "summary": "Proposes immediate shared reads for confirmed writes, Tap observation and bounded reconciliation in one release.",
  "currentDocs": ["docs/architecture.md", "docs/tap-ingestion-durability-flow.md"],
  "code": ["appview/internal/pdscommands", "appview/internal/ingestion"],
  "evidence": ["docs/changes/2026-12-16-pds-write-indexing/01-requirements.md", "docs/changes/2026-12-16-pds-write-indexing/02-acceptance-tests.md", "docs/changes/2026-12-16-pds-write-indexing/03-document-review.md", "docs/changes/2026-12-16-pds-write-indexing/04-coding-plan.md"],
  "supersededBy": [],
  "followUps": ["Implement the reviewed contract with test-first evidence after approval. Verify release budgets and worker compatibility before cutover."]
}
---

The [draft](../2026-12-16-pds-write-indexing/01-requirements.md) proposes extending the
[existing command lifecycle](2026-09-17-unified-pds-record-mutations.md) to advance shared
reads on confirmed writes. It separates stream delivery order from per-record revision
checks and allows early verification when the same repository advances.
It specifies Sentry application metrics and traces for the write and recovery paths. The [acceptance specification](../2026-12-16-pds-write-indexing/02-acceptance-tests.md) covers one coordinated release. No implementation, execution or deployment is recorded.

The [document review](../2026-12-16-pds-write-indexing/03-document-review.md) records the five original findings and their resolution. The [coding plan](../2026-12-16-pds-write-indexing/04-coding-plan.md) maps producer recovery, shared fixtures and the single cutover to the acceptance cases.
