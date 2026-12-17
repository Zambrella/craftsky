# TDD implementation plan — Advanced Search

## Inputs

[Requirements](01-requirements.md), [acceptance tests](02-acceptance-tests.md), [review](03-document-review.md), [coding plan](04-coding-plan.md). User approved local implementation. No release or commit.

## Progress

A check records local evidence for the named behaviour. An open box means part or all of that exact scenario remains unverified. The evidence table below describes the tested subset. The list follows the coding plan. Some integration and browser checks were added after implementation as regression tests.


- [x] Read approved inputs, inspect fixtures and prepare local services.
- [x] Create implementation checklist.
- [x] IT-001 / BR-001, FR-002, RULE-001, FR-004, FR-006, RULE-004, AC-002, AC-004, AC-007
- [x] REG-002 / BR-001, FR-002, RULE-001, FR-004, AC-002, AC-004
- [ ] IT-002 / FR-003, RULE-001, AC-003
- [ ] AT-003 / FR-003, RULE-001, AC-003
- [x] UT-005 / BR-002, FR-011, NFR-001, FR-012, AC-015, AC-016
- [x] UT-006 / NFR-003, AC-020
- [ ] IT-010 / NFR-003, AC-020
- [ ] AT-020 / NFR-003, AC-020
- [ ] UT-001 / FR-005, RULE-002, RULE-003, AC-005, AC-006
- [x] IT-003 / FR-005, RULE-002, RULE-003, AC-005, AC-006
- [ ] IT-004 / FR-006, RULE-004, AC-007, AC-008
- [ ] AT-004 / FR-004, RULE-001, AC-004
- [ ] AT-005 / FR-005, RULE-002, AC-005
- [x] AT-006 / FR-005, RULE-003, AC-006
- [ ] REG-003 / FR-005, RULE-002, NFR-002, AC-005, AC-019
- [x] UT-003 / FR-007, AC-009
- [x] IT-005 / FR-007, RULE-005, AC-009, AC-010, AC-011
- [ ] AT-009 / FR-007, AC-009
- [x] AT-010 / FR-007, AC-010
- [x] AT-011 / FR-007, RULE-005, AC-011
- [x] IT-008 / NFR-001, NFR-002, FR-008, AC-018, AC-012
- [ ] IT-009 / NFR-002, NFR-001, AC-019, AC-018
- [ ] IT-013 / FR-007, BR-002, FR-011, NFR-001, FR-012, NFR-002, AC-009, AC-015, AC-016, AC-018
- [ ] AT-012 / FR-008, AC-012
- [ ] IT-006 / BR-002, FR-011, NFR-001, FR-012, RULE-005, AC-015, AC-017
- [ ] AT-015 / BR-002, FR-011, NFR-001, AC-015
- [ ] REG-004 / FR-010, BR-002, FR-011, NFR-001, AC-014, AC-015
- [ ] UT-002 / FR-006, RULE-004, AC-007, AC-008
- [ ] UT-004 / FR-008, FR-009, AC-012, AC-013
- [ ] IT-011 / FR-009, AC-013
- [x] AT-001 / BR-001, FR-001, AC-001
- [ ] AT-002 / BR-001, FR-002, RULE-001, AC-002
- [ ] AT-007 / FR-006, RULE-004, AC-007
- [ ] AT-008 / FR-006, RULE-004, AC-008
- [x] AT-013 / FR-009, AC-013
- [ ] AT-014 / FR-010, AC-014
- [x] REG-001 / BR-001, FR-001, FR-012, RULE-005, AC-001, AC-017
- [ ] IT-007 / BR-002, FR-012, NFR-001, RULE-005, AC-016, AC-017
- [ ] AT-016 / BR-002, FR-012, NFR-001, FR-009, FR-011, AC-016, AC-013, AC-015
- [ ] AT-017 / FR-012, RULE-005, FR-007, AC-017, AC-011
- [ ] AT-018 / FR-012, RULE-005, FR-009, AC-017, AC-013
- [ ] AT-019 / FR-012, RULE-005, NFR-002, AC-017, AC-019
- [ ] IT-012 / FR-004, RULE-001, FR-005, RULE-002, RULE-003, FR-006, RULE-004, FR-007, RULE-005, BR-002, FR-011, NFR-001, FR-012, NFR-002, AC-004, AC-005, AC-006, AC-007, AC-009, AC-010, AC-011, AC-015, AC-016, AC-017, AC-018, AC-019
- [ ] MAN-001 / BR-002, FR-012, NFR-001, RULE-005, AC-016, AC-017
- [x] Run broader verification and inspect diff.
- [x] Finalize implementation notes and review handoff.

