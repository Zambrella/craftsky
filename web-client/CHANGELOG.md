# Web Client Changelog

## 1.21.0 - 2027-01-01

- feat: share project photos as 4:5 cards on mobile and web
- fix: flatten transparent project photos and verify share failure privacy
- feat: offer profile card sharing in Instagram settings and after suggestions
- fix: recover Instagram import history and use the shared card dialog
- fix(composer): retry transient photo uploads and identify failed photos
- fix(composer): refresh draft uploads and honour gateway retry delays
- feat: add shareable project collections across CraftSky
- fix: preserve collection selections, improve recovery and streamline gallery reads
- feat: choose collections from the project composer toolbar
- Move project membership editing into the owner menu and themed sheet
- Guard queued collection writes against suspension and recover by original project key
- Align collection declarations and Tap release checks, and format web styles
- Fix authenticated profile collection fixtures and scroll the carousel into view before swiping
- Support scheduled video posts on mobile and web with processing at publication time
- Add official CraftSky challenge feeds, sharing and project entry on mobile and web
- Align challenge tags with publication limits and return expired web entries to details
- fix(web): restore account deletion confirmation after OAuth
- fix(web): recover expired account deletion verification without losing the session
- fix(web): let account settings retry work before hydration
- fix: address production crashes and public browsing failures and improve Sentry diagnostics
- fix(ci): keep deletion fixtures live and omit frame evidence without a stack

## 1.20.1 - 2026-12-21

- fix(web): stage verified Worker builds for Wrangler preview uploads
- fix(auth): use iOS web authentication sessions and recover interrupted browser sign-ins

## 1.20.0 - 2026-12-19

- fix(web): use Worker-compatible redirect handling for service status
- test(web): isolate browsing and authoring flows from live status notices
- feat: add private in-app feedback and standalone child safety reporting
- fix(dev): use the pinned Flutter SDK for app-run recipes
- feat: offer in-app safety reports and UserInput from the Feedback menu
- style: use shared CraftSky dialogs and fields for safety reports
- feat(search): add advanced search filters
- feat(search): preserve keyword phrases and improve relevance
- feat(search): use independent keyword matching
- fix(composer): explain image upload timeouts
- Fix project pattern link validation on web and mobile
- chore(toolchain): upgrade stable runtimes and dependencies
- fix(search): restore post actions and remove deleted results
- test(web): expect uncropped video previews
- feat(profile): add independent Bluesky profile sync options
- feat(profile): add Bluesky profile sync options
- fix(languages): default untagged posts to English
- fix(posts): route back navigation to the feed
- fix: preserve profile sync and search history compatibility for older clients
- test(web): wait for billing reconciliation before activating plan cards
- test(web): read Instagram import profile fixture before browser teardown

## 1.18.0 - 2026-12-14

- feat(chat): add replies, reactions, and richer messaging
- fix(ci): update AppView Go security pins
- feat(web-client): add mobile app store links
- feat(home): add customizable home feeds
- fix(web-client): preserve craft URLs when changing filters
- feat(projects): add cross-stitch as a project craft
- fix: report project publish validation failures
- fix(observability): improve production issue diagnostics
- fix(web): enable spellcheck on text fields
- feat(projects): add Bluesky cross-posting for project updates
- feat(settings): add Help Centre links across clients
- fix(chat): improve message actions and reactions

## 1.17.1 - 2026-12-11

- docs(safety): welcome political and social expression
- fix(web): enforce the profile avatar upload limit

## 1.17.0 - 2026-12-09

- fix(web-client): theme the unfollow action
- test(web-client): load the iPad read receipt before navigation
- fix(profile): show posts first on business profiles
- feat(settings): gate profile customization saves
- test(web-client): wait for product removal to save
- feat(projects): link posts to project history
- feat(projects): link project posts and show project history
- feat(instagram-import): add a posts export guide
- fix(profile): remove rounded share card corners
- feat(projects): show linked posts in project timelines
- fix(profile): paginate pinned project updates consistently

## 1.16.2 - 2026-12-01

- fix(profile): use the latest business record version
- fix(search): expose reporting on search results
- fix(auth): show sign-in failures inside guest dialogs

## 1.16.1 - 2026-11-30

- Show subscription plans during the billing check and refresh checkout availability as soon as the account is current.

## 1.16.0 - 2026-11-30

- Enable Plus and Business subscriptions in the web release candidate.
- Show billing management guidance and keep billing identities in memory.
- Apply subscription access consistently across paid features.

## 1.15.1 - 2026-11-26

- fix(search): show recent avatars and limit history to ten
- feat(search): order trending tags by saved craft preference
- fix(web-status): proxy status polls through same-origin API
- test(web): allow status polling in guest request checks
- docs(online-safety): consolidate launch readiness records
- fix(web-client): remove message input focus outline
- fix(composer): keep reply context visible while typing

## 1.15.0 - 2026-11-25

- feat(projects): expand craft-specific project details and filters
- test(web-client): update project detail expectations

## 1.14.0 - 2026-11-22

- feat(web): add a generated project schema explorer
- feat(video): add custom thumbnail selection and upload
- fix(chat): preserve failed message recovery across clients
- test(web-client): update share link guidance assertion
- fix(web-client): preserve feed tab scroll position
- fix(profile-links): resolve streamed icons and generate valid rkeys
- feat(profile): default to posts tab
- fix(notifications): harden cross-client notification handling
- perf(chat): preload conversations and bound sync refreshes
- fix(observability): preserve safe failure details across clients
- fix(notifications): fence stale opens and push deliveries
- test(web): wait for relationship loading hydration

## 1.13.2 - 2026-11-18

