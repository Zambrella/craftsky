package ingestion

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/tap"
)

const maxWorkerBatchSize = 1000

type ProjectionWorkerConfig struct {
	Observer      *observability.Observer
	Store         *Store
	Projector     Projector
	WorkerID      string
	PollInterval  time.Duration
	LeaseDuration time.Duration
	BatchSize     int
	BackoffMin    time.Duration
	BackoffMax    time.Duration
	Logger        *slog.Logger
}

type ProjectionWorker struct {
	config ProjectionWorkerConfig
	logger *slog.Logger
}

func NewProjectionWorker(config ProjectionWorkerConfig) (*ProjectionWorker, error) {
	if err := validateWorkerConfig(config.Store, config.WorkerID, config.PollInterval,
		config.LeaseDuration, config.BatchSize, config.BackoffMin, config.BackoffMax); err != nil {
		return nil, fmt.Errorf("projection worker: %w", err)
	}
	if config.Projector == nil {
		return nil, errors.New("projection worker requires a projector")
	}
	logger := config.Logger
	if logger == nil {
		logger = slog.Default()
	}
	return &ProjectionWorker{config: config, logger: logger}, nil
}

func (worker *ProjectionWorker) Run(ctx context.Context) error {
	return runWorkerLoop(ctx, worker.config.PollInterval, func(ctx context.Context) error {
		_, _ = worker.RunOnce(ctx) // Source-owned diagnostics retain each failure.
		return nil
	})
}

func (worker *ProjectionWorker) RunOnce(ctx context.Context) (int, error) {
	var batchErr error
	if worker.config.Store.trackWrites {
		index := WriteIndex{worker.config.Store, worker.config.Projector}
		// Give accepted and unresolved groups independent capacity on every poll.
		batchErr = errors.Join(
			runWriteAttempt(ctx, worker.logger, worker.config.Observer, "recover", index.recoverOne),
			runWriteAttempt(ctx, worker.logger, worker.config.Observer, "recover_group", index.recoverLiveGroup),
		)
	}
	claims, err := worker.config.Store.ClaimProjectionJobs(ctx, ProjectionClaimRequest{
		Worker: worker.config.WorkerID, LeaseToken: uuid.New(),
		LeaseDuration: worker.config.LeaseDuration, Limit: worker.config.BatchSize,
	})
	if err != nil {
		input := observability.DiagnosticInput{Error: err, Context: observability.EventContext{"component": "tap_projection", "operation": "tap.projection.claim", "failure_stage": "claim", "result": "retry"}}
		observability.LogDiagnostic(ctx, worker.logger, input)
		return 0, errors.Join(batchErr, err)
	}
	for _, claim := range claims {
		delay := exponentialBackoff(claim.Attempts, worker.config.BackoffMin, worker.config.BackoffMax)
		occurrenceCtx := observability.WithDiagnosticOccurrence(ctx)
		if worker.config.Observer != nil {
			occurrenceCtx = observability.WithRequestObserver(occurrenceCtx, worker.config.Observer)
		}
		var source SourceRecord
		var outcome tap.Outcome
		err := worker.config.Store.project(occurrenceCtx, claim, func(ctx context.Context, tx pgx.Tx, current SourceRecord) (tap.Outcome, error) {
			source = current
			var cause error
			outcome, cause = worker.config.Projector(ctx, tx, current)
			return outcome, cause
		}, delay)
		if err != nil || outcome.Kind == tap.OutcomePermanentInvalid {
			event := tap.Event{URI: claim.SourceURI, DID: claim.SourceURI.Authority().DID(), ID: claim.SourceEventID}
			if source.URI != "" {
				event = tap.Event{URI: source.URI, DID: source.DID, CID: source.CID, Collection: source.Collection, Rkey: source.Rkey, Record: source.Record, ID: source.SourceEventID}
			}
			if err != nil {
				outcome = tap.Retryable(tap.ReasonProjectionFailure)
			}
			input := tap.RecordFailureDiagnostic(event, outcome, err)
			input.Context["operation"] = "tap.projection"
			input.Context["attempt"] = claim.Attempts
			observability.LogDiagnostic(occurrenceCtx, worker.logger, input)
			if worker.config.Observer != nil {
				worker.config.Observer.CaptureDiagnostic(occurrenceCtx, input)
			}
		}
		if err != nil {
			batchErr = errors.Join(batchErr, err)
		}
	}
	return len(claims), batchErr
}

type RepositoryWorkerConfig struct {
	Verify                 WriteVerifier
	Store                  *Store
	Handler                RepositoryJobHandler
	WorkerID               string
	PollInterval           time.Duration
	LeaseDuration          time.Duration
	ReconcileLeaseDuration time.Duration
	BatchSize              int
	BackoffMin             time.Duration
	BackoffMax             time.Duration
	AlertAge               time.Duration
	AlertAttempts          int
	Logger                 *slog.Logger
	Observer               RepositoryRepairObserver
}

