WITH restored AS (
    UPDATE craftsky_posts post
    SET project_craft_type = btrim(project.raw_project #>> '{common,craftType}')
    FROM craftsky_project_posts project
    WHERE post.uri = project.uri
      AND project.details_type = 'social.craftsky.project.embroidery#details'
      AND project.common_craft_type = 'social.craftsky.feed.defs#crossStitch'
    RETURNING post.uri, post.project_craft_type
)
UPDATE craftsky_project_posts project
SET common_craft_type = restored.project_craft_type
FROM restored
WHERE project.uri = restored.uri;

DROP INDEX craftsky_cross_stitch_pending_idx;
ALTER TABLE craftsky_project_posts DROP COLUMN cross_stitch_projected_at;
