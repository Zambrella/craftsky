# CraftSky Flutter client

The Flutter client for CraftSky, supporting **iOS and Android only**. Native macOS, Windows, and Linux apps are not supported. `app.craftsky.social` hosts the server-rendered public web client, verified app links, and OAuth browser fallbacks. See [`web-client/`](../web-client/README.md). See [CONTRIBUTING.md](../CONTRIBUTING.md) for the contribution workflow.

Uses [`atproto.dart`](https://github.com/myConsciousness/atproto.dart) for atproto primitives, but the happy path for data is:

- **Reads:** `app` → `appview` HTTP API → Postgres index
- **Writes:** `app` → `appview` (which holds PDS OAuth tokens) → user's PDS → Relay → firehose → `appview` indexes it
- **Image upload exception:** immediate images may upload directly to the session-authorized PDS endpoint using the temporary, memory-only service JWT constrained by [ADR 017](../docs/adr/017-direct-image-upload-service-token-handoff.md)
- **Video upload exception:** `app` streams to the exact configured Bluesky video endpoint with the ephemeral, memory-only service JWT constrained by ADR 012; AppView still verifies and creates the post

The app never holds OAuth access/refresh tokens or DPoP keys. It persists only a
CraftSky session token issued by AppView; image and video service JWTs are never
persisted.

## Development

FVM and CI follow the Flutter **stable** channel. The app requires Flutter **3.50.0** or later with Dart **3.14** or later in the 3.x series.
With FVM, run `fvm install` from the repository root, then use the project SDK:

```bash
(cd app && fvm flutter pub get)
just app-run
```

Native builds require Android API 26+ or iOS 15+.
Apple builds use Swift Package Manager; keep it enabled in `pubspec.yaml`.
Import Material and Cupertino widgets from `package:material_ui/material_ui.dart`
and `package:cupertino_ui/cupertino_ui.dart`.

Start the backend with `just dev-d` first. `app-run` creates local config and selects this checkout's AppView port. The `app-run` recipes select the project SDK through FVM. For other Flutter recipes, use `fvm exec just …` or put the project SDK on your PATH.

## Key Packages

- [`atproto`](https://pub.dev/packages/atproto) — core `com.atproto.*` operations
- [`bluesky_text`](https://pub.dev/packages/bluesky_text) — text parsing, facets, mentions, links (reusable for any atproto app)

CraftSky uses its own `social.craftsky.*` records and reuses standard Bluesky types where appropriate. Reads and ordinary writes still use the AppView API.

## Platform IDs

The Android application ID and iOS bundle ID are both `social.craftsky.app`.

## Dev setup

### Base URL

The app talks to the AppView via `CRAFTSKY_API_BASE_URL`. In debug builds the
default is `http://127.0.0.1:18080`. Android uses ADB reverse to reach the
host's loopback listener; iOS simulator runs use
`localhost` directly. The emulator's `10.0.2.2` alias reaches the host but
is rejected by AppView's local Host policy with HTTP 421.

Initialize local app config once:

```bash
just app-env-init
```

Development profiles enable subscriptions and RevenueCat's synthetic Test Store
by default, with the public Test Store SDK key. No Apple/Google tester account
is needed for this mode. Sign in to CraftSky, open subscriptions and choose a
test purchase outcome. AppView must have its development RevenueCat API key and
webhook credentials configured; it remains the access authority. Production
profiles keep subscriptions disabled and never select the synthetic Test Store.
Fully stop and relaunch the app after changing these build settings.

Then run from the repo root:

```bash
just app-run-ios
just app-run-android
# Interactive picker, including Android (prepares ADB reverse automatically):
just app-run
# Physical Android device connected via USB with USB debugging enabled:
flutter devices
just app-run-device <device-id>
```

Under the hood these recipes call Flutter with
`--dart-define-from-file=app/config/.env.<environment>.local`. They discover the current
worktree stack's published AppView port and override `CRAFTSKY_API_BASE_URL`
for that run; the remaining local settings still come from the config file.
Release builds **require** a config file with `CRAFTSKY_API_BASE_URL`; the app
throws on first API call if it's missing.

To keep initial loading UI visible for inspection, add a delay in milliseconds
to `config/.env.development.local` and `config/.env.development-android.local` as needed:

```env
CRAFTSKY_API_DELAY_MS=3000
```

The delay applies only to AppView requests in debug builds. It does not affect
release builds or direct video uploads. Remove the setting or set it to `0` to
restore normal request timing.

`just app-run-android` also installs an ADB reverse mapping from the emulator's
loopback address to the same worktree-specific host port. API requests and
the localhost OAuth browser callback both use `127.0.0.1:<port>` through
that mapping. The recipe enables the debug OAuth completion scheme and
accepts Flutter arguments, for example `just app-run-android -d emulator-5554`.
`just app-run` prepares reverse mappings for connected Android devices before
showing Flutter's picker. If running Flutter directly, install the mapping
first with `adb reverse tcp:18080 tcp:18080` (use your checkout's actual port).

`just app-run-device <device-id>` uses ADB reverse for a physical Android device
and points the app at `127.0.0.1:<worktree AppView port>`. The phone's local
IP is not needed: both app requests and the localhost OAuth browser callback
travel over USB to the loopback-only Compose listener. Start `just dev-d` first.
Pass additional Flutter arguments directly, for example
`just app-run-device <device-id> --verbose`. For an iPhone or a device
without ADB, use the protected remote-development HTTPS setup described in
`appview/README.md`; a raw LAN IP cannot reach the default loopback listener.

Sentry runtime config uses the same files:

```env
SENTRY_DSN=
SENTRY_ENVIRONMENT=development
SENTRY_RELEASE=
SENTRY_DIST=
SENTRY_LOCAL_OPT_IN=false
```

Keep Sentry upload credentials (`SENTRY_AUTH_TOKEN`, `SENTRY_ORG`,
`SENTRY_PROJECT`) in CI secrets or your shell environment, not in app config.

## Importing Instagram posts

Open **Settings → Instagram** and verify your Instagram account. Choose a ZIP
export with **Posts and Reels** in **JSON** format. The app reviews the archive
on your device and opens selected posts in the regular post or project composer.
Choose up to eight photos or one video per post. The archive stays on the
device and confirmed import history is shared with the web client. Imported
posts keep their original Instagram dates and appear on profiles and in search.

## Checks

From the repository root:

```bash
fvm exec just app-analyze
fvm exec just app-test
```

`app-test` prepares Rive's native libraries for the host platform and runs the
suite with subscriptions enabled. For repeated focused runs after setup, use
`flutter test --dart-define=SUBSCRIPTIONS_ENABLED=true <test-path>` from `app/`.
Use `--dart-define=SUBSCRIPTIONS_ENABLED=false` for the disabled configuration.

Riverpod checks use the pinned `riverpod_lint` analyzer plugin in
[`analysis_options.yaml`](analysis_options.yaml), so `app-analyze` also checks
provider parameters, scope declarations and supported notifier usage. See the
[official lint setup](https://riverpod.dev/docs/introduction/getting_started#enabling-riverpod_lint).
Local, CI and release checks use `dart analyze --fatal-infos` to include plugin
diagnostics in terminal runs.

Provider builds watch dependencies they own. Temporary asynchronous operations
retain auto-dispose dependencies with a subscription and close it in `finally`.
Capture the initiating `Ref` and account operation before awaiting work: a
notifier can survive a dependency rebuild while its original `Ref` is disposed.
Reject stale completions before publishing state or dispatching another request.
Disposal errors stay reportable so genuine lifecycle misuse remains visible.
Providers that expose `ChangeNotifier` controllers use `Raw<T>`: consumers listen
directly, and the provider registers their cleanup with `ref.onDispose`.
Provider tests should listen while exercising an observed lifetime and explicitly
close that listener when testing disposal or navigation away.

Use [native integration tests](integration_test/README.md) for applicable device journeys. UI contributions should include screenshots or recordings and state which platforms were inspected. Production signing and symbol upload credentials are only needed for the maintainer release workflow, not debug development or unit/widget tests.

### Android video replay

The [Gradle patch](android/gradle/video-replay/patch.settings.gradle.kts)
works around [Flutter #170737](https://github.com/flutter/flutter/issues/170737).
It applies to a generated copy of `video_player_android` 2.13.0 under
`android/.gradle/craftsky/`. No pub override or manual setup is needed.
After playback ends, seeking backwards stops and prepares the same ExoPlayer
at the requested position. This may fetch media again.

Run the native regression tests from `app/` after resolving dependencies:

```sh
fvm flutter build apk --debug --config-only --no-pub
cd android
./gradlew :video_player_android:testDebugUnitTest --tests '*ReplaySeekTest'
```

When updating the plugin, test the unpatched version on a Pixel 9a with the
same HLS clip. Check replay after completion, dragging back after completion
then pressing play, and dragging during playback. Verify playback advances
without the five-second fallback. If upstream fixes both end-of-video cases,
remove the settings hook, patch directory and dedicated CI step together.

## Deep links

OAuth completion uses verified HTTPS links on `app.craftsky.social`; the app no
longer registers a production custom `craftsky://` scheme. The accepted routes are:

- `https://app.craftsky.social/auth/complete?code=…` for login. The URL carries
  only a short-lived, single-use handoff code; it never carries a session
  bearer.
- `https://app.craftsky.social/account-deletion/reauth-complete?job-id=…&proof=…`
  for account-deletion reauthentication. The proof is single use and the URL
  never carries the ordinary CraftSky session bearer.
- `https://app.craftsky.social/posts/<did>/<rkey>` for shared posts and projects.
- `https://app.craftsky.social/profiles/<did>` for shared profiles.

On iOS 17.4+ and Android browsers supporting Auth Tab, Flutter selects
`native_session` before starting OAuth (`nativeSession: true` on deletion
intents). Deploy AppView with migration 157 before releasing these clients.
AppView redirects the dedicated browser session to the configured HTTPS URL
on `app.craftsky.social`. Sign-in, registration and consent use
`/auth/complete`. Only deletion uses `/account-deletion/reauth-complete`.
Flutter still exchanges the device-bound code and confirms the stored receipt.

Unsupported browsers and older iOS versions use the verified-link page.
After a native failure, the next request for that operation uses the external
browser with a fresh authorization URL. A failed request or browser launch
keeps that fallback available. Closing the session voluntarily clears pending UI.
Browser-only sign-ins continue to use `/auth/browser/complete`.

Android buffers a restored Auth Tab result in memory until the Flutter router
is mounted. Android saves only the path, purpose and attempt identifier. A
restored cancellation or failure clears the matching attempt or requests
cancellation of the matching deletion job. The secure session registry tracks the SHA-256 digest of the
unique PAR request URI. AppView includes the same base64url digest in each
mobile handoff code and hashes the entire code for redemption. A superseded
callback cannot stage a session. Web and loopback codes stay unchanged.

If cancellation of an unconfirmed deletion fails, the app retains the job
and retries cancellation every 15 seconds while running, including after a
restart. Account settings also offers manual retry. AppView records a cancellation
receipt in the same transaction until the original intent expires. Retrying
the same job as the same owner returns 204 even if the first response was lost.
An accepted deletion still returns 409. Acceptance is never retried.

Before release, exercise all five flows with a production-signed build,
including cancellation, interrupted exchange, and returning after process
recreation. Check that native approval dismisses the browser without another
tap and that fallback requires Open CraftSky. The AppView counter
`craftsky_appview_oauth_completion_events_total` counts native and verified
callbacks, successful exchanges and confirmations. Retries can repeat events.
Deletion uses its own proof and does not contribute exchanges or confirmations.

Smoke tests (synthetic values should open the app and then fail closed):

```bash
# iOS simulator
xcrun simctl openurl booted \
  'https://app.craftsky.social/auth/complete?code=test-code'

# Android emulator
adb shell am start -W -a android.intent.action.VIEW \
  -d 'https://app.craftsky.social/auth/complete?code=test-code' \
  social.craftsky.app
```

Publishing the domain-association files is a release gate:

- `https://app.craftsky.social/.well-known/assetlinks.json` must authorize
  `social.craftsky.app` with the SHA-256 fingerprint of the real Android release
  signing certificate. The release fingerprint is not stored in this repo and
  must not be replaced with a debug-keystore fingerprint.
- `https://app.craftsky.social/.well-known/apple-app-site-association` must
  include `B6YZZCUZWS.social.craftsky.app` in `webcredentials.apps` for the
  HTTPS authentication session. Publish this before the iOS release and verify
  Apple's cached copy. The same app's Universal Links cover `/`, `/search/advanced`,
  `/auth/complete`, `/account-deletion/reauth-complete`, `/posts/*` and
  `/profiles/*`. The Apple App ID
  and release provisioning profile must also enable Associated Domains.

The files must be served directly by the canonical HTTPS host with the content
types required by Android and Apple. Confirm ownership/deployment of
`app.craftsky.social`, publish both files, and verify them on release-signed
physical devices before release.

### Local development OAuth

Debug builds register the code-only `craftsky-dev` scheme without adding it to
Profile or Release artifacts. Local AppView enables the matching server
capability through `APPVIEW_ENABLE_DEV_OAUTH_SCHEME=true`. Opt the Flutter debug
build in explicitly:

```bash
flutter run --dart-define=CRAFTSKY_DEV_OAUTH_SCHEME=true
```

Login then returns through
`craftsky-dev:///auth/complete?code=...`; account-deletion reauthentication
returns through
`craftsky-dev:///account-deletion/reauth-complete?job-id=...&proof=...`.
Neither URL carries a CraftSky session bearer. Without the Dart define, debug
builds continue to request verified HTTPS links. AppView rejects the server
flag in production, and the release platform manifests contain no custom OAuth
scheme.
