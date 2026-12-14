# TDD implementation for Bluesky project cross-posting

## Inputs

[Requirements](01-requirements.md), [acceptance tests](02-acceptance-tests.md), [document review](03-document-review.md), and [approved coding plan](04-coding-plan.md).

## Test order

| Slice | Tests | Requirements and acceptance criteria |
| --- | --- | --- |
| Primary acceptance and secondary failure | IT-004 | FR-005, FR-006, AC-009 |
| Exact card, policy, and one create | IT-001, IT-002, IT-005, IT-007 | BR-001, FR-003, FR-005, FR-006, NFR-001, RULE-002, RULE-003, AC-005, AC-006, AC-010, AC-011 |
| Final caption and disclosure | UT-001 to UT-004, IT-006, IT-009 | FR-002, FR-003, RULE-002, RULE-004, AC-003 to AC-006, AC-015 |
| Same-account consent | AT-005, IT-003, MAN-002 | FR-004, FR-006, RULE-003, AC-007, AC-008 |
| Client composition and eligible routes | AT-001 to AT-004, AT-006 to AT-008, REG-001, REG-002 | FR-001 to FR-007, RULE-001, RULE-004, AC-001 to AC-005, AC-009 to AC-013, AC-015 |
| Diagnostics and rendered card | IT-008, MAN-001 | NFR-002, BR-001, FR-003, AC-005, AC-014 |

## Execution log

- IT-004 reproduced the missing wire contract with a 400 for `blueskyCrossPost`. The HTTP fixture now verifies that secondary rejection keeps the 201 and original project URI. A primary rejection produces zero secondary publication calls. A failed receipt insert rolls back to a savepoint and leaves the accepted primary result durable.
- IT-001, IT-002, IT-005, and IT-007 exercise the production migrations and owner fence with PostgreSQL 16 and a recording PDS. A fresh project with an accepted cover sends the card before projection or routine image review. An opted-out owner or moderated project sends zero writes. The transport checks the live policy immediately before each authenticated request, including after a nonce challenge. A known matched or unusable cover yields a card with text metadata. Concurrent and abandoned reservations grant send authority once. Invalid acknowledgements and uncertain upstream results are terminal.
- UT-001 through UT-004 and IT-006 and IT-009 exercise the empty caption, 300 graphemes, 3,000 UTF-8 bytes, byte-indexed facets, disclosed sponsorship, and the exact accepted project URL. The card reuses the first accepted JPEG, PNG, or WebP image if it fits 1,000,000 bytes and has no known restriction.
- IT-003 verifies optional consent, same-owner approval, preservation of existing grants, denial, grant loss, device and session binding, and rollback of the consent migration. The OAuth transport fixture verifies that a DPoP nonce challenge can precede one submission. A 5xx or lost response after submission creates no retry.
- IT-008 inspects serialized AppView logs for the operation and verifies that the caption, project description, and upstream error message stay out of the sink.

## Runtime evidence

- AppView focused cross-post tests passed under the Go race detector. The PostgreSQL 16 auth, routes, and app suites passed. The 11 OAuth release-verifier fixtures passed. The broad race suite exposed a legacy rollback fixture that needed to remove the new receipt table before dropping its parent table. The full database package passed under the race detector after correcting the fixture. Every other package passed in the original broad run.
- Flutter passed 232 targeted tests and `dart analyze --fatal-infos`. The tests cover caption and card composition, optional selection, saved drafts, account-bound consent, and separate publication feedback. Both project-update journeys passed on the iPhone 18 Pro simulator. They verify ordinary publication and explicit Bluesky opt-in with a local AppView fixture. The standalone iPhone debug build launched and hot-reloaded successfully.
- The final web source passed formatting, lint, type checking, all 737 Vitest tests, and the eight Bluesky browser scenarios on both Vite and Workerd. The browser scenarios cover new projects and updates, edited captions, consent approval and refusal, draft and scheduling exclusions, and the accepted project detail while indexing catches up.
- The pre-final web browser matrices in `npm run test:release` passed on Vite and Workerd. Each runtime passed 674 authenticated cases with three skips, 160 guest cases, 12 public cases, and its beta subset. The final accepted-detail and sponsored-seed changes were included in the focused runtime runs and final build.

The transport fixtures use synthetic provider responses and local services. MAN-001 and the provider and assistive-technology portions of MAN-002 require the approved test identity and device environment. The native fixture ran on iOS. Android coverage comes from the shared Flutter tests. CraftSky's guest link becomes available when the ordinary public projection catches up.

The [implementation review](06-implementation-review.md) records the
correction pass and its regression evidence.