## Implementation decisions

- [ADR 032](../../adr/032-regular-post-craft-discovery.md) permits use of the existing public craft objects. No Lexicon changes, backfill or PDS rewrites. Keep Home primary-only. Additional crafts qualify for the craft filter, but only the primary craft owns an item's details.
- Use one versioned definition for requests, private history and links. AppView resolves the current viewer and binds each cursor to that viewer, the language policy, search version, definition and run anchor. The browser return path accepts 2,048 characters. The agreed plan allowed reducing the proposed 4,096-byte budget to fit transport limits. The implementation caps JSON at 1,500 bytes, leaving room for the path and 2,000 encoded characters. Oversize searches fail without truncation.
- Migration 000152 extends the private recent-search type constraint. Downgrade fails if advanced rows exist, protecting history. No saved custom feeds or grid layout in this release. New builder and craft picker strings are English.
- Preserve submitted results across edits. Use the existing mobile route stack and account-scoped in-memory web page history. Web navigation back to Search can resume an advanced draft. New links start at page one.

## Test evidence and gaps

| Scenarios | Local evidence and remaining work |
|---|---|
| AT-001, AT-002, REG-001, REG-002, IT-001 | Flutter guest router and Home widget tests, web search and tab navigation, and Go primary/additional membership. A project first failed secondary-craft discovery. A later negative test exposed a knitting item qualifying as embroidery. Both are fixed. Installed mobile shortcut navigation is unverified. |
| AT-003, IT-002 | Flutter draft and web publication tests initially lost crafts. Both preserve them after the changes. Existing AppView create/validation and read tests passed. No end-to-end immediate or scheduled write through an external PDS and Tap. |
| AT-004 to AT-006, UT-001, IT-003, REG-003 | Mixed regular and project results, exact exclusions, quoted phrases, any words with all tags and bounded typo correction. The store initially returned excluded posts and missed a one-edit match. Shared correction logic now passes the existing search suite. The complete two-client corpus and all historical catalogue variants remain unverified. |
| AT-007, AT-008, UT-002, IT-004 | Browser tests cover Knitting, Embroidery, Sewing, Spinning, project auto-selection and clearing. Go rejects methods for the wrong craft. Existing project predicates retain same-pattern behaviour. Verify all other craft controls and all transitions on both clients. |
| AT-009 to AT-012, UT-003, IT-005, IT-008, IT-013 | Go covers personal scopes, separate networks, rolling anchors, mismatched cursors and pagination with both post types on all four sorts. The combined fixture distinguishes a viewer's own post, a follow and an unrelated account. TD-007 tied ranking is covered in the correction pass below. Device-time-zone and history-reopen matrices remain open. |
| AT-013, AT-014, UT-004, IT-011 | Flutter initially had no submit affordance. Flutter and web now verify manual submission and full reset without another search request. Clearing removes the applied summary, cards, pagination and URL parameters. Individual edits retain applied results until resubmission. Web navigation initially lost the pending edit on tab return. The regression test now retains both versions and performs one read. Full multi-page scroll restoration and all reset permutations remain unverified. |
| AT-015, AT-016, UT-005, IT-006, REG-004 | Advanced history initially failed type validation. AppView tests verify private owner isolation. Browser tests capture the save request and rerun a shared definition. Test the full reopen, removal, cross-client clipboard and fresh insertion sequence on connected clients. |
| AT-017 to AT-019, IT-007, IT-009, IT-012 | Guest Playwright tests exposed a lost sign-in prompt and return query. Both now survive the handoff request. The signed-in proxy originally rejected the endpoint. Its allowlist test and an unintercepted browser request now pass. Anonymous public submission does not write history. Go checks recipient-relative filtering. Real OAuth completion, switching accounts mid-request and the full visibility matrix remain open. |
| AT-020, UT-006, IT-010 | Go rejects malformed definitions, repeated criteria, incompatible methods, invalid sorts and oversize input. Web tests exercise Unicode and the signed-in return path. Route diagnostic tests passed. A complete serialized diagnostics canary audit, malformed link recovery on each client and worst-case proxy cursor requests remain open. |
| MAN-001 | No installed app, associated-domain deployment or external link launch was performed. Verify iOS and Android cold and warm opens, cancellation, browser fallback and authentication on the release builds. |

## Verification

