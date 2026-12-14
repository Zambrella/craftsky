-- Older AppView binaries still update indexed_at without updating the
-- Cross-stitch marker. Their inserts and edits remain eligible for backfill.
ALTER TABLE craftsky_project_posts ADD COLUMN cross_stitch_projected_at TIMESTAMPTZ;

CREATE INDEX craftsky_cross_stitch_pending_idx ON craftsky_project_posts (uri)
WHERE details_type = 'social.craftsky.project.embroidery#details'
  AND cross_stitch_projected_at IS DISTINCT FROM indexed_at;
