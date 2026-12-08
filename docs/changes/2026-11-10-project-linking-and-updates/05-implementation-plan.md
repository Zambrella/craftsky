# TDD implementation plan for project linking and updates

## Inputs

- [Requirements](01-requirements.md)
- [Acceptance tests](02-acceptance-tests.md)
- [Document review](03-document-review.md)
- [Coding plan](04-coding-plan.md)

## Implementation rules

- Tie each change to a requirement and acceptance criterion.
- Add one behavior test at a time and confirm that it fails for the expected reason.
- Run the same focused test after the implementation. Refactor after it passes.
- Record evidence and any coverage gaps in this document.

## Test order

| Step | Phase | Test | Requirements | Acceptance criteria | Expected initial state | Status |
|---|---|---|---|---|---|---|
| 1 | 1 | IT-005 | FR-008, FR-009, NFR-004, RULE-001 | AC-006, AC-007, AC-017, AC-020 | Fails on baseline | Grouping passes |
| 2 | 1 | UT-009 | NFR-002 | AC-015 | Fails on baseline | AppView round trip passes |
| 3 | 1 | UT-010 | NFR-003, RULE-006 | AC-016, AC-027 | Fails on baseline | TID comparator passes |
| 4 | 1 | UT-012 | RULE-001 | AC-020 | Fails on baseline | Index validation passes |
| 5 | 1 | IT-015 | NFR-003, RULE-003, RULE-006 | AC-016, AC-022, AC-027 | Fails on baseline | PostgreSQL replay and ordering pass |
| 6 | 1 | IT-016 | RULE-001 | AC-020 | Fails on baseline | Create admission and external isolation pass |
| 7 | 1 | REG-002 | NFR-004 | AC-017 | Check baseline and feature cases | Legacy projection and backfill pass |
| 8 | 2 | AT-007 | BR-003, FR-010, RULE-002 | AC-008, AC-021 | Fails on baseline | AppView and optimistic distinct count checks pass |
| 9 | 2 | AT-010 | FR-013 | AC-011 | Fails on baseline | Individual post and chronological feed regressions pass |
| 10 | 2 | AT-014 | RULE-003, RULE-006 | AC-022, AC-027 | Fails on baseline | AppView replay and ordering pass |
| 11 | 2 | AT-015 | FR-009, RULE-007 | AC-014, AC-028 | Fails on baseline | AppView deletion cases pass |
| 12 | 2 | AT-016 | RULE-004 | AC-023 | Fails on baseline | Member and guest visibility fixture passes |
| 13 | 2 | IT-006 | FR-010, RULE-002 | AC-008, AC-021 | Fails on baseline | Discovery and distinct count pass |
| 14 | 2 | IT-007 | FR-010, NFR-003 | AC-008, AC-016 | Fails on baseline | Grouped pagination and pinned cursor state pass |
| 15 | 2 | IT-008 | FR-011, FR-012, NFR-003 | AC-009, AC-010, AC-016 | Fails on baseline | History query and navigation pass |
| 16 | 2 | IT-009 | FR-013 | AC-011 | Fails on baseline | Individual updates and social regressions pass in combined fixtures |
| 17 | 2 | IT-012 | FR-009, RULE-002, RULE-007 | AC-014, AC-021, AC-028 | Fails on baseline | Project and exact-target deletion passes |
| 18 | 2 | IT-013 | NFR-002 | AC-015 | Fails on baseline | Serving-record backfill passes |
| 19 | 2 | IT-017 | RULE-004, RULE-007 | AC-023, AC-028 | Fails on baseline | Member and guest target visibility passes |
| 20 | 2 | IT-018 | RULE-004 | AC-023 | Fails on baseline | Member and guest core policy fixture passes |
| 21 | 2 | REG-001 | FR-013 | AC-011 | Check baseline and feature cases | AppView and client chronology regressions pass |
| 22 | 2 | REG-008 | FR-010, NFR-004 | AC-008, AC-017 | Check baseline and feature cases | AppView search regressions pass |
| 23 | 3 | AT-002 | BR-001, FR-002 | AC-002 | Fails on baseline | AppView limit and both pickers covered |
| 24 | 3 | AT-003 | FR-003, FR-004, RULE-001 | AC-003, AC-007, AC-020 | Fails on baseline | Web paste conversion and exact URL checks pass |
| 25 | 3 | AT-009 | BR-003, FR-004, FR-012 | AC-010, AC-012 | Fails on baseline | AppView, browser, and Flutter keyboard navigation pass |
| 26 | 3 | AT-011 | FR-014 | AC-013 | Fails on baseline | Restored client links and AppView replay tests pass |
| 27 | 3 | AT-012 | FR-015 | AC-025 | Fails on baseline | Web stale refresh and saved schedule tests pass |
| 28 | 3 | AT-013 | FR-016, RULE-003 | AC-026, AC-022 | Fails on baseline | Facet edit and immutable update paths covered |
| 29 | 3 | AT-017 | RULE-005 | AC-024 | Fails on baseline | Verified video with project links and checked existing attachment paths |
| 30 | 3 | UT-002 | FR-002 | AC-002 | Fails on baseline | Distinct target and returned-make deduplication cases pass |
| 31 | 3 | UT-003 | FR-003 | AC-003 | Fails on baseline | Canonical recognition, conversion, and ordinary URL cases pass |
| 32 | 3 | UT-004 | FR-004 | AC-012 | Fails on baseline | Exact post navigation and unavailable-target cases pass |
| 33 | 3 | UT-007 | FR-014 | AC-013 | Fails on baseline | Client round trips and scheduled snapshots pass |
| 34 | 3 | UT-008 | FR-015 | AC-025 | Fails on baseline | Web stale refresh passes and scheduled state stays frozen |
| 35 | 3 | UT-011 | RULE-005 | AC-024 | Fails on baseline | Existing embed regressions and linked video fixture pass |
| 36 | 3 | UT-014 | FR-014, FR-016 | AC-013, AC-026 | Fails on baseline | UTF-8 link spans and facet-only edit cases pass |
| 37 | 3 | IT-002 | FR-002 | AC-002 | Fails on baseline | Immediate resolver, scheduled dispatch, and web cases pass |
| 38 | 3 | IT-003 | FR-003, FR-004 | AC-003, AC-012 | Fails on baseline | Exact target fixture passes |
| 39 | 3 | IT-010 | FR-014, NFR-003 | AC-013, AC-016 | Fails on baseline | Accepted-create recovery passes |
| 40 | 3 | IT-011 | FR-014, FR-015 | AC-013, AC-025 | Fails on baseline | Saved and missing-predecessor publication passes |
| 41 | 3 | IT-014 | FR-016, RULE-003 | AC-026, AC-022 | Fails on baseline | Facet-only edit, immutable relationship, and history checks pass |
| 42 | 3 | IT-019 | NFR-002, RULE-005 | AC-015, AC-024 | Fails on baseline | Verified video fixture retains both project link facets |
| 43 | 3 | REG-003 | RULE-005 | AC-024 | Check baseline and feature cases | Media and embed regressions pass |
| 44 | 3 | REG-004 | RULE-003 | AC-022 | Check baseline and feature cases | Published edits retain make, predecessor, and publication date |
| 45 | 3 | REG-006 | FR-014, RULE-004 | AC-013, AC-023 | Check baseline and feature cases | Private draft and schedule regressions pass |
| 46 | 3 | REG-007 | FR-004, FR-012 | AC-010, AC-012 | Check baseline and feature cases | Existing direct navigation and exact named links pass |
| 47 | 4 | AT-001 | BR-001, FR-001 | AC-001 | Fails on baseline | Both client link journeys pass |
| 48 | 4 | AT-004 | BR-002, FR-006, FR-009, RULE-001 | AC-004, AC-007 | Fails on baseline | Web and both native update journeys pass |
| 49 | 4 | AT-005 | BR-002, FR-007 | AC-005 | Fails on baseline | Native fresh-attachment journey passes |
| 50 | 4 | AT-006 | FR-008, NFR-004 | AC-006, AC-017 | Fails on baseline | New make and saved source behavior covered |
| 51 | 4 | AT-008 | BR-003, FR-011 | AC-009 | Fails on baseline | AppView history, guest transport, and web journeys pass |
| 52 | 4 | AT-018 | NFR-001 | AC-019 | Fails on baseline | Focused keyboard and native UI checks pass |
| 53 | 4 | AT-019 | FR-005 | AC-018 | Fails on baseline | Both client triggers pass |
| 54 | 4 | AT-020 | FR-017 | AC-029 | Fails on baseline | Optional name and shared AppView fallback checks pass |
| 55 | 4 | UT-001 | FR-001 | AC-001 | Fails on baseline | Picker journeys pass. Stale response permutations were not run separately |
| 56 | 4 | UT-005 | FR-006, FR-007 | AC-004, AC-005 | Fails on baseline | Authoritative seed and client prefill checks pass |
| 57 | 4 | UT-006 | FR-008 | AC-006 | Fails on baseline | Separate make identity and explicit source selection pass |
| 58 | 4 | UT-013 | FR-005 | AC-018 | Fails on baseline | Flutter and Svelte trigger tests pass |
| 59 | 4 | UT-015 | FR-017 | AC-029 | Fails on baseline | AppView label fallback passes |
| 60 | 4 | IT-001 | FR-001, FR-006, RULE-004 | AC-001, AC-004, AC-023 | Fails on baseline | Owned and exact lookup fixture passes |
| 61 | 4 | IT-004 | FR-006, FR-007 | AC-004, AC-005 | Fails on baseline | Owned source and frozen record tests pass |
| 62 | 4 | REG-005 | FR-001, FR-003, FR-005 | AC-001, AC-003, AC-018 | Check baseline and feature cases | Existing rich-text and ordinary preview tests pass |
| 63 | 4 | MAN-001 | NFR-001 | AC-019 | Manual observation | Spoken output and OS traversal unverified |
| 64 | 4 | MAN-002 | NFR-001 | AC-019 | Manual observation | Screen-reader announcements unverified |

