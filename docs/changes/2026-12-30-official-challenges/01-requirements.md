# Requirements for official CraftSky challenges

Revised after document review · 30 December 2026 · AppView, Flutter (iOS and Android), SvelteKit web

## 1. Initial request

Anyone can host a community challenge by choosing a hashtag and telling people how to participate. CraftSky needs a way to feature official challenges on Home, change them without shipping another client release, explain the rules and help people share projects.

## 2. Current codebase findings

- Flutter's `app/lib/home/providers/home_feed_preferences_provider.dart` and web's `web-client/src/lib/features/social/home-feeds.ts` build feed lists separately from saved order and visibility. Both include crafts beyond the user's selections. Use the actual profile selections for targeting.
- `appview/internal/api/home_feed_preferences.go` recognises specific feed IDs. A persistent challenge group needs support there and in both clients.
- `appview/internal/api/advanced_search.go` and `advanced_search_store.go` support project type and hashtag criteria independently of dates and crafts. Both clients already open Advanced Search from craft feeds.
- `app/lib/projects/widgets/project_composer_sheet.dart` uses the existing hashtag budget. Flutter already renders a themed inline SVG in `app/lib/theme/plus_tier_icon.dart`.
- Flutter's FeedRoute and web's requestedHomeFeed recognise craft and source. Android's external link declarations currently omit /feed. Verify OS delivery separately from in-app navigation on both platforms.
- Relevant validation commands include `just test`, `just app-test` and the web client's `test`, `test:e2e:guest` and `test:e2e:app` package scripts.

## 3. Clarifying questions and decisions

| Reference | Question | Agreed direction |
|---|---|---|
| Q1 | What counts as participation? | Tag a project. Hosts check limits and rules manually. Older projects qualify for display through normal edits. |
| Q2 | Can challenges overlap? | Give each relevant challenge a tab. Manage them as one group. Craft preferences affect discovery only. |
| Q3 | What does Enter challenge do? | Open a new project immediately with a banner and editable defaults. Existing projects use ordinary editing. |
| Q4 | What does sharing open? | A permanent feed link with social previews. Honour direct visits regardless of tab preferences. |
| Q5 | Who configures challenges? | Operators use SQL, Markdown and optional monochrome SVG artwork. Provide instructions and an example insert. |
| Q6 | When are challenges visible? | Use global UTC instants and local display. Keep future and unpublished details private. Retain published ended links indefinitely. |

## 4. Candidate approaches

| Approach | Benefit | Trade-off |
|---|---|---|
| Live hashtag search with official metadata (chosen) | Reuses project publishing, editing and discovery | Results change over time and require manual judging |
| Automatically assess eligibility | Can enforce some limits | Excludes otherwise useful posts and complicates older project edits |
| Register entries separately | Gives hosts an explicit roster | Adds a submission workflow, storage and reconciliation with post edits |

## 5. Recommended direction

Keep official definitions in AppView. Resolve a stable challenge slug to the definition, then show ordinary Advanced Search results. This preserves the event's name, artwork and actions when shared. A search URL alone loses that context.

## 6. Problem and opportunity

A hashtag collects work but gives a newcomer little guidance about the event. An official tab lets someone discover a challenge, read the rules and start a project without having to remember the tag.

## 7. Goals

- G-001 Let operators schedule and replace challenges without client releases.
- G-002 Make relevant events discoverable while respecting each member's feed layout.
- G-003 Keep participation open and shared links useful after an event ends.

## 8. Non-goals

- NG-001 Community challenge registration, public management APIs, admin UI or CLI.
- NG-002 Entry records, automated judging, enforcement, winner announcements or a frozen results list.
- NG-003 Upcoming previews, countdowns, an archive browser or a separate promotional website.
- NG-004 Existing-project picker, automatic project edits, new PDS records or Lexicon changes.

## 9. Users and actors

Operators maintain official definitions. Community hosts publicise hashtags independently. Guests browse and share public content. Members also arrange feeds and publish or edit their own projects. Hosts apply the published rules when judging.

## 10. Current behaviour

People can already share and search tagged projects. Home has no official challenge identity, event details or challenge-specific composer action.

## 11. Desired behaviour

