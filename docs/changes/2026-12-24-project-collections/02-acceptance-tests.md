# Acceptance test specification — Collections

## 1. Test strategy

Based on the [approved requirements](01-requirements.md), 24 December 2026. All cases are required design targets. No execution results are claimed. Each alternative input or audience is a separate run with fresh state.

Automate AT journeys in Flutter widgets under `app/test/profile/` and `app/test/projects/`, then exercise navigation and persistence in `app/integration_test/`. Mirror in Playwright under `web-client/tests/` using authenticated and guest suites, with public HTML assertions independent of hydration. Run visitor steps with the specified audience even when setup requires a maker. Use independent sessions against shared state for cross-client checks. Fixture-only UI passes cannot establish durable writes.

Use [project target fixtures](../../../appview/internal/api/project_targets_test.go) and publicReadFixture for Go HTTP and Postgres checks. Pair a recording PDS double with disposable provider verification. Follow the [Flutter raster tests](../../../app/test/profile/widgets/project_share_card_test.dart), [authenticated fixture pattern](../../../web-client/tests/authenticated-project-linking.spec.ts) and [public page tests](../../../web-client/tests/public-pages.spec.ts). Manual checks supplement automation for OS delivery, external rendering and assistive technology.

## 2. Requirement coverage matrix

AT = acceptance, UT = unit, IT = integration, REG = regression, MAN = manual. All except MAN are automation targets.

| Requirement | Criteria | Test IDs |
|---|---|---|
| BR-001 | AC-001 | AT-001, REG-001 |
| BR-002 | AC-010 | AT-013, MAN-001 |
| FR-001 | AC-001 | AT-001 |
| FR-002 | AC-002 | AT-002, AT-003, AT-028, IT-001 |
| FR-003 | AC-003 | AT-004, AT-028 |
| FR-004 | AC-004 | AT-005, AT-006, AT-025, AT-028, IT-003, IT-004, IT-018, REG-002 |
| FR-005 | AC-005 | AT-007, AT-008 |
| FR-006 | AC-005 | AT-007, AT-008, REG-001 |
| FR-007 | AC-006 | AT-009, UT-001, UT-002 |
| FR-008 | AC-007 | AT-010, UT-003 |
| FR-009 | AC-010, AC-011 | AT-013, AT-014, AT-015, IT-006, REG-003, MAN-001 |
| FR-010 | AC-012 | AT-016, AT-017, AT-027, UT-006, IT-007, IT-021, REG-003, MAN-002 |
| FR-011 | AC-012 | AT-016, AT-017, UT-006, IT-007, MAN-002 |
| FR-012 | AC-013 | AT-018, IT-008, REG-004 |
| FR-013 | AC-008 | AT-011, AT-024, IT-005, IT-017 |
| FR-014 | AC-011 | AT-014, AT-015 |
| RULE-001 | AC-014 | AT-019, UT-004 |
| RULE-002 | AC-002, AC-015 | AT-002, AT-003, AT-020, AT-024, AT-028, UT-005, IT-001, IT-017 |
| RULE-003 | AC-008 | AT-011, IT-005 |
| RULE-004 | AC-009 | AT-012, AT-026, IT-002, IT-019 |
| RULE-005 | AC-006, AC-016 | AT-009, IT-009, REG-002 |
| RULE-006 | AC-011 | AT-014, AT-015, IT-005, IT-006, IT-016 |
| NFR-001 | AC-016 | AT-026, IT-009, IT-010, IT-016, IT-019, IT-020 |
| NFR-002 | AC-017 | UT-007, IT-011 |
| NFR-003 | AC-004, AC-018 | AT-005, AT-006, AT-021, AT-025, IT-003, IT-004, IT-012, IT-013, IT-017, IT-018 |
| NFR-004 | AC-019 | AT-022, AT-023, MAN-003 |
| NFR-005 | AC-013, AC-020 | AT-018, AT-027, IT-008, IT-014, IT-015, IT-021, REG-004 |

## 3. Acceptance scenarios

### AT-001 — Arrange a profile

BR-001, FR-001 · AC-001 · Member journeys

```gherkin
Scenario: Arrange a profile
  Given a maker with a pinned project and no collections
  When they create Wardrobe and Gifts and move Gifts first
  Then another client shows Gifts then Wardrobe as titled photographic covers between the bio and tabs
  And a visitor can scroll horizontally but cannot reorder, and an unrelated empty profile has no blank strip
```

