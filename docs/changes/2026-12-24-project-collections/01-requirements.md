# Requirements — Collections

24 December 2026 · Approved scope with review amendments · Flutter (iOS and Android), SvelteKit and AppView

## 1. Initial request

Let makers curate their own projects into image-led collections, feature them prominently on their profile and share each collection as a destination in its own right.

## 2. Current codebase findings

- [ADR 030](../../adr/030-project-update-identity-and-post-links.md) distinguishes a **make** (the whole project, identified by makeUri) from an **update** (one post with its own media and URL). [Project targets](../../../appview/internal/api/project_targets.go) already provide owner-scoped suggestions, current projects and thumbnails. A missing original post need not break a make.
- [Flutter profile projects](../../../app/lib/profile/widgets/profile_tabs/profile_projects_tab.dart) and [web profiles](../../../web-client/src/lib/features/social/Profile.svelte) present feeds. Existing [Flutter](../../../app/lib/projects/widgets/project_share_card.dart) and [web](../../../web-client/src/lib/features/social/ShareCardDialog.svelte) share cards provide export precedents.
- [Public web pages](../../adr/024-public-server-rendered-web-client.md) and [current architecture](../../architecture.md) place visibility decisions in AppView. The [iOS](../../../verified-links/.well-known/apple-app-site-association) and [Android](../../../app/android/app/src/main/AndroidManifest.xml) associations cover /profiles/ paths. Nested routes still need client handling.
- [Consent](../../adr/017-granular-oauth-consent.md), [account deletion](../../../appview/internal/accountdeletion/collections.go) and Tap collection filters in [development](../../../docker-compose.yml) and [production](../../../render.yaml) enumerate collections explicitly. [Repository rules](../../../AGENTS.md) constrain PDS deletion.
- Relevant future checks include `just test`, `just app-test`, `just web-check` and the web guest and authenticated Playwright suites. See §23 for device coverage.

## 3. Clarifying questions and decisions

| Source | Question | Agreed answer |
|---|---|---|
| Q1 | What is the feature for? | Call it Collections. Prioritise presentation and sharing while supporting organisation. Combine profile highlights, a Pinterest-style grid and a curated portfolio feel. |
| Q2 | What travels with the maker? | One CraftSky PDS record per collection, ordered references to up to 200 distinct makes, manual ordering at both levels. |
| Q3 | Who can use it? | Free gets 3, Plus and Business get 20. Only the creation allowance differs. Preserve existing collections on downgrade. |
| Q4 | When is it public? | Publish immediately with at least one eligible project. Later empty collections stay owner-visible in CraftSky, retain their link and count towards the allowance. |
| Q5 | Which media? | Photos from any update, video thumbnails with play indicators, automatic defaults, selectable covers with adjustable crop position. |
| Q6 | Where can makers add projects? | Multi-select editor, project action menu including creation, and new-project composer. |
| Q7 | How do people share? | Viewers can share links. Owners can also generate attributed, customisable 4:5 and 9:16 cards from launch. |
| Q8 | Where can visitors discover them? | Profile strip, direct links and subtle Part of links on project details. No automatic announcements or search category. |
| Q9 | What details are required? | Required name up to 50 characters, optional description up to 500. Emoji, duplicate names and clickable description links supported. |
| Q10 | What does deletion mean? | The authenticated owner can explicitly delete the collection record alone. |
| Q11 | Can an unavailable item stay during edits? | Yes. Retain and count it until removed. Recheck eligibility on re-addition. |
| Q12 | Where do scheduled failures appear? | Privately on the published project, with outstanding destinations and recovery across devices and restarts. |
| Q13 | What if another client exceeds the allowance? | Limit CraftSky creation per DID. Honour all valid existing records regardless of origin, including on rebuild. |

## 4. Candidate approaches

| Approach | Benefit | Trade-off |
|---|---|---|
| One ordered record per collection (selected) | Portable and saves an entire item order together | Bounded size and concurrent edit handling |
| Separate membership records | Independent additions and large collections | More permissions, multi-record reorders and orphan handling |
| AppView-only storage | Simple database operations | Public curation lost on repository rebuild or migration |