- fix(web-client): reject stale notification badge polls

## 1.13.1 - 2026-11-18

- test(web-client): unmount profile page before resizing

## 1.13.0 - 2026-11-17

- fix(release): verify guest landing redirects
- feat(social): link plain text profile bios
- feat(profile): add visitor follower and following lists
- fix(instagram-migration): show export help after verification
- fix(web-client): align connection pages with settings layout
- fix(posts): preserve selected carousel image in details
- fix(media): preserve image framing across clients
- feat(catalog): add navy, turquoise, and teal colors
- fix(ci): upgrade Go to 1.27.4 for release gate
- fix(composer): trim submitted text before generating facets
- feat(web-client): add profile share cards
- feat(web-client): add interactive foil profile share cards
- feat(composer): limit posts to ten hashtags
- fix(feed): preserve scroll position during refresh
- fix: preserve loaded content during background refreshes
- test(web): scope connection pagination assertions to main
- feat(subscriptions): add custom Plus tier icon
- fix(web): preserve composer return destination while loading
- test(web): wait for post before holding editor request
- fix(subscriptions): clarify tier benefit summaries
- feat(subscriptions): refine active billing and assignment UI
- feat(settings): show account hosting provider details
- feat(profile): add colour options and shader backgrounds
- fix(settings): repair provider accessibility and fixture inventory
- feat(profile): add reference-inspired shader backgrounds
- chore(repo): optimize checks and client performance
- chore(app): harden Riverpod lifecycles and enable linting
- feat(subscriptions): support independent billing accounts
- fix(observability): report consumed failures across app flows
- feat(docs): add searchable change archive
- fix(subscriptions): guard purchases by store ownership
- feat(web-client): add automatic feed pagination
- feat(subscriptions): add complimentary access grants
- feat(subscriptions): add embedded checkout and web paywalls
- feat(subscriptions): open paywalls from locked features
- feat(subscriptions): expand cross-client subscription and business parit
- feat(business): add product photo carousels
- feat(profile): show business identity icons across clients
- fix(subscriptions): harden billing lifecycle and access handling
- feat(profile): retire textures and decorate recent searches
- style(web-client): format image upload test call
- test(ci): stabilize business and subscription regression checks
- fix(app): improve form and composer keyboard actions

## 1.12.0 - 2026-11-10

- fix(web-client): provide safe social share images
- fix(web-client): recover autocomplete and handle missing crafts
- feat(video): add Bunny uploads and hosted web playback
- fix(web-client): handle errors consistently across features
- fix(web-client): harden recovery and restore release checks
- fix(web-client): keep onboarding next action clickable
- test(web-client): wait for draft navigation before opening tab
- feat(stats): add public CraftSky statistics page
- fix(video): show previews in quotes and saved posts
- feat(composer): enable local video previews
- fix(video): extend upload finalization deadlines
- feat(video): cancel Bunny uploads safely
- feat(guest-browsing): enable public content exploration
- feat(feed): add extended network timeline
- test(web): wait for refreshed network feed after navigation
- feat(browsing): expand logged-out content exploration
- feat(moderation): allow guests to submit content reports
- style(web-client): unify profile people rows
- fix(web-client): add filter trigger hover and active states
- fix(web-client): keep report radio options in a row
- fix(web-client): separate notification profile and row links
- fix(web-client): always offer onboarding error reporting consent
- chore(app): remove Flutter web support
- fix(search): align recent and hashtag result rows
- feat(instagram-import): style help links as buttons
- feat(web-client): add consent-gated YouTube embeds
- fix(profile): overlay stats for accepted publications
- test(web): update shared hashtag row assertions
- feat(profile): add likes links to comment menus
- fix(links): route canonical CraftSky links internally
- fix(web-client): clear focus when opening auth dialog
- feat(profile): show avatar in navigation
- fix(web-client): confirm project links and underline on hover
- feat(video): enforce PDS blob limits for Bunny uploads
- feat(auth): show Atmosphere logos beside handle fields
- feat(auth): display full-color Atmosphere icons
- fix(web-client): highlight reposted posts
- feat(web-client): show branded startup loading screen
- test(web-client): await filter route navigation
- test(web): update startup loading selectors
- feat(safety): add go-live safety and moderation controls
- fix(web-client): repair launch readiness CI checks
- chore(config): centralize AppView secret management
- feat(config): separate local credentials from app settings
- refactor(config): move local env files into component config dirs
- feat(config): isolate client settings by build mode
- chore(docs): reorganize project documentation
- fix(app): stabilize chat and feed journeys
- fix(social): preserve replies and improve feed media labels
- test(web): assert sponsored post tooltip copy
- test(web-client): assert carousel image URL
- style(web-client): remove craft icons from sign-in screen
- fix(web-client): keep report dialog interactions on the feed
- fix(web-client): preserve filter button hover styles
- fix(web-client): align logged-out visibility with privacy settings

## 1.11.4 - 2026-11-05

- fix(web-client): smooth feed navigation and profile actions (#311)

## 1.11.3 - 2026-11-05

- fix(web-client): preserve timeline identities across repost overlays (#310)

## 1.11.2 - 2026-11-05

- Introduce the Svelte web client with public profiles, post and project pages, and share metadata.
- Add browser sign-in and authenticated feeds, discovery, messaging, notifications, profile editing and account settings.
- Support publishing posts and projects, media uploads, drafts, scheduling and recoverable edits.
- Include responsive layouts, keyboard access, reduced-motion support and browser error-reporting consent.
- Add tagged web releases with checked Cloudflare previews and promotion of the reviewed Worker version.

Release history before local release automation is represented by Git tags.
