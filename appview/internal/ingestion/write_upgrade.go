package ingestion

import (
	"context"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/recordjson"
)

// BackfillPlannedCIDs finishes migration 155 before intake, workers or HTTP
// requests start. Use the dispatch encoder to derive the CID from frozen JSON.
// A failed restart resumes at the first unfinished batch.
func BackfillPlannedCIDs(ctx context.Context, pool *pgxpool.Pool) error {
	for {
		var count int
		err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
			rows, err := tx.Query(ctx, `SELECT s.command_id,s.plan_version,s.ordinal,s.record
 FROM pds_command_steps s JOIN pds_commands c ON c.id=s.command_id
 WHERE s.planned_cid IS NULL AND s.action<>'delete'
 AND c.state NOT IN ('accepted','rejected')
 ORDER BY s.command_id,s.plan_version,s.ordinal LIMIT 32 FOR UPDATE OF s`)
			if err != nil {
				return err
			}
			type frozen struct {
				ID               uuid.UUID
				Version, Ordinal int
				Record           []byte
			}
			steps, err := pgx.CollectRows(rows, pgx.RowToStructByPos[frozen])
			if err != nil {
				return err
			}
			count = len(steps)
			for _, step := range steps {
				cid, err := recordjson.RecordCID(step.Record)
				if err != nil {
					return fmt.Errorf("derive frozen command CID: %w", err)
				}
				if _, err = tx.Exec(ctx, `UPDATE pds_command_steps SET planned_cid=$4 WHERE command_id=$1 AND plan_version=$2 AND ordinal=$3`, step.ID, step.Version, step.Ordinal, cid); err != nil {
					return err
				}
			}
			return nil
		})
		if err != nil || count == 0 {
			return err
		}
	}
}