A visitor opens `https://app.craftsky.social/feed?challenge=scrap-september-2027`. They see projects tagged #ScrapSeptember2027, open Info, read the rules and choose **Enter challenge**. After signing in if needed, they can publish a new project. Someone finishing an older project can add the same tag through Edit on its current post. Both projects appear once indexed, subject to normal visibility. If a later update omits the tag, that project leaves the live feed. A tag on an earlier update alone cannot keep it there.

| Server state | Home tab | Direct feed, details and social preview | Enter challenge |
|---|---|---|---|
| Unpublished at any time | No | No | No |
| Published before start | No | No | No |
| Published from start until end | If relevant and visible | Yes | Yes |
| Published at or after end | No | Yes, with end status in the UI | No |

These states govern CraftSky's promotion and actions. People can still use a hashtag at any time. An ended feed remains a live search, so later edits can change what appears.

## 12. Requirements

All client requirements apply to Flutter and web. Q references point to section 3. ASM references identify defaults approved for test design.

| ID | Type | Priority | Requirement | Rationale | Source | Acceptance criteria |
|---|---|---|---|---|---|---|
| BR-001 | Business | Must | Anyone can run a hashtag challenge without registering it. Only operator-configured events receive official placement. | Preserve community ownership | Request, Q1 | AC-001 |
| BR-002 | Business | Must | Operators can schedule, overlap, edit and replace official challenges using database changes alone after initial rollout. | Avoid release dependencies | Q2, Q5 | AC-002 |
| FR-001 | Functional | Must | Store the definition and protect its permanent identity under section 15. Supply operator documentation, field constraints and a working example SQL insert. | Support direct management | Q5 | AC-002 |
| FR-002 | Functional | Must | AppView provides read-only public access to relevant active definitions and individual published, started definitions by slug, including ended ones. | Support Home and sharing | Q2, Q4, Q6 | AC-003, AC-004 |
| RULE-001 | Rule | Must | Apply section 11 using server time. Start is inclusive and end exclusive. Display dates and times locally. | One global window | Q6, ASM-001 | AC-003 |
| RULE-002 | Rule | Must | Show untargeted events to everyone. Match any selected profile craft. Guests and members with no selections see all active events. | Personalise discovery | Q2 | AC-004 |
| FR-003 | Functional | Must | Show one tab per matching active event with short name and icon, grouped in configured priority order. | Allow overlap | Q2 | AC-004 |
| FR-004 | Functional | Must | Keep one reorderable, hideable **CraftSky Challenges** row in Manage Feeds even when empty. Persist it across devices and event changes. | Keep layout choices stable | Request, Q2 | AC-005 |
| FR-005 | Functional | Must | Show a project only when its current post has the indexed challenge hashtag. List those posts newest first without date or craft filters. Search opens editable Advanced Search with those same criteria. | Include existing work | Request, Q1 | AC-006 |
| RULE-003 | Rule | Must | Hosts assess eligibility and per-person limits manually. Never cap results, block ordinary posts or count entries. | Preserve open participation | Q1 | AC-001, AC-006 |
| FR-006 | Functional | Must | The app bar Info action opens the official details described in section 16, including Share and active-only Enter challenge. | Explain participation | Request, Q3, Q4 | AC-007 |
| FR-007 | Functional | Must | Enter challenge opens the project composer directly with the tag and a preselected craft for a single target. Show the inclusion banner only while the challenge tag is accepted under the normal hashtag budget. Follow section 16 for guest sign-in. Preserve editing, draft and publishing behaviour. | Simplify entry | Q3 | AC-008, AC-009 |
| FR-008 | Functional | Must | Share the canonical feed URL in section 11 with the event slug. Open it on web and mobile even if hidden or outside the viewer's interests, without changing preferences. | Preserve shared context | Q4 | AC-010 |
| FR-009 | Functional | Must | Serve event-specific social metadata in initial web HTML for public links. Use the cover or default CraftSky artwork. | Support social previews | Q4 | AC-011 |
| NFR-001 | Quality | Must | Apply section 17 to SVG, Markdown and links. Tint icons like adjacent tabs and fall back to a trophy. | Safe, consistent rendering | Q5 | AC-012 |
| NFR-002 | Quality | Must | Preserve guest, moderation, visibility and account boundaries for all reads and existing authentication rules for writes. | Protect users | Codebase | AC-009, AC-013 |
| NFR-003 | Quality | Must | Keep other feeds usable during challenge failures. Provide accessible action names, readable tab labels and keyboard access on web. | Maintain navigation | Codebase | AC-014 |

