ALTER TABLE scheduled_post_media DROP CONSTRAINT scheduled_post_media_attachment_check,
 ADD CONSTRAINT scheduled_post_media_attachment_check CHECK (
 (schedule_id IS NULL AND ordinal IS NULL) OR
 (schedule_id IS NOT NULL AND ordinal IS NOT NULL AND ordinal BETWEEN 0 AND 3));
ALTER TABLE scheduled_posts DROP COLUMN video_job_id, DROP COLUMN video_poll_pending, DROP COLUMN video_uploaded;
