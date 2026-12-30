# TDD implementation plan for official CraftSky challenges

## Inputs

[Requirements](01-requirements.md) · [Acceptance tests](02-acceptance-tests.md) · [Review](03-document-review.md) · [Coding plan](04-coding-plan.md)

## Implementation rules

Link each change to a requirement, run a failing focused test first, then implement and refactor after green. Keep manual evidence separate.

## Test order

| Step | Test | Requirements | Criteria | Status |
|---|---|---|---|---|
| 1 | IT-002 | FR-002, RULE-001 | AC-003 | recorded |
| 2 | UT-001 | RULE-001 | AC-003 | recorded |
| 3 | IT-001 | BR-002, FR-001, FR-008 | AC-002, AC-010 | recorded |
| 4 | AT-002 | BR-002, FR-001 | AC-002 | recorded |
| 5 | UT-004 | NFR-001 | AC-012 | recorded |
| 6 | UT-005 | FR-009, NFR-001 | AC-011, AC-012 | recorded |
| 7 | IT-007 | NFR-001, FR-006, FR-009 | AC-012, AC-007, AC-011 | recorded |
| 8 | IT-008 | NFR-003, NFR-002 | AC-014, AC-013 | recorded |
| 9 | IT-003 | FR-002, RULE-002, FR-008 | AC-004, AC-010 | recorded |
| 10 | IT-004 | FR-004 | AC-005 | recorded |
| 11 | UT-002 | RULE-002, FR-003 | AC-004 | recorded |
| 12 | AT-003 | FR-002, RULE-002, FR-003 | AC-004 | recorded |
| 13 | AT-004 | FR-004, NFR-003 | AC-005, AC-014 | recorded |
| 14 | AT-010 | NFR-003, FR-002, RULE-001 | AC-014, AC-003 | recorded |
| 15 | AT-001 | BR-001, RULE-003 | AC-001 | recorded |
| 16 | AT-005 | FR-005, RULE-003, FR-006 | AC-006, AC-007 | recorded |
| 17 | UT-003 | FR-005 | AC-006 | recorded |
| 18 | IT-005 | FR-005, FR-007, RULE-003, NFR-002 | AC-006, AC-008, AC-013 | recorded |
| 19 | REG-002 | FR-005 | AC-006 | recorded |
| 20 | REG-005 | NFR-002 | AC-013 | recorded |
| 21 | AT-006 | FR-002, RULE-001, FR-006, FR-008 | AC-003, AC-007, AC-010 | recorded |
| 22 | AT-009 | FR-008, FR-002, NFR-003 | AC-010, AC-003, AC-014 | recorded |
| 23 | IT-006 | FR-009, FR-002, RULE-001 | AC-011, AC-003 | recorded |
| 24 | REG-001 | FR-008 | AC-010 | recorded |
| 25 | AT-007 | FR-007, NFR-002 | AC-008, AC-009 | recorded |
| 26 | AT-008 | FR-007, FR-008, NFR-002, RULE-001 | AC-003, AC-009, AC-010 | recorded |
| 27 | REG-003 | FR-007 | AC-008, AC-009 | recorded |
| 28 | REG-004 | NFR-003 | AC-014 | recorded |
| 29 | MAN-001 | FR-008, FR-007 | AC-010, AC-009 | manual verification outstanding |
| 30 | MAN-002 | NFR-003 | AC-014 | manual verification outstanding |
| 31 | MAN-003 | FR-009 | AC-011 | manual verification outstanding |

## Implementation steps

