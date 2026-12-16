# Acceptance test specification: CraftSky Advanced Search

## 1. Test strategy

The user approved the [requirements](01-requirements.md) and ASM-001 through ASM-005 for test design. All cases below are planned, not executed. Use isolated synthetic fixtures, frozen clocks and stable record IDs. Compare exact sets unless order is specified. Reset state between variants.

Use Flutter widget tests with `app/test/search/fakes/fake_search_repository.dart` and Playwright request capture in `web-client/tests/authenticated-search.spec.ts` and `guest-search.spec.ts`. Run shared journeys on both clients where supported. Compare the same fixtures against real PostgreSQL using the corpus patterns in `appview/internal/api/search_improvements_acceptance_test.go`. Client mocks alone cannot prove visibility or indexing. Reserve manual checks for OS link dispatch.

## 2. Requirement coverage matrix

AT = acceptance, UT = unit, IT = integration, REG = regression, MAN = manual. Each case carries the requirement set for its cited criteria. Read cases together for full coverage of a criterion.

| Requirement | Criteria | Test IDs | Levels | Automation |
|---|---|---|---|---|
| BR-001 | AC-001, AC-002 | AT-001, AT-002, IT-001, REG-001, REG-002 | AT, IT, REG | Planned |
| BR-002 | AC-015, AC-016 | AT-015, AT-016, UT-005, IT-006, IT-007, IT-012, IT-013, REG-004, MAN-001 | AT, UT, IT, REG, MAN | Mixed |
| FR-001 | AC-001 | AT-001, REG-001 | AT, REG | Planned |
| FR-002 | AC-002 | AT-002, IT-001, REG-002 | AT, IT, REG | Planned |
| FR-003 | AC-003 | AT-003, IT-002 | AT, IT | Planned |
| FR-004 | AC-004 | AT-004, IT-001, IT-012, REG-002 | AT, IT, REG | Planned |
| FR-005 | AC-005, AC-006 | AT-005, AT-006, UT-001, IT-003, IT-012, REG-003 | AT, UT, IT, REG | Planned |
| FR-006 | AC-007, AC-008 | AT-007, AT-008, UT-002, IT-001, IT-004, IT-012 | AT, UT, IT | Planned |
| FR-007 | AC-009, AC-010, AC-011 | AT-009, AT-010, AT-011, AT-017, UT-003, IT-005, IT-012, IT-013 | AT, UT, IT | Planned |
| FR-008 | AC-012 | AT-012, UT-004, IT-008 | AT, UT, IT | Planned |
| FR-009 | AC-013 | AT-013, AT-016, AT-018, UT-004, IT-011 | AT, UT, IT | Planned |
| FR-010 | AC-014 | AT-014, REG-004 | AT, REG | Planned |
| FR-011 | AC-015 | AT-015, AT-016, UT-005, IT-006, IT-012, IT-013, REG-004 | AT, UT, IT, REG | Planned |
| FR-012 | AC-016, AC-017 | AT-016, AT-017, AT-018, AT-019, UT-005, IT-006, IT-007, IT-012, IT-013, REG-001, MAN-001 | AT, UT, IT, REG, MAN | Mixed |
| RULE-001 | AC-002, AC-003, AC-004 | AT-002, AT-003, AT-004, IT-001, IT-002, IT-012, REG-002 | AT, IT, REG | Planned |
| RULE-002 | AC-005 | AT-005, UT-001, IT-003, IT-012, REG-003 | AT, UT, IT, REG | Planned |
| RULE-003 | AC-006 | AT-006, UT-001, IT-003, IT-012 | AT, UT, IT | Planned |
| RULE-004 | AC-007, AC-008 | AT-007, AT-008, UT-002, IT-001, IT-004, IT-012 | AT, UT, IT | Planned |
| RULE-005 | AC-011, AC-017 | AT-011, AT-017, AT-018, AT-019, IT-005, IT-006, IT-007, IT-012, REG-001, MAN-001 | AT, IT, REG, MAN | Mixed |
| NFR-001 | AC-015, AC-016, AC-018 | AT-015, AT-016, UT-005, IT-006, IT-007, IT-008, IT-009, IT-012, IT-013, REG-004, MAN-001 | AT, UT, IT, REG, MAN | Mixed |
| NFR-002 | AC-018, AC-019 | AT-019, IT-008, IT-009, IT-012, IT-013, REG-003 | AT, IT, REG | Planned |
| NFR-003 | AC-020 | AT-020, UT-006, IT-010 | AT, UT, IT | Planned |

