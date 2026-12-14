CREATE TABLE bluesky_cross_post_receipts (
    command_id UUID PRIMARY KEY REFERENCES pds_commands(id) ON DELETE CASCADE,
    reservation_token UUID NOT NULL,
    attempt_deadline TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'in_flight'
        CHECK (status IN ('in_flight', 'posted', 'failed', 'unconfirmed')),
    reason TEXT CHECK (reason IN ('permission_required', 'project_restricted', 'provider_rejected')),
    CHECK (status = 'failed' OR reason IS NULL)
);