## Implementation steps

### IT-005 · Group a legacy project and its update

- Use the transactional indexer with an isolated PostgreSQL schema and read the owner's project grid through AppView's post store.
- Index initial project A, later project B declaring A as the make and predecessor, and regular post R with a canonical link to B.
- Run `./scripts/appview-test focused ./internal/index -run '^TestProjectUpdateGroupsLegacyRoot$' -v`.
- Confirmed red against isolated PostgreSQL 16. A, B and R were individually readable, and the project grid returned B and A where the test expected only B.
- The [record ADR](../../adr/030-project-update-identity-and-post-links.md) specifies the optional update metadata. The maintainer approved the AppView projection migration and local test execution.
- Regenerated the Go types, CBOR methods and embedded validation schema. `just lexgen-check` and `go test ./internal/lexicon/craftsky ./internal/lexicon/schema` passed.
- The same integration test reached its expected failing assertion after regeneration. The existing index suite passed with `./scripts/appview-test focused ./internal/index -skip '^TestProjectUpdateGroupsLegacyRoot$'`.
- The grouping test passed with migration 000137 after the projector stored both references and the grid selected the current project per make. Focused index, author grid, pin, and video publication regressions passed.

### UT-009 · Preserve project relationships through the public record codec

- `TestProjectUpdatesJSONAndCBORRoundTrip` failed against the baseline generated bindings because they dropped `project.update`. It passed with the regenerated bindings, including the legacy shape and unknown details variant.

