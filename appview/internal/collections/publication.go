package collections

import (
	"context"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"social.craftsky/appview/internal/collectionsdb"
)

func ValidTargets(keys []string) bool {
	seen := map[string]bool{}
	for _, k := range keys {
		if _, err := syntax.ParseTID(k); err != nil || seen[k] {
			return false
		}
		seen[k] = true
	}
	return len(keys) <= MaxProjects
}
func QueuePublication(ctx context.Context, tx pgx.Tx, owner syntax.DID, generation int64, makeURI syntax.ATURI, keys []string) error {
	if len(keys) == 0 {
		return nil
	}
	if !ValidTargets(keys) || makeURI.Authority().String() != owner.String() || makeURI.Collection() != "social.craftsky.feed.post" {
		return ErrInvalidSelection
	}
	q := collectionsdb.New(tx)
	for _, key := range keys {
		if err := q.QueuePublication(ctx, collectionsdb.QueuePublicationParams{OwnerDid: owner.String(), OwnerGeneration: generation, MakeUri: makeURI.String(), TargetKey: key, OperationKey: pgtype.UUID{Bytes: uuid.New(), Valid: true}}); err != nil {
			return err
		}
	}
	return nil
}
