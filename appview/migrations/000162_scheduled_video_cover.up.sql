-- Only a cover checked against the staged bytes may be attached to a video.
ALTER TABLE scheduled_post_media ADD COLUMN valid_video_cover BOOLEAN NOT NULL DEFAULT false;
