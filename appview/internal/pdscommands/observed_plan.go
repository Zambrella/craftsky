package pdscommands

import (
	"context"
	"encoding/json"
	"errors"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/recordjson"
	"social.craftsky/appview/internal/tap"
)

// recoverPlan verifies the frozen steps at one stable repository head.
// A matching read proves current state only. It cannot retrospectively
// supply an applyWrites receipt or the original commit revision.
func (s *Store) recoverPlan(ctx context.Context, transport *PDSTransport, command PreparedCommand, owner syntax.DID, expectedHead syntax.CID, terminal TerminalResult, compound []AuthoritativeRecord) (CommandResult, error) {
	var attempt uuid.UUID
	var steps []DispatchStep
	err := s.withTransaction(ctx, func(tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `SELECT id FROM pds_command_dispatches WHERE command_id=$1 AND plan_version=$2 ORDER BY attempt_ordinal DESC LIMIT 1`, command.ID, command.ActivePlanVersion).Scan(&attempt); err != nil {
			return err
		}
		rows, err := tx.Query(ctx, `SELECT selected_uri,action,record FROM pds_command_steps WHERE command_id=$1 AND plan_version=$2 ORDER BY ordinal`, command.ID, command.ActivePlanVersion)
		if err != nil {
			return err
		}
		steps, err = pgx.CollectRows(rows, func(row pgx.CollectableRow) (DispatchStep, error) {
			var step DispatchStep
			err := row.Scan(&step.URI, &step.Action, &step.Body)
			return step, err
		})
		return err
	})
	if err != nil {
		return CommandResult{}, err
	}
	unresolved := func() (CommandResult, error) { return s.UnresolvedResult(ctx, command) }
	before, err := transport.LatestCommitMetadata(ctx, owner)
	if err != nil || len(steps) == 0 || expectedHead != "" && expectedHead != before.CID {
		return unresolved()
	}
	records := make([]AuthoritativeRecord, len(steps))
	for i, step := range steps {
		if step.URI.Authority().DID() != owner {
			return CommandResult{}, ErrMalformedCommand
		}
		record, err := transport.GetRecord(ctx, owner, step.URI)
		if step.Action == "delete" {
			if !errors.Is(err, auth.ErrRecordNotFound) {
				return unresolved()
			}
			records[i] = AuthoritativeRecord{URI: step.URI}
			continue
		}
		if err != nil || record.URI != step.URI {
			return unresolved()
		}
		expected, err := recordjson.RecordCID(step.Body)
		if err != nil || record.CID != expected {
			return unresolved()
		}
		actual, err := recordjson.RecordCID(record.Record)
		if err != nil || actual != expected {
			return unresolved()
		}
		records[i] = record
	}
	after, err := transport.LatestCommitMetadata(ctx, owner)
	if err != nil || before != after {
		return unresolved()
	}
	// The compound reader already verified these siblings at expectedHead.
	resultRecords := records
	if compound != nil && expectedHead != "" {
		resultRecords = compound
	}
	raw, err := json.Marshal(resultRecords)
	if err != nil {
		return CommandResult{}, err
	}
	observed := DispatchCompletion{Outcome: CommandAccepted, ObservationCID: after.CID, ObservationRevision: after.Revision, ResultRecords: raw}
	err = s.completeDispatchAndCommand(ctx, attempt, observed, terminal, func(tx pgx.Tx) error {
		now := s.now().UTC()
		for i, r := range records {
			tag, err := tx.Exec(ctx, `UPDATE pds_command_steps SET observed_revision=$3,accepted_cid=NULLIF($4,''),accepted_at=$5,applied_at=NULL,verified_at=$5,
 verification_basis=CASE WHEN action='delete' THEN 'stable_absence' ELSE 'stable_record' END,apply_after=$5
 WHERE command_id=$1 AND plan_version=$2 AND ordinal=$6 AND selected_uri=$7`, command.ID, command.ActivePlanVersion, after.Revision, r.CID, now, i, r.URI)
			if err != nil {
				return err
			}
			if tag.RowsAffected() != 1 {
				return ErrMalformedCommand
			}
		}
		return nil
	})
	if err != nil && !errors.Is(err, ErrIllegalTransition) {
		return CommandResult{}, err
	}
	return s.Result(ctx, command.ID)
}

// Command-only observations are committed with the serving state after the
// remote guard exits. They never create a dispatch or a receipt deadline.
type observedResult struct {
	owner      syntax.DID
	generation int64
	revision   syntax.TID
	events     []tap.Event
}

func observedSuccess(owner syntax.DID, generation int64, rev syntax.TID, terminal TerminalResult, records ...AuthoritativeRecord) CommandResult {
	snapshot := &observedResult{owner: owner, generation: generation, revision: rev}
	for _, r := range records {
		action := "update"
		if r.CID == "" {
			action = "delete"
		}
		snapshot.events = append(snapshot.events, tap.Event{URI: r.URI, CID: r.CID, Action: action, Record: r.Record})
	}
	return CommandResult{TerminalResult: terminal, observed: snapshot}
}
