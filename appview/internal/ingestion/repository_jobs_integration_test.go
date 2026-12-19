package ingestion_test

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/testdb"
)

func TestRepositoryReconciliationSurvivesFailureRestartAndLeaseReclaim(t *testing.T) {
	pool := testdb.WithSchema(t, ingestionProjectionFixtureDDL)
	applyTapDurabilityMigration(t, pool)
	now := time.Date(2026, 8, 14, 14, 0, 0, 0, time.UTC)
	clock := func() time.Time { return now }
	store, err := ingestion.NewStore(pool, clock)
	if err != nil {
		t.Fatalf("new ingestion store: %v", err)
	}
	ctx := context.Background()
	did := syntax.DID("did:plc:repository-owner")
	for attempt := 0; attempt < 2; attempt++ {
		if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobTapAddRepo); err != nil {
			t.Fatalf("enqueue repository attempt %d: %v", attempt, err)
		}
	}
	assertRepositoryJobCount(t, pool, did, 1)

	firstClaims, err := store.ClaimRepositoryJobs(ctx, ingestion.RepositoryClaimRequest{
		Worker: "repository-worker-a", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1,
	})
	if err != nil || len(firstClaims) != 1 {
		t.Fatalf("first repository claims=%+v err=%v", firstClaims, err)
	}
	remoteCause := errors.New("repository snapshot trust failure")
	remoteErr := repositoryJobReasonError{cause: remoteCause, reason: "signature_invalid"}
	if err := store.RunRepositoryJob(ctx, firstClaims[0], func(context.Context, ingestion.RepositoryClaim) (string, error) {
		return "", remoteErr
	}); !errors.Is(err, remoteCause) {
		t.Fatalf("repository failure error=%v", err)
	}
	pending, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobTapAddRepo)
	if err != nil || pending.State != "pending" || pending.LastReasonCode != "signature_invalid" {
		t.Fatalf("failed repository job=%+v err=%v, want retryable signature failure", pending, err)
	}

	// Recreating the store represents an AppView restart. The failed job is
	// persisted with backoff and can be reclaimed later.
	now = now.Add(2 * time.Second)
	restarted, err := ingestion.NewStore(pool, clock)
	if err != nil {
		t.Fatalf("restart ingestion store: %v", err)
	}
	secondClaims, err := restarted.ClaimRepositoryJobs(ctx, ingestion.RepositoryClaimRequest{
		Worker: "repository-worker-b", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1,
	})
	if err != nil || len(secondClaims) != 1 {
		t.Fatalf("second repository claims=%+v err=%v", secondClaims, err)
	}
	if secondClaims[0].Attempts != 2 {
		t.Fatalf("repository attempts=%d, want 2", secondClaims[0].Attempts)
	}
	if err := restarted.RunRepositoryJob(ctx, secondClaims[0], func(_ context.Context, claim ingestion.RepositoryClaim) (string, error) {
		if claim.DID != did || claim.Kind != ingestion.RepositoryJobTapAddRepo {
			t.Fatalf("repository claim=%+v", claim)
		}
		return "3m-authoritative", nil
	}); err != nil {
		t.Fatalf("complete repository job: %v", err)
	}
	job, err := restarted.RepositoryJob(ctx, did, ingestion.RepositoryJobTapAddRepo)
	if err != nil || job.State != "complete" || job.AuthoritativeRevision != "3m-authoritative" {
		t.Fatalf("completed repository job=%+v err=%v", job, err)
	}
}

func TestRepositorySnapshotFailuresRemainDurablyRetryable(t *testing.T) {
	pool := testdb.WithSchema(t, ingestionProjectionFixtureDDL)
	applyTapDurabilityMigration(t, pool)
	now := time.Date(2026, 8, 14, 15, 0, 0, 0, time.UTC)
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatalf("new ingestion store: %v", err)
	}
	ctx := context.Background()
	for _, tc := range []struct {
		name   string
		reason string
		delay  time.Duration
	}{
		{"trust", "signature_invalid", time.Second},
		{"budget", "verification_budget_exceeded", time.Hour},
		{"scratch", "scratch_unavailable", time.Second},
	} {
		t.Run(tc.name, func(t *testing.T) {
			did := syntax.DID("did:plc:snapshot-retry-" + tc.name)
			if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil {
				t.Fatalf("enqueue snapshot job: %v", err)
			}
			claims, err := store.ClaimRepositoryJobs(ctx, ingestion.RepositoryClaimRequest{
				Worker: "snapshot-worker", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1,
			})
			if err != nil || len(claims) != 1 {
				t.Fatalf("snapshot claims=%+v err=%v", claims, err)
			}
			cause := errors.New("snapshot failed")
			err = store.RunRepositoryJob(ctx, claims[0], func(context.Context, ingestion.RepositoryClaim) (string, error) {
				return "", repositoryJobReasonError{cause: cause, reason: tc.reason}
			})
			if !errors.Is(err, cause) {
				t.Fatalf("snapshot job lost the original error: %v", err)
			}
			job, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile)
			if err != nil || job.State != "pending" || job.Attempts != 1 ||
				job.LastReasonCode != tc.reason || !job.NextAttemptAt.Equal(now.Add(tc.delay)) || job.LastSuccessfulAt != nil {
				t.Fatalf("retryable snapshot job=%+v err=%v", job, err)
			}
		})
	}
}

