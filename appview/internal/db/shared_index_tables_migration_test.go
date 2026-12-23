package db_test

import (
	"testing"

	"social.craftsky/appview/internal/testdb"
)

func TestSharedIndexTablesRoundTrip(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := t.Context()
	if _, err := pool.Exec(ctx, `
        INSERT INTO owner_lifecycles(owner_did,state,generation,auth_epoch,transition_reason,transitioned_at)
        VALUES ('did:plc:rename','active',1,1,'test',now());
        INSERT INTO owner_purge_components(owner_did,owner_generation,component,did_role,attempts)
        VALUES ('did:plc:rename',1,'index_source_records','owner',2),
               ('did:plc:rename',1,'index_repository_jobs','owner',3);
        INSERT INTO index_repository_jobs(id,did,job_kind,state,attempts)
        VALUES (gen_random_uuid(),'did:plc:rename','pds_reconcile','pending',4);
    `); err != nil {
		t.Fatal(err)
	}
	for _, step := range []struct{ direction, prefix, old string }{
		{"down", "tap", "index"}, {"up", "index", "tap"},
	} {
		if err := testdb.ApplyMigrations(ctx, pool, "000156_shared_index_tables."+step.direction+".sql"); err != nil {
			t.Fatal(err)
		}
		var ok bool
		if err := pool.QueryRow(ctx, `
            SELECT to_regclass('tap_ingestion_receipts') IS NOT NULL
              AND to_regclass($1 || '_projection_jobs_id_seq') IS NOT NULL
              AND (SELECT count(*) FROM owner_purge_components
                   WHERE (component=$1 || '_source_records' AND attempts=2)
                      OR (component=$1 || '_repository_jobs' AND attempts=3))=2
              AND NOT EXISTS (
                  SELECT FROM pg_class c LEFT JOIN pg_constraint k ON k.conrelid=c.oid
                  WHERE c.relnamespace=current_schema()::regnamespace AND (
                      c.relname ~ ('^' || $2 || '_(source_records|projection_jobs|repository_jobs|quarantined_events)')
                      OR c.relname ~ ('^terminal_purge_' || $2 || '_')
                      OR (c.relname ~ ('^' || $1 || '_(source_records|projection_jobs|repository_jobs|quarantined_events)')
                          AND starts_with(k.conname,$2 || '_'))
                  )
              )
              AND EXISTS (SELECT FROM `+step.prefix+`_repository_jobs
                          WHERE did='did:plc:rename' AND state='pending' AND attempts=4)
        `, step.prefix, step.old).Scan(&ok); err != nil || !ok {
			t.Fatalf("%s migration lost work or left stale schema names: %v", step.direction, err)
		}
	}
}