### UT-010 · Compare publication timestamps and exact post URIs

- `TestProjectPublicationOrderUsesTIDTimeAndURITieBreak` passed with adjacent publication microseconds and differing clock IDs at equal time. The first grouping slice already supplied the comparator. Delivery permutations and old-post edits are covered by IT-015.

### AppView projection, discovery, and history

- Confirmed the legacy-facet projection failed with zero projected edges, then passed after adding exact-target extraction and migration 000138. The shared extractor also feeds authoring validation.
- Confirmed older details matched search and profile counts counted updates separately before grouping. Chronological and popular browse, relevance, and distinct counts passed after switching those queries to current representatives.
- Confirmed the project pin used the original post until it resolved through the current representative. The saved pin still points to the original and its list cursor changes when the representative changes.
- The first history query returned an empty page before implementation. The finished query passed exact-target deduplication and keyset pagination. The local member and anonymous security fixture verified that a hidden target did not contribute membership and that the visible authored link survived. Deleting an original, intermediate, latest or exact linked target passed focused checks.
- Confirmed the backfill failed to process an existing row before implementation. Bounded batches recovered the same history from stored public projection data. The AppView worker retries using the normal batch runner.

### AppView authoring and recovery

- The imported standard link facet limit test admitted 11 makes before the shared policy was added. Afterward 10 distinct eligible makes passed, including multiple URLs for a single make. An unresolved target consumed no slot.
- The member API returned owned matches via the current representative, resolved an eligible other-owner exact update by permalink, and produced an owner-only authoritative structured seed. Validated update sources are sent as a separate `projectUpdateSource` pair and written under `project.update` only after new-dispatch admission. A replay can compare the same frozen record after the source is removed.
- The scheduled journal tests confirm save and dispatch validation, payload preservation on definite rejection, and recovery after an accepted write. A saved update retains its structured details if its predecessor goes missing and a valid make survives. A selected post key must follow its predecessor for either fresh publication path.
- Flutter and Svelte developed their focused client tests in parallel once the API shapes were fixed. The table keeps the planned feature order and records the evidence from focused tests and shared fixtures. The implementation steps record the individual baseline failures that were run.

