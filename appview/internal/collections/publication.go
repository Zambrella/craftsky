package collections

import (
	"context"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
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
	for _, key := range keys {
		if _, err := tx.Exec(ctx, `INSERT INTO collection_publication_targets(owner_did,owner_generation,make_uri,target_key,operation_key)
VALUES($1,$2,$3,$4,$5) ON CONFLICT(owner_did,owner_generation,make_uri,target_key) DO NOTHING`, owner, generation, makeURI, key, uuid.New()); err != nil {
			return err
		}
	}
	return nil
}