## 13. Acceptance criteria

| ID | Requirement IDs | Observable result |
|---|---|---|
| AC-001 | BR-001, RULE-003 | A community host publishes a tag. Others can use and search it with no official tab, registration or entry confirmation. |
| AC-002 | BR-002, FR-001 | In a test database, follow the example to configure two concurrent events, edit one and replace it. Refresh both unchanged clients and observe the new configuration. Preserve the public slug and tag pairing through edits, closure and unpublishing. Reject duplicate slugs, duplicate normalised official tags, reversed windows and non-positive limits. |
| AC-003 | FR-002, RULE-001 | Check just before start, at start and at end against section 11 in two time zones. Unpublishing overrides every state. Unknown, future and unpublished slugs reveal no event data. Public callers cannot modify definitions. |
| AC-004 | FR-002, RULE-002, FR-003 | With universal, sewing-only and knitting/crochet events, a crochet member sees the universal and knitting/crochet tabs once each in priority order. Guests and members with no selections see all three. Changing profile selections updates the next Home load. |
| AC-005 | FR-004 | Move or hide the group on one client and reload the other. Every challenge follows the choice. With zero matches the row remains, no empty tab appears and future events inherit the choice. |
| AC-006 | FR-005, RULE-003 | Compare the tab with prefilled Advanced Search. Include older standalone projects edited to add the tag, other crafts and projects beyond the limit. Exclude regular posts and projects whose tag was removed after indexing. For an update chain, show exactly the current URI if tagged and none if only a predecessor matches. Repeat through an ended link. Refining Search leaves the tab unchanged. |
| AC-007 | FR-006 | Info shows the correct event, instructions, local times and configured sections. Empty sections disappear. An ended link retains details and Share, shows when it ended and offers no entry action. |
| AC-008 | FR-007 | A member goes directly to a new project with one editable hashtag and a banner naming the challenge. A single craft target preselects that craft. Otherwise preserve normal defaults. Removing the tag or moving it beyond the first ten distinct accepted tags clears the participation message. Restoring it within budget restores the message. Check the same results after draft restoration and indexing. Draft restoration preserves the edited content. |
| AC-009 | FR-007, NFR-002 | Guest entry requires sign-in before composing. Resume the requested active challenge once after successful sign-in. Expiry, unpublishing, cancellation and sign-in without Enter must never open a challenge composer or write a project. A member can publish without the tag or add it through ordinary project editing. No existing-project picker or silent save occurs. |
| AC-010 | FR-008 | Open a copied link as guest, hidden-group member and non-matching member. Verify web reload, in-app navigation, cold launch and resume on iOS and Android. Each reaches the intended feed and leaves saved preferences intact. Allowed content changes preserve the original URL and hashtag search. |
| AC-011 | FR-009 | A signed-out crawler receives the canonical URL, title, plain-text summary and cover or fallback for active and ended links. Invalid cover URLs use default artwork in initial HTML and are omitted from details. Future, unknown and unpublished links expose no event metadata. |
| AC-012 | NFR-001 | A valid monochrome SVG follows selected and unselected colours in both themes. Missing, unsafe, malformed or excessive SVG yields a trophy. Markdown renders supported formatting without executing embedded content or unsafe links. |
| AC-013 | NFR-002 | Compare paginated results with the same search for a guest and two distinct accounts. Respect all existing exclusions, including blocked and moderated content, after account switches. |
| AC-014 | NFR-003 | Simulate failed discovery and direct-link requests. Other tabs work and failures offer recovery. Verify labelled Info, Search, Share and Enter actions with assistive technology and web keyboard navigation. |

## 14. Edge cases

