# Requirements: CraftSky Advanced Search

Approved for test design · 15 December 2026 · Flutter (iOS and Android), SvelteKit web and AppView

## 1. Initial request

Move craft filters into an optional Advanced Search experience. Let makers combine words, hashtags, exclusions, crafts and post types, then refine a single craft with its existing project filters. Design searches so they can later power custom feeds.

## 2. Current codebase findings

Paths below are repository-relative.

- [Home feeds](../../development/home-feeds.md) describes separate per-craft filters and sorting. See `app/lib/home/pages/project_filter_sheet.dart`, `web-client/src/lib/features/social/Feed.svelte` and `web-client/src/lib/features/browsing/GuestPage.svelte`.
- [Searchable fields and filters](../../development/search-fields.md) defines the searchable field list, catalogue, legacy matching and visibility rules. Project keywords include additional crafts. Browse filters use the effective primary craft. Regular post crafts are reserved metadata.
- `app/lib/search/pages/search_results_tabs.dart` and `web-client/src/lib/features/social/Search.svelte` expose separate simple search categories. Web guest search skips private history.
- `appview/internal/api/search_request.go` separates text search, project browsing and typed recent searches. Existing sorts cover chronological and popular. A single text label cannot restore the proposed criteria.
- Regular post entry points include `app/lib/feed/widgets/post_composer_sheet.dart` and `web-client/src/lib/features/composer/ComposerWorkspace.svelte`. Verify public record support before changing how craft selections are written.
- Later verification entry points include `flutter test test/search` in app, `npm test`, `npm run test:e2e:guest` and `npm run test:e2e:app` in web-client, and `just test` at the root with local PostgreSQL.

## 3. Clarifying questions and decisions

| Ref | Question | Agreed decision |
|---|---|---|
| Q1 | Where do filters live? | One Advanced Search builder. Retain a search shortcut and sorting in the project-only craft feeds. |
| Q2 | How do regular posts acquire crafts? | Authors can explicitly choose zero or more crafts. Never infer them from hashtags. |
| Q3 | Which crafts match? | Advanced Search includes primary and additional project crafts, even from a feed shortcut. Home stays primary-only. |
| Q4 | What happens when filters conflict? | Project criteria select Projects. Leaving Projects clears them. Clear incompatible craft filters with a brief explanation. |
| Q5 | How do terms combine? | One All/Any selector combines words, hashtags and quoted phrases. Match any selected craft and require all other active categories. Any exclusion vetoes a match. |
| Q6 | Where do exclusions apply? | Exact case-insensitive words and phrases in visible content and searchable project details. Ignore image descriptions for exclusions. |
| Q7 | Which other filters? | Date posted, media and author scope. Both Everyone and People I follow include the viewer's own posts. |
| Q8 | How are results presented? | Manual submission, four sorts, existing list cards, editable criteria and navigation state. |
| Q9 | How do people reuse searches? | Private recent searches now, named custom feeds later. |
| Q10 | Who can share and open searches? | Shareable URLs on mobile and web. Guests can build and run public searches. Personal scopes resolve for the recipient after sign-in. |

## 4. Candidate approaches

| Approach | Benefit | Cost or risk |
|---|---|---|
| Search only, remove all feed entry points | Simplest feed header | Makers must reconstruct their starting context. |
| Shared builder with feed shortcuts (selected) | One set of controls with a familiar entry point | A shortcut may find additional-craft projects absent from the feed. |
| Separate feed filters and advanced builder | Preserves existing local controls | Two places to maintain matching behaviour and explain differences. |

## 5. Recommended direction

Use the same criteria for a submitted search, a recent entry and a shared link. Keep draft edits separate from the last submitted search. Re-evaluate each search for the current viewer and time so a future feed can reuse it.

## 6. Problem / opportunity

A maker looking for finished cardigans from friends currently has to browse separate craft feeds and inspect posts manually. Combining authors, crafts, terms and project details lets them narrow the list in one place and share the search with another maker.

## 7. Goals

- G-001 — Make detailed discovery possible without complicating everyday search.
- G-002 — Give makers control over how regular posts are classified.
- G-003 — Make searches reproducible across devices while respecting each viewer's access.

## 8. Non-goals

- NG-001 — Defer named saved searches, custom Home feeds, feed management and new-match alerts.
- NG-002 — Defer a visual grid, live counts and automatic execution while editing.
- NG-003 — Defer compatible craft-specific filters across multiple crafts and new structured material, colour, yarn weight or designer filters. Existing keyword coverage remains.
- NG-004 — No changes to Home membership, automatic craft assignment, advanced profile search or advanced tag-directory search.

