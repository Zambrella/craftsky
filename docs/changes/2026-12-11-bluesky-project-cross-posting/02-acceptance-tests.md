# Acceptance test specification for Bluesky project cross-posting

## 1. Test Strategy

This specification covers the [requirements](01-requirements.md). PDS acknowledgement is the success signal. Public indexing and routine image review can follow independently. The test IDs describe planned coverage. The existing suites below are reuse targets.

- Run user-facing scenarios in the Flutter project composer and the SvelteKit web composer. Use Flutter widget tests for inputs and states, iOS and Android device integration for project publishing, and Playwright for browser journeys. Use the existing fixture AppView and simulated OAuth provider.
- Use shared inputs for Flutter, web, and AppView caption boundary tests. Exercise AppView authorization, publication ordering, guest visibility, and diagnostic sinks with the real local API and database. Use a controllable PDS fixture that records the owner, collection, payload, and create attempts at the write boundary.
- Use barriers and a controllable clock or deadline for visibility transitions, permission loss, concurrent submissions, and response loss. Record the actual Bluesky create attempt count as well as the final records. Use a valid OAuth session and nonce in the write-fault cases to isolate those counts from setup. A provider rejecting a write and a provider accepting a write before losing the response represent different outcomes.
- Reserve live checks for the real consent handoff, the actual Bluesky card and its signed-out destination, and spoken navigation. Keep the results of local fixtures and live checks distinct.

## 2. Requirement Coverage Matrix

| Requirement ID | Acceptance criteria | Tests | Level | Automated |
| --- | --- | --- | --- | --- |
| BR-001 | AC-001, AC-005 | AT-001, AT-004, IT-001, MAN-001 | Acceptance, integration, live | Yes, plus live check |
| FR-001 | AC-001, AC-002 | AT-001, AT-002, REG-002, MAN-002 | Acceptance, regression, manual | Yes, plus manual check |
| FR-002 | AC-003, AC-004 | AT-003, UT-001, UT-002, IT-006 | Acceptance, unit, integration | Yes |
| FR-003 | AC-005, AC-006 | AT-004, UT-003, IT-001, IT-007, MAN-001 | Acceptance, unit, integration, live | Yes, plus live check |
| FR-004 | AC-007, AC-008 | AT-005, IT-003, MAN-002 | Acceptance, integration, live | Yes, plus live check |
| FR-005 | AC-005, AC-006, AC-009 | AT-004, AT-006, IT-001, IT-002, IT-004, MAN-001 | Acceptance, integration, live | Yes, plus live check |
| FR-006 | AC-008, AC-009, AC-010, AC-011 | AT-005, AT-006, IT-002, IT-003, IT-004, IT-005 | Acceptance, integration | Yes |
| FR-007 | AC-012 | AT-007 | Acceptance | Yes, if selected |
| NFR-001 | AC-010 | IT-005 | Integration | Yes |
| NFR-002 | AC-014 | IT-008 | Integration | Yes |
| RULE-001 | AC-002, AC-013 | AT-002, REG-001, REG-002 | Acceptance, regression | Yes |
| RULE-002 | AC-004, AC-005, AC-006 | AT-003, AT-004, UT-001, UT-002, UT-003, IT-001, IT-006, IT-007, MAN-001 | Acceptance, unit, integration, live | Yes, plus live check |
| RULE-003 | AC-006, AC-007, AC-008, AC-011 | AT-005, IT-001, IT-002, IT-003, IT-007, MAN-002 | Acceptance, integration, live | Yes, plus live check |
| RULE-004 | AC-015 | AT-008, UT-004, IT-009 | Acceptance, unit, integration | Yes |

## 3. Acceptance Scenarios

### AT-001 Opt in from a new project composer

**Requirements** BR-001, FR-001. **Criteria** AC-001. **Priority** Must.  
**Targets** Flutter project composer sheet and metadata widget suites. Web authenticated composer parity suite.

```gherkin
Scenario: Bluesky is an explicit destination choice
  Given the author opens an immediate project composer on Flutter or web
  Then the Bluesky control has an accessible name beside Schedule and starts off
  When the author opens it
  Then a separate composer shows an editable caption and the project card preview
  When the author confirms the Bluesky share
  Then the project composer shows Bluesky selected before publication

Scenario: Publish a fresh project with Bluesky off
  Given the author opens another new project after preparing a share on a previous project
  When they publish with Bluesky off
  Then CraftSky publishes the new project
  And the request produces zero Bluesky creates
```

