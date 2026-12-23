package ingestion

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/postfence"
	"social.craftsky/appview/internal/postpublication"
	"social.craftsky/appview/internal/sourcevalidation"
	"social.craftsky/appview/internal/tap"
)

var ErrReconciliationSourceChanged = errors.New("tap source changed during repository reconciliation")

// ReconciledSource is a read-only PDS observation for one source URI. A
// repository handler obtains it with GetRecord/listRecords; this API never
// writes to the PDS.
type ReconciledSource struct {
	URI                 syntax.ATURI
	DID                 syntax.DID
	ExpectedEventID     uint64
	ExpectedFingerprint [32]byte
	Revision            syntax.TID
	CID                 syntax.CID
	Record              json.RawMessage
	Present             bool
}

// RepositoryReconciliationSources returns a bounded page for a read-only PDS
// reconciliation handler. It includes sources whose retained content ordering
// is uncertain and sources whose projection requested an authoritative
// repository read (for example after an owner-generation change). The handler
// must finish every returned source before completing its leased repository
// job.
func (store *Store) RepositoryReconciliationSources(ctx context.Context, did syntax.DID, limit int) ([]SourceRecord, error) {
	if did == "" || limit <= 0 || limit > 1000 {
		return nil, errors.New("invalid repository reconciliation source query")
	}
	rows, err := store.pool.Query(ctx, sourceSelect+`
		WHERE did=$1 AND (
			ordering_status='uncertain'
			OR EXISTS (
				SELECT 1
				FROM index_projection_jobs AS job
				WHERE job.source_uri=index_source_records.uri
				  AND job.source_event_id=index_source_records.source_event_id
				  AND job.state='blocked'
				  AND job.dependency_kind='repository_did'
				  AND job.dependency_key=index_source_records.did
			)
		)
		ORDER BY uri
		LIMIT $2
	`, did, limit)
	if err != nil {
		return nil, fmt.Errorf("list uncertain Tap sources: %w", err)
	}
	defer rows.Close()
	sources := make([]SourceRecord, 0, limit)
	for rows.Next() {
		source, err := sourceRow(rows)
		if err != nil {
			return nil, fmt.Errorf("scan uncertain Tap source: %w", err)
		}
		sources = append(sources, source)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate uncertain Tap sources: %w", err)
	}
	return sources, nil
}

