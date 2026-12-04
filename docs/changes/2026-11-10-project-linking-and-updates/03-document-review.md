# Document Review: Project Linking and Updates

## Verdict

- Status: Approved with notes
- Reviewer: Codex
- Date: 2026-12-04
- Risk level: Medium

## Follow-up Review

The user approved applying the findings and asked to move to coding planning. The corrected requirements and test specification were checked together. The original findings and verdict context are preserved below as the review record.

| Finding | Resolution in the current documents |
|---|---|
| DR-001 | D15–D16, AC-003 and AC-012 use the exact canonical post URL. AT-003, AT-009 and IT-003 cover pasted labels and navigation after a newer update. |
| DR-002 | AC-009, AC-015 and AC-028 derive history from eligible exact targets. AT-008, AT-015, IT-008, IT-012 and IT-013 cover multiple targets, deletion, replay and rebuild. |
| DR-003 | D7 and AC-002 define the distinct-make cap across both link forms. IT-002 covers create, edit, schedule save and scheduled publication. |
| DR-004 | AC-023, AT-016 and IT-017–IT-018 distinguish authored link text from target data and test access at both ends of a history association. |
| DR-005 | AC-015, IT-013 and REG-002 cover qualifying pre-feature link facets and non-project controls during rebuild. |

D18 also confirms optional project names and shared label fallbacks. FR-017 and AC-029 map to AT-020 and UT-015. All 31 requirements, 29 criteria, 64 planned tests and 38 requirement-to-criterion pairs passed the traceability check.

The corrected documents are ready for coding planning. Keep supplemental preview presentation open and treat the proposed public record fields as ADR input.

## Original Review Summary

The user agreed to reuse canonical post URLs for inline project links. **Link to project** inserts a readable project name linked to the selected update. A reader opens that post and can use **Latest update** or **All posts about this project** from there. The make retains its stable internal identity for grouping, discovery, and counting. Links to available project updates qualify for associated history, including links left in URL form.

Both planning documents still specify a separate public make URL and tests that expect it to follow the latest update. They need a coordinated revision before coding planning. The project update composer, structured snapshot behavior, and one-count-per-make rules carry forward.

## Findings

| ID | Severity | Area | Finding | References | Required Action |
|---|---|---|---|---|---|
| DR-001 | Critical | Requirements / Tests | The documents still change the link destination on acceptance and expect a make URL to advance to newer updates. That reverses the agreed behavior and would send implementation toward a new public route. | Requirements D15, D16, FR-003, FR-004, AC-003, AC-012, §§4–5, 15, 21. Tests AT-003, AT-009, UT-003, IT-003, REG-007, GAP-007. | Retain the stable internal make identity. Have picker selection and the paste action produce a named link to the selected update’s canonical post URL. Keeping the pasted URL preserves the same destination. Test that linking A and then publishing B still opens A, and that Latest update on A opens B. Remove the separate public route from scope and fixtures. |
| DR-002 | Critical | Requirements / Tests | The current rules exclude ordinary pasted permalinks from history and assume a link remains usable until the entire make disappears. With exact post destinations, a qualifying link can become unavailable while other updates still represent the make. Rebuild expectations currently rely on the obsolete URL model. | Requirements D10, NG-008, FR-011, NFR-002, RULE-007, AC-009, AC-015, AC-028. Tests AT-003, AT-008, AT-015, IT-008, IT-012, IT-013, TD-004, TD-006. | Derive regular-post history membership from qualifying canonical links to available project posts, regardless of link label. Count a regular post once per make. Test two links to different updates in the same make, deleting one linked update with the other still available, and deleting the only linked target while another update survives. The deleted target opens as unavailable. The make still groups, counts, and appears through its surviving updates. Verify replay and rebuild yield the same history without requiring a deleted target’s metadata. |
| DR-003 | Important | Requirements / Tests | Distinct-make limits now require resolving multiple canonical update URLs to a shared make. IT-002 covers duplicate destinations, which cannot prove that distinct post URLs for one make consume one slot. It also checks create and edit without specifying the admission point for supported schedules. | Requirements D7, FR-002, FR-014, FR-016, AC-002, AC-026. Tests AT-002, UT-002, IT-002, IT-011. | Specify how picker links and ordinary project-post URLs share the 10-make limit. Preserve authored permalink destinations and deduplicate by make for counting. Test a mixed 10/11 case with two different updates of one make and an ordinary non-project URL. Define the AppView source of truth and how the same limit applies to scheduled publication. |
| DR-004 | Important | Risk / Tests | The visibility cases cover restricted content generally. They do not isolate a visible regular post R linking to a restricted update B when another update A of the same make is visible. A history join or hydrated preview could reveal the relationship to B, and a test expecting all copies of the title to vanish could accidentally demand redaction of text R’s author already published. | Requirements RULE-004, AC-023. Tests AT-016, IT-017, IT-018, TD-007. | Test R, A, and B with owner, restricted viewer, and guest fixtures as applicable. Preserve R’s authored label and href under R’s normal visibility rules. Gate target hydration and history membership using the target’s applicable policy. Use separate canaries for authored text and hydrated metadata. If R also links to eligible A, show R once through that link. |
| DR-005 | Suggestion | Requirements / Tests | Once ordinary post URLs qualify for history, the rebuild fixture should distinguish links published before the feature from new links. The current fixtures only exercise the new authoring flow or new record shapes. | Requirements NFR-002, NFR-004, AC-015, AC-017. Tests IT-013, REG-002. | Prefer applying the same rule to existing public link facets on projection or rebuild when their target is an available project update. Add a canonical link to a non-project post as a control. Document any decision to limit historical backfill or interpret unfaceted text separately. |