## 3. Acceptance scenarios

All scenarios have Must priority and acceptance level. Run the sharing scenarios web to mobile and mobile to web.

### AT-001 — Switch modes

BR-001, FR-001 · AC-001 · Flutter widgets and Playwright

```gherkin
Scenario: Switch modes
  Given I type linen in simple search
  When I enable Advanced
  Then linen carries into the builder and returning to simple search lets me submit it in Posts, Projects, Profiles and Tags
```

### AT-002 — Start from Embroidery Home

BR-001, FR-002, RULE-001 · AC-002 · Flutter widgets and Playwright

```gherkin
Scenario: Start from Embroidery Home
  Given TD-001
  When I open Embroidery Home
  Then only E appears and the header offers sorting and Search without a Filters action
  When I open Search and submit its Embroidery and Projects preset
  Then E and J appear once each without regular posts
```

### AT-003 — Classify regular posts

FR-003, RULE-001 · AC-003 · Flutter and web composer suites

```gherkin
Scenario: Classify regular posts
  Given I compose U, R and D from TD-001 and reopen D as a draft
  When I verify both choices survived and publish all three
  Then after indexing, Knitting finds R and D, Crochet finds D and neither finds U among regular posts
```

### AT-004 — Browse without words

FR-004, RULE-001 · AC-004 · Flutter widgets and Playwright

```gherkin
Scenario: Browse without words
  Given TD-001 and no search text
  When I submit Knitting and Crochet together for each post type
  Then All returns J,R,D once each, Regular R,D and Projects J, and clearing crafts with Last 7 days and All also finds U
```

### AT-005 — Combine words and tags

FR-005, RULE-002 · AC-005 · Flutter widgets and Playwright

```gherkin
Scenario: Combine words and tags
  Given TD-002 with linen and dress plus tags summer and handmade
  When I submit All terms and then Any terms
  Then only A matches first and A, B, C and D match second

Scenario: Preserve chip order and exact phrases on web and mobile
  When I enter #hashtag, word, “exact phrase”
  Then I see three chips in that order
  And straight quotes give the same three terms
  And both inclusion and exclusion phrases reach search as one quoted term each
  And Edit filters keeps the text I entered after submitting locally
```

### AT-006 — Veto a match

FR-005, RULE-003 · AC-006 · Flutter widgets and Playwright

```gherkin
Scenario: Veto a match
  Given TD-003 and no positive terms
  When I submit the exclusion wool
  Then only the whole-word caption and material hits disappear, leaving woolly, the typo and alt-only hits
```

### AT-007 — Select project filters

FR-006, RULE-004 · AC-007 · Flutter widgets and Playwright

```gherkin
Scenario: Select project filters
  Given All posts without craft restrictions
  When I choose Finished
  Then Projects becomes selected and shared controls remain available
  When I select Knitting and a knitting method, then switch to Regular
  Then Knitting remains selected and all project controls are hidden and cleared
  When I switch to All
  Then the shared and knitting controls reappear without Finished or a selected method
  When I select Finished again and switch directly from Projects to All
  Then Finished is cleared and the controls stay visible
```

### AT-008 — Change crafts

FR-006, RULE-004 · AC-008 · Flutter widgets and Playwright