- AppView PostgreSQL and route tests via `./scripts/appview-test focused ./internal/api ./internal/routes -run 'Test(Advanced|.*Search|.*Inventory|.*Diagnostic|.*Policy|.*PublicRead|PostCrafts)'` passed. Small fixtures do not establish production query cost. Inspect broad, typo and exclusion-only query plans before rollout.
- Flutter analysis passed. 284 tests passed across Search, browsing, feed data, post composer, draft composer and models, project pages, and verified-link configuration. Rive setup used the repository app-test recipe. No CraftSky Dart Tooling Daemon was available for an application reload.
- Web unit tests passed (762), as did Svelte checking and the production build. Playwright runs overlap. The signed-in search, filter, regression and tab suites had 54 passes and two skipped autocomplete diagnostic cases. The accessibility, polish and filter run passed 25. The final eight filter tests include the real web proxy with a fixture upstream. Guest search, shortcut and navigation tests passed 44 across desktop, tablet and mobile browser projects.
- Local work only. No commit, push, release, change to production data or published association files. Keep the catalogue marked partial until the remaining acceptance evidence is available.

## Review corrections

Follow 06-implementation-review.md in contract order. Start with UT-006 and AT-020 (NFR-003), then IT-008, IT-013 and AT-012 (FR-007–008), then IT-011, AT-001 and AT-014 (FR-009, FR-001, FR-010). Keep viewer policy unchanged.

- UT-006 / IR-001. The request parser accepted an empty author override. Exact root key validation now passes the focused Go codec and bounds tests.
- AT-020 / IR-001. Flutter made one unwanted request and Vitest accepted ambiguous author keys. With exact shape and duplicate checks the focused widget and Vitest suites pass.
- IT-008 / IR-002. PostgreSQL returned the newer correction first. Using the tiered relevance cursor and ordering by reliable match first passes the one-row page test.
- IT-013 / IR-003. All four sorts placed the imported post incorrectly. Advanced publication ordering, seek and cursor timestamps now agree. The focused four-sort test passes.
- AT-012 / IR-007. Added the missing TD-007 exact sequence assertions. The eight-record two-row page test passed on the corrected store without further production changes. The earlier two ordering regressions failed on the original implementation.
- IT-011 / IR-006. Both clients lacked removal controls. Flutter and Playwright now pass draft-only removal, retained submitted summary and request-count checks. Web also verifies the final word resets relevance.
- AT-001 / IR-005. Playwright received an empty field instead of linen. Restoring the original draft through navigation state now passes the member round trip and all four tabs.
- AT-014 / IR-004. Muting closed the editor. The first fix still blocked typing during refresh. Separating request modes and renewing the history revision now retains edits before, during and after a delayed refresh and a Home visit.

### Correction verification

- AppView passed the same focused PostgreSQL API and route command recorded above. TD-007 asserts every URI and terminal cursor. The rolling window test covers changed criteria rejection. The browser test confirms that a sort change discards the prior cursor.
- Flutter analysis passed. The first broader run exposed a stale guest test matching both the field and chip. After asserting each separately, 279 tests passed across search, guest browsing, feed data, post composers, draft composer and models, and project pages. No running CraftSky Dart Tooling Daemon was available for hot reload.
- Web build, lint, formatting, Svelte checks and 763 unit tests passed. The signed-in Playwright run passed 76 tests. Both skipped autocomplete tests passed separately with the loopback diagnostic build, followed by restoration of the ordinary build. A final overlapping ten-test run included the new cursor reset case. Guest Playwright passed 48 tests plus four malformed-link recovery cases across Chromium and WebKit.
- Documentation catalogue and whitespace checks passed. The seven findings have local corrections ready for re-review. No device launches, external association tests, live OAuth, representative query plans or production operations were performed. The earlier outstanding acceptance evidence remains open except where superseded above.

## Second review corrections

Follow IR-008 through IR-010. Start with AT-020 / AC-020 (invalid personal links), then AT-016 / AC-016 (empty match modes) and AT-014 / AC-014 (offscreen and interrupted refresh). Keep sign-in and account ownership policy unchanged.

- IR-008 / AT-020. AppView rejected all six invalid personal definitions. The web decoder accepted all six and Flutter omitted recovery. Added cross-field, catalogue, term and date checks before sign-in. Focused Go, Vitest, Flutter and 32 guest browser checks passed, including a valid sign-in handoff.
- IR-009 / AT-016. The Flutter test reproduced the dropdown assertion. Treating empty match modes as omitted restored All keywords and Any hashtags. The editor test now passes.
- IR-010 / AT-014 offscreen. Playwright got an empty field after a Home mute. Separate account-scoped editor and result snapshots now preserve wool, rerun linen and discard the old card and cursor. Both mounted and offscreen checks pass.
- IR-010 / AT-014 interrupted. Leaving mid-refresh cached an empty result set and the fresh card never appeared. Only completed pages are reusable now. The mounted, interrupted and Home mute tests all passed.

