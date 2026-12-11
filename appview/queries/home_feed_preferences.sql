-- name: GetHomeFeedPreferences :one
SELECT feed_order, hidden_feed_ids, revision
FROM account_home_feed_preferences
WHERE account_did = $1;

-- name: CreateHomeFeedPreferences :one
INSERT INTO account_home_feed_preferences (account_did, feed_order, hidden_feed_ids)
VALUES ($1, $2, $3)
ON CONFLICT (account_did) DO NOTHING
RETURNING revision;

-- name: UpdateHomeFeedPreferences :one
UPDATE account_home_feed_preferences
SET feed_order = $2, hidden_feed_ids = $3, revision = revision + 1
WHERE account_did = $1 AND revision = sqlc.arg(expected_revision)
RETURNING revision;
