# Regular post craft discovery

Accepted for implementation · 15 December 2026

[ADR 021](021-reserved-post-craft-metadata.md) reserved product use of the existing public post crafts. [Advanced Search](../changes/2026-12-15-advanced-search/01-requirements.md) now needs explicit classification of regular posts.

Allow authors to choose up to three distinct public crafts on a regular post. Use the existing unordered craft objects through drafts, scheduling and publication. Preserve unknown values and extensions. Do not derive them from hashtags, account preferences or project details.

Only the advanced craft filter reads these objects from regular posts. A missing or empty list matches no selected craft. Project matching uses the effective primary and additional project crafts under ADR 020. Home still uses the primary project craft alone. Simple keyword search, tag discovery and ranking remain unchanged.

This avoids a new collection, Lexicon revision, credential scope or rewrite. Validate query cost on the stored JSON projection before release.
