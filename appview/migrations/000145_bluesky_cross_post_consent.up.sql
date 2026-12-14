-- Bind the optional Bluesky OAuth request to its exact initiating lease.
ALTER TABLE oauth_auth_requests
    ADD COLUMN bluesky_parent_session_id TEXT,
    ADD COLUMN bluesky_child_token_hash BYTEA,
    DROP CONSTRAINT oauth_auth_requests_purpose_check,
    DROP CONSTRAINT oauth_auth_requests_authority_check,
    DROP CONSTRAINT oauth_auth_requests_account_deletion_metadata_check,
    DROP CONSTRAINT oauth_auth_requests_callback_authority_check,
    ADD CONSTRAINT oauth_auth_requests_purpose_check
        CHECK (purpose IN ('login','accountDeletion','registration','chat','blueskyCrossPost')),
    ADD CONSTRAINT oauth_auth_requests_authority_check CHECK (
        (purpose='registration' AND owner_did IS NULL AND owner_generation IS NULL AND auth_epoch IS NULL)
        OR ((purpose IN ('login','accountDeletion','chat','blueskyCrossPost') OR request_state<>'ready')
            AND owner_did IS NOT NULL AND owner_generation IS NOT NULL AND auth_epoch IS NOT NULL AND owner_generation>0 AND auth_epoch>0)),
    ADD CONSTRAINT oauth_auth_requests_account_deletion_metadata_check CHECK (
        (purpose IN ('login','chat','blueskyCrossPost') AND owner_did IS NOT NULL
            AND account_deletion_owner_did IS NULL AND account_deletion_job_id IS NULL
            AND registration_provider_origin IS NULL AND registration_issuer IS NULL)
        OR (purpose='accountDeletion' AND owner_did IS NOT NULL
            AND account_deletion_owner_did IS NOT NULL AND account_deletion_job_id IS NOT NULL
            AND registration_provider_origin IS NULL AND registration_issuer IS NULL)
        OR (purpose='registration' AND account_deletion_owner_did IS NULL AND account_deletion_job_id IS NULL
            AND registration_provider_origin IS NOT NULL AND btrim(registration_provider_origin)<>''
            AND registration_issuer IS NOT NULL AND btrim(registration_issuer)<>'')),
    ADD CONSTRAINT oauth_auth_requests_callback_authority_check CHECK (
        (purpose IN ('login','chat','accountDeletion','blueskyCrossPost')
            AND resource_server_origin IS NOT NULL AND btrim(resource_server_origin)<>''
            AND authorization_server_issuer IS NOT NULL AND btrim(authorization_server_issuer)<>'')
        OR (purpose IN ('registration','accountDeletion')
            AND resource_server_origin IS NULL AND authorization_server_issuer IS NULL)),
    ADD CONSTRAINT oauth_auth_requests_bluesky_binding_check CHECK (
        (purpose='blueskyCrossPost' AND bluesky_parent_session_id IS NOT NULL AND btrim(bluesky_parent_session_id)<>''
            AND bluesky_child_token_hash IS NOT NULL AND octet_length(bluesky_child_token_hash)=32)
        OR (purpose<>'blueskyCrossPost' AND bluesky_parent_session_id IS NULL AND bluesky_child_token_hash IS NULL));
