package db_test

import (
	"testing"

	"social.craftsky/appview/internal/testdb"
)

func TestPDSWriteIndexingMigration(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := t.Context()
	migration := func(direction string) {
		t.Helper()
		raw, err := testdb.ReadMigration("000153_pds_write_indexing." + direction + ".sql")
		if err != nil {
			t.Fatal(err)
		}
		if _, err = pool.Exec(ctx, string(raw)); err != nil {
			t.Fatal(err)
		}
	}
	migration("down")
	if _, err := pool.Exec(ctx, `
 INSERT INTO tap_source_records(uri,did,collection,rkey,source_event_id,source_fingerprint,revision,action,record_bytes,live,ordering_status,projection_disposition)
 VALUES('at://did:plc:alice/app.bsky.graph.follow/a','did:plc:alice','app.bsky.graph.follow','a',41,decode(repeat('ab',32),'hex'),'3aaaaaaaaaaa3','delete',0,true,'authoritative','eligible');
 INSERT INTO tap_projection_jobs(source_uri,projection_kind,source_event_id,state,lease_owner,lease_token,lease_expires_at)
 SELECT uri,'app_bsky_graph_follow',40,'processing','prior',gen_random_uuid(),now()+interval '5 minutes' FROM tap_source_records;`); err != nil {
		t.Fatal(err)
	}
	migration("up")
	var safe bool
	if err := pool.QueryRow(ctx, `SELECT s.source_event_id=41 AND j.source_event_id=40 AND j.state='pending' AND j.lease_token IS NULL
 FROM tap_source_records s JOIN tap_projection_jobs j ON j.source_uri=s.uri`).Scan(&safe); err != nil || !safe {
		t.Fatalf("stale lease was retained or mismatch lost: %v", err)
	}
	var available bool
	if err := pool.QueryRow(ctx, `SELECT NOT is_called FROM pds_source_token`).Scan(&available); err != nil || !available {
		t.Fatalf("unused sequence %v %v", available, err)
	}
}
