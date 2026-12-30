# Document review for official CraftSky challenges

## Verdict

**Approved** for coding planning · Repeat review by Codex · 30 December 2026 · High risk

## Summary

The [requirements](01-requirements.md) and [acceptance specification](02-acceptance-tests.md) preserve the agreed scope. Operators schedule events, members use ordinary project hashtags, and published events remain shareable after closing. Advance promotion, registration and automatic judging stay out of scope.

The first review found two blockers and five follow-ups. The owner requested all seven corrections. The repeat review found no remaining document blockers. All seven items are closed at the specification level. Execution and release verification remain outstanding.

## Findings

None identified in the revised documents.

### Repeat review of earlier findings

| ID | Resolution verified against the revised documents | Evidence |
|---|---|---|
| DR-001 | Current-post matching is explicit. A tagged predecessor cannot keep a project in the feed. Tests check exact URIs through editing, supersession and ended links. | FR-005, AC-006, AT-005, IT-005, TD-006 |
| DR-002 | Banner visibility follows the same ten distinct normalised tags as publication. Tenth and eleventh positions, duplicate casing, freeing a slot, restoring a draft and actual indexed results are specified. | FR-007, AC-008, AT-007, REG-003, IT-005, TD-007 |
| DR-003 | The guest journey begins outside the eventual member's craft interests with the group hidden. Only explicit Enter resumes composition once. Tests distinguish ordinary sign-in, expiry, cancellation and withdrawal, including OS delivery. | §16, AC-009, AT-008, MAN-001 |
| DR-004 | Database protection starts at public availability without requiring a visit. Tests cover edits, deletion, reuse, date changes, withdrawal and republishing. | §15, AC-002, AC-010, AT-002, IT-001 |
| DR-005 | Section 17 now gives measurable byte, element, depth and drawing limits, permitted markup and cover constraints. Boundary and fallback checks cover both clients and anonymous HTML. | NFR-001, AC-011–012, UT-004, IT-006–007, TD-004, TD-008 |
| DR-006 | Explicit overrides start Yarn unpublished and give B an older untagged project. The chain fixture runs independently. | AT-002, AT-005, AT-008, acceptance §7 |
| DR-007 | The record distinguishes approval of the four defaults from the later revisions and implementation authorisation. | Requirements §§20–23, acceptance §1 |

### Original findings retained for history

The following table describes the first review only. The resolutions above supersede its action list.

| ID | Severity | Area | Finding | References | Required action |
|---|---|---|---|---|---|
| DR-001 | Important, blocking | Project updates | An older standalone project and a superseded update are different cases. The example implies that editing any older post makes it appear. Advanced Search only includes the current post for each project. The existing fixtures have no update chain. | FR-005, AC-006, §§10–11, AT-005, AT-008, IT-005, TD-003 | Clarify that the date is unrestricted but the current project post must match. Add a chain with a tagged predecessor and untagged current post. Expect no row. Tag the current post and expect exactly its URI. Publish a new untagged update and expect the row to disappear after indexing, including through an ended link. Keep the older standalone edit case. |
| DR-002 | Important, blocking | Composer feedback | A visible hashtag can fall outside the normal accepted tag budget. A banner based only on text presence could promise inclusion even when search cannot find the post. REG-003 says to preserve validation without specifying that outcome. | FR-007, AC-008, §16, AT-007, REG-003 | Tie the inclusion message to the normal accepted hashtag set. Place the challenge tag tenth and then eleventh among distinct tags, verify the banner and indexed result for each and check restoration after removing an earlier tag. Include a case variant duplicate and draft restoration. Preserve ordinary publishing and avoid a new entry restriction. |
| DR-003 | Important, before test implementation | Guest continuation | The active sign-in scenario starts after successful return and could miss loss of the challenge URL. Flutter currently drops the challenge query key on the guest return path. | FR-007, FR-008, AC-009, AC-010, EC-006, AT-008, MAN-001 | Start from a guest link for a craft outside the eventual member's selections. Complete sign-in from Enter and assert the correct composer and tag exactly once. Repeat with expiry, cancellation and unpublishing, verifying no write or stale composer. Test ordinary browsing sign-in separately so opening a link alone cannot trigger entry. |
| DR-004 | Important, before test implementation | Permanent links | Initial uniqueness and an ordinary content edit do not establish that a shared slug will keep identifying the same hashtag. A later SQL change could silently redirect an ended event to unrelated projects. | FR-001, FR-008, §15, AC-002, AC-010, AT-002, IT-001 | Add a post-publication attempt to change the slug or normalised tag and a reuse attempt after closure. Verify the original link still resolves to the same search after allowed edits. Specify how the documented operator workflow protects the pairing, including after unpublishing. |
| DR-005 | Important, before coding | Input validation | The SVG boundary tests lack concrete limits. The cover field specifies public HTTPS but the cases only check present or absent artwork. | NFR-001, FR-009, §§15–17, GAP-001, UT-004, IT-006, IT-007 | Define allowed SVG elements, attributes, byte and complexity limits. Cover rejected art and valid examples at the limits. Add invalid cover URL cases and verify safe fallback in details and initial HTML. |
| DR-006 | Suggestion | Repeatability | TD-001 starts with all three events active, while AT-002 activates Yarn later. TD-003 already includes the older edited project that AT-008 needs to edit. | AT-002, AT-008, TD-001, TD-003 | Specify scenario overrides. Start Yarn unpublished in AT-002. In AT-008 start with an untagged older project owned by the signing-in member and assert absence before saving. |
| DR-007 | Suggestion | Approval history | The original draft still says owner approval is pending. The later specification correctly records approval for test design. | Requirements §§20–23, acceptance §1 | On the next requirements revision record approval of ASM-001 through ASM-004 for test design. Keep subsequent changes and approval for implementation distinct. |

