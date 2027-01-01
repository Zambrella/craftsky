# Logging and error reporting

Choose public/private context at the operation boundary, preserve the original typed cause and caught stack, and keep diagnostics independent of business behavior. Logging must not change responses, retries, authorization, acknowledgements or localized recovery actions.

## Ownership and entry points

Logs never implicitly create an issue. Sentry's Flutter framework/platform/unhandled integrations own automatic unexpected failures; Riverpod owns provider failures. An operation that consumes an actionable failure owns an explicit capture. Supporting logs need no ownership flag. Expected cancellation, offline, validation, expiry and not-found failures remain logs; an exhausted actionable failure can be marked terminal without changing its retry policy. Sentry's normal duplicate-exception handling remains enabled. The final event hook applies the existing expected-failure classifier to the original throwable decorated by SDK automatic integrations. Explicit owners classify before capture with their operation outcome, so terminal overrides are preserved; cancellation remains suppressed.

AppView uses the process `slog` logger through `NewDiagnosticHandler` and the existing `observability.Observer`. Use `LogDiagnostic` for a cause-bearing supporting log, `CaptureDiagnostic` at the issue owner, `ReportRequestFailure` in HTTP handlers, and `ObservePrivateFailure` at worker failures. Preserve `%w` and typed errors. Ordinary errors have no invented origin stack; recovered panics retain recovery-time frames. Fresh command causes stay in memory, outside persisted command results.

Start each background job or independently handled attempt with `WithDiagnosticOccurrence` before dependency calls. Wire the containing worker through `WithRequestObserver`; packages that cannot import observability use `ctxkeys.WithDiagnosticOccurrence` through that context callback. Sibling jobs have separate ownership markers and breadcrumb scopes. Direct/manual publication keeps its HTTP request marker. A worker that persists a retry owns the consumed cause; if finalization fails, preserve both causes for the enclosing owner instead of capturing the same provider failure twice. Periodic claim/batch retries remain WARN with `result=retry`; an unexpected worker exit remains actionable.

Flutter uses `Logger`, optional `DiagnosticMessage` context and the provided `ErrorReporter.captureException`. Pass the original exception and caught stack. Never import Sentry in feature code. The reporter exposes only exception capture and enabled state; `GuardedErrorReporter` keeps its failures out of application control flow. Install local-only framework/platform callbacks before Sentry initialization, then leave SDK handlers installed. The SDK appRunner owns the application error zone where the platform requires one. Disabled/unavailable Sentry still runs the app with protected local output and the rendering fallback.

A notifier that consumes a failure into ordinary state, an inline error, a boolean or an outcome enum does not produce a Riverpod provider failure. That consuming boundary owns unexpected-error reporting. A provider that publishes `AsyncError` already has an issue owner, even if it also rethrows the original error or returns a failure signal. Test ownership with the actual provider and observer; SDK deduplication alone does not establish correct ownership. Polling reports exhausted failures once, and resets its failure episode after recovery.

## Messages and private data

Developer-written static log messages need no registry. The local filter and Sentry final hooks bound them and scrub recognized credentials, email, local paths and capability URLs. This is a safety net, not a classifier for private prose: never interpolate an exception, draft, model, request body/header or arbitrary user text into a message. Unknown dependency exception messages remain generic. Reviewed static application state failures use `DiagnosticStateError('static explanation')` (still a StateError); Go static wrapper explanations use `WrapError('static explanation', originalCause)`. Never put interpolation, input, payloads or dependency prose in these explanations. Safe runtime explanations and selected provider status/code survive; HTTP/database/platform exceptions never lend their raw payloads permission. There is no per-message registry.

Always exclude tokens/JWTs, OAuth state/code/PKCE, DPoP/private keys, cookies, authorization, DSNs, signed URLs, email, payment details, device/push IDs, moderation/report/evidence content, recipient routing, drafts, scheduled payloads and private membership/targets. Public identifiers do not make exception prose public.

Use `PublicRecordContext` only for an explicitly public workflow: actor, distinct target, AT URI, CID, NSID, handle and record key already known at the boundary. Do not fetch data solely to enrich diagnostics. `PublishedRecordParseFailureContext` permits a bounded excerpt from an already published record failing parsing/indexing; failed publication input remains private.

Use `PrivateFailureContext`/`ObservePrivateFailure` in Go and `PrivateOperationalFailureContext` in Flutter only on actual failures, selecting the initiating account DID and an existing non-capability UUID work reference. Do not log private success history. Scheduled Go work applies `WithPrivateDiagnosticContext` before dependency calls; lower PDS reports retain only those permitted references. Capture the initiating identity before awaiting work so an account switch cannot relabel a late failure.