## 9. Users / actors

| Actor | Need |
|---|---|
| Guest | Build, change, run and share public searches without an account. |
| Signed-in maker | Refine results by personal scope and revisit private searches. |
| Author | Optionally classify a regular post without making it a project. |
| Link recipient | Reuse the sender's criteria with their own permissions and relationships. |

## 10. Current behavior

Simple search has Posts, Projects, Profiles and Tags. The Posts search can include projects. Craft feeds offer their own project filtering. A maker cannot combine all these criteria in a single reproducible search.

## 11. Desired behavior

From Knitting, tap Search. The builder opens with Knitting and Projects selected. Choose Finished, enter `cardigan` and `jumper` with Any, exclude `baby`, choose People I follow and tap **Show results**. The list includes your own eligible projects. Add Crochet to the draft. Knitting-only options disappear, Finished remains and the list changes only after submission. Copy the link. A friend opening it sees their own network's matching projects.

## 12. Requirements

All references to project filters in this document mean criteria on project details. Selecting a craft alone works for every post type.

| ID | Type | Priority | Requirement | Rationale | Source | Acceptance criteria |
|---|---|---|---|---|---|---|
| BR-001 | Business | Must | Offer the same advanced post discovery on mobile and web while preserving simple search. | Serve casual and detailed searches. | Prompt, Q1 | AC-001, AC-002 |
| BR-002 | Business | Must | Let people rerun a search privately or share its criteria with another viewer. | Support reuse and future feeds. | Q9, Q10 | AC-015, AC-016 |
| FR-001 | Functional | Must | Provide an Advanced toggle on Search. Carry typed text into the builder and allow return to simple search. | Avoid retyping. | Q1 | AC-001 |
| FR-002 | Functional | Must | Replace feed filter controls with a search shortcut preset to that craft and Projects. Retain feed sorting. | Keep the browsing context. | Q1, Q3 | AC-002 |
| FR-003 | Functional | Must | Offer optional multi-select crafts for regular posts. Preserve selections through supported draft, publication and indexing paths. | Give authors control. | Q2 | AC-003 |
| FR-004 | Functional | Must | Offer All posts (default), Regular posts and Projects, zero or more crafts, and searches with filters alone. | Allow broad or narrow browsing. | Prompt, Q3 | AC-004 |
| FR-005 | Functional | Must | Combine words, #hashtags and quoted phrases in one field with one Match terms selector. Use a second combined field for exclusions. Both show `#hastags, words or "exact phrases"`. | Express precise interests. | Q5, Q6 | AC-005, AC-006 |
| FR-006 | Functional | Must | Offer status, pattern difficulty and self-drafted across crafts. With exactly one craft expose its existing catalogue filters as listed below. | Retain project discovery. | Q4, current catalogue | AC-007, AC-008 |
| FR-007 | Functional | Must | Offer the date, media and author options below, independently or in combination. | Narrow results by context. | Q7 | AC-009, AC-010, AC-011 |
| FR-008 | Functional | Must | Offer Most relevant, Latest, Oldest and Most popular in the results app bar only. Default new keyword or phrase searches to Most relevant. For all other new searches default to Latest and disable Most relevant with an explanation. | Support different browsing goals. | Q8 | AC-012 |
| FR-009 | Functional | Must | Only submit builder edits through Show results. Provide a reset, existing list cards, an editable summary, individually removable filters and Clear all filters. | Make edits visible and deliberate. | Q8 | AC-013 |
| FR-010 | Functional | Must | Preserve active criteria, results and scroll position when opening a post and returning. Preserve search state across in-session navigation. | Avoid losing the user's place. | Q8, Q9 | AC-014 |
| FR-011 | Functional | Must | Automatically record submitted advanced searches for signed-in users. Show readable summaries, restore full criteria and sort, rerun and allow individual removal. | Enable private reuse. | Q9 | AC-015 |
| FR-012 | Functional | Must | Provide Copy search link for submitted results. Open the full search via HTTPS on web and supported mobile app links. | Share a usable search. | Q10 | AC-016, AC-017 |
| RULE-001 | Business rule | Must | Match any selected craft against explicit regular-post crafts or effective primary or additional project crafts. Home craft feeds remain primary-craft projects only. | Discover mixed crafts. | Q2, Q3 | AC-002, AC-003, AC-004 |
| RULE-002 | Business rule | Must | Default to All terms. Any accepts a single matching word, phrase or hashtag. Require every other active category. Match hashtags by tag identity. Treat straight and curly double quotes alike. Keep each quoted phrase in one chip and preserve chip order during editing. | Make combinations predictable. | Q5 | AC-005 |
| RULE-003 | Business rule | Must | Reject a match on any excluded tag, whole word or phrase. Use case-insensitive exact matching without typo expansion, stemming or aliases. Exclude image alt text from negative keyword evaluation. | Prevent unintended omissions. | Q6 | AC-006 |
| RULE-004 | Business rule | Must | Applying a project detail selects Projects. Switching to All or Regular clears project details. Regular hides project controls. All shows the applicable controls again without restoring cleared values. Clear incompatible craft details immediately with a brief message, retaining valid shared criteria. | Avoid hidden restrictions. | Q4 | AC-007, AC-008 |
| RULE-005 | Business rule | Must | Evaluate author scope for the current viewer. Require sign-in for personal criteria and history. Never silently widen a personal search. | Keep private context private. | Q7, Q10 | AC-011, AC-017 |
| NFR-001 | Non-functional | Must | Use equivalent criteria across clients, links and history. Separate criteria from pagination, cached posts, account identity and credentials. | Enable safe reuse. | Q9, Q10 | AC-015, AC-016, AC-018 |
| NFR-002 | Non-functional | Must | AppView must enforce existing viewer visibility, moderation, language and guest rules before matching and pagination. Bind stable pagination to the active search. | Prevent leakage and incomplete pages. | Current contract | AC-018, AC-019 |
| NFR-003 | Non-functional | Must | Validate bounded inputs and reject malformed or unsupported criteria safely. Keep raw searches, links and private history out of diagnostics. | Protect public search and privacy. | Repository guidance | AC-020 |