| ID | Case | Expected behaviour | Requirement IDs |
|---|---|---|---|
| EC-001 | Event ends while selected | On revalidation remove its normal tab, retain access by link and remove Enter. Never discard a draft or prevent ordinary publication. | RULE-001, FR-007, FR-008 |
| EC-002 | Unknown, future or unpublished link | Show the same unavailable message and a route Home. Keep a temporary connection failure distinguishable and retryable. | FR-002, NFR-003 |
| EC-003 | No matching projects | Show an empty feed with Info and Search still available. | FR-005, FR-006 |
| EC-004 | Challenge group is the only visible choice and becomes empty | Fall back to a usable standard feed without overwriting the saved layout. | FR-004, NFR-003 |
| EC-005 | Two events have the same priority | Keep their relative order deterministic across clients and refreshes. | FR-003 |
| EC-006 | Guest signs in after the event ends | Refresh the definition and show the ended state instead of starting an entry. | RULE-001, FR-007 |

## 15. Data and persistence impact

Add an AppView PostgreSQL table via migration. The following are logical properties. Use existing wire casing and identifier conventions.

| Properties | Meaning and constraints |
|---|---|
| slug, hashtag | Unique permanent URL slug and unique official tag using search normalisation. Use 1–64 ASCII letters, digits or underscores with at least one letter, excluding the leading #. Reserve both identifiers permanently from first public availability, even if no one visits the link. |
| name, shortName | Full title and compact tab label, both non-empty |
| description, rules, prizes, terms | Markdown content. Omit empty sections. |
| iconSvg, coverImageUrl | Optional inline monochrome artwork and optional public HTTPS cover shared with social previews |
| startsAt, endsAt, published | Required UTC instants with end after start and an explicit publication flag |
| crafts, displayPriority | Supported profile craft identifiers, empty for everyone, and a configurable ordering value |
| maxEntriesPerPerson | Optional positive integer for display and manual judging only |

The documented SQL workflow must protect public identities at the database boundary. Once a published event reaches its start, reject changes to its slug or normalised tag, deletion and reassignment of either identifier, including after closure or unpublishing. Preserve that history when editing dates or publication state. Operators can correct descriptive content, hide the event by unpublishing and republish the same pairing. Create a new row with fresh identifiers for a different event. A never-public draft may be corrected before launch.

Extend existing feed preferences with a stable group identity. Preserve unrelated order and hidden choices. No per-event preferences, entry tables, new project fields, PDS migrations or Lexicon changes.

## 16. UI, API and CLI impact

- **Home** keeps the normal feed interactions and pagination. The selected challenge supplies app bar Info and Search actions. Browsing a tab should leave recent search history untouched.
- **Details** identify an official CraftSky challenge, show its title, optional cover, hashtag, local start and end, applicable crafts, optional limit, description, participation instructions, rules, prizes and collapsible terms. Explain how to create a project or edit its current post. Tell participants to keep the tag on subsequent updates to remain visible. Keep Enter easy to reach while active.
- **Composer** uses the normal hashtag budget and editable project fields. Compute the banner from the same ordered tags used for publication across all fields, including on draft restoration. Only the first ten distinct normalised tags count. Case variants share a slot. Show only the challenge icon followed by “Entering {challenge name}”. Use the trophy fallback when artwork is unavailable. Avoid promising eligibility or a prize. Never silently reorder tags, change the limit or block ordinary publishing for the challenge.
- **Guest continuation** preserves the validated event slug separately from the one-time intent created only by Enter challenge. Recheck the event on successful sign-in even for a non-matching profile or hidden group. If active, consume that intent once and open the correct prefilled composer. If ended, show ended details. If unpublished, show the generic unavailable state. Clear cancelled or completed intent so later logins and reloads cannot replay it. A browsing sign-in returns to the requested challenge feed without entering.
- **API** adds read-only AppView discovery and slug lookup under the existing v1 conventions. Discovery respects profile targeting. Direct lookup ignores targeting and group visibility. Retain existing preference writes and ordinary AppView-mediated publishing. Route naming and response shape belong to implementation planning.
- **Links** use the existing feed page. Keep ordinary craft, source and Advanced Search URLs working. Verify platform link associations and guest routing as well as client parsing.
- **Operations** use SQL. No management command, scheduling worker or third-party preview service is required.

## 17. Security, privacy and permissions

Only authorised database operators manage definitions. Enforce publication and time gates before returning data, including metadata and cached responses. Keep personalised discovery separate from public link previews. Third-party caches may retain previously public previews.

