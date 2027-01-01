# AppView Changelog

## 1.13.0 - 2027-01-01

- fix(appview): send Bluesky cross-posts while project indexing is pending
- test(appview): cover delayed Bluesky cross-posts through the HTTP handler
- feat: add shareable project collections across CraftSky
- fix: preserve collection selections, improve recovery and streamline gallery reads
- Guard queued collection writes against suspension and recover by original project key
- Align collection declarations and Tap release checks, and format web styles
- Support scheduled video posts on mobile and web with processing at publication time
- Bound scheduled video transfers and reject unsupported covers before scheduling
- Add official CraftSky challenge feeds, sharing and project entry on mobile and web
- Align challenge tags with publication limits and return expired web entries to details
- Update Goldmark to v1.7.17 for GO-2026-5320
- fix: address production crashes and public browsing failures and improve Sentry diagnostics

## 1.12.0 - 2026-12-24

- Index confirmed PDS writes immediately and reconcile Tap observations and pending writes.
- Support native OAuth completion and cancellation retries.
- Run the indexing migration after the prior singleton stops.

## 1.11.1 - 2026-12-21

- fix(web): stage verified Worker builds for Wrangler preview uploads
- fix(appview): resize oversized project covers for Bluesky link cards
- fix(auth): use iOS web authentication sessions and recover interrupted browser sign-ins

## 1.11.0 - 2026-12-19

- feat(search): add advanced search filters
- feat(search): preserve keyword phrases and improve relevance
- fix(search): preserve phrase and synonym boundaries
- feat(search): use independent keyword matching
- fix(appview): avoid migration 147 collision with standalone feedback
- fix(composer): explain image upload timeouts
- chore(toolchain): upgrade stable runtimes and dependencies
- feat(profile): add independent Bluesky profile sync options
- feat(profile): add Bluesky profile sync options
- feat(tap): constrain local repository tracking
- fix(languages): default untagged posts to English
- test(lexicon): update actor profile contract fields
- test(appview): update fixtures for profile sync migrations
- fix: preserve profile sync and search history compatibility for older clients

## 1.10.6 - 2026-12-16

