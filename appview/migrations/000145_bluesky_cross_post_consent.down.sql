-- Keep quarantined credentials on the older worker's cleanup path.
-- Only ready requests can start a callback. Issuing a handoff first consumes
-- its quarantined credential into the pending parent session.
UPDATE oauth_auth_requests request
SET purpose='login',request_state='cleanup_pending',
    exchange_finished_at=COALESCE(request.exchange_finished_at,now()),
    bluesky_parent_session_id=NULL,bluesky_child_token_hash=NULL
FROM oauth_unverified_credentials credential
WHERE request.purpose='blueskyCrossPost' AND credential.request_state=request.state;

-- Remove any remaining optional requests with their lease bindings.
DELETE FROM oauth_auth_requests WHERE purpose='blueskyCrossPost';
ALTER TABLE oauth_auth_requests
    DROP CONSTRAINT oauth_auth_requests_purpose_check,
    DROP CONSTRAINT oauth_auth_requests_authority_check,
    DROP CONSTRAINT oauth_auth_requests_account_deletion_metadata_check,
    DROP CONSTRAINT oauth_auth_requests_callback_authority_check,
    DROP CONSTRAINT oauth_auth_requests_bluesky_binding_check,
    DROP COLUMN bluesky_parent_session_id,
    DROP COLUMN bluesky_child_token_hash,
    ADD CONSTRAINT oauth_auth_requests_purpose_check
        CHECK (purpose IN ('login','accountDeletion','registration','chat')),
    ADD CONSTRAINT oauth_auth_requests_authority_check CHECK (
        (purpose='registration' AND owner_did IS NULL AND owner_generation IS NULL AND auth_epoch IS NULL)
        OR ((purpose IN ('login','accountDeletion','chat') OR request_state<>'ready')
            AND owner_did IS NOT NULL AND owner_generation IS NOT NULL AND auth_epoch IS NOT NULL AND owner_generation>0 AND auth_epoch>0)),
    ADD CONSTRAINT oauth_auth_requests_account_deletion_metadata_check CHECK (
        (purpose IN ('login','chat') AND owner_did IS NOT NULL
            AND account_deletion_owner_did IS NULL AND account_deletion_job_id IS NULL
            AND registration_provider_origin IS NULL AND registration_issuer IS NULL)
        OR (purpose='accountDeletion' AND owner_did IS NOT NULL
            AND account_deletion_owner_did IS NOT NULL AND account_deletion_job_id IS NOT NULL
            AND registration_provider_origin IS NULL AND registration_issuer IS NULL)
        OR (purpose='registration' AND account_deletion_owner_did IS NULL AND account_deletion_job_id IS NULL
            AND registration_provider_origin IS NOT NULL AND btrim(registration_provider_origin)<>''
            AND registration_issuer IS NOT NULL AND btrim(registration_issuer)<>'')),
    ADD CONSTRAINT oauth_auth_requests_callback_authority_check CHECK (
        (purpose IN ('login','chat','accountDeletion')
            AND resource_server_origin IS NOT NULL AND btrim(resource_server_origin)<>''
            AND authorization_server_issuer IS NOT NULL AND btrim(authorization_server_issuer)<>'')
        OR (purpose IN ('registration','accountDeletion')
            AND resource_server_origin IS NULL AND authorization_server_issuer IS NULL));