### AT-002 — Preview before publishing

FR-002, RULE-002 · AC-002 · Member journeys

```gherkin
Scenario: Preview before publishing
  Given an owner with sewing and knitting projects
  When they search by name, filter by craft, select two makes, preview and cancel
  Then no collection exists on reload
  And submitting an empty selection is blocked
```

### AT-003 — Edit a published collection

FR-002, RULE-002 · AC-002 · Member journeys

```gherkin
Scenario: Edit a published collection
  Given a saved collection containing A, B and C
  When the maker renames it, changes its description, removes B and moves C first
  Then another client shows the new details with C then A at the original link
  And B still exists on the maker’s profile
```

### AT-004 — Organise from a project

FR-003 · AC-003 · Member journeys

```gherkin
Scenario: Organise from a project
  Given A belongs to Wardrobe and two other collections exist on a Plus account
  When the owner opens Add to collections, checks both others and creates a fourth with A preselected
  Then reopening shows A in all four exactly once
  And a visitor has no membership action for A
```

### AT-005 — Recover a partial publication

FR-004, NFR-003 · AC-004 · Member journeys

```gherkin
Scenario: Recover a partial publication
  Given a new project targets Wardrobe and Gifts and the Gifts write fails
  When the maker publishes and views the result
  Then one published project exists in Wardrobe and the message identifies Gifts as the failed addition
  And retry targets Gifts alone and both contain that same make once
```

### AT-006 — Handle a changed target (EC-003)

FR-004, NFR-003 · AC-004 · Member journeys

```gherkin
Scenario: Handle a changed target (EC-003)
  Given a chosen collection fills up or is deleted before submission
  When the project publishes
  Then the success remains visible alongside the failed destination and a way to change the selection
  And recovery never publishes the project again
```

### AT-007 — Browse the gallery and return

FR-005, FR-006 · AC-005 · Member journeys

```gherkin
Scenario: Browse the gallery and return
  Given a shared collection with tall, square and wide images
  When a visitor opens it at phone width and then wide desktop width
  Then two columns expand to more columns with original image proportions and curated reading order
  And the title, optional description, linked maker and share control appear, with editing available only to the owner
```

### AT-008 — Follow the whole project

FR-005, FR-006 · AC-005 · Member journeys

```gherkin
Scenario: Follow the whole project
  Given a dress is in two visible collections and one withheld collection
  When a visitor taps its historical photo and opens Part of
  Then the current eligible dress project lists exactly the two visible destinations
  And following each link opens the right gallery and feed cards have no Part of section
```

### AT-009 — Keep a favourite photograph

FR-007, RULE-005 · AC-006 · Member journeys

```gherkin
Scenario: Keep a favourite photograph
  Given the same dress uses outdoor and studio photos in different collections alongside a video-only make
  When a seam alteration is posted as an update
  Then each gallery retains its own photo and one dress tile leading to the alteration
  And the video tile shows a thumbnail with a play indicator
```

### AT-010 — Use the first eligible project as the cover

FR-008 · AC-007 · Member journeys

```gherkin
Scenario: Use the first eligible project as the cover
  Given A and B use automatic defaults
  When the maker moves B first and chooses an older B photo
  Then another client shows that photo on the profile without manual cover controls
  And removing B makes A the cover
```

### AT-011 — Restore an empty collection

FR-013, RULE-003 · AC-008 · Member journeys

```gherkin
Scenario: Restore an empty collection
  Given a collection has one project
  When the maker removes it or its only media becomes unavailable
  Then the owner can still manage it and sees a flagged retained entry only in the media-loss case
  And visitors see no listing, gallery or preview content until adding a make or restoring eligible media revives the same URL
```

### AT-012 — Downgrade without losing work

RULE-004 · AC-009 · Member journeys

```gherkin
Scenario: Downgrade without losing work
  Given a Plus maker has five collections including one empty collection
  When their plan changes to Free
  Then all five remain manageable, the four populated ones stay visible, and editing, reordering and sharing still work
  And creation fails at five and three, then succeeds after deletion down to two
```

### AT-013 — Keep a shared link working

BR-002, FR-009 · AC-010 · Guest and member journeys

