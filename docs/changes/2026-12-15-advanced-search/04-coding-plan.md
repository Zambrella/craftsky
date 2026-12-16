# Coding plan: CraftSky Advanced Search

## 1. Inputs

[Requirements](01-requirements.md) · [Acceptance tests](02-acceptance-tests.md) · [Approved document review](03-document-review.md)

Scope is one advanced post search for Flutter, SvelteKit and AppView. The review cleared planning. Implementation requires separate approval. New names, numeric limits and wire choices below are design proposals.

## 2. Implementation strategy

Build a separate advanced query on the existing SearchStore. Start with IT-001. The same project must be discoverable under an additional craft without changing Home membership. Reuse catalogue, eligibility, scoring and hydration functions. Keep the existing simple search and feed entry points independent. In particular, nonempty simple post queries currently enter the regular-only relevance branch in search_matching_store.go. Calling that branch for All would lose projects and ignore the requested ordering.

Use one versioned criteria object for clients, links and private history. Keep pagination, resolved dates, viewer and UI state outside it. A future named feed can reference that object. No saved-feed infrastructure in this change.

Follow [architecture](../../architecture.md), the [API contract](../../superpowers/specs/2026-04-21-appview-api-architecture-design.md), [searchable fields](../../development/search-fields.md), [Home](../../development/home-feeds.md) and [diagnostic rules](../../development/logging-error-reporting.md).

## 3. Affected areas

| Area | Existing pattern | Planned change | Requirements | Tests |
|---|---|---|---|---|
| Discovery | Separate keyword and project browse queries | Advanced eligibility and matching before one ordered page | BR-001, FR-004, RULE-001 | IT-001, IT-012 |
| Publication | Optional public post crafts already supported | Add composer and draft support | FR-003 | AT-003, IT-002 |
| Search UI | Simple tabs and feed-local controls | Shared builder, separate draft and applied state | FR-001, FR-002, FR-009 | AT-001, AT-002, AT-013 |
| Reuse | Typed private history and verified links | Canonical criteria and recipient-scoped replay | BR-002, RULE-005 | IT-006, IT-007, MAN-001 |

## 4. Files and modules

Paths are relative to the repository. Names marked new are proposed. Section 9 maps each work item to its full test set.

| Path or module | Change | Responsibility | Requirements | Tests |
|---|---|---|---|---|
| docs/adr/ (new decision), docs/development/search-fields.md and home-feeds.md | Add and amend | Record the new product use of ADR 021 metadata and preserve ADR 020, 030 and 031 project semantics | FR-003, RULE-001 | IT-001, IT-002 |
| appview/internal/api/advanced_search_request.go and advanced_search.go (new) | Add | Strict criteria codec, validation and handler | FR-005, NFR-003 | UT-005, UT-006, IT-010 |
| appview/internal/api/advanced_search_store.go (new), search_matching_store.go, search_fields.go, search_project_detail_filters.go, search_cursor.go | Add and extract helpers | Unified matching, order and cursor | FR-004–008, RULE-001–003, NFR-002 | IT-001, IT-003–005, IT-008–009, IT-012–013 |
| appview/internal/routes/{routes_search_migration.go,routes_public_pages.go,policy.go,diagnostic_manifest.json} and appview/internal/api/public_reads.go | Extend | Authenticated and guest routes, policies, inventory and classified diagnostics | FR-012, RULE-005, NFR-003 | IT-005, IT-010, AT-018 |
| appview/migrations/ (new pair), appview/internal/api/{search_request.go,search_recent_store.go,search_response.go} | Extend | Advanced recent type, canonical hash, safe summary, owner scope | FR-011, NFR-001 | IT-006, REG-004 |
| app/lib/feed/widgets/post_composer_sheet.dart, app/lib/feed/providers/create_post_provider.dart, app/lib/drafts/models/{local_post_draft.dart,draft_manifest_codec.dart}, web-client/src/lib/features/composer/ComposerWorkspace.svelte and its draft and submit adapters | Extend | Public optional selections from draft to immediate and scheduled payloads | FR-003 | AT-003, IT-002 |
| app/lib/search/{models,data,providers,pages}, app/lib/home/pages/{home_page.dart,project_filter_sheet.dart} | Add advanced models, notifier and widgets, move reusable controls | Builder, feed shortcut, recent entries and paged cards | FR-001–002, FR-006–011, RULE-004 | AT-001–002, AT-007–015 |
| web-client/src/lib/features/social/{Search.svelte,Feed.svelte,search-model.ts,filter-model.ts,craft-detail-filters.ts}, web-client/src/lib/features/browsing/GuestPage.svelte | Add AdvancedSearch.svelte and advanced-search.ts, change callers | Common guest/member builder, URL restore, list state and feed cleanup | BR-001, FR-009–012 | AT-013–019, REG-001–004 |
| web-client/src/lib/api/{client.ts,types.ts,public-client.ts,public-path.ts} and web-client/src/lib/server/public-proxy.ts, app/lib/shared/browsing/{browsing_context.dart,guest_session.dart,public_read_transport.dart} | Extend | Typed request, exact public allowlist and audience gating | RULE-005, NFR-001–003 | AT-017–020, IT-007, IT-010 |
| app/lib/router/router.dart, app/lib/shared/sharing/record_links.dart, app/android/app/src/main/AndroidManifest.xml, verified-links/.well-known/apple-app-site-association, web-client/src/hooks.server.ts and route registry | Extend | Verified search path, fallback and safe restoration | FR-012, NFR-001 | AT-016, MAN-001 |

