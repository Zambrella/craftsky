# Coding plan for Bluesky project cross-posting

The [13 December guest-link policy decision](06-implementation-review.md#guest-link-policy-decision)
supersedes the guest opt-out dispatch gate described in this plan.

## 1. Inputs

- [Requirements](01-requirements.md) and [acceptance test specification](02-acceptance-tests.md).
- [Document review](03-document-review.md) approved with notes. This plan addresses DR-001 through DR-003.
- AppView follows the existing [architecture](../../architecture.md), [API contract](../../superpowers/specs/2026-04-21-appview-api-architecture-design.md), [wire conventions](../../superpowers/specs/2026-04-22-api-wire-alignment-design.md), [granular OAuth ADR](../../adr/017-granular-oauth-consent.md), and [browser handoff ADR](../../adr/025-browser-consumer-handoff.md).

## 2. Implementation Strategy

Add an optional Bluesky intent to immediate project publication. Keep the CraftSky command as the authority for its own write. When that command accepts the project, the accepting invocation reserves one Bluesky attempt and builds its card from the accepted record. It checks the original owner's grant and current restrictions, then sends one create to the same PDS. The PDS receipt determines the outcome. Both clients consume it as a plain publication status.

This uses a separate dispatch boundary for the Bluesky create because the current CraftSky append service handles repository conflicts and uncertain writes with retry and readback. The approved Bluesky flow ends after the initial attempt. Routine indexing and image review run on their existing paths. A valid, unrestricted cover can reuse its same-PDS blob reference before image review completes.

## 3. Affected Areas

| Area | Existing pattern | Planned change | Requirement IDs | Acceptance and test IDs |
| --- | --- | --- | --- | --- |
| Immediate publication | Owner-scoped idempotent append and accepted post response | Optional, immutable Bluesky intent and independent result after CraftSky acceptance | BR-001, FR-005, FR-006, NFR-001, RULE-001 | AC-005, AC-009, AC-010, AC-013. AT-004, AT-006, IT-001, IT-004, IT-005, REG-001, REG-002 |
| Guest and moderation policy | Indexed guest read and a pre-index policy query for the owner editor | Check the accepted project identity and existing restrictions independently of public projection and routine review | FR-003, FR-005, FR-006, RULE-003 | AC-006, AC-011. IT-001, IT-002, IT-007 |
| Caption and card | Existing grapheme, byte, facet, and external-embed helpers | Compose and validate Bluesky-specific text, sponsorship disclosure, exact URL, and usable cover blob | FR-002, FR-003, RULE-002, RULE-004 | AC-003, AC-004, AC-005, AC-006, AC-015. AT-003, AT-008, UT-001 to UT-004, IT-006, IT-007, IT-009 |
| Consent | Server-owned OAuth and optional chat handoff precedent | Request create-only permission on explicit opt-in and resume the same account's composer | FR-004, FR-006, RULE-003 | AC-007, AC-008. AT-005, IT-003, MAN-002 |
| Flutter and web interaction | Account-bound project composers, draft recovery, and accepted publication feedback | Add the Bluesky control and editor, freeze the selection with the request, and consume the status in the project flow | BR-001, FR-001 to FR-007, RULE-001, RULE-004 | AC-001 to AC-005, AC-007 to AC-013, AC-015. AT-001 to AT-008, REG-001, REG-002, MAN-001, MAN-002 |
| Diagnostics | Source classification and serialized sink tests | Report bounded cross-post stage and result with private payload handling | NFR-002 | AC-014. IT-008 |

## 4. Files and Modules

New filenames are proposed. Work stays in the existing post, auth, and composer modules.

| Path or module | Work | Purpose | Requirement IDs | Test IDs |
| --- | --- | --- | --- | --- |
| AppView [post request](../../../appview/internal/api/post_request.go), [post create](../../../appview/internal/api/post_create.go), [post route wiring](../../../appview/internal/routes/routes_scheduled_post.go), and [PDS dependency wiring](../../../appview/internal/app/deps_pds.go) | Extend, plus a narrow post cross-share service | Decode and validate intent, reserve on acceptance, dispatch after the primary fence, and combine the results | FR-005, FR-006, NFR-001, RULE-001 | IT-001, IT-004, IT-005, IT-006, REG-001, REG-002 |
| [Migrations](../../../appview/migrations), [SQL queries](../../../appview/queries), [command store](../../../appview/internal/pdscommands/store.go), and [command retention](../../../appview/internal/pdscommands/retention.go) | Add a small private receipt table and SQL queries | Keep a single reservation and the bounded outcome with the primary command's lifecycle | FR-005, FR-006, NFR-001 | IT-004, IT-005 |
| [Guest predicates](../../../appview/internal/api/public_pages_store.go), [pre-index policy precedent](../../../appview/internal/api/post_edit_eligibility.go), [post URL parser](../../../appview/internal/postutil/project_links.go), and [external embed builder](../../../appview/internal/postrecord/external.go) | Reuse and add a post-scoped policy and card builder | Apply existing restrictions and construct the standard Bluesky payload from the accepted record | FR-002, FR-003, RULE-002, RULE-003, RULE-004 | UT-001 to UT-004, IT-001, IT-002, IT-006, IT-007, IT-009 |
| AppView [optional OAuth scopes](../../../appview/internal/auth/scopes.go), [chat consent precedent](../../../appview/internal/auth/chat_consent.go), [OAuth flow](../../../appview/internal/auth/oauth_flow.go), [handoff](../../../appview/internal/auth/handoff.go), capability coordination, and [route policies](../../../appview/internal/routes) | Extend with the Bluesky purpose and two purpose-specific routes | Request and verify the optional grant through the existing handoff and owner/session fences | FR-004, RULE-003 | AT-005, IT-003, MAN-002 |
| Flutter [project composer](../../../app/lib/projects/widgets/project_composer_sheet.dart), [metadata controls](../../../app/lib/feed/widgets/composer_metadata_controls.dart), [create provider](../../../app/lib/feed/providers/create_post_provider.dart), [post repository](../../../app/lib/feed/data/api_post_repository.dart), and [API client](../../../app/lib/feed/data/post_api_client.dart) | Extend | Keep project-owned composition and carry the optional create intent and result through the existing publication path | BR-001, FR-001 to FR-006, RULE-001, RULE-002, RULE-004 | AT-001 to AT-006, AT-008, UT-001, UT-002, UT-004, REG-001, REG-002 |
| Flutter [pending handoff](../../../app/lib/auth/models/pending_handoff.dart), [session registry](../../../app/lib/auth/models/session_registry.dart), [completion page](../../../app/lib/auth/pages/auth_complete_page.dart), and [project draft snapshot](../../../app/lib/projects/composer/project_draft_snapshot_adapter.dart) | Extend | Resume the prepared composer for the same owner after consent and persist the optional caption with a saved draft | FR-004, FR-007, RULE-003 | AT-005, AT-007, MAN-002 |
| Web [composer workspace](../../../web-client/src/lib/features/composer/ComposerWorkspace.svelte), [payload model](../../../web-client/src/lib/features/composer/model.ts), [publication](../../../web-client/src/lib/features/composer/publication.ts), and [draft store](../../../web-client/src/lib/features/drafts/store.ts) | Extend | Add the editor, freeze the optional intent with the existing idempotent write, and show the accepted result | BR-001, FR-001 to FR-003, FR-005 to FR-007, RULE-001, RULE-002, RULE-004 | AT-001 to AT-004, AT-006 to AT-008, UT-001, UT-002, UT-004, REG-001, REG-002 |
| Web [auth start](../../../web-client/src/routes/api/auth/start/%2Bserver.ts), [browser complete](../../../web-client/src/routes/auth/browser/complete/%2Bserver.ts), [browser confirm](../../../web-client/src/routes/auth/browser/confirm/%2Bserver.ts), and [session handling](../../../web-client/src/lib/server/auth/session.ts) | Extend | Carry a same-owner, purpose-bound composer return through existing browser OAuth controls | FR-004, RULE-003 | AT-005, IT-003, MAN-002 |

## 5. Services, Interfaces, and Data Flow

### Client request and result

Extend `POST /v1/posts` with optional `blueskyCrossPost` containing the final `text` and optional `facets`. A present object is the author's opt-in, and an empty `text` is valid when the card is included. The clients freeze the object with the existing `Idempotency-Key` and primary project payload. AppView owns the card URL, title, description, thumbnail, collection, repo DID, and timestamp.

Validate the nested object at request entry. Accept it for a new immediate first-party project post, including a new update. An unsupported combination sent to the immediate endpoint is a validation error. Scheduled create, edit, and publish paths continue to use their own request schemas, so input on those paths has no Bluesky effect. The normal edit, schedule, and Instagram import publish flows continue to follow their existing contracts.

The accepted primary response keeps its top-level project post representation. Add optional `blueskyCrossPost: {status, reason?}` to the create response only. `status` is `posted`, `failed`, or `unconfirmed`. A bounded reason can distinguish missing permission, a restriction, or provider rejection. Both clients map status and reason to local copy. A declined authorization prompt precedes publication and is handled in the composer. A lost grant at dispatch becomes a failed optional result on the accepted CraftSky response.

### Accepted write and one-attempt dispatch

1. Use the normal append command and include the validated opt-in in its immutable request and fingerprint. Keep the separate caption outside the CraftSky PDS record and public read DTOs.
2. In the existing `FinalizeAccepted` transaction, reserve a receipt for the opted-in command. Key it by the accepted `pds_commands.id`. Capture the accepted record and reservation identity for the invocation that finishes the transaction. Record only the reservation token, attempt deadline, bounded status, and optional reason in the receipt. Keep the already frozen request in its existing private store under standard retention.
3. Dispatch only from the invocation whose reservation committed with the primary acceptance, after the primary effect fence has unwound. The server can confirm the original CraftSky command through its existing protocol before this step. Once a Bluesky reservation exists, duplicate requests observe its status and have no authority to dispatch. Use the existing bounded PDS effect timeout, constrained by the remaining request budget.
4. Use `WithCapabilityEffect` with the current owner/session, owner generation, and the create-only scope. Check owner and post restrictions at this boundary, including changed visibility after preparation. Reuse existing owner and post fences where they serialize these decisions. Finish the policy transaction before PDS I/O. Construct a purpose-bound PDS client whose only write for this feature is creation of the prepared Bluesky record. A protocol nonce challenge that rejects a request before processing is part of authentication. A sent write with an unclear result ends the attempt.
5. A valid create receipt for the expected owner and collection sets `posted`. A definite rejection, invalid authority, or project restriction sets `failed`. A lost response or unusable receipt after dispatch sets `unconfirmed`. Finalize with a short bounded context that permits saving the result if the client disconnects, subject to the existing owner fence. Follow the [one-attempt receipt pattern](../../../appview/internal/chat/operations.go) for local state and typed failure classification.
6. The initial request returns the normal CraftSky 201 with the optional result even when Bluesky fails. A concurrent request observing an active reservation can use the existing command confirmation 202 and same-key continuation. That continuation only reads the Bluesky receipt. A reservation whose deadline expires is terminal `unconfirmed` and grants no new send authority, including after an AppView restart. A terminal primary command without the reserved outcome is reported as unconfirmed for the requested share.

Implement a small forward and reverse migration. The receipt foreign key cascades with primary-command compaction and owner removal. The existing PDS command tombstone keeps an old key from becoming a fresh operation after retention. Use SQL queries with the repository's sqlc conventions and verify the retention and owner-purge path. A reservation or its outcome adds no second copy of the caption, thumbnail bytes, bearer, or provider response to storage.

### Guest rules and exact card

- Use the accepted DID and `social.craftsky.feed.post` record key. Add a canonical URL builder beside `CanonicalPostTarget` and round-trip the result through the existing parser. A new update uses its own key. The card always targets `https://app.craftsky.social/posts/{did}/{rkey}`.
- Evaluate the existing guest owner predicate and effective post moderation against the accepted DID and URI using a bound candidate row, following `CheckPostEditAllowed` for that query shape. Use the guest rule set for active membership, suspension, opt-out, and effective warn/hide/takedown, including negation and expiry. Preserve the documented guest default for an unknown preference. A policy read failure ends the Bluesky attempt. The public post lookup and the positive image-clearance predicate belong to CraftSky's serving path.
- Reuse an ordinary project image blob from the same owner's accepted record as the cover when its reference, MIME type, and positive size satisfy the external card contract and size is at most 1,000,000 bytes. Read any already-known restriction using applicable subject or blob evidence. Pending or absent routine review has no effect on selection. An oversized, unusable, missing, or already restricted cover yields a text-only link card. Reusing the accepted blob keeps the first release free of an additional image upload or resize path.
- Use the accepted project title or readable public title fallback and a short, grapheme-safe excerpt of the accepted project description for card metadata. Build the external embed through the existing generated Bluesky types and external-embed helper. AppView stamps `createdAt` when dispatching. The canonical URL is carried by the card and consumes none of the caption budget.
- Reuse the existing UTF-8 and grapheme limit helpers on each surface. The initial seed is bounded by 240 graphemes and 3,000 bytes with whole words where practical. Final text is bounded by 300 graphemes and 3,000 bytes. Generate the supported rich-text facets from the final text and validate byte ranges and feature values in AppView. Reuse existing directed-interaction checks for any resolved mentions.
- For a sponsored project, reserve room for a visible disclosure at the start of the final caption. Show the same text in the preview and count it against both limits. Use a shared, server-verifiable disclosure format across clients, with a proposed initial label of **Sponsored**. Revalidate against the accepted project's sponsorship flag and generate facets from the caption after applying the disclosure. A stale sponsorship preview requires review before publication.

### Optional OAuth

- Add authenticated `GET /v1/projects/bluesky/status` for the current lease, returning `{authorized}`, and `POST /v1/projects/bluesky/authorization` for the existing native or browser handoff modes, returning `{authUrl}`. Register route policy, inventory, and diagnostic entries. Missing optional authority is a capability state for a valid CraftSky account.
- Advertise `repo:app.bsky.feed.post?action=create` in consumer OAuth metadata. Request it only for the explicit Bluesky consent purpose. Split metadata advertisement from the existing routine login and registration request scope builder. Preserve base scope requirements and still-effective optional grants when replacing a same-account session, including when the user subsequently grants chat access. Update the shared scope definition used by `scripts/oauth-permissions-check` for release verification.
- Introduce a dedicated purpose for the same-owner handoff. Reuse server-side PAR, state, issuer and origin checks, device-bound native exchange, and browser confirmation. Extend stored purpose constraints and callback/receipt validation to bind the initiating DID, owner generation, auth epoch, parent session, child-token hash, device, and approved return. Confirm source authority and the effective returned grant before activating a replacement session.
- Confirming consent restores the prepared composer. The author still presses Publish. Refusal, cancellation, missing returned authority, or subject mismatch preserves a valid ordinary session and supports the explicit CraftSky-only choice. Keep the draft out of the OAuth parameters and provider error messages. Use the purpose-bound return markers and existing native/Worker trust checks. Recheck the effective grant at dispatch in case it changed after confirmation.

## 6. State, Providers, Controllers, and DI

### Flutter

- Keep the text controller, unseeded/edited caption, selection, and consent continuation on `ProjectComposerSheet` under the current account lease and composer identity. Use a local editor component rather than a cross-account provider for caption data.
- Reuse `postApiClientProvider` and the auth controller's existing account/session dependencies for capability lookup and the handoff. Extend the native pending handoff variant and completion route with a purpose-bound project draft checkpoint. Approved same-owner handoff can rotate the active lease. Restore under the new confirmed lease and keep the existing mismatched-lease dismissal guard.
- Flow the optional DTO through `createPostProvider` and the post repository/API client. Keep the provider's existing accepted `Post` and feed/profile overlay behavior. Carry a typed, create-only outcome from the API adapter to the project submit listener, through the same guarded operation. Avoid adding it to the shared post model or exposing it in other read surfaces.
- Reuse `ProjectDraftSnapshotAdapter` and `DraftManifestCodec` for the owner-scoped caption field. This plan includes FR-007 as a small extension to the existing draft snapshot. Ordinary draft reopen restores the caption with sharing off. The separate purpose-bound consent checkpoint restores the prepared selection only for a confirmed same-owner grant.

### Web

- Own the caption and selected state in `ComposerWorkspace.svelte`. Use the existing text limiter and facet builder on the final caption. Include the cross-post object in the immediate project body before `freezeWrite`. Keep the ordinary saved draft separate from the frozen request. The optional caption follows the existing account-scoped IndexedDB draft format and opens for review with sharing off.
- Checkpoint the prepared editor before sending the browser to provider consent. Return through the existing Worker start/complete/confirm routes and a validated `/compose?draft=…` destination. Bind one-time continuation to the same owner and composer snapshot. Extend the purpose-specific error return so denial or dismissal brings the author back to that composer.
- The existing publication adapter accepts the primary post and keeps its overlay and navigation. Decode the optional bounded outcome alongside it and have the workspace emit one publication message. A terminal Bluesky outcome never becomes the generic project-command retry path.

## 7. UI, Routes, and User-Facing Surfaces

- Add the bundled Bluesky mark immediately beside Schedule in the project metadata row on both platforms. Expose an accessible name and selected state. Gate the control on immediate, new project creation independently of schedule or subscription access. Normal project media eligibility, including existing immediate video support, remains governed by the project composer.
- Open a separate caption editor with a live count, visible disclosure when sponsored, and preview of the project card. Seed the editable text on first open. Preserve an intentionally empty caption and subsequent user edits. The preview can use draft metadata and a cover before the final record key is available.
- Confirming a valid caption sets the destination for this project. With a missing grant, follow the consent flow and return to the prepared editor. Removing the destination or selecting a schedule clears the opt-in. Returning to immediate publication requires a fresh selection. Existing project edits, historical import, and saved-schedule **Publish now** have their own paths.
- Freeze and forward the intent in each eligible immediate submission branch in Flutter, including both prepared and newly uploaded video branches. In web keep schedule and edit payload builders independent of the immediate create body.
- Report separate outcomes as plain status. CraftSky success follows the accepted primary response. Acknowledged Bluesky creation displays success text. A definite failure displays CraftSky success and Bluesky failure. A lost write response displays that the Bluesky post could not be confirmed. The project page remains the publication destination.

## 8. Error, Loading, Empty, and Edge States

| State | Handling | Requirement IDs | Test IDs |
| --- | --- | --- | --- |
| Empty or edited caption | An empty caption keeps its valid attached card. Errors and the count refer to final Bluesky text independently of CraftSky project validation. | FR-002, FR-003, RULE-002 | AT-003, UT-001, IT-006 |
| Fresh image during routine review | Reuse an accepted usable cover reference. Missing, oversized, unusable, or already restricted cover falls back to title and description for an otherwise eligible project. | FR-003, RULE-003 | IT-001, IT-007 |
| Project opt-out or moderation restriction | End the optional share with a bounded reason and zero Bluesky creates. Keep the confirmed project outcome. | FR-006, RULE-003 | AT-006, IT-002 |
| Consent declined or account changed | Offer explicit CraftSky-only publish on refusal. Reject a mismatched continuation and keep the original checkpoint private to its owner. | FR-004, RULE-003 | AT-005, IT-003 |
| CraftSky rejected or awaiting confirmation | Use the existing primary failure or confirmation path. Bluesky becomes actionable only on authoritative CraftSky acceptance. | FR-005, FR-006 | IT-004, IT-005 |
| Definite failure or missing acknowledgement | End the Bluesky attempt, record the bounded outcome, and display its status beside CraftSky success. Duplicate delivery observes the original receipt. | FR-006, NFR-001 | AT-006, IT-004, IT-005 |
| Sponsorship changes after preview | Recompose the displayed disclosure and revalidate before author confirmation. Reject an inconsistent outbound sponsored payload. | RULE-004 | AT-008, UT-004, IT-009 |

## 9. Test Implementation Plan

| Order | Tests | Target and fixture | First expected failure |
| --- | --- | --- | --- |
| 1 | IT-004 | Extend the [AppView post-create command fixture](../../../appview/internal/api/post_create_commands_test.go). Accept CraftSky, return an explicit Bluesky rejection, and repeat the same operation. Add a primary rejection control. | The accepted response has no distinct Bluesky outcome and the optional dispatch contract is absent. |
| 2 | IT-001, IT-002, IT-005, IT-007 | Use the real local database and recording PDS. Hold public projection and routine image review back. Exercise known restrictions, approved MIME and size, duplicate delivery across process instances, timeout after submit, and pre-write nonce challenge. Assert provider create count and receipt state. | The create pipeline has no purpose-specific card, policy boundary, or persisted one-attempt receipt. |
| 3 | UT-001, UT-002, UT-003, UT-004, IT-006, IT-009 | Use shared Unicode boundary fixtures on each surface, record payload assertions in AppView, and the current external-embed and publication suites. | The Bluesky caption limits, final offsets, canonical card, and sponsored-capture checks are absent. |
| 4 | AT-005, IT-003, MAN-002 | Extend [OAuth consent fixtures](../../../appview/internal/auth/chat_consent_integration_test.go), browser auth, and Flutter handoff/lease fixtures with same-DID approval, decline, cancellation, mismatch, and post-acceptance grant loss. Plan real handoff and spoken checks separately. | There is no Bluesky purpose, effective-grant status, or owner-bound return to the prepared composer. |
| 5 | AT-001, AT-002, AT-003, AT-004, AT-006, AT-007, AT-008, REG-001, REG-002 | Extend Flutter project composer, metadata, submission, and feedback widgets and the equivalent web authenticated composer, publishing, and project-linking suites. Exercise schedule and historical import exclusion at AppView as well. | The composers expose no Bluesky control, independent caption, draft restoration, or two-destination result. |
| 6 | IT-008, MAN-001 | Capture serialized backend sinks with protected-value canaries. Separately use an authorised test identity for the actual Bluesky card and signed-out CraftSky link once both services index. | Cross-post diagnostic classification and provider evidence are absent. |

Run the first focused AppView suite with the worktree dev stack running using `./scripts/appview-test focused ./internal/api -run TestCreateProjectBlueskyRejection`. That test name is proposed. Then use `./scripts/appview-test focused ./internal/api ./internal/auth ./internal/pdscommands ./internal/routes ./internal/scheduledposts` and `just test`. Run `just app-test test/projects/widgets` and the focused auth and scheduling suites in Flutter. Run the web Vitest and authenticated Playwright suites, then `npm run test:release` from `web-client/`. Use the existing Flutter device journey on iOS and Android for the relevant fixture check, and record MAN-001 and MAN-002 separately from automated results.

## 10. Sequencing and Guardrails

- Start with IT-004 and a fake Bluesky rejection. Establish primary acceptance and the independent failure outcome before wiring real OAuth or either client.
- Land the receipt, owner fence, policy check, and one-attempt transport together. Verify concurrent submissions, restart after reservation, and failure after dispatch before making the optional capability available to clients.
- Implement the accepted-record card and Unicode/sponsorship validator, then the same-account optional handoff. Reuse the existing primary publication and scheduling flows from both clients.
- Test route inventory, OAuth metadata verification, purpose-specific callback and handoff, owner purge, and receipt compaction. Use `python3 -m unittest discover -s scripts -p test_oauth_permissions_check.py` for the existing scope verifier fixtures. Keep client credentials and PDS OAuth entirely within their current architecture boundaries.
- Follow the [diagnostic guide](../../development/logging-error-reporting.md). Emit a bounded outcome and stage from the AppView owner of each failure. Preserve the original typed cause in the private diagnostic path. Use canaries to verify that caption and draft text, OAuth tokens, provider prose, and user-specific card inputs stay out of serialized sinks. A client receiving an expected terminal result displays localized copy.
- Release scope covers newly authored immediate project posts and updates. Scheduled publication, sharing existing content, alternate accounts, automatic Bluesky retries, enhanced Standard.site embeds, remote post-management actions, and extra image review are outside this design. Public CraftSky records keep their current schema. Bluesky uses the standard post and external embed records.

## 11. Risks and Open Questions

| ID | Type | Issue | Resolution |
| --- | --- | --- | --- |
| CPQ-001 | Non-blocking | The existing guest API reads serving projections and enforces positive image clearance as part of that read. | Prove the accepted-identity policy query with projection absent in IT-001 and a distinct known restriction in IT-002. Routine review and ordinary indexing stay off the dispatch path. |
| CPQ-002 | Non-blocking | A process can disappear after the durable reservation and before or during PDS dispatch. | Expire to `unconfirmed` with the original send authority consumed. Include both crash windows in IT-005 and retain the primary result. |
| CPQ-003 | Non-blocking | Provider-specific consent behavior and card rendering require approved live evidence. | Local fixtures validate protocol, grant, and record construction. Run MAN-001 and MAN-002 in an approved environment using the same test identity before claiming live verification. |
| CPQ-004 | Non-blocking | Large original project covers can exceed the external card's thumbnail budget. | Reuse a supported accepted blob within the limit and use a text-only card otherwise. Review a thumbnail derivative later if this materially affects coverage. |

## 12. Handoff to TDD Builder

- Review this coding plan against the 13 Must requirements and the plan's inclusion of the optional saved-draft caption. Begin `05-implementation-plan.md` when the coding plan is approved.
- Start with IT-004 in the AppView post-create command suite. Run `./scripts/appview-test focused ./internal/api -run TestCreateProjectBlueskyRejection` after starting the worktree stack.
- Carry DR-001 and DR-002 into the first AppView integration slice, then verify DR-003 through both client handoffs. Use the approved TDD workflow for code changes, test results, and later implementation review.