### Cross-client verification

- The full `just appview-check` gate passed, including regular and race-detector suites against PostgreSQL and MinIO, lexicon regeneration, Docker builds, migration apply, rollback and reapply, and startup with the pinned Tap image. Focused runs also passed across indexing, API, post utilities, route policies, schedules, application wiring, and the executable. A separate fixture passed grouped chronological, popular, relevance, and guest pagination over 12 makes.
- A project edit fixture preserved both relationships and the original publication date and rejected a relationship replacement. A verified video fixture retained two exact project link facets in the same published record.

- The full `just web-client-check` gate passed. It includes Svelte check, lint, production build, 722 Vitest tests, and both Vite and Wrangler browser passes. Each browser pass included 12 public, 658 authenticated, 160 guest, and one beta smoke test, with three authenticated configuration skips. The feature journeys covered typed and toolbar suggestions, exact links, UTF-8 offsets, update composition, stale draft refresh, and member and guest history.
- Flutter host tests cover the chooser, project-name field, suggestion triggers, named facet editing, and optimistic distinct-make counts. Flutter static analysis passed. The full `just app-test` run passed 4,541 tests with 12 configured skips. The loopback AppView integration passed both named-link and update publication on the Pixel 10 Android emulator and iPhone 18 Pro simulator.
- Both clients use the existing exact post route for linked names and publish project updates as new posts. Updates keep their own content and social interactions. Project grids and counts use the current representative.

### Focused code review

- AppView review identified four cases that now have regression tests. Profile counts respect image safety on the current representative, exact history follows profile language visibility, a missing authoritative update returns 404, and an encoded path separator fails canonical URL recognition.
- Web coverage now checks both ordinary link preview after declining conversion and duplicate detection when a restored draft links to an older update of the same make.

### Accessibility coverage

- Flutter widget tests passed for picker semantics, Tab navigation, and Enter selection of the exact project target. The native publishing tests exercised both supported platforms. MAN-001 remains open for VoiceOver and TalkBack spoken output and traversal.
- Browser keyboard and axe coverage passed for the project picker. MAN-002 remains open for browser screen-reader announcements and the full assistive-technology journey.

