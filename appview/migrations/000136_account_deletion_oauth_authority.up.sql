-- Legacy deletion requests have no provider binding. AppView requires both
-- origins before exchanging a code, so those requests can only expire.
ALTER TABLE oauth_auth_requests
    DROP CONSTRAINT oauth_auth_requests_callback_authority_check,
    DROP CONSTRAINT oauth_auth_requests_state_check,
    ADD CONSTRAINT oauth_auth_requests_callback_authority_check CHECK (
        (purpose IN ('login','chat','accountDeletion')
            AND resource_server_origin IS NOT NULL AND btrim(resource_server_origin)<>''
            AND authorization_server_issuer IS NOT NULL AND btrim(authorization_server_issuer)<>'')
        OR (purpose IN ('registration','accountDeletion')
            AND resource_server_origin IS NULL AND authorization_server_issuer IS NULL)),
    ADD CONSTRAINT oauth_auth_requests_state_check CHECK (
        request_state IN ('ready','exchange_started','exchange_failed','exchange_ambiguous','cleanup_pending','consumed','revoked'));