## 5. Services, interfaces and data flow

### Publication and storage

[ADR 021](../../adr/021-reserved-post-craft-metadata.md) requires a separate decision before product use. Record that decision before enabling authoring or discovery. The existing lexicon/social/craftsky/feed/post.json already allows zero to three unordered craft objects. Keep its open values and preserve unfamiliar fields. No Lexicon edit, regeneration, publishing, PDS rewrite, new collection or permission is planned.

Offer enabled catalogue choices on regular posts only, with a public visibility hint, duplicate prevention and clear feedback at three. The search picker is independently multi-select across all enabled crafts. Never use profile crafts or infer from tags. Carry selections through dirty checks, local drafts, restoration, submission snapshots, retry and scheduled payloads. Missing legacy selections mean none. Keep project craft fields independent. Preserve unrelated extension values on read/edit paths.

Send crafts as objects with craftType tokens on the existing immediate request or inside scheduled payload. Reuse post_create.go, scheduled validation and the existing Tap projection into craftsky_posts.record. Verify the stored record and hydration through post_crafts_test.go and scheduled_post_crafts_test.go. No new post column or ingestion job. Keep existing simple-discovery exclusion assertions.

### Request and link contract

Propose GET /v1/search/advanced and GET /v1/public/search/advanced with a single criteria parameter, optional limit and opaque cursor. Use existing search post page and error envelopes, session middleware for members and the public post response sanitizer for guests. Register both routes in policy, inventory, client transports and diagnostic classifications. Apply existing public throttling and context deadlines. Do not relax the existing q requirement for simple search.

Illustrative value before URL encoding, with defaults omitted:

```json
{"v":1,"postType":"projects","crafts":["social.craftsky.feed.defs#knitting"],"keywords":["cardigan","jumper"],"keywordMode":"any","excludedKeywords":["baby"],"date":"last7Days","author":"following"}
```

- Define typed fields for postType (all, regular, projects), crafts, keywords, keywordMode, hashtags, hashtagMode, excludedKeywords, excludedHashtags, projectFilters (existing catalogue field keys), date, from, to, media, author and sort. Use the section 12 filter reference for choices. Encode phrases with literal enclosing quotes in one keyword entry. Preserve phrase boundaries. Reject unmatched quotes. Tags use canonical identities without leading #.
- Pin the same versioned fixture set in Go, Dart and TypeScript. Trim, normalize tag identities, deduplicate and sort unordered lists deterministically, omit default values, use stable key order and compact UTF-8 JSON. Preserve display text and normalize matching separately. Decode once. Reject duplicate keys, unknown versions, malformed types, contradictory structural combinations and invalid catalogue choices. A term present in both include and exclude lists is valid and exclusion wins.
- Proposed limits for GAP-001: 256 Unicode code points total across positive and negative words, 128 per tag, ten terms per list, existing project caps of ten per family and fifty total, one of each enabled craft. Enforce a combined 4,096-byte canonical JSON ceiling matching recent payload storage. Use unpadded base64url for the JSON in criteria and cap the full shared URL at 6,144 bytes. Validate raw size before decoding, decoded size and canonical size before use. Apply the same budget before submission, history and sharing. Test maximum encoded request with cursor through both proxies. Keep the public limit at 20 and cursor at most 2,048 characters. Reduce the common budget if the narrowest transport requires it. Never truncate.
- URL encoding provides no secrecy. Use only the submitted definition for https://app.craftsky.social/search/advanced?criteria=… . No viewer, current offset, resolved network, tokens, draft or history identifier. Keep local editing and feed presets off the shared-link execution path. Avoid query capture in access logs, analytics, breadcrumbs, redirects and third-party referrers. Use no-referrer and private no-store responses for this flow. Check serialized sinks and deployed proxy logging configuration before release.
- Custom dates are calendar strings. Resolve local start and next-day exclusive end for the executing viewer, including DST. Pass those instants as validated execution parameters named fromInstant and untilInstant on both advanced API allowlists outside the saved definition. For relative periods use AppView time on first page, rolling calendar subtraction for months and year with month-end clamping. Freeze resolved bounds in the cursor. Reject unrelated execution parameters.

