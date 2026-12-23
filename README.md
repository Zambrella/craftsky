# CraftSky

A crafting-focused social platform built on the [AT Protocol](https://atproto.com), where makers share projects, techniques, and works in progress while keeping ownership of their identity and public records.

CraftSky has Flutter and SvelteKit clients, a Go backend, and deployed production infrastructure. See the [release runbook](docs/operations/releases.md#private-beta-and-full-public-launch) for build and deployment procedures.

[Website](https://craftsky.social) · [Contribute](CONTRIBUTING.md) · [Roadmap](docs/roadmap.md) · [Documentation](docs/README.md) · [Report a bug](https://github.com/Zambrella/craftsky/issues/new/choose)

## What we're building

- A chronological feed for sharing craft projects, progress, and conversation.
- Structured project posts for sewing, knitting, crochet, and quilting.
- Portable public records on each member's Personal Data Server (PDS).
- No ads, with transparent business accounts and optional paid features.

The [product vision](https://docs.google.com/document/d/11wu5ZFifrhx3HwdqOR5-7WQiESq5MUKk7vTa_U8fl-c/edit?usp=sharing) explains the community principles and project-post field set. The [roadmap](docs/roadmap.md) records implemented work and future ideas; it is not a release schedule.

## Supported platforms

The Flutter app supports **iOS and Android only**. The web client uses SvelteKit;
see [web-client/](web-client/README.md). Native macOS, Windows, and Linux apps are
not supported.

## Contributing

Code, documentation, accessibility feedback, bug reports, and product ideas are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md) for setup, checks, and the pull request process. For substantial work, open an issue to agree on scope before implementing it. Small fixes can go straight to a pull request.

Contributions use the repository's [AGPL-3.0 license](LICENSE). The [CLA proposal](CLA.md) is an inactive draft; no signature is required. Please follow the [Code of Conduct](CODE_OF_CONDUCT.md). Report vulnerabilities privately using [SECURITY.md](SECURITY.md).

## Run locally

For the backend, install Git, Docker with Compose v2, and [`just`](https://just.systems). Start Docker, then run:

```bash
git clone https://github.com/Zambrella/craftsky.git
cd craftsky
just dev-d
just ping
just tap-status
```

Compose starts PostgreSQL, MinIO, migrations, Tap, and AppView, including their bootstrap services. `just ping` checks database connectivity. `just tap-status` reports the firehose connection and may initially report no events while Tap connects. These checks do not prove every feature is working.

Local Tap tracks the DIDs in [dev/tap-repos.json](dev/tap-repos.json). The first seven belong to CraftSky, dougtodd.dev, blossomsandwich, almitamade, CraftSky Mod1, and CraftSky Tester1 and Tester2. The remaining 20 were selected on 18 December 2026 by CraftSky post count in the preceding 90 days, with the most recent post breaking ties. The list stays fixed between runs.

Add a DID before testing another account. Local AppView skips automatic tracking and repository repair for unlisted accounts, even after sign-in. When removing a DID, also bump both references to `tap_allowlist_v1` in the Compose file to start with fresh Tap storage. After editing the list, run `./scripts/compose-dev up -d --force-recreate tap tap-bootstrap appview` to reload it. Existing PostgreSQL records and queued jobs remain. Production discovery is unchanged.

The startup output prints the local AppView and storage addresses. AppView uses `http://localhost:18080` in the primary checkout; linked worktrees get isolated services and alternate ports. Services bind to loopback by default. See the [AppView guide](appview/README.md) for configuration, OAuth, tests, and protected remote-device access.

To run the client, install [FVM](https://fvm.app) and the platform tools for your target. From the repository root:

```bash
fvm install
(cd app && fvm flutter pub get)
just app-run
```

The repository selects Flutter’s stable channel in [.fvmrc](.fvmrc). The `app-run` recipes use FVM directly, so they select the project SDK even when your global Flutter version differs. `app-run` creates ignored local config files and discovers this checkout's AppView port. Choose a running Android emulator or iOS simulator for native development. See the [Flutter guide](app/README.md) for platform requirements and other targets.

Stop the local stack with `just down`; its data volumes are preserved. Local setup does not require production credentials. OAuth testing uses a real PDS, so use a dedicated test account: records published there are public and persist after resetting the local database.

## How it works

AppView sends public record writes to the maker's PDS. As soon as the PDS confirms a write, AppView indexes it so other readers can see the change without waiting for Tap. Tap supplies live receipts, changes made elsewhere and historical records.

```mermaid
flowchart TD
  Client[Flutter / Web] <-->|Reads and writes| AV[AppView]
  AV -->|Write| PDS[User's PDS]
  PDS -->|Write accepted — index immediately| Index[Shared indexing pipeline]
  PDS -->|Repo events| Relay[Relay]
  Relay -->|Live stream| Tap[Tap]
  Tap -->|Receipts, external changes and backfill| Index
  Index -->|Persist| DB[(PostgreSQL)]
  DB -->|Read data| AV
  DB -.->|Receipt missing at 1 hour| Verify[Verification worker]
  Verify -.->|PDS check| PDS
  Verify -.->|Repair if needed| Index
```

The dashed paths show background verification. Expand either diagram below for a closer look at how AppView handles delayed or missing events.

<details>
<summary><strong>Shared indexing pipeline</strong></summary>

AppView compares revisions for each record URI. A late live event can confirm an earlier write even when a newer edit is already visible.

```mermaid
flowchart TD
  Write[Confirmed PDS write] --> Check
  Tap[Tap event or backfill] --> Check
  Repair[Verified PDS snapshot] --> Check
  Check[Validate record and owner] --> Version{Revision for this URI?}
  Check -.->|Matching live event| Receipt[Record receipt]
  Version -->|Older or duplicate| Keep[Keep current version]
  Version -->|Conflicting| Resolve[Queue repository repair]
  Version -->|Newer or first seen| Save[(Store record or deletion marker<br/>and queue indexing work)]
  Save --> Gate{Safe and ready to show?}
  Gate -->|Yes| Apply[Update shared reads and counts]
  Gate -->|Waiting| Hold[Retry when ready]
  Gate -->|Denied| Hide[Keep restricted data hidden]
  Apply -->|Eligible live activity| Notify[Queue notifications once]
```

AppView acknowledges Tap after storing the event outcome. Historical backfill can update reads without sending fresh alerts. See [Tap ingestion and recovery](docs/tap-ingestion-durability-flow.md).

</details>

<details>
<summary><strong>Verification worker</strong></summary>

AppView schedules a check for one hour after acceptance. A later live revision from the same repository can trigger an earlier check.

```mermaid
flowchart TD
  Due[Verification due] --> Pending{Still awaiting proof?}
  Pending -->|No| Done[No check needed]
  Pending -->|Yes| Claim[Reserve one check for this repository]
  Claim --> Read[Read the record from the current PDS]
  Read --> Stable{Reliable read at a stable revision?}
  Stable -->|No| Retry[Retry after backoff]
  Stable -->|Yes| Match{Matches the accepted write?}
  Match -->|Yes| Close[(Record verified content or absence)]
  Match -->|No| Repair[Queue one repository repair]
  Repair --> Snapshot[Verify the repository snapshot]
  Snapshot -->|Verified| Index[Shared indexing pipeline]
  Snapshot -->|Inconclusive| Retry
```

The worker checks the repository head before and after the read. A timeout or generic 404 cannot prove deletion. Verification records what the PDS showed at that revision. Only a matching live event counts as a receipt.

</details>

AppView mediates record writes and keeps OAuth credentials server-side. Reads come from its PostgreSQL index. Public records live on the PDS; private data such as drafts and mutes stays in AppView. Narrow, temporary credentials permit direct image and video uploads under [ADR 017](docs/adr/017-direct-image-upload-service-token-handoff.md) and [ADR 012](docs/adr/012-ephemeral-video-service-token-handoff.md).

Read the [architecture overview](docs/architecture.md) and [architecture decisions](docs/adr/) before proposing architectural changes.

## Repository map

| Path | Purpose |
| --- | --- |
| [app/](app/README.md) | Flutter client |
| [web-client/](web-client/README.md) | SvelteKit browser client, Worker session boundary, and verified Instagram post imports |
| [appview/](appview/README.md) | Go API, OAuth backend, and firehose indexing |
| [lexicon/](lexicon/README.md) | `social.craftsky.*` public record schemas |
| [web/](web/README.md) | Public website and policy pages |
| [stats/](stats/README.md) | Public aggregate statistics website |
| [service-status/](service-status/README.md) | Public service-status Worker |
| [verified-links/](verified-links/README.md) | Native app-link association files and OAuth fallbacks |
| [docs/](docs/README.md) | Development guides, roadmap, and operations |
| [online-safety/](online-safety/README.md) | Policy sources, assessments, and readiness records |

[AGENTS.md](AGENTS.md) documents repository conventions for contributors and coding agents. Releases and production deployments are maintainer operations, described in the [release runbook](docs/operations/releases.md).

## License

[GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0). Copyright © 2026 Doug Todd and contributors.

Configuration lives in `appview/config/`, `app/config/`, and `web-client/config/`; shared launcher overrides live in root `config/.env.local`. Run `just config-init` to set up worktree secrets or migrate existing local files, then `just config-check`. See [configuration management](docs/development/configuration.md).
