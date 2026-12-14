# Document review for Bluesky project cross-posting

The [13 December guest-link policy decision](06-implementation-review.md#guest-link-policy-decision)
supersedes the guest opt-out dispatch gate described in this review.

## Verdict

**Status** Approved with notes  
**Reviewer** Codex  
**Date** 11 December 2026  
**Risk level** High

## Summary

The [requirements](01-requirements.md) and [acceptance test specification](02-acceptance-tests.md) are ready for coding planning. They reflect the author's decisions and cover all 13 Must requirements and all 15 acceptance criteria. The scope is opt-in sharing from a newly authored project post published immediately, including a new update to an existing make. The author sees success as status text on PDS acknowledgement. Failure ends the share attempt. Public indexing and routine image review follow independently.

## Findings

| ID | Severity | Area | Finding | References | Required action |
| --- | --- | --- | --- | --- | --- |
| DR-001 | Important | Guest and moderation checks before indexing | The current guest page reads the indexed post and applies CraftSky's image-safety policy. The author removed the proposed image-clearance gate from Bluesky cross-posting. The accepted project's identity is available before its public page. | FR-003, FR-005, RULE-003, AC-006, AC-011, IT-001, IT-002, IT-007, GAP-002. [Guest post lookup](../../../appview/internal/api/public_pages_store.go), [Image safety projector](../../../appview/internal/index/image_safety_post.go) | In the coding plan, identify how AppView applies guest opt-outs and known moderation restrictions to the accepted identity before the public projection. Distinguish an existing restriction from a public page still unavailable due to indexing or routine review. Verify the fresh-image path, the text-only fallback for a restricted cover, and zero shares for a restricted project. |
| DR-002 | Important | Single create attempt | The generic append command retries known repository conflicts and reads the record back after dispatch. A Bluesky share has a different contract. The original request can produce at most one potentially mutating create, and the acknowledgement is the success signal. The transport can also respond with a DPoP nonce challenge before processing a write. | FR-005, FR-006, NFR-001, AC-010, IT-004, IT-005. [Append dispatch and readback](../../../appview/internal/pdscommands/append_command_service.go), [OAuth write-fault fixture](../../../appview/internal/auth/chat_oauth_integration_test.go) | In the coding plan, identify how AppView claims the attempt after CraftSky acceptance and preserves the one-create limit across concurrent delivery and restart. Account for definite rejection, an acknowledgement, and a lost response. Count potentially mutating creates at the transport. Exercise the pre-write nonce challenge separately from an unconfirmed create. |
| DR-003 | Suggestion | Consent continuation | FR-004 describes requesting permission when needed. AT-005 verifies the prepared caption returns. The agreed flow also gives the author time to prepare the caption, requests a missing grant when they confirm the Bluesky choice, and leaves the final publish action with the author. | FR-001, FR-004, RULE-003, AC-007, AC-008, AT-005, IT-003. [Same-owner consent precedent](../../../appview/internal/auth/chat_consent.go), [Optional capability check](../../../appview/internal/auth/session_coordinator.go) | Make the consent trigger and resulting composer state explicit in the coding plan for both clients. Verify zero project writes during consent, retention of the selected share on same-account approval, and an explicit CraftSky-only publish choice after refusal or dismissal. |

DR-001 and DR-002 are planning obligations. Their solutions and verification belong in the coding plan. The reviewed documents provide enough direction to design them.

## Traceability Review

- **Planning to requirements.** The requirements preserve the composer control beside Schedule, editable prefill, exact project card, same-account optional consent, and use of PDS acknowledgement. The release boundary excludes schedules, including the saved-schedule **Publish now** action, and new share actions for published posts. Historical Instagram imports remain an explicit scope assumption. Draft caption retention remains a Should.
- **Requirements to criteria.** The 13 Must requirements and one Should all map to acceptance criteria. Each of the 15 criteria refers back to valid requirement IDs.
- **Criteria to tests.** All 15 criteria map to one or more of the 25 planned acceptance, unit, integration, regression, and manual tests. The test IDs and requirement coverage matrix agree.

## Coverage Review

- **Must coverage.** AT-001 through AT-006 and AT-008 cover the Flutter and web author flows. AppView integration tests check guest and OAuth decisions before dispatch, record validity, independent indexing, no repeat after rejection or response loss, and serialized diagnostic protection. REG-001 and REG-002 exercise the excluded entry points.
- **Coverage to strengthen in planning.** Use the actual pre-index guest and moderation path in IT-001 and add a duplicate delivery against a fresh service instance for IT-005. Connect the consent assertions in DR-003 to the shared contract for both clients.
- **Live checks.** MAN-001 covers the rendered Bluesky card and exact signed-out CraftSky destination. MAN-002 covers the external consent return and spoken navigation. The current evidence is source and test-design review. Those live checks remain planned.

## Risk and Approval Review

- Risk is high because the feature adds optional repository-write authority and an independently public write. The accepted CraftSky project is preserved on Bluesky failure. The same-account grant, current policy eligibility, and at-most-one create limit bound the second write.
- The author has confirmed the product direction and requested this review. This verdict covers readiness for coding planning. The coding plan needs review before implementation, including the decisions in DR-001 and DR-002 and the distinction between fixture and real provider verification.

## Coding Plan Readiness

- **Ready for coding planning** Yes.
- **Recommended first step** Trace how AppView checks guest opt-outs and known moderation restrictions from the accepted project identity before public indexing. Define the accepted-project handoff and one-create boundary in the same plan.
- **Recommended first failing implementation test** IT-004, the rejected Bluesky create after successful CraftSky publication. Verify the project stays readable, CraftSky reports Bluesky failure, and the original operation sends zero later Bluesky creates. Follow with IT-001, IT-002, IT-005, and IT-003 before the paired client journeys.
- **Blocking issues** None for coding planning.

## Notes for the Coding Plan

- Build the final card from the PDS-confirmed project's canonical identity. A client preview can show project metadata before the accepted record identifies the final URL.
- Keep consent associated with the active owner's session and device. Verify effective authority again at dispatch. Enter the existing optional capability effect boundary outside the CraftSky publication fence so that the second write follows completed CraftSky acceptance. [CraftSky acceptance finalization](../../../appview/internal/api/post_create.go), [Capability effect fence](../../../appview/internal/auth/session_coordinator.go)
- Assert the canonical URL at the recording PDS boundary. In local tests, resolve the corresponding guest route against the fixture environment. MAN-001 is the provider and public-destination check for an approved test identity and environment.
- Carry diagnostics forward as a bounded outcome and stage, with protected-value canaries in any sink the feature uses. [Logging and error-reporting guide](../../development/logging-error-reporting.md)
