# Requirements for Bluesky project cross-posting

## 1. Initial Request

Let a CraftSky author optionally share a project to Bluesky while composing it. Put the Bluesky icon beside Schedule, open a separate caption composer, prefill it from the project description when available, and attach a card that opens the exact CraftSky project.

## 2. Current Codebase Findings

- The Flutter and web project composers already have a place for the Bluesky control beside Schedule. Both distinguish new publication, edits to published posts, and actions on a saved schedule. [Flutter project composer](../../../app/lib/projects/widgets/project_composer_sheet.dart), [Web composer](../../../web-client/src/lib/features/composer/ComposerWorkspace.svelte)
- Every published project post and update has a canonical project post URL under `https://app.craftsky.social/posts/{did}/{rkey}`. The guest page already derives a title, description, and eligible media for link previews. The guest policy accounts for moderation and profile visibility. [Project update ADR](../../adr/030-project-update-identity-and-post-links.md), [Public post page](../../../web-client/src/routes/posts/[did]/[rkey]/%2Bpage.svelte), [AppView public post reads](../../../appview/internal/api/public_pages_store.go)
- AppView mediates project writes to the author's PDS. Current grants omit Bluesky post creation. Optional chat consent provides a precedent for requesting a capability from the same account while keeping ordinary CraftSky access available. [Project publication](../../../appview/internal/api/post_create.go), [OAuth scopes](../../../appview/internal/auth/scopes.go), [Optional chat consent](../../../appview/internal/auth/chat_consent.go)
- Relevant verification entry points are `just test` for AppView, `just app-test` for Flutter, and `npm test` and `npm run test:release` in `web-client/`. [Justfile](../../../justfile), [Web client checks](../../../web-client/README.md)

## 3. Clarifying Questions and Decisions

| Question | Decision |
| --- | --- |
| Where does an author compose the Bluesky post? | Inside CraftSky, using an opt-in Bluesky control beside Schedule on mobile and web. |
| When is a post eligible? | During immediate publication of a new CraftSky project post. The user excluded scheduled posts and sharing already-published CraftSky content from this release. |
| What opens from Bluesky? | The exact CraftSky post or update through its canonical HTTPS URL. Readers need to sign in to CraftSky when the owner has opted out of guest viewing. |
| What confirms a successful cross-post? | The author's PDS acknowledges creation of the Bluesky record. CraftSky shows a success status. |
| How does indexing affect the share? | CraftSky and Bluesky can index the records in their own time. AppView uses the accepted project to build the card and checks account eligibility and existing moderation restrictions before sending. |
| Does the card require image review? | A usable project cover can be included while ordinary CraftSky image review is pending. Existing restrictions on a project or cover still apply. Bluesky handles moderation on its own service. |
| What happens when only CraftSky publication succeeds? | The project stays published. CraftSky tells the author that the Bluesky post failed and ends the share attempt. |

## 4. Candidate Approaches

| Approach | Tradeoff |
| --- | --- |
| Compose in CraftSky and publish through AppView | Authors can review an editable caption and the attached card before publishing. AppView needs optional consent, publication ordering, and a result for each destination. |
| Open the Bluesky composer with prefilled text and URL | Uses Bluesky's own editing and publishing flow. Authors switch apps or tabs, and attachment and rendering of the card depend on that external flow. [Bluesky compose links](https://github.com/bluesky-social/bsky-docs/blob/main/docs/advanced-guides/intent-links.md) |