### AT-002 Clear the choice before publishing or scheduling

**Requirements** FR-001, RULE-001. **Criteria** AC-002. **Priority** Must.  
**Targets** Flutter project metadata and scheduling widget suites. Web authenticated composer parity suite.

```gherkin
Scenario: Remove Bluesky from an immediate publication
  Given Bluesky is selected for a new project
  When the author removes it and publishes
  Then CraftSky publishes the project as the sole destination

Scenario: Change to scheduled publication
  Given an author who can schedule has selected Bluesky on a new project
  When the author chooses to publish later
  Then the composer clears the Bluesky choice and shows CraftSky as the destination
  And the author can save the schedule
  When the author changes back to immediate publication before saving
  Then Bluesky is off and requires a fresh opt-in
```

### AT-003 Edit the caption independently

**Requirements** FR-002, RULE-002. **Criteria** AC-003, AC-004. **Priority** Must.  
**Targets** Flutter project composer widget suite. Web authenticated composer parity suite.

```gherkin
Scenario: Seed from the description and preserve the edited caption
  Given a new project with a description that exceeds the prefill budget
  When the author first opens the Bluesky composer
  Then the seed fits both prefill limits and preserves complete graphemes
  When the author edits the caption, returns to the project, and changes its description
  Then reopening the Bluesky composer shows the author's edited caption

Scenario: Validate the final caption as it is edited
  Given a project with an empty description and a valid attached card
  Then the Bluesky caption opens empty and card-only submission is available
  When the author enters text at or over either caption limit
  Then the counter reflects the edited text and the composer prevents over-limit sharing
  And the card URL uses none of the caption budget
```

### AT-004 Publish a new project or a new update with its card

**Requirements** BR-001, FR-003, FR-005, RULE-002, RULE-003. **Criteria** AC-005, AC-016. **Priority** Must.  
**Targets** Flutter device project journey and publication feedback suite. Web authenticated publication and project-linking suites.

```gherkin
Scenario Outline: Acknowledged Bluesky publication shows success
  Given the author has the create grant and selects Bluesky for an eligible <kind>
  When the author publishes immediately
  Then AppView builds the card for the exact project post accepted by the owner's PDS
  And the Bluesky record has the final caption and that project card
  When the PDS acknowledges the Bluesky write
  Then CraftSky reports success for both posts as status text
  And the publication result has no View on Bluesky action

  Examples:
    | kind                    |
    | new project             |
    | new update to a project |

Scenario: The owner has opted out of guest viewing on CraftSky
  Given an otherwise eligible owner with guest viewing off and a valid create grant
  When the owner reviews the caption and card, opts in to Bluesky, and publishes immediately
  Then the Bluesky post includes that caption and a card for the exact accepted project
  And CraftSky reports both writes as successful when the PDS acknowledges the Bluesky create
  And the linked CraftSky project requires sign-in under the owner's guest setting
```

### AT-005 Consent for the active account

**Requirements** FR-004, FR-006, RULE-003. **Criteria** AC-007, AC-008. **Priority** Must.  
**Targets** Flutter OAuth handoff and account-switch routing suites with project composer fixtures. Web authenticated session suite with its simulated provider.

```gherkin
Scenario: First-time consent returns to the prepared caption
  Given the author has a CraftSky session, an edited caption, and no Bluesky create grant
  When they choose to share and approve the offered create-only permission for the same account
  Then they return to the prepared project and caption for publication

Scenario Outline: Consent stops before publishing
  Given the author selected Bluesky and has no create grant
  When consent is <outcome>
  And the author explicitly publishes to CraftSky alone
  Then the project publishes with zero Bluesky creates

  Examples:
    | outcome   |
    | declined  |
    | dismissed |

Scenario: The active account changes during consent
  Given the author has an unsent Bluesky caption
  When an OAuth callback identifies another DID or the client switches accounts
  Then the other account has no access to that caption or share
  And the pending intent produces zero Bluesky creates under the other account

Scenario: The grant disappears before the first Bluesky write
  Given the opted-in CraftSky project has published
  When the create grant is revoked before dispatch
  Then the author sees the CraftSky success and the Bluesky failure
  And the attempt ends with zero Bluesky creates
```

