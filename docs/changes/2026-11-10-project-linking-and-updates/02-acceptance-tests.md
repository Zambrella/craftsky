# Acceptance Test Specification: Project Linking and Updates

## 1. Test Strategy

Source: `01-requirements.md`, including the composer flows and the use of existing canonical project-post URLs. Risk remains **Medium**. These cases incorporate the findings in `03-document-review.md`.

Use unit tests for selection/deduplication, prefilling, payload preservation, validation, and deterministic ordering. Use Go integration tests with real development PostgreSQL for grouping, current-details queries, counts, lifecycle, indexing and pagination; use a controlled PDS adapter to inspect published records without live writes. Exercise scheduled paths with the existing worker and private object-store fixtures when media is involved. Schema/codegen tests verify public constraints and unknown-field round trips separately from API validation.

Use Flutter widget tests and web Playwright tests for visible workflows, failure recovery, navigation, and accessible controls. Reuse the existing Flutter critical-journey harness for device/process persistence and client journeys on both iOS and Android. Web authenticated Playwright currently uses a mock AppView; its passing results prove client/Worker behavior, not Go persistence, real PDS publication or live OAuth. Separate backend tests provide those local service-boundary assertions. Do not add a new E2E framework solely for this feature.

All AT scenarios apply to Flutter iOS/Android and Svelte web where the underlying capability is supported. Parameterize unsupported existing draft/schedule/embed combinations according to the current capability contract, rather than expanding support through the test. Keyboard navigation applies where an input device is available; screen-reader behavior requires the limited manual checks below in addition to automated semantics.

Automation targets below are proposed additions/extensions, not files created by this stage:

- **M-UI:** `app/test/projects/widgets/project_linking_test.dart` and `project_updates_test.dart`, extending existing composer/profile/draft suites as appropriate.
- **M-JOURNEY:** `app/integration_test/critical_journeys_test.dart` using `support/critical_journey_harness.dart` on iOS and Android.
- **W-UI:** `web-client/tests/authenticated-project-linking.spec.ts` and `authenticated-project-updates.spec.ts`, with fixtures in the existing authenticated AppView harness; guest extensions in the existing guest suites.
- **M-UNIT:** `app/test/projects/composer/` and `app/test/feed/composer/`, consistent with existing Dart tests.
- **W-UNIT:** `web-client/src/lib/features/composer/project-links.test.ts`, `model.test.ts`, and existing drafts/social model suites.
- **G-API:** `appview/internal/api/project_linking_test.go`, `project_updates_test.go`, and existing search/post-edit suites.
- **G-INDEX:** `appview/internal/index/project_updates_test.go`, using existing `testdb`, source-validation and Tap-event conventions.
- **G-SCHEDULE:** existing `appview/internal/scheduledposts/` payload/publication/worker acceptance suites.
- **G-SCHEMA:** existing `appview/internal/lexicon/craftsky/` and source-validation suites; extend only after approved Lexicon design.

Test IDs are local to this specification. New tests should cite this workflow folder as well as IDs where other suites already use similar IDs.

## 2. Requirement Coverage Matrix

All automation entries are **planned**. AT tests use controlled client fixtures unless explicitly corroborated by IT tests. FR-005 and AC-018 cover the restored project search trigger. Inline navigation is required. Any supplemental project preview tests depend on the treatment selected in design.

| Requirement ID | Acceptance Criteria | Test IDs | Test Level | Automated? |
|---|---|---|---|---|
| BR-001 | AC-001, AC-002 | AT-001, AT-002 | Acceptance | Planned |
| BR-002 | AC-004, AC-005 | AT-004, AT-005 | Acceptance | Planned |
| BR-003 | AC-008, AC-009, AC-010 | AT-007, AT-008, AT-009 | Acceptance | Planned |
| FR-001 | AC-001 | AT-001, UT-001, IT-001 | Acceptance / Unit / Integration | Planned |
| FR-002 | AC-002 | AT-002, UT-002, IT-002 | Acceptance / Unit / Integration | Planned |
| FR-003 | AC-003 | AT-003, UT-003, IT-003 | Acceptance / Unit / Integration | Planned |
| FR-004 | AC-003, AC-012 | AT-003, AT-009, UT-004, IT-003 | Acceptance / Unit / Integration | Planned |
| FR-005 | AC-018 | AT-019, UT-013, REG-005 | Acceptance / Unit / Regression | Planned |
| FR-006 | AC-004 | AT-004, UT-005, IT-001, IT-004 | Acceptance / Unit / Integration | Planned |
| FR-007 | AC-005 | AT-005, UT-005, IT-004 | Acceptance / Unit / Integration | Planned |
| FR-008 | AC-006 | AT-006, UT-006, IT-005 | Acceptance / Unit / Integration | Planned |
| FR-009 | AC-007, AC-014 | AT-004, AT-015, IT-005, IT-012 | Acceptance / Integration | Planned |
| FR-010 | AC-008 | AT-007, IT-006, IT-007 | Acceptance / Integration | Planned |
| FR-011 | AC-009 | AT-008, IT-008 | Acceptance / Integration | Planned |
| FR-012 | AC-010 | AT-009, IT-008, IT-012 | Acceptance / Integration | Planned |
| FR-013 | AC-011 | AT-010, IT-009, REG-001 | Acceptance / Integration / Regression | Planned |
| FR-014 | AC-013 | AT-011, UT-007, UT-014, IT-010, IT-011 | Acceptance / Unit / Integration | Planned |
| FR-015 | AC-025 | AT-012, UT-008, IT-010, IT-011 | Acceptance / Unit / Integration | Planned |
| FR-016 | AC-026 | AT-013, UT-014, IT-014 | Acceptance / Unit / Integration | Planned |
| FR-017 | AC-029 | AT-020, UT-015 | Acceptance / Unit | Planned |
| NFR-001 | AC-019 | AT-018, MAN-001, MAN-002 | Acceptance / Manual | Planned + manual |
| NFR-002 | AC-015 | UT-009, IT-013, IT-019 | Unit / Integration | Planned |
| NFR-003 | AC-016 | UT-010, IT-007, IT-008, IT-010, IT-015 | Unit / Integration | Planned |
| NFR-004 | AC-017 | AT-006, IT-005, REG-002 | Acceptance / Integration / Regression | Planned |
| RULE-001 | AC-007, AC-020 | AT-003, AT-004, IT-005, IT-016 | Acceptance / Integration | Planned |
| RULE-002 | AC-021 | AT-007, IT-006, IT-012 | Acceptance / Integration | Planned |
| RULE-003 | AC-022 | AT-013, AT-014, IT-014, IT-015 | Acceptance / Integration | Planned |
| RULE-004 | AC-023 | AT-016, IT-001, IT-017, IT-018 | Acceptance / Integration | Planned |
| RULE-005 | AC-024 | AT-017, UT-011, IT-019, REG-003 | Acceptance / Unit / Integration / Regression | Planned |
| RULE-006 | AC-027 | AT-014, UT-010, IT-015 | Acceptance / Unit / Integration | Planned |
| RULE-007 | AC-028 | AT-015, IT-012, IT-017 | Acceptance / Integration | Planned |