func TestRepositoryWorkerEmitsAlertableSecretFreeRepairHealth(t *testing.T) {
	pool := testdb.WithSchema(t, ingestionProjectionFixtureDDL)
	applyTapDurabilityMigration(t, pool)
	now := time.Date(2026, 8, 14, 16, 0, 0, 0, time.UTC)
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatalf("new ingestion store: %v", err)
	}
	if err := store.EnqueueRepositoryJob(context.Background(), syntax.DID("did:plc:metric-canary"), ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatalf("enqueue repository job: %v", err)
	}
	now = now.Add(16 * time.Minute)
	recorder := observability.NewInMemoryMetricRecorder()
	observer := observability.New(observability.Config{MetricRecorder: recorder})
	worker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{
		Store: store,
		Handler: func(context.Context, ingestion.RepositoryClaim) (string, error) {
			return "", repositoryJobReasonError{cause: errors.New("secret oauth-token did:plc:metric-canary"), reason: "signature_invalid"}
		},
		WorkerID: "metric-worker", PollInterval: time.Second, LeaseDuration: time.Minute,
		BatchSize: 1, BackoffMin: time.Second, BackoffMax: time.Minute,
		AlertAge: 15 * time.Minute, AlertAttempts: 5, Observer: observer,
	})
	if err != nil {
		t.Fatalf("new repository worker: %v", err)
	}
	if count, err := worker.RunOnce(context.Background()); err == nil || count != 1 {
		t.Fatalf("run repository worker count=%d err=%v, want one retry", count, err)
	}

	calls := recorder.Calls()
	var sawAlert, sawFailure bool
	for _, call := range calls {
		if err := observability.ValidateMetricCall(call); err != nil {
			t.Fatalf("unsafe migration metric %#v: %v", call, err)
		}
		if call.Name == "craftsky_appview_repository_repair_alert" && call.Value == 1 {
			sawAlert = true
		}
		if call.Name == "craftsky_appview_repository_repairs_total" && call.Attributes["reason"] == "signature_invalid" {
			sawFailure = true
		}
	}
	if !sawAlert || !sawFailure {
		t.Fatalf("migration metrics alert=%v failure=%v calls=%#v", sawAlert, sawFailure, calls)
	}
}

func TestRepositoryRepairReenqueueStartsFreshConsecutiveAttemptEpisode(t *testing.T) {
	pool := testdb.WithSchema(t, ingestionProjectionFixtureDDL)
	applyTapDurabilityMigration(t, pool)
	now := time.Date(2026, 8, 14, 17, 0, 0, 0, time.UTC)
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatalf("new ingestion store: %v", err)
	}
	ctx := context.Background()
	did := syntax.DID("did:plc:fresh-repair-episode")
	if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatalf("enqueue old repair: %v", err)
	}
	for attempt := 1; attempt <= 6; attempt++ {
		claims, claimErr := store.ClaimRepositoryJobs(ctx, ingestion.RepositoryClaimRequest{
			Worker: "episode-worker", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1,
		})
		if claimErr != nil || len(claims) != 1 {
			t.Fatalf("claim attempt %d: claims=%+v err=%v", attempt, claims, claimErr)
		}
		runErr := store.RunRepositoryJob(ctx, claims[0], func(context.Context, ingestion.RepositoryClaim) (string, error) {
			if attempt < 6 {
				return "", repositoryJobReasonError{cause: errors.New("retry repair"), reason: "remote_unavailable"}
			}
			return "revision-old", nil
		})
		if attempt < 6 && runErr == nil {
			t.Fatalf("repair attempt %d unexpectedly succeeded", attempt)
		}
		if attempt == 6 && runErr != nil {
			t.Fatalf("complete old repair: %v", runErr)
		}
		now = now.Add(time.Second)
	}
	now = now.Add(time.Hour)
	if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatalf("enqueue fresh repair episode: %v", err)
	}
	health, err := store.RepositoryBacklogHealth(ctx)
	if err != nil {
		t.Fatalf("inspect fresh repair health: %v", err)
	}
	if health.Pending != 1 || health.MaxAttempts != 0 || health.OldestAge != 0 {
		t.Fatalf("fresh repair health=%+v, want one age-zero job with zero consecutive attempts", health)
	}
}