```gherkin
Scenario: Change crafts
  Given Finished and a knitting method are active
  When I add Crochet or replace Knitting with Crochet in separate runs
  Then an explanation appears, Finished remains and the method clears from controls, summary and next submission even after returning to Knitting
```

### AT-009 — Move the time window

FR-007 · AC-009 · Flutter widgets and Playwright

```gherkin
Scenario: Move the time window
  Given a Last 7 days link based on TD-004
  When I open it two days later
  Then the six-day-old post has aged out and a newer post appears, while a reversed custom range shows an error without submitting
```

### AT-010 — Choose media

FR-007 · AC-010 · Flutter widgets and Playwright

```gherkin
Scenario: Choose media
  Given TD-005 with Last 30 days selected
  When I submit Any, Has images or video, Has images, Has video and Text only
  Then the respective sets are IVTLQ, IV, I, V and TLQ
```

### AT-011 — Include myself

FR-007, RULE-005 · AC-011 · Flutter widgets and Playwright

```gherkin
Scenario: Include myself
  Given TD-006 and I am Alex searching Last 7 days
  When I submit Everyone, People I follow and My posts
  Then I see Alex, Bea and Cam, then Alex and Bea, then Alex alone, and adding Has images to People I follow leaves only Alex
```

### AT-012 — Order results

FR-008 · AC-012 · Flutter widgets and Playwright

```gherkin
Scenario: Order results
  Given TD-007 matching a positive keyword
  When I compare the default with each selectable sort
  Then Most relevant is the default and all four orders match TD-007
  And the results app bar offers sorting while the editor has no sort field
  And changing sort starts at page one with the applied criteria
  And tag-only and filter-only searches default to Latest and explain why Most relevant is disabled
```

### AT-013 — Submit deliberately

FR-009 · AC-013 · Flutter widgets and Playwright

```gherkin
Scenario: Submit deliberately
  Given a blank editor with request capture enabled
  When I edit words, craft and date and wait beyond suggestion debounce
  Then no count or result request occurs until Show results, which displays list cards and the submitted summary
```

### AT-014 — Keep my place

FR-010 · AC-014 · Flutter widgets and Playwright

```gherkin
Scenario: Keep my place
  Given I scroll to a known card on page two
  When I open it and go back
  Then the same card and offset, earlier results and criteria return and the search survives a visit to Home
```

### AT-015 — Revisit private history

BR-002, FR-011, NFR-001 · AC-015 · Flutter widgets and Playwright

```gherkin
Scenario: Revisit private history
  Given Alex has a simple recent entry and submits TD-008 with two results per page
  When I add the newest eligible post N and reopen the advanced entry from its readable summary
  Then all criteria and Oldest are restored and the search runs automatically from P1 and P2
  When I traverse the remaining pages
  Then I see P3, B, P4 and N in that order with N exactly once on the final page
  When I remove the advanced entry and reload history
  Then the simple entry remains and the advanced entry is absent
```

### AT-016 — Share only submitted criteria

BR-002, FR-012, NFR-001, FR-009, FR-011 · AC-016, AC-013, AC-015 · Both client route suites and MAN-001

```gherkin
Scenario: Share only submitted criteria
  Given TD-008 on page two with an unsent edit
  When I copy the results link and open it in the other client
  Then the submitted search runs on page one, the edit is absent from link and history and no cursor, sender ID, history ID or credential is encoded
```

### AT-017 — Resolve personal links

FR-012, RULE-005, FR-007 · AC-017, AC-011 · Both client route suites and MAN-001

```gherkin
Scenario: Resolve personal links
  Given Alex shares each personal scope from TD-006 with a guest
  When the guest opens the link and signs in as Cam when prompted
  Then no public fallback runs, the other filters survive and My posts returns Cam while People I follow returns Cam and Alex
```

### AT-018 — Search as a guest

FR-012, RULE-005, FR-009 · AC-017, AC-013 · Guest Playwright

