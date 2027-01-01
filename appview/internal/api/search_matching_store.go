package api

import (
	"context"

	"fmt"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/projectcatalog"
)

// Award one bonus per post, independent of tag repetition.
func exactTagFactorSQL(param string) string {
	return "CASE WHEN EXISTS (SELECT 1 FROM unnest(tags) tag WHERE lower(trim(tag)) = ANY(" + param + "::text[])) THEN 1.25 ELSE 1 END"
}

// Compiling the field and visibility expressions can dominate even short
// searches. Keep this setting local to the read on the pooled connection.
func (s *SearchStore) beginSearchNoJIT(ctx context.Context) (pgx.Tx, error) {
	tx, err := s.pool.BeginTx(ctx, pgx.TxOptions{AccessMode: pgx.ReadOnly})
	if err != nil {
		return nil, observability.WrapError("begin search transaction", err)
	}
	if _, err := tx.Exec(ctx, "SET LOCAL jit = off"); err != nil {
		rollbackSearch(tx)
		return nil, observability.WrapError("configure search transaction", err)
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
	terms := searchWords(req.Query, true)
	fields, weights := submittedSearchFieldSQL(project, "$15")
	tagParam := "$15"
	if project {
		tagParam = "$16"
	}
	// OFFSET 0 keeps PostgreSQL from scoring matches again for ordering.
	q := `WITH ranked AS (
  SELECT p.*,craftsky_search_words(` + fields + `,` + weights + `,
   EXISTS(SELECT 1 FROM unnest(p.langs) lang WHERE lower(split_part(lang,'-',1))='en'),$1::text[],false) * ` + exactTagFactorSQL(tagParam) + ` AS relevance_score
  FROM ` + from + `
  LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri
  WHERE ` + scope + relationshipTopLevelPredicate("$6") + postReadPredicate(ctx) + languageVisibilityPredicate("p", "$6", "$7") + `
  OFFSET 0
 )
 SELECT ` + postSelectColumns + `,relevance_score
 FROM ranked p LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri LEFT JOIN effective_profiles bp ON bp.did=p.did
 WHERE relevance_score IS NOT NULL AND ($3::double precision IS NULL OR (relevance_score,LEAST(p.created_at,p.indexed_at,p.profile_sort_at),p.uri)<($3::double precision,$4::timestamptz,$5::text))
 ORDER BY relevance_score DESC,LEAST(p.created_at,p.indexed_at,p.profile_sort_at) DESC,p.uri DESC LIMIT $2`

	args := []any{terms, req.Limit + 1, cur.ScorePtr(), cur.CreatedAtPtr(), cur.URIPtr(), viewer, languages}
	for _, key := range []string{"craftType", "patternDifficulty", "projectType", "color", "material", "designTag", "projectTag"} {
		args = append(args, projectFilterValues(req, key))
	}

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
	for rows.Next() {
		row, err := scanPostRowWithExtraScore(rows)
		if err != nil {
			return nil, "", err
		}
		out = append(out, row)
	}
	if err := rows.Err(); err != nil {
		return nil, "", err
	}
	if len(out) <= req.Limit {
		return out, "", nil
	}
	out = out[:req.Limit]
	last := out[len(out)-1]
	next, err := EncodeRelevanceSearchCursor(kind, normalized, last.Score, last.Post.SortAt(), last.Post.URI)
	return out, next, err
}