func TestRepositoryWorkerAlertsInCycleThatFifthAttemptFails(t *testing.T) {
	pool := testdb.WithSchema(t, ingestionProjectionFixtureDDL)
	applyTapDurabilityMigration(t, pool)
	now := time.Date(2026, 8, 14, 18, 0, 0, 0, time.UTC)
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatalf("new ingestion store: %v", err)
	}
	if err := store.EnqueueRepositoryJob(context.Background(), syntax.DID("did:plc:fifth-repair-attempt"), ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatalf("enqueue repository job: %v", err)
	}
	recorder := observability.NewInMemoryMetricRecorder()
	observer := observability.New(observability.Config{MetricRecorder: recorder})
	worker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{
		Store: store,
		Handler: func(context.Context, ingestion.RepositoryClaim) (string, error) {
			return "", repositoryJobReasonError{cause: errors.New("retry repair"), reason: "remote_unavailable"}
		},
		WorkerID: "fifth-attempt-worker", PollInterval: time.Second, LeaseDuration: time.Minute,
		BatchSize: 1, BackoffMin: time.Second, BackoffMax: time.Second,
		AlertAge: time.Hour, AlertAttempts: 5, Observer: observer,
	})
	if err != nil {
		t.Fatalf("new repository worker: %v", err)
	}
	for attempt := 1; attempt <= 5; attempt++ {
		if count, runErr := worker.RunOnce(context.Background()); runErr == nil || count != 1 {
			t.Fatalf("run attempt %d count=%d err=%v", attempt, count, runErr)
		}
		now = now.Add(time.Second)
	}
	var alert bool
	for _, call := range recorder.Calls() {
		if call.Name == "craftsky_appview_repository_repair_alert" && call.Value == 1 {
			alert = true
		}
	}
	if !alert {
		t.Fatal("fifth consecutive failure did not emit an alert in the same worker cycle")
	}
}

func TestRepositoryWorkerStartsLeasesAtExecutionAndDoesNotRepeatExpiredClaim(t *testing.T) {
	pool := testdb.WithSchema(t, ingestionProjectionFixtureDDL)
	applyTapDurabilityMigration(t, pool)
	now := time.Date(2026, 8, 14, 19, 0, 0, 0, time.UTC)
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	ctx := context.Background()
	did := syntax.DID("did:plc:repository-leases")
	if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatal(err)
	}
	now = now.Add(time.Second)
	if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobTapAddRepo); err != nil {
		t.Fatal(err)
	}

	reconcileRuns := 0
	addRuns := 0
	worker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{
		Store: store, WorkerID: "repository-worker", PollInterval: time.Second, BatchSize: 3,
		LeaseDuration: 30 * time.Second, ReconcileLeaseDuration: 3 * time.Minute,
		BackoffMin: time.Second, BackoffMax: time.Minute,
		Handler: func(ctx context.Context, claim ingestion.RepositoryClaim) (string, error) {
			switch claim.Kind {
			case ingestion.RepositoryJobPDSReconcile:
				reconcileRuns++
				if reconcileRuns != 1 || !claim.LeaseExpiresAt.Equal(now.Add(3*time.Minute)) {
					t.Fatalf("unexpected reconciliation claim: %+v", claim)
				}
				queued, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobTapAddRepo)
				if err != nil || queued.State != "pending" || !queued.LeaseExpiresAt.IsZero() {
					t.Fatalf("waiting job already leased: %+v %v", queued, err)
				}
				now = now.Add(4 * time.Minute)
			case ingestion.RepositoryJobTapAddRepo:
				addRuns++
				if addRuns != 1 || !claim.LeaseExpiresAt.Equal(now.Add(30*time.Second)) {
					t.Fatalf("unexpected Tap add claim: %+v", claim)
				}
			}
			return "", nil
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	if count, err := worker.RunOnce(ctx); count != 2 || !errors.Is(err, ingestion.ErrProjectionLeaseLost) {
		t.Fatalf("run batch: count=%d err=%v", count, err)
	}
	if job, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobTapAddRepo); err != nil || job.State != "complete" {
		t.Fatalf("later job did not complete: %+v %v", job, err)
	}
	if job, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil || job.State != "processing" || job.Attempts != 1 {
		t.Fatalf("expired claim should remain available for next cycle: %+v %v", job, err)
	}
}

type repositoryJobReasonError struct {
	cause  error
	reason string
}

