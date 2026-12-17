# UI Polish Notes: CraftSky Advanced Search

## Summary

Compared guest Search and Advanced Search on the open iPhone 18 Pro simulator and the local web client. Used the existing Flutter screens and CraftSky web controls as references. A follow-up pass used the project composer as the reference for both clients.

## Polish Items

| ID | Request / Source | Change Made | Files | Status |
| --- | --- | --- | --- | --- |
| UI-01 | Search entry and return | Put Advanced in the Search header, aligned the guest prompt and reused the app bar and back icon. Preserved accessible link names. | web-client/src/lib/features/social/Search.svelte and AdvancedSearch.svelte | Done |
| UI-02 | Filter parity | Reused outlined fields, field captions, spacing, trailing checkbox and chip icons. Stacked match selectors on phones and paired them with inputs on wider screens. | web-client/src/lib/features/social/AdvancedSearch.svelte | Done |
| UI-03 | Guest banner covered actions | Positioned the action row above the measured banner and navigation. Added a 402 × 874 regression check. | web-client/src/lib/features/social/AdvancedSearch.svelte and web-client/tests/guest-search.spec.ts | Done |
| UI-04 | Dropdowns differed from the composers | Used CraftskySingleSelectInput and CraftskyTextInput on Flutter and SingleSelect with matching labelled inputs on web. Preserved defaults and removed the optional clear affordance for single choices. | advanced_search_page.dart, AdvancedSearch.svelte and search tests | Done |
| UI-05 | Custom range styling on Flutter | Replaced the From and To buttons with labelled fields using the event composer calendar icon and local date format. Kept the date picker and stored values unchanged. | advanced_search_page.dart and search_page_test.dart | Done |

## Verification

- Visually compared guest Search, Advanced Search and lower filters on iOS and web. Checked web at widths of 320, 402 and 1160 pixels, including long terms, focus and enabled actions. The web guest banner retains its separate sign-in and registration controls.
- Web client passed `npm run check` and `npm run build`.
- `npm run test:e2e:guest -- guest-search.spec.ts guest-filter-hover.spec.ts guest-extra.spec.ts --trace on` passed 72 cases.
- `npm run test:e2e:app -- authenticated-filter-detail-parity.spec.ts authenticated-tab-state.spec.ts authenticated-social-regressions.spec.ts -g 'advanced|individual terms|simple search retains|returning via Search|shared search|explicit submission'` passed 14 cases.
- `flutter test --no-pub --dart-define=SUBSCRIPTIONS_ENABLED=true test/search/search_page_test.dart test/shared/browsing/guest_router_test.dart` passed 55 cases. Targeted Flutter analysis and the debug simulator build passed. Verified the open Match keywords menu on the iPhone 18 Pro and inspected desktop and mobile web test screenshots.
- The initial live sessions were guests. Signed-in web coverage used fixtures. Enlarged system text was not visually checked.
- For UI-05 the same focused Flutter suite passed 58 tests. Targeted analysis passed. Checked both empty date fields on the signed-in iPhone 18 Pro simulator after hot reload. The widget test verified populated dates and opening and cancelling both pickers. Web was the reference and was unchanged.

## Scope Guardrails

- Requirement behavior changed? No.
- Business logic changed? No.
- APIs, data models, migrations, permissions or dependencies changed? No.
- Native pickers, navigation and guest account controls retain their platform conventions. This pass covered search and filters only.