- Limit console test contention during AppView Docker builds (#482)

## 1.10.5 - 2026-12-16

- Accept standalone safety concerns, child safety reports, bug reports and feedback in the moderation queue (#475).

## 1.10.4 - 2026-12-16

- fix(appview): measure median lag across five consecutive Tap relay events (#476)

## 1.10.3 - 2026-12-16

- Report measured Tap relay lag to Sentry (#474)

## 1.10.2 - 2026-12-16

- Monitor Tap relay lag and align production with the European relay

## 1.10.1 - 2026-12-14

- fix(images): accept verified Bluesky public blob redirects

## 1.10.0 - 2026-12-14

- feat(chat): add replies, reactions, and richer messaging
- fix(ci): update AppView Go security pins
- fix(ci): patch go-jose in AppView release binaries
- feat(home): add customizable home feeds
- feat(projects): add cross-stitch as a project craft
- fix(appview): renumber cross-stitch projection migration
- fix: report project publish validation failures
- fix(observability): improve production issue diagnostics
- feat(projects): add Bluesky cross-posting for project updates

## 1.9.1 - 2026-12-10

- fix(account-deletion): accept empty mobile intent requests

## 1.9.0 - 2026-12-09

- feat(projects): link posts to project history
- feat(projects): link project posts and show project history
- feat(projects): show linked posts in project timelines
- fix(chat): report sustained sync failures
- fix(profile): paginate pinned project updates consistently
- fix(appview): reduce relevance search overhead
- fix(ingestion): reconcile large repositories within bounded memory

## 1.8.1 - 2026-12-08

- fix(auth): accept equivalent media OAuth scopes

## 1.8.0 - 2026-12-07

- feat(billing): grant launch Plus to eligible new accounts

## 1.7.3 - 2026-12-01

- fix(auth): bind account deletion OAuth authority

## 1.7.2 - 2026-12-01

- fix(subscriptions): ignore retired shared entitlement
- fix(subscriptions): include Apple sandbox access in production

## 1.7.1 - 2026-11-30

- Deploy AppView with the rotated RevenueCat credential for first-time billing account reconciliation.

## 1.7.0 - 2026-11-30

- feat(web-client): integrate Instagram post imports
- fix(observability): retain safe triage context for failures
- feat(instagram-import): integrate imports with post composers
- fix(appview): use idiomatic Instagram reimport error
- fix(subscriptions): reconcile billing operations by account
- fix(paid-features): enforce access across premium features

## 1.6.1 - 2026-11-26

- fix(search): show recent avatars and limit history to ten
- fix(appview): notify recipients added by post edits
- docs(online-safety): consolidate launch readiness records
- feat(moderation): preserve evidence from moderation cases
- fix(appview): classify case evidence diagnostics as private

## 1.6.0 - 2026-11-25

- feat(projects): expand craft-specific project details and filters

## 1.5.0 - 2026-11-22

- fix(api): log profile save rejections
- feat(web): add a generated project schema explorer
- feat(video): add custom thumbnail selection and upload
- fix(profile-links): resolve streamed icons and generate valid rkeys
- fix(notifications): harden cross-client notification handling
- perf(chat): preload conversations and bound sync refreshes
- fix(observability): preserve safe failure details across clients
- fix(notifications): fence stale opens and push deliveries
- fix(notifications): enforce active lease validation

## 1.4.0 - 2026-11-17

- feat(profile): add visitor follower and following lists
- feat(catalog): add navy, turquoise, and teal colors
- chore(routes): add follower diagnostics entries
- fix(ci): upgrade Go to 1.27.4 for release gate
- feat(composer): limit posts to ten hashtags
- feat(settings): show account hosting provider details
- feat(profile): add colour options and shader backgrounds
- fix(settings): repair provider accessibility and fixture inventory
- feat(profile): add reference-inspired shader backgrounds
- chore(repo): optimize checks and client performance
- chore(app): harden Riverpod lifecycles and enable linting
- feat(subscriptions): support independent billing accounts
- fix(observability): report consumed failures across app flows
- fix(observability): preserve causes across failure diagnostics
- feat(docs): add searchable change archive
- fix(subscriptions): guard purchases by store ownership
- feat(subscriptions): add complimentary access grants
- feat(subscriptions): add embedded checkout and web paywalls
- feat(subscriptions): expand cross-client subscription and business parit
- feat(business): add product photo carousels
- fix(subscriptions): harden billing lifecycle and access handling
- feat(profile): retire textures and decorate recent searches
- chore(subscriptions): normalize checkout errors
- test: stabilize timezone and timestamp assertions
- chore(render): enable production subscription billing
- chore(render): enable production billing configuration

## 1.3.2 - 2026-11-10

- fix(privacy): require explicit opt-out from guest visibility

## 1.3.1 - 2026-11-10

- fix(stats): count active records in aggregate totals

## 1.3.0 - 2026-11-10

- feat(web-client): move authenticated routes to root
- feat(web-client): add tagged release and preview promotion flow
- fix(web-client): provide safe social share images
- feat(video): add Bunny Stream development integration
- fix(web-client): recover autocomplete and handle missing crafts
- feat(video): add Bunny uploads and hosted web playback
- fix(web-client): harden recovery and restore release checks
- feat(stats): add public CraftSky statistics page
- fix(appview): classify public stats diagnostics
- fix(video): show previews in quotes and saved posts
- fix(video): extend upload finalization deadlines
- feat(video): cancel Bunny uploads safely
- test(video): tidy Bunny and video test formatting
- feat(guest-browsing): enable public content exploration
- feat(feed): add extended network timeline
- feat(browsing): expand logged-out content exploration
- feat(moderation): allow guests to submit content reports
- chore(app): remove Flutter web support
- fix(search): align recent and hashtag result rows
- fix(observability): preserve actionable production diagnostics
- fix(appview): align report reason constraints with intake
- feat(video): enforce PDS blob limits for Bunny uploads
- test: isolate release fixtures from video provider defaults
- feat(safety): add go-live safety and moderation controls
- test(safetyalerts): use named redirect status constant
- chore(config): centralize AppView secret management
- feat(config): separate local credentials from app settings
- refactor(config): move local env files into component config dirs
- feat(config): isolate client settings by build mode
- chore(docs): reorganize project documentation
- fix(app): stabilize chat and feed journeys
- chore(appview): use Instagram DM deep link

## 1.2.0 - 2026-11-04

- feat(web): add server-rendered public pages
- feat(web-client): add authenticated browser app parity
- feat(web-client): add preview upload and manual promotion workflow
- fix(ci): resolve Flutter lint and Go module checks

## 1.1.1 - 2026-11-01

- fix(chat): refresh unread state after reads and pushes

## 1.1.0 - 2026-11-01

- feat(chat): add direct messaging with consent and account-bound sync
- feat(chat): polish direct messaging experience
- feat(profile): add shared Bluesky profile links
- chore: Disabled Sentry Metrics in dev
- fix(appview): include projects in recent post count
- feat(quote): preserve selected image in quote previews
- feat(appview): auto-approve images in development
- feat(chat): refine messaging session and conversation flows
- feat(chat): improve direct messaging experience
- fix(search): filter projects by primary craft
- feat(chat): delete sent messages for self
- fix(auth): verify optional chat OAuth scopes

## 1.0.20 - 2026-10-28

- feat(notifications): highlight new activity until leaving the page
- fix(appview): show all languages in profile feeds
- feat(posts): add published post editing
- fix(render): enable link previews in production
- feat(post-edit): support editing published posts
- fix(observability): preserve safe Sentry diagnostics

## 1.0.19 - 2026-10-23

- test(app): add Patrol account post flow
- fix(auth): activate onboarding before issuing handoff
- test(e2e): support iOS account post flow
- feat(service-status): add versioned notice flows
- fix(observability): improve Sentry triage diagnostics
- fix(app): dismiss composer keyboard on post submission
- feat(notifications): show text previews in notifications
- test(observability): expand push privacy fixture schema
- refactor(profile): unify compact identity layouts
- fix(tests): isolate flaky integration and migration setup

## 1.0.18 - 2026-10-20

- feat(projects): add multi-craft discovery and search
- feat(posts): preserve reserved craft metadata
- fix(observability): preserve safe Sentry issue diagnostics
- fix(composer): restore additional craft selections
- fix(auth): hand off Android OAuth completion to the app

## 1.0.17 - 2026-10-19

- test(release): skip Flutter tests in app preflight
- test(app): prepare Rive libraries before test runs
- fix(justfile): create obfuscation map directory
- fix(notifications): open reply threads at their root
- chore(app): drop unsupported desktop platform targets
- chore(render): enable moderation admin configuration
- fix(operatorconsole): add staged OAuth failure diagnostics

## 1.0.16 - 2026-10-16

- feat(discovery): add desktop sidebar recommendations
- docs: add contributor guidance and issue templates
- feat(branding): update logos across apps and web
- fix: honor lexicon image limit during post ingestion
- feat(moderation): add operator console and sessions
- refactor(composer,ops): extract shared submission flows and add status C
- fix(ops): count due notification retries in status
- fix(instagram): stabilize suggestion follow acceptance
- feat(moderation-console): expand operator workspaces
- fix(observability): classify expected cancellations and auth failures
- feat(moderation): add version-aware contextual previews
- fix(observability): preserve provider failure diagnostics
- feat(text-inputs): enforce record text limits

## 1.0.15 - 2026-10-15

- feat: upload immediate images directly to PDS with scoped authorization
- feat(auth): request granular OAuth permissions
- fix(profile): enforce Bluesky profile image limits
- feat(media): allow up to eight photos per post

## 1.0.14 - 2026-10-13

- feat: add online safety launch readiness controls
- feat(safety): allow private beta with documented safety gaps
- feat(web): add versioned Cloudflare Worker deployments
- feat(service-status): add maintenance and announcement screens
- build(appview): update Go toolchain and check tools
- feat(search): improve relevance and typo matching
- test(api): load search migrations lazily
- feat(search): preserve representative hashtag spelling
- test(scheduledposts): stabilize concurrent reupload cleanup test
- fix(observability): suppress expected account cancellations
- feat(notifications): filter notifications by category
- feat(ingestion): project post notifications independently
- feat(projects): prioritize preferred crafts
- test(appview): verify RevenueCat provider failure logging
- fix(atproto): align protocol handling and PDS retries

## 1.0.13 - 2026-10-08

- chore(release): AppView 1.0.11
- fix: preserve onboarding session authority and add revocation CLI
- feat(appview): expose cached Tap telemetry in healthz
- fix(appview): embed timezone data for business events
- fix: avoid demo seed identity handle collisions
- fix: recover business profile saves and preserve existing data
- test: allow database setup in registration deadline regression
- feat: improve logging and error reporting with simpler privacy boundaries
- Use loopback URLs for local Android AppView access
- refactor: simplify diagnostics with native Sentry integrations
- fix: improve diagnostic context and retry severity
- fix: stabilize Sentry log test and clear staticcheck

## 1.0.12 - 2026-10-02

- fix(appview): upgrade OpenTelemetry to address GO-2026-6505
- chore(release): AppView 1.0.11

## 1.0.11 - 2026-10-02

- chore(render): expose Tap diagnostics on loopback
- fix(appview): reconcile missing profiles during OAuth sign-in

## 1.0.10 - 2026-10-01

- fix(appview): revalidate retained sources during repository repair

## 1.0.9 - 2026-10-01

- fix(app): repair iOS release preflight signing check
- fix(release): push tagged releases without confirmation prompt
- fix(appview): journal onboarding profile writes

## 1.0.8 - 2026-09-30

- fix(appview): run and verify production migrations before deploy

## 1.0.7 - 2026-09-30

- feat(appview): add account subscriptions
- feat: unify PDS record mutations
- feat: add profile reposts and harden PDS mutation flow
- fix: harden PDS mutation retries and source projection
- refactor: retire legacy set projection tables
- chore(dev): skip stale Tap cursor replay
- feat(app): add RevenueCat subscriptions and billing UI
- feat: gate subscription features for beta
- fix(appview): mark saved profiles as CraftSky profiles
- fix(app): unify profile account list rows
- feat(dev): run Flutter on physical Android devices
- fix(ci): restore test gates and object store pulls

## 1.0.6 - 2026-09-24

- fix: enable Render SSH shell

## 1.0.5 - 2026-09-23

- fix: reduce health observability bandwidth

## 1.0.4 - 2026-09-17

- refactor: simplify oauth completion styling
- chore: harden mobile release workflow
- test: consolidate Flutter test suite
- chore: add local release toolkit
- test: harden and consolidate Go suite
- fix: make unit checks portable in CI
- test: pin release fixture branch

Release history before local release automation is represented by Git tags.