type RepositoryRepairObserver interface {
	CaptureDiagnostic(context.Context, observability.DiagnosticInput)
	ObserveRepositoryRepair(jobKind, result, reason string, duration time.Duration, attempt int)
	ObserveRepositoryRepairQueue(pending int, oldestAge time.Duration, maxAttempts int, alert bool)
}

type RepositoryWorker struct {
	config RepositoryWorkerConfig
	logger *slog.Logger
}

// QuarantineReplayWorkerConfig controls the bounded worker that consumes only
// operator-requested quarantine replays. The operation timeout must leave time
// inside the lease for the final compare-and-set update.
type QuarantineReplayWorkerConfig struct {
	Store            *Store
	Handler          QuarantineReplayHandler
	WorkerID         string
	PollInterval     time.Duration
	LeaseDuration    time.Duration
	OperationTimeout time.Duration
	BatchSize        int
	Logger           *slog.Logger
	Observer         *observability.Observer
}

type QuarantineReplayWorker struct {
	config QuarantineReplayWorkerConfig
	logger *slog.Logger
}

func NewQuarantineReplayWorker(config QuarantineReplayWorkerConfig) (*QuarantineReplayWorker, error) {
	if config.Store == nil {
		return nil, errors.New("quarantine replay worker requires a store")
	}
	if config.Handler == nil {
		return nil, errors.New("quarantine replay worker requires a handler")
	}
	if strings.TrimSpace(config.WorkerID) == "" || len(config.WorkerID) > 256 {
		return nil, errors.New("quarantine replay worker ID must contain 1 to 256 characters")
	}
	if config.PollInterval <= 0 || config.LeaseDuration <= config.PollInterval {
		return nil, errors.New("quarantine replay lease duration must exceed the positive poll interval")
	}
	if config.OperationTimeout <= 0 || config.OperationTimeout >= config.LeaseDuration {
		return nil, errors.New("quarantine replay operation timeout must be positive and shorter than the lease")
	}
	if config.BatchSize <= 0 || config.BatchSize > maxWorkerBatchSize {
		return nil, fmt.Errorf("quarantine replay batch size must be between 1 and %d", maxWorkerBatchSize)
	}
	logger := config.Logger
	if logger == nil {
		logger = slog.Default()
	}
	return &QuarantineReplayWorker{config: config, logger: logger}, nil
}

func (worker *QuarantineReplayWorker) Run(ctx context.Context) error {
	return runWorkerLoop(ctx, worker.config.PollInterval, func(ctx context.Context) error {
		_, _ = worker.RunOnce(ctx) // Source-owned diagnostics retain each failure.
		return nil
	})
}

func (worker *QuarantineReplayWorker) RunOnce(ctx context.Context) (int, error) {
	claims, err := worker.config.Store.ClaimQuarantine(ctx, QuarantineClaimRequest{
		Worker: worker.config.WorkerID, LeaseToken: uuid.New(),
		LeaseDuration: worker.config.LeaseDuration, Limit: worker.config.BatchSize,
	})
	if err != nil {
		observability.LogDiagnostic(ctx, worker.logger, observability.DiagnosticInput{Error: err, Context: observability.EventContext{"component": "tap_quarantine", "operation": "tap.quarantine.claim", "failure_stage": "claim", "result": "retry"}})
		return 0, err
	}
	var batchErr error
	for _, claim := range claims {
		occurrenceCtx := observability.WithRequestObserver(observability.WithDiagnosticOccurrence(ctx), worker.config.Observer)
		replayErr := worker.config.Store.ReplayQuarantine(occurrenceCtx, claim, func(_ context.Context, envelope []byte) (tap.Outcome, error) {
			operationCtx, cancel := context.WithTimeout(occurrenceCtx, worker.config.OperationTimeout)
			defer cancel()
			return worker.config.Handler(operationCtx, envelope)
		})
		if replayErr != nil {
			input := observability.DiagnosticInput{Error: replayErr, Context: observability.EventContext{"component": "tap_quarantine", "operation": "tap.quarantine.replay", "failure_stage": "replay", "result": "error"}, Workflow: observability.TapEventFailureContext{EventID: claim.TapEventID}}
			observability.LogDiagnostic(occurrenceCtx, worker.logger, input)
			worker.config.Observer.CaptureDiagnostic(occurrenceCtx, input)
			batchErr = errors.Join(batchErr, replayErr)
		}
	}
	return len(claims), batchErr
}