// ReconcileSource resolves one order-uncertain source under the same owner
// fence and lifecycle transition used by live profile ingestion. A newer live
// Tap event wins and forces this repository job to retry from a fresh read.
func (service *Service) ReconcileSource(ctx context.Context, reconciled ReconciledSource) (tap.Outcome, error) {
	if reconciled.URI == "" || reconciled.DID == "" || reconciled.ExpectedEventID == 0 ||
		reconciled.ExpectedFingerprint == ([32]byte{}) {
		return tap.Retryable(tap.ReasonProjectionFailure), errors.New("invalid reconciled source")
	}
	if _, err := syntax.ParseTID(reconciled.Revision.String()); err != nil {
		return tap.Retryable(tap.ReasonProjectionFailure), errors.New("invalid reconciled source revision")
	}
	if reconciled.Present && (reconciled.CID == "" || len(reconciled.Record) == 0 || !json.Valid(reconciled.Record)) {
		return tap.Retryable(tap.ReasonProjectionFailure), errors.New("invalid authoritative PDS record")
	}
	expected, err := service.store.Source(ctx, reconciled.URI)
	if err != nil {
		return tap.Retryable(tap.ReasonStorageUnavailable), err
	}
	if expected.DID != reconciled.DID {
		return tap.Retryable(tap.ReasonProjectionFailure), errors.New("reconciled source owner mismatch")
	}
	if expected.SourceEventID != reconciled.ExpectedEventID ||
		!bytes.Equal(expected.SourceFingerprint[:], reconciled.ExpectedFingerprint[:]) {
		return tap.Retryable(tap.ReasonSourceOrderUncertain), ErrReconciliationSourceChanged
	}
	event := tap.Event{
		URI: expected.URI, DID: expected.DID, Collection: expected.Collection, Rkey: expected.Rkey,
		ID: expected.SourceEventID, Rev: reconciled.Revision, Live: expected.Live && expected.Revision == reconciled.Revision && expected.CID == reconciled.CID,
	}
	if reconciled.Present {
		event.Action = "update"
		if event.Live {
			event.Action = expected.Action
		}
		event.CID = reconciled.CID
		event.Record = append(json.RawMessage(nil), reconciled.Record...)
	} else {
		event.Action = "delete"
	}
	fingerprint, err := repositorySourceFingerprint(event)
	if err != nil {
		return tap.Retryable(tap.ReasonProjectionFailure), err
	}
	lifecycle, err := service.lookupOrCreateOwner(ctx, reconciled.DID)
	if err != nil {
		return tap.Retryable(tap.ReasonStorageUnavailable), err
	}
	now := service.store.now().UTC().Truncate(time.Microsecond)
	if lifecycle.State == ownerlifecycle.StateTerminal {
		var outcome tap.Outcome
		err := service.lifecycles.WithOwnerStates(ctx, []syntax.DID{reconciled.DID}, func(
			ctx context.Context,
			tx pgx.Tx,
			states map[syntax.DID]ownerlifecycle.Lifecycle,
		) error {
			current, exists := states[reconciled.DID]
			if !exists {
				return ownerlifecycle.ErrOwnerNotActive
			}
			var reconcileErr error
			outcome, reconcileErr = service.store.reconcileSourceTx(
				ctx, tx, expected, event, fingerprint,
				sourceAuthority{
					Lifecycle: current,
				},
				now,
			)
			return reconcileErr
		})
		if err != nil {
			return reconciliationFailure(err)
		}
		return outcome, nil
	}

	if expected.Collection == "social.craftsky.actor.profile" {
		target, transition := profileTransition(lifecycle.State, event.Action)
		if transition {
			var outcome tap.Outcome
			_, err := service.lifecycles.TransitionWith(ctx, ownerlifecycle.TransitionRequest{
				Owner: reconciled.DID, ExpectedGeneration: lifecycle.Generation,
				To: target, Reason: profileTransitionReason(event.Action),
			}, func(ctx context.Context, tx pgx.Tx, before, after ownerlifecycle.Lifecycle) error {
				var reconcileErr error
				outcome, reconcileErr = service.store.reconcileSourceTx(
					ctx, tx, expected, event, fingerprint,
					sourceAuthority{
						Lifecycle: after,
					},
					now,
				)
				if reconcileErr != nil {
					return reconcileErr
				}
				if service.profileParticipant != nil {
					return service.profileParticipant(ctx, tx, before, after)
				}
				return nil
			})
			if err != nil {
				return reconciliationFailure(err)
			}
			return outcome, nil
		}
	}

	var outcome tap.Outcome
	err = service.lifecycles.WithNonTerminalOwners(ctx, []syntax.DID{reconciled.DID}, func(ctx context.Context, tx pgx.Tx, existing map[syntax.DID]ownerlifecycle.Lifecycle) error {
		current, exists := existing[reconciled.DID]
		if !exists {
			return ownerlifecycle.ErrOwnerNotActive
		}
		if expected.Collection == "social.craftsky.actor.profile" && current.Generation != lifecycle.Generation {
			return ownerlifecycle.ErrGenerationChanged
		}
		var reconcileErr error
		outcome, reconcileErr = service.store.reconcileSourceTx(
			ctx, tx, expected, event, fingerprint,
			sourceAuthority{
				Lifecycle: current,
			},
			now,
		)
		return reconcileErr
	})
	if err != nil {
		return reconciliationFailure(err)
	}
	return outcome, nil
}

func reconciliationFailure(err error) (tap.Outcome, error) {
	if errors.Is(err, ErrReconciliationSourceChanged) {
		return tap.Retryable(tap.ReasonSourceOrderUncertain), err
	}
	return tap.Retryable(tap.ReasonStorageUnavailable), err
}