### Regressions from implementation review

- IR-001 reproduced on PostgreSQL for member and guest history with one result per page. History now includes linked regular posts and supported top-level quotes, with reply sources excluded before pagination. The regression keeps an eligible standalone source and its authored URL visible.
- IR-002 reproduced warning-bearing target metadata in exact lookup, a warning-bearing picker row consuming page capacity, a linked post entering history through that target, and a false cap rejection. The exact resolver, picker, history associations, and limit now apply the same existing warning classification. Authors keep their ordinary URLs. Member project updates keep standard warning metadata.
- IR-003 and IR-005 reproduced lost or misplaced links in both editors. Range tracking uses the native edit selection when available. Facet serialization uses the saved caption's exact bytes and gives an explicit project link precedence on its span. Regressions check adjacent repeated characters, the unchanged visible caption, and preservation of unrelated facet features.
- IR-004 reproduced the disabled Save changes action after loading newer details. Flutter now observes changes to the predecessor independently of the refreshed form baseline. The widget regression saves the refreshed snapshot and reopens it with the draft caption.
- IR-006 reproduced a false cap caused by an unavailable saved target and checks the true eleventh make through both clients. Preflight resolves currently eligible exact targets from the submitted facets. An additional AppView test confirms that reply facets stay in the ordinary reply flow while regular posts use the cap.
- IR-007, IR-008, IR-010, and IR-011 have focused regressions for conversion past an ordinary URL, keyboard access beyond a full first suggestions page, a rejected continuation followed by a cursorless Flutter history reload, and consistent canonical URL validation.
- IR-009 failed at the API, Flutter card, and web pin-store boundaries when the current representative was displayed. The profile response now carries the original saved pin address on the representative for its owner. Both clients compare that address with the confirmed pin state and use the existing exact-address unpin. The PostgreSQL test also confirms omission for another viewer and that a stale exact unpin leaves a replacement pin intact.
- PostgreSQL 16 `EXPLAIN ANALYZE` used a disposable fixture with 20,000 posts, 6,000 project updates across 2,000 makes, and 14,000 link edges. History took 1.29 ms, profile counts 1.11 ms, and chronological project search 99.39 ms in that run. A deliberately broad relevance search took 3.73 s with grouping and 4.48 s using the pre-grouping candidate query on the same data. The relevance workload remains a performance limitation. These are synthetic local timings.
- Correction verification covered the AppView race suite for post utilities, API, indexing, routes, and schedules with local PostgreSQL and MinIO. Go vet passed. Flutter analysis and 4,552 host tests passed with 12 configured skips. Web passed 726 unit tests, 19 authenticated browser cases, and four guest history browser configurations on local Vite fixtures. The correction pass used the earlier native simulator and Wrangler results as implementation evidence.

### Project pins during client rollout

The owner sees the exact pinned post unless the client sends `projectPin=latest`.
Flutter and web send it on every project-profile page so the owner can unpin
from the latest update. Visitors see the latest update. AppView promotes one card
per pinned make and skips its chronological entry on subsequent pages.

The PostgreSQL regression covers legacy owners, opted-in owners and visitors.
It checks pin metadata, pagination when the latest update falls on or after the
first page, cursor rejection when switching pin views, and exact unpin with
stale-replacement protection. Flutter checks the opt-in on initial and subsequent
requests. The web pin journey checks the opt-in and the exact unpin request.

## Completion checklist

- [x] Read the workflow documents and bound the first integration test.
- [x] Record the executed baseline failures and focused passing evidence.
- [x] Map Must requirements to passing evidence or documented gaps.
- [x] Run AppView, Flutter and web regression checks for the completed scope.
- [x] Record native and browser accessibility verification separately.
- [x] Update the change catalogue and check documentation for this checkpoint.
- [x] Record the focused code review and its regression tests.