### AT-006 Show the final outcome when the Bluesky share fails

**Requirements** FR-005, FR-006, RULE-003. **Criteria** AC-009, AC-010, AC-011. **Priority** Must.  
**Targets** Flutter project publication feedback widget suite. Web authenticated publication suite.

```gherkin
Scenario Outline: A Bluesky problem ends the share after CraftSky publishes
  Given the author opted in and CraftSky published the project
  When the share ends with <outcome>
  Then the author sees that the CraftSky project published and <feedback>
  And the project remains available to its author
  And the result and published project offer no retry or new Bluesky share control

  Examples:
    | outcome                       | feedback                                |
    | a rejected Bluesky write      | the Bluesky share failed                |
    | a write with no confirmation  | the Bluesky post could not be confirmed |
    | an ineligible owner account or a moderation restriction on the project | the Bluesky share failed |
```

### AT-007 Restore the draft caption for review

**Requirements** FR-007. **Criteria** AC-012. **Priority** Should, run if draft retention is selected.  
**Targets** Flutter project composer draft fixtures. Web authenticated composer parity suite with IndexedDB draft fixtures.

```gherkin
Scenario: Restore only the matching account's project draft
  Given the author saved a CraftSky project draft with an edited Bluesky caption
  When the same account reopens that draft
  Then the caption is available for review and sharing needs explicit confirmation
  When another account or an unrelated draft is opened
  Then that caption is absent
```

### AT-008 Include sponsorship disclosure in the final preview

**Requirements** RULE-004. **Criteria** AC-015. **Priority** Must.  
**Targets** Flutter project metadata and submission suites. Web authenticated composer parity suite.

```gherkin
Scenario: The author enables sponsorship after preparing a full caption
  Given the author has prepared a maximum-length Bluesky caption
  When they mark the new project as sponsored
  Then they can review a final preview that includes the visible disclosure
  And they can publish a valid caption that contains the disclosure within both text limits
  And the Bluesky submission carries the reviewed disclosure
```

## 4. Unit Test Cases

| ID | Requirement IDs | Acceptance criteria | Inputs and checks | Automation target |
| --- | --- | --- | --- | --- |
| UT-001 | FR-002, RULE-002 | AC-003, AC-004 | Run the same fixtures on each surface. Verify the complete short seed and empty seed, the 240-grapheme prefill, whole words where practical, a long token, combining marks, and emoji sequences. Enforce 300 graphemes and 3,000 bytes independently using TD-002. | Flutter and web text-limit suites, AppView caption validation |
| UT-002 | FR-002, RULE-002 | AC-004 | Edit text around a multibyte prefix and a link or other supported facet. Assert that each emitted range selects its exact text in the final UTF-8 byte sequence. Use a removed or edited link to detect stale ranges. | Flutter facet generator, web facet input, AppView record validation |
| UT-003 | FR-003, RULE-002 | AC-005, AC-006 | Build a card from a published root post or update identity and its project metadata. Assert canonical host and exact DID/rkey, usable title fallback, description field even for an empty excerpt, exactly one external embed, and a card URL separate from the caption. | AppView record construction and existing external embed tests |
| UT-004 | RULE-004 | AC-015 | Validate disclosure using the current sponsorship state and final caption, including a caption at either text limit. Confirm that a stale unsponsored preview cannot yield a valid sponsored share with the disclosure missing. | Caption validation and client payload/composition tests |

## 5. Integration Test Cases