```gherkin
Scenario: Keep a shared link working
  Given the owner, another member and a guest can view Wardrobe
  When each copies or shares its link before the owner changes handle, title and order
  Then all three URLs are identical and open the updated collection
  And a fresh anonymous HTML request without JavaScript contains the current title, maker, cover and canonical link
```

### AT-014 — Restrict guest viewing

FR-009, FR-014, RULE-006 · AC-011 · Guest and member journeys

```gherkin
Scenario: Restrict guest viewing
  Given a guest has a previously working URL
  When the maker disables guest viewing and the guest requests it again
  Then the page offers sign-in without disclosing the collection or its media
  And after sign-in an eligible member returns to that collection, while a blocked member cannot view it
```

### AT-015 — Report a collection

FR-009, FR-014, RULE-006 · AC-011 · Guest and member journeys

```gherkin
Scenario: Report a collection
  Given two collections share a title
  When a guest or signed-in viewer reports the second collection’s description
  Then a moderator can identify the second record and inspect the reported content
  And applying a hold removes its public surfaces and leaves the first intact
```

### AT-016 — Share a custom card

FR-010, FR-011 · AC-012 · Member journeys

```gherkin
Scenario: Share a custom card
  Given a maker has five eligible tiles including a video thumbnail
  When they open Create a share image below the description, replace one of the first four in Edit projects, reorder, tap Done and export both formats
  Then each export shows the chosen order, title, maker name, avatar, handle, branding and a bottom-aligned footer without a QR code
  And the gallery order stays unchanged and a new export starts from the first four
```

### AT-017 — Revalidate before export (EC-004)

FR-010, FR-011 · AC-012 · Member journeys

```gherkin
Scenario: Revalidate before export (EC-004)
  Given the card preview contains a photograph that becomes ineligible
  When the owner requests export
  Then the stale image is excluded and the preview refreshes before sharing
  And when no usable selection remains no file is shared
```

### AT-018 — Delete only the collection

FR-012, NFR-005 · AC-013 · Member journeys

```gherkin
Scenario: Delete only the collection
  Given Wardrobe and Gifts share a project
  When the maker cancels deletion then explicitly confirms deletion of Wardrobe
  Then cancel leaves both intact and confirmation retires only Wardrobe and frees one slot
  And Gifts, its project and media remain accessible
```

### AT-019 — Enter collection details

RULE-001 · AC-014 · Member journeys

```gherkin
Scenario: Enter collection details
  Given a collection already uses a 50-character emoji name
  When the owner reuses the name with a 500-character description containing a safe link
  Then the two URLs differ and the new description link opens its intended destination
  And blank names and over-limit values show corrective feedback without losing edits
```

### AT-020 — Reach the project limit

RULE-002 · AC-015 · Member journeys

```gherkin
Scenario: Reach the project limit
  Given 199 distinct makes are saved including an unavailable entry
  When the owner adds an eligible video project followed by another make
  Then the video occupies slot 200 and the next addition is refused
  And removing the flagged entry frees one slot
```

### AT-021 — Resolve a concurrent edit

NFR-003 · AC-018 · Member journeys

```gherkin
Scenario: Resolve a concurrent edit
  Given web and mobile open the same revision
  When web changes the first project photo and mobile submits an older reordered copy
  Then mobile offers conflict recovery without reverting the saved photo
  And reapplying the order against refreshed data preserves both changes
```

### AT-022 — Recover without destructive changes (EC-005)

NFR-004 · AC-019 · Member journeys

```gherkin
Scenario: Recover without destructive changes (EC-005)
  Given a populated collection is open
  When connectivity fails during a refresh and later recovers
  Then a retry restores the saved items without reporting an empty or deleted collection
  And loading, error and retry states are distinguishable to assistive technology
```

### AT-023 — Operate without dragging

NFR-004 · AC-019 · Member journeys

```gherkin
Scenario: Operate without dragging
  Given a maker uses keyboard or accessible mobile controls
  When they create, reorder both levels, choose a project photo, browse and share
  Then each task completes without dragging, with labelled actions and predictable focus
  And at large text sizes actions remain reachable and tile alternatives identify the projects
```

### AT-024 — Edit around an unavailable project

FR-013, RULE-002 · AC-008, AC-015 · Member journeys

```gherkin
Scenario: Keep a flagged item while editing other work
  Given A has lost all media and B remains visible
  When the owner renames the collection, moves B first and adds eligible C
  Then the saved editor shows B, flagged A and C with three slots used
  And visitors see B and C only with a count of two
  When the owner removes A and tries to add it again before media returns
  Then removal frees a slot and the new addition is refused
```

