---
{
  "id": "2026-12-15-advanced-search",
  "title": "Advanced search and regular post craft selection",
  "source": "docs/changes/2026-12-15-advanced-search",
  "implementation": "partial",
  "archive": "active",
  "components": ["app", "appview", "web-client"],
  "topics": ["search", "composer", "feeds"],
  "keywords": ["Advanced Search", "craft filters", "recent searches", "shared searches", "negative keywords", "custom feeds"],
  "summary": "Implements shared advanced search on mobile and web, optional crafts for regular posts, private recent searches and shareable links.",
  "currentDocs": ["docs/development/search-fields.md", "docs/development/home-feeds.md", "docs/adr/032-regular-post-craft-discovery.md"],
  "code": ["app/lib/search/pages/advanced_search_page.dart", "appview/internal/api/advanced_search.go", "web-client/src/lib/features/social/AdvancedSearch.svelte"],
  "evidence": ["docs/changes/2026-12-15-advanced-search/01-requirements.md", "docs/changes/2026-12-15-advanced-search/02-acceptance-tests.md", "docs/changes/2026-12-15-advanced-search/03-document-review.md", "docs/changes/2026-12-15-advanced-search/04-coding-plan.md", "docs/changes/2026-12-15-advanced-search/05-implementation-plan.md", "docs/changes/2026-12-15-advanced-search/06-implementation-review.md", "docs/changes/2026-12-15-advanced-search/07-ui-polish-notes.md"],
  "supersededBy": [],
  "followUps": ["Verify transport limits, publication paths, installed links and query cost during implementation and release checks. Track precomputed search fields in #477 and engagement counters in #478."]
}
---

The [search contract](../../development/search-fields.md) covers per-value phrase matching, ordered synonyms, ranking weights and page-level engagement. Sorting lives in the results app bar. New searches default to Most relevant with positive keywords or phrases and Latest otherwise. The [UI polish notes](../2026-12-15-advanced-search/07-ui-polish-notes.md) cover Flutter custom date fields. One All/Any control combines words, quoted phrases and hashtags. Chips preserve input order and recognise smart quotes. Exact keyword-to-tag matches receive a 25% relevance boost. Clear all filters now removes both draft and applied criteria, including the shared URL parameters. The [requirements](../2026-12-15-advanced-search/01-requirements.md) distinguish primary-only Home craft feeds from broader search matching. Named custom feeds and grid results are deferred. The requirements and assumptions were approved for test design. The [acceptance specification](../2026-12-15-advanced-search/02-acceptance-tests.md) describes planned coverage. The [implementation record](../2026-12-15-advanced-search/05-implementation-plan.md) separates local verification from pending device, publication and release evidence. The [implementation review](../2026-12-15-advanced-search/06-implementation-review.md) tracks the original seven regressions and three follow-up findings. The implementation record also covers the December 16 fixes for All terms, displayed label exclusions, synonym boundaries, explicit synonym scores, English word forms and separated typo matches. The [document review](../2026-12-15-advanced-search/03-document-review.md) confirms all six findings were addressed and the documents are ready for coding planning. The [coding plan](../2026-12-15-advanced-search/04-coding-plan.md) proposes reusing the existing optional post crafts and a shared search definition.
