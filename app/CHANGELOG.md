# App Changelog

## 1.21.0+34 - 2027-01-01

- fix(auth): surface failed iOS web authentication sessions and allow retry
- feat(auth): complete mobile OAuth in native sessions and recover interrupted attempts
- fix(android): recover cancelled and failed Auth Tabs by attempt after recreation
- feat: share project photos as 4:5 cards on mobile and web
- fix: flatten transparent project photos and verify share failure privacy
- feat: offer profile card sharing in Instagram settings and after suggestions
- fix: recover Instagram import history and use the shared card dialog
- fix(composer): retry transient photo uploads and identify failed photos
- fix(composer): refresh draft uploads and honour gateway retry delays
- fix(app): mark all notifications read on pull to refresh
- fix(app): suppress refresh success when marking notifications read fails
- feat: add shareable project collections across CraftSky
- fix: preserve collection selections, improve recovery and streamline gallery reads
- feat: choose collections from the project composer toolbar
- Move project membership editing into the owner menu and themed sheet
- Guard queued collection writes against suspension and recover by original project key
- Isolate Flutter profile and project widget tests from collection network requests
- Support scheduled video posts on mobile and web with processing at publication time
- Bound scheduled video transfers and reject unsupported covers before scheduling
- Add official CraftSky challenge feeds, sharing and project entry on mobile and web
- Align challenge tags with publication limits and return expired web entries to details
- fix(app): restore published post threads without a route cast failure
- fix: address production crashes and public browsing failures and improve Sentry diagnostics
- fix(video): classify native failures during pending seeks on both platforms
- fix(ci): keep deletion fixtures live and omit frame evidence without a stack

## 1.20.2+33 - 2026-12-21

- fix(auth): use iOS web authentication sessions and recover interrupted browser sign-ins
- fix(app): route CraftSky root links to Home
- fix(app): use the typed feed route for in-app Home links
- fix(android): resume video replay and seeking after completion

## 1.20.1+32 - 2026-12-20

- fix(web): stage verified Worker builds for Wrangler preview uploads
- fix(app): open external website root links on Home during startup and resume
- fix(android): recover stalled video replay without rebuilding on every replay

## 1.20.0+31 - 2026-12-19

- feat(search): add advanced search filters
- feat(search): preserve keyword phrases and improve relevance
- feat(search): use independent keyword matching
- fix(composer): explain image upload timeouts
- test(flutter): account for composer craft selection and advanced search results
- Fix project pattern link validation on web and mobile
- chore(flutter): upgrade to the stable channel
- chore(app): upgrade Flutter stable dependencies
- test(flutter): verify video alt limits independently of Bluesky schema
- fix(search): restore post actions and remove deleted results
- feat(profile): add independent Bluesky profile sync options
- fix(auth): keep sign-in buttons visible with keyboard open
- feat(profile): add Bluesky profile sync options
- fix(languages): default untagged posts to English
- fix(posts): route back navigation to the feed
- fix: preserve profile sync and search history compatibility for older clients

## 1.19.0+30 - 2026-12-16

- feat: add private in-app feedback and standalone child safety reporting
- fix(dev): use the pinned Flutter SDK for app-run recipes
- feat: offer in-app safety reports and UserInput from the Feedback menu
- style: use shared CraftSky dialogs and fields for safety reports
- chore(android): refresh Gradle problems report
- test: align guest navigation and Settings with in-app Feedback

## 1.18.0+29 - 2026-12-14

- docs(safety): welcome political and social expression
- fix(video): stabilize native playback and replay
- feat(chat): add replies, reactions, and richer messaging
- feat(home): add customizable home feeds
- test(flutter): supply home feed preferences in router fixtures
- feat(projects): add cross-stitch as a project craft
- fix: report project publish validation failures
- fix(observability): improve production issue diagnostics
- feat(projects): add Bluesky cross-posting for project updates
- feat(settings): add Help Centre links across clients
- fix(chat): improve message actions and reactions

## 1.17.0+28 - 2026-12-09

