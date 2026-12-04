---
{
  "id": "2026-11-10-project-linking-and-updates",
  "title": "Project linking and updates",
  "source": "docs/changes/2026-11-10-project-linking-and-updates",
  "implementation": "proposed",
  "archive": "active",
  "components": ["app", "appview", "web-client"],
  "topics": ["projects", "composer", "rich-text", "history"],
  "keywords": ["Link to project", "Project update", "makeUri", "previousUri", "project history", "link facets", "project name"],
  "summary": "Plans inline links to exact project posts and grouping project updates by make for discovery, history and counts.",
  "currentDocs": ["docs/architecture.md"],
  "code": ["app/lib/projects", "appview/internal/index/craftsky_post.go", "web-client/src/lib/features/composer"],
  "evidence": [
    "docs/changes/2026-11-10-project-linking-and-updates/01-requirements.md",
    "docs/changes/2026-11-10-project-linking-and-updates/02-acceptance-tests.md",
    "docs/changes/2026-11-10-project-linking-and-updates/03-document-review.md",
    "docs/changes/2026-11-10-project-linking-and-updates/04-coding-plan.md"
  ],
  "supersededBy": [],
  "followUps": ["Review the proposed public record fields and coding plan before implementation."]
}
---

# Project linking and updates

The proposed flow uses standard inline link facets and existing canonical
post URLs. A link opens its exact update. AppView uses an internal make
identity to group updates, count each make once and derive associated history
from eligible links. Project names stay optional. Both pickers and inline link
insertion share the project-name, pattern-name, and craft-and-date fallback.

The requirements and acceptance tests cover AppView, Flutter and web, including
the 10-make limit, visibility and deletion, draft/edit/schedule persistence and
the two Project update entry points. The coding plan proposes the record and
projection design and identifies the first failing integration test. The
package documents planning and review evidence.