- **IT-002** Focused route test failed with 404 at start. Added migration, sqlc reads, policies and public admission. Focused routes and inventory passed. Member cases follow in IT-003.
- **UT-001** Existing route passed all six instants with UTC and Los Angeles clocks. Client display remains separate.
- **IT-001** TestChallengePermanentIdentity first allowed a public slug change. Checks, unique index and database-clock trigger now reject the tested changes. Focused routes passed. Concurrency still needs a separate run.
- **AT-002** Missing operator guide failed TestChallengeOperatorExample. Documented insert now passes against isolated PostgreSQL. Shared client refresh pending.
- **UT-004** Null fallback failed safe fixtures. go test ./internal/challengecontent passes inclusive limits, supported shapes and unsafe cases.
- **UT-005** Empty output failed the Markdown test. Safe styled runs and plain text now pass in Go. Client rendering and SSR follow.
- **IT-007** Route failed on absent styled output. TestChallengeContent now passes with unsafe cover, link and icon omitted.
- **IT-008** Failure envelope and diagnostic inventory passed with canaries. Full serialized sink coverage outstanding.
- **IT-003** Missing member route returned 404. Alternating member, empty-profile and public requests now pass. Existing current-member policy requires a profile row.
- **IT-004** Preference PUT rejected challenges with 400. Added stable group ID, authenticated save, hidden layout and account tests pass.
- **UT-002** Both clients failed existing custom order, then passed after insertion at the saved Extended network anchor. Server covers sorting and targeting.
- **AT-003** Both public maps initially denied discovery. Flutter and Vitest now pass permitted read cases. Home UI work follows.
- **AT-004** Both tests failed on the empty placeholder. Fallback and hidden-group cases pass. Shared-device verification outstanding.
- **AT-010** Partial discovery initially returned empty success. Vitest confirms page failure, clean retry and server-time expiry. Added resume and retry paths.
- **AT-001** Existing AppView Advanced and Hashtag tests pass without official definitions.
- **AT-005** New TestAdvancedChallengeCurrentProject passed existing store. Exact URIs verified through edit, supersession, retagging and removal, excluding regular and partial tags.
- **UT-003** Both clients failed version-only criteria. Exact single-tag project and chronological defaults pass.
- **IT-005** Missing search call failed Vitest. Cursor, signal and tag criteria now pass. Existing search suite passed. Live write/index and mixed-viewer full fixture remain.
- **REG-002** Vitest mock observed no recent writes on browse, pagination or refresh.
- **REG-005** Delayed result resolved despite cancellation. Post-await abort check now passes. Flutter uses viewer-scoped widget keys.
- **AT-006** Entry timing initially returned Infinity, now passes server end test. Added details and prefilled Search on both clients. Composer follows.
- **AT-009** Web slug test plus Android and Apple association expectations failed before route changes. All six Flutter configuration tests and web slug tests pass. OS delivery remains manual.
- **IT-006** Playwright initial HTML lacked og:title. Anonymous SSR metadata now passes active, ended, missing and duplicate slug checks against the fixture.
- **REG-001** Ordinary Following, Extended network and craft parsing pass. Full Back navigation remains to verify.
- **AT-007** Flutter composer test showed empty body, web rejected in-budget hashtag. Both now pass including preselection, removal and tag budget. Added optional private draft slug and revalidation.
- **AT-008** Web no-op failed matching intent. Web and Flutter tests now cover one-time consumption, plain visits and interrupted intent. Real sign-in and indexing pending.
- **REG-003** 98 Flutter tests passed including project sheet, restored draft slug, existing editing, typed routes and search. Web hashtag tests pass.
- **REG-004** Chromium keyboard, dialog focus return, sign-in, editable Search and decoded SVG checks pass. Flutter failed on raw craft labels and mismatched SVG colour. Readable craft, tab foreground, ended actions and Home refresh now pass.
- **MAN-001** Blocked pending associated iOS and Android builds with an accessible test event and sign-in. Configuration tests alone do not establish OS delivery.
- **MAN-002** Manual VoiceOver, TalkBack and web screen-reader checks remain open. Keyboard and widget checks cover part of this journey.
- **MAN-003** Blocked pending a public test URL. No production changes made. Initial HTML was checked locally.

## Follow-up regression evidence

The table records execution order. A recorded step can have outstanding end-to-end checks. The following reruns supersede the earlier notes for their scopes.

- **IT-001, IT-002, IT-003** The scheduled-start test begins an editing transaction before launch, waits on database time and verifies a rename fails without any public read. A malformed cursor missing priority originally returned a page. Canonical cursor validation now rejects it. Page-size-one requests cover priority and slug ties. A member with a full sewing craft token originally received only universal events. Catalogue normalisation now matches that profile to sewing too.
- **IT-005, REG-005** The migrated PostgreSQL fixture checks exact ordered URIs at page size two for member A, member B, guest and A again. It includes an old project, a guest-restricted creator blocked by A and a moderated project. The separate project chain test covers current edits and supersession. This is store-level evidence. A real publish through the PDS and subsequent index update still needs verification.
- **IT-007, IT-008** Added the cover URL matrix. Port zero and out-of-range ports initially passed and now fail. The structured local sink originally had no indication of rejected art. A warning now survives serialization without the fixture URL or markup canaries. Production telemetry was not exercised.
- **AT-004, AT-006, REG-001, REG-004** Browser artwork failed to decode when a valid SVG omitted the namespace. The image mask now adds the standalone namespace. The browser decodes the sample, opens its tab and returns Home on hiding the group. Flutter uses the tab's inherited icon colour. An empty guest result still has Info and Search, and a withdrawn definition clears both.
- **AT-008** Local OAuth fixture tests cover ordinary sign-in returning to browse, explicit entry returning to the tagged project and Back plus reload without replay. An ended return originally showed only a heading. It now opens ended details without Enter. No external identity provider was contacted.
- **AT-010** Flutter Home reselection initially left the discovery read count at one. Reselection and pull to refresh now invalidate discovery. The guest browser test recovers from a 503 with Retry, then gets a 404 after visibility restoration and removes the event actions.

## Implementation choices

