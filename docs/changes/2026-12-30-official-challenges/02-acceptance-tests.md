# Acceptance test specification for official CraftSky challenges

## 1. Test strategy

The owner approved the original [requirements](01-requirements.md), including ASM-001 through ASM-004, for test design on 30 December 2026. Revised for DR-001 through DR-007. All tests are planned. No product test has run.

Exercise the public API against isolated PostgreSQL, then test the same event timelines through Flutter widgets and SvelteKit Playwright journeys. Use fixed server time, explicit refreshes and observable indexing completion. Compare project IDs in order across all pages. Capture preference writes, recent searches and post mutations before and after each relevant action.

## 2. Requirement coverage matrix

| Requirement | Criteria | Planned tests by level | Automation |
|---|---|---|---|
| BR-001 | AC-001 | AT-001 | Automated |
| BR-002 | AC-002 | AT-002, IT-001 | Automated |
| FR-001 | AC-002 | AT-002, IT-001 | Automated |
| FR-002 | AC-003, AC-004 | AT-003, AT-006, AT-009, AT-010, IT-002, IT-003, IT-006 | Automated |
| RULE-001 | AC-003 | AT-006, AT-008, AT-010, UT-001, IT-002, IT-006 | Automated |
| RULE-002 | AC-004 | AT-003, UT-002, IT-003 | Automated |
| FR-003 | AC-004 | AT-003, UT-002 | Automated |
| FR-004 | AC-005 | AT-004, IT-004 | Automated |
| FR-005 | AC-006 | AT-005, UT-003, IT-005, REG-002 | Automated |
| RULE-003 | AC-001, AC-006 | AT-001, AT-005, IT-005 | Automated |
| FR-006 | AC-007 | AT-005, AT-006, IT-007 | Automated |
| FR-007 | AC-008, AC-009 | AT-007, AT-008, IT-005, REG-003, MAN-001 | Automated and manual |
| FR-008 | AC-010 | AT-006, AT-008, AT-009, IT-001, IT-003, REG-001, MAN-001 | Automated and manual |
| FR-009 | AC-011 | UT-005, IT-006, IT-007, MAN-003 | Automated and manual |
| NFR-001 | AC-012 | UT-004, UT-005, IT-007 | Automated |
| NFR-002 | AC-009, AC-013 | AT-007, AT-008, IT-005, IT-008, REG-005 | Automated |
| NFR-003 | AC-014 | AT-004, AT-009, AT-010, IT-008, REG-004, MAN-002 | Automated and manual |

## 3. Acceptance scenarios

All scenarios are Must priority. Automate each client journey on Flutter and web unless a narrower target is given. Proposed targets are Flutter widget suites under `app/test/` and Playwright specs under `web-client/tests/`. Fixtures are defined in section 7.

### AT-001 Community hosting

BR-001, RULE-003 · AC-001 · Publishing and search

~~~gherkin
Scenario: A community tag needs no registration
  Given no official definition exists for #CommunityMake
  When a host announces the hashtag in a regular post
  And another member publishes a project with that hashtag
  Then ordinary hashtag search finds both indexed posts
  And neither member sees an entry confirmation or registration step
  And no official tab or official definition appears
~~~

### AT-002 Operator updates

BR-002, FR-001 · AC-002 · Both clients against a shared test AppView

~~~gherkin
Scenario: Change the programme without updating either client
  Given the operator has used the documented insert for active Scrap and Stitch and unpublished Yarn
  And a sewing member sees both tabs
  When the operator changes Stitch's short name, rules and icon through SQL
  And the member refreshes Home and opens Info on both clients
  Then both show the edited content under the original link
  When the operator ends Stitch and publishes Yarn within its window
  And the member adds crochet and reloads Home
  Then both clients show Scrap and Yarn with no rebuild
  And the old Stitch link still opens its own ended event with the edited content and original #Stitch2027 search
~~~

### AT-003 Home placement and targeting

FR-002, RULE-002, FR-003 · AC-004 · Home, EC-005, ASM-002

~~~gherkin
Scenario Outline: Discover the relevant active events in a fresh layout
  Given the three active events in TD-001
  When <viewer> opens Home and refreshes twice
  Then the consecutive challenge tabs immediately after <anchor> are <tabs> in order
  And each tab has its own short label and icon exactly once

  Examples:
    | viewer               | anchor           | tabs                |
    | guest                | All crafts       | Scrap, Stitch, Yarn |
    | member without crafts| Extended network | Scrap, Stitch, Yarn |
    | crochet member       | Extended network | Scrap, Yarn         |
    | knitting and crochet | Extended network | Scrap, Yarn         |
    | sewing member        | Extended network | Scrap, Stitch       |

