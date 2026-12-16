# Implementation Review: CraftSky Advanced Search

## Verdict

Status: Approved with notes  
Reviewer: Codex  
Date: 15 December 2026  
Risk level: Medium

## Summary

All ten reported regression cases are addressed. The second correction pass validates personal links before prompting, restores Flutter match defaults and keeps drafts separate from invalidated web results. No blocking defect was found in the reviewed corrections. Approval covers the local implementation. Installed-device and release verification remain open.

## Findings

| ID | Severity | Area | Finding | References | Required Action |
|---|---|---|---|---|---|
| IR-011 | Suggestion | Tests | The web link and recent destination round trip passed a review probe with the combined TD-008 criteria. The automated cases exercise smaller combinations. | UT-005, AC-015–016, web-client/src/lib/server/auth/advanced-search.test.ts, app/test/search/search_page_test.dart | Consider retaining one common TD-008 fixture across clients and AppView, including quoted text, Unicode, plus and ampersand. No correction required for this review. |

## Requirement And Test Traceability

- Requirements implemented: The reviewed changes cover FR-001, FR-007 through FR-012 and NFR-001 through NFR-003 for the cases below. The earlier implementation evidence for feed shortcuts, metadata, matching and catalogue controls remains in 05-implementation-plan.md.
- Tests implemented: Each prior finding has a regression case or direct verification below.

| Original finding | Re-review evidence |
|---|---|
| IR-001, AT-020 | Exact Go root keys and client checks reject the ambiguous author payload. Go request, Flutter widget, Vitest and four guest browser profiles cover it. |
| IR-002, IT-008 | TestAdvancedOrderReliable checks literal before corrected on one-row pages. The SQL order, seek and tiered cursor agree. |
| IR-003, AC-009, AC-012 | TestAdvancedOrderPublication checks divergent profile and publication dates on all four sorts. Advanced ordering and emitted timestamps use publication time. |
| IR-004, AT-014 | The mounted mute test covers edits before and during a delayed refresh and navigation after completion. |
| IR-005, AT-001 | Guest and member browser tests restore the unsubmitted draft. The member test also checks the four simple tabs. |
| IR-006, IT-011 | Widget and browser tests cover individual removal with unchanged submitted summary and request count. Web verifies the relevance reset. |
| IR-007, IT-008, AT-012 | TestAdvancedOrderTD007 compares exact sequences across two-row pages with five tied records. The rolling-window test rejects changed criteria. Playwright checks sort changes discard the cursor. |
| IR-008, AT-017, AT-020 | Go, Flutter and Vitest reject the six invalid personal definitions. Guest Playwright checks recovery without a public read or dialog and verifies a valid handoff. See advanced_search_request_test.go, search_page_test.dart, advanced-search.test.ts and guest-search.spec.ts. |
| IR-009, AT-016 | Flutter removes explicit empty keyword and hashtag modes before restoring the editor. The widget test opens a knitting-method link, edits it and asserts All and Any without a dropdown exception. See app/lib/search/pages/advanced_search_page.dart:100–105 and app/test/search/search_page_test.dart:48–78. |
| IR-010, AT-014, AC-019 | The active session owns separate editor and result entries. An invalidation drops rows and cursor. Only a completed page can be cached. Playwright covers refresh while editing, leaving before completion and muting from Home. See web-client/src/lib/features/social/AdvancedSearch.svelte:194–246, shell/page-history.ts:32–54 and web-client/tests/authenticated-tab-state.spec.ts:1508–1636. |

- Unplanned behavior: None identified in the correction pass. The web shell remains keyed by session ID in web-client/src/routes/+layout.svelte:36.
- Remaining gaps: Full scheduled publication through indexing, exhaustive catalogue cases, page-two scroll restoration, cross-client history and clipboard journeys, live OAuth and account switching, diagnostic canaries and installed iOS and Android launches remain partially verified. No failure is inferred from missing external evidence.

## Test Evidence

- Commands reviewed: The implementation record and local logs for focused AppView tests, Flutter analysis and tests, web checks, build, Vitest and Playwright. This review ran git diff --check and an in-memory Node probe of the current web modules. The full application suites were not repeated during review.
- Passing evidence: The probe round-tripped TD-008 through advancedLink and recentDestination, repeated it with literal plus and ampersand, and rejected six invalid combinations. Prior logs confirm focused Go tests, 286 Flutter passes and clean analysis, 769 web unit passes, 32 guest browser passes and 79 signed-in passes. The focused knitting tests also passed.
- Failing or skipped tests: No unresolved failure in the reviewed runs. Both autocomplete tests skipped in the ordinary browser run passed in the separate loopback diagnostic build. The normal build was restored.

## Risk Review

- Risk level: Medium, primarily from the cross-client and account-dependent release paths.
- Risk notes: Verify MAN-001 on installed builds, real sign-in cancellation and retry, and the remaining connected journeys before claiming end-to-end coverage. Measure broad, exclusion-only and typo-corrected PostgreSQL queries on representative data.
- Approval notes: IR-001 through IR-010 are closed for the reported cases. No source changes, commits or deployments were made during this review.

## UI Polish Recommendation

- Recommendation: Optional.
- Reason: No further behavior correction is required for the reviewed cases.
- Suggested polish notes: Check long chip wrapping, focus after removal and large-text layouts on small screens.

## Handoff Back To TDD Builder

- Required fixes: None identified.
- Suggested next failing test: None required. IR-011 is optional regression coverage.
- Verification to rerun: Use the outstanding connected and device scenarios above for release evidence.