### AT-025 — Recover after scheduled publication

FR-004, NFR-003 · AC-004 · Member journeys

```gherkin
Scenario: Recover a failed addition from another device
  Given a scheduled project published and joined Wardrobe but failed to join Gifts
  And the original schedule has been cleaned up and the app restarted
  When the owner opens the published project on another device
  Then only the owner sees a private notice naming Gifts and a retry control
  When retry succeeds and the owner refreshes both devices
  Then the notice clears and each collection links once to the same post
  And no additional post or Wardrobe write occurred
```

Repeat with all additions failing. The project remains published. For a full or deleted target, resolve the outstanding choice without another publication. Inspect anonymous and other-member responses for private details before retry.

### AT-026 — Honour externally created collections

RULE-004, NFR-001 · AC-009, AC-016 · Member journeys

```gherkin
Scenario: Compare a downgrade with external creation after rebuild
  Given two Free makers each own five valid collections including one empty collection
  And one downgraded from Plus and the other wrote all five via another client
  When projections are rebuilt from their repositories
  Then both can manage five and visitors can open four by profile and direct link
  And both can edit, reorder, delete and share populated collections
  And neither can create via CraftSky at five or three but both can at two
  And switching to another DID with spare capacity permits creation independently
```

### AT-027 — Protect an in-progress card export

FR-010, NFR-005 · AC-012, AC-020 · Member journeys

```gherkin
Scenario: Switch accounts before file delivery
  Given a guest-restricted owner opens a card preview
  Then the preview and copy action are available without a guest warning
  When the active DID changes while the image is rendering
  Then the preview clears and the pending result cannot reach download or sharing
  And the new account cannot reopen the previous owner’s export
```

### AT-028 — Add a video from each entry point

FR-002, FR-003, FR-004, RULE-002 · AC-002, AC-003, AC-004, AC-015 · Member journeys

```gherkin
Scenario Outline: Add the final eligible project
  Given a collection with 199 entries
  When the maker adds a video-only make using the <path>
  Then slot 200 shows its video thumbnail with a play indicator
  And another addition through that path cannot consume slot 201

  Examples:
    | path              |
    | collection editor |
    | project shortcut  |
    | project composer  |
```

Repeat each path with available space and no eligible media. No membership is created. Verify rejection separately from successful post publication. Inspect picker traffic for compact video metadata. Opening a tile still navigates to the project.

## 4. Unit test cases

| ID | Requirements | Criteria | Focus | Setup and action | Expected result | Target |
|---|---|---|---|---|---|---|
| UT-001 | FR-007 | AC-006 | Automatic selection (ASM-001) | Current photo, historical photos newest first, video, then no media. Remove each source in turn. | Prefer current photo, then newest eligible historical photo, then video thumbnail, then unavailable. | Go media resolver |
| UT-002 | FR-007 | AC-006 | Image identity (EC-001) | Move chosen photo to another index, then remove it and place a different image at its old index. | Follow original identity across moves. On loss run fallback within that make, never blindly reuse the index. | Go media resolver |
| UT-003 | FR-008 | AC-007 | Cover crop | Portrait and landscape fixtures with corner markers, extreme positions, swapped first item. | Crop stays in bounds, manual landmark persists and automatic selection follows order. | Flutter and web geometry |
| UT-004 | RULE-001 | AC-014 | Unicode and links (ASM-002) | 49/50/51 and 499/500/501 graphemes, combining accents, family emoji, IME, paste, whitespace, unsafe schemes and byte limits ±1. | Both clients and server agree on saved values, preserve whole clusters, reject oversize or blank names and never activate unsafe links. | Go, Dart and web validators |
| UT-005 | RULE-002 | AC-015 | Distinct membership | Two updates of A, B, a foreign make, ordinary post and media-free make. | Only one A and B qualify, with independent membership in another collection. Refuse invalid additions. | Go membership rules |
| UT-006 | FR-010, FR-011 | AC-012 | Card layout (ASM-003) | 1, 2, 3, 4 and 5 eligible images, absent avatar or display name, long title, each ratio. | Render up to four without empty cells, use existing identity fallbacks, preserve legible attribution and footer spacing. | Flutter raster and web canvas |
| UT-007 | NFR-002 | AC-017 | Sparse pages | A hidden run crossing a cursor boundary with visible items afterwards. | Continuation reaches all visible items in order exactly once, with no hidden entries in counts. | Go pagination |

