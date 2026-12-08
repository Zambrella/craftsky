ALTER TABLE craftsky_posts ADD COLUMN publication_order BIGINT;

ALTER TABLE craftsky_project_posts
    ADD COLUMN declared_make_uri TEXT,
    ADD COLUMN declared_previous_uri TEXT;

CREATE INDEX craftsky_project_posts_declared_make_idx
    ON craftsky_project_posts (declared_make_uri)
    WHERE declared_make_uri IS NOT NULL;

CREATE VIEW craftsky_project_memberships AS
SELECT p.uri, p.did, p.publication_order,
       CASE
           WHEN root_post.uri IS NOT NULL
                AND (NOT root_post.is_project OR root_project.declared_make_uri IS NOT NULL)
               THEN p.uri
           ELSE COALESCE(project.declared_make_uri, p.uri)
       END AS make_uri,
       project.declared_previous_uri,
       p.reply_root_uri IS NULL AND p.reply_parent_uri IS NULL AND p.quote_uri IS NULL AS top_level
FROM craftsky_posts p
LEFT JOIN craftsky_project_posts project ON project.uri = p.uri
LEFT JOIN craftsky_posts root_post ON root_post.uri = project.declared_make_uri
LEFT JOIN craftsky_project_posts root_project ON root_project.uri = root_post.uri
WHERE p.is_project;

CREATE VIEW craftsky_current_projects AS
SELECT DISTINCT ON (did, make_uri) did, make_uri, uri, publication_order
FROM craftsky_project_memberships
WHERE top_level
ORDER BY did, make_uri, publication_order DESC NULLS LAST, uri COLLATE "C" DESC;