| ID | Requirement IDs | Acceptance criteria | Setup and action | Expected result | Automation target |
| --- | --- | --- | --- | --- | --- |
| IT-001 | BR-001, FR-003, FR-005, RULE-002, RULE-003 | AC-005, AC-006 | Submit an opted-in project and a new update under a valid grant. Acknowledge the CraftSky write with guest sharing allowed and no known moderation restriction. Hold back the public serving projection and routine image review. Acknowledge the Bluesky create with its read API unavailable in the fixture. | Exactly one create under the owner's DID carries the final text, a valid `createdAt`, and one external card with the exact accepted project's canonical URL. The Bluesky acknowledgement gives success before either public index catches up. After normal CraftSky processing, a guest fetch of the card URL opens the intended project post or update. | AppView project publication and anonymous post suites with a recording PDS |
| IT-002 | FR-005, FR-006, RULE-003 | AC-011 | Exercise an inactive or suspended account, an existing project moderation restriction, and a project restricted between acceptance and dispatch. Try both thumbnail and text-only cards for a restricted project. | Each ineligible account or restricted project produces zero Bluesky writes or card-data exports. The outcome shows CraftSky success and Bluesky failure with a reason permitted by the policy. | AppView account eligibility, moderation, and project publication suites |
| IT-003 | FR-004, FR-006, RULE-003 | AC-007, AC-008 | Exercise a base-only session, same-DID approval, refusal, a different-DID callback, and grant loss after CraftSky acceptance. Inspect the OAuth request and the grant in force before dispatch. | Optional scope is limited to Bluesky post creation. Only same-account approval can authorise the write. Refusal leaves the ordinary CraftSky session usable. A wrong-DID callback or grant loss produces zero Bluesky creates, with terminal feedback when the project is already published. | AppView real-DB OAuth and capability fixtures |
| IT-004 | FR-005, FR-006 | AC-009 | Fail the initial CraftSky write in one case. In another, accept CraftSky and reject the Bluesky create at the PDS. Re-read the outcome and process any ordinary follow-up work. | CraftSky failure causes zero Bluesky creates. A definite Bluesky rejection causes exactly one attempted create, leaves the accepted project readable, and exposes terminal failure, with zero further Bluesky dispatches. | AppView publication command and handler tests with controlled PDS failures |
| IT-005 | FR-006, NFR-001 | AC-010 | Submit the same opted-in operation concurrently and again after its outcome. Run confirmed success, definite rejection, and accept-then-drop-response variants. Count create attempts at the transport and records on the PDS. | At most one Bluesky create attempt for the original operation. The dropped-response case may have a record, reports that the post could not be confirmed, and ends without another dispatch. | AppView repository command concurrency and transport fault fixtures |
| IT-006 | FR-002, RULE-002 | AC-004 | Bypass the client and send the caption boundary cases, including an empty caption with an eligible card and an edited caption with facets after multibyte text. | Each over-limit caption is rejected by AppView and produces zero Bluesky creates. Valid payloads include the empty text field when applicable, and emitted offsets identify the final caption text. | AppView request validation and projected PDS payload tests |
| IT-007 | FR-003, RULE-002, RULE-003 | AC-006 | Cross-post an eligible project with a usable cover whose routine image review is pending or absent. Also test missing, unusable, and already restricted covers on otherwise eligible projects. Exercise the 1,000,000-byte thumbnail limit. | The usable cover is included in the initial share within the size limit. A missing, unusable, or already restricted cover yields the same URL, title, and description as a text-only card. No restricted image is exported. | AppView media and PDS embed fixtures |
| IT-008 | NFR-002 | AC-014 | Inject permission, visibility, and provider failures with known credential, caption, and private draft canaries in captured inputs. Inspect the actual serialized diagnostics. | Each expected report contains a permitted, bounded stage and outcome. Protected canaries are absent from serialized logs and error-reporting events. | AppView private diagnostic and PDS observability fixtures |
| IT-009 | RULE-004 | AC-015 | Submit a sponsored project with a previously prepared caption, including an attempt where the submitted caption predates sponsorship and one with a reviewed valid disclosed caption. | A sponsored Bluesky record is created only with visible disclosure in the final text and both caption limits satisfied. | AppView post publication and caption validation tests |
| IT-010 | FR-003, FR-005, RULE-003 | AC-016 | Submit an explicitly opted-in project from an otherwise eligible author with guest viewing off. Record the Bluesky create and acknowledge it. After projecting the project, fetch its exact canonical destination as a guest and as a signed-in reader with access. | One Bluesky create carries the final caption and card with the canonical URL, returned as a successful cross-post upon acknowledgement. The guest lookup still applies the opt-out, and the signed-in lookup opens the intended project. | AppView project publication and post visibility suites with a recording PDS |

## 6. Regression Tests

