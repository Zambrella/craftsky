ALTER TABLE chat_sync_state
    ADD COLUMN upstream_failure_since TIMESTAMPTZ,
    ADD COLUMN upstream_failure_reported BOOLEAN NOT NULL DEFAULT false;