func NewRepositoryWorker(config RepositoryWorkerConfig) (*RepositoryWorker, error) {
	if err := validateWorkerConfig(config.Store, config.WorkerID, config.PollInterval,
		config.LeaseDuration, config.BatchSize, config.BackoffMin, config.BackoffMax); err != nil {
		return nil, fmt.Errorf("repository worker: %w", err)
	}
	if config.Handler == nil {
		return nil, errors.New("repository worker requires a handler")
	}
	if config.ReconcileLeaseDuration != 0 && config.ReconcileLeaseDuration <= config.PollInterval {
		return nil, errors.New("repository reconciliation lease duration must exceed the poll interval")
	}
	if config.AlertAge == 0 {
		config.AlertAge = 15 * time.Minute
	}
	if config.AlertAttempts == 0 {
		config.AlertAttempts = 5
	}
	if config.AlertAge < 0 || config.AlertAttempts < 0 {
		return nil, errors.New("repository worker alert thresholds must be positive")
	}
	logger := config.Logger
	if logger == nil {
		logger = slog.Default()
	}
	return &RepositoryWorker{config: config, logger: logger}, nil
}

func (worker *RepositoryWorker) Run(ctx context.Context) error {
	return runWorkerLoop(ctx, worker.config.PollInterval, func(ctx context.Context) error {
		_, _ = worker.RunOnce(ctx) // RunOnce logs each failure with its original cause/context.
		return nil
	})
}

func (worker *RepositoryWorker) RunOnce(ctx context.Context) (int, error) {
	worker.observeRepositoryHealth(ctx)
	worker.config.Store.observeWriteQueues(ctx)
	var batchErr error
	if worker.config.Verify != nil {
		store := worker.config.Store
		batchErr = errors.Join(
			runWriteAttempt(ctx, worker.logger, store.writeObserver, "verify", func(ctx context.Context) error {
				return store.VerifyNextWrite(ctx, worker.config.Verify)
			}),
			runWriteAttempt(ctx, worker.logger, store.writeObserver, "reconcile_group", store.queueHeldGroup),
		)
	}
	attempted := make([]uuid.UUID, 0, worker.config.BatchSize)
	for len(attempted) < worker.config.BatchSize {
		// Execution is sequential. Claim only the next job so queueing behind a
		// slow reconciliation cannot consume another job's lease.
		claims, err := worker.config.Store.claimRepositoryJobs(ctx, RepositoryClaimRequest{
			Worker: worker.config.WorkerID, LeaseToken: uuid.New(),
			LeaseDuration: worker.config.LeaseDuration, ReconcileLeaseDuration: worker.config.ReconcileLeaseDuration,
			Limit: 1,
		}, attempted)
		if err != nil {
			observability.LogDiagnostic(ctx, worker.logger, observability.DiagnosticInput{Error: err, Context: observability.EventContext{"component": "tap_repository", "operation": "tap.repository.claim", "failure_stage": "claim", "result": "retry"}})
			return len(attempted), errors.Join(batchErr, err)
		}
		if len(claims) == 0 {
			break
		}
		claim := claims[0]
		attempted = append(attempted, claim.ID)
		started := time.Now()
		delay := exponentialBackoff(claim.Attempts, worker.config.BackoffMin, worker.config.BackoffMax)
		occurrenceCtx := observability.WithDiagnosticOccurrence(ctx)
		rescheduledReason, runErr := worker.config.Store.runRepositoryJob(occurrenceCtx, claim, worker.config.Handler, delay)
		reason := "none"
		if runErr != nil {
			reason = repositoryJobFailureReason(runErr)
		}
		if worker.config.Observer != nil {
			result := "success"
			if runErr != nil {
				result = "retry"
			}
			worker.config.Observer.ObserveRepositoryRepair(string(claim.Kind), result, reason, time.Since(started), claim.Attempts)
		}
		if runErr != nil {
			result := "retry"
			escalate := claim.Attempts >= worker.config.AlertAttempts
			budgetRetry := isRepositoryBudgetFailure(claim.Kind, rescheduledReason)
			if budgetRetry {
				escalate = claim.LastReasonCode != rescheduledReason
			}
			if escalate {
				// Escalate diagnostics without stopping durable recovery.
				result = "exhausted"
			}
			cause := runErr
			if budgetRetry && rescheduledReason == repositoryDownloadOversizedReason {
				cause = observability.WrapError("repository snapshot exceeds download limit", runErr)
			} else if budgetRetry {
				cause = observability.WrapError("repository snapshot exceeds verification budget", runErr)
			} else if errors.Is(runErr, ErrReconciliationSourceChanged) {
				cause = observability.WrapError("tap source changed during repository reconciliation", runErr)
			} else if lease, ok := runErr.(*repositoryLeaseError); ok {
				if lease.reason == "lease_superseded" {
					cause = observability.WrapError("repository job lease superseded", runErr)
				} else if lease.reason == "lease_expired" {
					cause = observability.WrapError("repository job lease expired", runErr)
				}
			}
			input := observability.DiagnosticInput{Error: cause, Context: observability.EventContext{"component": "tap_repository", "operation": "tap.repository." + string(claim.Kind), "failure_stage": "run", "result": result, "attempt": claim.Attempts, "reason": reason}, Workflow: observability.PublicRecordContext{ActorDID: claim.DID}}
			observability.LogDiagnostic(occurrenceCtx, worker.logger, input)
			if escalate && worker.config.Observer != nil {
				worker.config.Observer.CaptureDiagnostic(occurrenceCtx, input)
			}
			batchErr = errors.Join(batchErr, runErr)
		}
	}
	worker.observeRepositoryHealth(ctx)
	return len(attempted), batchErr
}