### Filter reference

| Control | Choices and interpretation |
|---|---|
| Date posted | Any time (default), Last 24 hours, Last 7 days, Last 30 days, Last 3 months, Last year, Custom date range. Use publication time. Resolve relative periods afresh on each run. |
| Media | Any (default), Has images or video, Has images, Has video, Text only. |
| Posted by | Everyone (default, including self), People I follow (including self), My posts (self only). |
| Project details | Existing status, pattern difficulty and self-drafted controls. Preserve existing OR within a filter, AND between filters and same-pattern rules. |
| Single craft | Knitting and Crochet offer project item and their respective method. Embroidery offers item, method and style. Weaving offers item and loom type. Felting offers item and method. Sewing, Quilting, Cross-stitch, Dyeing, Punch Needle and Macramé offer item. Spinning has shared filters only. Use currently enabled catalogue choices and subtypes. |

## 13. Acceptance criteria

Apply UI scenarios on Flutter and web wherever the actor is supported. Verify matching with the same records through AppView.

| ID | Requirement IDs | Acceptance criterion |
|---|---|---|
| AC-001 | BR-001, FR-001 | Type linen in simple search and enable Advanced. Linen is present. Return to simple search and verify Posts, Projects, Profiles and Tags remain usable. |
| AC-002 | BR-001, FR-002, RULE-001 | A knitted jumper with additional Embroidery appears in Knitting Home only. Embroidery Home retains sorting and offers Search in place of Filters. Submit its Embroidery + Projects preset and find the jumper, without regular posts. |
| AC-003 | FR-003, RULE-001 | Publish regular posts with no craft, one craft and two crafts, including a reopened draft. Each selected craft finds the post after indexing. A hashtag alone does not assign a craft. None enter Home craft feeds. |
| AC-004 | FR-004, RULE-001 | Submit Knitting and Crochet without text. Either craft qualifies. All returns both post types once each, Regular excludes projects and Projects excludes regular posts. Removing all crafts allows uncategorised posts again. |
| AC-005 | FR-005, RULE-002 | With two words and two tags the default requires all four. Switch to Any and verify a word alone or a tag alone qualifies. A quoted pattern name requires the words together in order. Plain text alone does not satisfy a hashtag. |
| AC-006 | FR-005, RULE-003 | Excluding wool removes WOOL in a caption or searchable material, retains woolly, a typo and an alt-text-only match. An excluded phrase removes its contiguous occurrence. An excluded hashtag alone vetoes an otherwise valid result. |
| AC-007 | FR-006, RULE-004 | From All, apply Finished and observe Projects selected. With zero or multiple crafts, shared filters work and craft details are absent. Verify each single craft against the filter reference. Switching from Projects to Regular hides and clears project controls. Returning to All shows applicable controls with no old selections. Switching directly from Projects to All also clears the values. |
| AC-008 | FR-006, RULE-004 | Select Finished and a knitting method, then add Crochet or replace Knitting. A brief explanation appears, the method is cleared and Finished remains. Returning to Knitting does not restore the method. |
| AC-009 | FR-007 | For each date preset check posts inside and outside the interval. Reopen a relative search later and observe a moving window. A custom range retains its selected dates and rejects reversed bounds. |
| AC-010 | FR-007 | With image, video and text fixtures, Any returns all three, combined media returns the first two, and each remaining choice selects only the corresponding fixture. |
| AC-011 | FR-007, RULE-005 | With visible posts by self, a followed maker and a stranger, Everyone returns all three, People I follow returns the first two, and My posts returns only self. Combine with date and media and verify the intersection. |
| AC-012 | FR-008 | Verify descending and ascending publication order, existing popularity order and keyword relevance order on distinguishable fixtures. An exact keyword-to-tag match increases relevance by 25% once per post. Tag-only and filter-only searches cannot select relevance. |
| AC-013 | FR-009 | Edit multiple filters without issuing result or count requests. Show results displays existing list cards and the applied summary. Remove one of several criteria and resubmit. Only the submitted values affect the summary and results. Clear all filters opens the blank form at /search/advanced with Show results disabled. Remove the previous summary, sharing actions, results and pagination without sending a search request. Reloading or returning via the Search tab must not restore the cleared search. Add only a date filter and submit. Only that date restriction applies. |
| AC-014 | FR-010 | Scroll past page one, open a post and return to the same position. Visit another section and return with the search intact. |
| AC-015 | BR-002, FR-011, NFR-001 | Submit an advanced search with exclusions, match modes, date and sort. See a readable recent entry, reopen it with all values and fresh results, then remove it without affecting other entries. Another account cannot see it. |
| AC-016 | BR-002, FR-012, NFR-001 | Copy a submitted search including quoted words, Unicode, hashtags and exclusions. Open it from web to mobile and vice versa. Criteria and sort round-trip and results start at page one. No sender identity, cursor or credentials are included. |
| AC-017 | FR-012, RULE-005 | A guest can build, edit, run and share a public search. Opening a personal link prompts sign-in and retains the criteria. After sign-in, My posts and People I follow use the recipient's identity. Guests cannot access private history. |
| AC-018 | NFR-001, NFR-002 | On a stable dataset with tied values, traverse each sort across pages without duplicates or omissions. Changing criteria or sort starts a fresh page. A mismatched cursor is rejected. Resolve relative dates once per run so later pages use the same time window. Rerunning from a link or history resolves the period anew. Check viewer access on every page. |
| AC-019 | NFR-002 | Compare direct, shared and recent searches for viewers with different access. Ineligible posts stay absent, including on subsequent pages. Guest opt-outs and existing language rules remain effective. |
| AC-020 | NFR-003 | Submit malformed, oversized and unsupported criteria through links and direct requests. Return a recoverable error without running a broader query. Inspect diagnostics for unique test terms, raw URLs and private payloads and verify they are absent. |

