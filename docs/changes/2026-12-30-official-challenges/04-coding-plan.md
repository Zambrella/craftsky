# Coding plan for official CraftSky challenges

30 December 2026 · Proposed implementation design · AppView, Flutter and web

## 1. Inputs

- [Requirements](01-requirements.md), including the approved defaults and revised §§15–17.
- [Acceptance specification](02-acceptance-tests.md), including the current-post and tag-budget fixtures.
- [Repeat review](03-document-review.md), approved for planning. DR-001 through DR-007 remain regression obligations.
- [Architecture](../../architecture.md), [public web ADR](../../adr/024-public-server-rendered-web-client.md), [project identity ADR](../../adr/030-project-update-identity-and-post-links.md), [v1 API contract](../../superpowers/specs/2026-04-21-appview-api-architecture-design.md) and [diagnostics guide](../../development/logging-error-reporting.md).

This is a design for implementation. Paths marked new and interface names below are proposed. The test IDs describe planned evidence.

## 2. Implementation strategy

Keep three identities separate. The saved feed group is always `challenges`. A tab and shared link identify an event by its permanent slug. The live result set is the existing project search for one hashtag. This lets events rotate without rewriting preferences or changing how people publish projects.

AppView owns definitions, time checks and discovery targeting. Both clients resolve a link independently of discovery, then query Advanced Search under the actual viewer. Public preview HTML uses only the anonymous definition. Participation produces no extra write.

## 3. Affected areas

| Area | Existing behaviour and change | Requirements | Criteria | Tests |
|---|---|---|---|---|
| Programme | Add operator SQL configuration and time-gated reads beside existing v1 routes | BR-002, FR-001, FR-002, RULE-001 | AC-002, AC-003 | AT-002, IT-001, IT-002, UT-001 |
| Home | Expand one preference into ordered tabs from profile-targeted discovery | RULE-002, FR-003, FR-004 | AC-004, AC-005 | AT-003, AT-004, UT-002, IT-003, IT-004 |
| Projects | Reuse live search, normal post editing and moderation | BR-001, FR-005, RULE-003, NFR-002 | AC-001, AC-006, AC-013 | AT-001, AT-005, IT-005, UT-003, REG-002, REG-005 |
| Details and entry | Add safe event content, context-aware project defaults and sign-in continuation | FR-006, FR-007, NFR-001, NFR-002 | AC-007, AC-008, AC-009, AC-012 | AT-006, AT-007, AT-008, UT-004, IT-007, REG-003 |
| Links | Extend feed routing and initial HTML metadata | FR-008, FR-009 | AC-010, AC-011 | AT-009, IT-006, UT-005, REG-001, MAN-001, MAN-003 |
| Resilience | Isolate errors, retain focus and account boundaries | NFR-002, NFR-003 | AC-013, AC-014 | AT-010, IT-008, REG-004, MAN-002 |

## 4. Files and modules

Paths are relative to the component named in each row. Each test target in §9 exercises the corresponding modules here. Keep generated outputs with their source changes.