## 3. Acceptance Scenarios

### AT-001: Link a project without interrupting composition

Requirement IDs: BR-001, FR-001

Acceptance Criteria: AC-001

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI.

```gherkin
Scenario: Select an owned project while retaining a draft
  Given Alice has entered text and attached a new image in a regular-post composer
  And Alice owns projects with matching, duplicate, and absent names
  When Alice opens project suggestions with the project icon or a valid ! trigger
  Then only her eligible makes appear, once per make, newest first by latest update publication
  When Alice types part of a project name
  Then the matching makes retain that order and show useful name, image, and status fallbacks
  When Alice selects a result
  Then the active query is replaced by the make's clickable name without leaving the composer
  And the link targets the latest eligible project post at selection time
  And her surrounding text and image attachment remain

Scenario Outline: Recover from an unsuccessful search
  Given Alice has text, media, and a selected project in the composer
  When project search returns <outcome>
  Then the composer and existing selection are preserved
  And an appropriate empty or error state permits retry or cancellation
  Examples:
    | outcome       |
    | no matches    |
    | server error  |
    | network error |
```

### AT-002: Select, deduplicate, and remove up to 10 projects

Requirement IDs: BR-001, FR-002

Acceptance Criteria: AC-002

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI.

```gherkin
Scenario: Enforce the selection boundary without losing composition
  Given Alice has selected 10 distinct makes in a regular post
  When Alice selects another update of an already selected make
  Then the selection still contains 10 distinct makes
  When Alice tries to add an eleventh make
  Then no eleventh link is added and the limit is explained
  When Alice removes one selected make and selects the replacement
  Then exactly 10 distinct makes are selected
  When Alice publishes and reopens the post
  Then all 10 inline project links survive and open independently
```

Also exercise zero, one, and two selected projects. For the limit case, mix named picker links with ordinary project-post link facets, including two exact update URLs for one make and an ordinary non-project URL. Retain both independently authored permalinks. Each make consumes one slot, so an eleventh distinct make exceeds the limit. IT-002 verifies AppView’s admission checks independently.

### AT-003: Name a pasted project-update link

Requirement IDs: FR-003, FR-004, RULE-001

Acceptance Criteria: AC-003, AC-007, AC-020

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI.

```gherkin
Scenario Outline: Apply a project name to its existing post URL
  Given Alice is composing a regular post
  When she pastes a canonical project-post URL to <target>
  Then the composer offers Link to project
  When she accepts Link to project
  Then the pasted text becomes a readable project name with the same href
  And the published post shows a Notebook icon and the project name as one link
  And the link opens the exact update
  And the regular post stays a regular post
  Examples:
    | target                       |
    | her current project update   |
    | her earlier project update   |
    | Bob's visible project update |

Scenario: Keep the original URL as the link text
  Given Alice pasted a permalink to update A and B is now latest for the make
  When she dismisses Link to project or keeps the original URL and publishes
  Then the URL remains the link text and still opens A
  And the regular post appears once in that make's history while A is eligible
```

Check that Bob's visible update can be linked and Alice gains no update permission. Include unavailable targets, unrelated or malformed URLs, and lookalike hosts. If the design includes a preview, check that it hydrates the exact linked update under the viewer's policy. AT-002 and AT-008 cover deduplication by make when more than one update permalink is present.

### AT-004: Publish a project update through either entry point

Requirement IDs: BR-002, FR-006, FR-009, RULE-001

Acceptance Criteria: AC-004, AC-007

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; M-JOURNEY for one publication/readback path.

```gherkin
Scenario Outline: Continue a make with its latest structured details
  Given Alice owns make M with updates A and B where B is latest
  When she starts an update through <entry>
  Then M is explicitly selected
  And B's structured common and craft-specific details are prefilled
  And the newly opened composer has fresh text and no earlier attachments
  When she edits a prefilled value, enters fresh text, and publishes
  Then a new post C belongs to M and identifies B as its source predecessor
  And A and B retain their own details and interactions
  Examples:
    | entry                                                 |
    | Project update under New post, then selecting make M    |
    | Project update in the context menu on older card A      |

Scenario: Choose a make from New post
  Given Alice owns several makes with different latest publication times
  When she opens New post
  Then Project update appears as the third option
  When she chooses Project update
  Then the picker opens in the full-screen composer sheet with a search field directly under the app bar
  And a scrollable list shows the compact saved-post summary for the latest update of each eligible make, newest first
  And each result shows the project details without repeating Alice's profile identity
  When she filters the list and selects M
  Then the picker stays open and M shows a spinner while its update details load
  And Alice can close the picker while the request is pending
  And the project update composer opens for M once the details arrive if the picker is still open
```

Verify the context action appears only on owned project cards. Cover a generic supported craft with no specialized details and each supported specialized details variant through parameterized model/API tests.

### AT-005: Add fresh media without reusing earlier attachments

Requirement IDs: BR-002, FR-007

Acceptance Criteria: AC-005

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI.

```gherkin
Scenario: Project selection copies details rather than earlier post content
  Given the previous project post has text and image/video attachments
  When Alice opens a new update composer
  Then its post text starts fresh and no prior attachments are selected
  And no control offers previously uploaded project media for reuse
  When Alice adds a file through the normal attachment flow
  Then it is handled by the existing upload flow

Scenario: Selecting a make retains work already in progress
  Given Alice entered text and added a new image before choosing a make
  When she explicitly selects an existing make
  Then her text and active image remain and structured details are prefilled
  And any displayed preview thumbnail stays separate from post attachments
```

### AT-006: Distinguish another post about a make from a new make

Requirement IDs: FR-008, NFR-004

Acceptance Criteria: AC-006, AC-017

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; IT-005 corroborates identity.

```gherkin
Scenario: Similar details do not implicitly group different makes
  Given Alice owns a project named Blue Sweater
  When she starts a Project post and publishes another Blue Sweater using the same pattern
  Then the new project is a distinct make
  When she explicitly chooses the original make for another update
  Then that update belongs to the original make
  And matching names, pattern names, or hashtags alone never merge makes
```

