package api

import (
	"context"
	"fmt"
	"strings"
	"time"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/projectcatalog"
)

func (s *SearchStore) SearchProjects(ctx context.Context, req ProjectSearchRequest, now time.Time) ([]SearchPostRow, string, error) {
	viewerDID, _ := middleware.GetDID(ctx)
	return s.SearchProjectsWithLanguages(ctx, viewerDID.String(), []string{}, req, now)
}

func (s *SearchStore) SearchProjectsWithLanguages(
	ctx context.Context,
	viewerDID string,
	contentLanguages []string,
	req ProjectSearchRequest,
	now time.Time,
) ([]SearchPostRow, string, error) {
	if contentLanguages == nil {
		contentLanguages = []string{}
	}
	var rows []SearchPostRow
	var cursor string
	err := s.observeDB(ctx, "search.projects", "/v1/search/projects", func(ctx context.Context) error {
		var err error
		if req.Advanced != nil {
			if viewerDID == "" && req.Advanced.Author != "" {
				return ErrSearchValidation
			}
			scope := publicCursorScope("advanced", []any{req.Advanced, viewerDID, contentLanguages, req.Advanced.fromInstant, req.Advanced.untilInstant, projectcatalog.Current.Version, submittedSearchVersion})
			if req.Cursor != "" {
				payload, e := envelope.DecodeCursor(req.Cursor)
				inner, _ := payload["cursor"].(string)
				stamp, _ := payload["at"].(string)
				anchor, parseErr := time.Parse(time.RFC3339Nano, stamp)
				if e != nil || parseErr != nil || payload["scope"] != scope || inner == "" || anchor.After(now.Add(time.Minute)) {
					return envelope.ErrInvalidCursor
				}
				req.Cursor = inner
				now = anchor
			}
			rows, cursor, err = s.searchProjectsObserved(ctx, viewerDID, contentLanguages, req, now)
			if err == nil && cursor != "" {
				cursor, err = envelope.EncodeCursor(map[string]any{"at": now.UTC().Format(time.RFC3339Nano), "cursor": cursor, "scope": scope})
			}
			return err
		}
		rows, cursor, err = s.searchProjectsObserved(ctx, viewerDID, contentLanguages, req, now)
		return err
	})
	return rows, cursor, err
}