| Component and paths | Work | Requirements | Tests |
|---|---|---|---|
| AppView · migrations, queries/challenges.sql, sqlc.challenges.yaml, internal/challengedb | New migration pair, sqlc queries and generated pgx package using the collections pattern. Add generation recipe to root justfile. | BR-002, FR-001, FR-008 | IT-001, AT-002 |
| Repository · docs/operations/official-challenges.md, docs/architecture.md | New field guide and tested SQL example. Document data ownership, public identity and live results. | FR-001, RULE-003 | AT-002, IT-001 |
| AppView · internal/api/challenges.go, challenge_store.go, internal/routes/routes_challenges.go | New read handlers and store. Wire through routes.go, policy.go, public admission, route inventory and diagnostic manifest. | FR-002, RULE-001, RULE-002 | IT-002, IT-003, IT-008 |
| AppView · internal/challengecontent, internal/api/home_feed_preferences.go | New restricted content parser and separate extension to recognised preference IDs. | FR-004, FR-009, NFR-001 | UT-004, UT-005, IT-004, IT-007 |
| Flutter · lib/challenges/, lib/shared/browsing/public_read_transport.dart | New models, repository, providers, feed, details and artwork widgets. Extend closed public read mapping. | FR-002, FR-003, FR-006, NFR-001 | AT-003, AT-006, IT-007 |
| Flutter · lib/home/models/, providers/home_feed_preferences_provider.dart and pages under lib/home/ | Separate saved groups from visible tabs. Adapt Home and Manage Feeds. | FR-003, FR-004, NFR-003 | AT-004, AT-010, UT-002 |
| Flutter · lib/search/pages/advanced_search_page.dart, lib/search/data/search_api_client.dart | Extract criteria and results logic for shared use, retain search history in explicit submit only. | FR-005, BR-001, RULE-003 | AT-001, AT-005, UT-003, REG-002 |
| Flutter · lib/router/router.dart, lib/shared/link/external_link.dart, lib/shared/browsing/guest_session.dart, AndroidManifest.xml, root verified-links/.well-known/apple-app-site-association | Add typed challenge selection, entry continuation and verified links. Regenerate router.g.dart. | FR-007, FR-008 | AT-008, AT-009, MAN-001, REG-001 |
| Flutter · lib/projects/widgets/project_composer_sheet.dart, lib/projects/composer/project_draft_snapshot_adapter.dart, lib/drafts/models/ | Seed new projects, restore local context, derive banner from accepted tags. | FR-007 | AT-007, REG-003 |
| Web · src/lib/api/, src/lib/server/auth/routes.ts, src/lib/api/public-path.ts | Typed reads through existing member and public proxy allowlists. | FR-002, NFR-002 | IT-002, IT-003, REG-005 |
| Web · src/lib/features/social/{HomeFeed,Feed,ManageFeedsPage,AdvancedSearch}.svelte, home-feeds.ts, home-feed-settings.svelte.ts, advanced-search.ts, features/browsing/GuestPage.svelte | Share group expansion, link selection and criteria between guest and signed-in shells. | FR-003, FR-004, FR-005, RULE-002 | AT-003, AT-004, AT-005, IT-005 |
| Web · src/lib/features/challenges/, features/browsing/guest-session.svelte.ts, features/composer/ComposerWorkspace.svelte, features/drafts/store.ts | New scoped state, details, safe icon renderer, guest handoff and composer context. | FR-006, FR-007, NFR-001, NFR-003 | AT-006, AT-007, AT-008, IT-007, REG-004 |
| Web · src/routes/[...path=authenticated]/+page.server.ts and +page.svelte, src/lib/Metadata.svelte | Extend existing feed load and reuse metadata output. Keep current hooks.server.ts association delivery and no-store policy. | FR-008, FR-009 | AT-009, IT-006, MAN-003 |

## 5. Services, interfaces and data flow

### Storage and operator workflow

Choose the next free migration number at implementation time. Create `craftsky_challenges` with a unique canonical lowercase hyphenated slug, display hashtag without its leading hash, a unique normalised key, full and short names, description/rules/prizes/terms Markdown, optional icon SVG and HTTPS cover, start/end timestamptz, published flag default false, craft ID array default empty, integer priority and nullable positive entry limit. Use nonblank checks, valid single-tag syntax, end after start and supported profile craft IDs. Test normalisation against search and composer fixtures before settling SQL constraints. Do not silently broaden targeting on invalid input.

Use a persistent identity-lock flag and a database trigger on insert, update and delete. A scheduled event can start with no read or write, so the flag alone is insufficient. Evaluate both old and new state at the database write boundary.

~~~text
protectedBefore = OLD.locked or (OLD.published and OLD.startsAt <= databaseNow)
if protectedBefore: reject DELETE or a changed slug or normalised hashtag
NEW.locked = protectedBefore or (NEW.published and NEW.startsAt <= databaseNow)
~~~

Handle insertion without OLD and deletion without NEW. Ignore operator attempts to clear the lock. Never test end time when determining past public availability. Unique keys span all rows. Protect against concurrent edits with row-level write semantics and exercise a transaction spanning start. Use restricted operator permissions without truncate or trigger-management rights. No background job. Test the down migration only on disposable empty data. For deployed rollback retain records and disable publication or revert application code.

Document a complete parameterised example with valid icon, Markdown, UTC schedule and target IDs, a preview SELECT, edits, withdrawal and replacement. Explain manual judging, continuing changes to ended feeds, ten accepted tags and latest updates. Run the example against the test schema.