## 5. Integration test cases

| ID | Requirements | Criteria | Focus | Setup and action | Expected result | Target |
|---|---|---|---|---|---|---|
| IT-001 | FR-002, RULE-002 | AC-002, AC-015 | Mutation boundary | Send create and edit requests with 0, 1, 199, 200, 201 entries and UT-005 invalid combinations. | Only edits allow zero. Invalid requests leave the previous revision untouched and dispatch no PDS write. | Go API and PDS spy |
| IT-002 | RULE-004 | AC-009 | Entitlements | Free at 2/3 and Plus and Business at 19/20. Exercise editor, project shortcut and direct API. Race two requests for the final slot behind a barrier. | Only one final create succeeds, including empty records in counts. Reject excess writes before dispatch. Both paid tiers retain all features. | Go Postgres and clients |
| IT-003 | FR-004, NFR-003 | AC-004 | Write sequence | Trace publication with no targets, failed publication, two successes and a lost membership response after commit. | No membership before confirmed publication. No selection or failed publication yields zero additions. Reconcile committed writes before retrying, with one post and at most one entry per target. | Go command harness |
| IT-004 | FR-004, NFR-003 | AC-004 | Scheduled publishing (ASM-004) | Schedule with two selections, inspect public reads, remove one destination, advance clock and replay the worker. Repeat with cancellation. | No early public membership or leaked selections. Recheck eligibility, keep successful addition once, record the failed target for recovery. Cancellation writes neither. | Go scheduledposts |
| IT-005 | FR-013, RULE-003, RULE-006 | AC-008, AC-011 | Viewer isolation (EC-002) | Warm as owner, then read as guest and member with all items withheld only for that viewer. Repeat in reverse order. | No inaccessible collection in summaries, Part of, gallery or metadata. Owner still sees intact membership and the stored record is unchanged. | Go public reads and SSR |
| IT-006 | FR-009, RULE-006 | AC-011 | Policy matrix | Independently toggle guest opt-out, either block direction, warning, account hold, collection hold, project hold and historical photo removal. Inspect fresh JSON, HTML, preview tags and media requests. | Apply existing audience policy before selecting tiles, counts, links and covers. No withheld canaries, URLs or image fetches. Eligible siblings remain where policy permits. | Go privacy and web guest |
| IT-007 | FR-010, FR-011 | AC-012 | Validate real files | Capture shared and downloaded bytes for both clients and ratios using UT-006 fixtures. Decode the PNG and check the copied link separately. | Width × 5 equals height × 4 or width × 16 equals height × 9 respectively. Verify selected colour landmarks, attribution and sanitised filename and canonical copied link. No gallery mutation. | Flutter raster and Playwright |
| IT-008 | FR-012, NFR-005 | AC-013 | Deletion boundary | Snapshot disposable repo. Try cancel, wrong owner, wrong namespace and stale session, then confirm valid deletion and replay the result. | Only the named owned collection is deleted once. Diff proves other records and blobs unchanged. Projection, quota, Part of and links converge. | Go API, PDS spy and index |
| IT-009 | NFR-001, RULE-005 | AC-016 | Repository rebuild | Save ordered collections via AppView. Rebuild clean projections with collection before posts and vice versa, duplicate events, absent root, surviving update and late stale upsert after deletion. | One record per surviving collection, no media copies, same orders, selected photos, crop and current destinations. No resurrection or duplicate tiles. | Go index and Postgres |
| IT-010 | NFR-001 | AC-016 | Worst-case capacity | Encode 200 distinct longest supported references with individual historical selections, maximum text and crop. Validate, write and read back through disposable provider. | Record fits approved schema and provider limits with no truncation. Compare decoded fields and record actual byte size. Failure blocks schema sign-off. | Go codec and provider |
| IT-011 | NFR-002 | AC-017 | Read cost | Capture profile, gallery payloads, query traces and metadata requests for 1 and 200 entries, including hidden runs. | Summaries omit item lists. Bounded pages carry dimensions and labels without complete posts, engagement or per-item metadata requests. Query work is batched per page. Traverse to exact visible sequence. | Go query fixtures and client request spies |
| IT-012 | NFR-003 | AC-018 | Ambiguous save (EC-005) | Drop response after accepted create, edit and delete separately. Also disconnect before dispatch. Retry after reconciliation. | No false success or duplicate records. Confirm current state before retry and preserve unrelated edits. A missing response alone never means deletion. | Go commands and client state |
| IT-013 | NFR-003 | AC-018 | Interrupted profile order | Fail a reorder mid-operation and reload both clients before retry. | Both display actual persisted order, all surviving collections appear once and retry reaches requested order. | Go and cross-client fixtures |
| IT-014 | NFR-005 | AC-020 | Owner and consent | Substitute another DID, unrelated source update, stale grant or different account between selection and save. Attempt card action as guest and member visitor. | No unauthorised write or owner export. Visitors retain link sharing. Recover missing grants through consent and retry only under original identity. | Go auth and client actions |
| IT-015 | NFR-005 | AC-020 | Diagnostic sinks | Inject unique text, token, destination and media canaries into failed operations, including partial publication. Capture serialized sinks. | Approved operation context distinguishes outcomes. No protected canary appears in logs, telemetry or public errors. | Go observability and client sinks |
| IT-016 | RULE-006, NFR-001 | AC-011, AC-016 | External records | Ingest foreign make and mismatched media references, then externally authored excess collections. | No foreign content is presented or automatically deleted. Preserve repository data and reject further over-quota AppView creates. Compare valid excess records in IT-019. | Go ingestion |
| IT-017 | FR-013, RULE-002, NFR-003 | AC-008, AC-015, AC-018 | Prior revision | Run AT-024, try changing A’s photo to a foreign reference, then remove A elsewhere and submit a stale edit retaining it. | Reject invalid substitutions and stale saves. A stays removed after refresh. Explicit re-addition requires current eligibility. | Go API and Postgres |
| IT-018 | FR-004, NFR-003 | AC-004 | Restart boundaries | Interrupt after post acceptance and separately after one membership succeeds. Replay, clean up the schedule and run AT-025. Repeat with lost acknowledgement, cancellation before publication and account switch. | Reconcile before retry. One published record and one membership per successful target. Outstanding work survives cleanup only for its owner. No public recovery data or work after cancellation. | Go worker and API |
| IT-019 | RULE-004, NFR-001 | AC-009, AC-016 | Equal treatment | Run AT-026 with API creates and both UI creation paths. Compare links and counts before and after replay. | Quota depends on DID and valid owned count, including empty records. No automatic hiding or deletion of excess populated collections. | Go ingestion and clients |
| IT-020 | NFR-001 | AC-016 | Tied order | Give two records equal profile position and distinct stable keys. Rebuild twice in opposite delivery orders and repeat one event. | Both clients and rebuilds show each once in the same relative order per the documented tie-break. | Go index and clients |
| IT-021 | FR-010, NFR-005 | AC-012, AC-020 | Delayed rendering | Pause export before handing bytes to the platform, switch DID, resume and inspect file and share spies. Repeat without switching. | No old preview, download or share on switch. Original owner can export normally after the guest restriction explanation. | Flutter and Playwright |