func (worker *RepositoryWorker) observeRepositoryHealth(ctx context.Context) {
	if worker.config.Observer == nil {
		return
	}
	health, err := worker.config.Store.RepositoryBacklogHealth(ctx)
	if err != nil {
		observability.LogDiagnostic(ctx, worker.logger, observability.DiagnosticInput{Error: err, Context: observability.EventContext{"component": "tap_repository", "operation": "tap.repository.health", "failure_stage": "snapshot", "result": "retry"}})
		return
	}
	alert := health.OldestAge >= worker.config.AlertAge || health.MaxAttempts >= worker.config.AlertAttempts
	worker.config.Observer.ObserveRepositoryRepairQueue(health.Pending, health.OldestAge, health.MaxAttempts, alert)
}

func repositoryJobFailureReason(err error) string {
	if errors.Is(err, ErrReconciliationSourceChanged) {
		return "source_changed"
	}
	var reasoned interface{ ReasonCode() string }
	if errors.As(err, &reasoned) && strings.TrimSpace(reasoned.ReasonCode()) != "" {
		return reasoned.ReasonCode()
	}
	if errors.Is(err, ErrProjectionLeaseLost) {
		return "lease_lost"
	}
	return "store_failed"
}

func validateWorkerConfig(store *Store, workerID string, poll, lease time.Duration, batch int, backoffMin, backoffMax time.Duration) error {
	if store == nil {
		return errors.New("store is required")
	}
	if strings.TrimSpace(workerID) == "" || len(workerID) > 256 {
		return errors.New("worker ID must contain 1 to 256 characters")
	}
	if poll <= 0 || lease <= poll {
		return errors.New("lease duration must exceed the positive poll interval")
	}
	if batch <= 0 || batch > maxWorkerBatchSize {
		return fmt.Errorf("batch size must be between 1 and %d", maxWorkerBatchSize)
	}
	if backoffMin <= 0 || backoffMax < backoffMin {
		return errors.New("backoff durations must be positive and ordered")
	}
	return nil
}

func exponentialBackoff(attempt int, minimum, maximum time.Duration) time.Duration {
	if attempt <= 1 {
		return minimum
	}
	delay := minimum
	for i := 1; i < attempt; i++ {
		if delay >= maximum/2 {
			return maximum
		}
		delay *= 2
	}
	if delay > maximum {
		return maximum
	}
	return delay
}

func runWorkerLoop(ctx context.Context, poll time.Duration, runOnce func(context.Context) error) error {
	timer := time.NewTimer(0)
	defer timer.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-timer.C:
			_ = runOnce(ctx)
			timer.Reset(poll)
		}
	}
}

// Periodic claim failures are retried on the next poll without opening an issue.
type writeClaimFailure struct{ error }

func (e writeClaimFailure) Unwrap() error { return e.error }

// Each retry has its own breadcrumb scope and issue ownership marker. Never
// attach record bytes or a private target to a recovery diagnostic.
func runWriteAttempt(ctx context.Context, logger *slog.Logger, observer *observability.Observer, stage string, run func(context.Context) error) error {
	ctx = observability.WithDiagnosticOccurrence(ctx)
	if observer != nil {
		ctx = observability.WithRequestObserver(ctx, observer)
	}
	err := run(ctx)
	if err != nil {
		result := "error"
		var claim writeClaimFailure
		if stage == "reconcile_group" || errors.As(err, &claim) || errors.Is(err, context.Canceled) {
			result = "retry"
		}
		input := observability.DiagnosticInput{Error: err, Context: observability.EventContext{"component": "pds", "operation": "pds.index." + stage, "failure_stage": stage, "result": result}}
		observability.LogDiagnostic(ctx, logger, input)
		observer.CaptureDiagnostic(ctx, input)
	}
	return err
}
