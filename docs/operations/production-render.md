# Production on Render

This runbook implements [ADR 016](../adr/016-render-managed-production-infrastructure.md).
The source of truth for resource configuration is [`render.yaml`](../../render.yaml).

## Production topology

| Resource | Configuration |
|---|---|
| AppView | Render Docker web service, Frankfurt, 0.5 CPU / 512 MB, one instance |
| Tap | Render private image service, Frankfurt, one instance. See the plan difference below. |
| PostgreSQL | Render Postgres 16, Frankfurt, Basic 1 GB RAM, 5 GB autoscaling storage |
| Scheduled media | Private AWS S3 bucket in `eu-central-1` |

On 15 December 2026, Tap ran on `1c-2g` while the Blueprint specified
`0.5c-512mb`. Check the live plan before syncing. Resolve any proposed
downsize separately so a relay change preserves production capacity.

Both compute services have 1 GB persistent disks. Tap stores `/data/tap.db` on
its disk. AppView's disk at `/var/lib/craftsky-deploy-serialization` must remain
empty: it exists only because Render disables overlapping deploys for services
with disks. Application state belongs in PostgreSQL or S3.

The expected baseline Render resource cost is approximately USD 34-36 per month,
plus the USD 25/month Pro workspace fee, before excess bandwidth. AWS S3 is
usage-priced separately.

## Initial setup

Safety emails, when enabled, require `BREVO_API_KEY`,
`MODERATION_ADMIN_ENABLED=true` and an explicit HTTPS
`SAFETY_EMAIL_CONSOLE_ORIGIN` (normally `https://appview.craftsky.social`). The
sender appends `/admin/`; this origin is independent of `OAUTH_PUBLIC_ORIGIN`.
Set the console origin on an existing service before deploying a release that
requires it with `SAFETY_EMAIL_ENABLED=true`. Its `sync: false` Blueprint entry
does not populate existing services. Keep the feature disabled until the complete
configuration is present and reviewed; no live environment change is implied by
the checked-in declaration.

### 1. Add Render billing details

The Blueprint cannot validate or create its paid resources until the CraftSky
workspace has a payment method. Add one in the Render Dashboard, then run:

```sh
render blueprints validate
```

The result must contain `"valid": true` before applying the Blueprint.

### 2. Create the S3 bucket

Create a globally unique bucket in `eu-central-1` with:

- Block Public Access enabled for every setting.
- Bucket owner enforced; ACLs disabled.
- Versioning disabled because AppView does not track or delete S3 version IDs.
- Default SSE-S3 encryption, or SSE-KMS if its key operations are also granted.
- No lifecycle expiration rule. AppView owns deletion while database state says
  an object is live.

