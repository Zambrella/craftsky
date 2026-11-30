# Flutter App Config

Flutter app runtime configuration is passed at build time with
`--dart-define-from-file`. The Dart code reads these values with
`String.fromEnvironment` and `bool.fromEnvironment`.

Local `.env` files are ignored by git. Start with:

```bash
just app-env-init
```

That creates:

- `app/config/.env.development.local` for iOS simulator.
- `app/config/.env.development-android.local` for the Android emulator.

Build config files must be created explicitly from their examples:

```bash
cp app/config/.env.production.local.example app/config/.env.production.local
```

Video selection is enabled in the standard and project composers without a
client feature flag. Provider eligibility and media limits still apply.

`SENTRY_DSN` is public client configuration once the app is shipped, but keep it
out of committed examples. `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, and
`SENTRY_PROJECT` are build/upload credentials for Sentry symbolication and must
come from CI secrets or your shell environment, not from these app config files.

`REVENUECAT_IOS_PUBLIC_KEY` and `REVENUECAT_ANDROID_PUBLIC_KEY` are public SDK
keys, not RevenueCat secret API keys. Leave them blank to disable billing safely
for that platform. Never place a RevenueCat secret server key in app config.

The production build profile example sets `SUBSCRIPTIONS_ENABLED=true`. Apply
that value to existing local production profiles and supply both public SDK keys
before building a subscription-enabled release. Verify purchases and paid
access on both native platforms. A build with `SUBSCRIPTIONS_ENABLED=false`
hides the subscription callout and route, shows “Coming soon” for Plus actions,
and leaves RevenueCat disabled. AppView authorizes paid-feature access.

Local native debug builds may opt into RevenueCat Test Store by setting
`REVENUECAT_TEST_STORE_PUBLIC_KEY` and `REVENUECAT_USE_TEST_STORE=true`. Release
builds ignore that opt-in and always select the matching Apple or Google public
key. Test Store keys must never be used for a release build.

The `app-build-ios`, `app-build-ipa`, `app-build-apk`, and
`app-build-appbundle` recipes require Sentry to be enabled in the selected app
config and require all three upload credentials. They build with obfuscation and
split debug information, then upload native symbols, Dart symbols, the
obfuscation map, and source context to Sentry. The recipe fails if either the
build or upload fails.
