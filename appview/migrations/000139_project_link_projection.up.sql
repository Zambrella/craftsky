ALTER TABLE craftsky_posts ADD COLUMN project_projection_ready BOOLEAN NOT NULL DEFAULT false;

CREATE INDEX craftsky_posts_project_projection_pending_idx
    ON craftsky_posts (uri) WHERE NOT project_projection_ready;

CREATE TABLE craftsky_project_link_edges (
    source_uri TEXT NOT NULL REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    target_uri TEXT NOT NULL,
    PRIMARY KEY (source_uri, target_uri)
);

CREATE INDEX craftsky_project_link_edges_target_idx
    ON craftsky_project_link_edges (target_uri, source_uri);
