-- name: ReserveBlueskyCrossPost :one
INSERT INTO bluesky_cross_post_receipts(command_id, reservation_token, attempt_deadline)
VALUES ($1, $2, clock_timestamp() + make_interval(secs => sqlc.arg(timeout_seconds)))
ON CONFLICT (command_id) DO NOTHING
RETURNING attempt_deadline;

-- name: SettleBlueskyCrossPost :exec
UPDATE bluesky_cross_post_receipts SET status = $3, reason = sqlc.narg(reason)
WHERE command_id = $1 AND reservation_token = $2
  AND status = 'in_flight' AND attempt_deadline > clock_timestamp();

-- name: ObserveBlueskyCrossPost :one
SELECT (CASE WHEN r.status = 'in_flight' AND r.attempt_deadline <= clock_timestamp()
       THEN 'unconfirmed' ELSE r.status END)::text AS status, r.reason
FROM bluesky_cross_post_receipts r JOIN pds_commands c ON c.id = r.command_id
WHERE c.owner_did = $1 AND c.owner_generation = $2
  AND c.operation_kind = 'post.create' AND c.operation_key = $3;