### AT-007: Discover and count makes using current details

Requirement IDs: BR-003, FR-010, RULE-002

Acceptance Criteria: AC-008, AC-021

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; IT-006/IT-007 verify real queries.

```gherkin
Scenario: Current details determine a single project result
  Given make M has an earlier WIP update with historical-only metadata X
  And its latest finished update has current-only metadata Y
  And several regular posts link M
  When a reader searches or filters projects by Y
  Then M appears once using its latest update
  When the reader filters by metadata X absent from the current update
  Then M does not match solely because X occurs in its history
  And the project count includes M exactly once
  When M's status changes between WIP and finished
  Then its identity and count contribution remain unchanged
```

Verify profile project grids as well as project discovery. A separate WIP-only make contributes one subject to existing visibility policy. Editing the latest update's details must refresh current project-field matching without changing its publication order.

### AT-008: Browse the complete associated-post history

Requirement IDs: BR-003, FR-011

Acceptance Criteria: AC-009

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI.

```gherkin
Scenario: Browse around the viewed update
  Given update A has more than three eligible related posts on either side
  And R links to A and another update of its make as well as a different make N
  When a reader opens A
  Then A appears once as the full post between the compact history groups
  And each group shows its three closest eligible posts in newest-first order
  And each entry identifies its type and publication date and opens its exact post
  And a project update starts with the Project update label followed by the Finished or WIP badge when available, with up to one line of caption below
  And a linked post starts with the Linked post label, with up to two lines of post text below
  And the detail card has no separate Previous update or Latest update buttons
  When the reader loads newer posts
  Then up to three more appear above the newer group without moving A in the viewport
  And the older group remains at its current cursor
  When the reader loads older posts
  Then up to three more appear below the older group
  And each control disappears when its side runs out of posts
  And when all pages are read R contributes only one entry in each make's history

Scenario: History is unavailable on one side or has no other posts
  Given a project with no other eligible posts
  When a reader opens the update
  Then the full post is visible without empty timeline groups
  Given an update with eligible posts on both sides
  When loading one side fails
  Then the reader can retry that side and continue using the other side
```

### AT-009: Follow an exact update link after a newer update is published

Requirement IDs: BR-003, FR-004, FR-012

Acceptance Criteria: AC-010, AC-012

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; M-JOURNEY for in-client routing.

```gherkin
Scenario: Picker selection keeps its exact target through publication
  Given the picker shows B as the latest eligible update of make M
  When Alice selects M in a regular-post composer
  And C is published for M before Alice publishes the regular post
  Then the composer and the published link both retain B's canonical post URL
  And opening that URL shows B with C available in the newer timeline entries

Scenario Outline: A published link opens the update selected when composing
  Given B is currently the latest eligible update of make M
  And a regular post links to B using <link form>
  When C is published for M
  And a reader opens the link from that regular post
  Then B opens inside the active client
  And the reader can open C from the newer timeline entries
  And the reader can open any visible earlier updates from the older timeline entries
  Examples:
    | link form                               |
    | a name selected from the project picker |
    | an accepted Link to project label       |
    | the original post URL as link text      |
```

Check missing-title and unavailable-target fallbacks for inline links. If a supplemental preview is shown, verify it uses B's eligible fields after publication of C and handles missing status and image. Concurrent B/C with predecessor A must not invent a B-to-C predecessor edge.

### AT-010: Preserve individual chronological social posts

Requirement IDs: FR-013

Acceptance Criteria: AC-011

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; IT-009 verifies persisted interactions.

```gherkin
Scenario: New project updates do not collapse social history
  Given A and B are updates of one make with separate comments and likes
  When C is published as another update
  Then eligible A, B, and C remain separate chronological social entries
  And their original publication timestamps remain unchanged
  And likes, comments, and reposts remain attached to their original posts
```

### AT-011: Preserve relationships through draft, retry, and schedule flows

Requirement IDs: FR-014

Acceptance Criteria: AC-013

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI, M-JOURNEY for durable reopen; IT-010/IT-011 for publication.

```gherkin
Scenario Outline: Reopen an affected supported draft
  Given Alice prepared <post> with reviewed text, details, and attachments
  When she saves it and reopens it through fresh composer state
  Then its relationships and reviewed content survive
  And each linked name retains its target after edits earlier in the body
  And the unpublished draft has not changed public history, latest selection, or counts
  Examples:
    | post                                        |
    | a regular post linking multiple makes       |
    | a project update with make and predecessor  |

Scenario: Retry the same logical publication
  Given an affected post encountered an uncertain publication response
  When the supported retry path completes the same operation
  Then exactly one logical post and one corresponding history contribution exist
  And the intended relationships and attachments survive
```

Schedule variants apply only to already-supported affected post types. Verify service worker/persistence reload on web and fresh storage/controller state on mobile, not merely hiding and re-showing the same in-memory composer.

### AT-012: Review newer information without overwriting stale work

Requirement IDs: FR-015

Acceptance Criteria: AC-025

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; IT-011 for saved scheduling snapshot.

```gherkin
Scenario Outline: Resolve a stale interactive draft explicitly
  Given Alice's draft continued from A and contains her reviewed details, text, and attachments
  And B has since been published for the same make
  When Alice composes or reopens her stale draft
  Then the composer indicates newer project information is available
  When Alice chooses <choice>
  Then structured details follow <result>
  And her draft text and active attachments remain intact
  Examples:
    | choice                  | result                  |
    | keep my draft details   | the saved draft values  |
    | load latest details     | B's structured values   |

Scenario: Publish a scheduled snapshot without silent refresh
  Given Alice scheduled reviewed snapshot S based on A
  And B was published after S was saved but before S became due
  When the worker publishes S
  Then S retains its saved structured details
  And no newer project data is silently substituted
```

Exact predecessor metadata after an explicit refresh is a technical-design dependency (GAP-002); it must consistently describe the actual source and persist through retry.

### AT-013: Correct regular-post links without moving project updates

Requirement IDs: FR-016, RULE-003

Acceptance Criteria: AC-026, AC-022

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; IT-014.

```gherkin
Scenario: Edit links and update reverse histories
  Given Alice owns regular post R linking M and N
  When she edits R to remove N and add P, then saves and reopens it
  Then the clickable names in R open the selected exact updates of M and P and obey the 10-make limit
  And R leaves N's associated history and joins P's history
  And no project's current update or distinct identity is changed
  When Alice edits a published project update
  Then she cannot reassign its make or merge makes
```

### AT-014: Resolve concurrent updates by publication order