- fix(profile): show posts first on business profiles
- feat(settings): gate profile customization saves
- feat(projects): link posts to project history
- feat(projects): link project posts and show project history
- feat(instagram-import): add a posts export guide
- fix(instagram): remove unused Flutter import
- fix(app): allow two minutes for composer image uploads
- fix(profile): remove rounded share card corners
- fix(theme): match input placeholders to web colors
- feat(projects): show linked posts in project timelines
- test(app): drop removed project name hint expectation
- fix(profile): paginate pinned project updates consistently
- fix(feed): allow photos in comments and replies
- test(feed): wrap project pagination fixture
- fix(video): start Android playback after view initialization

## 1.16.2+27 - 2026-12-01

- fix(subscriptions): ignore retired shared entitlement
- fix(profile): use the latest business record version
- fix(search): expose reporting on search results
- fix(auth): show sign-in failures inside guest dialogs
- fix(auth): resolve welcome dialog analyzer diagnostics

## 1.16.1+26 - 2026-11-30

- Check pending subscription status more frequently so plans become available sooner.
- Fix opening the subscription paywall on Android.

## 1.16.0+25 - 2026-11-30

- Enable Plus and Business subscriptions in the iOS and Android release builds.
- Show how to manage subscriptions and improve billing status across devices.
- Apply subscription access consistently across paid features.

## 1.15.1+24 - 2026-11-26

- fix(search): show recent avatars and limit history to ten
- feat(search): order trending tags by saved craft preference
- docs(online-safety): consolidate launch readiness records
- fix(composer): keep reply submit action visible
- fix(composer): keep reply context visible while typing

## 1.15.0+23 - 2026-11-25

- feat(projects): expand craft-specific project details and filters
- fix(app): resolve Flutter checks for project composer

## 1.14.1+22 - 2026-11-24

- fix(android): use native playback for local video previews

## 1.14.0+21 - 2026-11-22

- feat(web): add a generated project schema explorer
- chore(release): app 1.13.1+20
- feat(video): add custom thumbnail selection and upload
- fix(chat): preserve failed message recovery across clients
- style(chat): wrap draft restoration comment
- fix(chat): keep send action visible with keyboard
- test(chat): use the keyed send action finder
- feat(profile): default to posts tab
- fix(notifications): harden cross-client notification handling
- perf(chat): preload conversations and bound sync refreshes
- fix(observability): preserve safe failure details across clients
- fix(notifications): fence stale opens and push deliveries
- fix(notifications): enforce active lease validation
- fix(router): return to home on Android back

## 1.13.1+20 - 2026-11-18

- fix(navigation): hide feedback links on Android

## 1.13.0+19 - 2026-11-17

- feat(social): link plain text profile bios
- feat(profile): add visitor follower and following lists
- fix(instagram-migration): show export help after verification
- fix(feed): preserve post anchor when collapsing body
- fix(posts): preserve selected carousel image in details
- fix(media): preserve image framing across clients
- feat(catalog): add navy, turquoise, and teal colors
- feat(app): add native sharing for profile and record links
- test(app): update navigation callback assertions
- feat(profile): add animated profile share card mockup
- feat(profile): add tilt-lit craft foil share cards
- feat(profile): share animated profile cards as PNG
- fix(composer): trim submitted text before generating facets
- feat(composer): limit posts to ten hashtags
- test(profile): verify share card error reporting
- fix(feed): preserve scroll position during refresh
- fix: preserve loaded content during background refreshes
- feat(subscriptions): add custom Plus tier icon
- fix(subscriptions): clarify tier benefit summaries
- fix(subscriptions): keep plus action icon within its size
- feat(subscriptions): refine active billing and assignment UI
- feat(settings): show account hosting provider details
- feat(profile): add colour options and shader backgrounds
- feat(profile): add reference-inspired shader backgrounds
- chore(repo): optimize checks and client performance
- chore(app): harden Riverpod lifecycles and enable linting
- feat(subscriptions): support independent billing accounts
- fix(observability): report consumed failures across app flows
- feat(docs): add searchable change archive
- fix(subscriptions): guard purchases by store ownership
- feat(subscriptions): add complimentary access grants
- feat(subscriptions): add embedded checkout and web paywalls
- feat(subscriptions): open paywalls from locked features
- feat(subscriptions): expand cross-client subscription and business parit
- feat(business): add product photo carousels
- feat(profile): show business identity icons across clients
- fix(subscriptions): harden billing lifecycle and access handling
- feat(profile): retire textures and decorate recent searches
- test(ci): stabilize business and subscription regression checks
- test: stabilize timezone and timestamp assertions
- fix(app): improve form and composer keyboard actions

