---
{
  "id": "2026-12-24-project-collections",
  "title": "Project Collections",
  "source": "docs/changes/2026-12-24-project-collections",
  "implementation": "proposed",
  "archive": "active",
  "components": ["app", "web-client", "appview", "lexicon"],
  "topics": ["projects", "profiles", "sharing"],
  "keywords": ["Collections", "project portfolios", "showcases", "masonry", "share cards", "makeUri"],
  "summary": "Proposes shareable, maker-curated project galleries with ordered profile covers and downloadable cards.",
  "currentDocs": ["docs/architecture.md", "docs/adr/030-project-update-identity-and-post-links.md"],
  "code": ["appview/internal/api/project_targets.go", "app/lib/profile/widgets/profile_tabs/profile_projects_tab.dart", "web-client/src/lib/features/social/Profile.svelte"],
  "evidence": ["docs/changes/2026-12-24-project-collections/01-requirements.md", "docs/changes/2026-12-24-project-collections/02-acceptance-tests.md", "docs/changes/2026-12-24-project-collections/03-document-review.md", "docs/changes/2026-12-24-project-collections/04-coding-plan.md"],
  "supersededBy": [],
  "followUps": ["Verify record capacity, durable recovery and scoped deletion during implementation."]
}
---

The [approved requirements](../2026-12-24-project-collections/01-requirements.md) describe one public record per collection and visibility checks for each referenced make and photograph. The [acceptance specification](../2026-12-24-project-collections/02-acceptance-tests.md) maps planned cases to the requirements. Execution, implementation and rollout remain pending.

The [document review](../2026-12-24-project-collections/03-document-review.md) records the approved decisions on unavailable entries, scheduled recovery and external collections. The repeat review cleared the documents for coding planning.

The [coding plan](../2026-12-24-project-collections/04-coding-plan.md) maps the cases to nine work packages and identifies schema, lifecycle and release checks.
