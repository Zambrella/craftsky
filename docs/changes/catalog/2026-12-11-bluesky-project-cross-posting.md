---
{
  "id": "2026-12-11-bluesky-project-cross-posting",
  "title": "Bluesky project cross-posting",
  "source": "docs/changes/2026-12-11-bluesky-project-cross-posting",
  "implementation": "implemented",
  "archive": "active",
  "components": ["app", "appview", "web-client"],
  "topics": ["composer", "oauth", "projects"],
  "keywords": ["Bluesky", "cross-post", "project card", "guest opt-out", "app.bsky.feed.post", "app.bsky.embed.external"],
  "summary": "Adds opt-in Bluesky sharing with an editable caption and a link card for new CraftSky projects and updates, including projects whose links require sign-in.",
  "currentDocs": [
    "docs/architecture.md",
    "docs/adr/017-granular-oauth-consent.md",
    "docs/adr/030-project-update-identity-and-post-links.md",
    "docs/operations/oauth-permissions.md"
  ],
  "code": [
    "app/lib/projects/widgets/project_composer_sheet.dart",
    "appview/internal/api/post_create.go",
    "appview/internal/api/project_bluesky.go",
    "appview/internal/auth/bluesky_consent.go",
    "web-client/src/lib/features/composer/ComposerWorkspace.svelte"
  ],
  "evidence": [
    "docs/changes/2026-12-11-bluesky-project-cross-posting/01-requirements.md",
    "docs/changes/2026-12-11-bluesky-project-cross-posting/02-acceptance-tests.md",
    "docs/changes/2026-12-11-bluesky-project-cross-posting/03-document-review.md",
    "docs/changes/2026-12-11-bluesky-project-cross-posting/04-coding-plan.md",
    "docs/changes/2026-12-11-bluesky-project-cross-posting/05-implementation-plan.md",
    "docs/changes/2026-12-11-bluesky-project-cross-posting/06-implementation-review.md",
    "docs/changes/2026-12-11-bluesky-project-cross-posting/07-ui-polish-notes.md"
  ],
  "supersededBy": [],
  "followUps": ["Verify real provider consent, the rendered Bluesky card, and assistive technology with the approved test identity (MAN-001 and MAN-002)."]
}
---

# Bluesky project cross-posting

The Flutter and web composers offer an optional Bluesky caption and project
card when an author publishes a new project or update immediately. AppView
uses a same-owner, create-only grant and checks account eligibility and existing
moderation restrictions on the accepted project. Authors can share the caption
and card on Bluesky even when the linked CraftSky page requires sign-in under
their guest setting. Routine image review and indexing can follow independently.
The PDS acknowledgement confirms success. CraftSky shows the outcome as status
text. If the share fails, the author sees a failure message, the project stays
published, and the share ends. The scope is limited to new project posts
published immediately.

The [document review](../2026-12-11-bluesky-project-cross-posting/03-document-review.md)
approved the requirements and test design for coding planning with notes on
the original eligibility checks, the single create attempt, and consent continuation.
The [coding plan](../2026-12-11-bluesky-project-cross-posting/04-coding-plan.md)
specifies the accepted-project handoff, a one-attempt receipt, and the
same-account consent and publication flow in both clients.
The [implementation evidence](../2026-12-11-bluesky-project-cross-posting/05-implementation-plan.md)
records the test results and the provider and device checks that remain.
The [implementation review](../2026-12-11-bluesky-project-cross-posting/06-implementation-review.md)
records the follow-up corrections and verification.
Its [guest-link policy decision](../2026-12-11-bluesky-project-cross-posting/06-implementation-review.md#guest-link-policy-decision)
supersedes the early requirement for guest access to cross-post.
The [parity pass](../2026-12-11-bluesky-project-cross-posting/07-ui-polish-notes.md)
aligns the editor, consent, and accepted project view across clients.