Scenario: Profile editing changes discovery
  Given a crochet member sees Scrap and Yarn
  When they replace crochet with sewing and load Home again
  Then Stitch replaces Yarn even if Yarn's crafts remain available as ordinary feed tabs
~~~

### AT-004 One saved group

FR-004, NFR-003 · AC-005, AC-014 · Manage Feeds, EC-004

~~~gherkin
Scenario: Layout survives changes to the programme
  Given a member has moved CraftSky Challenges before Following on mobile
  When the same member reloads web
  Then all relevant challenge tabs precede Following as one group
  When they hide the group on web and reload mobile
  Then no challenge tab appears on mobile
  When all events end and a replacement subsequently starts
  Then Manage Feeds has exactly one CraftSky Challenges row throughout
  And the replacement remains hidden until the member restores the group
  And unrelated feed order and hidden choices remain intact

Scenario: The only visible group becomes empty
  Given only the challenge group is visible
  When the last relevant event ends
  Then Home shows a usable standard feed without an empty challenge tab
  And the saved layout is unchanged when the group becomes available again
~~~

### AT-005 Live search

FR-005, RULE-003, FR-006 · AC-006, AC-007 · Advanced Search, EC-003

~~~gherkin
Scenario: The project feed follows the tag
  Given Stitch and the indexed posts in TD-003
  When I open Stitch as a viewer with access to all three projects and load every page
  Then I see P3, P2 and P1 in that order despite the limit of one
  When I open Search
  Then Advanced Search has Projects, only #Stitch2027 and newest first
  And there are no craft, date or other filters
  And running this search returns the same ordered projects
  When I refine the search and return to the tab
  Then its original criteria and results remain intact
  When P2 loses the hashtag through Edit and indexing completes
  Then refreshing Stitch shows P3 and P1

Scenario Outline: Only the current update can represent the project
  Given the isolated TD-006 chain in a <state> Stitch feed opened by link
  Then neither the feed nor equivalent Advanced Search contains U1 or U2
  When the owner edits current U2 to add #Stitch2027 and indexing completes
  Then both results contain exactly U2 for this project
  When the owner publishes untagged U3 and it becomes current
  Then both refreshed results omit all three URIs

  Examples:
    | state  |
    | active |
    | ended  |

Scenario: Nobody has tagged a project yet
  Given an active challenge with no matching projects
  When I select its tab
  Then I see an empty feed with working Info and Search actions
~~~

### AT-006 Details and closing time

FR-002, RULE-001, FR-006, FR-008 · AC-003, AC-007, AC-010 · Info and routing, EC-001, ASM-001

~~~gherkin
Scenario: The open event closes on screen
  Given I open Scrap from its tab immediately before its end
  When I select Info in the app bar
  Then I see the official designation, full name, cover, hashtag, local times and all crafts
  And I see the limit, description, rules, prizes and expandable terms
  And the instructions explain new projects, editing the current post and retaining the tag on updates
  And Share and Enter challenge are available
  When server time reaches the end while I am viewing the event
  Then revalidation removes its ordinary tab and Enter challenge
  And the shared link retains the feed, details, local end status and Share
  When a current project post gains the tag after closing and indexing completes
  Then the refreshed link includes it

Scenario: A minimal definition has no blank sections
  Given Yarn has no cover, prizes, terms or limit
  When I switch from Scrap to Yarn and open Info
  Then I see Yarn's title, hashtag and target crafts
  And none of Scrap's optional content or empty headings remain
~~~

### AT-007 Start a project

FR-007, NFR-002 · AC-008, AC-009 · Project composer, EC-001

~~~gherkin
Scenario Outline: Enter opens the new project directly
  Given a signed-in member whose normal default craft is crochet
  When they choose Enter challenge from <event> through its direct link
  Then a new project opens with <craft> selected and one editable event hashtag
  And the banner shows only the challenge icon followed by “Entering {challenge name}”
  And no picker, saved post or registration appears
  When they change the craft and caption, save a draft and reopen it
  Then the edited fields and single hashtag survive
  When they remove the hashtag
  Then the participation banner disappears
  And they can publish normally without appearing in the feed

  Examples:
    | event  | craft   |
    | Stitch | sewing  |
    | Yarn   | crochet |
    | Scrap  | crochet |

