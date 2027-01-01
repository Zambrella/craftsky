package chat

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/atclient"
	"github.com/bluesky-social/indigo/atproto/identity"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgtype"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/federatedhttp"
	"social.craftsky/appview/internal/observability"
)

func TestTransientSyncUpstreamFailureUsesTypedCauses(t *testing.T) {
	upstream := &atclient.APIError{StatusCode: http.StatusBadGateway}
	local := &pgconn.PgError{Code: "57014"}
	for _, test := range []struct {
		name string
		err  error
		want bool
	}{
		{"wrapped gateway error", &syncFailure{cause: upstream}, true},
		{"HTTP deadline", &url.Error{Err: context.DeadlineExceeded}, true},
		{"federated connection refused", &federatedhttp.Error{Kind: federatedhttp.KindUpstreamFailure, Cause: syscall.ECONNREFUSED}, true},
		{"wrapped federated timeout", &url.Error{Err: &federatedhttp.Error{Kind: federatedhttp.KindTimeout}}, true},
		{"DID resolution transport timeout", errors.Join(identity.ErrDIDResolutionFailed, &url.Error{Err: context.DeadlineExceeded}), true},
		{"unattributed DID resolution failure", identity.ErrDIDResolutionFailed, false},
		{"OAuth discovery unavailable", observability.OAuthRequestFailure(errors.New("HTTP error fetching protected resource document: 503")), true},
		{"OAuth refresh timed out before a response", observability.OAuthRefreshFailure(fmt.Errorf("failed to refresh OAuth tokens: %w", &url.Error{Err: context.DeadlineExceeded})), true},
		{"OAuth refresh rejected", observability.OAuthRefreshFailure(errors.New("failed to refresh OAuth tokens: token refresh failed (HTTP 400): invalid_grant")), false},
		{"unattributed deadline", context.DeadlineExceeded, false},
		{"database error", local, false},
		{"mixed failure", &syncFailure{cause: errors.Join(upstream, local)}, false},
		{"provider response rejected", ErrProviderResponse, false},
		{"federated destination rejected", &federatedhttp.Error{Kind: federatedhttp.KindDestinationRejected}, false},
	} {
		t.Run(test.name, func(t *testing.T) {
			if got := transientSyncUpstreamFailure(test.err); got != test.want {
				t.Errorf("transient = %t, want %t", got, test.want)
			}
		})
	}
}

type syncReport struct {
	cause   error
	stage   string
	outcome string
	attempt int
}

type recordingSyncObserver struct{ reports []syncReport }

func (observer *recordingSyncObserver) ObservePrivateFailure(_ context.Context, cause error, _ syntax.DID, _, _ string, stage, outcome string, attempt int) {
	observer.reports = append(observer.reports, syncReport{cause: cause, stage: stage, outcome: outcome, attempt: attempt})
}