func (s *SearchStore) searchProjectsObserved(
	ctx context.Context,
	viewerDID string,
	contentLanguages []string,
	req ProjectSearchRequest,
	now time.Time,
) ([]SearchPostRow, string, error) {
	if strings.TrimSpace(req.Query) != "" {
		return s.searchProjectsByRelevance(ctx, viewerDID, contentLanguages, req)
	}
	if s == nil || s.pool == nil {
		return nil, "", fmt.Errorf("search store unavailable")
	}
	if now.IsZero() {
		now = time.Now().UTC()
	}
	// Text queries use searchProjectsByRelevance above. Keep the common
	// filter arguments fixed and append only the active sort's cursor keys.
	args := []any{req.Limit + 1,
		projectFilterValues(req, "craftType"), projectFilterValues(req, "status"), projectFilterValues(req, "patternDifficulty"),
		projectFilterValues(req, "projectType"), projectFilterValues(req, "projectSubtype"), projectFilterValues(req, "color"),
		projectFilterValues(req, "designTag"), projectFilterValues(req, "yarnWeight"), projectFilterValues(req, "piecingTechnique"),
		projectFilterValues(req, "quiltingMethod"), req.SelfDrafted, viewerDID, contentLanguages,
		projectFilterValues(req, "knittingMethod"), projectFilterValues(req, "feltingMethod"),
	}
	const relationshipParam, languagesParam = "$13", "$14"
	sortTime := "LEAST(p.created_at, p.indexed_at, p.profile_sort_at)"
	if req.Advanced != nil {
		sortTime = "p.created_at"
	}
	var rankedAt time.Time
	var cursorWhere, orderBy string
	// buildSearchPostResponses fetches engagement for the returned page.
	// Only Popular needs counts before pagination to determine the order.
	scoreColumn := "0::double precision"
	var popularityProjection, popularityJoins string
	switch req.Sort {
	case "relevant":
		cur, err := DecodeRelevanceSearchCursor(req.Cursor, "advanced", "")
		if err != nil {
			return nil, "", err
		}
		args = append(args, cur.ScorePtr(), cur.CreatedAtPtr(), cur.URIPtr())
		cursorWhere = `AND ($17::double precision IS NULL OR (relevance,` + sortTime + `,p.uri) < ($17::double precision,$18::timestamptz,$19::text))`
		scoreColumn = "relevance"
		orderBy = `ORDER BY relevance DESC, ` + sortTime + ` DESC, p.uri DESC`
	case SearchSortPopular:
		cur, err := DecodePopularityCursor(req.Cursor)
		if err != nil {
			return nil, "", err
		}
		rankedAt = now
		if !cur.RankedAt.IsZero() {
			rankedAt = cur.RankedAt
		}
		args = append(args, rankedAt, cur.ScorePtr(), cur.CreatedAtPtr(), cur.URIPtr())
		cursorWhere = `AND ($18::double precision IS NULL OR (popularity_score, ` + sortTime + `, p.uri) < ($18::double precision, $19::timestamptz, $20::text))`
		scoreColumn = "popularity_score"
		orderBy = `ORDER BY popularity_score DESC, ` + sortTime + ` DESC, p.uri DESC`
		popularityProjection = projectPopularityProjection
		popularityJoins = projectPopularityJoins
	default:
		curCreatedAt, curURI, err := DecodeChronologicalSearchCursor(req.Cursor)
		if err != nil {
			return nil, "", err
		}
		args = append(args, curCreatedAt, curURI)
		direction, seek := " DESC", " < "
		if req.Sort == "oldest" {
			direction, seek = " ASC", " > "
		}
		cursorWhere = `AND ($17::timestamptz IS NULL OR (` + sortTime + `, p.uri)` + seek + `($17::timestamptz, $18::text))`
		orderBy = `ORDER BY ` + sortTime + direction + `, p.uri` + direction
	}
	detailFilters := projectDetailFilterSQL(req.Filters, &args)
	var itemFilter string
	if items := req.Filters["projectItem"]; len(items) > 0 {
		typeParam := fmt.Sprintf("$%d", len(args)+1)
		subtypeParam := fmt.Sprintf("$%d", len(args)+2)
		args = append(args, projectcatalog.BrowseItemIDs("projectType", items), projectcatalog.BrowseItemIDs("projectSubtype", items))
		itemFilter = " AND (" + projectItemFilterSQL(typeParam, "projectType") + " OR " + projectItemFilterSQL(subtypeParam, "projectSubtype") + ")"
	}
	craftMatch := "lower(pp.common_craft_type) = ANY($2::text[])"
	source := `craftsky_current_projects current_project
 JOIN craftsky_posts p ON p.uri = current_project.uri
 JOIN craftsky_project_posts pp ON pp.uri = p.uri`
	var extra, projection string
	matching := " FROM eligible"
	if a := req.Advanced; a != nil {
		source = `craftsky_posts p LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri`
		craftMatch = `CASE WHEN p.is_project THEN ` + projectCraftValuesSQL + ` && $2::text[] ELSE EXISTS (
 SELECT 1 FROM jsonb_array_elements(` + guardedArraySQL("p.record->'crafts'") + `) craft
 WHERE lower(craft->>'craftType')=ANY($2::text[])) END`
		// The item and craft-specific detail columns describe only the primary
		// project. An additional craft has no detail record of its own.
		for _, key := range []string{"projectItem", "crochetMethod", "knittingMethod", "embroideryMethod", "embroideryStyle", "loomType", "feltingMethod"} {
			if len(req.Filters[key]) > 0 {
				craftMatch = "lower(pp.common_craft_type) = ANY($2::text[])"
				break
			}
		}
		extra, projection, matching = a.sql(&args, relationshipParam, now, req.Sort)
	}
	q := `
  WITH eligible AS (
		SELECT p.*` + popularityProjection + projection + `
		FROM ` + source + popularityJoins + `
		WHERE (cardinality($2::text[]) = 0 OR ` + craftMatch + `)
		  AND (cardinality($3::text[]) = 0 OR lower(coalesce(pp.common_status, '')) = ANY($3::text[]))
		  AND ` + patternFilterSQL("$4", "$12") + `
		  AND ` + projectItemFilterSQL("$5", "projectType") + `
		  AND ` + projectItemFilterSQL("$6", "projectSubtype") + itemFilter + `
		  AND (cardinality($7::text[]) = 0 OR EXISTS (SELECT 1 FROM unnest(coalesce(pp.colors, '{}')) AS v WHERE lower(v) = ANY($7::text[])))
		  AND (cardinality($8::text[]) = 0 OR EXISTS (SELECT 1 FROM unnest(coalesce(pp.design_tags, '{}')) AS v WHERE lower(v) = ANY($8::text[])))
		  AND (cardinality($9::text[]) = 0 OR lower(coalesce(pp.knitting_yarn_weight, '')) = ANY($9::text[]) OR lower(coalesce(pp.crochet_yarn_weight, '')) = ANY($9::text[]))
		  AND (cardinality($10::text[]) = 0 OR lower(coalesce(pp.quilting_piecing_technique, '')) = ANY($10::text[]))
		  AND (cardinality($11::text[]) = 0 OR lower(coalesce(pp.quilting_quilting_method, '')) = ANY($11::text[]))
		  AND (cardinality($15::text[]) = 0 OR ` + methodsArrayFilterSQL(knittingMethodsArraySQL, "knitting", "$15") + `)
		  AND (cardinality($16::text[]) = 0 OR ` + methodsArrayFilterSQL(feltingMethodsArraySQL, "felting", "$16") + `)` + detailFilters + extra + `
		` + relationshipTopLevelPredicate(relationshipParam) + `
		` + postReadPredicate(ctx) + `
		` + languageVisibilityPredicate("p", relationshipParam, languagesParam) + `
		), candidate AS (SELECT * ` + matching + `)
		SELECT ` + postSelectColumns + `, ` + scoreColumn + `
		FROM candidate p
		LEFT JOIN craftsky_project_posts pp ON pp.uri = p.uri
		LEFT JOIN effective_profiles bp ON bp.did = p.did
		WHERE true ` + cursorWhere + `
		` + orderBy + `
		LIMIT $1`
	query := s.pool.Query
	// Guest visibility checks also expand into expensive expressions. Avoid
	// compiling the plan on every anonymous page, as for advanced search.
	if req.Advanced != nil || viewerDID == "" {
		tx, err := s.beginSearchNoJIT(ctx)
		if err != nil {
			return nil, "", err
		}
		defer rollbackSearch(tx)
		query = tx.Query
	}
	rows, err := query(ctx, q, args...)
	if err != nil {
		return nil, "", observability.WrapError("execute project search", err)
	}
	defer rows.Close()
	out := make([]SearchPostRow, 0, req.Limit)
	for rows.Next() {
		row, scanErr := scanPostRowWithExtraScore(rows)
		if scanErr != nil {
			return nil, "", observability.WrapError("decode project search row", scanErr)
		}
		out = append(out, row)
	}
	if err := rows.Err(); err != nil {
		return nil, "", observability.WrapError("read project search rows", err)
	}
	if len(out) <= req.Limit {
		return out, "", nil
	}
	out = out[:req.Limit]
	last := out[len(out)-1]
	cursorTime := last.Post.SortAt()
	if req.Advanced != nil {
		cursorTime = last.Post.CreatedAt
	}
	if req.Sort == "relevant" {
		next, err := EncodeRelevanceSearchCursor("advanced", "", last.Score, cursorTime, last.Post.URI)
		return out, next, err
	}
	if req.Sort == SearchSortPopular {
		next, err := EncodePopularityCursor(rankedAt, last.Score, cursorTime, last.Post.URI)
		return out, next, err
	}
	next, err := EncodeChronologicalSearchCursor(cursorTime, last.Post.URI)
	return out, next, err
}

