---
{
  "id": "2026-12-24-project-collections",
  "title": "Project Collections",
  "source": "docs/changes/2026-12-24-project-collections",
  "implementation": "partial",
  "archive": "active",
  "components": ["app", "web-client", "appview", "lexicon"],
  "topics": ["projects", "profiles", "sharing"],
  "keywords": ["Collections", "project portfolios", "showcases", "masonry", "share cards", "makeUri"],
  "summary": "Implements shareable, maker-curated project galleries with ordered profile covers and downloadable cards.",
  "currentDocs": ["docs/architecture.md", "docs/adr/034-project-collections.md", "docs/adr/030-project-update-identity-and-post-links.md"],
  "code": ["appview/internal/api/collection_reads.go", "appview/internal/api/collection_commands.go", "appview/internal/api/collection_publication.go", "app/lib/collections/gallery.dart", "web-client/src/lib/features/collections/Gallery.svelte", "app/lib/profile/widgets/profile_tabs/profile_projects_tab.dart", "web-client/src/lib/features/social/Profile.svelte"],
  "evidence": ["docs/changes/2026-12-24-project-collections/01-requirements.md", "docs/changes/2026-12-24-project-collections/02-acceptance-tests.md", "docs/changes/2026-12-24-project-collections/03-document-review.md", "docs/changes/2026-12-24-project-collections/04-coding-plan.md", "docs/changes/2026-12-24-project-collections/05-implementation-plan.md", "docs/changes/2026-12-24-project-collections/06-implementation-review.md"],
  "supersededBy": [],
  "followUps": ["Verify provider grants, recovery under interruption, Tap replay, device links, exports and accessibility before rollout."]
}
---

The [approved requirements](../2026-12-24-project-collections/01-requirements.md) describe one public record per collection and visibility checks for each referenced make and photograph. The [acceptance specification](../2026-12-24-project-collections/02-acceptance-tests.md) maps planned cases to the requirements. The [implementation log](../2026-12-24-project-collections/05-implementation-plan.md) separates local results from outstanding release checks.

The [document review](../2026-12-24-project-collections/03-document-review.md) records the approved decisions on unavailable entries, scheduled recovery and external collections. The repeat review cleared the documents for coding planning.

The [coding plan](../2026-12-24-project-collections/04-coding-plan.md) maps the cases to nine work packages and identifies schema, lifecycle and release checks.

The [implementation review](../2026-12-24-project-collections/06-implementation-review.md) tracks corrections for portable edits, viewer isolation, cover fallback and write recovery.

The [composer checks](../2026-12-24-project-collections/05-implementation-plan.md#composer-consistency-27-december-2026) cover shared inputs, the Projects screen with a single searchable list and inline ordering, preview, keyboard behaviour and confirmation before discarding edits.

The [photo picker revision](../2026-12-24-project-collections/05-implementation-plan.md#project-photo-selection-27-december-2026) uses Choose photo without a reset button and temporarily supersedes manual cover editing. The first visible project supplies the cover.

The December 29 revision aligns the requirements and acceptance cases with the first eligible cover, dedicated project picker and single-page share image editor. The gallery uses a compact read for up to 200 tiles. Owner editing loads alternative photographs separately. See the [review follow-up](../2026-12-24-project-collections/06-implementation-review.md#december-29-follow-up).

The [collection editor](../2026-12-24-project-collections/editor.png) and [project composer picker](../2026-12-24-project-collections/picker.png) show the web client with synthetic data. The Collections button beside Bluesky opens the multi-select picker and shows the number selected.