Scenario Outline: The banner predicts the accepted challenge hashtag
  Given I opened a fresh Stitch project using Enter challenge
  When I arrange the caption as <caption> using TD-007
  Then the inclusion banner is <banner>
  When I save and reopen the draft
  Then the caption is unchanged and the banner is <banner>
  When I publish normally and indexing completes
  Then the project URI is <result> in the refreshed Stitch feed and equivalent search

  Examples:
    | caption                           | banner  | result  |
    | nine then Stitch                  | visible | present |
    | ten then Stitch                   | absent  | absent  |
    | nine then duplicate then Stitch   | visible | present |
    | nine then Stitch then case variant| visible | present |

Scenario: Freeing a slot restores the message
  Given the reopened draft has ten other distinct tags before #Stitch2027
  When I remove the first tag without touching #Stitch2027
  Then the banner returns and publishing produces one matching project after indexing

Scenario: Closing does not destroy work
  Given I have saved a tagged draft and have another project open
  When the event ends and I resume the app
  Then my unsaved changes and saved draft remain available
  And I can publish normally without any promise of eligibility
~~~

### AT-008 Guest handoff

FR-007, FR-008, NFR-002, RULE-001 · AC-003, AC-009, AC-010 · Guest authentication, EC-006

~~~gherkin
Scenario: Carry explicit entry through guest sign-in once
  Given a guest opens /feed?challenge=stitch-2027 and chooses Enter challenge
  Then sign-in starts without a composer or post write
  When they finish signing in as crochet-only B with the group hidden while Stitch remains active
  Then exactly one new sewing project composer opens with one #Stitch2027 tag
  And no project or preference has been written
  When they publish and return to the link and reload
  Then the indexed project appears and no second composer opens
  And B's older untagged project remains absent
  When B adds #Stitch2027 through ordinary Edit
  Then the older project stays absent before saving
  When B explicitly saves the edit
  Then both current projects appear after indexing

Scenario Outline: An interrupted entry cannot replay
  Given a guest opens the Stitch link and selects Enter challenge
  When <transition> during sign-in from the link
  Then <outcome> without a composer or project write
  And a later ordinary sign-in or resume does not replay Enter

  Examples:
    | transition                                     | outcome                            |
    | Stitch ends and B completes sign-in             | ended details appear               |
    | Stitch is unpublished and B completes sign-in  | the generic unavailable view appears |
    | the guest cancels authentication               | the visitor remains signed out     |

Scenario: Browsing is independent of entry
  Given a guest opens the active Stitch link without choosing Enter
  When they sign in normally as B
  Then the Stitch feed is restored without opening a composer or writing preferences
~~~

### AT-009 Permanent links

FR-008, FR-002, NFR-003 · AC-010, AC-003, AC-014 · Router and browser, EC-002

~~~gherkin
Scenario: Sharing bypasses discovery preferences temporarily
  Given I use Share on Stitch
  Then the shared URL is https://app.craftsky.social/feed?challenge=stitch-2027
  When a guest, a member hiding the group and a crochet-only member each open it
  Then each sees Stitch through in-app navigation and web reload
  And returning to ordinary Home retains each viewer's layout and profile choices
  And opening the link caused no preference write

Scenario: Private events are indistinguishable from missing ones
  When I open an unknown, upcoming or unpublished slug
  Then each shows the same unavailable message with a working route Home
  And no event-specific title, artwork, details or action appears
~~~

### AT-010 Recovery and refresh

NFR-003, FR-002, RULE-001 · AC-014, AC-003 · Home and direct links, ASM-003

~~~gherkin
Scenario: Revalidate without breaking Home
  Given discovery fails on first load
  Then I can browse standard feeds and retry
  When discovery recovers and I refresh
  Then the active tabs appear once
  When an operator unpublishes one while the app is backgrounded
  Then resuming removes it from Home
  When a direct link request for a different active event fails temporarily
  Then a retry action distinguishes failure from an unavailable event
  And retrying after recovery opens the requested public event
~~~

## 4. Unit test cases