### Query plan

1. Resolve viewer from middleware only. Reject personal scopes for guests before querying. Use existing language, lifecycle, moderation, guest opt-out and relationship predicates before typo candidates and ranking. Everyone includes self. Following uses self or a current follow edge. My posts uses self. Avoid join multiplicity.
2. Use disjoint eligible regular top-level rows and the current project projection via craftsky_current_projects and craftsky_project_posts. Restrict branches by postType. Regular craft membership reads record.crafts objects safely with a bound JSONB predicate. Projects use effective primary plus additional craft tokens, preserving historical Cross-stitch mapping. Match any selected craft. Only the owning craft can satisfy a method or item filter. Keep Home primary-only. Preserve same-pattern and existing legacy detail rules.
3. Apply publication bounds, direct attachment predicates and project filters before pagination. Ignore preview and quote media. Apply one All/Any mode across words, phrases and tags. Other categories remain conjunctive. Use existing tag discovery identities and keyword field allowlist. Match phrases contiguously inside a single field. Reuse bounded positive fallback and ranking without relaxing exact phrases or tag requirements. Evaluate negative terms against original eligible field text excluding alt text, with case-insensitive whole-token comparison and no aliases, stemming or typo expansion. Use bound parameters and fixed sort expressions.
4. Order the combined eligible set once. Latest and Oldest use created_at and URI in matching directions. Popular uses existing score at fixed ranking time, relevance uses established match tiers and score for positive keywords only. Finish ranked ties with descending publication time and URI. Apply keyset comparison over the entire order tuple and fetch limit plus one. Hydrate existing post cards without a second client-side merge.
5. Extend the cursor codec with version, search kind, hash of canonical criteria, audience and language binding, search/catalogue revision, date bounds, ranking instant and final sort tuple. Validate cursor shape and binding before querying. Recheck current permissions each page. Fresh submissions, links and history start without a cursor. Never reuse the advanced cursor for a feed.
6. Measure broad, exclusion-only, craft-only and relevance cases with representative PostgreSQL data and EXPLAIN ANALYZE including buffers. Inspect existing indexes first. Add a targeted index only if observed plans justify its write cost. Never limit the unfiltered candidates to one page.

### Recent history

Add advanced to craftsky_recent_searches_search_type_check in the next free migration pair (verify sequence at implementation). Preserve the five existing types from migrations 19 and 20. Store the normalized object in normalized_payload and reuse owner/type/hash upserts, retention and deletion. Extend request validation, response decoding and both client unions. Generate a readable summary within 120 runes independently of the full definition. Save once per successful explicit member submission including empty result sets. No save on editing, page fetch or guest browsing. A history failure must leave results usable. For rollback disable new writes first, keep the additive constraint while advanced entries exist and guard downgrade against data loss.

## 6. State, providers, controllers and dependency injection

Flutter follows the existing generated Riverpod pattern. New names below are proposed.

```text
searchApiClientProvider → searchRepositoryProvider → AdvancedSearchResults
BrowsingContext + language preferences → AdvancedSearchSession → applied run
draft → validate → Show results → new run → first page → next cursor
```

- Add immutable AdvancedSearchCriteria and AdvancedSearchRun (criteria plus local run identity). Extend SearchRepository, ApiSearchRepository, SearchApiClient and FakeSearchRepository with an advanced page method returning SearchPostPage. Select the transport through existing browsing context. Reuse search_pagination.dart and post edit overlays.
- A branch-scoped Notifier named AdvancedSearchSession holds draft, submitted run and scroll anchor. An AsyncNotifier family named AdvancedSearchResults watches only submitted run and audience, keyed by run identity so identical criteria can refresh. Keep the current run alive across tab navigation. Use ContentReadGuard before and after awaits, suppress concurrent load-more calls and discard late responses. Reuse SaveRecentSearch and DeleteRecentSearch with explicit failure states. Regenerate providers and typed routes with the existing build runner workflow.
- Web uses the same transitions in a pure TypeScript reducer plus Svelte state in the search branch. Extend client.search and the public transport. Keep an in-memory snapshot per active browsing session with draft, applied run, pages and scroll anchor. Restore on Back without rerunning. Avoid module-global SSR state. Cancel obsolete fetches and guard completions with a generation and audience check.
- Both clients clear private state on logout or account switch, invalidate stale pages when language or visibility context changes and isolate guest navigation. Do not persist pending edits or loaded cards in history. Only a deliberate sign-in continuation may carry validated personal criteria across an identity transition.