Published lexicon rejections log WARN and do not create issues. Preserve the original typed validator cause in transient diagnostic data, separate from processing errors, so quarantine/ACK/retry decisions stay unchanged. Native Sentry Logs retain reviewed rule explanations (known missing required field or numeric oversized-blob size), public record/event references and `invalid_lexicon`; do not export validator prose or record bodies. Durable quarantine vocabulary remains unchanged.

Repository worker failures log per job with original typed causes, public owner, job operation/kind, stage and attempt. Inspect failed fenced claims read-only for diagnostics. Recoverable job failures log WARN with `result=retry` below `AlertAttempts` (default five), including source changes, expired or superseded leases, and mixed failures. At or beyond that threshold, log ERROR with `result=exhausted` and explicitly capture one Sentry issue per failed attempt. A successfully rescheduled `download_oversized` or `verification_budget_exceeded` reconciliation escalates when the persisted reason changes to that reason. Consecutive failures for the same budget log WARN and retry hourly. A failure to persist that retry still follows the ordinary attempt threshold. Here `exhausted` describes diagnostic escalation while durable retries continue. Claim failures stay WARN because the next poll retries them. Known source-change, direct lease and snapshot budget failures retain reviewed static explanations. Keep arbitrary dependency prose protected.

## Client/server separation and correlation

The JSON API remains `{error, message, requestId}`. Flutter diagnostics select bounded stable error code, HTTP status/method, the returned `appViewRequestId`, and the original client cause/stack. The client owns localized UI messages and feature operation names. It does not ingest server message/validation prose or resource paths into telemetry and has no mirrored route/message/code catalogue. Unknown syntactically valid stable codes remain useful.

Both clients show client-authored recovery messages for offline access, expired sessions, permission failures, missing content, rate limits and server failures. Reviewed input errors retain their actionable copy. Malformed successful responses are unexpected failures, rather than evidence that the user is offline. Browser response adapters, page validation and BFF errors preserve validated AppView correlation through to the consuming browser boundary.

AppView returns its server-generated request UUID in `X-Request-ID`, exposed to allowed web origins through CORS. Flutter prefers the envelope's `requestId` and falls back to a single valid UUIDv4 response header. It never trusts an incoming client request ID as the server ID. A closed `responseKind` diagnostic distinguishes `appViewError`, `json`, `nonJson` and `empty` responses without exporting response bodies or arbitrary headers. An edge failure that never reaches AppView cannot acquire an AppView request ID; missing correlation remains missing.

AppView retains detailed server diagnostics, `run_id`, server `request_id`, trace/span IDs and classified sanitized incoming paths separate from low-cardinality route patterns. Reuse the request context and route resolver; never feed raw paths/query/capability values to a sink. Private/search/OAuth/unmatched segments are redacted. IDs belong in diagnostic context, outside metric labels and issue grouping tags. Missing correlation stays missing.

When a v1 handler writes a 5xx envelope and HTTP middleware owns the fallback issue, include the application error code as `api_error_code`. Keep it separate from the diagnostic classifier's `error_code`. The logging path does not read the response body or copy its message or fields. Flutter's native HTTP cause adapter selects reviewed connection-close phases from the Dart runtime and keeps unknown transport messages generic. The browser sign-out Worker reports its own operation with a validated AppView request ID when one is available.

Login-start diagnostics preserve the original cause and identify the failed boundary: identity lookup/result, provider discovery, provider metadata, authorization request or request persistence. The pinned Indigo OAuth adapter selects only reviewed machine codes and numeric upstream status from its exact library-generated error formats; provider descriptions, URLs and OAuth capabilities remain excluded. Instagram account store failures use the cause-bearing request owner; project reads retain operation-specific stages and causes.

AppView chat diagnostics distinguish OAuth token refresh from the chat RPC, and handle/DID resolution from requests for protected-resource and authorization-server metadata. Keep the original Indigo cause and select only reviewed stage names, status and codes. Identity HTTP diagnostics keep the well-known or PLC failure source and status without exporting the queried handle or destination.

Background chat sync logs typed transient upstream failures as warnings after saving the retry. The first failed poll after two minutes of continuous upstream failures also creates a Sentry issue. Subsequent polls in that streak return to warnings. PostgreSQL tracks the streak across worker restarts, and a successful sync resets it. Failures to save a retry and unexpected scheduler exits report immediately.

