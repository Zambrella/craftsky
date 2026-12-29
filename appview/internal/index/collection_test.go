package index_test

import (
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/collectionsdb"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/tap"
	"social.craftsky/appview/internal/testdb"
	"testing"
)

func TestCollectionReplay(t *testing.T) {
	ddl, err := testdb.ReadMigration("000158_project_collections.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(ddl))
	ctx := t.Context()
	event := ingestion.SourceRecord{URI: "at://did:plc:alice/social.craftsky.project.collection/3kabcde234567", DID: "did:plc:alice", Collection: "social.craftsky.project.collection", Rkey: "3kabcde234567", CID: "cid", Record: []byte(`{"$type":"social.craftsky.project.collection","name":"Makes","position":10,"createdAt":"2026-12-24T00:00:00Z","items":[{"make":"3kabcde23456a"}]}`)}
	for _, step := range []struct {
		action string
		rev    int64
		count  int
	}{{"create", 1, 1}, {"create", 1, 1}, {"delete", 3, 0}, {"update", 2, 0}, {"create", 4, 1}} {
		event.Action = step.action
		event.Revision = syntax.NewTID(step.rev, 0)
		err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
			out, err := (index.Collection{}).Project(ctx, tx, event)
			if out.Kind != tap.OutcomeApplied {
				t.Errorf("projection: %+v", out)
			}
			return err
		})
		if err != nil {
			t.Fatal(err)
		}
		var n int
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM collection_items WHERE make_uri='at://did:plc:alice/social.craftsky.feed.post/3kabcde23456a'").Scan(&n); err != nil || n != step.count {
			t.Fatalf("%+v got %d: %v", step, n, err)
		}
	}
}

func TestCollectionTiedOrder(t *testing.T) {
	ddl, err := testdb.ReadMigration("000158_project_collections.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(ddl))
	ctx := t.Context()
	for _, order := range []string{"ba", "ab"} {
		if _, err := pool.Exec(ctx, "DELETE FROM project_collections"); err != nil {
			t.Fatal(err)
		}
		for _, key := range order {
			if _, err := pool.Exec(ctx, `INSERT INTO project_collections(uri, owner_did, rkey,source_revision,position,cid,raw_record) VALUES ($1,'did:plc:alice',$1,'r',100,'c','{}')`, string(key)); err != nil {
				t.Fatal(err)
			}
		}
		got, err := collectionsdb.New(pool).ListCollectionKeys(ctx, collectionsdb.ListCollectionKeysParams{OwnerDid: "did:plc:alice", PageSize: 20})
		if err != nil || len(got) != 2 || got[0] != "a" || got[1] != "b" {
			t.Fatalf("order %q: %v %v", order, got, err)
		}
	}
}