```gherkin
Scenario: Search as a guest
  Given I am signed out on web
  When I create, run, edit, resubmit and share a public search
  Then a second guest can open the updated search without sign-in and neither session reads or writes private history
```

### AT-019 — Change identity safely

FR-012, RULE-005, NFR-002 · AC-017, AC-019 · Flutter widgets and Playwright

```gherkin
Scenario: Change identity safely
  Given Alex has history and a personal search request in flight
  When I switch to Cam before Alex's response arrives
  Then neither delayed results nor Alex's recent entries appear for Cam
```

### AT-020 — Recover from a broken link

NFR-003 · AC-020 · Flutter widgets and Playwright

```gherkin
Scenario: Recover from a broken link
  Given a link contains a valid craft and an unsupported criterion
  When I open it
  Then an explanation and edit or reset action appear without a broader request, and reset restores blank defaults
```

## 4. Unit test cases

| ID | Requirements | Criteria | Setup and action | Expected result | Target |
|---|---|---|---|---|---|
| UT-001 | FR-005, RULE-002, RULE-003 | AC-005, AC-006 | Use TD-003 with "Sophie Scarf" contiguous, reversed, separated and split between fields. Include and exclude the same term or tag. | Only the contiguous single-field occurrence matches the phrase. Exclusion wins, including for tags. No negative alias, stemming or typo expansion. EC-001, ASM-004. | Go matching |
| UT-002 | FR-006, RULE-004 | AC-007, AC-008 | Compare every enabled craft to the section 12 filter reference, then zero and two crafts. | Exact controls including subtypes, shared-only Spinning, no stale methods. Shared criteria persist while Projects remains active. | Dart models and Vitest |
| UT-003 | FR-007 | AC-009 | Exercise TD-004 across all presets and a local custom range spanning a clock change. | Inside points only, Any time admits all. Include both endpoint days, exclude adjacent dates. Rolling calendar periods follow ASM-002. | Go date logic and client models |
| UT-004 | FR-008, FR-009 | AC-012, AC-013 | Remove last positive word with relevance selected, then clear all and add a negative tag. | Latest applies on submission. Reset clears everything and disables submission. Exclusion alone enables it. EC-003, ASM-001. | Dart and Vitest |
| UT-005 | BR-002, FR-011, NFR-001, FR-012 | AC-015, AC-016 | Round-trip TD-008 through history and link encoding with duplicates, literal plus and ampersand. | Equivalent sets, modes, text and sort without double decoding or private fields. No pending edits. EC-004. | Dart, Vitest and Go |
| UT-006 | NFR-003 | AC-020 | Try the agreed maximum and one over for length and count limits, plus unknown enum values. | Valid boundary inputs survive. Others give bounded errors without truncating or ignoring criteria. EC-007. | Request and link parsers |

## 5. Integration test cases