Requirement IDs: RULE-003, RULE-006

Acceptance Criteria: AC-022, AC-027

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI for resulting views; IT-015 controls event order.

```gherkin
Scenario: Shared predecessors do not invalidate published updates
  Given B and C continued from A and B was published before C
  When their ingestion completes in either order
  Then B and C both belong to the same make with A as predecessor
  And C supplies current project details
  When A or B is edited later
  Then the edit does not promote it above C
  And its original publication time and other snapshots remain unchanged
```

Equal publication-order values require the deterministic tie-breaker from technical design; test its invariant and replay consistency without choosing a new product policy here.

### AT-015: Survive deletion of original, intermediate, and last updates

Requirement IDs: FR-009, RULE-007

Acceptance Criteria: AC-014, AC-028

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; IT-012 supplies actual delete events.

```gherkin
Scenario: Keep a make while its linked post becomes unavailable
  Given M has A, B, and latest update C
  And regular post R links only to A
  And regular post S links to both A and B
  When A is deleted
  Then the links to A retain their authored labels and destinations
  And opening a link to A shows the existing unavailable-post state
  And B and C remain grouped under M and the distinct make count is unchanged
  And M's history excludes R and includes S once through B
  And history navigation handles an unavailable predecessor
  When B is also deleted
  Then M's history excludes S and C still represents M

Scenario: Fall back on deletion and remove a make when no project posts remain
  Given M has surviving updates B and latest C
  When C is deleted
  Then B represents M and the distinct make count is unchanged
  When B is also deleted and no project updates remain
  Then M leaves project discovery and counts
  And regular posts retain their authored links to the deleted updates
```

### AT-016: Respect visibility on every new read surface

Requirement IDs: RULE-004

Acceptance Criteria: AC-023

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI and guest suites; IT-017/IT-018 assert backend policy.

```gherkin
Scenario: A project link follows the visibility of its exact target
  Given a visible regular post R links only to restricted update B
  And update A of the same make is eligible for the current viewer
  When the viewer opens R and that make's history
  Then R displays its own authored link text and destination under R's normal visibility policy
  And B's protected title, text, image, and video are absent from target hydration
  And R is absent from that make's history for that viewer
  When R also links to eligible update A
  Then R appears once in the make's history through A
  And the link to B still follows B's existing unavailable-post or permitted reveal behavior
```

Parameterize suggestions, direct navigation, project results, counts, history, and any preview using existing moderator-hidden, owner lifecycle, block, mute, anonymous, and hidden-media fixtures. Verify that normally restricted current details remain protected. Use separate canaries for the source author's published link text and target-supplied metadata.

### AT-017: Link projects alongside supported attachments

Requirement IDs: RULE-005

Acceptance Criteria: AC-024

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI; IT-019.

```gherkin
Scenario Outline: Preserve attachments and multiple inline project links
  Given Alice composes a regular post with two project links and <attachment>
  When she publishes and reopens the post
  Then both project links and the supported attachment survive together
  And any displayed preview images stay separate from new-post attachments
  Examples:
    | attachment                        |
    | text only                         |
    | newly uploaded images             |
    | supported video                   |
    | an existing supported quote embed |
    | an external website card          |
```

For combinations already invalid under existing rules, assert explicit validation and retained composer content instead of accepting the combination or discarding an attachment. Include draft/schedule round trips only where those combinations already support them.

### AT-018: Operate all new controls across supported clients

Requirement IDs: NFR-001

Acceptance Criteria: AC-019

Priority: Must. Level: Acceptance. Automation Target: M-UI, M-JOURNEY, W-UI; MAN-001/MAN-002 corroborate actual assistive technology.

```gherkin
Scenario: Use project linking and history with accessible controls
  Given a supported client is showing the composer or project history
  When the user navigates using available keyboard and semantic actions
  Then the project icon, search, results, inline links, conversion, update, and history actions have meaningful names
  And focus follows the opened/closed picker and returns to a useful origin
  And selected, loading, error, and limit states are available to assistive technology
  And the user can complete the same Must journeys on iOS, Android, and web
```

Automate Flutter semantics/action checks and web keyboard/axe checks; record per-platform results rather than treating one client as proof of another.

### AT-019: Open project suggestions from `!` or the project icon

Requirement IDs: FR-005

Acceptance Criteria: AC-018

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI.

```gherkin
Scenario Outline: Type an exclamation mark in a regular-post composer
  Given Alice's caret is <position>
  When she types !
  Then project suggestions <result>
  Examples:
    | position                                      | result                   |
    | at the start of the post                       | open immediately         |
    | after a space                                  | open immediately         |
    | directly after the word Great                  | do not open              |
    | directly after an opening parenthesis          | do not open              |
    | after a newline with no preceding space        | do not open              |

Scenario: Start a search with the project icon
  Given Alice is composing a regular post with her cursor in existing text
  When she activates the project icon next to Schedule
  Then the composer inserts ! at the cursor with a leading space when needed
  And the same project suggestions open immediately
  When she enters a name query and selects a make
  Then the active ! query is replaced with its clickable name
  And the surrounding text and attachments remain
```

Check that ordinary punctuation remains intact and that cancellation preserves composer content.

### AT-020: Publish and link a project with an optional name

Requirement IDs: FR-017

Acceptance Criteria: AC-029

Priority: Must. Level: Acceptance. Automation Target: M-UI, W-UI. Use a controlled publication timestamp and display locale in the date fixture.

```gherkin
Scenario Outline: Find and link the make by its display label
  Given Alice is publishing or updating a knitting project on 4 Dec
  And the project has <project name> and <pattern name>
  When she publishes
  Then publication succeeds
  And both project pickers show <label> for that update
  When she chooses the update in a regular post or accepts Link to project for its URL
  Then the inserted link displays <label> and opens that exact update
  And a fallback label is never saved as the project name
  Examples:
    | project name  | pattern name | label                    |
    | Winter jumper | Raglan One   | Winter jumper            |
    | blank         | Raglan One   | Raglan One               |
    | blank         | blank        | Knitting project · 4 Dec |

Scenario: Name a previously unnamed make
  Given Alice already linked an unnamed project update from a regular post
  When she gives the make a name
  Then the project retains its identity, count, and associated history
  And the published inline link keeps its original destination
```

Verify the **Project name** label and blank-name publishing when creating or updating a project. Exercise a pattern-name search in both pickers. Use thumbnails and status in fixtures with identical labels.

## 4. Unit Test Cases