PDS and Firebase cause adapters retain reviewed machine codes as `provider_code` and the provider's numeric HTTP status as `upstream_status`, separately from the AppView response status. Select names from the closed provider-code set; unknown names, provider messages, bodies, headers and recipient routing remain excluded. Firebase selection uses the public SDK classifiers, preserving the original native error chain. Failed PDS spans retain these same fields through the transaction filter when tracing is enabled. Profile and Instagram suggestion rejection callbacks report their original cause on the existing request context before converting it to a persisted terminal response; supporting logs remain useful when a lower layer already owns the issue. Never persist the original cause in command response JSON.

RevenueCat and Instagram adapters retain native transport, read and decode causes in memory, with safe static wrapper text and the known upstream response status. Link-preview upstream rejection retains its status without the destination or response body. Supporting Sentry Logs keep upstream status separate from the AppView `http_status`; logging a provider failure must not overwrite the response status. Raw webhook-body logging has no local-development exception.

### Diagnosing production failures

PostgreSQL check violations (SQLSTATE 23514) include a `check` reference derived from the first eight bytes of SHA-256 of the constraint name. Match it against a local database with the same migrations. A name may occur on multiple tables. Keep database identifiers, queries, row values and constraint definitions out of telemetry.

```sql
SELECT conrelid::regclass, conname
FROM pg_constraint
WHERE contype = 'c'
  AND left(encode(sha256(convert_to(conname::text, 'UTF8')), 'hex'), 16) = $1;
```

Chat log failures distinguish initial baseline, recovery and incremental polling. No cursor is exported. Project search distinguishes transaction setup, execution, row reads and decoding. Flutter records bounded SQLite codes, timeout durations and API retry delays, video publication outcomes and playback stages. Android distinguishes store setup from purchase query timeouts. Browser events retain reviewed failure categories, document readiness and whether an application frame was present. Unknown browser prose stays redacted.

## Sinks and bounds

Sentry `beforeSend`, `beforeSendLog`, `beforeBreadcrumb` and transaction callbacks are the final SDK filtering boundary. Preserve SDK exception/stack structure and ordinary deployment/runtime metadata. Strip request/user/private extra data, attachments, unknown custom contexts, untrusted exception prose and frame locals/source. Preserve reviewed static explanations and native symbolication addresses/package metadata. Go excludes thread payloads while preserving protected exception stacks. Flutter also filters attachment envelope items at the transport boundary, because the SDK adds scope attachments after event callbacks; their loaders never run or enter the SDK cache. Use native SDK exception chains and stacks. Sentry's Dart SDK selects cause extractors by exact runtime type. Register every concrete app-owned diagnostic wrapper, including its caught stack, and verify the native chain in serialized events. Dart registers supported cause extractors for AppError/API/Dio and feature wrappers; Go uses SetException with bounded graph fallback and removes SDK capture-time stacks from ordinary stackless errors. Panic recovery stacks remain separate and intact. Do not encode causes/stacks again in log attributes or a custom failure context. Custom operation/workflow contexts have small scalar limits. No nonce registry, event provenance Expando or complete event reconstruction is needed.

Official `sentry_logging` emits INFO+ Logs and breadcrumbs with its issue threshold OFF; `sentry-go/slog` emits Logs only after local source selection. Logs contain messages, severity, SDK metadata and logger (plus Go selected attributes and a brief scalar error type/status/code). Flutter operation/workflow/request references live on native issues and their supporting log breadcrumbs, rather than duplicated per-log exception JSON. Never serialize LogRecord.object/error/stack wholesale into breadcrumbs. SDK navigation observers are wired to the root, authenticated shell and each tab; GoRouter's static names/path patterns are selected, arguments removed before formatting, and observer transactions disabled. Safe navigation, app lifecycle and connectivity SDK breadcrumbs are retained; private URLs, fields and unknown categories are excluded. Go breadcrumb scopes are isolated per request/operation, including when tracing is disabled.

