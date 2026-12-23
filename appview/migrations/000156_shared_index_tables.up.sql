-- Stop AppView workers before switching the shared indexing tables.
ALTER TABLE tap_source_records RENAME TO index_source_records;
ALTER TABLE tap_projection_jobs RENAME TO index_projection_jobs;
ALTER TABLE tap_repository_jobs RENAME TO index_repository_jobs;
ALTER TABLE tap_quarantined_events RENAME TO index_quarantined_events;

-- Include automatically named checks and foreign keys. Renaming a primary
-- or unique constraint also renames its backing index.
DO $$
DECLARE
    item record;
BEGIN
    FOR item IN
        SELECT conrelid::regclass AS relation, conname
        FROM pg_constraint
        WHERE conrelid IN ('index_source_records'::regclass, 'index_projection_jobs'::regclass, 'index_repository_jobs'::regclass, 'index_quarantined_events'::regclass)
          AND starts_with(conname, 'tap_')
    LOOP
        EXECUTE format('ALTER TABLE %s RENAME CONSTRAINT %I TO %I',
            item.relation, item.conname, 'index_' || substr(item.conname, 5));
    END LOOP;
END $$;

ALTER SEQUENCE tap_projection_jobs_id_seq RENAME TO index_projection_jobs_id_seq;
ALTER INDEX tap_source_records_owner_idx RENAME TO index_source_records_owner_idx;
ALTER INDEX tap_source_records_projection_idx RENAME TO index_source_records_projection_idx;
ALTER INDEX tap_source_records_repair_order_idx RENAME TO index_source_records_repair_order_idx;
ALTER INDEX tap_projection_jobs_claim_idx RENAME TO index_projection_jobs_claim_idx;
ALTER INDEX tap_projection_jobs_dependency_idx RENAME TO index_projection_jobs_dependency_idx;
ALTER INDEX tap_repository_jobs_claim_idx RENAME TO index_repository_jobs_claim_idx;
ALTER INDEX tap_quarantined_events_claim_idx RENAME TO index_quarantined_events_claim_idx;
ALTER INDEX terminal_purge_tap_source_owner_idx RENAME TO terminal_purge_index_source_owner_idx;
ALTER INDEX terminal_purge_tap_jobs_owner_idx RENAME TO terminal_purge_index_jobs_owner_idx;

-- The purge ledger persists table names as component keys, including pending work.
UPDATE owner_purge_components
SET component = 'index_' || substr(component, 5)
WHERE component IN ('tap_source_records', 'tap_repository_jobs');
