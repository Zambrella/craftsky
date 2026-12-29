-- A revision-only row survives a delete to fence late replay.
CREATE TABLE project_collections (
 uri text COLLATE "C" PRIMARY KEY,
 owner_did text NOT NULL,
 rkey text NOT NULL,
 source_revision text COLLATE "C" NOT NULL,
 cid text,
 raw_record jsonb,
 position bigint,
 CHECK ((raw_record IS NULL AND cid IS NULL AND position IS NULL)
     OR (raw_record IS NOT NULL AND cid IS NOT NULL AND position IS NOT NULL))
);
CREATE INDEX project_collections_profile ON project_collections(owner_did, position, uri) WHERE raw_record IS NOT NULL;

CREATE TABLE collection_items (
 collection_uri text COLLATE "C" REFERENCES project_collections(uri) ON DELETE CASCADE,
 ordinal integer NOT NULL CHECK (ordinal BETWEEN 0 AND 199),
 make_uri text NOT NULL,
 PRIMARY KEY (collection_uri, ordinal),
 UNIQUE (collection_uri, make_uri)
);
CREATE INDEX collection_items_by_make ON collection_items(make_uri, collection_uri);
CREATE INDEX project_collections_owner ON project_collections(owner_did,uri);
