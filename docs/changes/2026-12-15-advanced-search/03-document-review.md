# Document review: CraftSky Advanced Search

## Verdict

**Approved**

Reviewer — Codex · 15 December 2026 · High risk

## Summary

The [requirements](01-requirements.md) and [acceptance specification](02-acceptance-tests.md) now address all six findings from the initial review. This second review covers the revised documents. No code or runtime tests were executed for the feature.

## Findings

| ID | Initial concern | Resolution verified on re-review |
|---|---|---|
| DR-001 | Clear all could imply submitting a blank search. | AC-013, ASM-001, UT-004 and IT-011 agree. The subsequent reset decision supersedes the original retention rule. Reset disables submission and removes the applied search. Adding a date enables a new search. |
| DR-002 | A new post could be missed on page one of Oldest. | AT-015 uses TD-008 with two results per page. The restored first page is P1 and P2. The last page contains P4 and N, with N occurring once overall. |
| DR-003 | Combined filters and relative dates lacked exact expected results. | IT-012 uses ten individual failing variants and checks both viewers across direct, history and link entry. AC-018 and IT-013 hold the date window constant during pagination and recalculate it on rerun. Viewer permissions remain current. |
| DR-004 | The publication fixture mixed regular posts and projects. | IT-002 publishes only U, R and D. J and E remain independently seeded project controls. |
| DR-005 | UI tests assumed control visibility. | AT-002 checks the feed header explicitly. RULE-004, AC-007 and AT-007 cover hiding controls in Regular and clearing selections on both paths back to All. |
| DR-006 | Approval status was stale. | Requirements sections 20–23 distinguish approval for test design from future implementation approval. |

## Traceability review

- The agreed manual submission, craft matching, public links, private history and deferred features remain intact.
- All 36 links between 22 Must requirements and 20 criteria were checked in both directions. Each pair occurs in a planned case.
- The matrix agrees with the 44 case definitions. Existing identifiers remain stable. IT-012 and IT-013 extend integration coverage.

## Coverage review

All Must requirements have planned coverage across 20 acceptance, six unit, thirteen integration, four regression and one manual case. No missing Must coverage identified.

Recalculating TD-008 from publication times and viewer relationships gives Alex P1, P2, P3, B, P4 and Cam P1, P2, P3, C, P4 at T. Five minutes later a fresh Alex search returns B and P4. The separate history insertion adds N last. These are fixture checks only.

MAN-001 reserves operating-system link dispatch for installed builds. GAP-001 through GAP-004 remain design and release checks for input limits, record support, device association and query cost.

## Risk and approval review

Public access, account switching and private history remain high risk. The user approved requirements and assumptions for test design. Implementation requires separate approval.

## Coding plan readiness

Ready for coding planning. No unresolved document blockers. Start with IT-001 to protect primary-only Home membership while expanding Advanced Search.

## Notes for next stage

Specify request limits, regular-post record support and cursor handling during design. Preserve current access checks on every page. Keep device evidence separate from client route tests.
