package observability_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/getsentry/sentry-go"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/federatedhttp"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/testdb"
)

func TestRepositoryWorkerEscalatesPersistentFailureWithoutStoppingRecovery(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	now := time.Date(2026, 10, 8, 0, 0, 0, 0, time.UTC)
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	did := syntax.DID("did:plc:public-repository")
	if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatal(err)
	}
	var local bytes.Buffer
	logger := slog.New(observability.NewDiagnosticHandler(slog.NewJSONHandler(&local, nil)))
	transport := &sentry.MockTransport{}
	observer := observability.New(observability.Config{Env: "test", Logger: logger, LogsEnabled: true, SentryDSN: "https://public@example.invalid/1", SentryTransport: transport})
	cause := errors.Join(ingestion.ErrReconciliationSourceChanged, errors.New("password=private-repository-canary"))
	worker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{
		Store: store, Logger: logger, Observer: observer, WorkerID: "test", PollInterval: time.Second, LeaseDuration: time.Minute,
		BatchSize: 1, BackoffMin: time.Second, BackoffMax: time.Minute, AlertAttempts: 2,
		Handler: func(context.Context, ingestion.RepositoryClaim) (string, error) { return "", cause },
	})
	if err != nil {
		t.Fatal(err)
	}
	for attempt := 1; attempt <= 3; attempt++ {
		local.Reset()
		count, err := worker.RunOnce(ctx)
		if count != 1 || !errors.Is(err, cause) {
			t.Fatalf("attempt %d lost returned cause: %d %v", attempt, count, err)
		}
		if !observer.Flush(time.Second) {
			t.Fatal("flush failed")
		}
		level, result := "WARN", "retry"
		if attempt >= 2 {
			level, result = "ERROR", "exhausted"
		}
		if !strings.Contains(local.String(), `"level":"`+level+`"`) || !strings.Contains(local.String(), `"result":"`+result+`"`) {
			t.Fatalf("wrong severity: %s", local.String())
		}
		issues, logs := 0, 0
		for _, event := range transport.Events() {
			if len(event.Exception) > 0 {
				issues++
				data, _ := json.Marshal(event)
				for _, want := range []string{did.String(), "tap.repository.pds_reconcile", "exhausted", "errorString", "source_changed", "tap source changed during repository reconciliation"} {
					if !strings.Contains(string(data), want) {
						t.Errorf("issue missing %s: %s", want, data)
					}
				}
			}
			for _, log := range event.Logs {
				logs++
				want := sentry.LogLevelWarn
				if logs >= 2 {
					want = sentry.LogLevelError
				}
				if log.Level != want {
					t.Errorf("log %d severity=%s want=%s", logs, log.Level, want)
				}
			}
			data, _ := json.Marshal(event)
			if strings.Contains(string(data), "private-repository-canary") {
				t.Fatal("protected prose leaked into Sentry")
			}
		}
		if issues != attempt-1 || logs != attempt {
			t.Fatalf("attempt %d: issues=%d logs=%d", attempt, issues, logs)
		}
		if strings.Contains(local.String(), "private-repository-canary") {
			t.Fatal("protected prose leaked locally")
		}
		job, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile)
		if err != nil || job.State != "pending" || job.Attempts != attempt {
			t.Fatalf("retry changed: %+v %v", job, err)
		}
		now = job.NextAttemptAt.Add(time.Millisecond)
	}
}

