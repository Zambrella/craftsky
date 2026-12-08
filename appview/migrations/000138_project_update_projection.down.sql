DROP VIEW craftsky_current_projects;
DROP VIEW craftsky_project_memberships;

DROP INDEX craftsky_project_posts_declared_make_idx;
ALTER TABLE craftsky_project_posts DROP COLUMN declared_previous_uri, DROP COLUMN declared_make_uri;
ALTER TABLE craftsky_posts DROP COLUMN publication_order;
