# Document review — Collections

## Verdict

**Approved with notes** · High risk · 24 December 2026 · Codex

## Summary

The first review identified three decisions affecting validation, persistence and visibility. The maintainer accepted all three recommendations. This repeat review checks the amended [requirements](01-requirements.md) and [acceptance specification](02-acceptance-tests.md). The documents are ready for coding planning. Implementation still needs separate approval.

## Findings and resolution

| ID | Original concern | Resolution checked in the revised documents | Status |
|---|---|---|---|
| DR-001 | Whole-record validation could drop a saved unavailable entry or prevent unrelated edits. | Q11, FR-013, RULE-002 and AC-008 distinguish retention from addition. AT-024 and IT-017 cover mixed edits, removal, invalid substitution and stale restoration. | Closed |
| DR-002 | Schedule cleanup could erase failed additions before the owner learns of them. | Q12, FR-004, AC-004 and §15 require private recovery on the published project. AT-025 and IT-018 exercise restarts, a second device, all-target failure and retry without republication. | Closed |
| DR-003 | External writes could leave visibility dependent on subscription history after rebuild. | Q13, RULE-004 and AC-009 apply a per-DID creation limit in CraftSky. AT-026 and IT-019 compare external creation and downgrade after rebuild. | Closed |
| DR-004 | A pending export might cross accounts or disclose imagery without explaining guest restrictions. | FR-010, AC-012, AT-027 and IT-021 check the explanation and prevent stale file delivery. AT-017 separately covers lost image eligibility. | Closed |
| DR-005 | A photo-only picker could silently exclude videos. | AC-015 and AT-028 cover video-only and media-free variants across three entry points, including the 200th and 201st attempts. | Closed |
| DR-006 | Capacity and tied ordering lacked a complete verification path. | AC-016 and IT-020 add opposite replay orders. IT-010 and GAP-001 retain the measured provider capacity check before schema approval. | Test design complete, evidence pending |
| DR-007 | Draft status was stale. | Requirements §§20–22 distinguish approved decisions, remaining assumptions and implementation authority. | Closed |

## Traceability review

All 13 discovery and amendment decisions remain within the original showcase scope. The repeat check matched the reciprocal links for 27 Must requirements and 20 acceptance criteria against the test definitions and regenerated matrix. Every requirement and criterion pair has a case. All five edge cases remain referenced. Existing IDs were retained.

## Coverage review

The revised set contains 28 acceptance scenarios, 7 unit cases, 21 integration cases, 4 regressions and 3 manual checks. The ten additions are AT-024–AT-028 and IT-017–IT-021. The three manual checks supplement automation for OS link delivery, exported media and assistive technology. These are planned cases. No feature execution, provider verification or device results are claimed.

## Risk and approval review

The maintainer approved the original scope and Q11–Q13. External clients can exceed the CraftSky creation limit. That trade-off is accepted. No production changes, publication or generic deletion authority follow from approval of these documents.

## Coding plan readiness

**Ready for coding planning.** No unresolved product blockers. Start with UT-005 and IT-017, then measure IT-010 before finalising record encoding. Document identifier and byte budgets and a deterministic ordering tie-break. Preserve the separate ADR and repository-rule amendment before implementing owner deletion (GAP-005). Verify actual grants, Tap configuration and signed-device links before release (GAP-004).

## Notes for next stage

- The [publication processor](../../../appview/internal/scheduledposts/publication_processor.go) can resume an accepted write. [Completion](../../../appview/internal/scheduledposts/store_queries.go) removes the schedule and the [tombstone](../../../appview/internal/scheduledposts/tombstone.go) lacks destination outcomes. Plan private recovery that survives finalisation and reconciles writes before retry.
- The [project target reader](../../../appview/internal/api/project_targets.go) derives compact thumbnails from photos. Ensure video eligibility does not depend on that field alone.
- Extend the [report subject registry](../../../appview/internal/api/report_store.go) with collection identity. Exercise guest and member reports against duplicate titles in AT-015.
- Preserve [per-DID subscription isolation](../../adr/027-per-did-subscriptions.md) during account switching. Keep the quota race, deletion scope and stale export checks independent.