const projectPopularityProjection = `,
			(COALESCE(i.like_count, 0) + (2 * COALESCE(re.reply_count, 0)) + (3 * COALESCE(i.repost_count, 0))) /
				pow(1 + greatest(extract(epoch from ($17::timestamptz - LEAST(p.created_at, p.indexed_at, p.profile_sort_at))) / 3600, 0) / 72, 1.5) AS popularity_score`

const projectPopularityJoins = `
		LEFT JOIN (
			SELECT subject_uri,
				count(*) FILTER (WHERE kind='like') AS like_count,
				count(*) FILTER (WHERE kind='repost') AS repost_count
			FROM pds_set_aggregates
			WHERE kind IN ('like','repost') AND NOT appview_owner_is_terminal(actor_did)
			GROUP BY subject_uri
		) i ON i.subject_uri = p.uri
		LEFT JOIN (
			SELECT reply_root_uri AS subject_uri, count(*) AS reply_count
			FROM craftsky_posts rp
			WHERE rp.reply_root_uri IS NOT NULL
			  AND NOT appview_owner_is_terminal(rp.did)
			  AND NOT EXISTS (
				SELECT 1 FROM moderation_outputs mo
				WHERE mo.action = 'apply'
				  AND NOT appview_owner_is_terminal(mo.source_did)
				  AND mo.value IN ('hide', 'takedown')
				  AND (mo.expires_at IS NULL OR mo.expires_at > now())
				  AND ((mo.subject_type = 'post' AND mo.subject_uri = rp.uri) OR (mo.subject_type = 'account' AND mo.subject_did = rp.did))
			  )
			GROUP BY reply_root_uri
		) re ON re.subject_uri = p.uri`

func (s *SearchStore) searchProjectsByRelevance(
	ctx context.Context,
	viewerDID string,
	contentLanguages []string,
	req ProjectSearchRequest,
) ([]SearchPostRow, string, error) {
	return s.searchSubmittedByRelevance(ctx, viewerDID, contentLanguages, req, true)
}

func projectFilterValues(req ProjectSearchRequest, key string) []string {
	if req.Filters == nil || req.Filters[key] == nil {
		return []string{}
	}
	if key == "craftType" {
		crafts, err := CanonicalCraftTypes(req.Filters[key], false)
		if err == nil {
			for i := range crafts {
				crafts[i] = strings.ToLower(crafts[i])
			}
			return crafts
		}
	}
	if key == "projectType" || key == "projectSubtype" {
		return projectcatalog.BrowseItemIDs(key, req.Filters[key])
	}
	return req.Filters[key]
}
