-- The older worker cannot process quarantined deletion credentials.
DELETE FROM oauth_auth_requests AS request
WHERE request.purpose='accountDeletion'
  AND (request.request_state='cleanup_pending' OR EXISTS (
      SELECT 1 FROM oauth_unverified_credentials WHERE request_state=request.state));

UPDATE oauth_auth_requests
SET resource_server_origin=NULL,authorization_server_issuer=NULL
WHERE purpose='accountDeletion';

ALTER TABLE oauth_auth_requests
    DROP CONSTRAINT oauth_auth_requests_callback_authority_check,
    DROP CONSTRAINT oauth_auth_requests_state_check,
    ADD CONSTRAINT oauth_auth_requests_callback_authority_check CHECK (
        (purpose IN ('login','chat')
            AND resource_server_origin IS NOT NULL AND btrim(resource_server_origin)<>''
            AND authorization_server_issuer IS NOT NULL AND btrim(authorization_server_issuer)<>'')
        OR (purpose NOT IN ('login','chat')
            AND resource_server_origin IS NULL AND authorization_server_issuer IS NULL)),
    ADD CONSTRAINT oauth_auth_requests_state_check CHECK (
        request_state IN ('ready','exchange_started','exchange_failed','exchange_ambiguous','cleanup_pending','consumed','revoked')
        AND (request_state<>'cleanup_pending' OR purpose IN ('login','registration','chat')));
