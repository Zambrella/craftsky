-- Private, generation-scoped work survives deletion of the schedule itself.
CREATE TABLE collection_publication_targets (
 owner_did text NOT NULL,
 owner_generation bigint NOT NULL,
 make_uri text NOT NULL,
 target_key text NOT NULL,
 operation_key uuid NOT NULL UNIQUE,
 expected_cid text,
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','retry','full','missing','unavailable','complete','dismissed')),
 attempts integer NOT NULL DEFAULT 0,
 due_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(owner_did,owner_generation,make_uri,target_key)
);
CREATE INDEX collection_publication_due ON collection_publication_targets(due_at) WHERE state='pending';
CREATE INDEX collection_targets_owner ON collection_publication_targets(owner_did,operation_key);