Create a dedicated IAM principal. Replace `BUCKET_NAME` in this policy before
attaching it:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "InspectCraftSkyScheduledMediaBucket",
      "Effect": "Allow",
      "Action": ["s3:GetBucketLocation", "s3:ListBucket"],
      "Resource": "arn:aws:s3:::BUCKET_NAME"
    },
    {
      "Sid": "ManageCraftSkyScheduledMediaObjects",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
      "Resource": "arn:aws:s3:::BUCKET_NAME/scheduled-media/v2/*"
    }
  ]
}
```

AppView performs `HeadBucket` at startup and then uses `HeadObject`, `GetObject`,
`PutObject`, and `DeleteObject`. Do not grant access to other buckets.

See [configuration management](../development/configuration.md) for setting ownership, worktree development secrets and the generated variable reference.

### 3. Generate application secrets

Generate the confidential OAuth key locally:

```sh
just oauth-keygen
```

Generate the 32-byte unpadded base64url handoff key without writing it to disk:

```sh
openssl rand -base64 32 | tr '+/' '-_' | tr -d '=\n'
```

Enter both outputs directly into Render when prompted. Do not place them in a
shell history, issue, chat message, CI log, or repository file.

### 4. Configure Sentry and Firebase push

AppView sends production errors, safe logs, sampled traces, and metrics to the
configured Sentry project. The DSN and conservative sample rates are declared in
`render.yaml`. Production builds embed `appview/VERSION` and normally report
`craftsky-appview@X.Y.Z` as their Sentry release. `SENTRY_RELEASE` may override
that identifier. Unversioned development builds fall back to the
platform-provided `RENDER_GIT_COMMIT` SHA.
An invalid configured Sentry client fails dependency construction instead of
silently disabling production reporting.

Firebase Admin authenticates with Application Default Credentials. In the
`craftsky-appview` Render service, create a secret file named
`firebase-admin.json` containing the dedicated `craftsky-app` service-account
JSON. Render mounts it at `/etc/secrets/firebase-admin.json`; never store the
JSON in an environment variable, Blueprint, repository, issue, or CI output.
The service account must be limited to sending Firebase Cloud Messaging messages,
and the Firebase Cloud Messaging API must be enabled for `craftsky-app`.

For iOS delivery, upload the production APNs authentication key, key ID, and
Apple team ID to the `social.craftsky.app` iOS application in Firebase Console.
Confirm the signed TestFlight application has the production `aps-environment`
entitlement before relying on production delivery.

### Bunny video configuration

Video defaults to enabled with the Bunny provider. `render.yaml` explicitly sets
`VIDEO_ENABLED=true` and `VIDEO_PROVIDER=bunny`. Before deploying this configuration,
supply `BUNNY_STREAM_LIBRARY_ID`, `BUNNY_STREAM_CDN_HOSTNAME`,
`BUNNY_STREAM_API_KEY`, and `BUNNY_CDN_PURGE_API_KEY` on the AppView service.
These are declared with `sync: false`; never commit their values. Existing services
must have them entered manually before the reviewed Blueprint sync/deployment;
adding `sync: false` entries does not populate their values on an existing service.
Missing Bunny configuration fails startup. Explicit `VIDEO_ENABLED=false` disables
uploads but does not remove the selected provider's configuration requirements.

### 5. Apply the Blueprint

The Blueprint must be present on `main`. Open:

<https://dashboard.render.com/blueprint/new?repo=https://github.com/Zambrella/craftsky>

Disable Blueprint Auto Sync during creation. Service-level
`autoDeployTrigger: off` does not disable Blueprint Auto Sync. Apply later
Blueprint changes manually only after the same reviewed CI gate used for code;
otherwise a merge can change production outside the tagged promotion workflow.

Before applying, verify all three resources are in Frankfurt and enter:

| Variable | Value source |
|---|---|
| `OAUTH_CLIENT_SECRET_KEY` | `just oauth-keygen` output |
| `OAUTH_HANDOFF_RECEIPT_KEY` | 32-byte base64url output |
| `SCHEDULED_POSTS_S3_BUCKET` | AWS bucket name |
| `SCHEDULED_POSTS_S3_ACCESS_KEY_ID` | Dedicated IAM access key |
| `SCHEDULED_POSTS_S3_SECRET_ACCESS_KEY` | Dedicated IAM secret key |

The AppView service uses Render Postgres's direct internal URL. Do not replace
it with `connectionPoolString` or enable transaction-mode PgBouncer because
owner lifecycle fences use session advisory locks.

For the write-through indexing cutover from schema 154, pre-deploy checks
dependencies and clean migration status, then defers migration to production
container startup. The singleton disk must remain attached. Only after Render
stops the old workers may startup run migrations 155–157 and verify clean
status before executing AppView. Keep maintenance active on failure and recover
forward. Never restart the old binary against the upgraded schema. From schema
157 onward, normal pre-deploy migrations resume.

Normally the pre-deploy command runs `/app/pre-deploy.sh` with `/bin/sh` to run ping,
migrations, and migration status in sequence. The script compares the database
version with the highest migration shipped in the image and fails pre-deploy if
it is missing or dirty. Docker pre-deploy commands do not interpret `&&` unless
a shell is invoked. In the 1.0.7 deployment only the ping ran; the migrations
were skipped. Ping constructs the production dependency graph and checks
PostgreSQL and S3, so an invalid OAuth key, handoff key, database connection,
or object-store credential fails before `migrate up` can change the production
schema.

The Pro workspace and Blueprint isolate the production environment's private
network boundary and protect it from non-admin destructive changes. Keep these
controls enabled while Tap's private admin endpoints are unauthenticated.

### 6. Verify DNS and TLS

The DNS zone is on Cloudflare. Add the CNAME target Render supplies for
`appview.craftsky.social` with Cloudflare proxying disabled. Verify the domain in
Render and wait for its certificate. Keep the Render subdomain disabled.

Render health probes use a verified custom domain as their `Host`. Before DNS is
verified, AppView permits only `/health` to bypass canonical Host enforcement;
OAuth and `/v1/*` remain unavailable through alternate authorities.

## Pull-request checks

GitHub Actions tests pull requests only. The `Pull Request Checks` workflow
classifies changed paths, runs the release-equivalent AppView gate for backend
changes, runs Flutter analysis and tests for app changes, and lints changed
workflow files. Configure repository rulesets as follows:

- `main`: require pull requests and the stable `PR checks` result; block
  force-pushes and deletion. The maintainer needs the existing release bypass to
  push the local version/changelog commit.
- `prod-v*`: restrict creation to the release maintainer and block
  update/deletion.
- `app-v*`: restrict creation to the release maintainer and block
  update/deletion.

GitHub does not build releases, hold Render deployment credentials, or deploy
production. Export `RENDER_API_KEY` and `RENDER_SERVICE_ID` only in the local
operator environment immediately before a deployment. Do not store either value
in this repository or shell history.

## Release

Production has two authorized change paths. Routine application releases use
immutable `prod-v*` tags. Infrastructure changes use a reviewed manual Blueprint
sync after the required `PR checks` status passes on the current `main` tip.
Before a sync, run `render blueprints validate`, review the planned actions, and
afterward wait for every affected resource to become healthy. A manual sync can
redeploy affected services from `main`; treat and record it as a production
deployment. Auto Sync remains disabled because Render CLI 2.28.0 can validate
Blueprints but cannot apply or synchronize an existing one.

Do not combine routine application changes with Blueprint changes after initial
provisioning: synchronize infrastructure in a dedicated reviewed change before
creating the application release tag. Record the Blueprint sync and resulting
resource configuration in the release notes.

Outside reviewed Blueprint synchronization, only a strict semantic production
tag on remote `main` deploys the AppView application commit. Create the local
version/changelog commit and annotated tag. Changelog bullets are generated from
relevant non-merge commit subjects since the previous tag:

```sh
git switch main
git pull --ff-only origin main
just release-create-appview 1.0.4
```

Pass a Markdown notes file as the optional second argument when curated wording
should replace generated notes.

Test that exact local release commit, then atomically push the release commit and
tag:

```sh
just appview-check
just release-push appview prod-v1.0.4
```

Deploy from the local operator environment:

```sh
export RENDER_API_KEY=...
export RENDER_SERVICE_ID=...
just appview-deploy prod-v1.0.4
```

The local deploy script resolves the pushed tag, deploys that exact SHA through
Render's public HTTP API, waits for a terminal result, and polls bounded public
health checks until PostgreSQL and Tap are healthy. A transient 502 from the
public edge during rollout is retried within that bounded health check. Record
its tag, commit SHA,
Render deploy ID, target migration, and health output. Blueprint validation
remains part of the separate reviewed infrastructure-sync path because an
application release does not synchronize `render.yaml`. Render auto-deploy is
off. See [`releases.md`](releases.md) for version, changelog, build, and retry
rules.

## Post-deploy checks

```sh
curl -fsS https://appview.craftsky.social/health
curl -fsS https://appview.craftsky.social/healthz | jq .
```

Expected:

- `/health` returns `{"status":"ok"}`.
- `/healthz` has `db: "ok"` and `tap.connected: true`.
- `status` can remain `degraded` until background telemetry observes cursor progress.

### Public Tap telemetry

`GET /healthz` includes a cached `tap.telemetry` summary. AppView polls Tap's
private `/stats/cursors`, `/stats/outbox-buffer`, and `/stats/resync-buffer`
endpoints immediately at startup and every 30 seconds, with a five-second
deadline for those three calls. In production, AppView then opens a separate
WebSocket to the same relay as Tap. The European relay starts after the
requested cursor, so the probe requests the Tap cursor minus five and checks
five consecutive sequence numbers ending at the exact Tap cursor. A single
five-second deadline covers the connection and all five binary messages,
each limited to 2 MiB. Health requests only read the cache and return
`Cache-Control: no-store`.

`relayLagSeconds` is the median age of those five events at sample time.
Up to two old timestamps cannot dominate a fresh window. A missing, malformed
or out-of-sequence event invalidates the whole measurement, as does any
timestamp more than five seconds ahead. Small negative lag rounds up to zero.
The probe discards each frame after decoding. It never writes records, changes the cursor or sends
acknowledgements to Tap. Keep the probe URL in
[`relay.go`](../../appview/internal/tap/relay.go) aligned with
`TAP_RELAY_URL` in [`render.yaml`](../../render.yaml).

```json
{
  "status": "ok",
  "db": "ok",
  "tap": {
    "connected": true,
    "last_event_at": "2026-10-01T18:22:43Z",
    "reconnect_attempt": 0,
    "last_error": "",
    "telemetry": {
      "status": "progressing",
      "firehoseCursor": 34099694547,
      "outboxDepth": 0,
      "resyncDepth": 0,
      "sampledAt": "2026-10-01T18:23:00Z",
      "lastCursorAdvanceAt": "2026-10-01T18:23:00Z",
      "relayLagSeconds": 4.2
    }
  }
}
```

| Telemetry status | Meaning |
| --- | --- |
| `lagging` | The median age is at least five minutes, even if the cursor advances. |
| `stalled` | No observed cursor advance for ten minutes. This takes precedence over lag when Tap statistics are fresh. |
| `progressing` | The cursor has advanced and the production sample is under five minutes old. Development skips the public probe and checks only cursor progress. |
| `unknown` | Waiting for initial progress, missing a production relay measurement, failed to poll Tap, or Tap statistics are over two minutes old. |

A failed private poll retains the previous counters and sample time. A failed
relay probe preserves the current Tap counters. Missing or stale lag is
`null`, including when the relay rejects an old cursor, returns a different
sequence or sends an invalid timestamp. A decreasing cursor resets the stall
timer. A lag measurement alone does not identify the cause of the delay.

With telemetry enabled, top-level `status` is `ok` only when the database is
ready, AppView is connected to Tap, and telemetry is `progressing`; otherwise it
is `degraded`. HTTP status remains 200, so monitoring tools must inspect JSON.
A quiet tracked feed does not cause degradation. `/health` remains the shallow
Render restart probe.

The [Sentry lag dashboard](https://craftsky.sentry.io/dashboard/6919004/)
plots the production gauge `tap.relay_lag_seconds`. Failed samples are omitted.
The [metric monitor](https://craftsky.sentry.io/monitors/2904692/) warns when
the five-minute average reaches 60 seconds and resolves when that average
falls below 10 seconds. Missing measurements remain covered by the uptime
monitor. Set `SENTRY_TAP_LAG_ENABLED=false` to disable this gauge independently
of the general AppView metrics setting.

The Sentry uptime monitor checks `/healthz` every minute and requires
`$.status == "ok"`. Three consecutive failures trigger an incident. One
successful check clears it. The deployment verification script also requires
`ok`, so a live release can fail verification while Tap is catching up.
Inspect the cursor and lag before considering a rollback.

Use Render logs to confirm migrations, S3 bucket connectivity, one Tap consumer,
one copy of each worker, successful Firebase initialization, and no Sentry
initialization failure. Query PostgreSQL after initial migration:

```sql
SELECT current_setting('server_version');
SELECT extname FROM pg_extension WHERE extname = 'pg_trgm';
SELECT version, dirty FROM schema_migrations;
```

Test requests from two independent external networks. Keep
`HTTP_TRUSTED_PROXY_CIDRS` empty unless Render publishes stable immediate-proxy
CIDRs and the observed forwarding chain matches AppView's trust model. The
initial per-client limit equals the global limit so proxy aggregation cannot
create a lower accidental shared bucket.

Install the store-signed Android and iOS builds on physical devices, grant
notification permission, and confirm each device registers through
`POST /v1/notifications/devices`. Generate a real eligible notification from a
second account and verify foreground, background, and terminated delivery. Check
Sentry for the semantic AppView release `craftsky-appview@X.Y.Z`, production environment, sampled request and
Tap traces, push metrics, and safe push completion logs without device tokens or
other private identifiers.

For a lag alert, compare `relayLagSeconds`, `firehoseCursor` and buffer depths
over 10–15 minutes. Falling lag indicates replay is catching up. If lag grows
with an empty outbox, check relay connection logs and the counters in
[the recovery procedure](#recover-stale-public-projections-without-resetting-private-data).
A stale or empty `tap.last_event_at` alone is normal on a quiet member feed.

## Operational snapshot

From the AppView service shell, run:

```sh
/app/cli --env prod ops status
/app/cli --env prod ops status --json
```

For local development, use `just ops-status` (or `just ops-status --json`) after
rebuilding the AppView image. The command constructs only a database pool. It
does not start workers, contact a PDS, retry work, or change rows. Queue counts
come from one repeatable, read-only transaction and remain available when
Sentry metrics are disabled.

The summary covers Tap projection/repository work, unresolved quarantine,
image scanning, push delivery, scheduled publication/media cleanup, account
deletion and terminal purge, auxiliary auth cleanup, open moderation cases,
pending appeals and moderation restoration. It prints state counts, oldest
unfinished work, due/overdue counts and repeated attempts without row IDs,
account identities, private payloads, credentials or raw failure text.

`due` means the dispatch or lease-recovery timestamp has passed. `overdue` means
it passed at least 60 seconds ago; this is an inspection aid, not an outage
verdict. Blocked Tap notification projections count as due when their automatic
retry time passes. Other blocked/manual work, including quarantine awaiting
operator replay, is listed but is not considered due. Future scheduled posts
are pending without being overdue. Scheduled publication counts use the active
owner generation, matching the publisher's operational metrics. Account-deletion state counts
include unconfirmed intents. `--retry-threshold 5` highlights unfinished rows
with at least five attempts; an attempt count alone does not prove failure.

AppView health is read separately from `/healthz`. The default origin is
`APPVIEW_URL`, then the configured OAuth public origin (required by production's
Host policy), then loopback using `PORT` (8080 if unset) for local OAuth.
Use `--url` to select an
explicit HTTP(S) origin. Health requests follow no redirects and copy only
selected public health fields. An unavailable/invalid health response is shown
as `unavailable`, preserving the database summary. Both `ops status` and
`tap status` print relay lag in seconds or `unknown`. With telemetry present,
`tap status` returns success only for a connected, progressing consumer.
The total default budget for `ops status` is 10 seconds. Use
`--timeout 30s` for a larger database (maximum one minute).

Exit zero means the snapshot was collected and written, even if health is
degraded or queues need attention. Database/configuration/query/output failures
exit nonzero. JSON consumers should inspect the health and queue fields rather
than interpreting successful command execution as service readiness.

## Rollback

1. Identify the last known-good commit from Render deploy history and release
   evidence.
2. If the migration is backward compatible, deploy that exact commit manually:

   ```sh
   curl --fail-with-body --request POST \
     --header "Authorization: Bearer $RENDER_API_KEY" \
     --header 'Content-Type: application/json' \
     --data '{"commitId":"COMMIT_SHA","clearCache":"do_not_clear"}' \
     "https://api.render.com/v1/services/SERVICE_ID/deploys"
   ```

3. Do not run a down migration during an incident unless its data-loss behavior
   has been reviewed and a current backup exists.
4. Verify `/health`, `/healthz`, OAuth metadata, and recent error logs.
5. Follow with a new reviewed commit on `main` and a new immutable production tag.

The persistent AppView disk makes rollback stop-before-start, so expect a short
availability interruption.

## Revoke a user's sessions

From the AppView service shell, run the existing logout-all flow for one exact
user DID:

```sh
/app/cli --env prod sessions revoke 'did:plc:...'
```

This invalidates ordinary CraftSky sessions on every device, advances the
owner's authentication epoch, and queues OAuth credential and push cleanup.
The command reports that cleanup was queued; the running AppView workers
complete it asynchronously. An eligible credential bound to an accepted account
deletion remains available to its deletion worker. The user must sign in again.
No PDS records or account membership are deleted.

To require every existing account to sign in again, use the explicit bulk option:

```sh
/app/cli --env prod sessions revoke --all
```

`--all` cannot be combined with a DID. It snapshots all non-terminal account
owners and runs the same logout-all flow for each, preserving the accepted
account-deletion credential exception. Each account has its own transaction and
30-second timeout. If one fails, the command attempts the remaining accounts,
reports the successful count and failed DIDs, and exits unsuccessfully. Successful
revocations remain effective; rerunning is supported. OAuth and push cleanup
remain asynchronous.

This is a one-time revocation, not a login block: accounts created after the
snapshot or new sign-ins after an account is processed are not revoked by that
run. Deploy the new OAuth scopes before using it for a permission rollout.

The command requires database access and the normal environment configuration;
it does not require a user's bearer token. Use it only for an explicitly
authorized session revocation. Do not delete OAuth rows directly, because the
cleanup worker needs their credentials to revoke upstream access.

## PostgreSQL recovery

For billing identity incidents, follow [subscription-billing-recovery.md](subscription-billing-recovery.md) before choosing a database recovery action. Restoring an old production snapshot can roll back other customers' billing state.

The selected paid Render Postgres plan provides a three-day PITR window.
Before launch, create an on-demand logical export and perform a restore drill into
a separate database. Confirm the restored migration version and representative
row counts before deleting the drill resource.

Monitor storage, CPU, memory, and active connections. The initial direct pool and
all operational sessions must remain below the Basic plan's 100-connection limit.
Never delete the production database before exporting it; Render deletes its
backups with the instance.

## Tap disk recovery

Render snapshots the disk every 24 hours and retains snapshots for at least seven
days. A snapshot restore replaces the entire disk and loses changes after the
snapshot.

After restoring a snapshot or attaching a fresh disk:

1. Start Tap and confirm its private TCP port is reachable.
2. Start AppView and confirm `tap.connected: true`.
3. Enumerate active member DIDs from `craftsky_profiles`.
4. For each DID, run `/app/cli --env prod tap reconcile DID` in an AppView shell.
5. Run `/app/cli --env prod tap backlog --limit 100` until durable projection and
   repository work converges.
6. Inspect quarantine state and compare representative profile/post counts.

Tap's disk snapshot is an acceleration mechanism, not the sole recovery path.
Canonical records remain on users' PDSes and reconciliation is the recovery
boundary.

### Large repository reconciliation

AppView's background PDS reconciliation accepts up to 128 MiB per repository
export. It uses temporary scratch space on the AppView filesystem and runs
one repository job at a time. The reconciliation lease is at least three
minutes, with up to two minutes for download and verification. The PDS-write
fallback uses its separate `FEDERATED_PDS_REPOSITORY_RESPONSE_LIMIT_BYTES`
budget. The deploy serialization mount must stay empty.

Use `tap backlog` to inspect pending repository repairs. Jobs with
`download_oversized` or `verification_budget_exceeded` stay pending and retry
after one hour. AppView sends the first failure for each budget in a retry
episode to Sentry and logs repeats. An operator can retry immediately with
`tap reconcile DID`. Projection repair requires a complete verified snapshot,
including when a missing record would lead to removal of an indexed projection.

### Recover stale public projections without resetting private data

An accepted PDS command does not imply the AppView has received the corresponding
Tap event. First confirm the command outcome, the Tap firehose cursor trend, and
the newest `tap_ingestion_receipts.received_at`. A connected `/healthz` with an
empty `last_event_at` means only that this AppView process has not received a
Tap frame since it started. Compare the cursor on two readings before deciding
whether Tap is replaying a backlog or stalled. The production AppView listens
on Render's configured port, not the CLI's local default of 8080; from its SSH
shell run:

```sh
APPVIEW_URL=https://appview.craftsky.social /app/cli --env prod tap status
```

Before a repair, take an on-demand logical PostgreSQL export and record the
active member DIDs from `craftsky_profiles`. Keep the Tap disk and cursor intact
while diagnosing live delivery. Apply a reviewed AppView release containing the
repository repair validation fix before reconciling historical sources: older
rows can have `pending` validation with `complete` projection jobs, and an older
repair implementation cannot correct that mismatch. Do not mark them `valid` or
reset completed jobs directly in SQL; authoritative PDS records must pass the
current record validator and projectors.

After the fixed release, enqueue verified PDS reconciliation once per active
member DID from an AppView shell:

```sh
/app/cli --env prod tap reconcile 'did:plc:...'
/app/cli --env prod tap backlog --limit 100
```

Monitor repository job results and source validation by collection, including
`app.bsky.graph.follow` and `social.craftsky.feed.like`. Check that no source
remaining in the PDS is `pending`, active facts populate `pds_set_aggregates`,
and blocked jobs have a real missing dependency rather than an unfinished
repair. Compare the profile, follower, and like API responses with PDS state.
Finally make one fresh like and verify its Tap receipt, source row, projection,
and API count converge. Repository reconciliation recovers existing records but
does not by itself establish that live Tap delivery is working.

When diagnosing a growing relay cursor gap, Tap's metrics server is bound to
`127.0.0.1:9090` inside the Tap container; it is not exposed on the private
service's network port. From an interactive `render ssh craftsky-tap` shell,
sample the same counters twice, several minutes apart:

```sh
wget -qO- http://127.0.0.1:9090/metrics |
  grep -E '^(tap_firehose_events_(received|processed|skipped)_total|tap_firehose_last_seq|tap_events_(delivered|acked)_total)'
```

Compare `tap_firehose_last_seq` with a contemporaneous live-head cursor and
the AppView's `/healthz`. A zero outbox and resync buffer with a growing cursor
gap puts the delay before delivery to AppView; these counters show whether Tap
is receiving and skipping historical global events or waiting on the relay.
Use the local-only pprof endpoint only when the counters point to slow Tap
processing. Do not expose the metrics listener outside the Tap container.

### European relay and recovery

Production Tap uses `https://europe.firehose.network`. Tap stores its
firehose cursor by relay URL on the persistent disk. A new URL without a
saved cursor starts at the live head. Before switching relays, verify a
replay point on the destination by UTC event time with an overlap before
the last confirmed event. Preserve the original cursor and all tracked
repositories. Never copy a sequence number between relays. Verify the URL
and starting cursor in the connection log, measure lag from the destination
stream, and confirm ingestion receipts and projections for delayed writes.
For rollback, verify the saved cursor on the previous relay is still in its
replay window before restoring that URL. Reconcile missing records from
their PDSes if replay coverage is incomplete.

The European relay returned HTTP 404 for
`com.atproto.sync.listReposByCollection` during the switch. Tap 0.1.10
retries this directory scan every minute. Existing repositories remain on
disk and the live profile signal still triggers tracking. A fresh disk
cannot rely on the directory scan to discover historical profiles. Follow
the recovery procedure above and verify member coverage separately.

### Slow firehose connection incident (2026-10-01)

Tap's old process repeatedly fell behind while its relay WebSocket remained
connected. Between 2026-09-30 23:42 UTC and 2026-10-01 08:27 UTC, its reconnect
cursor advanced only from 34077160457 to 34077721824; CPU hovered near 0.01.
The relay read then timed out and Tap reconnected. Between 08:31 and 09:14 UTC,
the reconnect cursor advanced from 34077811545 to 34087384511 with much higher
CPU. A manual restart at 15:07 UTC did not restore sustained throughput: the
next instance advanced from 34089004261 to 34091166832 by 17:32 UTC. A second
connection established by the 17:32 Blueprint redeploy replayed the backlog and
reached the near-live cursor at approximately 18:19 UTC. Tap's outbox and resync
buffers were empty during the lag, and sampled counters showed almost all
received events being skipped as unrelated to tracked repositories.

This is consistent with an under-delivering relay connection rather than an
AppView acknowledgment backlog, but the exact network or relay cause is not
proven. Upstream tracks [zombie Tap relay WebSockets](https://github.com/bluesky-social/indigo/issues/1279).
In the pinned Tap version, the read deadline is refreshed on WebSocket pongs;
ping/pong alone does not establish that relay events are flowing at the expected
rate. A connected `/healthz`, an HTTP-healthy Tap, and an empty outbox therefore
do not rule out a growing cursor gap. When alerted, capture two timed cursor
and counter samples, relay-head comparisons, Tap CPU/bandwidth, and connection
logs. If the gap grows despite an apparently healthy connection, escalate for a
controlled Tap restart or an upstream progress-watchdog fix. Preserve the Tap
disk and cursor so replay can recover events; do not set `TAP_NO_REPLAY=true`.
The `failed to save cursor on shutdown: context canceled` log observed at both
restarts was emitted after shutdown began and does not establish the original
stall.