func TestSyncReportsSustainedUpstreamFailureOnce(t *testing.T) {
	unavailable := true
	service, store, info := newServiceFixture(t, true, append(auth.DefaultScopes(), auth.OptionalChatScopes()...), roundTripFunc(func(r *http.Request) (*http.Response, error) {
		status, body := http.StatusOK, `{"chatDisabled":false}`
		if strings.HasSuffix(r.URL.Path, "getLog") {
			if unavailable {
				status, body = http.StatusBadGateway, `{"error":"InternalServerError"}`
			} else {
				body = `{"cursor":"saved-cursor","logs":[]}`
			}
		}
		return &http.Response{StatusCode: status, Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	}))
	base := time.Now().UTC().Truncate(time.Microsecond).Add(time.Hour)
	if _, err := store.pool.Exec(t.Context(), `INSERT INTO chat_sync_state(owner_did,phase,cursor) VALUES($1,'ready','saved-cursor')`, info.DID); err != nil {
		t.Fatal(err)
	}
	observer := &recordingSyncObserver{}
	for _, step := range []struct {
		name      string
		elapsed   time.Duration
		outcome   string
		attempt   int
		since     time.Duration
		reported  bool
		cancelled bool
	}{
		{name: "first failure", outcome: "retry", attempt: 1},
		{name: "still below threshold", elapsed: 119 * time.Second, outcome: "retry", attempt: 2},
		{name: "worker shutdown", elapsed: 121 * time.Second, cancelled: true},
		{name: "first poll beyond threshold", elapsed: 126 * time.Second, outcome: "exhausted", attempt: 4, reported: true},
		{name: "same streak", elapsed: 140 * time.Second, outcome: "retry", attempt: 5, reported: true},
		{name: "recovery", elapsed: 165 * time.Second},
		{name: "new streak", elapsed: 196 * time.Second, outcome: "retry", attempt: 1, since: 196 * time.Second},
		{name: "new streak escalates", elapsed: 316 * time.Second, outcome: "exhausted", attempt: 2, since: 196 * time.Second, reported: true},
	} {
		t.Run(step.name, func(t *testing.T) {
			unavailable = step.outcome != ""
			now := base.Add(step.elapsed)
			// Create a new worker each time so the test relies on persisted state.
			worker, err := NewSynchronizer(service, backgroundSessionFunc(func(context.Context, syntax.DID, []string) (string, error) {
				if step.cancelled {
					return "", context.Canceled
				}
				return info.SessionID, nil
			}), SyncOptions{Now: func() time.Time { return now }, Jitter: func() float64 { return 0 }, Observer: observer})
			if err != nil {
				t.Fatal(err)
			}
			before := len(observer.reports)
			pollErr := worker.Poll(t.Context(), info.DID)
			worker.reportSyncFailure(t.Context(), info.DID, pollErr)
			switch {
			case step.cancelled:
				if !errors.Is(pollErr, context.Canceled) || len(observer.reports) != before {
					t.Fatalf("shutdown error = %v, observations = %d", pollErr, len(observer.reports)-before)
				}
			case step.outcome == "":
				if pollErr != nil || len(observer.reports) != before {
					t.Fatalf("recovery error = %v, observations = %d", pollErr, len(observer.reports)-before)
				}
			default:
				if len(observer.reports) != before+1 {
					t.Fatalf("observations = %d, want 1", len(observer.reports)-before)
				}
				report := observer.reports[before]
				var upstream *atclient.APIError
				if report.outcome != step.outcome || report.stage != "get_log_incremental" || report.attempt != step.attempt || !errors.As(report.cause, &upstream) || upstream.StatusCode != http.StatusBadGateway {
					t.Fatalf("report = %+v, want get_log_incremental %s attempt %d with upstream 502", report, step.outcome, step.attempt)
				}
			}
			var since pgtype.Timestamptz
			var reported bool
			var cursor string
			if err := store.pool.QueryRow(t.Context(), `SELECT upstream_failure_since,upstream_failure_reported,cursor FROM chat_sync_state WHERE owner_did=$1`, info.DID).Scan(&since, &reported, &cursor); err != nil {
				t.Fatal(err)
			}
			wantStreak := step.outcome != "" || step.cancelled
			if cursor != "saved-cursor" || reported != step.reported || since.Valid != wantStreak || wantStreak && !since.Time.Equal(base.Add(step.since)) {
				t.Fatalf("stored streak = %v, reported = %t, cursor = %q", since, reported, cursor)
			}
		})
	}
}

func TestSyncRetryFinalizationFailureIsReportable(t *testing.T) {
	service, store, info := newServiceFixture(t, true, append(auth.DefaultScopes(), auth.OptionalChatScopes()...), nil)
	if _, err := store.pool.Exec(t.Context(), `ALTER TABLE chat_sync_state ADD CONSTRAINT test_reject_retry CHECK (upstream_failure_since IS NULL)`); err != nil {
		t.Fatal(err)
	}
	upstream := &atclient.APIError{StatusCode: http.StatusBadGateway}
	observer := &recordingSyncObserver{}
	worker, err := NewSynchronizer(service, backgroundSessionFunc(func(context.Context, syntax.DID, []string) (string, error) {
		return "", upstream
	}), SyncOptions{Now: func() time.Time { return time.Now().Add(time.Hour) }, Observer: observer})
	if err != nil {
		t.Fatal(err)
	}
	pollErr := worker.Poll(t.Context(), info.DID)
	worker.reportSyncFailure(t.Context(), info.DID, pollErr)
	if len(observer.reports) != 1 {
		t.Fatalf("observations = %d, want 1", len(observer.reports))
	}
	report := observer.reports[0]
	var local *pgconn.PgError
	if report.stage != "finalize_failure" || report.outcome != "terminal" || !errors.Is(report.cause, upstream) || !errors.As(report.cause, &local) || local.Code != "23514" {
		t.Fatalf("report = %+v, want both upstream and database errors", report)
	}
}

func TestSyncSupersededClaimDoesNotReportUpstreamFailure(t *testing.T) {
	service, store, info := newServiceFixture(t, true, append(auth.DefaultScopes(), auth.OptionalChatScopes()...), nil)
	if _, err := store.pool.Exec(t.Context(), `INSERT INTO chat_sync_state(owner_did,upstream_failure_since) VALUES($1,now()-interval '3 minutes')`, info.DID); err != nil {
		t.Fatal(err)
	}
	upstream := &atclient.APIError{StatusCode: http.StatusBadGateway}
	observer := &recordingSyncObserver{}
	worker, err := NewSynchronizer(service, backgroundSessionFunc(func(ctx context.Context, owner syntax.DID, _ []string) (string, error) {
		// Simulate resume replacing the in-flight poll's claim.
		_, err := store.pool.Exec(ctx, `UPDATE chat_sync_state SET claim_token=gen_random_uuid(),claim_expires_at=now()+interval '1 minute' WHERE owner_did=$1`, owner)
		if err != nil {
			return "", err
		}
		return "", upstream
	}), SyncOptions{Observer: observer})
	if err != nil {
		t.Fatal(err)
	}
	pollErr := worker.Poll(t.Context(), info.DID)
	worker.reportSyncFailure(t.Context(), info.DID, pollErr)
	if !errors.Is(pollErr, ErrConnectionChanged) || !errors.Is(pollErr, upstream) || len(observer.reports) != 0 {
		t.Fatalf("poll error = %v, observations = %d, want a superseded claim without an observation", pollErr, len(observer.reports))
	}
	var claimed, reported bool
	if err := store.pool.QueryRow(t.Context(), `SELECT claim_token IS NOT NULL,upstream_failure_reported FROM chat_sync_state WHERE owner_did=$1`, info.DID).Scan(&claimed, &reported); err != nil {
		t.Fatal(err)
	}
	if !claimed || reported {
		t.Fatalf("replacement claim present = %t, escalation recorded = %t", claimed, reported)
	}
}