| ID | Requirement IDs | Acceptance Criteria | Description | Inputs | Expected Result | Automation Target |
|---|---|---|---|---|---|---|
| UT-001 | FR-001 | AC-001 | Picker state, sorting, and stale responses | Latest publication, later edit/link times, rapid query changes, reversed response order, cancellation/errors | Once per eligible make, publication order, current query only, with no loss of composer content and linked spans | M-UNIT, W-UNIT |
| UT-002 | FR-002 | AC-002 | Identity deduplication and limit | Zero/one/two/10 makes, an eleventh make, picker reselection, and named and ordinary link facets to distinct updates of one make | At most 10 distinct resolvable makes. Reselection adds no slot. Independently authored permalinks retain their destinations and consume one slot per make. Removal allows replacement | M-UNIT, W-UNIT, G-API validation |
| UT-003 | FR-003 | AC-003 | URL recognition and explicit label selection | Canonical current/historical/other-owner project-post URLs, accepted or declined action, and malformed/non-project/lookalike URLs | Acceptance replaces pasted text with a readable linked name. Decline keeps the URL as text. Both retain the exact update href. Other URLs retain existing handling | M-UNIT, W-UNIT |
| UT-004 | FR-004 | AC-012 | Inline navigation and fallbacks | Missing name, renamed make, unavailable target, unsafe URL, omitted preview fields if used | Accessible linked label stays associated with the correct target. In-client route respects visibility. Optional preview fields can be absent | M-UNIT, W-UNIT |
| UT-005 | FR-006, FR-007 | AC-004, AC-005 | Prefill payload without prior text/media | Latest common/details objects for each craft; previous attachments; active draft text/media | Copy structured details; fresh entry starts empty text/media; selection preserves active work; preview media absent from attachment payload | M-UNIT, W-UNIT |
| UT-006 | FR-008 | AC-006 | Project update and new Project post identity | Explicit existing selection and new Project post with identical names, tags or patterns | Only explicit existing selection carries the original make identity and predecessor | M-UNIT, W-UNIT |
| UT-007 | FR-014 | AC-013 | Draft/schedule serialization | Multi-link regular post; project update; saved prefills and unknown extensions | Round trips preserve values and identity/source context without constructing public updates | M-UNIT, W-UNIT, G-SCHEDULE payload tests |
| UT-008 | FR-015 | AC-025 | Explicit stale-draft choices | Saved source A; latest B; keep/load/cancel; active text/media | Keep/cancel do not overwrite; load replaces structured details deliberately and retains other work | M-UNIT, W-UNIT |
| UT-009 | NFR-002 | AC-015 | Public relationship and unknown-field round trips | Approved known fields, extra optional fields, unknown craft union variants | JSON/CBOR/model transitions preserve allowed public extensions and relationships | G-SCHEMA, M-UNIT, W-UNIT |
| UT-010 | NFR-003, RULE-006 | AC-016, AC-027 | Publication comparator properties | Distinct/equal ordering values, every event permutation, changed edit/arrival times | Stable total order, deterministic ties, edit/arrival independence; comparator details come from coding plan | G-API/G-INDEX pure helpers |
| UT-011 | RULE-005 | AC-024 | Separate project associations and embed payload | 2/10 links with each supported embed/media variant; an existing invalid combination | No slot overwrite or silent loss; existing invalid combination returns explicit validation | M-UNIT, W-UNIT, G-API |
| UT-012 | RULE-001 | AC-020 | Malformed relationship validation | Self-reference, cycle, cross-owner update, non-project predecessor, duplicate refs, invalid identifier | Cannot corrupt grouping; valid unrelated records remain unaffected; exact reject/isolation shape follows approved design | G-API/G-INDEX validation |
| UT-013 | FR-005 | AC-018 | Project trigger boundaries and insertion | Start of post, literal spaces, newline, tabs, punctuation, in-word exclamation, cursor mid-post, existing selection | Typed trigger opens at start or after a space only. Toolbar inserts a valid trigger with spacing when needed. Selection replaces the active query and retains other text | M-UNIT, W-UNIT |
| UT-014 | FR-014, FR-016 | AC-013, AC-026 | Preserve named links and offsets through editing | Two linked names, emoji and accented characters before them, save/reopen, inserted or deleted text before a link, removal of a linked name | Destinations stay attached to their intended labels after round trips and edits. Removal clears that association. If standard facets are used, their byte ranges match the UTF-8 labels and existing mention/tag/link ranges remain valid | M-UNIT, W-UNIT |
| UT-015 | FR-017 | AC-029 | Project display label precedence | Named title, blank and whitespace-only title, named or blank pattern, known craft and fixed publication date | Explicit project name wins, then pattern name, then localized craft label and short publication date. Label generation leaves the stored name as entered | M-UNIT, W-UNIT |

## 5. Integration Test Cases