## 14. Edge cases

| ID | Case | Expected behavior | Requirement IDs |
|---|---|---|---|
| EC-001 | A word or tag is both included and excluded | Exclusion wins. Allow editing from an empty result list. | RULE-003 |
| EC-002 | An additional craft matches but the requested detail is missing | Craft alone qualifies. A required detail must be present and match for that craft. Never substitute another craft's method. | RULE-001, FR-006 |
| EC-003 | Last positive keyword removed while Most relevant selected | Use Latest when the edited search is submitted. | FR-008 |
| EC-004 | Copy link while edits are pending | Share only the last submitted criteria. Never put draft edits into history. | FR-009, FR-011, FR-012 |
| EC-005 | Sign-in cancelled or account changed | Keep personal results inaccessible. Discard the previous account's private history and results from view. | RULE-005, NFR-002 |
| EC-006 | Existing post lacks craft metadata | Still discoverable without a craft restriction. Do not infer crafts from a profile or caption. | RULE-001 |
| EC-007 | Expired or invalid link criteria | Explain the problem and offer editing or reset. Preserve valid selections where safe. | NFR-003 |

## 15. Data / persistence impact

- Public regular posts need an optional set of supported craft identifiers. Preserve it across supported composer flows, including scheduling where available. AppView mediates record writes and indexes the public values. No historical reclassification or PDS rewrite is requested.
- Private recent entries need the complete submitted criteria and a readable summary. Preserve existing simple history types and account isolation. Keep private history in AppView storage.
- Store relative date choices as periods. Keep explicit calendar dates fixed. Preserve match modes, exclusions, post type, crafts, details, author scope, media and sorting independently of display labels.
- Verify existing record constraints, indexing and history storage limits during design. Database migration and Lexicon changes are undetermined. Follow the repository's Lexicon review and ADR process if a schema change proves necessary.