| ID | Requirements | Criteria | Inputs and operation | Expected result | Target |
|---|---|---|---|---|---|
| UT-001 | RULE-001 | AC-003 | Evaluate TD-002 at each instant and toggle published. Format both endpoints in UTC and America/Los_Angeles. | Only published instants in [start, end) are active. Local times are midnight UTC and 17:00 on the previous day in Los Angeles for both dates. Changing client time zone never changes state. | Go API and client date formatters |
| UT-002 | RULE-002, FR-003 | AC-004 | Shuffle TD-001, repeat matches across two selected crafts and include every supported craft in the ordinary catalogue. | Match profile selections only. Sort by ascending priority then slug, with one tab per event. | Flutter and Vitest |
| UT-003 | FR-005 | AC-006 | Build criteria from Stitch for a crochet member with an existing filtered search. | Exact project type, single normalised tag and chronological sort. No inherited constraints. Editing the new search cannot mutate the feed. | Flutter and Vitest |
| UT-004 | NFR-001 | AC-012 | Validate each TD-004 SVG and test below, at and above each agreed size and complexity limit. | Accept safe in-bound shapes. Discard unsafe or excessive art without losing the event. | Go validator |
| UT-005 | FR-009, NFR-001 | AC-011, AC-012 | Render TD-004 description, sponsor acknowledgement and empty description, including quotes and ampersands. | Details preserve safe formatting. Preview text is plain and escaped once, with a generic fallback when empty (ASM-004). | SvelteKit metadata and both Markdown renderers |

## 5. Integration test cases

| ID | Requirements | Criteria | Setup and action | Expected result | Target |
|---|---|---|---|---|---|
| IT-001 | BR-002, FR-001, FR-008 | AC-002, AC-010 | Apply migration in isolated schema. Execute documented example. Vary one field per isolated transaction with duplicate slug, case-equivalent hashtag, blank names, equal or reversed dates, zero or negative limit. | Valid example round-trips every configured field. Invalid definitions cannot become public. Duplicate keys, invalid windows and non-positive limits fail at write time. Existing records and preferences are intact. Exercise the identity transitions below. | Go testdb |
| IT-002 | FR-002, RULE-001 | AC-003 | Request discovery and slug through real handlers at TD-002 boundaries as guest and member. Repeat unpublished. Attempt POST, PUT, PATCH and DELETE on both read surfaces. | Before start and unpublished give no listing or detail, matching unknown lookup. Active gives both for a matching viewer. Ended gives only detail. No mutation succeeds. Re-read unchanged rows. | Go routes and PostgreSQL |
| IT-003 | FR-002, RULE-002, FR-008 | AC-004, AC-010 | Alternate guest, sewing, crochet and empty-profile sessions against identical discovery URLs with caches warm. Request Stitch directly in each session. | Discovery follows AT-003 without cross-account leakage. Every direct read resolves Stitch. No saved layout changes. | Go routes and web proxy |
| IT-004 | FR-004 | AC-005 | Save a layout including the group using authenticated preference routes. Reload from another session, rotate events and read as a second account. | Only one stable group ID persists. No event slugs in preferences. The second account keeps its own order. Guest writes fail. | Go preference routes |
| IT-005 | FR-005, FR-007, RULE-003, NFR-002 | AC-006, AC-008, AC-013 | Index TD-003 and TD-005. Separately replay TD-006 transitions in both public and member search and publish each TD-007 variant through the normal project path. Verify exact URIs against AT-005 and AT-007. Compare each page of the challenge and equivalent search at page size two. Switch accounts during a pending second page, then release it. | Each viewer sees only their permitted ordered IDs, with no duplicates, omissions or stale rows. Verify exclusion independently of search parity. Restart pagination after account change. | Go search store plus client integration |
| IT-006 | FR-009, FR-002, RULE-001 | AC-011, AC-003 | Fetch initial HTML without cookies or JavaScript before start, at start, after end and after unpublishing through the same cache. Repeat with unknown slug, minimal event and each TD-008 cover. Verify invalid cover strings never enter metadata or hydration data. | Public HTML includes canonical event URL, event title, plain summary and absolute cover or fallback image. Other responses omit event values from metadata and hydration data. No previous event or viewer leaks. | SvelteKit HTTP and Playwright request |
| IT-007 | NFR-001, FR-006, FR-009 | AC-012, AC-007, AC-011 | Serve TD-004 and TD-008 through AppView and render both themes, selected and unselected. Observe output, requests and link handling. | Invalid art never reaches the renderer as unchecked markup. Trophy fallback works. Safe art inherits neighbouring tab colours. Valid covers display, rejected ones create no request or empty frame and a failed image load leaves Info usable. Safe Markdown works. No active embedded content, unsafe navigation or external SVG fetch occurs. | Go API, Flutter widgets and Playwright |
| IT-008 | NFR-003, NFR-002 | AC-014, AC-013 | Trigger a failed read and rejected artwork using synthetic markers for markup, credentials, drafts and profile selections. Inspect serialised diagnostic sinks and visible errors. | Supported diagnostics identify the failure without any marker. UI offers appropriate recovery without internal details. | Go and client diagnostic fixtures |