| ID | Requirements | Criteria | Setup and action | Expected result | Target |
|---|---|---|---|---|---|
| IT-001 | BR-001, FR-002, RULE-001, FR-004, FR-006, RULE-004 | AC-002, AC-004, AC-007 | Seed TD-001. Compare Home and advanced results, then require E's embroidery method. | Knitting Home contains J, Embroidery Home contains E. Advanced Embroidery Projects finds both, requiring the method returns only E. EC-002. | Go project store |
| IT-002 | FR-003, RULE-001 | AC-003 | Seed J and E separately. Publish only U, R and D from TD-001 via direct, reopened draft and supported scheduled paths in isolated runs. Replay indexing events. | Each regular post appears once with its explicit set. J and E remain the only projects. U stays unclassified despite a knitting profile and hashtag. EC-006. | Publication API and indexer |
| IT-003 | FR-005, RULE-002, RULE-003 | AC-005, AC-006 | Run TD-002 and TD-003 for guests and members. Exclude a tagged match, then a phrase. Try contradictory terms. | AT-005 and AT-006 sets agree. Plain text never satisfies a tag. Excluded tag alone vetoes, phrase removes only contiguous hits. Positive alt matching remains. Empty list permits recovery by editing. | Go search corpus and client empty states |
| IT-004 | FR-006, RULE-004 | AC-007, AC-008 | Seed one project splitting difficulty and self-drafted across patterns and another satisfying both on one pattern. Select two statuses. | Only same-pattern matches qualify. Either selected status passes. No obsolete craft details reach the request. | PostgreSQL and client contract |
| IT-005 | FR-007, RULE-005 | AC-009, AC-010, AC-011 | Combine TD-006 with media and date restrictions. Repeat personal requests anonymously. | Intersection matches AT-011. Anonymous personal requests return no records and require sign-in. | Go handlers and store |
| IT-006 | BR-002, FR-011, NFR-001, FR-012, RULE-005 | AC-015, AC-017 | Save TD-008 as Alex. Try listing and deleting as Cam and guest. Reload as Alex. | Neither can read or delete Alex's entry. Owner can rerun and remove it. No history in public records. | History API and database |
| IT-007 | BR-002, FR-012, NFR-001, RULE-005 | AC-016, AC-017 | Open TD-008 across both clients. Cancel sign-in, then retry as Cam. Edit after restoration. | Cancel shows no personal results. Retry runs immediately for Cam, without resolving Alex's network. Edits wait for submission. EC-005, ASM-005. | Route adapters and API |
| IT-008 | NFR-001, NFR-002, FR-008 | AC-018, AC-012 | Page TD-007 two at a time for all sorts. Reuse a cursor after changing criteria or sort. | Concatenated IDs equal full stable order without gaps or repeats. Mismatched cursor rejected. Client starts fresh at page one. | Go cursor and client pagination |
| IT-009 | NFR-002, NFR-001 | AC-019, AC-018 | Interleave TD-009 ahead of eligible rows. Compare direct, shared and authenticated recent searches with ordinary keywords. | Only eligible IDs and suggestions for this viewer occur, including later pages. Hidden rows do not consume page slots. | PostgreSQL privacy suite |
| IT-010 | NFR-003 | AC-020 | Send TD-010 to public and authenticated handlers and open malformed links. Capture serialized logs, error reports, analytics and external referrers. | No widened query, raw canaries, encoded equivalents or private URLs. Allowed operation and failure class present in test diagnostics. Safe edit or reset offered. | Go handlers, Flutter sinks and web request capture |
| IT-011 | FR-009 | AC-013 | Remove a craft from an applied word and craft search, then resubmit. Clear all and inspect the empty draft before entering only a date and submitting. | Clear all restores defaults, disables Show results and sends no request. The summary, Hide filters, Copy search link, cards and pagination disappear. The URL resets to /search/advanced. Reload and tab return keep the form blank. First request retains only the word, second only the date. Neither edit issues counts. | Flutter fake and Playwright request capture |
| IT-012 | FR-004, RULE-001, FR-005, RULE-002, RULE-003, FR-006, RULE-004, FR-007, RULE-005, BR-002, FR-011, NFR-001, FR-012, NFR-002 | AC-004, AC-005, AC-006, AC-007, AC-009, AC-010, AC-011, AC-015, AC-016, AC-017, AC-018, AC-019 | At T run TD-008 without N through direct submission, own recent entry and Alex's copied link. Repeat as Cam using Cam's own history. Traverse every page on both clients against seeded AppView. | Alex sees exactly P1, P2, P3, B, P4. Cam sees exactly P1, P2, P3, C, P4. Every entry path reproduces the order and rejects all altered copies. | Flutter and web journeys with PostgreSQL |
| IT-013 | FR-007, BR-002, FR-011, NFR-001, FR-012, NFR-002 | AC-009, AC-015, AC-016, AC-018 | Alex starts TD-008 without N at T. After page one advance the clock five minutes and finish paging. Open the original link and recent entry as independent fresh runs. | Page one is P1, P2. Continuing returns P3, B then P4, even though P3 has just aged out. Each fresh run returns only B, P4. Freeze the date window only, never viewer permissions. | AppView cursor and PostgreSQL with controlled clock |

