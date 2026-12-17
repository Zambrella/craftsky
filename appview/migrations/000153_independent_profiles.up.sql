ALTER TABLE craftsky_profiles ADD COLUMN identity_record jsonb NOT NULL DEFAULT '{}';

-- Select one whole identity. A missing independent field must stay empty.
CREATE VIEW effective_profiles AS
SELECT coalesce(c.did,b.did) AS did, b.guest_visibility_hidden, b.record_cid,
       b.record_cid AS bluesky_cid, c.identity_record->'syncBluesky' AS sync_bluesky,
       CASE WHEN local_only THEN identity_record->>'displayName' ELSE b.display_name END AS display_name,
       CASE WHEN local_only THEN identity_record->>'description' ELSE b.description END AS description,
       CASE WHEN local_only THEN identity_record->>'pronouns' ELSE coalesce(nullif(identity_record->>'pronouns',''),b.pronouns) END AS pronouns,
       CASE WHEN local_only THEN media#>>'{avatar,ref,$link}' ELSE b.avatar_cid END AS avatar_cid,
       CASE WHEN local_only THEN media#>>'{avatar,mimeType}' ELSE b.avatar_mime END AS avatar_mime,
       CASE WHEN local_only THEN media#>>'{banner,ref,$link}' ELSE b.banner_cid END AS banner_cid,
       CASE WHEN local_only THEN media#>>'{banner,mimeType}' ELSE b.banner_mime END AS banner_mime
FROM craftsky_profiles c FULL JOIN bluesky_profiles b USING (did)
LEFT JOIN image_subject_states s ON s.subject_uri='at://'||c.did||'/social.craftsky.actor.profile/self'
CROSS JOIN LATERAL (SELECT c.identity_record->'syncBluesky'='false'::jsonb AS local_only,
  CASE WHEN s.visibility_state='clear' AND s.source_cid=c.record_cid THEN c.identity_record END AS media) f;