### IT-001 continued — permanent pairing

FR-001, FR-008 · AC-002, AC-010 · PostgreSQL and public slug reads

Run each prohibited mutation in its own transaction. Verify the original pairing survives independently after each attempt.

| State | Action | Expected outcome |
|---|---|---|
| Never public | Correct draft slug and tag, then schedule it | Corrections persist and lookup remains unavailable until start |
| Published and started, no prior visits | Attempt to change slug, change normalised tag or delete through operator SQL | Each fails even before the first read |
| Active and ended | Edit title and rules, then attempt identity changes, deletion and reuse of either value in another row | Content edits succeed. Identity operations fail. Original link still queries the original tag. |
| Previously public, now unpublished | Move dates forward and attempt identity changes, deletion and reuse including case variants | Still reserved and unavailable. Restore dates and republish to recover the same URL and search. |

## 6. Regression tests

| ID | Existing behaviour | Requirements | Criteria | Automated check |
|---|---|---|---|---|
| REG-001 | Feed and search URLs | FR-008 | AC-010 | Reopen ordinary craft, Following, Extended network and encoded Advanced Search links before and after a challenge. Verify the intended destination and Back behaviour on both clients. |
| REG-002 | Search history | FR-005 | AC-006 | Snapshot recent searches. Browse, paginate and refresh an event. Verify no history write until explicit search submission, which retains existing history rules. |
| REG-003 | Ordinary project editing | FR-007 | AC-008, AC-009 | Compare a normal composer with challenge entry at the existing hashtag budget boundary. Repeat AT-007 with TD-007 and compare accepted sets across caption and supported project fields in normal publication order. Case variants count once. The eleventh distinct tag remains visible in text without an inclusion message. Normal validation applies. Cancelling an edit preserves the original project. No prefill leaks to the next ordinary composer. |
| REG-004 | Accessibility | NFR-003 | AC-014 | Inspect Flutter semantics and web accessible names for long tab labels, Info, Search, Share and Enter challenge. Traverse and activate available actions by keyboard on web, dismiss details and verify focus returns. |
| REG-005 | Account isolation | NFR-002 | AC-013 | Sign out from a loaded member feed and revisit as guest. Check rendered rows, empty state and pagination for stale member-only content. |

## 7. Test data

Reset fixtures between cases. Use synthetic accounts, isolated storage and test-controlled HTTPS artwork.