| ID | Requirement IDs | Acceptance criteria | Existing behavior and checks | Automation target |
| --- | --- | --- | --- | --- |
| REG-001 | RULE-001 | AC-013 | Exercise schedule creation, schedule editing, due execution, and saved-schedule **Publish now**. Include cross-post input at the AppView boundary. The scheduled project follows its normal CraftSky path with zero Bluesky creates. | Flutter scheduled post suites, web authenticated app and schedule-payload suites, AppView scheduled request and worker suites |
| REG-002 | FR-001, RULE-001 | AC-001, AC-013 | Publish a new project with the option off and without a Bluesky grant. Exercise ordinary project edits, regular posts, and historical Instagram imports. Those paths have zero Bluesky writes. Excluded composer modes have no Bluesky control and the published post menu has no new share action. | Flutter project, feed, and import suites, web authenticated composer suites, AppView normal post and import paths |

## 7. Test Data

| ID | Purpose | Fixture | Used by |
| --- | --- | --- | --- |
| TD-001 | Publication identity | Owner A, a distinct owner B, a project with a name and approved cover, a project with no name or description, and an older root plus two updates with distinct record keys. | AT-001, AT-004, IT-001, UT-003, MAN-001 |
| TD-002 | Independent Unicode boundaries | Empty and short descriptions, a sentence ending before the prefill boundary, a long token, and combining marks at the cut. Repeat ASCII to get 299, 300, and 301 graphemes. Repeat the family emoji `👨‍👩‍👧‍👦` 120 times for 120 graphemes and 3,000 UTF-8 bytes, then append `a` for the byte-limit failure. Include a link edited after a multibyte prefix. | AT-003, UT-001, UT-002, IT-006 |
| TD-003 | Same-account OAuth | A base-only session, a create-authorised session, a grant revoked before dispatch, approval and refusal callbacks, a mismatched DID, and a client session switch. | AT-005, IT-003, MAN-002 |
| TD-004 | Visibility and media | Accepted project with the projection held back, an eligible author with guest viewing off, account or moderation exclusion before dispatch, a usable cover with routine review pending or absent, and missing, oversized, unusable, or already restricted covers. | AT-004, AT-006, IT-001, IT-002, IT-007, IT-010 |
| TD-005 | Terminal failure and duplicate handling | A fixed publication identity, concurrent duplicate requests, definite CraftSky and Bluesky rejections, and a provider that commits the Bluesky record before dropping the response. Include a fake clock or deadline and capture dispatches. | AT-006, IT-004, IT-005 |
| TD-006 | Disclosure and isolation | A maximum-length caption before sponsorship changes, a saved project draft scoped to owner A, an unrelated draft, and distinct fake OAuth, caption, and draft canaries. | AT-007, AT-008, UT-004, IT-008, IT-009 |
| TD-007 | Excluded entry points | A schedule-eligible CraftSky account, an existing scheduled project, an already-published project edit, a standard post, and a verified historical Instagram project import fixture. | AT-002, REG-001, REG-002 |

## 8. Manual Checks

| ID | Requirement IDs | Acceptance criteria | Steps and expected result |
| --- | --- | --- | --- |
| MAN-001 | BR-001, FR-003, FR-005, RULE-002, RULE-003 | AC-005, AC-016 | Use an authorised test identity and an approved test environment. Publish opted-in project updates with both guest settings and an eligible cover. After Bluesky indexes the posts, inspect the rendered titles, descriptions, and images. Once CraftSky indexes the updates, open the cards while signed out. Verify that the guest-enabled update opens and that the other update requires sign-in. Verify the signed-in destination also matches the intended update. Record publication feedback separately from observed render and link behavior. |
| MAN-002 | FR-001, FR-004, RULE-003 | AC-001, AC-007, AC-008 | On iOS and Android, check that VoiceOver and TalkBack announce the control and selected state and can move into and out of the composer. Exercise the real same-account consent handoff and dismiss it once. Confirm that the prepared caption returns only for the correct account, and that ordinary CraftSky publication remains available. Check corresponding web focus and consent return with the keyboard on the provider-backed browser path. |

## 9. Test Gaps and Risks

