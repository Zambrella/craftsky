# Challenge empty state and details

## Summary

The two screenshots showed an isolated message under the tabs and a generic alert with stacked actions. Both clients now use the shared empty state and a branded challenge dialog.

## Polish items

- AC-006 and AC-007. The trophy, hashtag and View challenge shortcut explain the empty feed. Ended challenges use separate copy.
- AC-007 and AC-008. The dialog groups the artwork, hashtag, craft, dates and entry limit. The content scrolls independently of the primary action. Flutter uses CraftskyDialog with optional header controls. Web retains native dialog keyboard handling.

## Verification

All 22 Flutter challenge and shared dialog tests passed, including a 320 by 568 viewport with long rules. Hot reload succeeded on the connected iPhone 18 Pro. Web type checks, focused lint, production build, 12 guest browser tests and six signed-in browser tests passed.

## Scope guardrails

The shortcut uses the same detail and entry flow as the app bar. No changes to eligibility, scheduling, data storage or APIs.

## Follow-ups

The device accessibility and external checks from the implementation review remain open. Hot reload alone does not verify appearance on the device.