## 6. Regression tests

| ID | Requirements | Criteria | Setup and action | Expected result | Target |
|---|---|---|---|---|---|
| REG-001 | BR-001, FR-001, FR-012, RULE-005 | AC-001, AC-017 | Exercise simple search and guest typing and clear. | Existing tabs and signed-in suggestions work. Guests make no private discovery or history requests. | Flutter widgets and Playwright |
| REG-002 | BR-001, FR-002, RULE-001, FR-004 | AC-002, AC-004 | Revisit Home after changing advanced criteria and sort. | Chronological and popular feeds retain primary-only membership and sorting. No regular posts appear in craft feeds. | Home clients and Go store |
| REG-003 | FR-005, RULE-002, NFR-002 | AC-005, AC-019 | Compare ordinary words, misspellings, historical catalogue records and reply-only matches to current baseline. | No automatic spelling or synonym expansion. Structured aliases and top-level eligibility remain. Replies and private fields stay absent. | Go search corpus |
| REG-004 | FR-010, BR-002, FR-011, NFR-001 | AC-014, AC-015 | Open simple recent entries after deleting an advanced entry and navigate back. | Existing destinations and unrelated history remain intact. | Recent providers and web navigation |

## 7. Test data

Each row is a separate corpus. All posts are visible top-level records unless explicitly restricted.

