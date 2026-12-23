ALTER TABLE oauth_auth_requests
 DROP CONSTRAINT oauth_auth_requests_handoff_check,
 ADD CONSTRAINT oauth_auth_requests_handoff_check CHECK (
  handoff_mode IN ('verified_link','native_session','loopback','dev_scheme','browser')
  AND btrim(device_id) <> ''
  AND (
   (handoff_mode IN ('verified_link','native_session','dev_scheme') AND loopback_redirect_uri IS NULL)
   OR (handoff_mode IN ('loopback','browser') AND loopback_redirect_uri IS NOT NULL)
  )
 );

-- Retry a lost DELETE response only through the original intent deadline.
CREATE TABLE account_deletion_cancellations (
    job_id uuid PRIMARY KEY,
    owner_hash bytea NOT NULL,
    expires_at timestamptz NOT NULL
);
CREATE INDEX account_deletion_cancellations_expiry ON account_deletion_cancellations (expires_at);
