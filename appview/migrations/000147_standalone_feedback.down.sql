-- Standalone feedback has no account owner. Rollback refuses to discard submitted cases.
ALTER TABLE moderation_cases DROP CONSTRAINT moderation_cases_subject_type_check, DROP CONSTRAINT moderation_cases_subject_shape_check;
ALTER TABLE moderation_cases ADD CONSTRAINT moderation_cases_subject_type_check
 CHECK(subject_type IN ('post','account','event','profileLink'));
ALTER TABLE moderation_cases ADD CONSTRAINT moderation_cases_subject_shape_check  CHECK (
 (subject_type='account' AND subject_collection IS NULL AND subject_rkey IS NULL AND subject_uri IS NULL)
 OR (subject_type='post' AND subject_collection IS NOT NULL AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='event' AND subject_collection='social.craftsky.business.event' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='profileLink' AND subject_collection='app.bsky.actor.link' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
);
ALTER TABLE moderation_reports DROP CONSTRAINT moderation_reports_subject_type_check, DROP CONSTRAINT moderation_reports_subject_shape_check;
ALTER TABLE moderation_reports ADD CONSTRAINT moderation_reports_subject_type_check
 CHECK(subject_type IN ('post','account','event','profileLink'));
ALTER TABLE moderation_reports ADD CONSTRAINT moderation_reports_subject_shape_check  CHECK (
 (subject_type='account' AND subject_collection IS NULL AND subject_rkey IS NULL AND subject_uri IS NULL AND subject_cid_snapshot IS NULL)
 OR (subject_type='post' AND subject_collection IS NOT NULL AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL)
 OR (subject_type='event' AND subject_collection='social.craftsky.business.event' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL AND subject_cid_snapshot IS NOT NULL)
 OR (subject_type='profileLink' AND subject_collection='app.bsky.actor.link' AND subject_rkey IS NOT NULL AND subject_uri IS NOT NULL AND subject_cid_snapshot IS NOT NULL)
);
ALTER TABLE moderation_cases DROP CONSTRAINT moderation_cases_owner_did_check, ADD CONSTRAINT moderation_cases_owner_did_check CHECK (char_length(owner_did)>0);
ALTER TABLE moderation_reports DROP CONSTRAINT feedback_identity;
ALTER TABLE moderation_reports
    DROP CONSTRAINT moderation_reports_reason_type_check,
    ADD CONSTRAINT moderation_reports_reason_type_check CHECK (reason_type IN (
        'harassment', 'hate', 'spam', 'misleading', 'suspected_ai_generated',
        'adult_or_graphic', 'impersonation', 'off_topic', 'intellectual_property', 'other',
        'childSexualAbuse', 'childGrooming', 'childEndangerment',
        'nonConsensualIntimateImage', 'sexualContent', 'credibleThreat', 'violence',
        'selfHarm', 'stalking', 'privacyViolation', 'fraudScam',
        'misleadingCommercial', 'offTopic',
        'childSexualExploitation', 'grooming', 'childAbuseMaterial',
        'intimateImageAbuse', 'sexualExploitation', 'adultContent', 'graphicContent',
        'immediateDanger', 'terrorism', 'doxxing', 'blockEvasion', 'privacy',
        'fraud', 'scam', 'phishing', 'counterfeit', 'platformManipulation', 'suspectedAiGenerated'
    ));