## 6. Regression tests

| ID | Requirements | Criteria | Focus | Setup and action | Expected result | Target |
|---|---|---|---|---|---|---|
| REG-001 | BR-001, FR-006 | AC-001, AC-005 | Profile and feed | Compare pins, tabs, chronological feed, search results and feed cards before and after curation. | Same chronology, pins and card controls, no automatic post or collection search result. | Flutter profile and Playwright |
| REG-002 | FR-004, RULE-005 | AC-004, AC-006 | Existing publishing | Publish a normal post, unselected project and update to an included make. | Existing post URLs and social interactions remain intact. Update requires no repeat selection. | Go project targets and composer |
| REG-003 | FR-009, FR-010 | AC-010, AC-012 | Existing sharing | Share a project and profile before and after opening a collection card, then switch accounts. | Original targets and formats remain correct. No stale collection export or image leaks across accounts. | Flutter and web share-card suites |
| REG-004 | FR-012, NFR-005 | AC-013 | Account lifecycle | Compare explicit single deletion with permanent deletion in a disposable repository containing mixed namespaces. | Single action stays scoped. Registered collection participates in existing authorised account deletion. Unrelated namespaces survive. | Go accountdeletion |

## 7. Test data

Reset fixtures between variants. Use synthetic accounts, unique media fingerprints and disposable repositories only.