| ID | Affected requirements and criteria | Limit | Verification plan |
| --- | --- | --- | --- |
| GAP-001 | BR-001, FR-003, FR-005, RULE-002, RULE-003 (AC-005, AC-007, AC-016) | Simulated authorization and PDS transport can verify scope, payload, and write ordering. Actual provider consent and Bluesky's rendering need live evidence. | Run MAN-001 and MAN-002 with the approved test identity before claiming provider or device verification. |
| GAP-002 | FR-005, FR-006, RULE-003 (AC-006, AC-011, AC-016) | CraftSky guest reads depend on the serving projection. Cross-posting checks account eligibility and existing moderation decisions for the accepted project before that projection is available. | IT-001 holds back the projection and review. IT-002 covers restrictions. IT-007 covers routine review and the restricted-cover fallback. IT-010 verifies a successful share for a guest opt-out and the link's access rules after indexing. |

## 10. Out of Scope

- Successful Bluesky sharing of scheduled, existing, or historical imported content. Regression coverage checks that these paths stay CraftSky-only.
- Alternate identities, additional embed types, a separate review or clearance gate for the Bluesky thumbnail, sync of later edits or engagement, and recovery flows after a terminal Bluesky outcome.

## 11. Handoff to Document Review

- Inputs are [01-requirements.md](01-requirements.md) and this test design. The next artifact is `03-document-review.md`. Review priority is **high** for OAuth authority and the second public write. There are no blocking gaps for test design.
- Start with **IT-004**, the definite Bluesky rejection after successful CraftSky publication. Assert the project remains readable, failure is visible to the author, and follow-up processing dispatches zero additional Bluesky creates.
- Next cover success before indexing and policy enforcement with IT-001, IT-002, and IT-010, verify one dispatch with IT-005, and exercise the scope and identity boundary with IT-003. Add shared caption and record validation, diagnostics, and excluded-entry regressions before running the paired client journeys and approved live checks.
- Flutter widget reuse targets are the [project composer](../../../app/test/projects/widgets/project_composer_sheet_test.dart), [metadata](../../../app/test/projects/widgets/project_composer_metadata_test.dart), [publication feedback](../../../app/test/projects/widgets/project_composer_feedback_test.dart), [scheduling eligibility](../../../app/test/scheduled_posts/scheduling_eligibility_test.dart), and [OAuth handoff](../../../app/test/router/oauth_handoff_route_test.dart) suites. The [device project journey](../../../app/integration_test/critical_journeys_test.dart) already exercises project updates. Use `just app-test test/projects/widgets` and `just app-test test/scheduled_posts` for focused tests, and `just app-test-integration <device-id>` for the iOS and Android fixture journeys. [Justfile](../../../justfile)
- Web reuse targets are the [composer parity](../../../web-client/tests/authenticated-composer-detail-parity.spec.ts), [publication feedback](../../../web-client/tests/authenticated-publishing.spec.ts), [project linking](../../../web-client/tests/authenticated-project-linking.spec.ts), and [account session](../../../web-client/tests/authenticated-session.spec.ts) suites. The [fixture AppView](../../../web-client/tests/authenticated-appview.mjs) supports the authored browser journeys. From `web-client/`, run the focused Vitest suites with `npm test -- src/lib/features/composer/text-limit.test.ts src/lib/features/composer/facet-input.test.ts`. Build with `npm run build` before focused `npm run test:e2e:app -- <spec>` runs. Use `npm run test:release` for the complete web gate. [Web client verification](../../../web-client/README.md)
- AppView reuse targets are [post writes](../../../appview/internal/api/post_writes_test.go), [public reads](../../../appview/internal/api/public_pages_test.go), [OAuth consent](../../../appview/internal/auth/chat_consent_integration_test.go), [repository commands](../../../appview/internal/pdscommands/append_command_service_integration_test.go), [scheduled publication](../../../appview/internal/scheduledposts/worker_acceptance_test.go), and [serialized diagnostics](../../../appview/internal/api/private_failure_diagnostic_test.go). Use the repository command fixtures for concurrency and faults. Assert the Bluesky operation's one-attempt contract at the write boundary. With the worktree dev stack running, use `./scripts/appview-test focused ./internal/api ./internal/auth ./internal/pdscommands ./internal/scheduledposts`, then `just test`. [AppView verification](../../../appview/README.md)