### Second correction verification

- AppView passed `./scripts/appview-test focused ./internal/api -run TestAdvanced`, including the earlier ranking, publication, cursor and malformed-author cases. The new six-case request test passed again after formatting. AppView production behavior was unchanged.
- Flutter passed 286 tests covering search, browsing, feed data, post and draft composers, draft models and project pages. Analysis and formatting passed. The focused editor test also passed with a knitting method in the shared definition. No CraftSky Dart Tooling Daemon was available for hot reload.
- Web passed 769 unit tests, Svelte checks, lint and formatting. The focused decoder suite also passed with a valid personal knitting search including a leap-day range. Playwright passed 32 guest search cases across four browser profiles and 79 signed-in cases. Two diagnostic cases skipped in the standard run passed separately with the local diagnostic build. The ordinary production build was restored.
- Catalogue and whitespace checks passed. IR-008 to IR-010 are ready for re-review. Earlier external verification gaps remain open, including installed-device links, live OAuth, full publication paths and representative PostgreSQL performance. No commit, push or deployment.

## 16 December — Review corrections

Run PostgreSQL red/green cases for UT-001 (RULE-003, displayed labels), IT-003 (RULE-002, material boundaries), AT-005 (RULE-002, All terms and aliases) and IT-008 (FR-008, explicit synonym scoring). Verify the broader search and migration suites afterwards.

- UT-001 reproduced the status exclusion failure. Matching the canonical English label now vetoes the project and leaves alias-only exclusions inactive.
- IT-003 reproduced a false stockinette hit across two material entries. Migration 149 distinguishes list values for multiword equivalents.
- AT-005 reproduced a missing separated match and an incorrect “work on progress” hit. Advanced All accepts independent words at 80% of average credit. Multiword aliases retain short words. Quoted, Any and one-row page cases passed.
- IT-008 reproduced order-dependent ranking and history identity. Explicit synonyms now receive full credit once in submitted and advanced searches. Relevance cursors use revision 7.
- Local AppView was rebuilt and migrated. Health and all four public search smoke requests returned HTTP 200. The contradictory phrase check returned zero projects. Both sampled regular matches contained the phrase only in alt text, which RULE-003 ignores for exclusions. No production changes.
- 133 top-level search, advanced and recent tests passed, including both up/down/up migration tests. Go vet and documentation checks passed. No browser or installed-client runs for this server-only change.

## 16 December — Follow-up matching corrections

Run UT-001 / ASM-004 for IR-015 with English, non-English, quoted and excluded controls. Then run IT-003 / RULE-002 for IR-016 with both word orders, one-row pages and a two-error control. Verify the migration and broader search tests.

- IR-015 failed for “works in progress” and “stocking stitches”. Migration 150 keeps short words in English phrase positions while allowing inflection. The English, non-English, wrong-preposition, quoted and exclusion controls passed, including rollback and reapplication.
- IR-016 missed “stocking and stich” in one order. Candidate validation and ranking now carry a single corrected independent word through the All fallback. Both orders passed on one-row pages. Two errors, inferred synonyms and strict quotes did not trigger that fallback.
- Local migration and AppView restart succeeded. Five public searches returned HTTP 200 across nine pages with no overlap. The named expression “stocking stitch” also matches stockinette, so reversing the words can still change the overall result set. No client changes, installed-client checks or production operations.
- 136 top-level tests passed for Search, Advanced and Recent across AppView API and DB packages. Go vet, formatting, diff checks and all 19 docs tests passed.

## 16 December — Option A supersedes automatic matching

UT-001 and IT-003 (RULE-002, ASM-004) cover independent words without spelling correction or inferred synonyms. IT-008 (FR-008) covers ranking and pagination. UT-005 covers equivalent recent searches. Keep stemming, explicit quotes, exclusions, tags and structured catalogue labels and aliases.

The regression tests initially returned crochet for crochett and expanded WIP in both directions. After removing the candidate queries and equivalence groups, the matching cases pass. Relevance uses weighted scores and stable time/URI ties with revision 9 cursors. The new scorer in migration 151 leaves the previous SQL helpers available to the old binary during rollout. Recent entries preserve the original input order and deduplicate reordered words.

137 top-level search, advanced, recent and catalogue tests passed, including migration rollback and reapplication. The final score reuse change also passed 32 targeted cases and a temporary local store benchmark. Five local API searches returned HTTP 200 across nine pages with no overlap. Go vet, formatting, catalogue generation checks and documentation checks passed. The two client edits only update comments. No production operations.
