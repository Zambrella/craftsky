-- Leave the previous scorer available while the old AppView is serving
-- during pre-deploy. New searches pass only ordinary words.
CREATE FUNCTION craftsky_search_words(fields text[], weights real[], english boolean, terms text[], match_any boolean)
RETURNS double precision LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $$
DECLARE
    term text;
    config regconfig;
    query tsquery;
    document tsvector;
    best double precision;
    total double precision := 0;
    frequency double precision;
    i integer;
BEGIN
    FOREACH term IN ARRAY terms LOOP
        best := NULL;
        FOREACH config IN ARRAY CASE WHEN english THEN ARRAY['simple'::regconfig, 'english'::regconfig] ELSE ARRAY['simple'::regconfig] END LOOP
            query := plainto_tsquery(config, term);
            IF numnode(query) = 0 THEN CONTINUE; END IF;
            FOR i IN 1..cardinality(fields) LOOP
                IF fields[i] IS NULL OR fields[i] = '' THEN CONTINUE; END IF;
                document := to_tsvector(config, fields[i]);
                IF document @@ query THEN
                    -- Repetition adds less than 20% to a single occurrence.
                    frequency := greatest(1, round(ts_rank_cd(document, query)::double precision * 10));
                    best := greatest(best, (0.1 + 0.02 * (1 - 1 / frequency)) * weights[i]);
                END IF;
            END LOOP;
        END LOOP;
        IF best IS NULL AND NOT match_any THEN RETURN NULL; END IF;
        total := total + coalesce(best, 0);
    END LOOP;
    RETURN nullif(total, 0);
END;
$$;
