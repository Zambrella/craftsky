CREATE TABLE account_home_feed_preferences (
    account_did TEXT PRIMARY KEY,
    feed_order TEXT[] NOT NULL,
    hidden_feed_ids TEXT[] NOT NULL,
    revision BIGINT NOT NULL DEFAULT 1 CHECK (revision > 0),
    CONSTRAINT account_home_feed_preferences_visibility_check CHECK (
        hidden_feed_ids <@ feed_order
        AND (cardinality(feed_order) = 0 OR cardinality(hidden_feed_ids) < cardinality(feed_order))
    )
);