## 1.12.0+18 - 2026-11-10

- fix(notifications): retain cold-start DM lookups
- feat(web): add server-rendered public pages
- feat(web-client): add authenticated browser app parity
- feat(web-client): align app interactions with native references
- feat(web-client): add preview upload and manual promotion workflow
- fix(ci): resolve Flutter lint and Go module checks
- feat(web-client): move authenticated routes to root
- feat(web-client): add tagged release and preview promotion flow
- feat(video): add Bunny Stream development integration
- feat(video): accept QuickTime MOV uploads via Bunny
- fix(web-client): harden recovery and restore release checks
- feat(stats): add public CraftSky statistics page
- fix(video): show previews in quotes and saved posts
- feat(composer): enable local video previews
- fix(video): extend upload finalization deadlines
- feat(video): cancel Bunny uploads safely
- test(video): tidy Bunny and video test formatting
- feat(guest-browsing): enable public content exploration
- feat(feed): add extended network timeline
- feat(browsing): expand logged-out content exploration
- feat(moderation): allow guests to submit content reports
- fix(profile): localize craft chips from lexicon IDs
- chore(app): remove Flutter web support
- fix(search): align recent and hashtag result rows
- fix(observability): preserve actionable production diagnostics
- test(app): align Sentry config checks with mobile targets
- feat(instagram-import): style help links as buttons
- fix(profile): overlay stats for accepted publications
- feat(profile): add likes links to comment menus
- fix(links): route canonical CraftSky links internally
- feat(profile): show avatar in navigation
- test: scope discovery avatar count to member section
- chore(test): reorder profile comment test imports
- feat(video): enforce PDS blob limits for Bunny uploads
- feat(auth): show Atmosphere logos beside handle fields
- feat(auth): display full-color Atmosphere icons
- feat(safety): add go-live safety and moderation controls
- test(app): align launch safety expectations
- chore(config): centralize AppView secret management
- feat(config): separate local credentials from app settings
- refactor(config): move local env files into component config dirs
- feat(config): isolate client settings by build mode
- chore(docs): reorganize project documentation
- fix(app): stabilize chat and feed journeys
- fix(social): preserve replies and improve feed media labels
- test(web): assert sponsored post tooltip copy

## 1.11.1+17 - 2026-11-01

- fix(chat): refresh unread state after reads and pushes
- fix(app): keep dialogs above the keyboard
- fix(navigation): hide drawer button outside drawer scope

## 1.11.0+16 - 2026-11-01

- feat(chat): add direct messaging with consent and account-bound sync
- feat(chat): polish direct messaging experience
- feat(profile): add shared Bluesky profile links
- feat(profile): improve profile link editing and display
- fix(profile): confirm external link opens
- feat(time): show compact dates for older posts
- fix(search): disable autocorrect and suggestions
- fix(projects): hide unavailable embroidery subtype filter
- fix(account-deletion): report failures and allow expired intent retries
- fix(feed): preserve optimistic interactions across project navigation
- fix(feed): keep rapid post interactions independent
- fix(feed): show full reply target preview
- feat(image): add basic photo editing across composer and profile flows
- test(patrol): verify photo rotation in live smoke journey
- feat(quote): preserve selected image in quote previews
- feat(onboarding): support profile links
- feat(chat): refine messaging session and conversation flows
- feat(projects): label knitting finished size as size made
- test(projects): assert renamed size field ordering
- feat(chat): improve direct messaging experience
- feat(chat): delete sent messages for self
- feat(chat): add link sharing and session-wide sync
- fix(chat): preserve inbox state when returning from conversations
- feat(select-inputs): add clear actions for optional selections
- fix(app): keep autocomplete suggestions above keyboard
- test(select-inputs): account for optional clear controls
- test(feed): include chat sharing in post menu
- feat(home): unify following and project feeds

