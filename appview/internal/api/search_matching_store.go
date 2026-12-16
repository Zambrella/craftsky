package api

import (
	"context"
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/projectcatalog"
)

// Award one bonus per post, independent of tag repetition and aliases.
// Multiplying NULL preserves non-matches and the reliable/corrected tiers.
func exactTagFactorSQL(param string) string {
	return "CASE WHEN EXISTS (SELECT 1 FROM unnest(tags) tag WHERE lower(trim(tag)) = ANY(" + param + "::text[])) THEN 1.25 ELSE 1 END"
}

// Compiling the field and visibility expressions can dominate even short
// searches. Keep this setting local to the read on the pooled connection.
func (s *SearchStore) beginSearchNoJIT(ctx context.Context) (pgx.Tx, error) {
	tx, err := s.pool.BeginTx(ctx, pgx.TxOptions{AccessMode: pgx.ReadOnly})
	if err != nil {
		return nil, fmt.Errorf("begin search: %w", err)
	}
	if _, err := tx.Exec(ctx, "SET LOCAL jit = off"); err != nil {
		rollbackSearch(tx)
		return nil, fmt.Errorf("disable JIT for search: %w", err)
	}
	return tx, nil
}

func rollbackSearch(tx pgx.Tx) {
	// A cancelled request still needs to return the connection to the pool.
	cleanup, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = tx.Rollback(cleanup)
}

func (s *SearchStore) searchSubmittedByRelevance(ctx context.Context, viewer string, languages []string, req ProjectSearchRequest, project bool) ([]SearchPostRow, string, error) {
	if s == nil || s.pool == nil {
		return nil, "", fmt.Errorf("search store unavailable")
	}
	kind := relevanceCursorKindPosts
	from := `craftsky_posts p`
	scope := `p.is_project = false AND p.reply_root_uri IS NULL AND p.reply_parent_uri IS NULL`
	if project {
		kind = relevanceCursorKindProjects
		from = `craftsky_current_projects current_project JOIN craftsky_posts p ON p.uri=current_project.uri`
		scope = `pp.uri IS NOT NULL`
	}
	// Posts use empty filter arrays; project filters retain their existing semantics.
	scope += `
   AND (cardinality($8::text[]) = 0 OR lower(pp.common_craft_type) = ANY($8::text[]))
   AND ` + patternFilterSQL("$9", "false") + `
   AND ` + projectItemFilterSQL("$10", "projectType") + `
   AND (cardinality($11::text[]) = 0 OR EXISTS(SELECT 1 FROM unnest(pp.colors) v WHERE lower(v) = ANY($11)))
   AND (cardinality($12::text[]) = 0 OR EXISTS(SELECT 1 FROM unnest(pp.materials) v WHERE lower(v) = ANY($12)))
   AND (cardinality($13::text[]) = 0 OR EXISTS(SELECT 1 FROM unnest(pp.design_tags) v WHERE lower(v) = ANY($13)))
   AND (cardinality($14::text[]) = 0 OR EXISTS(SELECT 1 FROM unnest(pp.project_tags) v WHERE lower(v) = ANY($14)))`
	normalized := searchTSQuery(req.Query)
	cur, err := DecodeRelevanceSearchCursor(req.Cursor, kind, normalized)
	if err != nil {
		return nil, "", err
	}
	concepts, correctionWords, explicit := buildSearchMatchingPlan(req.Query)
	plan := marshalSearchConcepts(concepts, explicit, false)

	fields, weights := submittedSearchFieldSQL(project, "$18")
	corrections, _ := json.Marshal(correctionWords)
	dictionary, _ := json.Marshal(searchEquivalenceGroups)
	// Materialize the correction plans once for the per-row scoring join.
	tagParam := "$18"
	if project {
		tagParam = "$19"
	}
	q := `WITH eligible AS MATERIALIZED (
  SELECT p.*, ` + fields + ` AS search_fields, ` + weights + ` AS search_weights,
   EXISTS(SELECT 1 FROM unnest(p.langs) lang WHERE lower(split_part(lang,'-',1))='en') AS search_english
  FROM ` + from + `
  LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri
  WHERE ` + scope + relationshipTopLevelPredicate("$6") + postReadPredicate(ctx) + languageVisibilityPredicate("p", "$6", "$7") + `
 ), reliable AS MATERIALIZED (
  SELECT p.*,craftsky_search_score(search_fields,search_weights,search_english,$1::jsonb) AS reliable_score FROM eligible p
 ), ` + correctionPlansSQL("$1", "$16", "$17") + `, ranked AS (
  SELECT p.*,
   CASE WHEN reliable_score IS NOT NULL THEN 1 ELSE 0 END AS match_tier,
   coalesce(reliable_score, corrected.score) * ` + exactTagFactorSQL(tagParam) + ` AS relevance_score
  FROM reliable p
  LEFT JOIN LATERAL (
   SELECT max(craftsky_search_score(search_fields,search_weights,search_english,plan)) AS score
   FROM correction_plans WHERE reliable_score IS NULL
  ) corrected ON true
 )
 SELECT ` + postSelectColumns + `,relevance_score,match_tier
 FROM ranked p LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri LEFT JOIN bluesky_profiles bp ON bp.did=p.did
 WHERE relevance_score IS NOT NULL AND ($15::integer IS NULL OR (match_tier,relevance_score,LEAST(p.created_at,p.indexed_at,p.profile_sort_at),p.uri)<($15::integer,$3::double precision,$4::timestamptz,$5::text))
 ORDER BY match_tier DESC,relevance_score DESC,LEAST(p.created_at,p.indexed_at,p.profile_sort_at) DESC,p.uri DESC LIMIT $2`

	args := []any{plan, req.Limit + 1, cur.ScorePtr(), cur.CreatedAtPtr(), cur.URIPtr(), viewer, languages}
	for _, key := range []string{"craftType", "patternDifficulty", "projectType", "color", "material", "designTag", "projectTag"} {
		args = append(args, projectFilterValues(req, key))
	}
	args = append(args, cur.TierPtr(), corrections, dictionary)
	if project {
		args = append(args, projectcatalog.SearchTermsJSON)
	}

	args = append(args, strings.Fields(normalized))
	query := s.pool.Query
	if !project {
		tx, err := s.beginSearchNoJIT(ctx)
		if err != nil {
			return nil, "", err
		}
		defer rollbackSearch(tx)
		query = tx.Query
	}
	rows, err := query(ctx, q, args...)
	if err != nil {
		return nil, "", fmt.Errorf("submitted search: %w", err)
	}
	defer rows.Close()
	out := make([]SearchPostRow, 0, req.Limit)
	tiers := make([]int, 0, req.Limit)
	for rows.Next() {
		var tier int
		row, err := scanPostRowWithScoreAndTier(rows, &tier)
		if err != nil {
			return nil, "", err
		}
		out = append(out, row)
		tiers = append(tiers, tier)
	}
	if err := rows.Err(); err != nil {
		return nil, "", err
	}
	if len(out) <= req.Limit {
		return out, "", nil
	}
	out = out[:req.Limit]
	last := out[len(out)-1]
	next, err := encodeTieredRelevanceSearchCursor(kind, normalized, tiers[req.Limit-1], last.Score, last.Post.SortAt(), last.Post.URI)
	return out, next, err
}