Leaflet offers a separate caption and card preview during publication, then reports Bluesky failure separately. Micro.blog shortens long text and links readers back. Grain uses its embed slot for native photos and places the gallery link in the caption. A CraftSky cross-post uses that slot for the project card. [Leaflet share options](https://github.com/hyperlink-academy/leaflet/blob/fa763a7cbe45e069d133a965bdf058c463852d74/app/%28app%29/%28identity%29/%5Bleaflet_id%5D/publish/ShareOptions.tsx#L132-L159), [Leaflet publication flow](https://github.com/hyperlink-academy/leaflet/blob/fa763a7cbe45e069d133a965bdf058c463852d74/app/%28app%29/%28identity%29/%5Bleaflet_id%5D/publish/PublishPost.tsx#L347-L403), [Micro.blog cross-posting](https://help.micro.blog/t/bluesky-cross-posting-and-mentions/1702), [Grain cross-post source](https://github.com/grainsocial/grain/blob/3d4de75b2651d200a91b0aab72e5456a7481e239/crates/grain-serve/src/read/cross_post.rs#L1-L16)

## 5. Recommended Direction

Use the in-CraftSky composer with an explicit opt-in to share the caption and project card on Bluesky. After the PDS accepts the CraftSky post, AppView builds the external card from that accepted record and applies existing account and moderation restrictions. The linked CraftSky page applies the owner's guest visibility setting. A usable cover can be included while ordinary image review is pending. The PDS acknowledgement of the Bluesky record completes the share and CraftSky shows a status message. Indexing follows independently. [Bluesky website cards](https://docs.bsky.app/docs/tutorials/creating-a-post#website-card-embeds), [CraftSky architecture](../../architecture.md)

## 6. Problem and Opportunity

Crafters can publish detailed projects in CraftSky and use Bluesky to reach the people they already follow and who follow them there. Today, sharing requires copying the project URL and composing a separate post. A dedicated caption and a clickable card let the author write for that audience and bring readers directly to the project details.

## 7. Goals

- **G-001** Give project authors a clear choice to share to Bluesky when publishing on iOS, Android, and web.
- **G-002** Give Bluesky readers a clickable preview that opens the exact project post or update.
- **G-003** Keep an accepted CraftSky publication available and tell the author if the Bluesky share fails.

## 8. Non-Goals

- **NG-001** Bluesky publication for scheduled projects, including the **Publish now** action on a saved schedule.
- **NG-002** New sharing actions for already-published CraftSky content, retroactive publication, sharing triggered by an edit, and manual or automatic retries of failed Bluesky shares.
- **NG-003** Cross-posting regular posts, replies, comments, events, and historical Instagram project imports. The Instagram boundary is a working assumption in ASM-002.
- **NG-004** Persistent auto-share preferences, alternate Bluesky identities, standalone Bluesky photo or video attachments, and enhanced Standard.site cards.
- **NG-005** Synchronising edits, deletions, replies, or engagement between the two posts.
- **NG-006** An action in CraftSky's publication feedback that opens the Bluesky post.
- **NG-007** A separate image review or positive image-clearance requirement for publishing a Bluesky card.

## 9. Users and Actors

| Actor | Need |
| --- | --- |
| Signed-in project author | Review the exact caption and card, choose whether to share, and see the result for each destination. |
| Bluesky reader | Recognise the project and open its CraftSky page from the card. Sign in to CraftSky when the owner's settings require it. |
| AppView | Verify the owner, permission, project visibility, and final result for each write. |

## 10. Current Behavior

The current project composer publishes to CraftSky. Authors can copy the resulting permalink and share it elsewhere.

## 11. Desired Behavior

The author taps the Bluesky icon, reviews or edits a prefilled caption, and confirms the share for this project. The project composer shows that Bluesky is selected before publication. After publishing, the author sees the CraftSky and Bluesky outcomes. A successful Bluesky post contains a card that opens the published CraftSky page. If the Bluesky share fails, the author sees a failure message and the project stays published.

## 12. Requirements

| ID | Type | Priority | Requirement | Rationale | Source | Acceptance criteria |
| --- | --- | --- | --- | --- | --- | --- |
| BR-001 | Business | Must | Authors can optionally announce a newly published project on Bluesky from the Flutter and web project composers. Every successful share links readers to that project post. | Help authors reach their existing audience. | Initial request and confirmed direction | AC-001, AC-005 |
| FR-001 | Functional | Must | Place an accessible Bluesky control beside Schedule in the eligible project composer. Open a separate composer for an editable caption and the attached project card preview. Start with sharing off for each new project post. Require explicit opt-in and show its selected state before publishing. Let the author remove the opt-in before publishing. | Make the external share intentional and visible. | Initial request and discovery | AC-001, AC-002 |
| FR-002 | Functional | Must | On first opening the Bluesky composer for the project, prefill from its description when present. Use up to 240 graphemes, with a complete word ending where practical, and stay within the Bluesky byte limit. Preserve the author's independent caption when they reopen the composer or edit the project description. Start with an empty caption when there is no description. Show a count and prevent an invalid caption from being shared. | Reduce duplicate writing and leave room to personalise the caption. | Initial request and discovery recommendation | AC-003, AC-004 |
| FR-003 | Functional | Must | Preview and attach a standard Bluesky website card whose URL identifies the exact newly published project post. Use a project title or a readable fallback, a short description when available, and a usable project cover thumbnail when available. Cover selection observes existing restrictions and the card's technical requirements. Support the card with title and description alone. Keep the project card attached for every cross-post. | Give readers a reliable link and useful context. | Initial request, user decision on image review, external embed lexicon | AC-005, AC-006, AC-016 |
| FR-004 | Functional | Must | Request optional permission to create Bluesky posts for the signed-in CraftSky identity when that permission is needed. Keep the caption available through same-account consent. If consent is declined or cancelled before project publication, let the author explicitly publish to CraftSky alone. | Preserve the project flow and give the author control over account access. | Discovery and granular OAuth pattern | AC-007, AC-008 |
| FR-005 | Functional | Must | After the owner's PDS accepts the CraftSky project, derive the card URL from that accepted post. Create the opted-in Bluesky post once AppView has checked the grant, account eligibility, and existing moderation restrictions. Routine indexing and image review can continue independently. Show the CraftSky outcome independently and report Bluesky success with a status message when the PDS acknowledges the create. | Use the confirmed project identity for the card and keep publication independent of routine processing. | User decisions on acknowledgement, indexing, image review, and feedback | AC-005, AC-006, AC-009, AC-016 |
| FR-006 | Functional | Must | When the initial Bluesky share fails after the project publishes, tell the author that the CraftSky project published and the Bluesky share failed. If the outcome of the write is uncertain, say that CraftSky could not confirm the Bluesky post. End the share attempt in either case. | Give the author a clear result and keep the published project available. | User decision on failures | AC-008, AC-009, AC-010, AC-011 |
| FR-007 | Functional | Should | On the same account, retain an authored Bluesky caption with a saved CraftSky project draft. Restore it for review when the draft reopens and require the author to confirm the Bluesky choice before sending. | Preserve draft work while keeping publication deliberate. | Existing project draft behavior and ASM-003 | AC-012 |
| NFR-001 | Reliability | Must | Limit each opted-in project publication request to one Bluesky create attempt, including duplicate or concurrent delivery of the original request. | Prevent duplicate Bluesky posts. | Discovery and user decision on failures | AC-010 |
| NFR-002 | Diagnostics | Must | Record bounded stage and outcome information for cross-post failures. Keep OAuth material, captions, private draft content, and other protected values out of diagnostic sinks. | Support investigation of partial failures without exporting user data through telemetry. | Logging and error-reporting guide | AC-014 |
| RULE-001 | Eligibility | Must | Offer Bluesky only for the immediate publication of a newly authored project post, including an eligible new project update. Enforce this in AppView as well as in the clients. Switching to scheduling removes the pending Bluesky selection. Scheduled publication, the saved-schedule **Publish now** action, and edits to published projects produce zero Bluesky writes. | Match the agreed release scope across entry points. | User confirmation and ASM-001/ASM-002 | AC-002, AC-013 |
| RULE-002 | Record validity | Must | Write a standard `app.bsky.feed.post` with a publication timestamp, a text field, and one `app.bsky.embed.external` card. Enforce 300 graphemes and 3,000 UTF-8 bytes for the final caption. The text may be empty when there is a card. Generate any rich-text facets from the final caption and its UTF-8 offsets. The card carries its own URL, title, description, and optional image blob up to 1,000,000 bytes. | Produce a record Bluesky can render. | Bluesky Lexicons [post](https://raw.githubusercontent.com/bluesky-social/bsky/main/lexicons/app/bsky/feed/post.json), [external embed](https://raw.githubusercontent.com/bluesky-social/bsky/main/lexicons/app/bsky/embed/external.json) | AC-004, AC-005, AC-006 |
| RULE-003 | Authority and visibility | Must | AppView verifies the same active, unsuspended owner and effective create-only permission, `repo:app.bsky.feed.post?action=create`, before the Bluesky create. Apply established moderation restrictions to the accepted project and omit a cover already subject to a moderation restriction. A pending or absent routine image review can coexist with a usable cover and an eligible share. An author who opts out of guest viewing can still explicitly share the caption and card on Bluesky. The linked CraftSky page requires sign-in under that guest setting. | Respect account eligibility, moderation, and the owner's choices for each service. | User decisions on guest visibility and image review, [AT Protocol permissions](https://atproto.com/specs/permission) | AC-006, AC-007, AC-008, AC-011, AC-016 |
| RULE-004 | Sponsorship | Must | When the CraftSky project is marked sponsored at publication, show and include a visible sponsorship disclosure in the final Bluesky caption within the text limit, including when the author enabled sponsorship after reviewing the caption. | Preserve the commercial disclosure for readers who see the post on Bluesky. | Discovery and [sponsorship ADR](../../adr/015-pattern-authorship-and-sponsored-post-disclosure.md) | AC-015 |

## 13. Acceptance Criteria

| ID | Requirement IDs | Acceptance criterion |
| --- | --- | --- |
| AC-001 | BR-001, FR-001 | On iOS, Android, and web, a new immediate project presents an accessible Bluesky control beside Schedule. Opening it shows an editor and a project card preview. The project composer reflects the author's explicit choice. Publishing with the choice off produces only the CraftSky post. |
| AC-002 | FR-001, RULE-001 | An author can remove an opted-in share and publish just to CraftSky. If the author changes from immediate publication to a schedule after opting in, the composer shows CraftSky as the destination, the schedule can be saved, and the selected share is cleared. Returning to immediate publication requires a new opt-in. |
| AC-003 | FR-002 | The first editor opening uses the full description when it fits within 240 graphemes and 3,000 UTF-8 bytes. Otherwise, it takes an excerpt within both bounds, ending at a complete word where practical. Combined characters and emoji stay intact. A missing description opens an empty editor. Reopening the editor after changing the project description preserves the independently edited caption. |
| AC-004 | FR-002, RULE-002 | The caption count updates as the author edits. A caption of 300 graphemes within 3,000 UTF-8 bytes is accepted. A caption exceeding either limit is rejected at the client and AppView boundaries. An empty caption with a valid card is accepted. Any emitted rich-text facet uses the final caption's UTF-8 byte offsets, including when an edited link follows multibyte text. |
| AC-005 | BR-001, FR-003, FR-005, RULE-002 | After PDS acceptance of an eligible CraftSky project and with a valid grant, AppView creates an `app.bsky.feed.post` with the final caption, `createdAt`, and one `app.bsky.embed.external` card carrying the canonical HTTPS URL and project metadata shown in the preview. Once indexed, that URL opens the exact post or update for a reader with access. The caption budget is independent of that URL. As soon as the PDS acknowledges the Bluesky create, CraftSky displays success for both writes as status text with no **View on Bluesky** action. |
| AC-006 | FR-003, FR-005, RULE-002, RULE-003 | An eligible project with a usable cover cross-posts with its thumbnail within the image size limit, even before the project is indexed or its image review finishes. An eligible project with a missing, unusable, or already restricted cover yields a title-and-description card. |
| AC-007 | FR-004, RULE-003 | With no create grant, the author is offered the optional create-only scope, can complete consent for the same account, and returns to the prepared caption. Declining or dismissing consent leaves a choice to publish to CraftSky alone, and exercising that choice creates zero Bluesky posts. |
| AC-008 | FR-004, FR-006, RULE-003 | A different account in the OAuth callback or a client account switch cannot acquire the original author's caption, complete that author's intent, or publish the post under the other identity. If the project has published and permission disappears before the Bluesky write, the author sees that the project published and the Bluesky share failed. |
| AC-009 | FR-005, FR-006 | A failed CraftSky publication produces zero Bluesky writes. If CraftSky succeeds and the Bluesky write fails, the project remains published and the author sees a Bluesky failure message. The share ends, with zero subsequent Bluesky attempts and no retry action. |
| AC-010 | FR-006, NFR-001 | Duplicate or concurrent delivery of the project publication request dispatches at most one Bluesky create. If the write times out without confirmation, the author sees that the Bluesky post could not be confirmed. Subsequent handling of the same request dispatches zero additional Bluesky creates. |
| AC-011 | FR-006, RULE-003 | If the owner's account is inactive or suspended, or an applicable moderation restriction bars the project before dispatch, AppView dispatches zero Bluesky writes. The author sees that the CraftSky project published and the Bluesky share failed, with a reason consistent with the policy. Published projects offer no new Bluesky share action. |
| AC-012 | FR-007 | Saving and reopening a project draft under the same account restores the authored Bluesky caption for review. Another account or unrelated draft has no access to that caption. Publishing the restored project requires explicit confirmation to include Bluesky. |
| AC-013 | RULE-001 | Scheduled create, edit, due execution, and saved-schedule **Publish now** use the existing CraftSky-only flow, even if a request includes cross-post data. Ordinary edits to published projects, regular posts, and historical Instagram imports offer no Bluesky option and produce zero Bluesky posts. |
| AC-014 | NFR-002 | Simulated permission, visibility, and provider failures yield an identifiable stage and bounded outcome. Known credential and user-content canaries are absent from serialized diagnostics. |
| AC-015 | RULE-004 | The final preview and Bluesky text visibly disclose sponsorship whenever the new project is sponsored. If sponsorship is enabled after preparing a maximum-length caption, the author can review a valid disclosed caption before sending. |
| AC-016 | FR-003, FR-005, RULE-003 | An otherwise eligible author who opts out of guest viewing can explicitly cross-post the caption and project card. The card uses the canonical HTTPS URL of the accepted project or update, and the Bluesky PDS acknowledgement triggers the success status. The full CraftSky project is unavailable to signed-out readers under the existing guest policy. A signed-in reader with access can open the exact project once indexed. |

## 14. Edge Cases

| ID | Case | Expected behavior | Requirements |
| --- | --- | --- | --- |
| EC-001 | No description or one long token | Permit a card-only share. A long token may be shortened at a whole-grapheme boundary. | FR-002, RULE-002 |
| EC-002 | Public project has no usable cover | The card still opens the exact project and uses its text metadata. | FR-003, RULE-003 |
| EC-003 | An eligible project publishes before indexing or routine image review catches up | Dispatch from the accepted record. The card's destination becomes available through normal CraftSky processing. | FR-005, RULE-003 |
| EC-004 | An older project is the basis of a new update | The new post is eligible when published immediately. Its card targets the new snapshot. | FR-003, RULE-001 |
| EC-005 | A Bluesky write times out with an unknown outcome | End the share attempt and report that the Bluesky post could not be confirmed. | FR-006, NFR-001 |

## 15. Data and Persistence Impact

- Keep the opted-in caption and publication intent private until the corresponding Bluesky post is written. Limit publication state to coordinating the initial share, preventing duplicate dispatch, and presenting the outcome. Store draft caption state with the associated draft if FR-007 is implemented.
- Public records use the existing CraftSky project record and the standard Bluesky post and external embed Lexicons. Any private persistence migration and retention details belong in the coding plan. Ordinary publication requests continue to support an absent cross-post intent.

## 16. UI, API, and CLI Impact

- Flutter and web need the Bluesky composer, selected state, consent continuation, and status feedback for each destination.
- AppView needs to accept and validate the optional share intent, coordinate the two writes, and expose the owner's cross-post outcome. AppView checks account eligibility and existing moderation restrictions on the accepted project independently of indexing.
- CLI impact is expected to be none.

## 17. Security, Privacy, and Permissions

AppView owns authorization and PDS credentials. A Bluesky write requires an authenticated, eligible owner account, a verified create grant, and an explicit opt-in for that project. Derive the card target from the accepted project's identity and apply existing moderation restrictions before dispatch. The author's explicit opt-in publishes the reviewed caption and card on Bluesky, where the record is public and subject to Bluesky's moderation. The full project on CraftSky remains subject to CraftSky's guest visibility and image policies. [CraftSky architecture](../../architecture.md), [Granular OAuth ADR](../../adr/017-granular-oauth-consent.md), [Bluesky Community Guidelines](https://bsky.social/about/support/community-guidelines)

## 18. Observability

Capture classified outcomes for validation, authorization, visibility, and provider write stages. Give the author a clear result for each destination and use the existing reporting boundaries for diagnostics and metrics. Identify any new alert threshold during implementation planning if an existing signal cannot cover it. [Logging and error-reporting guide](../../development/logging-error-reporting.md)

## 19. Risks

| ID | Risk | Impact | Mitigation |
| --- | --- | --- | --- |
| RISK-001 | Optional OAuth consent is lost or associated with a different account. | Sharing fails or uses the wrong identity. | Same-account consent and owner/grant checks at dispatch. |
| RISK-002 | Indexing and routine image review can lag behind cross-posting. | The card can briefly open an unavailable page. A later moderation decision can affect display on either service. | Check account eligibility and known moderation restrictions before dispatch. The project destination follows CraftSky's normal access and display policies. |
| RISK-003 | A Bluesky create response can be lost, and Bluesky indexes acknowledged records asynchronously. | After response loss the outcome is uncertain. An acknowledged post may take time to appear in Bluesky. | Report an unconfirmed write accurately, limit the publication request to one Bluesky create attempt, and use PDS acknowledgement as the success signal. |
| RISK-004 | A sponsored project is shared with a stale caption. | The Bluesky audience misses the disclosure. | Validate disclosure against the final project state and include it in the visible text budget. |

## 20. Assumptions

| ID | Assumption | Impact if revised |
| --- | --- | --- |
| ASM-001 | A newly authored project update qualifies as a new post even when it belongs to an existing make. The agreed exclusion covers sharing content already published on CraftSky. | Adjust eligibility and acceptance coverage for the project-update composer. |
| ASM-002 | Historical Instagram imports stay outside the initial scope, even though an import can create a new CraftSky record through the project composer. | Extend scope and define how historical publication dates and imported content are presented on Bluesky. |
| ASM-003 | The 240-grapheme prefill and caption-only draft retention are sensible first-release defaults. | Adjust prefill or draft-resume behavior without changing the core card or publication flow. |

## 21. Open Questions

None blocking. Account eligibility and existing moderation restrictions are checked for the accepted record before the Bluesky write.

## 22. Review Status

Draft dated 11 December 2026. Publication feedback, indexing, and the image-review boundary reflect the author's decisions. The [guest-link policy decision](06-implementation-review.md#guest-link-policy-decision) records the approved change on 13 December 2026. Risk is **high** because this adds OAuth authority and a second public repository write.

## 23. Handoff to Test Design

- Use `01-requirements.md` as the source for `02-acceptance-tests.md` after approval. Cover every Must requirement and include the draft-resume scenario if FR-007 is selected.
- Use Flutter and web interaction coverage for the composer, opt-in, and excluded entry points. Use AppView unit and integration coverage for caption and embed validation, owner and guest policy, write ordering, consent loss, failure reporting, and duplicate submission.
- Include an end-to-end check with an authorised test identity that confirms the rendered Bluesky card, the exact CraftSky destination, and access under both guest settings. Record that separately from local provider simulations.