| ID | Data | Used by |
|---|---|---|
| TD-001 | Published events in the TD-002 window. Scrap (scrap-2027, #Scrap2027, all crafts, priority 5, full details including cover and limit 3), Stitch (stitch-2027, #Stitch2027, sewing, priority 10, limit 1), Yarn (yarn-2027, #Yarn2027, knitting and crochet, priority 10, minimal details). Use distinct full names and icons. | AT-002 through AT-010, UT-002, IT-001 through IT-007 |
| TD-002 | Start 2027-09-01T00:00:00Z, end 2027-10-01T00:00:00Z. Freeze at one second before start, start, mid-window, one second before end, end and one second later. Repeat unpublished. | AT-006, AT-008, AT-010, UT-001, IT-002, IT-006 |
| TD-003 | Three public Stitch projects by one author in ascending publication order. P1 predates start and gains the tag by edit. P2 is crochet. P3 is sewing. Add a tagged regular post, an untagged project and a project with only #Stitch2027Extra. | AT-005, IT-005 |
| TD-004 | Monochrome paths and circles, missing and malformed art, excessive size or complexity, scripts, handlers, embedded images, external references, animation and foreign HTML. Markdown includes headings, emphasis, list, sponsor credit, HTTPS link, raw HTML and unsafe scheme. | UT-004, UT-005, IT-007, IT-008 |
| TD-005 | Guest, member without crafts, sewing member A and crochet member B. Add tagged rows by a creator blocked by A only, a guest-restricted creator and a globally moderated project. Record expected exclusions per viewer before execution. | AT-003, AT-008, AT-009, IT-003, IT-004, IT-005, REG-005 |
| TD-006 | One project chain in publication order. U1 has #Stitch2027, U2 initially has no tag and is current, U3 starts absent. Use distinct URIs and wait for the current projection after each write. | AT-005, IT-005 |
| TD-007 | Nine means #make1 through #make9, ten adds #make10. Duplicate is #MAKE1. Stitch is #Stitch2027 and its case variant is #STITCH2027. Use plain space-separated caption tags and initially empty other tag sources. | AT-007, REG-003, IT-005 |
| TD-008 | Valid public HTTPS cover on a controlled fixture host. Separately use missing, malformed, relative, HTTP, data, credential-bearing, localhost, IPv4 loopback, private IPv4, IPv6 loopback and private IPv6 URLs. Simulate a failed HTTPS image load separately. | IT-006, IT-007 |

**Scenario overrides.** AT-002 starts with Yarn unpublished and the other two active. AT-008 starts with active Stitch and B's hidden group, a separate older untagged current project owned by B and no TD-003 posts. AT-005's chain uses only TD-006. Reset state between examples.

**UT-004 boundary fixtures.** Follow requirements §17. Vary one dimension at a time at limit minus one, limit and limit plus one. Pad valid XML with whitespace for 16,384 UTF-8 bytes. Use sibling primitives for 64 descendants, nested groups for depth four and compact repeated path coordinates or polygon points for 512 operations. Count closing and implicit segments and include a total spread across paths. Accept the first two and fall back on the third. Include a valid icon for every allowed geometry, a non-positive viewBox, nonfinite coordinates, invalid paths, a DTD, a foreign namespace and unsupported attributes. Verify no external resolution.

## 8. Manual checks

| ID | Requirements | Criteria | Steps | Expected evidence |
|---|---|---|---|---|
| MAN-001 | FR-008, FR-007 | AC-010, AC-009 | On iOS and Android separately, tap the shared HTTPS link from outside a correctly associated build when terminated and again when backgrounded. Repeat for guest, hidden group and unmatched profile with active and ended events. On both platforms complete AT-008 from the OS-delivered guest link, including cancellation and resumption. | Record OS, build, lifecycle and landing screen per case. The intended event opens with correct actions and unchanged preferences. An internal router test cannot establish OS delivery. |
| MAN-002 | NFR-003 | AC-014 | Use VoiceOver on iOS, TalkBack on Android and a web screen reader with enlarged text. Navigate tabs and details, expand terms and return. | Hear meaningful labels and selection state once, reach all actions and retain readable text and predictable focus. |
| MAN-003 | FR-009 | AC-011 | When a public test URL is available, inspect a fresh active and ended link with a social preview inspector. | Record provider, timestamp, title, summary and artwork. Separate provider caching from the initial HTML assertions in IT-006. |

## 9. Test gaps and risks

| ID | Affected requirements | Limitation and follow-up |
|---|---|---|
| GAP-001 | NFR-001 | Resolved for test design. Requirements §17 and TD-004 specify limits, accepted features and rejection behaviour. Runtime validation remains pending. |
| GAP-002 | FR-008, FR-009 | Local routes and HTML cannot establish installed app associations or third-party rendering. Retain MAN-001 and MAN-003 as separate evidence. |
| GAP-003 | FR-004, BR-002 | Independent mock suites cannot prove cross-client persistence or SQL refresh. Run AT-002 and AT-004 on the same isolated backend and identity. |

## 10. Out of scope

Exclude winner selection, automatic eligibility, entry storage, admin tooling, advance promotion, archive browsing, a separate project picker and new PDS schemas. The tests cover visible results and normal publishing, including the absence of registration side effects.

## 11. Handoff to document review

Review [01-requirements.md](01-requirements.md) alongside this specification. Record findings in `03-document-review.md`. Risk remains high because of migration, public access and markup handling. Obtain explicit approval before implementation.

Start with IT-002 at the exact start instant. Require a successful public lookup there as well as denial immediately beforehand so an absent route cannot pass. Then cover storage and visibility, content validation, search and preferences, client journeys, links, accessibility and external verification. No blocking product question for review. Use the resolved GAP-001 limits in UT-004.

Use `just test` for database-backed Go checks with `testdb.WithSchema` and `httptest` as in `appview/internal/routes/home_feed_preferences_test.go`. Use `just app-test` with the repository Flutter SDK and extend `app/test/projects/widgets/project_composer_sheet_test.dart`. In `web-client/` use `npm test`, `npm run test:e2e:guest` and `npm run test:e2e:app`. Follow the existing guest-search, authenticated-search and authenticated-tab-state Playwright suites. Report actual execution separately for each target.