// correctionPlansSQL uses only eligible rows, and bounds alternatives per
// concept before scoring. Mark only the corrected concept so that the other
// search terms retain their full weights. Keep the replacement first in its
// equivalence group, just like the typed word in a reliable plan.
func correctionPlansSQL(plan, corrections, dictionary string) string {
	return fmt.Sprintf(`words AS (
  SELECT value AS correction,
    %[1]s::jsonb -> (value->>'concept')::int -> 'allWords' AS all_words
  FROM jsonb_array_elements(%[2]s::jsonb)
 ), vocabulary AS (
  SELECT DISTINCT correction, word COLLATE "C" AS word, edited_words
  FROM words CROSS JOIN eligible p
  CROSS JOIN LATERAL unnest(tsvector_to_array(to_tsvector('simple',array_to_string(p.search_fields,' ')))) word
  -- Only the typed All expression can supply independent words. A
  -- single-word synonym in the same group must not edit that expression.
  CROSS JOIN LATERAL (SELECT CASE WHEN all_words -> (correction->>'position')::int ->> 0 = correction->>'word'
    THEN jsonb_set(all_words, ARRAY[correction->>'position'], jsonb_build_array(word)) END AS edited_words) edited
  WHERE (jsonb_array_length(%[1]s::jsonb)=1 OR craftsky_search_score(search_fields,search_weights,search_english,%[1]s::jsonb - (correction->>'concept')::int) IS NOT NULL)
    AND craftsky_search_one_edit(correction->>'word',word)
    AND (craftsky_search_score(search_fields,search_weights,search_english,
      jsonb_build_array(jsonb_build_array(concat_ws(' ',nullif(correction->>'before',''),word,nullif(correction->>'after',''))))) IS NOT NULL
      OR (edited_words IS NOT NULL AND craftsky_search_score(search_fields,search_weights,search_english,edited_words) IS NOT NULL))
 ), bounded AS (
  SELECT *,row_number() OVER (PARTITION BY correction ORDER BY word COLLATE "C") AS candidate_number FROM vocabulary
 ), replacements AS (
  SELECT correction,edited_words,concat_ws(' ',nullif(correction->>'before',''),word,nullif(correction->>'after','')) AS replacement
  FROM bounded WHERE candidate_number<=8
 ), correction_plans AS MATERIALIZED (
  SELECT jsonb_set(%[1]s::jsonb,ARRAY[correction->>'concept'],
   jsonb_build_object('correction', jsonb_build_array(replacement) ||
    coalesce((SELECT value - replacement FROM jsonb_array_elements(%[3]s::jsonb) groups WHERE value ? replacement LIMIT 1),'[]'::jsonb)) ||
    CASE WHEN edited_words IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('allWords',edited_words) END) AS plan
  FROM replacements
 )`, plan, corrections, dictionary)
}
