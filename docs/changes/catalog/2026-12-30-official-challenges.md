---
{
  "id": "2026-12-30-official-challenges",
  "title": "Official CraftSky challenges",
  "source": "docs/changes/2026-12-30-official-challenges",
  "implementation": "partial",
  "archive": "active",
  "components": ["app", "web-client", "appview"],
  "topics": ["feeds", "projects", "search", "sharing"],
  "keywords": ["CraftSky Challenges", "Manage Feeds", "Enter challenge", "hashtag", "Advanced Search"],
  "summary": "Adds scheduled official Home tabs backed by live project hashtag searches and permanent shareable feed links.",
  "currentDocs": ["docs/architecture.md", "docs/operations/official-challenges.md"],
  "code": ["appview/internal/api/challenges.go", "app/lib/challenges/challenges.dart", "web-client/src/lib/features/social/ChallengeInfo.svelte", "appview/internal/api/advanced_search.go", "app/lib/home/providers/home_feed_preferences_provider.dart", "web-client/src/lib/features/social/home-feeds.ts"],
  "evidence": ["docs/changes/2026-12-30-official-challenges/01-requirements.md", "docs/changes/2026-12-30-official-challenges/02-acceptance-tests.md", "docs/changes/2026-12-30-official-challenges/03-document-review.md", "docs/changes/2026-12-30-official-challenges/04-coding-plan.md", "docs/changes/2026-12-30-official-challenges/05-implementation-plan.md", "docs/changes/2026-12-30-official-challenges/06-implementation-review.md", "docs/changes/2026-12-30-official-challenges/07-ui-polish-notes.md"],
  "supersededBy": [],
  "followUps": ["Verify shared-backend persistence, device links, assistive technology and provider previews."]
}
---

The [revised requirements](../2026-12-30-official-challenges/01-requirements.md) preserve informal community hosting and describe operator-managed official challenges. Profile crafts control discovery. Hosts judge tagged projects manually. Published events become public at their start and remain reachable by link after closing.

The [acceptance specification](../2026-12-30-official-challenges/02-acceptance-tests.md) records owner approval of the four defaults and maps planned tests to each requirement. See the execution record for coverage and gaps.

The [document review](../2026-12-30-official-challenges/03-document-review.md) records the seven original findings and their resolution. The repeat review approved the revised documents for coding planning.

The [coding plan](../2026-12-30-official-challenges/04-coding-plan.md) maps AppView, Flutter and web work to the acceptance cases. The [implementation record](../2026-12-30-official-challenges/05-implementation-plan.md) separates local tests from external checks. See the [operator guide](../../operations/official-challenges.md) for SQL examples.

The [implementation review](../2026-12-30-official-challenges/06-implementation-review.md) records six original findings, three PR corrections and the remaining external verification.

The [UI polish notes](../2026-12-30-official-challenges/07-ui-polish-notes.md) cover empty feeds and the challenge dialog. The composer now shows the challenge icon followed by “Entering {challenge name}”.