func (err repositoryJobReasonError) Error() string      { return err.cause.Error() }
func (err repositoryJobReasonError) Unwrap() error      { return err.cause }
func (err repositoryJobReasonError) ReasonCode() string { return err.reason }

func assertRepositoryJobCount(t *testing.T, pool interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, did syntax.DID, want int) {
	t.Helper()
	var count int
	if err := pool.QueryRow(context.Background(), `SELECT count(*) FROM index_repository_jobs WHERE did=$1`, did).Scan(&count); err != nil || count != want {
		t.Fatalf("repository jobs=%d want=%d err=%v", count, want, err)
	}
}

func TestRepositoryWorkerLeaseDiagnosticsPreserveFencingAndMixedCause(t *testing.T) {
	for _, mode := range []string{"superseded", "expired", "mixed", "source_changed", "repeated"} {
		t.Run(mode, func(t *testing.T) {
			pool := testdb.WithSchema(t, ingestionProjectionFixtureDDL)
			applyTapDurabilityMigration(t, pool)
			now := time.Date(2026, 10, 7, 0, 0, 0, 0, time.UTC)
			store, err := ingestion.NewStore(pool, func() time.Time { return now })
			if err != nil {
				t.Fatal(err)
			}
			did := syntax.DID("did:plc:public-repository")
			ctx := context.Background()
			if err := store.EnqueueRepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile); err != nil {
				t.Fatal(err)
			}
			var logs bytes.Buffer
			logger := slog.New(observability.NewDiagnosticHandler(slog.NewJSONHandler(&logs, nil)))
			cause := &repositoryDiagnosticCause{}
			worker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{Store: store, Logger: logger,
				AlertAttempts: func() int {
					if mode == "repeated" {
						return 1
					}
					return 5
				}(), WorkerID: "test", PollInterval: time.Second, LeaseDuration: time.Minute, BatchSize: 1, BackoffMin: time.Second, BackoffMax: time.Minute,
				Handler: func(ctx context.Context, claim ingestion.RepositoryClaim) (string, error) {
					if mode == "expired" {
						now = now.Add(2 * time.Minute)
					} else if err := store.EnqueueRepositoryJob(ctx, did, claim.Kind); err != nil {
						t.Fatal(err)
					}
					if mode == "source_changed" {
						return "", ingestion.ErrReconciliationSourceChanged
					}
					if mode == "mixed" {
						return "", cause
					}
					return "rev", nil
				},
			})
			if err != nil {
				t.Fatal(err)
			}
			count, err := worker.RunOnce(ctx)
			if count != 1 || !errors.Is(err, ingestion.ErrProjectionLeaseLost) {
				t.Fatalf("fencing changed: %d %v", count, err)
			}
			if mode == "mixed" && !errors.Is(err, cause) {
				t.Fatal("original cause lost")
			}
			for _, want := range []string{did.String(), "pds_reconcile", `"attempt":1`} {
				if !strings.Contains(logs.String(), want) {
					t.Errorf("missing %s: %s", want, logs.String())
				}
			}
			wantLevel, wantReason := "WARN", "lease_expired"
			if mode == "superseded" {
				wantLevel, wantReason = "WARN", "lease_superseded"
			}
			if mode == "repeated" {
				wantLevel = "ERROR"
				wantReason = "lease_superseded"
			}
			if mode == "source_changed" {
				wantReason = "source_changed"
				if !errors.Is(err, ingestion.ErrReconciliationSourceChanged) || !strings.Contains(logs.String(), "tap source changed during repository reconciliation") {
					t.Errorf("source cause/explanation lost: %v %s", err, logs.String())
				}
			}
			if mode == "mixed" {
				wantReason = "remote_unavailable"
			}
			if !strings.Contains(logs.String(), `"level":"`+wantLevel+`"`) || !strings.Contains(logs.String(), wantReason) {
				t.Errorf("wrong diagnostic: %s", logs.String())
			}
			if mode == "mixed" && !strings.Contains(logs.String(), "repositoryDiagnosticCause") {
				t.Error("typed handler cause absent")
			}
			if strings.Contains(logs.String(), "private-canary") {
				t.Error("cause prose leaked")
			}
			job, err := store.RepositoryJob(ctx, did, ingestion.RepositoryJobPDSReconcile)
			if err != nil || job.State == "complete" {
				t.Fatalf("stale job completed: %+v %v", job, err)
			}
		})
	}
}

type repositoryDiagnosticCause struct{}

func (*repositoryDiagnosticCause) Error() string      { return "private-canary" }
func (*repositoryDiagnosticCause) ReasonCode() string { return "remote_unavailable" }