## 7. UI, widgets, routes and user-facing surfaces

1. Keep simple SearchPage and Search.svelte tabs, safety notices and guest restrictions on private discovery. Add a labelled Advanced toggle carrying typed words. Compose an editor, applied summary and existing post list. Use the existing design system, localized controls, keyboard focus and accessible announcements for automatic changes. Do not initiate search from reactive draft changes.
2. Show combined terms, one Match terms selector, combined exclusions, post type, crafts, shared and single-craft details, date, attachment, author and sort controls. Default to All terms, All posts, Everyone, unrestricted dates/media and Latest. Reuse catalogue controls including item subtypes. Applying a detail selects Projects. Regular hides and clears details. All clears details on leaving Projects. Craft changes drop incompatible selections with an explanation. Removing the last positive word resets relevance to Latest.
3. Show results submits valid drafts only. Exclusions alone qualify. Defaults alone do not. Clear all resets the draft, applied search, cards, pagination, sharing and URL without a search request. Show editable chips plus per-filter removal. Restore editor focus and list position on return. Reuse regular and project cards with stable URI keys.
4. Replace the Home filter FAB and web Filters link with Search in the active craft header. Remove per-craft filter state, obsolete filter pages and guest branches after extracting controls. Preserve feed sort and pagination. Open a fresh unsubmitted preset for the craft and Projects, even when an older search exists. Keep Home eligibility unchanged.
5. Add a typed search child for /search/advanced in the existing search branch and corresponding member and guest web routes. Distinguish local editor navigation from an incoming link with criteria. Admit only that additional exact path in guest_session.dart, Android manifest and Apple association components. Extend verified_link_configuration_test.dart, web route tests and public-pages.spec.ts. Preserve callback exclusions, app identities and signing records. The web hooks already import the root verified-links files.
6. Split the current canUseAdvancedSearch capability from mutation permissions. Guests can enter the builder and use public scope. Keep private history and personal filters authenticated. Extend the exact public search allowlists for advanced requests without broadening simple routes. For a personal link retain only validated criteria through the existing sign-in continuation, resume once after session readiness and clear on cancellation. Prevent open redirects and avoid passing search contents into OAuth state or provider URLs. Public guest links never prompt. Reopening a valid link or recent entry executes once, independently of the manual editing rule.

## 8. Error, loading, empty and edge states

| Case | Behaviour | Requirements | Tests |
|---|---|---|---|
| Empty or conflicting criteria | Disable blank submit. Valid contradictions return editable empty state. No silent relaxation. | FR-009, RULE-003 | UT-001, UT-004, IT-011 |
| First page, next page or network failure | Show loading for the active run. Retry only that run. Retain earlier cards on page errors. Invalid cursor offers a fresh run. | FR-010, NFR-002 | AT-014, IT-008 |
| Bad links or unsupported choices | Explain and offer reset or safe editing. Never auto-run partial criteria. | NFR-003 | AT-020, UT-006 |
| Account change or cancelled login | Discard stale results and history. Do not fall back to Everyone. | RULE-005 | AT-017, AT-019, IT-007 |
| History unavailable | Preserve search results and report failed persistence or deletion separately. | FR-011 | AT-015, IT-006 |
| Missing project details or old posts | Require actual detail matches. Only explicit craft assignments satisfy regular craft filters. | RULE-001 | IT-001, IT-002 |

## 9. Test implementation plan

Each row is a red-green-refactor increment. Write the failing assertion before changing its target. Regression controls may already pass. Use the approved synthetic TD fixtures and frozen clocks. No scenarios have been run in this planning stage.