[Grain gallery items](https://pub.dev/documentation/lexicon/latest/docs/socialGrainGalleryItem-constant.html) demonstrate ordered AT URI references. [Bluesky lists](https://atprotodart.com/docs/lexicons/app/bsky/graph/listitem/) target accounts. Neither establishes shared semantics for a CraftSky make and an independently selected historical photo.

## 5. Recommended direction

Use a dedicated CraftSky record with standard AT Protocol references. Resolve projects and media through AppView at read time. This keeps the curator's choices portable while applying current visibility rules. The record name and encoding belong in a subsequent ADR.

## 6. Problem / opportunity

A chronological feed can bury the work a maker most wants to show. A dressmaker should be able to send a pattern designer one link to their best testing projects and keep that link useful as the work changes.

## 7. Goals

- G-001 Give makers control of selection, sequence and photography.
- G-002 Let visitors browse quickly and open the current project.
- G-003 Make a shared collection useful on the web and in the app, subject to the same access rules.

## 8. Non-goals

- NG-001 Private drafts, unlisted modes, collaborators, other makers' work, automatic grouping or saved-post boards.
- NG-002 Collection search, automatic feed posts, collection reactions or comments, extra tags or categories.
- NG-003 Dedicated cover uploads, template or theme editors, changes to the existing post schema or feed cards.

## 9. Users / actors

| Actor | Need |
|---|---|
| Maker | Curate, edit, share, export and delete their own work |
| Member or guest | Browse permitted collections, follow projects and share links |
| Moderator | Review reported content and enforce existing visibility decisions |
| AppView and repository providers | Preserve authoritative state across writes, replay and account changes |

## 10. Current behavior

Profiles show posts and projects with existing pinning. A project can have several updates. Neither client currently presents a named, ordered group of makes with a dedicated share URL.

## 11. Desired behavior

A maker creates “My handmade wardrobe”, picks three makes, chooses an earlier outdoor photo of a dress and places it first. A later seam alteration leaves that photo intact. A visitor follows the collection link, taps the dress to see the current project and can return through Part of. The owner can export a story card without rearranging the collection.

## 12. Requirements

The ID prefix identifies business needs (BR), functional behaviour (FR), quality constraints (NFR) and business rules (RULE). All rows are **Must** for launch. Q references identify confirmed decisions in §3. Findings refer to §2.

| ID | Requirement | Rationale | Source | Acceptance |
|---|---|---|---|---|
| BR-001 | Makers can present curated groups of their own makes independently of feed chronology. | Showcase work | Q1 | AC-001 |
| BR-002 | Every visible collection has a shareable destination usable across supported clients. | Reach recipients outside CraftSky | Q7 | AC-010 |
| FR-001 | Place a horizontally scrolling strip of titled photographic covers between profile information and tabs. Give owners creation and manual collection ordering controls. | Make showcases easy to find | Q1, Q2 | AC-001 |
| FR-002 | Let owners enter details, search and filter their projects, multi-select, preview, customise, reorder, save and later edit or remove entries. | Curate before publishing | Q4, Q6 | AC-002 |
| FR-003 | Offer Add to collections on an owned project with current memberships, multi-selection and creation with that project preselected. | Organise while browsing | Q6 | AC-003 |
| FR-004 | The new-project composer supports optional selection of multiple existing collections. Apply memberships after publication and report failed additions separately with a safe retry. For scheduled publication, show unresolved destinations privately to the owner on the published project across restarts and devices. Allow retry of outstanding targets and resolution of full or deleted destinations without republishing. | Preserve successful publication | Q6, Q12 | AC-004 |
| FR-005 | Show title, optional description, linked maker, share action and owner controls. Use a two-column masonry grid on phones and more columns on wider screens, preserving curated reading order and image proportions. | Keep imagery prominent | Q1 | AC-005 |
| FR-006 | Open the current eligible project from each tile. Show subtle Part of links to visible containing collections on project detail only. | Navigate both ways | Q8 | AC-005 |
| FR-007 | Default each tile automatically and let the owner select a photograph from any eligible update of that make per collection. Mark video thumbnails with a play indicator. | Keep favourite photos through updates | Q5 | AC-006 |
| FR-008 | Default the cover to the first eligible tile. Allow selecting any eligible photo from any included make and repositioning its crop. Fall back automatically when unavailable. | Control profile presentation | Q5 | AC-007 |
| FR-009 | Let any permitted viewer share or copy the canonical URL. Support rich guest-safe previews, server-rendered web pages and installed-app opening. | Share reliably | Q7 | AC-010, AC-011 |
| FR-010 | Offer owner-only card preview, export and sharing in 4:5 and 9:16. Default to the first four eligible projects. Allow selecting and reordering up to four images including video thumbnails, adapting to fewer. Recheck the active owner and media eligibility before delivery. Explain to guest-restricted makers that recipients see exported imagery even when the link requires sign-in. | Tailor external presentation | Q7 | AC-012 |
| FR-011 | Include title, maker display name, handle, avatar, subtle CraftSky branding and a scannable QR code to the collection on each card. | Credit and discovery | Q7 | AC-012 |
| FR-012 | Let owners explicitly confirm deletion of one collection from their PDS. Remove its CraftSky surfaces and retire the URL without modifying projects, media or other collections. | Limit destructive effects | Q10 | AC-013 |
| FR-013 | Flag unavailable entries in the owner editor and support removal or recovery without silently discarding saved membership. Allow unrelated edits, including reordering an unavailable entry. Compare with the authoritative saved revision and validate additions and changed media references. | Protect curation | Q4, Q5, Q11 | AC-008 |
| FR-014 | Apply existing reporting and moderation workflows to collection content, including names and descriptions. | Address abuse | Findings | AC-011 |
| RULE-001 | Require a nonblank name of up to 50 characters. Allow an optional 500-character description, emoji, duplicate names and existing safe link behaviour in descriptions. | Accessible authoring | Q9 | AC-014 |
| RULE-002 | Allow 1–200 distinct owned makes at creation and 0–200 thereafter. Require an eligible photograph or video for additions. The same make may appear in multiple collections. Retained unavailable entries consume slots. Removing one releases its slot and ends its eligibility to be retained. | Keep galleries visual | Q2, Q4, Q5, Q11 | AC-002, AC-015 |
| RULE-003 | Publish on successful creation. If no eligible items remain, preserve the record, URL and quota slot, hiding it from other CraftSky viewers until eligible again. | Avoid empty destinations | Q4 | AC-008 |
| RULE-004 | Enforce 3 Free or 20 Plus/Business collections per owner. At or above the limit restrict creation alone. Preserve visibility, editing, ordering, deletion and sharing on downgrade. Count every valid owned collection, including empty and externally authored records, per DID. Enforce creation limits through CraftSky alone. Apply the same preservation rules to externally created excess records as to downgrades. | Protect existing work | Q3, Q13 | AC-009 |
| RULE-005 | Follow make identity through updates without duplicating entries or losing manual choices. | Stable curation | Q2, Q5 | AC-006, AC-016 |
| RULE-006 | Apply viewer and guest policies to every projection, including historical media, covers, counts, links and previews. Sharing grants no additional access. | Avoid disclosure | Findings, Q7 | AC-011 |
| NFR-001 | Store one public record per collection on the owner's PDS. Mediate writes through AppView and rebuild ordered reads from repository data without copying media. | Portability | Q2, Findings | AC-016 |
| NFR-002 | Load lightweight profile summaries and bounded gallery tiles with dimensions and accessible labels, without full post hydration or one request per project for metadata. | Efficient browsing | Q1, Findings | AC-017 |
| NFR-003 | Detect stale writes, reconcile ambiguous outcomes and preserve successful changes on partial failures. | Prevent lost work | Findings | AC-004, AC-018 |
| NFR-004 | Provide equivalent journeys on iOS, Android and web, including accessible alternatives to dragging and usable loading, empty, failure and retry states. | Cross-client access | Findings | AC-019 |
| NFR-005 | Enforce owner authority, consent and lifecycle checks server-side. Limit diagnostic data to approved context. | Protect accounts | Findings | AC-013, AC-020 |

## 13. Acceptance criteria

| ID | Requirement IDs | Observable outcome |
|---|---|---|
| AC-001 | BR-001, FR-001 | Create two collections, reverse them and reload another client. Both profiles show the same titled covers in the new order above tabs. Feed order and pins stay unchanged. A visitor sees no blank strip on a profile without visible collections. |
| AC-002 | FR-002, RULE-002 | Search and filter, select several makes, preview and cancel. Nothing is published. Repeat and save, then rename, remove and reorder items. Reload preserves the resulting choices. Creation with zero eligible items fails. |
| AC-003 | FR-003 | Open an owned project's checklist, add it to two collections and create another with it preselected. Reopen to verify membership. A visitor has no such action on another maker's project. |
| AC-004 | FR-004, NFR-003 | Publish with no selection, then with two selections where one addition fails. The latter produces one project and one successful membership. Identify the failed collection and retry only that addition without republishing. Failed publication creates no membership. After scheduled publication and schedule cleanup, reopen the project on another device. Only its owner sees unresolved additions. Retry clears successful targets without duplicating posts or memberships. Even total membership failure leaves the post published. |
| AC-005 | FR-005, FR-006 | On phone and wide web layouts verify the header, proportions, column counts and item order. A tile opens the current project. Part of links lead back to permitted collections only. No links appear on feed cards, no automatic announcement or search listing is created. |
| AC-006 | FR-007, RULE-005 | Choose an early photo in one collection and a different one in another. Publish an update. Both retain one tile with their chosen image and open the new update. A video-only make displays a marked thumbnail. |
| AC-007 | FR-008 | Reorder the first two tiles and verify an automatic cover follows. Choose a different historical photo and reposition it. Reload preserves the crop across clients. Removing that make or photo restores the first eligible cover. |
| AC-008 | FR-013, RULE-003 | Remove the last item or lose all eligible media. Only the owner can manage the empty collection in CraftSky. Media loss flags the retained item. Visitors find no strip entry, preview content or usable gallery. Restore eligible media or add a make and the same link works again. Save a rename, reorder and eligible addition alongside a flagged entry. Retain its slot until removal. Refuse ineligible re-addition and stale attempts to restore a removed entry. |
| AC-009 | RULE-004 | Verify 3rd/4th Free and 20th/21st Plus and Business creation boundaries through both creation paths and direct requests. Race two creates for the final slot. Only one succeeds. Downgrade with five including an empty collection, edit and share existing work, then delete down to two and create again. Repeat after rebuilding five externally created records for a Free account. Expect identical treatment and no effect on another DID using the same device. |
| AC-010 | BR-002, FR-009 | Share from owner, visitor and guest views. The same link survives renaming the collection, changing handle and reordering. Verify browser HTML and rich preview with title, maker and cover, plus iOS and Android cold start and resume. |
| AC-011 | FR-009, FR-014, RULE-006 | Test guest opt-out, blocks, warnings, reported content, moderation holds and hidden source updates. Fresh reads, metadata, counts, Part of, covers and media reveal no withheld information. Guest opt-out offers sign-in. Report a collection and verify moderator access to the correct target. |
| AC-012 | FR-010, FR-011 | Export both ratios with one through four images and with more than four available. Verify defaults, changed selection, order, attribution, no empty slots and QR resolution. Gallery order remains unchanged. Visitors can share links but cannot invoke CraftSky card generation. Switch accounts mid-preview and verify the original export cannot be delivered. Verify the guest-restriction explanation before sharing. |
| AC-013 | FR-012, NFR-005 | Cancel deletion, attempt it as a different account, then confirm as owner. Only the last succeeds. Verify the target record disappears, old links become unavailable, quota recovers and unrelated records, projects and blobs remain intact. |
| AC-014 | RULE-001 | Accept exact limits, duplicate names with distinct links, emoji and safe clickable description links. Reject whitespace-only names and 51/501 characters consistently. Exercise paste, composed emoji, unsafe links and byte constraints. |
| AC-015 | RULE-002 | Accept the 200th distinct owned make, reject the 201st, duplicate updates of one make, foreign records, regular posts and media-free additions across entry points. Allow the same make in a second collection. Exercise video-only and media-free projects in all three entry points, including thumbnail selection without full post hydration. |
| AC-016 | NFR-001, RULE-005 | Rebuild from records arriving out of order, replay duplicates and remove an original post with surviving updates. The same ordering, crop, selections and make links converge without persistent media copies or duplicate tiles. Deleted collections stay absent after stale replay. Equal profile positions must converge to the same relative order regardless of replay order. |
| AC-017 | NFR-002 | Inspect a 200-item gallery and its profile. Profile data contains summaries only. Gallery pages supply tile data without full feeds or per-tile metadata fetches. Every visible item appears once in order across stable pages, including when some items are withheld. |
| AC-018 | NFR-003 | Edit concurrently on web and mobile, lose a save response, then retry. Surface conflicts with recovery, preserve unrelated edits and avoid duplicate creates. An interrupted profile reorder refreshes to the actual saved order and can be retried. |
| AC-019 | NFR-004 | Exercise authoring, both reorders, crop adjustment, sharing, error recovery and browsing on all platforms. Verify keyboard and screen reader operation, non-drag alternatives, focus, text scaling and usable image alternatives. |
| AC-020 | NFR-005 | Submit forged owner, historical photo and card references, use stale consent and switch accounts mid-save. Reject unauthorised changes without cross-account exposure. Missing grants have a recovery path. Check diagnostics with sensitive canaries and permitted operation references. |

## 14. Edge cases

| ID | Case | Expected behaviour | Requirement IDs |
|---|---|---|---|
| EC-001 | Chosen image disappears but the make retains other media | Resolve an eligible replacement within that make. Never substitute an unrelated image by array index. | FR-007, FR-008 |
| EC-002 | Viewer cannot see any items but the maker can | Omit the collection for that viewer without changing saved data or the maker's view. | RULE-006 |
| EC-003 | Collection fills or is deleted during composition | Preserve the published project, explain which addition failed and offer a valid recovery. | FR-004 |
| EC-004 | Media becomes ineligible during export | Recheck eligibility, refresh the preview and require a usable selection before export. | FR-010, RULE-006 |
| EC-005 | Temporary network failure | Offer retry without treating missing responses as saved removals, empty collections or confirmed deletion. | NFR-003, NFR-004 |

## 15. Data / persistence impact

Keep scheduled selections and pending recovery data private in AppView. Preserve outstanding work through publication finalisation and schedule cleanup. Reconcile accepted writes before retry. Never expose failure details through public records, previews or other accounts.

The new public record needs stable identity, name, optional description, profile ordering, ordered make references, optional per-item media choices and optional cover selection with crop position. References must identify the intended source update and image through reordering. Derive thumbnails, author details and viewer-specific counts at read time. Do not persist CDN links as identity.

Plan an ADR, lexicon generation and validation, AppView projection migration, backfill, Tap and write indexing registration, consent publication and account-deletion coverage. Prove a fully populated 200-item record fits provider and encoding limits, including long identifiers, media references and maximum text. Align grapheme and UTF-8 constraints with [ADR 019](../../adr/019-text-input-lexicon-limits.md). No existing project rewrite is required.

## 16. UI / API / CLI impact

Both clients need profile summaries, owner management, current memberships, a searchable picker, historical media selection, composer selection, project links, gallery and card export. AppView needs bounded member and guest reads, owner mutations and reporting. Use the existing API envelope, cursor and access conventions. A candidate canonical path is `https://app.craftsky.social/profiles/{did}/collections/{rkey}`. Validate routing, web proxy rules, sign-in return and preview rendering. No new user-facing CLI is expected. The published project needs an owner-only recovery surface on both clients.

## 17. Security / privacy / permissions

Public repository records remain readable outside CraftSky even when an empty collection is hidden in the app or guest browsing is disabled. Do not imply secrecy or revocation of downloaded cards or third-party preview caches. For guest-restricted makers, explain that exporting a card shares its visible imagery and the QR destination may require sign-in.

Check membership and media against the authenticated maker and make history on write and against the viewer on read. Do not trust externally written references. Enforce allowances in AppView creation flows. A PDS can accept writes made outside CraftSky. Never delete externally created records to enforce a quota.

Before implementing deletion, explicitly amend the repository rule and record the narrow decision in an ADR. Only an authenticated owner's deliberate action may remove that owner's specific collection. No generic delete capability, automatic media cleanup or expanded moderation authority is implied. Account deletion remains a separate flow.

## 18. Observability

Use the [diagnostic guide](../../development/logging-error-reporting.md). Distinguish publication success from membership failures, conflicts, missing grants, indexing lag and export failures. Use bounded outcomes, timing and approved operation references. Exclude credentials, private payloads, user text, image data and share destinations. Verify serialized sinks. No new alert thresholds are agreed.

## 19. Risks

| ID | Risk | Impact | Mitigation |
|---|---|---|---|
| RISK-001 | Oversized records or stale whole-record edits | Failed saves or lost ordering | Measure worst cases before schema approval and check revisions. |
| RISK-002 | Historical image bypasses moderation | Unwanted disclosure | Apply current policy to source, make, owner and viewer at each surface. |
| RISK-003 | Stale provider grants or missing Tap filters | Rejected writes or missing galleries | Coordinate publication, grant recovery, indexing and replay checks before enablement. |
| RISK-004 | Partial multi-record operations | Confusing results or duplicate publication | Preserve per-operation outcomes and reconcile before retry. |
| RISK-005 | Broad deletion authority | Loss of maker data | Restrict the collection, owner and target and verify unrelated records survive. |

## 20. Working assumptions and confirmed details

| ID | Proposed interpretation | Impact if changed |
|---|---|---|
| ASM-001 | Prefer the current update's first eligible photo, then the most recent eligible historical photo, then a video thumbnail. A video-only collection can use that thumbnail as its automatic cover and on cards. | Changes default media selection. |
| ASM-002 | Q11 confirms unavailable retained entries count towards 200 until removed. Count text in user-perceived characters subject to the published byte contract. | Changes picker capacity or validation. |
| ASM-003 | Card choices apply to that export only. Use existing profile fallbacks for missing avatars or display names. | Persistent layouts would require additional storage. |
| ASM-004 | Q12 confirms scheduled recovery. Keep selections private until publication and recheck eligibility then. | Affects scheduled payloads and failure feedback. |

## 21. Open questions

No blocking product questions remain. Before schema approval, establish byte budgets, an encoding for portable ordering and a deterministic tie-break. Validate worst-case capacity before fixing the encoding.

## 22. Review status

The maintainer approved the original requirements for test design and subsequently accepted Q11–Q13. The amended documents include additional verification detail from DR-004–DR-007. High risk due to public data, consent, subscriptions and deletion. Implementation requires separate explicit approval. No production changes or schema publication are authorised.

## 23. Handoff to test design

Use this `01-requirements.md` for the subsequent `02-acceptance-tests.md`. Cover all requirements through AC-001–AC-020 and EC-001–EC-005. Suggested implementation phases within one launch scope follow.

1. Validate record capacity, permissions, deletion boundaries, migrations, ingestion and replay with schema, Go and Postgres tests.
2. Exercise authoring, entitlements, both reorder operations and publication recovery with API, Flutter widget and authenticated web tests.
3. Verify gallery, reporting, historical media and guest-safe navigation with integration and server-rendered web checks.
4. Verify exported images and QR scans, accessibility, native link delivery and cross-client journeys on iOS, Android and web. Separate local evidence from provider, device and deployment verification.
