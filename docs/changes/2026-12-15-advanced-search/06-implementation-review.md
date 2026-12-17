# Implementation Review: CraftSky Advanced Search

## 16 December 2026 — Final recheck after migration 150

**Verdict — Approved.** Codex reviewed the current working tree against `52755dde`, including migrations 149 and 150. No new defects identified in the reviewed cases.

### Findings and traceability

- IR-015 (ASM-004, AC-005/006) is resolved. English WIP and stockinette searches find “works in progress” and “stocking stitches”. WIP rejects “works on progress”. The foreign-language, quoted phrase and exclusion controls passed.
- IR-016 (RULE-002, AC-005/012) is resolved. Both word orders retrieve “stocking and stich” after reliable matches on one-row pages. A separate All query with socks preserved the unaffected term's score and rejected the two-error fixture. Quoted phrases and inferred synonyms retained their stricter boundaries.
- The four earlier cases, recent-search identity, sort order, candidate cap and three migration round trips passed.

### Test evidence and risk

20 focused Go tests passed in AppView API and DB packages. Two temporary Go overlay probes checked additional combinations and measured 24 first-page SearchStore calls against 1,600 regular posts and 400 projects in isolated local PostgreSQL. Three runs per case covered scarf, scraf, blue scarf, WIP, stocking stitch, work in progress, excluding cotton and quoted blue scarf. Calls took approximately 17–245 ms. These are local store timings with a limit of 20, excluding HTTP response hydration and concurrent traffic. The earlier 136-test run was reviewed separately. Git diff whitespace checks passed.

No additional fixes or UI polish recommended for this scope. Production latency and larger datasets remain unverified. Keep the existing scaling follow-ups #477 and #478. No client or production operations were performed in this review.

---

## 16 December 2026 — Recheck of the four corrections

**Verdict — Changes required.** Codex reviewed the working tree against `52755dde`. Risk is medium. The four original reproductions pass. Two additional interactions affect result quality.

### Findings

| ID | Severity | Area | Finding | References | Required action |
|---|---|---|---|---|---|
| IR-015 | Important | English word forms | In isolated PostgreSQL comparisons, migration 148 scored “works in progress” for `wip` and “stocking stitches” for `stockinette` at 0.08 each. Migration 149 missed both. It disables English matching for every multiword alternative to prevent “work on progress” from matching. | ASM-004, AC-005, 000149_search_concepts.up.sql:40 | Preserve English word forms for meaningful words while requiring the actual intervening words in order in one value. Keep quoted and excluded phrases exact. |
| IR-016 | Suggestion | One-edit fallback | Advanced All `stocking stitch` missed “stocking and stich” while `stitch stocking` returned it. Both found “stocking stich”. Candidate validation and scoring replace the entire concept with a reconstructed phrase, dropping the new independent-word fallback. | RULE-002, search_matching_store.go:162–174, 000149_search_concepts.up.sql:26–35 | Carry the one corrected word into the independent branch for typed All expressions. Keep the candidate cap, one correction per query, reliable-first pagination and strict inferred synonyms. |

### Traceability and test evidence

IR-012, IR-013, IR-014 and the material-boundary case passed. Sixteen existing top-level Go tests passed across AppView API and database packages, including one-row pagination, recent identity, exact exclusions, explicit synonym scores and both migration round trips. Two temporary Go overlay probes exercised the real SearchStore and compared the two scoring functions on the same inputs. The probes were diagnostic and are outside the repository. No production, device, browser or fresh load measurements were made.

### Handoff and UI polish

Start with IR-015 in the English and craft-equivalence corpus. Retain “work on progress” and split materials as negative controls. For IR-016 test both input orders with one and two errors. Rerun search and migration suites. UI polish is unnecessary for these server-side cases.

---

## 16 December 2026 — Search relevance and query performance

**Verdict — Changes required.** Codex reviewed commit `52755dde` against its parent. Risk is medium. The query changes retain the existing sort choices. The main risk is which posts qualify when ordinary terms form a catalogue expression.

### Findings

| ID | Severity | Area | Finding | References | Required action |
|---|---|---|---|---|---|
| IR-012 | Important | All terms | With English captions, `work in progress` matched “work on progress” but missed “work still in slow progress”. Reordering to `in work progress` recovered the latter. The matcher replaces three words with a single phrase and English stemming drops the middle stop word. | RULE-002, AC-005, advanced_search_store.go:112, search_matching.go:41, 000148_search_relevance.up.sql:28 | Keep the ordinary All match as an alternative to a recognised expression. Require the full expression for alias credit. Retain WIP matches and strict quoted matching. |
| IR-013 | Important | Exclusions | A project with status Work in progress and no matching caption survived including and excluding the same quoted phrase. Positive matching sees the label, while exclusions see the stored identifier. This gap predates the change and remains in the rewritten path. | RULE-003, AC-006, UT-001, advanced_search_store.go:76, search_fields.go:263 | Include the exact displayed catalogue label in negative matching. Continue to omit aliases, ancestors, stemming and alt text. |
| IR-014 | Suggestion | Ranking | With both `sweater jumper` entered, a sweater caption earned 0.10 and a jumper caption 0.08. Reversing the terms reversed those scores. The first spelling wins group deduplication even when both are explicit. | AC-012, search_matching.go:57–72, search_scoring_test.go:43 | Give both explicit spellings full credit once per concept. Check order independence and recent-search identity. |

### Requirement and test traceability

AC-005/006 and AC-012 have coverage in the phrase, correction, engagement and ordered-request suites. The isolated PostgreSQL probe also showed that `stockinette` matched separate material entries `stocking` and `stitch`. The quoted-phrase boundary tests cover explicit quotes only. Preserve value boundaries when expanding multiword synonyms. Both clients preserve ordinary keyword order in the reviewed diff.

### Test evidence and risk

All 128 top-level tests selected by `go test -count=1 -v ./internal/api ./internal/db -run 'Search|Advanced|Recent'` passed against local PostgreSQL, including migration up, down and up again. The local fixture probe used the real SearchStore and a temporary Go overlay outside the repository. Reviewed existing EXPLAIN ANALYZE output for ranked searches. Correction plans ran once per independent term in the sampled plans. Broad searches still traverse eligible posts. No new production timing, installed-device or browser verification was performed. UI polish is unnecessary for these findings.

### Handoff back to TDD

Start with IR-012 using the two English captions plus WIP and a literal control. Check All, Any, quotes and one-row pagination. Add IR-013 with a status-only project and verify an alias alone does not exclude the project. Rerun the search and migration suites.

---

## 15 December 2026 — Earlier implementation review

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
