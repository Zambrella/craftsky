-- name: ProjectCollection :execrows
INSERT INTO project_collections(uri, owner_did, rkey, source_revision, cid, raw_record, position)
VALUES ($1,$2,$3,$4,$5,$6,$7)
ON CONFLICT (uri) DO UPDATE SET
 source_revision=excluded.source_revision, cid=excluded.cid,
 raw_record=excluded.raw_record, position=excluded.position
WHERE project_collections.source_revision < excluded.source_revision;

-- name: ClearCollectionItems :exec
DELETE FROM collection_items WHERE collection_uri=$1;

-- name: PopulateCollectionItems :exec
INSERT INTO collection_items(collection_uri,ordinal,make_uri)
SELECT c.uri, (i.n-1)::integer,
       'at://' || c.owner_did || '/social.craftsky.feed.post/' || (i.item->>'make')
FROM project_collections c
CROSS JOIN LATERAL jsonb_array_elements(c.raw_record->'items') WITH ORDINALITY i(item,n)
WHERE c.uri=$1;

-- name: ListCollectionKeys :many
SELECT uri FROM project_collections
 WHERE owner_did=sqlc.arg(owner_did) AND raw_record IS NOT NULL
 ORDER BY position, uri LIMIT sqlc.arg(page_size);

-- name: LockCollectionQuota :exec
SELECT pg_advisory_xact_lock(hashtextextended('collection-limit:' || sqlc.arg(owner)::text, 0));

-- name: OccupiedCollectionSlots :one
SELECT count(*) FROM (
 SELECT c.uri FROM project_collections c WHERE c.owner_did=sqlc.arg(owner) AND raw_record IS NOT NULL
 UNION
 SELECT selected_uri COLLATE "C" FROM pds_commands cmd
 WHERE cmd.owner_did=sqlc.arg(owner) AND operation_kind='collection.create'
 AND operation_key<>sqlc.arg(operation_key) AND state IN ('accepted','ambiguous','dispatching')
 AND NOT EXISTS(SELECT FROM project_collections c WHERE c.uri=cmd.selected_uri)
) slots;

-- name: ReadCollectionRecords :many
SELECT uri, rkey, cid, raw_record, position FROM project_collections c
WHERE c.owner_did = sqlc.arg(owner_did) AND c.raw_record IS NOT NULL AND NOT appview_owner_is_terminal(c.owner_did) AND  NOT EXISTS(
  SELECT 1 FROM moderation_outputs mo
  WHERE mo.subject_type='collection' AND mo.subject_uri=c.uri AND mo.action='apply'
   AND mo.value IN ('hide','takedown','warn') AND NOT appview_owner_is_terminal(mo.source_did)
   AND (mo.expires_at IS NULL OR mo.expires_at>now())
   AND NOT EXISTS(SELECT 1 FROM moderation_outputs neg WHERE neg.subject_type=mo.subject_type
    AND neg.subject_uri=mo.subject_uri AND neg.source_did=mo.source_did AND neg.value=mo.value
    AND neg.action='negate' AND neg.indexed_at>mo.indexed_at AND (neg.expires_at IS NULL OR neg.expires_at>now()))
 )
 AND (sqlc.arg(member)::text='' OR EXISTS (
    SELECT FROM collection_items ci WHERE ci.collection_uri=c.uri AND ci.make_uri=sqlc.arg(member)
 ))
 AND (sqlc.arg(target)::text='' OR c.rkey=sqlc.arg(target))
 AND (sqlc.arg(after_uri)::text='' OR (c.position,c.uri)>(sqlc.arg(after_position)::bigint,sqlc.arg(after_uri)))
ORDER BY c.position,c.uri LIMIT 21;

-- name: QueuePublication :exec
INSERT INTO collection_publication_targets(owner_did,owner_generation,make_uri,target_key,operation_key)
VALUES($1,$2,$3,$4,$5)
ON CONFLICT(owner_did,owner_generation,make_uri,target_key) DO NOTHING;

-- name: ClaimPublication :one
UPDATE collection_publication_targets t
SET due_at=now()+interval '2 minutes', attempts=t.attempts+1
WHERE t.operation_key=(
 SELECT q.operation_key FROM collection_publication_targets q
 JOIN owner_lifecycles o ON o.owner_did=q.owner_did
  AND o.generation=q.owner_generation AND o.state='active'
 WHERE q.state='pending' AND q.due_at<=now()
 ORDER BY q.due_at LIMIT 1 FOR UPDATE OF q SKIP LOCKED
)
RETURNING t.owner_did,t.owner_generation,t.make_uri,t.target_key,t.operation_key,
 coalesce(t.expected_cid,'')::text AS expected,t.attempts;

-- name: FinishPublication :exec
UPDATE collection_publication_targets SET state=$2,due_at=now()+interval '10 seconds'
WHERE operation_key=$1 AND attempts=$3 AND state='pending';

-- name: BindPublicationRevision :execrows
UPDATE collection_publication_targets SET expected_cid=sqlc.arg(cid)::text
WHERE operation_key=sqlc.arg(operation_key) AND state='pending' AND expected_cid IS NULL;

-- name: PendingPublications :many
SELECT target_key,state FROM collection_publication_targets
WHERE owner_did=$1 AND owner_generation=$2 AND make_uri=$3
 AND state NOT IN ('complete','dismissed')
ORDER BY target_key;

-- name: ResolvePublication :execrows
UPDATE collection_publication_targets
SET state=CASE WHEN sqlc.arg(dismiss)::boolean THEN 'dismissed' ELSE 'pending' END,
 operation_key=CASE WHEN state='retry' THEN operation_key ELSE sqlc.arg(new_key)::uuid END,
 expected_cid=CASE WHEN state='retry' THEN expected_cid ELSE NULL END,
 attempts=0,due_at=now()
WHERE owner_did=sqlc.arg(owner_did) AND owner_generation=sqlc.arg(owner_generation)
 AND make_uri=sqlc.arg(make_uri) AND target_key=sqlc.arg(target_key)
 AND state IN ('full','missing','unavailable','retry');
