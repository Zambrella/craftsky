package subscriptions

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/ownerlifecycle"
)

type LaunchPlusBackfillResult struct {
	Candidates int
	Queued     int
}

type launchPlusBackfillCandidate struct {
	Owner      syntax.DID
	Generation int64
}

const launchPlusBackfillCandidatesSQL = `
	FROM owner_lifecycles owner
	JOIN craftsky_profiles profile ON profile.did=owner.owner_did
	WHERE owner.state='active' AND owner.created_at < $1
		AND NOT EXISTS (
			SELECT 1 FROM billing_accounts account
			JOIN billing_launch_plus_grants offer ON offer.billing_account_id=account.id
			WHERE account.owner_did=owner.owner_did
		)`

// BackfillLaunchPlus queues the existing-member cohort without allocating a
// signup slot. Each account commits independently so interrupted runs can resume.
func BackfillLaunchPlus(ctx context.Context, pool *pgxpool.Pool, projectID string, startsAt time.Time, apply bool) (LaunchPlusBackfillResult, error) {
	result := LaunchPlusBackfillResult{}
	if projectID == "" || startsAt.IsZero() {
		return result, errors.New("launch Plus offer is not configured")
	}
	if !apply {
		if err := pool.QueryRow(ctx, `SELECT count(*)`+launchPlusBackfillCandidatesSQL, startsAt).Scan(&result.Candidates); err != nil {
			return result, fmt.Errorf("count launch Plus backfill candidates: %w", err)
		}
		return result, nil
	}
	rows, err := pool.Query(ctx, `SELECT owner.owner_did, owner.generation`+
		launchPlusBackfillCandidatesSQL+` ORDER BY owner.owner_did`, startsAt)
	if err != nil {
		return result, fmt.Errorf("list launch Plus backfill candidates: %w", err)
	}
	candidates, err := pgx.CollectRows(rows, pgx.RowToStructByPos[launchPlusBackfillCandidate])
	if err != nil {
		return result, fmt.Errorf("read launch Plus backfill candidates: %w", err)
	}
	result.Candidates = len(candidates)
	for _, candidate := range candidates {
		candidateCtx := ownerlifecycle.WithExpectedGeneration(ctx, candidate.Generation)
		var queued bool
		err := pgx.BeginFunc(candidateCtx, pool, func(tx pgx.Tx) error {
			if err := ownerlifecycle.GuardPrivateMutationTx(candidateCtx, tx, candidate.Owner, nil); err != nil {
				return err
			}
			var err error
			queued, err = reserveLaunchPlusUsing(candidateCtx, tx, candidate.Owner, candidate.Generation, projectID, nil)
			return err
		})
		if errors.Is(err, ownerlifecycle.ErrOwnerNotActive) || errors.Is(err, ownerlifecycle.ErrGenerationChanged) {
			continue
		}
		if err != nil {
			return result, fmt.Errorf("queue launch Plus backfill grant: %w", err)
		}
		if queued {
			result.Queued++
		}
	}
	return result, nil
}
