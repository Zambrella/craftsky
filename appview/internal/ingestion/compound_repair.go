package ingestion

import (
	"context"
	"errors"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/tap"
)

// A deadline only makes the plan eligible for investigation. It cannot prove
// non-application. Inspect only the latest swapCommit for the active plan.
const heldCompound = `
 FROM pds_commands c
 JOIN owner_lifecycles l ON l.owner_did=c.owner_did AND l.generation=c.owner_generation AND l.state='active'
 JOIN LATERAL (SELECT plan_version,remote_deadline,repository_cid FROM pds_command_dispatches d WHERE d.command_id=c.id
 ORDER BY attempt_ordinal DESC LIMIT 1) d ON d.plan_version=c.active_plan_version
 WHERE c.state IN ('dispatching','ambiguous') AND d.remote_deadline <= $1
 AND d.repository_cid IS NOT NULL
 AND EXISTS (
 SELECT FROM pds_command_steps s
 JOIN index_source_records r ON r.uri=s.selected_uri AND r.projection_generation=c.owner_generation
 JOIN index_projection_jobs j ON j.source_uri=r.uri AND j.projection_kind=replace(r.collection,'.','_')
 WHERE s.command_id=c.id AND s.plan_version=c.active_plan_version AND s.applied_at IS NULL AND s.accepted_at IS NULL
 AND j.state IN ('pending','blocked','processing')
 AND ((s.action='delete' AND r.action='delete') OR (s.action<>'delete' AND r.action<>'delete' AND r.cid=s.planned_cid))
 AND EXISTS (SELECT FROM pds_command_steps b WHERE b.command_id=c.id AND b.plan_version=s.plan_version AND b.ordinal<>s.ordinal))`

func (s *Store) queueHeldGroup(ctx context.Context) error {
	if !s.trackWrites {
		return nil
	}
	// Preserve the retry schedule and leases of any existing repair.
	_, err := s.pool.Exec(ctx, `INSERT INTO index_repository_jobs AS job(id,did,job_kind,state,next_attempt_at,created_at,updated_at)
 SELECT $2,c.owner_did,'pds_reconcile','pending',$1,$1,$1`+heldCompound+`
 AND NOT EXISTS(SELECT FROM index_repository_jobs j WHERE j.did=c.owner_did AND j.job_kind='pds_reconcile' AND j.state<>'complete')
 ORDER BY d.remote_deadline LIMIT 1
 ON CONFLICT(did,job_kind) DO UPDATE SET state='pending',attempts=0,next_attempt_at=$1,created_at=$1,updated_at=$1,last_successful_at=NULL,last_reason_code=NULL
 WHERE job.state='complete'`, s.now().UTC(), uuid.New())
	return err
}

// After the complete signed snapshot has been ingested, a changed repository
// root excludes any future application against the old swapCommit. Publish the
// actual snapshot state together, even when an independent edit or deletion
// matches just one member. Never infer acceptance or manufacture a Tap receipt.
func (repair *RepositoryRepair) settleHeldGroup(ctx context.Context, snap *verifiedRepositorySnapshot, collections []syntax.NSID, generation int64) error {
	s := repair.store
	now := s.now().UTC()
	ctx, settle := observability.BeginWriteSignals(ctx)
	err := pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		var id uuid.UUID
		var version int
		err := tx.QueryRow(ctx, `SELECT c.id,c.active_plan_version`+heldCompound+`
 AND c.owner_did=$2 AND c.owner_generation=$3 AND d.repository_cid<>$4
 AND NOT EXISTS(SELECT FROM pds_command_steps b WHERE b.command_id=c.id AND b.plan_version=c.active_plan_version
 AND (b.repo_did<>$2 OR NOT (b.collection=ANY($5::text[]))))
 ORDER BY d.remote_deadline LIMIT 1 FOR UPDATE OF c SKIP LOCKED`, now, snap.did, generation, snap.root, collections).Scan(&id, &version)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		if err != nil {
			return err
		}
		states, err := ownerlifecycle.LockOwnerStatesTx(ctx, tx, []syntax.DID{snap.did})
		if err != nil {
			return err
		}
		if states[snap.did].Generation != generation || states[snap.did].State != ownerlifecycle.StateActive {
			return ownerlifecycle.ErrGenerationChanged
		}
		rows, err := tx.Query(ctx, `SELECT selected_uri FROM pds_command_steps WHERE command_id=$1 AND plan_version=$2 ORDER BY selected_uri`, id, version)
		if err != nil {
			return err
		}
		uris, err := pgx.CollectRows(rows, pgx.RowTo[syntax.ATURI])
		if err != nil {
			return err
		}
		var steps []acceptedStep
		for _, uri := range uris {
			source, err := sourceTx(ctx, tx, uri)
			if errors.Is(err, pgx.ErrNoRows) {
				// Absent in both snapshot and local index.
				continue
			}
			if err != nil {
				return err
			}
			if source.Revision > snap.revision || source.OrderingStatus != "authoritative" || source.ProjectionGeneration == nil || *source.ProjectionGeneration != generation {
				return ErrReconciliationSourceChanged
			}
			steps = append(steps, acceptedStep{snapshot: true, event: tap.Event{URI: uri, Collection: source.Collection, Rev: source.Revision}})
		}
		index := WriteIndex{s, repair.projector}
		ready, err := index.projectGroup(ctx, tx, id, steps, generation, now, false)
		if err != nil {
			return err
		}
		if !ready {
			return errors.New("snapshot compound projection pending")
		}
		_, err = tx.Exec(ctx, `UPDATE pds_command_steps SET applied_at=$3 WHERE command_id=$1 AND plan_version=$2 AND accepted_at IS NULL`, id, version, now)
		return err
	})
	settle(err == nil)
	return err
}
