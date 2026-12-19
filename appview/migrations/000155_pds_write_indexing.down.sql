-- New workers and old workers interpret source tokens differently. Once
-- the candidate has handled work, retain its evidence for forward recovery.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pds_command_steps WHERE accepted_at IS NOT NULL)
       OR EXISTS (SELECT 1 FROM pds_live_observations)
       OR (SELECT is_called FROM pds_source_token)
    THEN
        RAISE EXCEPTION 'PDS write evidence or projection tokens in use, recover forward';
    END IF;
END $$;

DROP TABLE pds_verification_leases;
DROP TABLE pds_live_observations;
ALTER TABLE pds_command_steps DROP COLUMN planned_cid, DROP COLUMN accepted_revision, DROP COLUMN activation_generation, DROP COLUMN observed_revision, DROP COLUMN accepted_cid,
    DROP COLUMN accepted_at, DROP COLUMN applied_at, DROP COLUMN apply_after,
    DROP COLUMN observed_live_at, DROP COLUMN verification_attempts, DROP COLUMN verify_after, DROP COLUMN verification_basis, DROP COLUMN verified_at;
ALTER TABLE tap_source_records DROP COLUMN delivery_event_id;
DROP SEQUENCE pds_source_token;