| ID | Fixture | Consumers |
|---|---|---|
| TD-001 | Maker, unrelated member, blocked viewer, guest and moderator. Wardrobe and Gifts have distinct keys. Include duplicate names and a changed handle. | AT-001–AT-018, AT-024–AT-028, IT-005, IT-006 |
| TD-002 | Dress A with early outdoor and studio shots and a later alteration, video B, landscape C, media-free D, foreign and ordinary posts. Use real valid fixture identifiers. | AT-007–AT-011, UT-001–UT-005 |
| TD-003 | Free, Plus and Business snapshots, empty records, 201 distinct makes, maximal identifiers and multibyte text. | AT-012, AT-019, AT-020, IT-001, IT-002, IT-010, IT-011 |
| TD-004 | Two clients, revision barriers, controlled clock, write ledger, delayed Tap delivery and injectable response loss. | AT-005, AT-006, AT-021, AT-022, IT-003, IT-004, IT-008–IT-013, IT-017–IT-021 |
| TD-005 | Five differently coloured and labelled images with asymmetric crop markers, one video thumbnail, sensitive canaries and a missing-avatar variant. | AT-016, AT-017, IT-006, IT-007, IT-015 |

## 8. Manual checks

| ID | Requirements | Criteria | Focus | Setup and action | Expected result | Target |
|---|---|---|---|---|---|---|
| MAN-001 | BR-002, FR-009 | AC-010 | Real link delivery | Tap the same external link from messaging on iOS and Android when terminated and backgrounded, then without the app. | Installed clients reach the intended gallery in both states. Uninstalled devices reach the web page. Inspect a fresh unfurled link for safe metadata. | Device and messaging client |
| MAN-002 | FR-010, FR-011 | AC-012 | Export legibility | Share each format through native share sheets and web download, open the copied link on another phone and inspect compressed output. | Copied link opens correct destination, text and credit remain readable and crops match preview. | Physical devices |
| MAN-003 | NFR-004 | AC-019 | Assistive technology | Repeat AT-023 with VoiceOver, TalkBack and desktop keyboard plus screen reader at enlarged text. | Order announcements, photo selection controls, gallery focus and recovery are understandable without visual or drag cues. | Device and browser |

## 9. Test gaps and risks

High risk. These are pending decisions or evidence needs, not passing results.

| ID | Related coverage | Remaining evidence or decision |
|---|---|---|
| GAP-001 | NFR-001, RULE-001, AC-014, AC-016, IT-010 | Freeze byte budgets and portable ordering before schema sign-off. Measure actual encoded size against provider limits and verify replay order for tied positions. |
| GAP-002 | RULE-004, AC-009, IT-002, IT-016 | Resolved by Q13. Verify parity with downgrades in AT-026 and IT-019. |
| GAP-003 | FR-004, AC-004, IT-004 | Resolved by Q12. Verify private recovery on the published project in AT-025 and IT-018. |
| GAP-004 | NFR-005, FR-009, AC-010, AC-020 | Local doubles cannot prove refreshed provider grants, Tap filter rollout or OS associations. Require isolated provider and signed-device evidence before release. |
| GAP-005 | FR-012, AC-013, IT-008 | Before implementing deletion, record the narrow ADR and repository rule amendment. No live deletion is authorised by this specification. |

## 10. Out of scope

No private boards, collaboration, new discovery feeds, standalone uploads or template editor. Do not assert that third-party caches or downloaded images can be revoked. Inspect fresh responses. Production mutation and deployment are outside this stage.

## 11. Handoff to document review

Review [01-requirements.md](01-requirements.md) with `02-acceptance-tests.md` in `docs/changes/2026-12-24-project-collections/`. See [the repeat review](03-document-review.md). No blocking test-design questions. Review the gaps before their affected implementation steps. Explicit approval is required before implementation.

Start with UT-005 failing on two updates of one make. Follow with IT-017, IT-001 and IT-010, ordering and replay, authority and quota races, publication recovery, guest safety, both clients, exports and device verification.

Future commands from the repository root include `just test`, `just app-test`, `just app-test-integration DEVICE`, `just app-test-guest-integration DEVICE` and `just web-check`. Use the pinned Flutter SDK. From `web-client/` run `npm run test:e2e:guest` and `npm run test:e2e:app`. Record per-case evidence and distinguish fixture, provider and physical-device results.