Local output remains independently protected when Sentry is disabled or fails. Flutter console output emits INFO and above by default. Opt into FINE in debug builds with `just app-run --dart-define=CRAFTSKY_DEBUG_LOGS=true` (or pass the same define to `flutter run`). Stop and relaunch to change compile-time defines. Profile/release builds keep INFO even when the flag is set. Per maintainer preference, opt-in local debug logs retain existing full provider-value formatting; bounded serialization and credential scrubbing still apply. Sentry issue policy and its INFO log/breadcrumb threshold are independent. Go retains reviewed listener addresses/application versions and typed public Tap envelope ID/action/record-size metadata. The shared diagnostic filter preserves approved completion outcomes such as `already_complete` and known embedded AppView release names; unavailable release metadata is omitted. Unsupported or deliberately excluded fields are dropped quietly; only actual record size/count exhaustion adds `[OMITTED: log field budget exceeded]`. Go keeps its bounded structured `slog` record and targeted worker retry suppression. Local cause summaries remain brief and independent of the SDK exception representation. Flutter selects one JSON record containing original cause types, the full sanitized stack trace, operation and normal request/job correlation. The platform console pretty-prints it on separate lines of at most 800 UTF-8 bytes to avoid iOS line truncation. Unusually long string values wrap across physical lines without dropping content; join their continuations when copying JSON. Reviewed structural Flutter failures retain their static summary, while arbitrary framework prose and widget dumps remain protected. The framework callback logs each occurrence; the rendering fallback does not duplicate that log. Local stack traces have no frame-count or byte cap; async gaps and nonstandard frames are retained with credential and local-path scrubbing. Non-stack context uses fixed field/count limits and whole-field omissions for oversized identifiers; Sentry carries richer detail. There is no chunk envelope protocol or generic Flutter retry-window manager. Developer text is scrubbed before UTF-8 bounding, ordinarily at most 2048 bytes.

Flutter automatic request capture, performance tracing, replay and default PII collection remain disabled. Logs, traces and metrics retain their independent configured gates. The product AOT fixture verifies the console adapter; attached iOS/Android release-console retrieval remains a separate device check. Explicit issue-export/flush failures use direct local fallback without re-entering telemetry; normal local logging does not depend on the SDK log export succeeding. Do not change production gates/access/retention as part of a logging refactor.

## Examples

Flutter at an owner that consumes a failure, using the provided reporter and feature logger:

```dart
final context = ReportContext(
  feature: 'Post', operation: 'read', classification: 'post.read',
  workflow: PublicRecordContext(actorDid: actorDid, targetDid: targetDid),
  safeDiagnostics: {'appViewRequestId': requestId},
);
log.severe(DiagnosticMessage('Post load failed', context: context), error, stack);
await reporter.captureException(error, stackTrace: stack, context: context);
```

If the failure propagates to a provider/framework boundary, let that boundary capture instead. For a private consumed failure, use `PrivateOperationalFailureContext(accountDid: initiatingAccountDid, workflowRef: existingJobId)` rather than public record context.

Go supporting log plus explicit issue owner:

```go
input := observability.DiagnosticInput{
    Error: cause,
    Context: observability.EventContext{
        "component": "api", "operation": "post.read", "failure_stage": "query", "result": "error",
    },
    Workflow: observability.PublicRecordContext{ActorDID: actorDID, TargetDID: targetDID},
}
observability.LogDiagnostic(ctx, logger, input)
observer.CaptureDiagnostic(ctx, input)
```

`ObservePrivateFailure` already owns worker capture eligibility and its supporting log. Do not capture it again.

## Verification checklist

- Preserve native typed cause chains, supplied/attached stacks, reviewed static explanations, vetted status/code, native symbolication metadata and permitted references.
- Choose public/private context at the source; never serialize models or interpolate private prose.
- Let SDK integrations own automatic errors, Riverpod own provider failures, and consumed failures capture explicitly; supporting logs never capture implicitly.
- Keep server path diagnostics and client operation/correlation diagnostics separate.
- Verify serialized local and SDK output with both retained positive fields and protected-value canaries, safe breadcrumb timelines and isolated request scopes. Verify production release symbolication separately; upload configuration alone is not proof.
- Run focused suites, `just test`, Flutter tests and analysis. Preserve response/UI/retry/fencing/ACK behavior.
- Record unexecuted device/production checks in [validation evidence](../changes/2026-10-02-logging-error-reporting/06-validation-evidence.md). Mock envelopes do not prove production retrieval; do not inject synthetic production failures.

## Flutter error-reporting consent

Error reporting is an optional, device-wide preference, off until explicitly enabled in onboarding or Settings → Preferences → Error reporting. Load the persisted choice before SDK initialization on every platform. Enabling starts Sentry with the existing diagnostic privacy filters and build configuration; disabling closes the SDK and its automatic integrations. Existing explicit error owners use the same stable reporter so preference changes apply without restarting the app. Protected local diagnostics remain available regardless of consent.

The onboarding age-and-policy declaration remains mandatory and independent of error-reporting consent. Do not send app diagnostics merely because onboarding is complete or a user changes accounts.
