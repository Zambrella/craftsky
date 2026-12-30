# Implementation review for official CraftSky challenges

## Verdict

**Approved with notes** · Codex · 30 December 2026 · Moderate residual risk

## Summary

The first pass found four issues. Retesting exposed a transaction spanning launch, repeated JSON-escaped links and invalid craft arrays. After the second correction pass, the final review found no remaining local blockers. The review covers the working tree and local evidence. Release checks still require real clients and external services.

## Findings

All six findings below are resolved. The actions describe the corrections verified in the repeat review.

| ID | Area | Finding | Required action |
|---|---|---|---|
| IR-001 | Important · IT-007, NFR-001 | Markdown repeats an entire link destination per styled fragment. A valid definition can exceed the public proxy's 2 MiB cap. | Bound link expansion and test large linked labels. |
| IR-002 | Important · IT-001, FR-001 | Migration 163 allows finite dates outside the RFC 3339 wire range. A single outlier can break discovery serialization. | Reject unrepresentable instants in PostgreSQL. |
| IR-003 | Important · AT-010, RULE-001 | Detail expiry on both clients adds transport delay. Overlapping web composer reads can restore a stale active banner after withdrawal. | Subtract elapsed time and discard superseded reads. |
| IR-004 | Important · AT-008, FR-007 | Flutter continuation awaits a refresh while the user can switch account or challenge. A mounted action alone is insufficient. | Bind continuation to its active viewer and event. |
| IR-005 | Important · IT-001, FR-008 | A transaction can rename or delete a scheduled event before launch and commit after another connection has seen it live. | Check the original identity at commit and prove the public pairing survives. |
| IR-006 | Important · IT-001, FR-001 | The supported-craft constraint admits repeated identifiers and multidimensional arrays, breaking single-craft defaults and permitting oversized detail payloads. | Require a flat set of unique crafts. |

## Requirement and test traceability

The [implementation record](05-implementation-plan.md) maps the [acceptance cases](02-acceptance-tests.md) to the approved [requirements](01-requirements.md). Rechecked the following boundaries against that record and the [coding plan](04-coding-plan.md).

- AC-001 through AC-005 cover ordinary hashtags, operator configuration, scheduled discovery, targeting and feed preferences. Migration 163, challenge routes and the two Home implementations keep discovery separate from direct access.
- AC-006 through AC-009 cover current project search, details, composer defaults and explicit guest continuation. Both clients use the existing project and search paths. Limits remain guidance for manual judging.
- AC-010 through AC-014 cover stable links, public metadata, safe presentation, viewer visibility and recovery. Guest browser tests exercise SSR and withdrawal. Native delivery and external preview caching remain separate checks.

## Test evidence

- IR-001. A styled link produced 4,684,357 bytes before correction. Repeated escaped references then produced 391,256 bytes. Both regression tests pass after emitting one label and budgeting JSON-encoded destinations. Excess formatting can fall back to plain text.
- IR-002, IR-005 and IR-006. The PostgreSQL tests initially allowed year 10000, a committed rename after another connection saw the original slug, and duplicate craft IDs. The updated migration rejects these inputs, preserves the original public pairing and also rejects nested arrays.
- IR-003. The slow-response test failed before accounting for elapsed time. Both clients now subtract request time. The web composer also cancels superseded checks on resume. Web passed 818 unit tests, Svelte checks, lint, formatting, production build, six authenticated browser cases and 12 guest cases.
- IR-004. The Flutter widget test reproduced consumption of a confirmed entry while the session was loading. The challenge, projects page and composer suites passed 54 tests. Fatal-info analysis passed. No running Dart debug process was available for hot reload.
- AppView passed challenge SQL generation, the complete challenge content and routes packages with the race detector, and Go vet for content, API and routes. Earlier full-suite evidence and skips are recorded separately in the implementation record.

## Risk review

Migration 163 is part of this unreleased change. Operators should keep deferred constraints enabled, use short transactions and preserve public identities during rollback. The [operator guide](../../operations/official-challenges.md) covers these limits. No Lexicon, entry register, new record write, production mutation or deployment was required.

Before release, verify the same account on both clients against a shared backend, live publishing and reindexing, cold and warm link delivery on iOS and Android (MAN-001), screen readers and enlarged text (MAN-002), and real preview providers (MAN-003). Browser fixtures cannot establish these outcomes.

## UI polish recommendation

Optional. Check long tab labels and the visual hierarchy of detailed Markdown rules at enlarged text sizes alongside MAN-002.

## Handoff back to TDD builder

No open correction requests. Record external results separately and reopen any failing scenario with a regression test.

## PR review follow-up

The review of commit 4e1f770 identified three additional regressions. Each failed locally before correction.

- AC-002. PostgreSQL now accepts an official tag of 64 ASCII characters and rejects 65. This aligns operator configuration with the client facet limit.
- AC-008. Flutter and web count material text after the description, project tags and patterns. Regression tests cover a material-only challenge tag in slots ten and eleven and draft restoration.
- AC-009. When the composer lookup finds the challenge has ended, web replaces the composer with the challenge feed and opens its details once. Browser tests cover signed-in entry and guest sign-in, including reload after closing the dialog.
