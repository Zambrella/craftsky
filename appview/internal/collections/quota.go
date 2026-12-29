package collections

import (
	"context"
	"errors"
	"social.craftsky/appview/internal/collectionsdb"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
)

var ErrFull = errors.New("collection limit reached")

// CheckCapacity runs inside the dispatch transaction. Its own command already
// occupies one in-flight slot, so exclude that key on every dispatch attempt.
func CheckCapacity(ctx context.Context, tx pgx.Tx, owner syntax.DID, key uuid.UUID, paid bool) error {
	q := collectionsdb.New(tx)
	if err := q.LockCollectionQuota(ctx, owner.String()); err != nil {
		return err
	}
	used, err := q.OccupiedCollectionSlots(ctx, collectionsdb.OccupiedCollectionSlotsParams{Owner: owner.String(), OperationKey: pgtype.UUID{Bytes: key, Valid: true}})
	if err != nil {
		return err
	}
	if used >= 20 || (!paid && used >= 3) {
		return ErrFull
	}
	return nil
}
