-- Fail safely if advanced history exists. Never delete private history on downgrade.
ALTER TABLE craftsky_recent_searches
    DROP CONSTRAINT craftsky_recent_searches_search_type_check,
    ADD CONSTRAINT craftsky_recent_searches_search_type_check
        CHECK (search_type IN ('query', 'hashtag', 'profile', 'post', 'project'));