### Read contract

| Proposed GET | Access and result |
|---|---|
| `/v1/challenges` | Current member only. Resolve viewer DID from middleware and read craftsky_profiles.crafts. Return matching active summaries. |
| `/v1/public/challenges` | Anonymous, unpersonalised active summaries. Ignore credentials. |
| `/v1/public/challenges/{slug}` | Same anonymous detail for all callers, including members, hidden groups and SSR. Return published, started events including ended ones. |

Keep the public and member discovery paths distinct as required by the route access model. For IT-003 alternate sessions against each relevant path and prove that member credentials never personalise the public one. Mount public routes with the existing public admission limiter and slot budget. Use the member policy, current account and device checks for personalised reads. Update policy/inventory/access-class tests and diagnostic classifications together. No management methods.

- Store operations are ListActive(viewer or guest, cursor, limit) and GetStarted(slug). Use one authoritative UTC instant per read for predicates, status and response serverTime. For deterministic tests inject a clock at the store boundary and pass the instant to queries. Use relative fixtures against actual database time for trigger tests. Avoid a production clock override in HTTP.
- Filter before pagination. Published and start ≤ now < end, then empty target, guest, empty selections or intersection with actual selected profile IDs. No profile row means no selections. A failed profile query is an error. Sort by displayPriority ascending then slug in byte order. Follow v1 limit and opaque cursor conventions on that pair. Restart discovery on profile change. Consume pages before replacing the group, deduplicate by slug and check payload limits against proxy caps.
- Lists carry serverTime, items and optional cursor. Summary fields are slug, shortName, validated iconSvg or null, displayPriority and endsAt. Detail adds name, hashtag, startsAt, status, crafts, maxEntriesPerPerson, coverImageUrl, structured content sections and a plain preview summary. Derive status and summary on read. Keep SQL-only flags and private profile data out of the wire format.
- Use camelCase JSON, UTC RFC 3339 timestamps, no-store and normal error envelopes. Unknown, future and unpublished events produce the same 404 and generic client message. Reject ambiguous or malformed parameters at the boundary. Never map transport failure to empty success.

### Content boundary

Implement the exact requirements §17 allowlist before serialisation. Bound bytes before XML parsing, stream tokens without external resolution, validate namespaces, geometry and every numeric/path operand, count implicit operations and enforce depth and element bounds. Reconstruct only validated shapes with monochrome paint. Return null on failure. Use Flutter SVG rendering with foreground tint and a web image mask from the validated data or explicit SVG nodes under existing CSP. Prefer explicit nodes if masks require policy changes. Never insert raw markup.

Parse Markdown once in Go using a maintained parser and project only headings, text, paragraphs, emphasis, lists and safe links into typed JSON nodes. Reject raw HTML and active content. Derive preview text from the same safe representation. Use native widgets and Svelte text nodes, existing external-link rules and a generic fallback. Apply the cover rules in §17 without server fetches. Strip rejected values before SSR and hydration. Bound response sizes and verify representative full-size definitions through both proxies.

## 6. State, providers, controllers and dependency injection

### Flutter

~~~text
browsingContextProvider + scoped Dio / public read transport
  → challengeRepositoryProvider (Provider)
  → activeChallengesProvider (autoDispose AsyncNotifier family by browsing context)
  → challengeDetailProvider (autoDispose FutureProvider family by slug and context)
homeFeedCatalogProvider + activeHomeFeedPreferencesProvider
  → visibleHomeTabsProvider (Provider, also watches active challenges)
challenge criteria + browsing context → challengeResultsProvider (paged AsyncNotifier family)
~~~

The two definition readers are independent children of the repository. Use profileCraftsProvider changes to invalidate member discovery, including after profile saves. Do not filter using preferredProjectCraftsProvider, which appends unselected crafts. Use existing member lease cancellation, invalidate on sign-out and discard responses from older request generations. Keep the preference controller responsible for saved groups only. Cancel timers and requests on disposal.

### Web

Create a per-shell challenge store beside HomeFeedSettings. Inject the existing CraftskyAPI instance and guest/member context. Use reactive URL selection on same-page navigation, browser history and reload. Derive displayed tabs from saved groups and active summaries. Scope requests and abort signals to the active session and slug. Do not store viewer data in server module globals. Reuse the existing anonymous proxy for direct reads even within a member shell.

