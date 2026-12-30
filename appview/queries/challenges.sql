-- name: StartedChallenge :one
SELECT * FROM craftsky_challenges
WHERE slug = $1 AND published AND starts_at <= sqlc.arg(as_of)::timestamptz;

-- name: ActiveChallenges :many
SELECT slug, short_name, icon_svg, display_priority, ends_at FROM craftsky_challenges
WHERE published AND starts_at <= sqlc.arg(as_of)::timestamptz AND ends_at > sqlc.arg(as_of)::timestamptz
AND (cardinality(crafts)=0 OR cardinality(sqlc.arg(selected)::text[])=0 OR crafts && sqlc.arg(selected)::text[])
AND (sqlc.arg(first_page)::boolean OR (display_priority,slug COLLATE "C") > (sqlc.arg(priority)::integer,sqlc.arg(after_slug)::text))
ORDER BY display_priority, slug COLLATE "C" LIMIT sqlc.arg(page_size);

-- name: ChallengeProfile :one
SELECT crafts FROM craftsky_profiles WHERE did=$1;
