package ingestion

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type RepositoryJobKind string

const (
	RepositoryJobTapAddRepo   RepositoryJobKind = "tap_add_repo"
	RepositoryJobPDSReconcile RepositoryJobKind = "pds_reconcile"

	repositoryDownloadOversizedReason  = "download_oversized"
	repositoryVerificationBudgetReason = "verification_budget_exceeded"
	repositoryBudgetRetryDelay         = time.Hour
)

var repositoryBudgetFailureReasons = []string{repositoryDownloadOversizedReason, repositoryVerificationBudgetReason}

func isRepositoryBudgetFailure(kind RepositoryJobKind, reason string) bool {
	return kind == RepositoryJobPDSReconcile && slices.Contains(repositoryBudgetFailureReasons, reason)
}

type RepositoryJob struct {
	ID                    uuid.UUID
	DID                   syntax.DID
	Kind                  RepositoryJobKind
	State                 string
	Attempts              int
	NextAttemptAt         time.Time
	LeaseOwner            string
	LeaseToken            uuid.UUID
	LeaseExpiresAt        time.Time
	LastReasonCode        string
	AuthoritativeRevision string
	LastSuccessfulAt      *time.Time
}

type RepositoryClaimRequest struct {
	Worker                 string
	LeaseToken             uuid.UUID
	LeaseDuration          time.Duration
	ReconcileLeaseDuration time.Duration
	Limit                  int
}

type RepositoryClaim struct {
	RepositoryJob
}

type RepositoryJobHandler func(context.Context, RepositoryClaim) (authoritativeRevision string, err error)

type RepositoryBacklogHealth struct {
	Pending     int
	OldestAge   time.Duration
	MaxAttempts int
}

// EnqueueRepositoryJob lets an operator retry immediately with tap reconcile.
func (store *Store) EnqueueRepositoryJob(ctx context.Context, did syntax.DID, kind RepositoryJobKind) error {
	if did == "" || !validRepositoryJobKind(kind) {
		return errors.New("invalid Tap repository job")
	}
	return pgx.BeginFunc(ctx, store.pool, func(tx pgx.Tx) error {
		return upsertRepositoryJob(ctx, tx, did, string(kind), store.now().UTC().Truncate(time.Microsecond), true)
	})
}

func (store *Store) EnqueueRepositoryJobTx(
	ctx context.Context,
	tx pgx.Tx,
	did syntax.DID,
	kind RepositoryJobKind,
) error {
	if tx == nil || did == "" || !validRepositoryJobKind(kind) {
		return errors.New("invalid Tap repository job")
	}
	return enqueueRepositoryJob(ctx, tx, did, string(kind), store.now().UTC().Truncate(time.Microsecond))
}

func validRepositoryJobKind(kind RepositoryJobKind) bool {
	return kind == RepositoryJobTapAddRepo || kind == RepositoryJobPDSReconcile
}

func (store *Store) ClaimRepositoryJobs(ctx context.Context, request RepositoryClaimRequest) ([]RepositoryClaim, error) {
	return store.claimRepositoryJobs(ctx, request, nil)
}

