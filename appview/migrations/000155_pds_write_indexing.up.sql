-- Internal projection tokens are never sent to Tap or entered in its ACK ledger.
-- Preserve existing source/job associations, including stale mismatches.
-- Stop old consumers before applying this migration. Invalidate their leases
-- without rewriting job identities or undoing a stale source mismatch.
LOCK TABLE tap_source_records, tap_projection_jobs IN SHARE ROW EXCLUSIVE MODE;
UPDATE tap_projection_jobs SET state='pending',lease_owner=NULL,lease_token=NULL,
    lease_expires_at=NULL,updated_at=now() WHERE state='processing';

CREATE SEQUENCE pds_source_token AS bigint;
SELECT setval('pds_source_token', GREATEST(
    COALESCE((SELECT MAX(source_event_id) FROM tap_source_records),0),
    COALESCE((SELECT MAX(source_event_id) FROM tap_projection_jobs),0)
) + 1, false);
ALTER TABLE tap_source_records ADD COLUMN delivery_event_id bigint;
UPDATE tap_source_records s SET delivery_event_id=s.source_event_id
WHERE EXISTS (SELECT 1 FROM tap_ingestion_receipts r
              WHERE r.source_uri=s.uri AND r.tap_event_id=s.source_event_id);
ALTER TABLE pds_command_steps
    ADD COLUMN planned_cid text,
    ADD COLUMN accepted_revision text COLLATE "C",
    ADD COLUMN activation_generation bigint,
    ADD COLUMN observed_revision text COLLATE "C",
    ADD COLUMN accepted_cid text,
    ADD COLUMN accepted_at timestamptz,
    ADD COLUMN applied_at timestamptz,
    ADD COLUMN apply_after timestamptz,
    ADD COLUMN observed_live_at timestamptz,
    ADD COLUMN verification_attempts integer NOT NULL DEFAULT 0,
    ADD COLUMN verify_after timestamptz,
    ADD COLUMN verification_basis text,
    ADD COLUMN verified_at timestamptz;
CREATE INDEX pds_pending_application ON pds_command_steps(apply_after,command_id)
    WHERE apply_after IS NOT NULL;
CREATE INDEX pds_pending_observation ON pds_command_steps(verify_after,repo_did)
    WHERE accepted_at IS NOT NULL AND observed_live_at IS NULL AND verified_at IS NULL;

-- Only deliveries for an existing frozen step need correlation. Bound lifetime
-- to that command, including Tap-first delivery before the response arrives.
CREATE TABLE pds_live_observations (
    command_id uuid NOT NULL,
    plan_version integer NOT NULL,
    ordinal integer NOT NULL,
    revision text NOT NULL,
    cid text NOT NULL,
    received_at timestamptz NOT NULL,
    PRIMARY KEY(command_id,plan_version,ordinal,revision,cid),
    FOREIGN KEY(command_id,plan_version,ordinal)
        REFERENCES pds_command_steps(command_id,plan_version,ordinal) ON DELETE CASCADE
);

-- A targeted read can cover a different step in the same repository. Reserve
-- the DID across workers without keeping a transaction open for the HTTP call.
CREATE TABLE pds_verification_leases (
    repo_did text PRIMARY KEY REFERENCES owner_lifecycles(owner_did) ON DELETE CASCADE,
    token uuid NOT NULL,
    expires_at timestamptz NOT NULL
);
CREATE INDEX pds_unresolved_uri ON pds_command_steps(selected_uri, accepted_revision)
    WHERE accepted_at IS NOT NULL AND observed_live_at IS NULL AND verified_at IS NULL;
