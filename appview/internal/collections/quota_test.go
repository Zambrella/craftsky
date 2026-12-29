package collections

import (
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/testdb"
)

func TestFinalSlot(t *testing.T) {
	ddl, err := testdb.ReadMigration("000158_project_collections.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(ddl)+`
 CREATE TABLE pds_commands(owner_did text,operation_kind text,operation_key uuid,selected_uri text,state text);
 INSERT INTO project_collections(uri,owner_did,rkey,source_revision,cid,raw_record,position)
 SELECT n::text,'did:plc:alice',n::text,'r','c','{"items":[]}',n FROM generate_series(1,2)n;`)
	ctx := t.Context()
	start := make(chan struct{})
	results := make(chan error, 2)
	for range 2 {
		go func() {
			<-start
			results <- pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
				key := uuid.New()
				if err := CheckCapacity(ctx, tx, owner, key, false); err != nil {
					return err
				}
				_, err := tx.Exec(ctx, "INSERT INTO pds_commands VALUES($1,'collection.create',$2,$3,'dispatching')", owner, key, key.String())
				return err
			})
		}()
	}
	close(start)
	wins := 0
	for range 2 {
		switch err := <-results; err {
		case nil:
			wins++
		case ErrFull:
		default:
			t.Fatal(err)
		}
	}
	if wins != 1 {
		t.Fatalf("last slot granted %d times", wins)
	}
}

func TestCollectionQuotaAcrossProjectionLag(t *testing.T) {
	ddl, err := testdb.ReadMigration("000158_project_collections.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(ddl)+`
 CREATE TABLE pds_commands(owner_did text,operation_kind text,operation_key uuid,selected_uri text,state text);
 INSERT INTO project_collections(uri,owner_did,rkey,source_revision,cid,raw_record,position)
 SELECT n::text,'did:plc:alice',n::text,'r','c','{"items":[]}',n FROM generate_series(1,19)n;
 INSERT INTO pds_commands VALUES('did:plc:alice','collection.create',gen_random_uuid(),'20','accepted');`)
	ctx := t.Context()
	check := func(paid bool, want error) {
		t.Helper()
		if err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error { return CheckCapacity(ctx, tx, owner, uuid.New(), paid) }); err != want {
			t.Fatalf("paid=%v got %v want %v", paid, err, want)
		}
	}
	change := func(sql string) {
		t.Helper()
		if _, err := pool.Exec(ctx, sql); err != nil {
			t.Fatal(err)
		}
	}
	check(true, ErrFull)
	change(`INSERT INTO project_collections VALUES('20','did:plc:alice','20','r','c','{"items":[]}',20)`)
	check(true, ErrFull)
	change("UPDATE project_collections SET raw_record=NULL,position=NULL,cid=NULL WHERE uri='1'")
	check(true, nil)
	check(false, ErrFull)
	change("UPDATE project_collections SET raw_record=NULL,position=NULL,cid=NULL WHERE uri='20'")
	check(true, nil)
}
