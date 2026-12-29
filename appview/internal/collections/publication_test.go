package collections

import (
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/testdb"
	"testing"
)

func TestPublicationTargetsSurviveReplay(t *testing.T) {
	ddl, err := testdb.ReadMigration("000160_collection_publication.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(ddl))
	ctx := t.Context()
	for range 2 {
		err = pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
			return QueuePublication(ctx, tx, owner, 1, "at://did:plc:alice/social.craftsky.feed.post/3kabcde234567", []string{"3kabcde234567", "3kabcde234566"})
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	var n int
	if err = pool.QueryRow(ctx, "SELECT COUNT(*) FROM collection_publication_targets").Scan(&n); err != nil || n != 2 {
		t.Fatal(n, err)
	}
}