| Order | Tests | Criteria | Target and first assertion |
|---|---|---|---|
| 1 | IT-001, REG-002 | AC-002, AC-004, AC-007 | New appview/internal/api/advanced_search_store_test.go with TD-001. Verify existing primary-only Home first. Advanced Embroidery must add J alongside E, then remove J on method restriction. |
| 2 | IT-002, AT-003 | AC-003 | Extend immediate and scheduled craft tests, Flutter draft and composer suites, web composer tests. U, R, D survive publication and replay with J and E unchanged. Exercise zero, three and rejected fourth choices. |
| 3 | UT-005, UT-006, IT-010, AT-020 | AC-015, AC-016, AC-020 | Go request tests, Dart models, Vitest and public proxy tests. Reject malformed TD-010, verify diagnostic canaries and cross-client TD-008 round trips. |
| 4 | UT-001, IT-003, IT-004, AT-004, AT-005, AT-006, REG-003 | AC-004, AC-005, AC-006, AC-007, AC-008, AC-019 | Extend search_improvements_acceptance_test.go corpus and privacy suite. TD-001–003 catch lost branches, phrase leakage, incorrect vetoes and cross-pattern matches. Mirror exact sets in clients. |
| 5 | UT-003, IT-005, AT-009, AT-010, AT-011 | AC-009, AC-010, AC-011 | Handler/store tests and both builders with TD-004–006. Verify local endpoints, attachment ownership, self inclusion and anonymous denial. |
| 6 | IT-008, IT-009, IT-013, AT-012 | AC-009, AC-012, AC-015, AC-016, AC-018, AC-019 | Search cursor, route and pagination suites. TD-007–009 catch tied rows, wrong order, inaccessible candidates and moving windows. |
| 7 | IT-006, AT-015, REG-004 | AC-014, AC-015, AC-017 | Migration and search_recent_store_test.go, recent providers and web history. Test owner isolation, old history types, deduplication and N last. |
| 8 | UT-002, UT-004, IT-011, AT-001, AT-002, AT-007, AT-008, AT-013, AT-014, REG-001 | AC-001, AC-002, AC-007, AC-008, AC-012, AC-013, AC-014, AC-017 | app/test/search/search_page_test.dart, provider fakes and both web search specs. Assert header replacement, clearing, request counts and restoration. Add stale-response and page failure variants. |
| 9 | IT-007, AT-016, AT-017, AT-018, AT-019 | AC-011, AC-013, AC-015, AC-016, AC-017, AC-019 | Flutter router and guest transport, authenticated-search.spec.ts and guest-search.spec.ts. Replay both directions and cancel or switch accounts mid-request. |
| 10 | IT-012, MAN-001 | AC-004, AC-005, AC-006, AC-007, AC-009, AC-010, AC-011, AC-015, AC-016, AC-017, AC-018, AC-019 | Seed TD-008 in local AppView. Check exact Alex and Cam pages and all ten negative variants from both clients. Verify installed OS dispatch separately with cold, warm and web fallback evidence. |

## 10. Sequencing and guardrails

- Start with the store test. Land the ADR before activating reserved metadata. Validate server and client codecs against common examples before hooking up UI. Complete the history constraint before writing advanced entries. Ship working web fallback and backend compatibility before promoting verified links.
- Keep project catalogue generation, Home ordering, existing app links, ordinary search and guest boundaries under regression tests. Update route inventory, diagnostic manifest and API documentation with the handlers. Use existing structured errors and avoid logging raw queries, cursors or credentials.
- During implementation check migration up and guarded downgrade in isolated local PostgreSQL. Roll back clients and new writes before server support. Preserve user history and public records. No production mutation, infrastructure change or external publishing is authorized.
- Defer saved feeds, grid view, live counts, new detail categories and multi-craft detail intersections.

## 11. Risks and open questions

| ID | Status | Impact | Resolution |
|---|---|---|---|
| CPQ-001 / GAP-001 | Non-blocking for TDD | Transport or proxy rejection | Exercise proposed limits including Unicode and cursor before finalizing the common budget. |
| CPQ-002 / GAP-002 | Schema confirmed, decision required before activation | Public record use | Reuse at most three crafts. Record new use under ADR 021 and verify both publication paths. |
| CPQ-003 / GAP-003 | Release verification | Installed link handoff | Check actual hosted association files and both OS builds under MAN-001. A route test alone cannot establish this. |
| CPQ-004 / GAP-004 | Release verification | Broad searches may be costly | Capture representative query plans and compare against existing browse queries before adding indexes. |

## 12. Handoff to TDD builder

Next artifact is 05-implementation-plan.md alongside this 04-coding-plan.md. No unresolved question prevents the first failing test after approval.

From the repository root with local development services running, add TestAdvancedSearchCraftMembership for IT-001 and run:

```sh
./scripts/appview-test focused ./internal/api -run '^TestAdvancedSearchCraftMembership$'
```

Confirm a real assertion failure against primary-only matching before implementing the advanced predicate. A missing test, skipped database or broken setup is not red evidence. Then follow section 9. Expand to just test, just appview-check, Flutter tests and analysis in app, and npm test, npm run test:e2e:guest, npm run test:e2e:app and npm run test:release in web-client. Capture device and hosted-link limitations separately. No commit or deployment is part of this plan.
