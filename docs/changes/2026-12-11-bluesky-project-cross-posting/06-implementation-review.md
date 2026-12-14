# Implementation review for Bluesky project cross-posting

## Verdict

**Approved with notes.** Codex reviewed the implementation on 2026-12-12
against the approved requirements, acceptance tests, coding plan, and initial
evidence. The correction pass addressed each finding. Risk remains high because
the feature adds optional repository-write authority and an independent public
write.

## Findings and corrections

| ID | Severity | Finding | Correction |
| --- | --- | --- | --- |
| IR-001 | Important | A delayed native OAuth callback could consume a different project checkpoint from the same active session. Publishing another draft could clear the pending checkpoint. FR-004, AC-007, AC-008. | AppView returns an opaque attempt ID. Flutter matches it to the checkpoint before confirming or activating a handoff. Cancellation is draft-scoped. |
| IR-002 | Important | A native app restart could confirm a staged handoff through session bootstrap without the callback page that restores the composer. FR-004, AC-007. | The shared confirmation path restores the exact checkpoint, including during recovery without a callback page. |
| IR-003 | Important | A composer could turn a malformed literal URL into a facet that AppView rejects with the whole publish request. FR-002, RULE-002, AC-004. | Both clients keep malformed URLs as caption text and emit link facets only for valid targets. Byte ranges still use the original caption. |
| IR-004 | Important | Web previews showed the first CraftSky image when known size or type made it unusable in the Bluesky card. FR-003, AC-006. | The preview applies the external card limits to the prepared cover. The project retains its original image. |
| IR-005 | Important | AppView returned bounded grant and visibility failures without recording those stages in its protected diagnostics. NFR-002, AC-014, IT-008. | Expected-failure logs now identify the permission or visibility stage and bounded reason. The serialized logs and issue tests retain protected-value canaries only in test inputs. |
| IR-006 | Important | The post-deployment scope verifier treated a pre-feature release as invalid because its source lacked the new scope definition. | The verifier derives the exact metadata scope set from the release source. Fixtures cover both release generations. |
| IR-007 | Important | A revoked Bluesky callback could retain a quarantined provider credential, and rolling down the feature migration cascaded away the cleanup data. | Revocation processes the new purpose. Rollback retains quarantined credentials for the older cleanup worker. |
| IR-008 | Important | Flutter could resolve publication ownership after an awaited facet lookup, and its failure message dropped the AppView permission and visibility reasons. FR-006, RULE-003, AC-008, AC-011. | Flutter holds the original publishing lease across asynchronous work and displays the bounded failure reasons. |

## Traceability and test evidence

The initial automated evidence is recorded in the [implementation plan](05-implementation-plan.md).
The review traced the client consent handoffs, captions, previews, AppView write
order, receipt retention, diagnostics, and release verification. The primary
acceptance stays durable through Bluesky failure. The receipt limits dispatch
to the accepting request and supports an unconfirmed result after timeout.

Review verification also sends the Bluesky request body to a recording
transport that drops the acknowledgement. The subsequent request reads a
durable unconfirmed outcome with the upstream attempt count still at one.

- AppView passed the focused publication and protected diagnostic checks and the full auth, routes, and app suites under the Go race detector with local PostgreSQL 16. All 12 release-verifier fixtures passed.
- Flutter passed 190 focused tests covering consent restart, stale callbacks, route and account boundaries, caption facets, scheduling, and publication feedback. Static analysis and the iPhone simulator hot reload passed.
- Web passed all 738 Vitest tests, 11 focused Playwright cases on each of Vite and Workerd, lint, type checking, and the production build.

## Remaining validation

Live provider consent, a rendered Bluesky card, its signed-out CraftSky
destination, and assistive-technology navigation remain the MAN-001 and
MAN-002 checks. The provider and callback fixtures use synthetic credentials.

## UI polish

The corrections address behavior and test coverage. A separate styling pass is
optional.

## Guest-link policy decision

On 13 December 2026, the author approved Bluesky sharing for projects whose
CraftSky destination requires sign-in under the owner's guest opt-out. This
decision supersedes the guest opt-out dispatch gate in the
[document review](03-document-review.md) and [coding plan](04-coding-plan.md).

The author's explicit opt-in shares the reviewed caption and project card on
Bluesky. The card uses the canonical URL of the accepted project or update.
CraftSky still applies its own access policy at that URL, so the owner's guest
opt-out keeps the full project unavailable while signed out. Active account and
moderation eligibility still apply to the share. An already restricted cover is
omitted. The PDS acknowledgement confirms Bluesky success, with at most one
create attempt and no retry after a failed or unconfirmed result.

[AC-016](01-requirements.md#13-acceptance-criteria) and
[IT-010](02-acceptance-tests.md#5-integration-test-cases) cover the approved
guest opt-out case. IT-002 continues to cover account and project restrictions.

The cross-post regression failed under the previous gate and passed after the
policy change. AppView's focused cross-posting and public visibility suites
passed with local PostgreSQL and a synthetic PDS. After rebuilding local AppView,
the original project's signed-out route returned HTTP 403 with sign-in required
both directly and through the local web server.