## 16. UI / API / CLI impact

- Flutter and SvelteKit need a regular-post craft picker, feed shortcut, advanced controls, results summary, history and share links. Use existing accessible controls, responsive layouts and list cards. Explain that selected crafts are public.
- AppView needs combined filtering for public and authenticated viewers, validated regular-post crafts, four sort modes and private history round-tripping. Preserve existing simple search and feed contracts. Apply filtering across the eligible dataset before paginating.
- Use the existing API conventions for camelCase JSON, error envelopes and opaque cursors. Exact endpoints, URL encoding and storage design remain implementation decisions.
- No new CLI or background job is requested.

## 17. Security / privacy / permissions

Search links disclose the criteria to anyone who receives them. They grant no access to results or accounts. Avoid exposing terms to third-party analytics, referrers and diagnostic sinks. Never embed session data, private history identifiers or resolved follow lists. Enforce guest restrictions and account isolation server-side, including on direct requests. Bound input size, list lengths and query complexity using existing public endpoint protections.

## 18. Observability

Use the [logging guide](../../development/logging-error-reporting.md). Retain permitted operation names, failure classes and request references. Verify sanitized output for malformed links and failed searches. Use existing latency and error monitoring to assess broad searches. No new analytics events, alerts or raw query collection requested.

## 19. Risks

| ID | Risk | Impact | Mitigation |
|---|---|---|---|
| RISK-001 | Shared links reuse sender context or leak history | Private data exposure | Resolve personal scope on every run and test guest and account transitions. |
| RISK-002 | Broad or exclusion-only searches are expensive | Slow public results | Bound requests, exercise representative data and inspect database plans before release. |
| RISK-003 | Advanced matching changes Home eligibility | Unexpected feed contents | Test the same mixed-craft record on Home and Search independently. |
| RISK-004 | A client silently drops criteria | Shared or recent results change meaning | Round-trip common fixtures across both clients and reject unsupported values. |
| RISK-005 | Craft metadata is lost between composition and indexing | Published posts cannot be found | Verify draft, scheduled and direct publication through indexing. |

## 20. Assumptions

The user approved ASM-001 through ASM-005 for test design on 15 December 2026.

| ID | Assumption | Impact if wrong |
|---|---|---|
| ASM-001 | Allow exclusion-only searches. With no criteria at all, keep Show results disabled. | Changes whether Advanced Search can act as an unrestricted global feed. |
| ASM-002 | Custom dates include both endpoints in the viewer's local calendar. Last 3 months and Last year are rolling calendar periods. | Boundary results may differ across time zones. |
| ASM-003 | Media means attached images or video. A link preview or quoted post alone does not count. | Changes classification of embeds and text-only results. |
| ASM-004 | Preserve top-level eligibility, stemming and structured catalogue aliases. Match ordinary words independently without spelling correction or automatic synonyms. Exact phrases stay within one searchable field. A hashtag typed in the tag control uses existing tag identity rules. | Changes phrase, reply and hashtag coverage. |
| ASM-005 | Opening a link or recent entry runs it immediately. Editing any criteria afterwards requires Show results. Reset restores defaults. | Changes the number of steps to revisit a search. |

## 21. Open questions

No blocking product questions remain for test design. During technical design confirm public record support, URL and history size limits, and the existing guest-to-app routing behaviour. No schema or infrastructure change is approved here.

## 22. Review status

The user approved the requirements and assumptions for test design on 15 December 2026. See the [document review](03-document-review.md) for revisions. Public entry points, identity-dependent results and private history remain high risk. Implementation requires separate approval. No runtime verification is claimed.

## 23. Handoff to test design

- Input `01-requirements.md`. Next specification `02-acceptance-tests.md`.
- Cover BR-001–002, FR-001–012, RULE-001–005 and NFR-001–003 through AC-001–020 and EC-001–007.
- Use matching and date unit tests, PostgreSQL and API integration tests, Flutter widget and web component tests, and cross-client link, guest and signed-in journeys. Include regression coverage for simple search, feed sorting and membership, draft restoration and history isolation.
- Test design approved to proceed. Implementation approval is pending.