## 1.10.0+15 - 2026-10-28

- fix(projects): restore saved status in project drafts
- feat(feed): show an alt text badge on described images
- feat(notifications): highlight new activity until leaving the page
- fix(composer): preserve alt text editing state
- fix(projects): persist self-drafted pattern toggle
- test(router): expect notification list refresh after return
- test(notifications): expect visit refreshes across settings route
- feat(composer): add keyboard dismissal action
- feat(composer): morph submit action into keyboard dismiss button
- test: find scheduled submit button inside animated wrapper
- fix(projects): clarify design labels
- fix(profile): keep craft reorder controls from toggling selection
- fix(router): keep hashtag search in authenticated shell
- feat(profile): add back-to-top scrolling
- feat(projects): add editing for selected materials
- refactor(profile): remove compact profile presentation
- feat(profile): add avatar hero navigation
- feat(profile): animate identity details from compact profile
- feat(profile): fade profile details in reading order
- fix(projects): retain independent craft tab scroll state
- fix(router): make top-level pages navigation branches
- feat(images): preload adjacent carousel images
- test(router): provide scope for image gallery navigation
- feat(posts): add published post editing
- fix(app): preserve pending material edits on navigation
- feat(notifications): add event badges and reply context
- fix(notifications): retain list state during profile navigation
- feat(post-edit): support editing published posts
- fix(projects): restore typed style selections and pattern names
- fix(observability): preserve full logs in iOS console
- test(patrol): cover post editing in live smoke journey
- fix(observability): preserve safe Sentry diagnostics

## 1.9.0+14 - 2026-10-23

- test(app): add Patrol account post flow
- test(e2e): support iOS account post flow
- fix(drafts): support the configured image limit
- feat(service-status): add versioned notice flows
- fix(media): accept images with appended data
- docs(media): clarify JPEG trailing-data validation
- fix(observability): improve Sentry triage diagnostics
- fix(instagram-import): replace Android export picker with file_picker
- fix(app): dismiss composer keyboard on post submission
- feat(projects): add duration field to project composer
- feat(service-status): gate messages on account readiness
- feat(app): let users reorder preferred crafts
- fix(service-status): navigate from router builder
- fix(feed): keep like feedback centered in visible post
- test(app): assert preferred crafts follow profile order
- feat(notifications): show text previews in notifications
- fix(onboarding): keep avatar change action available
- fix(profile): place avatar border outside the photo
- fix(languages): prefer English as primary when available
- fix(feed): refresh on Home reselection
- fix(notifications): sync follow buttons with profile state
- feat(feed): explain post types on first use
- feat(feed): limit fullscreen alt text with expansion
- refactor(profile): unify compact identity layouts
- fix(profile): constrain identity badge width
- feat(notifications): show unified actor identity
- feat(feed): open post comments from comment actions
- fix(tests): isolate flaky integration and migration setup

## 1.8.0+13 - 2026-10-20

- feat(projects): add multi-craft discovery and search
- fix(feed): preserve scroll position after image pinch
- fix(observability): preserve safe Sentry issue diagnostics
- fix(composer): restore additional craft selections
- feat(settings): add feedback link
- fix(android): match Craftsky HTTPS links without path filters
- test(android): accept all verified HTTPS link paths

## 1.7.5+12 - 2026-10-19

- fix(notifications): open reply threads at their root
- feat(feed): add quote action to thread repost menu
- fix(app): handle profile image upload failures
- chore(app): drop unsupported desktop platform targets
- fix(profile): report unexpected photo upload failures

## 1.7.4+11 - 2026-10-16

- fix(justfile): create obfuscation map directory

## 1.7.3+10 - 2026-10-16

- docs(release): separate tests from store builds
- fix(ios): preserve Rive symbols and use Flutter renderer
- chore(release): app 1.7.2+9
- test(app): prepare Rive libraries before test runs

## 1.7.2+9 - 2026-10-16

- fix(app): use Rive renderer for yarn refresh animation
- fix(app): use supported font weights
- fix(app): fall back to Flutter renderer in headless tests