| ID | Fixture | Used by |
|---|---|---|
| TD-001 | Published yesterday. J is a Knitting jumper with additional Embroidery and no embroidery details. E is primary Embroidery with an enabled method. Regular posts U (no craft, #knitting), R (Knitting), D (Knitting and Crochet). Include an older unclassified record in the upgrade variant. | AT-002–004, IT-001–002 |
| TD-002 | A has linen dress and both #summer and #handmade. B has linen and both #summer and #handmade. C has linen dress and untagged summer handmade. D has both tags and neither word. | AT-005, IT-003 |
| TD-003 | Separate WOOL caption, wool material, woolly, wopl and alt-only wool records. For a separate phrase run use Sophie Scarf, Sophie red Scarf, reversed words and split title/material. Tag only the contiguous match #gift. | AT-006, UT-001, IT-003 |
| TD-004 | Freeze 15 December 2026 noon Europe/London. Place records one minute either side of 24h, 7d, 30d, three calendar months and one calendar year ago. Add a six-day-old post and another after advancing two days. Custom dates 24–26 October 2026 with records just inside and outside local midnight boundaries. | AT-009, UT-003 |
| TD-005 | Yesterday's I attached image, V attached video, T plain text, L link preview only and Q quote only. L and Q have text but no attached media per ASM-003. | AT-010 |
| TD-006 | Alex follows only Bea. Cam follows only Alex. Yesterday Alex and Cam posted images and Bea posted text. Bea also has a 10-day-old image. Share with Last 7 days. | AT-011, AT-017, IT-005 |
| TD-007 | Three keyword hits X,Y,Z newest first. Set engagement so existing popularity gives Y,Z,X and field matches so relevance gives Z,X,Y. Verify reference scores before use. Oldest is Z,Y,X. For pagination add five tied distinct records with identical timestamps, engagement and text. | AT-012, IT-008 |
| TD-008 | Legacy shared definition with independent modes. Projects, Knitting, Finished, Any keywords including "Sophie Scarf" and café, All tags #summer and #handmade, exclude baby and #gift, Last 30 days, images, People I follow, Oldest. Use the corpus below. Add N only in AT-015. | AT-015–016, UT-005, IT-006–007, IT-012–013 |
| TD-009 | Independently seed blocked, muted, moderation-hidden, language-ineligible and guest-opted-out rows among eligible controls. Use a distinctive near-match word in restricted rows. Derive expected IDs separately for guest and each member under current policies. | IT-009 |
| TD-010 | Synthetic query, negative term, URL and private history canaries. Mutate one input at a time with malformed escaping, unknown option, excessive count or length. Include valid controls. | IT-010, AT-020 |

### TD-008 corpus and expected results

Freeze T at 15 December 2026, 12:00 UTC. Use two records per page. Alex follows only Bea. Cam follows only Alex. All records are equally visible to both viewers. Each passing project is finished, has primary craft Knitting, an attached image, both required hashtags and neither exclusion. Use only the indicated keyword in its title. Keep all other searchable fields neutral.

| ID | Author | Published | Keyword |
|---|---|---|---|
| P1 | Alex | T minus 30 days plus 1 minute | Sophie Scarf |
| P2 | Alex | T minus 30 days plus 2 minutes | café |
| P3 | Alex | T minus 30 days plus 3 minutes | Sophie Scarf |
| B | Bea | T minus 8 days | café |
| C | Cam | T minus 7 days | Sophie Scarf |
| P4 | Alex | T minus 1 day | café |
| N (history insertion only) | Alex | T | Sophie Scarf |

For IT-012 and IT-013 seed separate copies of P4, changing only one condition per copy. Give each copy a distinct ID. Remove the keyword, omit #summer, omit #handmade, add the word baby, add #gift, replace Knitting with Crochet, change Finished to an in-progress status, remove the image, set publication to T minus 31 days, or substitute an unrelated author. Keep the records valid for their craft and media. None may appear for either viewer. B and C isolate network differences among otherwise visible posts.

## 8. Manual checks

| ID | Requirements | Criteria | Setup and action | Expected result | Target |
|---|---|---|---|---|---|
| MAN-001 | BR-002, FR-012, NFR-001, RULE-005 | AC-016, AC-017 | Open a copied HTTPS link from outside the browser on iOS and Android, cold and warm, then without the app. Repeat with personal scope. | Supported app links restore the editor and results after any required sign-in. Web fallback restores the same criteria. Record platform, build and redacted evidence. | Installed builds and associated test domain |

## 9. Test gaps and risks

| ID | Affected requirements | Gap and follow-up |
|---|---|---|
| GAP-001 | NFR-003, FR-012 | Final wire encoding and numeric limits await technical design. Bind UT-006 and IT-010 to approved limits and check complete URL round-trips. |
| GAP-002 | FR-003, RULE-001 | Confirm supported public craft representation and scheduled publication path before building IT-002 fixtures. |
| GAP-003 | FR-012, RULE-005 | OS association and authentication return need an associated domain and installed builds. Track MAN-001 separately from simulated route handling. |
| GAP-004 | NFR-002, NFR-003 | Small fixtures cannot demonstrate production cost. Inspect representative broad and exclusion-only query plans before release. No timing threshold was agreed. |

## 10. Out of scope

Named feeds, grid results, automatic counts, new structured filters and cross-craft detail compatibility are deferred. No production records, real credentials or live deployment required for automated cases.

## 11. Handoff to document review

- Review `01-requirements.md` and `02-acceptance-tests.md` together. Next artifact is `03-document-review.md` in `docs/changes/2026-12-15-advanced-search/`.
- Start with IT-001 to demonstrate broader advanced matching while protecting Home. Follow with IT-002, matching and validation units, visibility and pagination, history and links, then client journeys, regressions and installed-device checks.
- Future commands from the root include `just test` with local Compose PostgreSQL. In app use `flutter test test/search`. In web-client use `npm test`, `npm run test:e2e:app -- authenticated-search.spec.ts` and `npm run test:e2e:guest -- guest-search.spec.ts`.
- No test-design blocker. High risk remains around public links, private history and account transitions. Obtain explicit approval before implementation.