| ID | Requirement IDs | Acceptance Criteria | Description | Setup | Action | Expected Result | Automation Target |
|---|---|---|---|---|---|---|---|
| IT-001 | FR-001, FR-006, RULE-004 | AC-001, AC-004, AC-023 | Owned lookup, publication order, and visibility | Alice/Bob makes, missing/duplicate names, hidden states, and fresh edits and links on an older make | Run the lookup used by suggestions and the update picker with an owner session, with and without a query | Once per eligible owned make, newest first by latest update publication. Search filters without reordering. Viewer policy and title fallbacks apply | G-API + real PostgreSQL |
| IT-002 | FR-002 | AC-002 | AppView write limit | 0, 1, 2, 10, or 11 resolvable makes, named and ordinary links, distinct update URLs of one make, an ordinary non-project URL, and unresolved targets | Bypass the client and exercise AppView create, edit, schedule save, and scheduled publication using targets resolvable at each check | 10 distinct makes pass and 11 receive explicit validation. Both exact update URLs for one make consume one slot in total. Non-project and unavailable destinations consume no slot and remain in the authored content. If availability changes before publication, enforce the limit then and preserve the scheduled content when reporting a failure | G-API, G-SCHEDULE |
| IT-003 | FR-003, FR-004 | AC-003, AC-012 | Resolve exact post permalinks | A/B of Alice's M, Bob's visible update, and an unavailable target | Resolve an eligible permalink for Link to project, open the named or unconverted link, and publish a newer update | Both link forms still open the selected update. Bob's link grants no write permission. Optional preview uses eligible fields of the exact target | G-API |
| IT-004 | FR-006, FR-007 | AC-004, AC-005 | Publish a prefilled snapshot with fresh media | Existing A/B; controlled PDS upload/write adapters; all craft variants | Publish edited prefill and a newly uploaded attachment | New owner record has intended details and uploaded attachment; prior text/media not copied; A/B unchanged | G-API, PDS adapter inspection |
| IT-005 | FR-008, FR-009, NFR-004, RULE-001 | AC-006, AC-007, AC-017, AC-020 | Stable grouping and first-party identity | Legacy standalone A, later updates, same-name separate make, regular link | Publish/index and read all representations | Explicit updates group once, initial and legacy identity work, matching details on a new Project post create a separate make, and a regular link cannot advance latest | G-API, G-INDEX + real PostgreSQL |
| IT-006 | FR-010, RULE-002 | AC-008, AC-021 | Current metadata, status and counts | TD-002 with historical/current sentinel values, shared/unrelated crafts and makes | Read project grids, profile counts, filter/search; edit current fields | Latest details alone determine project-field matching; one make per result/count; WIP/finished changes do not create another make | Existing G-API search/profile suites |
| IT-007 | FR-010, NFR-003 | AC-008, AC-016 | Deduplicate before pagination | At least 12 makes, multiple updates per make, matching/filtered entries; page size 2 | Traverse opaque project cursors in each existing applicable query mode over a stable dataset | Every eligible make exactly once, no historical-only matches; valid continuation even with sparse filtered pages; invalid cursor handled by existing envelope | G-API search/cursor suites |
| IT-008 | FR-011, FR-012, NFR-003 | AC-009, AC-010, AC-016 | Associated-post queries and navigation | Mixed updates and ordinary posts, tied publication times, multiple exact project-post URLs for one make and links to other makes | Fetch nearest pages on both sides of an update, follow both cursors, and open exact historical posts | Each page is newest first and excludes the anchor. Paging walks outwards without gaps or duplicates. A cursor is valid only for its update and direction. Named and URL-text facets contribute once per source post and make through eligible targets. Previous follows the recorded source | G-API + real PostgreSQL |
| IT-009 | FR-013 | AC-011 | Social chronology and interactions | Likes, reposts, replies on A/B before C publication | Publish C; read timelines and interactions | Earlier entries/timestamps and interaction subjects unchanged; C is its own post | G-API, existing index/notification fixtures |
| IT-010 | FR-014, NFR-003 | AC-013, AC-016 | Save/reopen and uncertain publication recovery | Supported draft payloads with named hyperlinks, or project identity and source, plus a PDS write that succeeds before response failure | Reload persistence, retry the same operation, and deliver a duplicate event | Reviewed details and link labels/targets survive. One public record and one history contribution result. The unpublished draft has no public effect | G-API, auth/PDS operation fixtures |
| IT-011 | FR-014, FR-015 | AC-013, AC-025 | Scheduled snapshot and worker retries | Saved S from A, newer B, a scheduled regular post with exact project-post links, and private media and worker-clock fixtures | Publish due records and interrupt/retry worker boundary | S retains saved details and source. The regular post retains each linked label and destination. Each valid logical post publishes once, with no pre-due projection. IT-002 verifies limit revalidation at publication | G-SCHEDULE + PostgreSQL/MinIO where applicable |
| IT-012 | FR-009, RULE-002, RULE-007 | AC-014, AC-021, AC-028 | Deletion lifecycle with original URI absent | Root A, updates B/C, posts with links to one or multiple exact updates, and independent fixtures for deletion orders | Index root/intermediate/latest/last deletions, replay events, and open authored URLs and associated history after each deletion | Survivors retain the same make identity. The latest surviving valid update represents it. Count is one while eligible updates survive. Links to each deleted update become unavailable immediately when the delete takes effect, and a regular post stays in history only through an eligible remaining target | G-INDEX, G-API |
| IT-013 | NFR-002 | AC-015 | Rebuild from public records | Valid public records with extra fields, named links, pre-feature ordinary canonical link facets to a project update and a non-project control, and a root-deleted variant | Rebuild clean development projections in controlled/reversed input orders | Same valid make grouping, current details, history and counts. Both link forms contribute when their exact target is available. The non-project link and sole links to absent targets are excluded. Unknown fields survive and rebuild leaves owner records untouched | G-INDEX + G-API, disposable test DB |
| IT-014 | FR-016, RULE-003 | AC-026, AC-022 | Edit linked names and retain fixed make identity | Owned R links M/N, update B in M, expected CID and operation key | Edit R to link M/P, shift the kept name with a preceding text edit, read back, and attempt first-party B reassignment | Named targets survive correct text ranges. Reverse histories converge without count/latest changes from R. B reassignment fails and original publication identity survives | Existing G-API post-edit suites |
| IT-015 | NFR-003, RULE-003, RULE-006 | AC-016, AC-022, AC-027 | Concurrency, tie and replay ordering | B/C share A; distinct and equal publication-order cases; edited records | Deliver permutations/duplicates, edit old update, rebuild | Both updates retained, deterministic latest independent of arrival/edits, no overwrite, count one; policy-specific tie fixture completed after coding plan | G-INDEX + G-API |
| IT-016 | RULE-001 | AC-020 | Hostile/external record relationships | Cross-owner update claims; self/cyclic/non-project refs; valid neighbors | Submit through API and ingest raw external events | Invalid claims cannot merge owners or cycle history; first-party requests rejected before public write; external failures use approved rejection/isolation path without corrupting valid records | G-API, G-INDEX |
| IT-017 | RULE-004, RULE-007 | AC-023, AC-028 | Visibility and deletion of an exact target | Visible regular post R linking only to restricted or deleted B while eligible A of the same make survives, plus a variant where R also links to A | Change B's policy or delete B, then read R, the exact permalink, history, and any preview | R's own text and destination follow R's policy. Target-supplied protected fields are absent. History uses eligible exact targets and includes R once if A remains linked. Deletion preserves grouping through surviving updates | G-API + visibility fixtures |
| IT-018 | RULE-004 | AC-023 | Member/guest policy parity | Owner, follower, blocked/muted viewers, eligible anonymous viewer, and separate authored and target metadata canaries | Open exact post links, fetch project results/count and history, and fetch any supplemental preview | Each surface uses existing applicable gates. Permitted reveals remain available and restricted target-supplied fields are absent from responses | G-API guest/member integration suites |
| IT-019 | NFR-002, RULE-005 | AC-015, AC-024 | Payload and attachment coexistence | Multiple links with each supported quote/external/video/image configuration and unknown fields | API write, inspect PDS record, index, hydrate; applicable edit/draft/schedule round trips | Relationship/attachment fields preserved across all boundaries; existing-invalid combinations fail explicitly, never silently dropping values | G-API, G-SCHEMA, G-INDEX, G-SCHEDULE |