### Refresh and result ownership

Refresh on Home load, explicit refresh, resume or visibility restoration and profile changes. Derive the next known expiry from serverTime and endsAt using elapsed time. At expiry invalidate the list and affected detail, remove Enter and revalidate. Schedule the next timer after each successful read. Recheck on return from background. Do not rely on local wall time for eligibility. New starts appear at the next agreed revalidation.

Extract one criteria builder per client from existing Advanced Search code. Projects, one normalised hashtag, chronological sort, no dates, crafts or previous filters. Use searchAdvanced / api.search.advanced and their guest equivalents. Preserve opaque cursors and existing post interactions. Key results by viewer, slug and criteria. Reject stale page completions. Explicit Search opens an editable copy. Only explicit submission saves history. Preserve the existing current-project predicate in advanced_search_store.go and ordinary visibility checks.

## 7. UI, widgets, routes and user-facing surfaces

### Home and Manage Feeds

1. Insert a group placeholder after Extended network for members and All crafts for guests. For existing custom layouts without the key, insert beside the anchor in saved order while preserving every other relative order. A saved group position or hidden flag wins. Keep exactly one manageable row even during loading or zero matches.
2. Apply preference order and visibility before expansion. Expand only the visible placeholder into active tabs keyed by slug. Never save expanded IDs. Reuse the preference revision and conflict path. If expansion leaves no visible tab, temporarily show a standard feed without persisting the fallback.
3. Flutter HomePage builds its tab bar and TabBarView from the same immutable list. Reconcile by ID when replacing the controller and retain unaffected page state. Web HomeFeed and guest Feed share the same expansion function. Restore selected ID if present, otherwise select the first available normal destination. Preserve an explicit direct visit independently.
4. Each challenge tab shows shortName and themed icon. Give it a readable selection label. The selected feed supplies labelled Info and Search actions, existing post cards, pagination and refresh. An explicit link to an absent tab presents a temporary feed in the same shell. Leaving it restores normal Home without changing saved order, profile or remembered default.

### Links, details and social previews

- Share only `https://app.craftsky.social/feed?challenge=<slug>`. Accept a single validated slug. Handle invalid or duplicate values as unavailable, without falling through to an unrelated feed. Keep existing craft/source and encoded search links working.
- Add challenge to FeedRoute, its Home arguments and internal shell link rebuilding. Extend the guest return allowlist narrowly for this path. Register exact /feed on Android and in the existing Apple association file. Check platform tests, SvelteKit's served files and deployment validators. Avoid broader origin capture. Exercise both OS startup and resume separately from in-app taps.
- Extend the SvelteKit feed server load before the guest/member split. Fetch only the validated public slug via publicAPI with no incoming credentials. Return safe preview fields and availability alongside existing page data. Use Metadata.svelte with a canonical path built from the slug, plain summary and approved cover or /social-share.png. Coordinate AppShell.svelte title ownership so there is one title, and clear old metadata on navigation. Preserve no-store, noindex and existing session behaviour. Do not redirect a challenge crawler to login.
- Open ChallengeDetails from Info using the existing screen/dialog conventions. Include the official designation, title, safe optional artwork, tag, local times, target crafts, optional limit, participation instructions, Markdown sections and collapsible terms. Explain existing edits and subsequent updates. Provide Share, active-only Enter challenge and ended status. Keep focus inside the surface and restore it on close. Localise Flutter UI strings and follow existing web copy conventions.

### Entry and drafts

Use an account-scoped event context with slug, display name and tag. Enter on an active definition opens a fresh project compose session directly. Seed the caption once, preselect a sole target using profile-to-composer craft mapping and otherwise preserve existing defaults. Do not reuse another unsaved session. Never seed ordinary edits, project updates or restored drafts.

The guest flow records the validated feed destination separately from explicit entry intent. On Flutter bind the pending intent to the current sign-in attempt. On web extend the existing auth handoff alongside its validated returnTo, consume on the matching successful return and clear it before presenting the composer. Do not infer intent from a shared query parameter. Clear on cancellation, replacement or failure. Resolve detail again before opening. Guest browsing must be possible without signing in or taking Enter. Test interruption, browser reload and repeated auth callbacks.

