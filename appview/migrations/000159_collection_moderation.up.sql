-- Retain all reports. A rollback with collection subjects must fail.
ALTER TABLE moderation_cases DROP CONSTRAINT moderation_cases_subject_type_check, DROP CONSTRAINT moderation_cases_subject_shape_check;
ALTER TABLE moderation_cases ADD CONSTRAINT moderation_cases_subject_type_check
 CHECK(subject_type IN ('post','account','event','profileLink','collection','feedback'));
ALTER TABLE moderation_cases ADD CONSTRAINT moderation_cases_subject_shape_check  CHECK (
 (subject_type IN ('account','feedback') AND subject_collection IS NULL AND subject_rkey IS NULL AND subject_uri IS NULL)
 OR (subject_type='post' AND subject_collection IS NOT NULL AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='event' AND subject_collection='social.craftsky.business.event' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='profileLink' AND subject_collection='app.bsky.actor.link' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='collection' AND subject_collection='social.craftsky.project.collection' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
);
ALTER TABLE moderation_reports DROP CONSTRAINT moderation_reports_subject_type_check, DROP CONSTRAINT moderation_reports_subject_shape_check;
ALTER TABLE moderation_reports ADD CONSTRAINT moderation_reports_subject_type_check
 CHECK(subject_type IN ('post','account','event','profileLink','collection','feedback'));
ALTER TABLE moderation_reports ADD CONSTRAINT moderation_reports_subject_shape_check  CHECK (
 (subject_type IN ('account','feedback') AND subject_collection IS NULL AND subject_rkey IS NULL AND subject_uri IS NULL AND subject_cid_snapshot IS NULL)
 OR (subject_type='post' AND subject_collection IS NOT NULL AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='event' AND subject_collection='social.craftsky.business.event' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL AND subject_cid_snapshot IS NOT NULL)
 OR (subject_type='profileLink' AND subject_collection='app.bsky.actor.link' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL AND subject_cid_snapshot IS NOT NULL)
 OR (subject_type='collection' AND subject_collection='social.craftsky.project.collection' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL AND subject_cid_snapshot IS NOT NULL)
);
ALTER TABLE moderation_outputs DROP CONSTRAINT moderation_outputs_subject_type_check, DROP CONSTRAINT moderation_outputs_subject_shape_check;
ALTER TABLE moderation_outputs ADD CONSTRAINT moderation_outputs_subject_type_check
 CHECK(subject_type IN ('post','account','event','profileLink','collection'));
ALTER TABLE moderation_outputs ADD CONSTRAINT moderation_outputs_subject_shape_check CHECK (
 (subject_type='account' AND subject_collection IS NULL AND subject_rkey IS NULL AND subject_uri IS NULL)
 OR (subject_type='post' AND subject_collection IS NOT NULL AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='event' AND subject_collection='social.craftsky.business.event' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='profileLink' AND subject_collection='app.bsky.actor.link' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='collection' AND subject_collection='social.craftsky.project.collection' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
);
