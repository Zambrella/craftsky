package ingestion

import (
	"context"
	"errors"
	"slices"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/postfence"
	"social.craftsky/appview/internal/recordjson"
	"social.craftsky/appview/internal/tap"
)

// WriteIndex applies the winning dispatch's frozen records using the same
// projection transaction as the durable consumer. It never acknowledges Tap.
type WriteIndex struct {
	store   *Store
	project Projector
}

func NewWriteIndex(store *Store, project Projector) *WriteIndex {
	store.trackWrites = true
	return &WriteIndex{store, project}
}

func (s *Store) SetWriteObserver(o *observability.Observer) { s.writeObserver = o }

type acceptedStep struct {
	event      tap.Event
	snapshot   bool
	activation bool
	accepted   time.Time
	generation int64
}

func (w *WriteIndex) Apply(ctx context.Context, tx pgx.Tx, id uuid.UUID) (bool, error) {
	var profile bool
	rows, err := tx.Query(ctx, `SELECT s.selected_uri,s.repo_did,s.collection,s.rkey,s.action,s.record,COALESCE(s.accepted_cid,''),COALESCE(s.accepted_revision,s.observed_revision),COALESCE(s.activation_generation,c.owner_generation),s.accepted_at,s.activation_generation IS NOT NULL,c.operation_kind='profile.update'
 FROM pds_command_steps s JOIN pds_commands c ON c.id=s.command_id
 WHERE s.command_id=$1 AND s.accepted_at IS NOT NULL AND s.applied_at IS NULL ORDER BY s.selected_uri`, id)
	if err != nil {
		return false, err
	}
	steps, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (acceptedStep, error) {
		var s acceptedStep
		e := &s.event
		err := row.Scan(&e.URI, &e.DID, &e.Collection, &e.Rkey, &e.Action, &e.Record, &e.CID, &e.Rev, &s.generation, &s.accepted, &s.activation, &profile)
		return s, err
	})
	if err != nil {
		return false, err
	}
	if len(steps) == 0 {
		// A stored response may outlive the lifecycle under which it was applied.
		var stale bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS(
 SELECT 1 FROM pds_commands c
 LEFT JOIN pds_command_steps s ON s.command_id=c.id AND s.accepted_at IS NOT NULL
 LEFT JOIN owner_lifecycles l ON l.owner_did=c.owner_did
 WHERE c.id=$1 AND
 (l.state IS DISTINCT FROM 'active' OR l.generation IS DISTINCT FROM COALESCE(s.activation_generation,c.owner_generation)))`, id).Scan(&stale); err != nil {
			return false, err
		}
		if stale {
			return false, ownerlifecycle.ErrOwnerNotActive
		}
		return true, nil
	}
	if profile {
		// The repository swap binds unchanged siblings to this result. They
		// belong in the atomic read but have no dispatch or receipt of their own.
		rows, err := tx.Query(ctx, `SELECT member->>'URI',member->>'CID',NULLIF(member->'Record','null'::jsonb)
 FROM pds_command_dispatches d
 JOIN pds_commands c ON c.id=d.command_id AND c.active_plan_version=d.plan_version
 CROSS JOIN LATERAL jsonb_array_elements(d.result_records) member
 WHERE d.command_id=$1 AND d.outcome='accepted'
 AND NOT EXISTS(SELECT FROM pds_command_steps s WHERE s.command_id=d.command_id
 AND s.plan_version=d.plan_version AND s.selected_uri=member->>'URI')`, id)
		if err != nil {
			return false, err
		}
		siblings, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (acceptedStep, error) {
			step := acceptedStep{snapshot: true, accepted: steps[0].accepted, generation: steps[0].generation}
			e := &step.event
			if err := row.Scan(&e.URI, &e.CID, &e.Record); err != nil {
				return step, err
			}
			e.DID, e.Collection, e.Rkey, e.Rev = e.URI.Authority().DID(), e.URI.Collection(), e.URI.RecordKey(), steps[0].event.Rev
			e.Action = "update"
			if e.CID == "" && len(e.Record) == 0 {
				e.Action = "delete"
			} else if cid, err := recordjson.RecordCID(e.Record); err != nil || cid != e.CID {
				return step, errors.New("invalid unchanged profile record")
			}
			return step, nil
		})
		if err != nil {
			return false, err
		}
		steps = append(steps, siblings...)
		slices.SortFunc(steps, func(a, b acceptedStep) int { return strings.Compare(a.event.URI.String(), b.event.URI.String()) })
	}
	return w.applySteps(ctx, tx, id, steps)
}

func (w *WriteIndex) applySteps(ctx context.Context, tx pgx.Tx, id uuid.UUID, steps []acceptedStep) (bool, error) {
	owner := steps[0].event.DID
	states, err := ownerlifecycle.LockOwnerStatesTx(ctx, tx, []syntax.DID{owner})
	if err != nil {
		return false, err
	}
	current := states[owner]
	if steps[0].activation && current.State == ownerlifecycle.StateDeparted && current.Generation+1 == steps[0].generation {
		// OAuth alone owns membership activation. The worker cannot activate a DID.
		return false, nil
	}
	if current.Generation != steps[0].generation || current.State != ownerlifecycle.StateActive {
		return false, ownerlifecycle.ErrOwnerNotActive
	}
	if steps[0].activation {
		var matches bool
		if err := tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM craftsky_profiles WHERE did=$1 AND record_cid=$2)", owner, steps[0].event.CID).Scan(&matches); err != nil {
			return false, err
		}
		if !matches {
			return false, ownerlifecycle.ErrOwnerNotActive
		}
	}
	now := w.store.now().UTC()
	for _, step := range steps {
		e := step.event
		if e.DID != owner {
			return false, errors.New("mixed repository command")
		}
		if e.Collection == "social.craftsky.feed.post" {
			if err := postfence.LockTx(ctx, tx, e.URI); err != nil {
				return false, err
			}
		}
		// Local writes have live notification semantics but no stream delivery ID.
		e.Live = id != uuid.Nil && !step.snapshot
		if err := validateRecordSource(e); err != nil {
			return false, err
		}
		if _, err := w.store.ingestRecordTx(ctx, tx, e, [32]byte{}, now, &sourceAuthority{Lifecycle: current}); err != nil {
			return false, err
		}
	}
	return w.projectGroup(ctx, tx, id, steps, current.Generation, now, true)
}

// projectGroup also serves complete live batches whose command outcome remains
// unknown. Those batches may publish current sources but never settle a command.
func (w *WriteIndex) projectGroup(ctx context.Context, tx pgx.Tx, id uuid.UUID, steps []acceptedStep, generation int64, now time.Time, accepted bool) (bool, error) {
	var err error
	// A dependency on a later step must not expose an earlier step.
	parent := tx
	parentCtx := ctx
	var release func(bool)
	if len(steps) > 1 {
		tx, err = parent.Begin(ctx)
		if err != nil {
			return false, err
		}
		defer tx.Rollback(ctx)
		ctx, release = observability.BeginWriteSignals(ctx)
		defer release(false)
	}
	ready := true
	denied := false
	for _, step := range steps {
		e := step.event
		var claim ProjectionClaim
		claim.SourceURI = e.URI
		claim.ProjectionKind = projectionKind(e.Collection)
		claim.LeaseToken = uuid.New()
		err = tx.QueryRow(ctx, `UPDATE index_projection_jobs j SET state='processing',attempts=j.attempts+1,
 source_event_id=r.source_event_id,completed_at=NULL,dependency_kind=NULL,dependency_key=NULL,
 lease_owner='pds-application',lease_token=$3,lease_expires_at=$4,updated_at=$5
 FROM index_source_records r
 WHERE j.source_uri=$1 AND j.projection_kind=$2 AND r.uri=j.source_uri AND r.ordering_status='authoritative'
 AND (j.state='pending' OR ($6 AND j.state='blocked') OR (j.state='processing' AND j.lease_expires_at <= $5) OR j.source_event_id<>r.source_event_id)
 RETURNING j.id,j.source_event_id`, e.URI, claim.ProjectionKind, claim.LeaseToken, now.Add(time.Minute), now, step.snapshot && !accepted).Scan(&claim.ID, &claim.SourceEventID)
		claimed := err == nil
		var finish func(string)
		if claimed {
			var projectCtx context.Context
			projectCtx, finish = w.store.writeObserver.StartWriteIndex(ctx, "project")
			if err = w.store.projectTx(projectCtx, tx, claim, w.project, now, id); err != nil {
				finish("error")
				return false, err
			}
		} else if !errors.Is(err, pgx.ErrNoRows) {
			return false, err
		}
		var done, permanent bool
		if err = tx.QueryRow(ctx, `SELECT j.state='complete' AND j.source_event_id=r.source_event_id
 AND r.ordering_status='authoritative' AND r.projection_disposition IN ('eligible','pending')
 AND (COALESCE(r.projection_generation=$3,false) OR (r.projection_generation IS NULL AND $4))
 AND r.revision COLLATE "C">=$5,
 j.state='permanent_denied' AND j.source_event_id=r.source_event_id
 FROM index_projection_jobs j JOIN index_source_records r ON r.uri=j.source_uri
 WHERE j.source_uri=$1 AND j.projection_kind=$2`, e.URI, claim.ProjectionKind, generation, isIndependentBusinessCollection(e.Collection), e.Rev).Scan(&done, &permanent); err != nil {
			if claimed {
				finish("error")
			}
			return false, err
		}
		if claimed {
			observability.OnWriteResult(ctx, func(committed bool) {
				switch {
				case !committed:
					finish("rolled_back")
				case permanent:
					finish("denied")
				case !done:
					finish("blocked")
				default:
					finish("success")
				}
			})
		}
		// A newer source may already have completed before the response arrived.
		if done && !claimed {
			if err := w.store.closeSupersededTx(ctx, tx, e.URI, now); err != nil {
				return false, err
			}
		}
		denied = denied || permanent
		ready = ready && done
	}
	if len(steps) > 1 {
		if ready {
			err = tx.Commit(ctx)
			release(err == nil)
			ctx = parentCtx
		} else {
			err = tx.Rollback(ctx)
		}
		if err != nil {
			return false, err
		}
	}
	if !accepted || id == uuid.Nil {
		return ready, nil
	}
	tag, err := parent.Exec(ctx, `UPDATE pds_command_steps SET applied_at=CASE WHEN $2 THEN $3::timestamptz END,
 apply_after=CASE WHEN NOT $2 AND NOT $4 THEN $3::timestamptz + interval '5 seconds' END WHERE command_id=$1 AND applied_at IS NULL AND accepted_at IS NOT NULL`, id, ready, now, denied)
	if err == nil && ready && tag.RowsAffected() > 0 {
		observability.OnWriteResult(ctx, func(ok bool) {
			if ok {
				w.store.writeObserver.WriteIndexTiming(ctx, "readiness", "ready", max(0, w.store.now().Sub(steps[0].accepted)))
			}
		})
	}
	return ready, err
}

// observeLiveTx serializes receipt and acceptance on the immutable command
// step. Tap delivery may precede the PDS response or arrive after supersession.
func (store *Store) observeLiveTx(ctx context.Context, tx pgx.Tx, e tap.Event, generation int64, now time.Time) error {
	if !store.trackWrites || !e.Live {
		return nil
	}
	cid := e.CID.String()
	if e.Action == "delete" {
		cid = ""
	} else if actual, err := recordjson.RecordCID(e.Record); err != nil || actual != e.CID {
		// A stale delivery bypasses current-source comparison. Its claimed
		// CID alone cannot prove the body of the original write.
		return nil
	}
	_, err := tx.Exec(ctx, `WITH matching AS (
 SELECT s.command_id,s.plan_version,s.ordinal FROM pds_command_steps s
 JOIN pds_commands c ON c.id=s.command_id AND c.active_plan_version=s.plan_version
 WHERE s.selected_uri=$1 AND s.repo_did=$2 AND s.action=$3 AND COALESCE(s.activation_generation,c.owner_generation)=$4
 AND (s.action='delete' OR s.planned_cid=$6) AND (s.observed_revision IS NULL OR s.accepted_revision IS NOT NULL) AND s.observed_live_at IS NULL AND c.state IN ('dispatching','ambiguous','accepted')
 AND (s.accepted_revision IS NULL OR (s.accepted_revision=$5 AND COALESCE(s.accepted_cid,'')=$6))
 FOR UPDATE OF s
 )
 INSERT INTO pds_live_observations SELECT command_id,plan_version,ordinal,$5,$6,$7 FROM matching
 ON CONFLICT DO NOTHING`, e.URI, e.DID, e.Action, generation, e.Rev, cid, now)
	if err != nil {
		return err
	}
	rows, err := tx.Query(ctx, `UPDATE pds_command_steps s SET observed_live_at=o.received_at
 FROM pds_live_observations o WHERE s.command_id=o.command_id AND s.plan_version=o.plan_version AND s.ordinal=o.ordinal
 AND s.selected_uri=$1 AND s.accepted_revision=o.revision AND COALESCE(s.accepted_cid,'')=o.cid AND s.observed_live_at IS NULL RETURNING s.accepted_at`, e.URI)
	if err != nil {
		return err
	}
	times, err := pgx.CollectRows(rows, pgx.RowTo[time.Time])
	if err != nil {
		return err
	}
	for _, accepted := range times {
		observability.OnWriteResult(ctx, func(ok bool) {
			if ok {
				store.writeObserver.WriteArrival(ctx, accepted, now)
			}
		})
	}
	// Advance only the original deadline. A later live revision must never
	// reset a lease or defeat retry backoff after an unsuccessful check.
	_, err = tx.Exec(ctx, `UPDATE pds_command_steps s SET verify_after=$1
 FROM pds_commands c WHERE c.id=s.command_id AND COALESCE(s.activation_generation,c.owner_generation)=$2
 AND s.repo_did=$3 AND s.accepted_revision<$4 AND s.accepted_at IS NOT NULL
 AND s.observed_live_at IS NULL AND s.verified_at IS NULL AND s.verify_after>$1
 AND s.verify_after=s.accepted_at + interval '1 hour' AND s.verification_attempts=0`, now, generation, e.DID, e.Rev)
	return err
}

// Reserve one group in a short statement. A crash before or during Apply
// releases it automatically at the next due time. Concurrent request replay
// can still complete it immediately under the same owner and source locks.
func (w *WriteIndex) recoverOne(ctx context.Context) error {
	var id uuid.UUID
	err := w.store.pool.QueryRow(ctx, `WITH due AS (
 SELECT command_id FROM pds_command_steps WHERE apply_after <= $1
 ORDER BY apply_after,command_id LIMIT 1 FOR UPDATE SKIP LOCKED
 )
 UPDATE pds_command_steps s SET apply_after=$1::timestamptz + interval '30 seconds'
 FROM due WHERE s.command_id=due.command_id AND s.apply_after IS NOT NULL
 RETURNING s.command_id`, w.store.now().UTC()).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return writeClaimFailure{err}
	}
	ctx, finish := w.store.writeObserver.StartWriteIndex(ctx, "recover")
	var ready bool
	ctx, settle := observability.BeginWriteSignals(ctx)
	err = pgx.BeginFunc(ctx, w.store.pool, func(tx pgx.Tx) error {
		var err error
		ready, err = w.Apply(ctx, tx, id)
		if errors.Is(err, ownerlifecycle.ErrOwnerNotActive) {
			_, err = tx.Exec(ctx, `UPDATE pds_command_steps SET apply_after=NULL,verify_after=NULL,verification_basis='owner_changed' WHERE command_id=$1 AND applied_at IS NULL`, id)
		}
		return err
	})
	settle(err == nil)
	if err != nil {
		finish("error")
	} else if !ready {
		finish("pending")
	} else {
		finish("success")
	}
	return err
}

// Hold only a matching member of a multi-step dispatch. A newer external
// record at the same URI remains eligible for the ordinary projection worker.
func (s *Store) compoundProjectionGuard(uri, exempt string) string {
	if !s.trackWrites {
		return ""
	}
	return `
 AND NOT EXISTS (
 SELECT 1 FROM pds_command_steps s
 JOIN pds_commands c ON c.id=s.command_id AND c.active_plan_version=s.plan_version
 JOIN index_source_records current ON current.uri=s.selected_uri
 WHERE s.selected_uri=` + uri + ` AND c.id IS DISTINCT FROM ` + exempt + `
 AND ((s.accepted_at IS NOT NULL AND s.applied_at IS NULL AND s.verification_basis IS DISTINCT FROM 'owner_changed') OR
      (c.state IN ('dispatching','ambiguous') AND s.applied_at IS NULL
       AND current.projection_generation=c.owner_generation))
 AND ((current.action='delete' AND s.action='delete') OR
      (current.action<>'delete' AND s.action<>'delete' AND current.cid=s.planned_cid))
 AND (s.accepted_revision IS NULL OR s.accepted_revision=current.revision)
 AND EXISTS (SELECT 1 FROM pds_command_steps sibling WHERE sibling.command_id=s.command_id
 AND sibling.plan_version=s.plan_version AND sibling.ordinal<>s.ordinal)
 )`
}

func (s *Store) observeWriteQueues(ctx context.Context) {
	if s.writeObserver == nil || !s.trackWrites {
		return
	}
	ctx, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	rows, err := s.pool.Query(ctx, `
 SELECT 'application',count(*),min(accepted_at) FROM pds_command_steps WHERE apply_after IS NOT NULL
 UNION ALL
 SELECT 'observation',count(*),min(accepted_at) FROM pds_command_steps WHERE verify_after IS NOT NULL AND accepted_at IS NOT NULL AND observed_live_at IS NULL AND verified_at IS NULL`)
	if err != nil {
		return
	}
	defer rows.Close()
	for rows.Next() {
		var queue string
		var count int64
		var oldest *time.Time
		if err := rows.Scan(&queue, &count, &oldest); err != nil {
			return
		}
		var age time.Duration
		if oldest != nil {
			age = max(0, s.now().Sub(*oldest))
		}
		s.writeObserver.WriteIndexQueue(ctx, queue, count, age)
	}
}

// Only a successfully applied core projection can close earlier revisions.
// Keep the receipt slot available for a genuine late live delivery.
func (store *Store) closeSupersededTx(ctx context.Context, tx pgx.Tx, uri syntax.ATURI, now time.Time) error {
	rows, err := tx.Query(ctx, `UPDATE pds_command_steps s SET verified_at=$2,observed_revision=r.revision,verification_basis='superseded'
 FROM pds_commands c JOIN owner_lifecycles l ON c.owner_did=l.owner_did AND l.state='active'
 JOIN index_source_records r ON r.did=l.owner_did AND r.uri=$1 AND r.ordering_status='authoritative'
 AND (r.projection_generation IS NULL OR r.projection_generation=l.generation)
 WHERE s.command_id=c.id AND s.selected_uri=$1 AND s.repo_did=l.owner_did
 AND COALESCE(s.activation_generation,c.owner_generation)=l.generation
 AND s.accepted_at IS NOT NULL AND s.accepted_revision<r.revision COLLATE "C"
 AND s.verified_at IS NULL AND s.observed_live_at IS NULL RETURNING s.accepted_at`, uri, now)
	if err != nil {
		return err
	}
	times, err := pgx.CollectRows(rows, pgx.RowTo[time.Time])
	if err != nil {
		return err
	}
	for _, accepted := range times {
		observability.OnWriteResult(ctx, func(ok bool) {
			if ok {
				store.writeObserver.WriteIndexTiming(ctx, "observe", "superseded", max(0, now.Sub(accepted)))
			}
		})
	}
	return nil
}

// ReconcileSet projects only the requested edge and former sources of that
// edge at a stable collection head. A snapshot is not a live write receipt.
func (w *WriteIndex) ReconcileSet(ctx context.Context, tx pgx.Tx, owner syntax.DID, generation int64, collection syntax.NSID, scope string, revision syntax.TID, records map[syntax.ATURI]tap.Event, matches func(tap.Event) bool) error {
	states, err := ownerlifecycle.LockOwnerStatesTx(ctx, tx, []syntax.DID{owner})
	if err != nil {
		return err
	}
	if states[owner].Generation != generation || states[owner].State != ownerlifecycle.StateActive {
		return ownerlifecycle.ErrOwnerNotActive
	}
	wanted := map[syntax.ATURI]bool{}
	for uri, e := range records {
		if matches(e) {
			wanted[uri] = true
		}
	}
	// The aggregate may still refer to an earlier version even when Tap
	// has already replaced its source with a pending tombstone or retarget.
	rows, err := tx.Query(ctx, `SELECT r.uri FROM index_source_records r
 LEFT JOIN pds_set_sources f ON f.source_uri=r.uri
 WHERE r.did=$1 AND r.collection=$2 AND
 (f.scope_key=$3 OR r.record->>'subject'=$3 OR r.record->'subject'->>'uri'=$3)`, owner, collection, scope)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var uri syntax.ATURI
		if err := rows.Scan(&uri); err != nil {
			return err
		}
		wanted[uri] = true
	}
	if err := rows.Err(); err != nil {
		return err
	}
	if len(wanted) == 0 {
		return nil
	}
	events := make([]tap.Event, 0, len(wanted))
	for uri := range wanted {
		e, ok := records[uri]
		if !ok {
			e = tap.Event{URI: uri, Action: "delete"}
		} else {
			e.Action = "create"
		}
		events = append(events, e)
	}
	return w.ReconcileObserved(ctx, tx, owner, generation, revision, events)
}

// ReconcileObserved applies a stable PDS read without inventing a live action.
func (w *WriteIndex) ReconcileObserved(ctx context.Context, tx pgx.Tx, owner syntax.DID, generation int64, revision syntax.TID, events []tap.Event) error {
	steps := make([]acceptedStep, 0, len(events))
	for _, e := range events {
		uri := e.URI
		if uri.Authority().DID() != owner {
			return errors.New("invalid snapshot owner")
		}
		if e.Action != "delete" {
			cid, err := recordjson.RecordCID(e.Record)
			if err != nil || cid != e.CID {
				return errors.New("invalid snapshot CID")
			}
		}
		e.DID, e.Collection, e.Rkey, e.Rev = owner, uri.Collection(), uri.RecordKey(), revision
		steps = append(steps, acceptedStep{event: e, generation: generation})
	}
	slices.SortFunc(steps, func(a, b acceptedStep) int { return strings.Compare(a.event.URI.String(), b.event.URI.String()) })
	ready, err := w.applySteps(ctx, tx, uuid.Nil, steps)
	if err != nil {
		return err
	}
	if !ready {
		return errors.New("snapshot projection pending")
	}
	return nil
}

// A held live member identifies a candidate revision. Every sibling must
// have matching live evidence there or a newer authoritative source.
// The command remains uncertain until its ordinary recovery proves acceptance.
func (w *WriteIndex) recoverLiveGroup(ctx context.Context) error {
	now := w.store.now().UTC()
	var projectionErr error
	ctx, settle := observability.BeginWriteSignals(ctx)
	err := pgx.BeginFunc(ctx, w.store.pool, func(tx pgx.Tx) error {
		var id uuid.UUID
		var version int
		var generation int64
		var owner syntax.DID
		var revision syntax.TID
		err := tx.QueryRow(ctx, `SELECT c.id,c.active_plan_version,c.owner_did,c.owner_generation,o.revision
 FROM pds_commands c JOIN pds_live_observations o ON o.command_id=c.id AND o.plan_version=c.active_plan_version
 JOIN pds_command_steps s USING(command_id,plan_version,ordinal)
 JOIN index_source_records r ON r.uri=s.selected_uri AND r.revision=o.revision
 JOIN index_projection_jobs j ON j.source_uri=r.uri AND j.projection_kind=replace(r.collection,'.','_')
 JOIN owner_lifecycles l ON l.owner_did=c.owner_did AND l.generation=c.owner_generation AND l.state='active'
 WHERE c.state IN ('dispatching','ambiguous') AND s.applied_at IS NULL AND j.next_attempt_at <= $1
 AND (j.state='pending' OR (j.state='processing' AND j.lease_expires_at <= $1))
 AND EXISTS(SELECT FROM pds_command_steps b WHERE b.command_id=c.id AND b.plan_version=c.active_plan_version AND b.ordinal<>s.ordinal)
 AND NOT EXISTS(SELECT FROM pds_command_steps b
 LEFT JOIN index_source_records a ON a.uri=b.selected_uri
 LEFT JOIN pds_live_observations v ON v.command_id=b.command_id AND v.plan_version=b.plan_version AND v.ordinal=b.ordinal AND v.revision=o.revision
 WHERE b.command_id=c.id AND b.plan_version=c.active_plan_version AND
 (a.uri IS NULL OR a.projection_generation IS DISTINCT FROM c.owner_generation OR a.ordering_status<>'authoritative' OR a.revision<o.revision COLLATE "C" OR (a.revision=o.revision AND v.command_id IS NULL)))
 ORDER BY j.next_attempt_at,c.id LIMIT 1 FOR UPDATE OF c SKIP LOCKED`, now).Scan(&id, &version, &owner, &generation, &revision)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		if err != nil {
			return writeClaimFailure{err}
		}
		states, err := ownerlifecycle.LockOwnerStatesTx(ctx, tx, []syntax.DID{owner})
		if err != nil {
			return err
		}
		if states[owner].Generation != generation || states[owner].State != ownerlifecycle.StateActive {
			return nil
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
			if err != nil {
				return err
			}
			if source.DID != owner || source.Revision < revision || source.OrderingStatus != "authoritative" || source.ProjectionGeneration == nil || *source.ProjectionGeneration != generation {
				return nil
			}
			steps = append(steps, acceptedStep{event: tap.Event{URI: uri, Collection: source.Collection, Rev: source.Revision}})
		}
		ready, err := w.projectGroup(ctx, tx, id, steps, generation, now, false)
		if !ready || err != nil {
			// The group savepoint rolled back. Defer all its candidate members
			// together so a blocked sibling cannot monopolise the next poll.
			projectionErr = err
			_, err = tx.Exec(ctx, `UPDATE index_projection_jobs j SET next_attempt_at=GREATEST(j.next_attempt_at,$3)
 FROM pds_command_steps s JOIN index_source_records r ON r.uri=s.selected_uri
 WHERE s.command_id=$1 AND s.plan_version=$2 AND r.revision=$4 AND j.source_uri=r.uri
 AND j.projection_kind=replace(r.collection,'.','_')
 AND (j.state='pending' OR (j.state='processing' AND j.lease_expires_at <= $5))`, id, version, now.Add(5*time.Second), revision, now)
			return err
		}
		// Publication releases this plan's hold even if no client ever retries.
		// It proves neither acceptance nor a receipt for the unknown dispatch.
		_, err = tx.Exec(ctx, `UPDATE pds_command_steps SET applied_at=$3
 WHERE command_id=$1 AND plan_version=$2 AND accepted_at IS NULL`, id, version, now)
		return err
	})
	settle(err == nil && projectionErr == nil)
	return errors.Join(err, projectionErr)
}
