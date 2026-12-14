# Bluesky composer parity

## Summary

Flutter and web share the same caption editor sequence, card layout, consent
copy, and publication destination. The caption editor opens as a project detail
page on both clients, with the same navigation as the pattern and craft editors.

## Changes

| ID | Area | Alignment |
| --- | --- | --- |
| UIP-001 | Editor and card | Match the action labels, character count, selected control, and keyboard dismissal. Preview the title and description within the card limits and show eligible photos at 2:1 with their authored alt text. |
| UIP-002 | Caption and sponsorship | Keep the editable draft caption as authored and trim its outer whitespace for validation, facet offsets, and publication. Show a fresh disclosure review when the author chooses Post after changing sponsorship. |
| UIP-003 | Consent and feedback | Use a distinct permission step and matching result copy. Reuse the confirmed destination while the author edits a selected caption. Close the web editor with Back and restore focus to the composer control. |
| UIP-004 | Publication destination | Open the exact CraftSky project or update after the accepted publication. Flutter uses its current-account publication overlay if the detail reports a pre-index 404, then uses the indexed result when it arrives. |
| UIP-005 | Outlined icon | Use the same outlined butterfly for the Bluesky control on Flutter and web. The control keeps its accessible label and selected state. |
| UIP-006 | Detail page | Reuse the project detail page layout, keyboard behavior, and Back navigation, including on wide web layouts. Keep the explicit caption confirmation as the page action. |
| UIP-007 | Caption field | Use the CraftSky text field on Flutter with the label above it, the themed focus treatment, and the caption count and validation below it. |
| UIP-008 | Card layout | Match the card's content width, border, corners, paper fill, image crop, text sizes, and spacing. Both clients use the same metadata layout whether or not there is an eligible cover. |
| UIP-009 | Active sharing | Show a checkmark on the outlined Bluesky button when the author has confirmed sharing. The badge follows the current share selection and keeps the button's existing touch target. |

## Initial verification

- Flutter static analysis and 150 focused composer, accessibility, consent,
  scheduling, and thread tests passed. Both iPhone simulator publication
  journeys passed. The Bluesky journey opened the accepted update on an
  initial 404 and replaced its temporary detail with the indexed response.
  The final iPhone debug build also hot-reloaded successfully.
- Web passed 738 Vitest tests, 16 focused Playwright cases on each of Vite
  and Workerd, type checking, lint, formatting, and the production build.
  The compact and wide editor screenshots were inspected for the app bar,
  card layout, and placement of the primary action.

The simulator and browser publication journeys used local fixtures.

## Detail-page and card verification

- Flutter static analysis and 57 focused widget tests passed. Two project
  update journeys passed on the iPhone simulator. The share journey checked
  the standard detail route, Back to the same draft, the themed caption
  field, and explicit caption confirmation. The final app hot-reloaded.
- Web passed type checking, the production build, focused lint and format
  checks, 738 unit tests, and 21 Chromium cases on each of Vite preview and
  Workerd. The browser cases compared the wide Bluesky, pattern, and craft
  detail pages and covered Escape, Back, focus restoration, and keyboard Done.
- An iPhone and 402px web fixture used the same cover photo to check the
  card geometry, crop, colors, and text layout. The wide web card and the
  metadata-only variant were also checked.

## Caption facets

The Bluesky editor now uses the regular composer’s mention and hashtag
suggestions and inline highlighting. Mentions use CraftSky’s existing account
directory. Publication resolves handles to DIDs and computes facet ranges from
the final caption after trimming whitespace and adding any sponsorship label.
Links continue to use the existing caption facet rules.

- Flutter passed 67 focused tests, static analysis, hot reload and both local
  iPhone project update journeys. The share journey selected both suggestions
  and asserted the exact mention DID, tag, and UTF-8 ranges in the request.
- Web passed 738 unit tests and 18 focused Chromium cases on both Vite preview
  and Workerd. The browser fixture checked suggestion selection, Escape,
  highlighting, and UTF-8 ranges with emoji and a sponsorship disclosure.
- The existing AppView Bluesky request and card validation tests passed.

## Browser authorization navigation

The local AppView accepted the browser authorization request and created its
provider request. No provider callback followed. Chromium reproduced an
unsaved-changes prompt after the successful start for both a new project and
an edited draft. The draft had already been saved for the handoff. The web
composer now bypasses its unload prompt during that saved redirect and shows
an explicit error if it cannot start authorization or save the return binding.

Five consent cases passed on each of Vite preview and Workerd. They cover the
provider page opening without the prompt, ordinary editing protection, Back
restoring the caption, approval and denial, and blocked browser storage. The
same local development server that initiated the reported request served the
updated composer module. The tests used a fixture provider.

## Scope

The parity pass covers client presentation, caption preparation, consent
interactions, and navigation. It uses the existing AppView API and publication
receipt.