### Challenge artwork

Apply these inclusive limits in AppView before returning artwork. Invalid or missing icons use the local trophy on both clients. Discard the whole invalid icon, keep the event usable and never inject unchecked markup.

- Limit the original SVG to 16,384 UTF-8 bytes, 64 descendant elements including groups, four nested groups below the root and 512 drawing operations in total. Count each path segment including moves, closes and implicit repeats, each polygon or polyline point and one operation per other primitive.
- Require one SVG root with a finite four-number viewBox of positive width and height. Allow the standard SVG namespace declaration and optional numeric width and height. Allow only g, path (d), circle (cx, cy, r), ellipse (cx, cy, rx, ry), rect (x, y, width, height, rx, ry), line (x1, y1, x2, y2), polygon and polyline (points). Only the root and groups can contain elements.
- Shared presentation attributes are fill and stroke (none, currentColor or a solid hex colour), fill-rule (evenodd or nonzero), stroke-width (nonnegative), stroke-linecap (butt, round or square) and stroke-linejoin (miter, round or bevel). Require valid geometry and finite numeric values. Tint all painted areas with the tab foreground.
- Reject malformed XML, DTDs, entities, processing instructions, foreign namespaces, non-whitespace text and anything outside this list, including style, event handlers, scripts, external references, embedded images and animation. Perform no external resolution.
- Accept covers only as absolute public HTTPS URLs with a host and no embedded credentials. Reject malformed, relative, non-HTTPS, localhost and private or loopback literal addresses. Omit rejected covers from details and use default CraftSky artwork in previews. Validate without fetching the URL. A failed client image load leaves details usable.

### Formatted text

Support Markdown headings, emphasis, lists and safe links. Disable raw HTML and unsafe URL schemes. Apply existing web content restrictions and external link handling.

## 18. Observability

Use existing request diagnostics and the repository logging guide for read failures and invalid configuration. Keep user-facing errors actionable. Exclude raw markup, drafts, credentials and personal craft selections from diagnostics. No new participation analytics, alerts or entry tracking requested.

## 19. Risks

| ID | Risk and impact | Mitigation |
|---|---|---|
| RISK-001 | A stale response reveals a scheduled event or keeps entry open. | Check server boundaries, cache isolation, refresh and unpublishing. |
| RISK-002 | Operator markup disrupts rendering or executes unsafe content. | Restrict and validate content, test failure fallbacks on both clients. |
| RISK-003 | Hosts mistake a changing feed for a historical entry register. | Document live search semantics and manual judging in operator guidance. |
| RISK-004 | Dynamic tabs corrupt saved preferences or break direct navigation. | Separate group identity from event slugs and verify layout transitions and OS links. |

## 20. Approved assumptions

| ID | Approved default | Impact if changed |
|---|---|---|
| ASM-001 | Treat the exact end instant as closed. | Adjust timing examples and boundary checks. |
| ASM-002 | Initially place the visible group after Extended network for members and after All crafts for guests. Lower priority numbers appear first, then slug. | Changes default ordering only. |
| ASM-003 | Revalidate on Home load, refresh and resume, and at a known end while viewing. | A stricter live-update guarantee would need an explicit freshness target. |
| ASM-004 | Put host or sponsor acknowledgements in Markdown. Derive preview text from the description with a generic fallback. | Dedicated branding or preview fields would expand configuration. |

## 21. Open questions

No blocking product questions. Section 17 sets the artwork limits selected during revision.

## 22. Review status

On 30 December 2026 the owner approved the original requirements and ASM-001 through ASM-004 for test design, then requested corrections to DR-001 through DR-007. The revisions clarify current posts, accepted hashtags, sign-in, durable identity and artwork validation. The specific artwork limits are design choices made during revision. High risk remains due to migration, public visibility and operator-supplied content. Implementation requires separate explicit approval.

## 23. Handoff to test design

See the [revised acceptance specification](02-acceptance-tests.md). Cover BR-001–002, FR-001–009, RULE-001–003 and NFR-001–003, including EC-001–006. Plan database and API boundary checks, Flutter widget and web interaction coverage, anonymous HTML checks and separate iOS and Android delivery checks. Distinguish locally verified metadata from third-party preview behaviour.
