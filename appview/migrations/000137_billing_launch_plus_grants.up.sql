CREATE TABLE billing_launch_plus_grants (
    billing_account_id  UUID        PRIMARY KEY REFERENCES billing_accounts(id),
    -- Only grants from new-account onboarding occupy a numbered slot.
    slot                SMALLINT    UNIQUE CHECK (slot BETWEEN 1 AND 1000),
    owner_generation    BIGINT      NOT NULL CHECK (owner_generation > 0),
    project_id          TEXT        NOT NULL,
    expires_at          TIMESTAMPTZ NOT NULL,
    next_attempt_at     TIMESTAMPTZ NOT NULL,
    granted_at          TIMESTAMPTZ
);