For malformed external relationship tests, assert the integrity outcome now; exact error codes, rejection scope, and field names must be frozen by technical design before concrete tests are written. Never make whole-record dropping an assumed requirement.

## 6. Regression Tests

| ID | Existing Behavior Protected | Requirement IDs | Acceptance Criteria | Test | Automation Target |
|---|---|---|---|---|---|
| REG-001 | Chronological feed and individual interactions | FR-013 | AC-011 | Retain representative feed ordering, reply, quote/repost, and like tests while adding several updates of one make | Existing Flutter social/feed, web social, Go interaction suites |
| REG-002 | Legacy records and ordinary posts | NFR-004 | AC-017 | Existing records without project relationships still render, edit, and search. Pre-feature ordinary link facets can qualify for history after indexing without modifying owner records or converting regular posts to projects | G-SCHEMA, G-API, M-UI, W-UI |
| REG-003 | Media and embed rules | RULE-005 | AC-024 | Existing quote image selection, external cards, video, and image limits retain behavior with zero or multiple project links | Existing media/embed suites plus IT-019 |
| REG-004 | Published edit semantics | RULE-003 | AC-022 | Original URI, publication time, reply/quote refs and unknown fields persist; stale expected-CID edits cannot overwrite newer edits or recreate deletion | Existing post-edit Go/Flutter/web tests |
| REG-005 | Ordinary punctuation and rich text | FR-001, FR-003, FR-005 | AC-001, AC-003, AC-018 | Typing `!` after text or punctuation leaves it as punctuation. Existing mention, hashtag, ordinary link, and UTF-8 range behavior survives project suggestions and URL conversion | Flutter facets tests, web `facet-input.test.ts` and browser tests |
| REG-006 | Draft media privacy and session boundaries | FR-014, RULE-004 | AC-013, AC-023 | Saving relationship-bearing drafts does not publish private payloads/media; account switch cannot restore another owner's draft relationships | Existing draft/schedule privacy/session suites |
| REG-007 | Shared canonical link navigation | FR-004, FR-012 | AC-010, AC-012 | Existing direct post URLs and external confirmation rules still work. Named links with those URLs open the same exact update internally and expose normal project navigation. Lookalike hosts keep standard external-link handling | `app/test/shared/link/external_link_test.dart`, web navigation suites |
| REG-008 | Non-project metadata and unrelated search behavior | FR-010, NFR-004 | AC-008, AC-017 | Grouping changes project views only; ordinary post search and existing additional-craft discovery policies are not accidentally narrowed | Existing Go search contracts and client search-model suites |

## 7. Test Data

Use synthetic disposable fixtures, not feedback authors' accounts or production data. Construct identifiers with existing valid DID/AT URI/TID/CID builders; illustrative names A/B/C/M below are labels, not literal protocol values.

| ID | Purpose | Data | Used By |
|---|---|---|---|
| TD-001 | Ownership and picker | Alice owns 11+ makes with distinct latest publication times, including an older make with a recent edit or incoming link. Bob owns visible M-B. Include independent viewers, duplicate names, unnamed and image-less projects | AT-001–AT-004, AT-019, IT-001–IT-003 |
| TD-002 | Current versus historical search | M: A=WIP with historical-only color/material sentinel; B=finished with current-only sentinel; N is separate with shared name/pattern; ensure old sentinel absent from B's text and structured fields | AT-006, AT-007, IT-005–IT-007 |
| TD-003 | Branching and order | A root; B/C both based on A with controlled distinct publication values; equal-order pair with opposite URI/event order; edit time later than C on A/B | AT-009, AT-014, IT-008, IT-015 |
| TD-004 | Mixed history | Updates A/B/C, R linking exact updates of M and N with two distinct links into M, S with a pre-feature ordinary link facet to A, other interleaved regular posts, and more than two pages without mutation during baseline traversal | AT-008, IT-007, IT-008, IT-013 |
| TD-005 | Draft and scheduling | Snapshot S from A with user-edited details and newly attached media, B published while S waits, a due regular post with mixed exact links whose eligible targets can change, and deterministic operation and timing fixtures | AT-011, AT-012, IT-002, IT-010, IT-011 |
| TD-006 | Deleted source records | Separate root/intermediate/latest/all-delete cases, original AT URI on surviving updates, and regular posts linking only to a deleted target or to more than one update of the same make | AT-015, IT-012, IT-013 |
| TD-007 | Policy and protected-content canaries | Existing block, mute, moderation, lifecycle, and guest fixtures. Visible R links to ineligible B while eligible A represents the same make. Use distinct canaries for authored link text and protected target title/text/media, plus a visible control | AT-016, IT-017, IT-018, REG-006 |
| TD-008 | Attachments and extensions | Synthetic valid new image/video blobs, quote and external embeds, optional unknown fields/union variants; previous-post attachments distinct from newly uploaded attachments | AT-004, AT-005, AT-017, UT-005, UT-009, IT-004, IT-019 |
| TD-009 | Invalid relationships | Self/cyclic refs, cross-owner make/predecessor, non-project target, malformed URI, 11 distinct links, duplicate identity via different source posts | UT-002, UT-003, UT-012, IT-002, IT-016 |
| TD-010 | Existing social interactions | Separate likes, replies, and reposts referencing A/B, with frozen original dates; include saved historical direct URLs | AT-009, AT-010, IT-009, IT-014, REG-001, REG-004 |
| TD-011 | Inline linked labels | Named spans with spaces, accents, or emoji, ordinary mention/tag and web links, named and URL-text link facets for the same exact update, and preceding text edits | AT-003, AT-011, AT-013, AT-019, UT-013, UT-014, REG-005 |

## 8. Manual Checks

| ID | Requirement IDs | Acceptance Criteria | Check | Steps | Expected Result |
|---|---|---|---|---|---|
| MAN-001 | NFR-001 | AC-019 | Actual native assistive technology | On iOS with VoiceOver and Android with TalkBack, operate the project icon, search, result selection, inline links, Link to project conversion, New post options, limit feedback, stale-draft choices, and timeline navigation | Controls and post types are named, state is understandable, focus returns usefully, and journeys can complete without relying on visual layout |
| MAN-002 | NFR-001 | AC-019 | Browser screen reader | On a supported browser/assistive-technology combination, complete the same picker/history journey with keyboard and screen reader, including loading/error/limit feedback | No focus trap, unnamed removal actions, or inaccessible state changes; automated keyboard/axe results corroborated by actual announcements |

Manual checks supplement automation rather than replacing media, persistence, policy, or limit tests. Record platform/browser/version and result independently. Device work in later stages must use the available device tools, not unapproved direct UI-control commands.

