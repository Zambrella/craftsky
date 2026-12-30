ALTER TABLE scheduled_post_media DROP CONSTRAINT scheduled_post_media_attachment_check,
 ADD CONSTRAINT scheduled_post_media_attachment_check CHECK (
 (schedule_id IS NULL AND ordinal IS NULL) OR
 (schedule_id IS NOT NULL AND ordinal IS NOT NULL AND ordinal BETWEEN 0 AND 50));
ALTER TABLE scheduled_posts
    ADD COLUMN video_job_id uuid,
    ADD COLUMN video_poll_pending boolean NOT NULL DEFAULT false,
    ADD COLUMN video_uploaded boolean NOT NULL DEFAULT false;