Use migration 000163, the SQL-only [operator workflow](../../operations/official-challenges.md) and the three read endpoints described there. The official tag alphabet and text limits are documented in the guide. Goldmark v1.7.16 (MIT) produces a bounded set of text runs. Only validated SVG strings reach client image renderers. The change introduces no Lexicon, participation register, PDS write path or admin UI.

Flutter uses auto-disposed Riverpod definition providers and a result widget keyed by browsing context, slug and tag. Web uses the existing social feature directory and per-component request state. Both reuse the existing advanced search repository or API. These choices avoid a separate challenge search service. Client tests use fakes or local HTTP fixtures. They do not establish SQL refresh and preference persistence between two installed clients sharing one backend.

## Reproduction

Run from the repository root with isolated development PostgreSQL and MinIO for Go. Run web commands from web-client. Run browser suites sequentially after building the client.

~~~sh
./scripts/compose-dev up -d postgres minio
./scripts/compose-dev run --rm minio-bootstrap
./scripts/appview-test focused ./internal/routes ./internal/challengecontent ./internal/api -run 'Challenge|HomeFeedPreference|Markdown|Icon|PublicURL|RoutePolicies|Inventory|DiagnosticManifest'
just test
fvm exec just app-analyze
fvm exec just app-test test/challenges test/projects/pages/projects_page_test.dart test/router/top_level_drawer_button_test.dart test/projects/widgets/project_composer_sheet_test.dart
fvm exec just app-test --concurrency=8
just docs-index
just docs-check
git diff --check
cd web-client
npm run format:check
npm run lint
npm run check
npm test
npm run build
npm run test:e2e:guest
npm run test:e2e:app -- authenticated-tab-state authenticated-session authenticated-publishing authenticated-search authenticated-composer-detail-parity
~~~

## Local results and remaining checks

- **AppView** Focused PostgreSQL tests and Go vet passed for challenge content, API and routes. Repeated the focused tests with the race detector on the final Go changes. The scheduled identity case uses independent connections. The mixed viewer case verifies both pages against a predetermined list of permitted URIs.
- **Backend regression run** The full race run completed 69 of 71 packages without failure. Routes compiled against an earlier handler signature during edits. Scheduled posts lacked the local MinIO bucket. After running the repository bootstrap, the full scheduled posts package passed. A routes rerun caught direct handler registration in AddRoutes. Moved member discovery to its own registrar and reran the entire routes package with the race detector and Go vet successfully. Both failed packages passed on rerun. No single clean full run is claimed.
- **Flutter** The first broad run included the failing reselect regression and a shell drawer fixture with a pending Dio timer. Added the missing discovery fake to the drawer fixture and reran both files successfully. The full rerun passed 4,731 tests with 12 skipped. All eight focused challenge tests passed separately, including the additional direct-link widget test. Fatal-info analysis passed, with the final challenge test directory also checked separately. No running debug process was available for a hot reload.
- **Web** Type checks, lint, Prettier, build and 817 unit tests passed. The full guest suite passed 244 tests across Chromium desktop, mobile, tablet and WebKit mobile. The selected authenticated suites passed 137 tests with two diagnostic-only skips. A later regression reproduced an unselected replacement when Challenges was the only enabled group. Reconcile every implicit selection against the expanded list and retain explicit deep links. Also aligned the web Search link with Flutter's `challenge-tag` query parameter. The final reruns passed 50 authenticated session and navigation tests and all 12 guest challenge cases. Rerun counts overlap.
- **Outstanding** MAN-001 through MAN-003, live publishing and reindexing, and the same-account two-client SQL and preference smoke test need a suitable connected test environment. The isolated tests do not establish device delivery, visual contrast in every theme or third-party preview caching. The complete release gates including the Worker browser matrix were outside the local runs. No deployment, link-association publication or production database writes were performed.

## Completion checklist

- [x] Link each Must requirement to evidence or a documented verification gap.
- [ ] Verify every planned Must scenario on the intended clients and services. See outstanding checks above.
- [x] Resolve failures in the local regression suites and record reruns separately.
- [x] Preserve the ordinary hashtag, project editing and feed preference paths.
- [x] Document configuration, release ordering, verification and rollback.
- [x] Complete the subsequent [implementation review and corrections](06-implementation-review.md).

## Review corrections

- IR-001 and IR-002 reproduced excessive link expansion and an out-of-range date. Bound the encoded link budget, collapse fragmented labels and enforce representable timestamps.
- IR-003 and IR-004 reproduced extended entry time and consumption of a confirmed entry during account loading. Corrected both clients' timing, cancelled stale web reads and scoped Flutter continuation to the active member and slug.
- IR-005 and IR-006 reproduced a committed rename across launch and acceptance of duplicate crafts. Added a deferred identity check and rejected repeated or nested craft lists. Updated the operator instructions.
- See the [repeat review](06-implementation-review.md) for the final checks and release limitations.