func TestRepositoryWorkerAlertsOncePerOversizedEpisode(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	now := time.Date(2026, 10, 8, 1, 0, 0, 0, time.UTC)
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	did := syntax.DID("did:plc:oversized-repository")
	enqueue := func() {
		t.Helper()
		if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil {
			t.Fatal(err)
		}
	}
	enqueue()

	var local bytes.Buffer
	logger := slog.New(observability.NewDiagnosticHandler(slog.NewJSONHandler(&local, nil)))
	transport := &sentry.MockTransport{}
	observer := observability.New(observability.Config{Env: "test", Logger: logger, LogsEnabled: true, SentryDSN: "https://public@example.invalid/1", SentryTransport: transport})
	cause := &federatedhttp.Error{
		Kind: federatedhttp.KindResponseTooLarge, Purpose: federatedhttp.PurposePDSRepositoryRepair,
		Cause: errors.New("password=private-oversize-canary"),
	}
	var expireClaim, recoverRepository bool
	worker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{
		Store: store, Logger: logger, Observer: observer, WorkerID: "oversized-test",
		PollInterval: time.Second, LeaseDuration: time.Minute, BatchSize: 1,
		BackoffMin: time.Second, BackoffMax: time.Minute, AlertAttempts: 2,
		Handler: func(context.Context, ingestion.RepositoryClaim) (string, error) {
			if expireClaim {
				now = now.Add(2 * time.Minute)
			}
			if recoverRepository {
				return "verified-revision", nil
			}
			return "", oversizedRepositoryDiagnostic{cause}
		},
	})
	if err != nil {
		t.Fatal(err)
	}

	readJob := func() ingestion.RepositoryJob {
		t.Helper()
		job, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile)
		if err != nil {
			t.Fatal(err)
		}
		return job
	}
	runOversized := func(wantIssues int, wantLevel string) error {
		t.Helper()
		local.Reset()
		count, runErr := worker.RunOnce(ctx)
		if count != 1 || !errors.Is(runErr, cause) {
			t.Fatalf("oversized attempt lost returned cause: %d %v", count, runErr)
		}
		if !observer.Flush(time.Second) {
			t.Fatal("flush failed")
		}
		log := local.String()
		for _, want := range []string{`"level":"` + wantLevel + `"`, `"reason":"download_oversized"`, did.String(), "response_too_large"} {
			if !strings.Contains(log, want) {
				t.Fatalf("oversized log missing %s: %s", want, log)
			}
		}
		if strings.Contains(log, "private-oversize-canary") {
			t.Fatal("protected prose leaked locally")
		}
		issues := 0
		for _, event := range transport.Events() {
			data, err := json.Marshal(event)
			if err != nil {
				t.Fatal(err)
			}
			encoded := string(data)
			if strings.Contains(encoded, "private-oversize-canary") {
				t.Fatal("protected prose leaked into Sentry")
			}
			if len(event.Exception) == 0 {
				continue
			}
			issues++
			for _, want := range []string{did.String(), "tap.repository.pds_reconcile", "repository snapshot failure (download_oversized)", "federated HTTP pds_repository_repair: response_too_large"} {
				if !strings.Contains(encoded, want) {
					t.Errorf("oversized issue missing %s: %s", want, encoded)
				}
			}
		}
		if issues != wantIssues {
			t.Fatalf("Sentry issues=%d, want %d", issues, wantIssues)
		}
		return runErr
	}

	runOversized(1, "ERROR")
	first := readJob()
	if first.State != "pending" || first.LastReasonCode != "download_oversized" || !first.NextAttemptAt.Equal(now.Add(time.Hour)) {
		t.Fatalf("oversized retry job=%+v", first)
	}
	now = now.Add(time.Minute)
	if err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		return store.EnqueueRepositoryJobTx(ctx, tx, did, ingestion.RepositoryJobPDSReconcile)
	}); err != nil {
		t.Fatal(err)
	}
	if count, err := worker.RunOnce(ctx); count != 0 || err != nil {
		t.Fatalf("automatic enqueue bypassed oversized retry: count=%d err=%v", count, err)
	}
	if queued := readJob(); !queued.NextAttemptAt.Equal(first.NextAttemptAt) || queued.LastReasonCode != first.LastReasonCode {
		t.Fatalf("automatic enqueue changed the retry: %+v", queued)
	}
	enqueue()
	if queued := readJob(); !queued.NextAttemptAt.Equal(now) || queued.LastReasonCode != first.LastReasonCode {
		t.Fatalf("operator reconcile did not requeue immediately: %+v", queued)
	}

	runOversized(1, "WARN")
	second := readJob()
	if second.State != "pending" || second.LastReasonCode != "download_oversized" || !second.NextAttemptAt.Equal(now.Add(time.Hour)) {
		t.Fatalf("repeated oversized retry job=%+v", second)
	}
	now = second.NextAttemptAt

	expireClaim = true
	if err := runOversized(2, "ERROR"); !errors.Is(err, ingestion.ErrProjectionLeaseLost) {
		t.Fatalf("oversized retry discarded persistence failure: %v", err)
	}
	if stale := readJob(); stale.State != "processing" || stale.LastReasonCode != "download_oversized" {
		t.Fatalf("expired claim changed the persisted retry episode: %+v", stale)
	}

	expireClaim, recoverRepository = false, true
	if count, err := worker.RunOnce(ctx); count != 1 || err != nil {
		t.Fatalf("recover repository: count=%d err=%v", count, err)
	}
	if recovered := readJob(); recovered.State != "complete" || recovered.LastReasonCode != "" || recovered.LastSuccessfulAt == nil {
		t.Fatalf("complete retry job=%+v", recovered)
	}
	enqueue()
	recoverRepository = false
	runOversized(3, "ERROR")
}

type oversizedRepositoryDiagnostic struct{ cause error }

func (err oversizedRepositoryDiagnostic) Error() string  { return err.cause.Error() }
func (err oversizedRepositoryDiagnostic) Unwrap() error  { return err.cause }
func (oversizedRepositoryDiagnostic) ReasonCode() string { return "download_oversized" }