func (store *Store) claimRepositoryJobs(ctx context.Context, request RepositoryClaimRequest, alreadyAttempted []uuid.UUID) ([]RepositoryClaim, error) {
	if strings.TrimSpace(request.Worker) == "" || len(request.Worker) > 256 ||
		request.LeaseToken == uuid.Nil || request.LeaseDuration <= 0 || request.ReconcileLeaseDuration < 0 || request.Limit <= 0 {
		return nil, errors.New("invalid Tap repository claim")
	}
	reconcileLease := request.ReconcileLeaseDuration
	if reconcileLease == 0 {
		reconcileLease = request.LeaseDuration
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	expires := now.Add(request.LeaseDuration).Truncate(time.Microsecond)
	reconcileExpires := now.Add(reconcileLease).Truncate(time.Microsecond)
	rows, err := store.pool.Query(ctx, `
		WITH candidates AS (
			SELECT id FROM index_repository_jobs
			WHERE next_attempt_at <= $1
			  AND (state='pending' OR (state='processing' AND lease_expires_at <= $1))
			  AND id <> ALL(COALESCE($7::uuid[], '{}'::uuid[]))
			ORDER BY next_attempt_at,id
			LIMIT $2
			FOR UPDATE SKIP LOCKED
		)
		UPDATE index_repository_jobs AS job
		SET state='processing',attempts=job.attempts+1,
		    lease_owner=$3,lease_token=$4,
		    lease_expires_at=CASE WHEN job.job_kind='pds_reconcile' THEN $6::timestamptz ELSE $5::timestamptz END,
		    updated_at=$1
		FROM candidates
		WHERE job.id=candidates.id
		RETURNING job.id,job.did,job.job_kind,job.state,job.attempts,
		          job.next_attempt_at,job.lease_owner,job.lease_token,
		          job.lease_expires_at,job.last_reason_code,
		          job.authoritative_revision,job.last_successful_at
	`, now, request.Limit, strings.TrimSpace(request.Worker), request.LeaseToken, expires, reconcileExpires, alreadyAttempted)
	if err != nil {
		return nil, fmt.Errorf("claim Tap repository jobs: %w", err)
	}
	defer rows.Close()
	claims := make([]RepositoryClaim, 0, request.Limit)
	for rows.Next() {
		claim, err := scanRepositoryClaim(rows)
		if err != nil {
			return nil, err
		}
		claims = append(claims, claim)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate Tap repository claims: %w", err)
	}
	return claims, nil
}

func (store *Store) RunRepositoryJob(ctx context.Context, claim RepositoryClaim, handler RepositoryJobHandler) error {
	_, err := store.runRepositoryJob(ctx, claim, handler, time.Second)
	return err
}

func (store *Store) runRepositoryJob(ctx context.Context, claim RepositoryClaim, handler RepositoryJobHandler, retryDelay time.Duration) (rescheduledReason string, err error) {
	if claim.ID == uuid.Nil || claim.DID == "" || !validRepositoryJobKind(claim.Kind) ||
		claim.LeaseToken == uuid.Nil || handler == nil {
		return "", ErrProjectionLeaseLost
	}
	if retryDelay <= 0 {
		return "", errors.New("tap repository retry delay must be positive")
	}
	revision, handlerErr := handler(ctx, claim)
	now := store.now().UTC().Truncate(time.Microsecond)
	if handlerErr != nil {
		reason := "remote_unavailable"
		var reasoned interface{ ReasonCode() string }
		if errors.As(handlerErr, &reasoned) && strings.TrimSpace(reasoned.ReasonCode()) != "" && len(reasoned.ReasonCode()) <= 64 {
			reason = reasoned.ReasonCode()
		}
		if isRepositoryBudgetFailure(claim.Kind, reason) {
			retryDelay = repositoryBudgetRetryDelay
		}
		rescheduleErr := store.rescheduleRepositoryJob(ctx, claim, now.Add(retryDelay), reason)
		if rescheduleErr != nil {
			return "", errors.Join(handlerErr, rescheduleErr)
		}
		return reason, errors.Join(handlerErr)
	}
	result, err := store.pool.Exec(ctx, `
		UPDATE index_repository_jobs
		SET state='complete',lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
		    last_reason_code=NULL,authoritative_revision=$3,
		    last_successful_at=$4,updated_at=$4
		WHERE id=$1 AND state='processing' AND lease_token=$2 AND lease_expires_at>$4
	`, claim.ID, claim.LeaseToken, nullableString(strings.TrimSpace(revision)), now)
	if err != nil {
		return "", fmt.Errorf("complete Tap repository job: %w", err)
	}
	if result.RowsAffected() != 1 {
		return "", store.repositoryLeaseFailure(ctx, claim, now)
	}
	return "", nil
}

func (store *Store) rescheduleRepositoryJob(ctx context.Context, claim RepositoryClaim, next time.Time, reason string) error {
	now := store.now().UTC().Truncate(time.Microsecond)
	result, err := store.pool.Exec(ctx, `
		UPDATE index_repository_jobs
		SET state='pending',next_attempt_at=$3,
		    lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
		    last_reason_code=$4,updated_at=$5
		WHERE id=$1 AND state='processing' AND lease_token=$2 AND lease_expires_at>$5
	`, claim.ID, claim.LeaseToken, next.UTC().Truncate(time.Microsecond), reason, now)
	if err != nil {
		return fmt.Errorf("reschedule Tap repository job: %w", err)
	}
	if result.RowsAffected() != 1 {
		return store.repositoryLeaseFailure(ctx, claim, now)
	}
	return nil
}

func (store *Store) RepositoryJob(ctx context.Context, did syntax.DID, kind RepositoryJobKind) (RepositoryJob, error) {
	if did == "" || !validRepositoryJobKind(kind) {
		return RepositoryJob{}, errors.New("invalid Tap repository job key")
	}
	return scanRepositoryJob(store.pool.QueryRow(ctx, `
		SELECT id,did,job_kind,state,attempts,next_attempt_at,
		       lease_owner,lease_token,lease_expires_at,last_reason_code,
		       authoritative_revision,last_successful_at
		FROM index_repository_jobs WHERE did=$1 AND job_kind=$2
	`, did, kind))
}

func (store *Store) RepositoryBacklogHealth(ctx context.Context) (RepositoryBacklogHealth, error) {
	if store == nil || store.pool == nil {
		return RepositoryBacklogHealth{}, errors.New("tap repository store is unavailable")
	}
	var health RepositoryBacklogHealth
	var oldestSeconds float64
	now := store.now().UTC().Truncate(time.Microsecond)
	err := store.pool.QueryRow(ctx, `
		SELECT count(*),
		       COALESCE(EXTRACT(EPOCH FROM ($1-MIN(created_at))),0),
		       COALESCE(MAX(attempts),0)
		FROM index_repository_jobs
		WHERE state IN ('pending','processing')
	`, now).Scan(&health.Pending, &oldestSeconds, &health.MaxAttempts)
	if err != nil {
		return RepositoryBacklogHealth{}, fmt.Errorf("inspect Tap repository backlog health: %w", err)
	}
	health.OldestAge = max(time.Duration(oldestSeconds*float64(time.Second)), 0)
	return health, nil
}

func scanRepositoryClaim(row rowScanner) (RepositoryClaim, error) {
	job, err := scanRepositoryJob(row)
	return RepositoryClaim{RepositoryJob: job}, err
}

func scanRepositoryJob(row rowScanner) (RepositoryJob, error) {
	var job RepositoryJob
	var leaseOwner, lastReason, revision *string
	var leaseToken *uuid.UUID
	var leaseExpires *time.Time
	if err := row.Scan(&job.ID, &job.DID, &job.Kind, &job.State, &job.Attempts,
		&job.NextAttemptAt, &leaseOwner, &leaseToken, &leaseExpires,
		&lastReason, &revision, &job.LastSuccessfulAt); err != nil {
		return RepositoryJob{}, fmt.Errorf("scan Tap repository job: %w", err)
	}
	if leaseOwner != nil {
		job.LeaseOwner = *leaseOwner
	}
	if leaseToken != nil {
		job.LeaseToken = *leaseToken
	}
	if leaseExpires != nil {
		job.LeaseExpiresAt = *leaseExpires
	}
	if lastReason != nil {
		job.LastReasonCode = *lastReason
	}
	if revision != nil {
		job.AuthoritativeRevision = *revision
	}
	return job, nil
}

// Classification is read-only and never restores authority to a stale claim.
// An expired claim remains actionable even if another worker has since claimed it.
type repositoryLeaseError struct{ reason string }

func (e *repositoryLeaseError) Error() string      { return e.reason }
func (e *repositoryLeaseError) Unwrap() error      { return ErrProjectionLeaseLost }
func (e *repositoryLeaseError) ReasonCode() string { return e.reason }
func (store *Store) repositoryLeaseFailure(ctx context.Context, claim RepositoryClaim, now time.Time) error {
	reason := "lease_lost"
	if !claim.LeaseExpiresAt.After(now) {
		reason = "lease_expired"
	} else {
		job, err := store.RepositoryJob(ctx, claim.DID, claim.Kind)
		if err == nil && (job.LeaseToken != claim.LeaseToken || job.State != "processing") {
			reason = "lease_superseded"
		}
	}
	return &repositoryLeaseError{reason: reason}
}
