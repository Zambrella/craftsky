-- Stop AppView workers before switching the shared indexing tables.
ALTER TABLE index_source_records RENAME TO tap_source_records;
ALTER TABLE index_projection_jobs RENAME TO tap_projection_jobs;
ALTER TABLE index_repository_jobs RENAME TO tap_repository_jobs;
ALTER TABLE index_quarantined_events RENAME TO tap_quarantined_events;

-- Include automatically named checks and foreign keys. Renaming a primary
-- or unique constraint also renames its backing index.
DO $$
DECLARE
    item record;
BEGIN
    FOR item IN
        SELECT conrelid::regclass AS relation, conname
        FROM pg_constraint
        WHERE conrelid IN ('tap_source_records'::regclass, 'tap_projection_jobs'::regclass, 'tap_repository_jobs'::regclass, 'tap_quarantined_events'::regclass)
          AND starts_with(conname, 'index_')
    LOOP
        EXECUTE format('ALTER TABLE %s RENAME CONSTRAINT %I TO %I',
            item.relation, item.conname, 'tap_' || substr(item.conname, 7));
    END LOOP;
END $$;

ALTER SEQUENCE index_projection_jobs_id_seq RENAME TO tap_projection_jobs_id_seq;
ALTER INDEX index_source_records_owner_idx RENAME TO tap_source_records_owner_idx;
ALTER INDEX index_source_records_projection_idx RENAME TO tap_source_records_projection_idx;
ALTER INDEX index_source_records_repair_order_idx RENAME TO tap_source_records_repair_order_idx;
ALTER INDEX index_projection_jobs_claim_idx RENAME TO tap_projection_jobs_claim_idx;
ALTER INDEX index_projection_jobs_dependency_idx RENAME TO tap_projection_jobs_dependency_idx;
ALTER INDEX index_repository_jobs_claim_idx RENAME TO tap_repository_jobs_claim_idx;
ALTER INDEX index_quarantined_events_claim_idx RENAME TO tap_quarantined_events_claim_idx;
ALTER INDEX terminal_purge_index_source_owner_idx RENAME TO terminal_purge_tap_source_owner_idx;
ALTER INDEX terminal_purge_index_jobs_owner_idx RENAME TO terminal_purge_tap_jobs_owner_idx;

-- The purge ledger persists table names as component keys, including pending work.
UPDATE owner_purge_components
SET component = 'tap_' || substr(component, 7)
WHERE component IN ('index_source_records', 'index_repository_jobs');