func (store *Store) reconcileSourceTx(
	ctx context.Context,
	tx pgx.Tx,
	expected SourceRecord,
	event tap.Event,
	fingerprint [32]byte,
	authority sourceAuthority,
	now time.Time,
) (tap.Outcome, error) {
	if event.Collection == "social.craftsky.feed.post" && event.Action == "delete" {
		if err := postfence.LockTx(ctx, tx, event.URI); err != nil {
			return tap.Outcome{}, err
		}
	}
	current, err := sourceTx(ctx, tx, expected.URI)
	if err != nil {
		return tap.Outcome{}, err
	}
	if current.SourceEventID != expected.SourceEventID || !bytes.Equal(current.SourceFingerprint[:], expected.SourceFingerprint[:]) {
		return tap.Outcome{}, ErrReconciliationSourceChanged
	}
	validation := sourcevalidation.Validate(event)
	outcome := tap.Applied()
	disposition := "eligible"
	orderingStatus := "authoritative"
	var projectionGeneration any
	independentBusiness := isIndependentBusinessCollection(event.Collection)
	if !independentBusiness {
		projectionGeneration = authority.Lifecycle.Generation
	}
	state := "pending"
	var dependencyKind, dependencyKey, completedAt any
	if authority.Lifecycle.State == ownerlifecycle.StateTerminal {
		outcome = tap.PermanentInvalid(tap.ReasonOwnerTerminal)
		disposition = "denied_terminal"
		state = "permanent_denied"
		completedAt = now
	} else if event.Action != "delete" && authority.Lifecycle.State != ownerlifecycle.StateActive &&
		(authority.Lifecycle.State != ownerlifecycle.StateDeparted || !independentBusiness) {
		outcome = tap.Blocked(tap.ReasonOwnerDeparted, tap.Dependency{Kind: "member_did", Key: event.DID.String()})
		disposition = "blocked_departed"
		state = "blocked"
		dependencyKind = outcome.Dependency.Kind
		dependencyKey = outcome.Dependency.Key
	}
	var cid, record any
	publication, err := preparePostPublicationTx(ctx, tx, event, validation, orderingStatus, disposition)
	if err != nil {
		return tap.Outcome{}, err
	}
	recordBytes := 0
	if event.Action != "delete" {
		cid = event.CID
		record = event.Record
		recordBytes = len(event.Record)
	}
	sourceResult, err := tx.Exec(ctx, `
		UPDATE index_source_records
		SET source_fingerprint=$2,revision=$3,cid=$4,action=$5,record=$6,record_bytes=$7,
		    ordering_status=$8,projection_disposition=$9,
		    projection_generation=$10,effect_operation_id=$11,updated_at=$12,
		    validation_version=1,structural_validation_status=$13,
		    semantic_validation_status=$14,validation_reason=$15,live=$16
		WHERE uri=$1
	`, event.URI, fingerprint[:], event.Rev, cid, event.Action, record, recordBytes,
		orderingStatus, disposition, projectionGeneration, nil, now,
		validation.StructuralStatus, validation.SemanticStatus, nullableString(validation.Reason), event.Live)
	if err != nil {
		return tap.Outcome{}, fmt.Errorf("install reconciled Tap source: %w", err)
	}
	if sourceResult.RowsAffected() != 1 {
		return tap.Outcome{}, ErrReconciliationSourceChanged
	}
	if err := postpublication.Persist(ctx, tx, event.URI, event.DID, publication); err != nil {
		return tap.Outcome{}, err
	}
	if err := restrictPostPublicationTx(ctx, tx, event, validation, orderingStatus, disposition, now); err != nil {
		return tap.Outcome{}, err
	}
	// A replacement is a new projection source, even when a snapshot
	// repairs the same revision. Keep the old token only as the lease fence.
	token := event.ID
	if store.trackWrites {
		if err := tx.QueryRow(ctx, `UPDATE index_source_records SET delivery_event_id=NULL,source_event_id=nextval('pds_source_token') WHERE uri=$1 RETURNING source_event_id`, event.URI).Scan(&token); err != nil {
			return tap.Outcome{}, err
		}
	}
	jobResult, err := tx.Exec(ctx, `
		UPDATE index_projection_jobs
		SET source_event_id=$10,state=$2,dependency_kind=$3,dependency_key=$4,attempts=0,
		    next_attempt_at=$5,lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
		    last_reason_code=$6,completed_at=$7,updated_at=$5
		WHERE source_uri=$1 AND source_event_id=$8 AND projection_kind=$9
	`, event.URI, state, dependencyKind, dependencyKey, now,
		nullableString(string(outcome.Reason)), completedAt, event.ID, projectionKind(event.Collection), token)
	if err != nil {
		return tap.Outcome{}, fmt.Errorf("wake reconciled Tap projection: %w", err)
	}
	if jobResult.RowsAffected() != 1 {
		return tap.Outcome{}, ErrReconciliationSourceChanged
	}
	if err := resetNotificationJobs(ctx, tx, event.URI, event.Collection); err != nil {
		return tap.Outcome{}, err
	}
	return outcome, nil
}
