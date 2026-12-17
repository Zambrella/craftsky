-- Each concept is an array with the requested expression first, followed
-- by its equivalents. Only a substituted concept is wrapped in {"correction": ...}.
CREATE OR REPLACE FUNCTION craftsky_search_score(fields text[], weights real[], english boolean, concepts jsonb)
RETURNS double precision LANGUAGE plpgsql IMMUTABLE PARALLEL SAFE AS $$
DECLARE
    concept jsonb;
    alternative text;
    literals jsonb;
    config regconfig;
    query tsquery;
    document tsvector;
    part text;
    best double precision;
    total double precision := 0;
    concept_credit double precision;
    expression_credit double precision;
    frequency double precision;
    i integer;
BEGIN
    IF jsonb_array_length(concepts) = 0 THEN RETURN NULL; END IF;
    FOR concept IN SELECT value FROM jsonb_array_elements(concepts) LOOP
        best := NULL;
        concept_credit := 1.0;
        literals := concept->'explicit';
        IF literals IS NOT NULL THEN
            IF concept ? 'allWords' THEN
                -- The independent words represent one concept. Average their
                -- scores so they cannot outrank a literal by word count alone.
                best := 0.8 * craftsky_search_score(fields, weights, english, concept->'allWords')
                    / jsonb_array_length(concept->'allWords');
            END IF;
            concept := concept->'alternatives';
        ELSIF jsonb_typeof(concept) = 'object' THEN
            concept_credit := 0.5;
            concept := concept->'correction';
        END IF;
        expression_credit := concept_credit;
        FOR alternative IN SELECT jsonb_array_elements_text(concept) LOOP
            IF literals ? alternative THEN expression_credit := 1.0; END IF;
            FOREACH config IN ARRAY CASE WHEN english AND strpos(alternative, ' ') = 0 THEN ARRAY['simple'::regconfig, 'english'::regconfig] ELSE ARRAY['simple'::regconfig] END LOOP
                query := phraseto_tsquery(config, alternative);
                IF numnode(query) = 0 THEN CONTINUE; END IF;
                FOR i IN 1..coalesce(array_length(fields, 1), 0) LOOP
                    IF fields[i] IS NULL OR fields[i] = '' THEN CONTINUE; END IF;
                    -- A unit separator marks list boundaries. Only phrase
                    -- alternatives need to inspect each value separately.
                    FOREACH part IN ARRAY CASE WHEN strpos(alternative, ' ') > 0
                        THEN string_to_array(fields[i], chr(31)) ELSE ARRAY[fields[i]] END LOOP
                        document := to_tsvector(config, part);
                        IF document @@ query THEN
                            -- A single occurrence scores 0.1. Repetition adds
                            -- progressively less and can never add 20% or more.
                            frequency := greatest(1, round(ts_rank_cd(document, query)::double precision * 10));
                            best := greatest(best, (0.1 + 0.02 * (1 - 1 / frequency)) * weights[i] * expression_credit);
                        END IF;
                    END LOOP;
                END LOOP;
            END LOOP;
            -- All further expressions are equally weighted synonyms.
            expression_credit := 0.8 * concept_credit;
        END LOOP;
        IF best IS NULL THEN RETURN NULL; END IF;
        total := total + best;
    END LOOP;
    RETURN total;
END;
$$;

DROP TEXT SEARCH CONFIGURATION craftsky_english_phrase;
DROP TEXT SEARCH DICTIONARY craftsky_english_phrase_stem;
