---
{
  "id": "2026-11-10-project-linking-and-updates",
  "title": "Project linking and updates",
  "source": "docs/changes/2026-11-10-project-linking-and-updates",
  "implementation": "implemented",
  "archive": "active",
  "components": ["app", "appview", "web-client"],
  "topics": ["projects", "composer", "rich-text", "history"],
  "keywords": ["Link to project", "Project update", "makeUri", "previousUri", "project history", "link facets", "project name", "projectPin"],
  "summary": "Links exact project posts from regular posts and groups project updates by make for discovery, counts and history.",
  "currentDocs": ["docs/architecture.md", "docs/adr/030-project-update-identity-and-post-links.md"],
  "code": ["app/lib/projects", "appview/internal/api/project_history_store.go", "appview/internal/index/project_update.go", "web-client/src/lib/features/composer"],
  "evidence": [
    "docs/changes/2026-11-10-project-linking-and-updates/01-requirements.md",
    "docs/changes/2026-11-10-project-linking-and-updates/02-acceptance-tests.md",
    "docs/changes/2026-11-10-project-linking-and-updates/03-document-review.md",
    "docs/changes/2026-11-10-project-linking-and-updates/04-coding-plan.md",
    "docs/changes/2026-11-10-project-linking-and-updates/05-implementation-plan.md",
    "docs/changes/2026-11-10-project-linking-and-updates/06-implementation-review.md",
    "docs/changes/2026-11-10-project-linking-and-updates/07-ui-polish-notes.md"
  ],
  "supersededBy": [],
  "followUps": [
    "Verify spoken announcements and navigation with VoiceOver, TalkBack and a browser screen reader."
  ]
}
---

# Project linking and updates

The composer uses standard inline link facets and existing canonical
post URLs. A link opens its exact update. AppView uses an internal make
identity to group updates, count each make once and derive associated history
from eligible links. Project names stay optional. Both pickers and inline link
insertion share the project-name, pattern-name, and craft-and-date fallback.

The requirements and acceptance tests cover AppView, Flutter and web, including
the 10-make limit, visibility and deletion, draft/edit/schedule persistence and
the two Project update entry points. The AppView projection can rebuild grouping
and link associations from stored public records. Local PostgreSQL tests cover
the new read and write paths. Both client implementations are exercised with
local fixtures, including Flutter on iOS and Android and member and guest
browser journeys. The implementation plan records the validation and its limits.
The follow-up implementation review approved the fixes for history visibility,
link editing and quota, draft refresh, and project pins. The review records the
regressions and remaining verification notes. The New post update picker uses
the full-screen composer sheet and compact saved-post summaries on both clients.
Project details place compact history rows above and below the viewed update
with independent directional pagination.
During client rollout, owners using an older client see the original pinned
post. Updated clients opt into showing and unpinning from the latest update.
The pinned make appears once across profile pages for both clients.