## 1.7.1+8 - 2026-10-16

- build(android): apply Kotlin plugin to app

## 1.7.0+7 - 2026-10-16

- feat(discovery): add desktop sidebar recommendations
- docs: add contributor guidance and issue templates
- feat(app): add animated publishing indicator
- feat(branding): update logos across apps and web
- feat(feed): animate post likes with a stitched heart
- refactor(composer,ops): extract shared submission flows and add status C
- feat(profile): celebrate successful follows with Rive animation
- feat(app): add yarn pull-to-refresh animation
- feat(refresh): add a theme-aware curved yarn strand
- fix(observability): retain full sanitized Flutter stacks
- fix(instagram): stabilize suggestion follow acceptance
- feat(settings): add a dedicated privacy settings page
- fix(app): align summary media layout with post previews
- fix(observability): classify expected cancellations and auth failures
- feat(text-inputs): enforce record text limits
- test(profile): cover over-limit name editing behavior

## 1.6.0+6 - 2026-10-14

- fix(profile): avoid mutating cached profiles after save
- fix(profile): retain accepted fields during refresh

## 1.5.0+5 - 2026-10-14

- feat(feed): add discovery actions to empty feed
- feat: upload immediate images directly to PDS with scoped authorization
- feat(instagram-migration): add export guide
- chore(ios): update Firebase package pins
- feat(auth): request granular OAuth permissions
- fix(onboarding): retain image picker during avatar upload
- fix(profile): enforce Bluesky profile image limits
- fix(profile): preserve cached fields after profile saves
- feat(media): allow up to eight photos per post
- fix(app): show hover state on select inputs

## 1.4.0+4 - 2026-10-13

- feat: add online safety launch readiness controls
- feat(safety): allow private beta with documented safety gaps
- chore(release): app 1.3.0+3
- feat(web): add versioned Cloudflare Worker deployments
- chore(ios): declare no non-exempt encryption
- feat(service-status): add maintenance and announcement screens
- feat(search): improve relevance and typo matching
- feat(search): preserve representative hashtag spelling
- feat(profile): show mutual followers on a full page
- fix(profile): fit long display names in identity
- feat(profile): add compact new post button
- feat(app): show profile photos in mention suggestions
- feat(app): show progress on async actions
- fix(app): handle expected provider lifecycle cancellations
- fix(observability): suppress expected account cancellations
- feat(observability): add optional error reporting consent
- feat(notifications): filter notifications by category
- fix(profile): add bottom safe-area padding to tabs
- feat(app): show sort option icons with checkmarks
- fix(search): select results tab from query prefix
- feat(sharing): add copy links for posts, profiles, and events
- test(feed): cover copy link context menu item
- refactor(auth): centralize account operation guards
- feat(projects): prioritize preferred crafts
- feat(composer): add photo details route
- chore(app): upgrade Flutter and Dart dependencies
- fix(atproto): align protocol handling and PDS retries
- fix(observability): lower known cancellation log severity
- feat(projects): gate scheduling behind Plus access
- test(projects): expect scheduling subscription lock

## 1.3.0+3 - 2026-10-08

- fix(release): push tagged releases without confirmation prompt
- chore: ios config
- fix(app): inherit themed settings icon colours
- fix(app): preserve notification follow providers during requests
- fix: recover business profile saves and preserve existing data
- feat: improve logging and error reporting with simpler privacy boundaries
- Use loopback URLs for local Android AppView access
- refactor: simplify diagnostics with native Sentry integrations
- feat(auth): add login handle suggestions with avatar overlay
- fix: improve diagnostic context and retry severity
- fix: stabilize Sentry log test and clear staticcheck

## 1.1.0+2 - 2026-09-30

- Share photos, projects, and posts with other textile crafters; browse projects by craft, materials, and pattern details.
- Follow makers, join conversations, and discover posts through search, profiles, and a chronological feed.
- Save posts in folders, customize your profile, and manage notifications and account settings.
- Improved sign-in, navigation, image viewing, and post interactions, with fixes for feed refresh and comment threads.

Release history before local release automation is represented by Git tags.