Persist only optional challenge context needed for restoring the banner inside the existing private draft representation. Extend Flutter ProjectDraftContent and manifest round-trip plus the web draft type, clone and recovery paths. Old drafts lack this context. Exclude it from post payloads, scheduled record fields, analytics and logs. Revalidate on restore without modifying edited fields. Derive participation messaging from the publication pipeline's ordered, normalised acceptedHashtags set across caption and other eligible fields. Recompute after every edit and restoration. Suppress the active message if the tag falls outside ten distinct tags, detail is unavailable or the event has closed. Allow normal publication throughout.

## 8. Error, loading, empty and edge states

| State | Handling | Requirements | Tests |
|---|---|---|---|
| Slow or failed discovery | Keep standard Home functional. Offer inline retry, avoid writes and retain saved group. Ignore late responses after viewer changes. | FR-004, NFR-003 | AT-004, AT-010 |
| No results or no tabs | Keep Info and Search on empty results. Zero events produce no tab. Manage Feeds retains the group. | FR-005, FR-006 | AT-004, AT-005 |
| Missing, upcoming or withdrawn | Same generic unavailable surface and Home action. Remove previous detail, preview and pending entry. Distinguish retryable failures. | FR-002, FR-009 | AT-009, IT-006 |
| Closure while selected or signing in | Reconcile tabs at end. Detail remains shareable by link. Remove entry affordance and preserve drafts and ordinary writes. | RULE-001, FR-007 | AT-006, AT-008 |
| Unsafe content or image failure | Use trophy or omit artwork. Retain safe content and preview fallback. Never log markup or private inputs. | NFR-001, FR-009 | IT-006, IT-007, IT-008 |
| Account changes during pagination | Cancel and clear old items, cursor and intents before issuing reads for the new viewer. | NFR-002 | IT-005, REG-005 |

Classify new requests through each component's existing diagnostic owner. Preserve typed causes, stacks and permitted request references. Use route templates and bounded failure categories. Verify serialised sinks with positive fields and canaries for credentials, raw content, draft text and profile selections. Never couple recovery to reporting success.

## 9. Test implementation plan

Use isolated TD-001 through TD-008 from the acceptance specification, including scenario overrides. Start with the smallest failing assertion. Add each fixture as needed, prove the behaviour, then refactor with the focused suite green. Existing regression controls may already pass.

| Order | Tests | Proposed target and fixture | First observation to establish |
|---|---|---|---|
| 1 | IT-002, UT-001 | appview/internal/routes/challenges_test.go, internal/api/challenges_test.go. Use httptest, real policy and testdb.WithSchema as in home_feed_preferences_test.go. Freeze TD-002. | The same public slug must be unavailable immediately before start and return its identity at start. The absent route fails the positive assertion. Add end, unpublished, methods and time zones. |
| 2 | IT-001, AT-002 | Go migration and documented SQL tests followed by shared-backend client refresh. TD-001 starts with Yarn unpublished. | Verify constraints, no-read identity lock, concurrent edits, withdrawal, reuse and allowed changes. Refresh unchanged clients. |
| 3 | UT-004, UT-005, IT-007, IT-008 | Go content tests, Flutter renderer widgets, Vitest and Playwright with TD-004 and TD-008. Capture diagnostic sinks. | Prove boundary values, theme tint, invalid markup rejection, safe Markdown, cover fallbacks and protected-value exclusion. |
| 4 | IT-003, IT-004, UT-002, AT-003, AT-004, AT-010 | Go preference and discovery routes, Flutter ProviderContainer overrides and Home widgets, web home-feeds tests and authenticated-tab-state.spec.ts. TD-001, TD-005. | Group ID initially rejected. Verify saved cross-client order, target changes, no-match fallback, tie order, expiry, refresh and retry. |
| 5 | AT-001, AT-005, UT-003, IT-005, REG-002, REG-005 | Extend advanced_search_store_test.go, Flutter search and challenge providers, authenticated-search and guest-search Playwright suites. TD-003, TD-005–007. | Preserve ordinary community tags. Assert exact project URIs after indexing, tag removal, supersession, blocked/guest exclusions, stale page rejection and unchanged recent searches. |
| 6 | AT-006, AT-009, IT-006, REG-001 | Flutter router and verified_link_configuration_test.dart, web server-load tests, public-pages and guest navigation suites. Fetch raw HTML without JS using TD-002 and TD-008. | Guest links currently lose selection. Verify temporary selection, canonical tags, ended access, no private hydration data and legacy routes. |
| 7 | AT-007, AT-008, REG-003 | Extend app/test/projects/widgets/project_composer_sheet_test.dart, draft codec tests, web guest-auth and authenticated-publishing specs. Use B's untagged older project and TD-007. | Assert one composer after explicit intent, no replay, no implicit writes, unchanged draft fields and tenth/eleventh tag behaviour. Repeat IT-005 against real indexing. |
| 8 | REG-004, MAN-001, MAN-002, MAN-003 | Flutter semantics, authenticated-accessibility.spec.ts, installed builds, screen readers and a public test URL when available. | Record keyboard/focus results, iOS and Android cold/warm delivery, assistive output and third-party preview evidence separately. |