## Traceability Review

- Planning to requirements: the latest agreement supersedes the stable public URL and the rule excluding retained permalinks from history. The internal identity, update entry points, newest-first pickers, 10-make cap, and existing visibility rules still apply.
- Requirements to acceptance criteria: all 30 Must requirements map to criteria, and all 37 requirement-to-criterion pairs resolve in both directions.
- Acceptance criteria to tests: all 28 criteria have references among 62 planned cases. The link cases still assert superseded behavior in the places listed above.

## Coverage Review

- Must requirements covered: structurally complete. Grouping, current-details search, counts, concurrent updates, draft preservation, retries, and media coexistence have useful planned coverage.
- Missing or weak coverage: exact destination after a new update, deletion of the exact linked target, history parity between named and ordinary links, mixed-link limit enforcement, and viewer-specific history through restricted targets.
- Manual-only coverage: VoiceOver, TalkBack, and browser screen-reader announcements. The spec pairs these with automated keyboard and semantics checks.

## Risk And Approval Review

- Risk level: Medium. Public update relationships and visibility still span AppView and both clients. Reusing the existing URL removes the separate public route from scope.
- Review requirement: revise both documents and check their updated criteria and scenarios together. The agreed URL behavior can be recorded directly.
- Approval notes: optional preview presentation and exact public update fields remain open design choices. The review checked documentation and traceability. Product tests remain planned.

## Original Coding Plan Readiness

- Initial readiness: changes required. The follow-up verdict above supersedes this initial assessment.
- Recommended first step: revise the requirements and acceptance tests for DR-001 and DR-002 together, then address the limit and visibility cases in DR-003 and DR-004.
- Blocking issues: DR-001 and DR-002 specify destinations and history outcomes that conflict with the agreed product behavior. DR-003 and DR-004 need concrete acceptance coverage in the revision.

## Notes For Next Stage

- Keep IT-005 as the first failing grouping test. Add a follow-on case that links update A, publishes B, and verifies the exact destination and the single associated-history entry.
- Carry forward the publication-order tie-breaker, public update fields, named-link editor behavior, applicable preview policy, and reindex strategy as design work. Existing post link facets remain the proposed representation.