## Traceability review

- **Discovery to requirements.** Q1–Q6 and the approved defaults cover craft targeting, grouped ordering, UTC scheduling, revalidation, artwork and social previews. No extra competition workflow is needed.
- **Requirements to criteria.** A cross-check of both tables found 17 Must requirements, 14 criteria and 21 reciprocal requirement–criterion links.
- **Criteria to tests.** All 21 links occur in the test references. The coverage matrix agrees with the 31 case IDs. The ten acceptance IDs contain 21 scenarios or outlines before expanding examples. The repeat review also checked expected results and fixtures for each corrected flow.

## Coverage review

The strongest cases cover exact schedule boundaries, unpublished and future content, account isolation and saved layout changes. Keep IT-005's independent visibility checks. Comparing two views backed by the same search alone cannot establish that either contains the right projects.

Repository evidence for the revisions:

- [Advanced Search SQL](../../../appview/internal/api/advanced_search_store.go) requires membership in the current-project projection and matches normalised indexed tags. [ADR 030](../../adr/030-project-update-identity-and-post-links.md) describes project update identity.
- [Flutter's hashtag budget](../../../app/lib/shared/rich_text/hashtag_budget.dart) accepts ten distinct normalised tags. The boundary case should exercise the actual editor and indexed result on both clients.
- [Guest sign-in continuation](../../../app/lib/shared/browsing/guest_session.dart) falls back to Home for unrecognised parameters. [Android link handling](../../../app/android/app/src/main/AndroidManifest.xml) also needs external feed delivery coverage. These are distinct navigation paths.

Keep MAN-001 through MAN-003 for real OS delivery, assistive technology and third-party previews. Use the same isolated backend for cross-client tests. No runtime, device or provider result is claimed.

## Risk and approval review

The owner approved the four assumptions and proceeding to acceptance design. Migration, publication gates and operator-provided markup remain high-risk areas. The SVG limits and permanent database protection are design decisions introduced in revision. Implementation still requires explicit approval. No production action is part of this review.

## Coding plan readiness

**Ready for coding planning — Yes.** No unresolved specification blockers. Keep OS association, third-party previews and shared-backend checks separate from local fixture results (GAP-002 and GAP-003).

## Notes for next stage

Retain IT-002 as the first failing test. Assert that the very same public slug is unavailable immediately before start and resolves at start, so a missing route cannot pass. Follow with storage invariants, markup validation, current-project indexing, guest continuation and cross-client journeys. Validate both anonymous and member search routes independently.
