ALTER TABLE chat_sync_state
    DROP COLUMN upstream_failure_reported,
    DROP COLUMN upstream_failure_since;
