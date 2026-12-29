package index

import (
	"context"
	"encoding/json"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"social.craftsky/appview/internal/collections"
	"social.craftsky/appview/internal/collectionsdb"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/tap"
)

type Collection struct{}

func (Collection) Project(ctx context.Context, tx pgx.Tx, s ingestion.SourceRecord) (tap.Outcome, error) {
	q := collectionsdb.New(tx)
	args := collectionsdb.ProjectCollectionParams{Uri: s.URI.String(), OwnerDid: s.DID.String(), Rkey: s.Rkey.String(), SourceRevision: s.Revision.String()}
	switch s.Action {
	case "create", "update":
		var record craftsky.ProjectCollection
		if json.Unmarshal(s.Record, &record) != nil || collections.ValidateRecord(&record) != nil {
			return tap.PermanentInvalid(tap.ReasonMalformedRecord), nil
		}
		args.RawRecord = s.Record
		args.Cid = pgtype.Text{String: s.CID.String(), Valid: true}
		args.Position = pgtype.Int8{Int64: record.Position, Valid: true}
	case "delete":
	// Keep the revision fence but clear the public record.
	default:
		return tap.PermanentInvalid(tap.ReasonMalformedRecord), nil
	}
	n, err := q.ProjectCollection(ctx, args)
	if err == nil && n != 0 {
		err = q.ClearCollectionItems(ctx, args.Uri)
		if err == nil && s.Action != "delete" {
			err = q.PopulateCollectionItems(ctx, args.Uri)
		}
	}
	if err != nil {
		return tap.Retryable(tap.ReasonProjectionFailure), err
	}
	return tap.Applied(), nil
}