## 9. Test Gaps And Risks

| ID | Gap / Risk | Affected Requirement IDs | Reason | Follow-Up |
|---|---|---|---|---|
| GAP-001 | Publication-order field and exact tie-breaker not yet designed | NFR-003, RULE-006 | Requirements define invariant rather than wire/SQL sort key | Coding plan must specify portable ordering and fixed expected winner for equal-order fixtures before concrete UT-010/IT-015 tie assertions; distinct-order tests are fully specified |
| GAP-002 | Public fields, predecessor refresh, and missing-source validation not frozen | FR-009, FR-015, NFR-002, RULE-001 | ADR/Lexicon design remains pending; loading latest details must carry coherent source context | Complete ADR/coding plan with record shapes and source semantics; then bind UT-007–UT-009, IT-013/IT-016 to exact fixtures without changing approved behavior |
| GAP-003 | Proposed client/API test targets and fixtures do not exist yet | All | This stage creates a specification only | Implement incrementally through the approved coding plan; do not label planned coverage as passing evidence |
| GAP-004 | Mocked web/native repositories do not prove backend/PDS end-to-end behavior | FR-014, NFR-002, NFR-003 | Existing browser and native harnesses isolate service boundaries | Corroborate with Go PostgreSQL/PDS-adapter integration tests; any future live disposable-account check needs separately authorized live writes and separate reporting |
| GAP-005 | Actual platform and assistive-technology execution pending | NFR-001 | No devices/browser/AT were exercised during test design | Run automated supported-platform suites later and record MAN-001/MAN-002 separately; unavailable platform remains an explicit gap |
| GAP-006 | Cursor mutation semantics not specified beyond existing conventions | FR-010, FR-011, NFR-003 | New updates can arrive between pages; stable-dataset completeness does not establish snapshot semantics | Preserve existing opaque-cursor behavior and define group-key pagination in coding plan; do not promise a new cross-request snapshot API |
| GAP-007 | Canonical post URL recognition and named link representation | FR-002, FR-003, FR-004, FR-011, FR-014, FR-016, NFR-002 | Post destinations and eligibility are settled. Standard link facets are proposed for the published named representation | Specify recognition of existing canonical post URLs, scheduling validation boundaries, and processing of eligible existing facets during rebuild. Design persistence and offsets for named links. Derive history from eligible exact post targets |
| GAP-008 | Supplemental project preview presentation | FR-004, RULE-004, RULE-005 | Exact-post links define navigation and the target for any preview. Preview placement, optional selection, and number of previews are open | After design settles the interaction, pin additional UI assertions for whatever preview is offered. Exercise viewer-specific hydration and coexistence with supported media and embeds |

GAP-001, GAP-002, GAP-006, and GAP-007 identify technical inputs for affected concrete tests. GAP-008 tracks supplemental preview design independently of inline link coverage.

## 10. Out Of Scope

- A separate public make URL, automatic retargeting to new updates, or inferring associations from unfaceted text.
- Selecting or reusing media from earlier project updates. The normal upload flow supplies attachments for a new update.
- New desktop Flutter targets, new testing frameworks, unrelated draft/quote/scheduling support, and expanded media combinations.
- Make merging, first-party reassignment of published project updates, automatic grouping by names/patterns, collaborative ownership, and finished-only project-count statistics.
- Immutable edit archives, rewriting historic metadata, aggregating social interactions, or historical-field search as current project metadata.
- Production writes, schema publication, deployment, migrations against production, or live account deletion. Local test deletion events concern synthetic fixtures only.
- Claiming hosted sign-in, live PDS/federation, physical-device behavior, or production recovery from mocked/local evidence.

## 11. Handoff To Document Review

- Requirements file: `01-requirements.md` (updated product behavior).
- Test specification: `02-acceptance-tests.md` (this draft).
- Review findings applied: `03-document-review.md` in this folder, DR-001 through DR-005.
- External Plannotator review, if the user initiates it outside this skill: `docs/changes/2026-11-10-project-linking-and-updates/`.
- Recommended first failing test: the IT-005 minimal case with legacy initial A plus a valid same-owner update B, asserting one make, B as current, and a regular link unable to advance it. Bind the public fixture after ADR/reference design, before implementing grouping. This exercises meaningful persisted behavior rather than mirroring a helper.
- Suggested implementation test order: approved record/reference design and public record round trips, identity/ownership and minimal grouping, current metadata/counts/latest ordering and deletion, exact post links and label insertion, link limits and media coexistence, draft/edit/schedule persistence, both client journeys, visibility and regression suites, and device and manual accessibility checks. Add each failing test just before its implementation slice.
- Must coverage: all active requirements and acceptance criteria have planned coverage in the matrix and cases. FR-005 and AC-018 are active again with their existing IDs.
- Review recommendation: **Yes**, Medium risk. Technical design gaps are explicit and must be settled before affected implementation; review this document together with the requirements before writing the coding plan, unless the user explicitly skips that review.
- No implementation tests were executed and no stage commit was requested or created.

Commands discovered for later execution (from the repository root unless stated otherwise; proposed test files must exist first):

```sh
# Start local services only when the implementation/testing stage is authorized.
just dev-d

# Checked-in wrapper supplies the current worktree's PostgreSQL/MinIO settings.
./scripts/appview-test focused ./internal/api ./internal/index ./internal/lexicon/craftsky ./internal/scheduledposts -run 'Project|PostEdit' -v
just test

# Flutter host tests; app-test also prepares checkout-local Rive libraries.
just app-test test/projects
just app-test test/feed/composer
just app-analyze

# Web model tests, checks, and browser tests (commands run from the repo root).
npm --prefix web-client run test -- src/lib/features/composer
npm --prefix web-client run check
npm --prefix web-client run build
npm --prefix web-client run test:e2e:app -- tests/authenticated-project-linking.spec.ts tests/authenticated-project-updates.spec.ts

# Guest policy regression configuration; does not prove live PDS behavior.
npm --prefix web-client run test:e2e:guest

# After public schema changes and approved generation, verify generated output.
just lexgen-check
```

For native journeys use the existing `just app-test-integration DEVICE` recipe on each available supported platform after selecting the device with the available device tools. Actual interactive launches, inputs, screenshots, and recordings use the device tools' bound command. Follow existing test setup documentation and record missing native libraries/device availability explicitly. Do not run live smoke/release/deployment commands as part of this document stage.

After document review and coding-plan approval, run the final repository gates appropriate to the actual changes; the focused commands above are not substitutes for required checks.