Use the existing web guest and authenticated mock AppViews for deterministic transitions. Keep a distinct run against the same isolated AppView and same test account on both clients for AT-002 and AT-004. Never substitute a mocked preference round-trip for this evidence. Wait for projection state and actual HTTP responses, avoiding fixed delays.

## 10. Sequencing and guardrails

1. Begin with the public lookup boundary. Add the minimum schema and read path needed to turn the positive assertion green. Complete database protection and route policy before exposing client data. Do not return unvalidated content while building out the parser.
2. Complete discovery, preferences and content contracts, then connect both clients in parallel feature slices. Test member and anonymous reads independently. Include generated sqlc, typed route and localisation changes with their inputs.
3. Deliver live results and Info before entry. Finish links, anonymous previews and authentication continuation before end-to-end checks. Re-run ordinary feed, guest, account switching and composer controls after each integration.
4. Before release, verify the service understands the group ID before either client writes it. Smoke-test with no definitions. Keep the association file coordinated with the mobile release. Do not seed production, deploy or publish an event as part of implementation.

No Lexicon changes, direct PDS access, entry register, eligibility enforcement, management endpoint, new admin UI, archive, upcoming preview or separate campaign site. Preserve pre-existing edits and keep migrations additive.

## 11. Risks and open questions

| ID | Type | Risk and resolution |
|---|---|---|
| CPQ-001 | Non-blocking | Pin the migration number against the implementation checkout. Check trigger behaviour across scheduled starts and transaction boundaries using database time. |
| CPQ-002 | Non-blocking | Confirm parser dependencies and licences before adding them. Prefer existing maintained parsers with typed output. Prove limits on actual SVG exports and payload sizes through both public transports. |
| CPQ-003 | Non-blocking | Validate response-derived expiry under device clock skew and suspended clients. A failed refresh must never reactivate a known ended event. |
| CPQ-004 | External verification | OS association caches, real provider previews and shared-backend verification depend on the test environment. Record any unverified platform explicitly. |

No unresolved product decision blocks the first test. Route names, group ID and server-side structured Markdown are proposed implementation choices. Explicit approval is still required before implementation.

## 12. Handoff to TDD builder

After approval, create `05-implementation-plan.md` alongside this plan to track red, green and regression evidence. Begin with IT-002 in `TestChallengePublicStartBoundary`. Use a minimal isolated fixture and the production router. Establish an assertion failure on the missing success response before adding implementation. A missing service, failed compile or skipped test is not behavioural evidence.

From the repository root with development PostgreSQL and MinIO running, use the existing focused runner. Start the local stack with `just dev-d` if needed during implementation.

~~~sh
./scripts/appview-test focused ./internal/routes -run '^TestChallengePublicStartBoundary$'
./scripts/appview-test focused ./internal/api ./internal/routes -run 'Challenge|HomeFeedPreference|AdvancedSearch'
~~~

Expand to `just test` and `just appview-check`. Use root `fvm exec just app-test test/projects/widgets/project_composer_sheet_test.dart`, then `fvm exec just app-test` and `fvm exec just app-analyze`. In web-client run `npm run check`, `npm test`, `npm run test:e2e:guest` and `npm run test:e2e:app`, then root `just web-client-check` and documentation checks. Record failures and outstanding manual evidence by test ID.
