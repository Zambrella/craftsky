package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/projectcatalog"
)

type ProjectTarget struct {
	Choices     []CollectionImage `json:"choices,omitempty"`
	PostRef     *PostAddress      `json:"postRef"`
	MakeURI     syntax.ATURI      `json:"makeUri"`
	DisplayName string            `json:"displayName"`
	CraftType   string            `json:"craftType"`
	Status      *string           `json:"status,omitempty"`
	Thumbnail   *PostImageView    `json:"thumbnail,omitempty"`
	PublishedAt time.Time         `json:"publishedAt"`
	Post        *PostResponse     `json:"post,omitempty"`
}

var projectCraftLabels = func() json.RawMessage {
	labels := map[string]string{}
	for _, entry := range projectcatalog.PrimaryCrafts() {
		if label := entry.Labels["en"]; label != "" {
			labels[entry.ID] = label + " project"
		}
	}
	data, _ := json.Marshal(labels)
	return data
}()

func projectTargetLabel(labels string) string {
	return `COALESCE(NULLIF(regexp_replace(pp.common_title, '^[[:space:]]+|[[:space:]]+$', '', 'g'), ''),
	(SELECT name FROM jsonb_array_elements(
		CASE WHEN jsonb_typeof(pp.raw_project #> '{common,patterns}')='array' THEN pp.raw_project #> '{common,patterns}'
		     ELSE jsonb_build_array(pp.raw_project #> '{common,pattern}') END
	) pattern CROSS JOIN LATERAL (SELECT regexp_replace(pattern->>'name', '^[[:space:]]+|[[:space:]]+$', '', 'g') AS name) value
	WHERE name <> '' LIMIT 1),
	COALESCE(` + labels + `::jsonb->>pp.common_craft_type, 'Project') || ' · ' || to_char(p.created_at AT TIME ZONE 'UTC', 'FMDD Mon'))`
}

const projectTargetOrder = `COALESCE(p.publication_order, (EXTRACT(EPOCH FROM p.profile_sort_at)*1000000)::bigint)`

func (s *PostStore) scanProjectTarget(row pgx.Row) (*ProjectTarget, int64, error) {
	var out ProjectTarget
	var order int64
	var handle *syntax.Handle
	post, err := scanPostRowWithExtra(row, &out.MakeURI, &out.DisplayName, &out.CraftType, &out.Status, &order, &handle)
	if err != nil {
		return nil, 0, err
	}
	out.PostRef = postAddress(syntax.ATURI(post.URI))
	out.PublishedAt = post.CreatedAt
	var images []PostImageView
	if handle != nil {
		out.Post = buildPostResponse(post, *handle, s)
		images = out.Post.Images
	} else {
		images = buildPostImageViews(post)
	}
	if len(images) > 0 {
		out.Thumbnail = &images[0]
	}
	return &out, order, nil
}

func (s *PostStore) ReadProjectLinkTarget(ctx context.Context, anchor syntax.ATURI, viewer syntax.DID) (*ProjectTarget, error) {
	return s.readProjectTarget(ctx, anchor, viewer, false)
}

func (s *PostStore) readProjectTarget(ctx context.Context, anchor syntax.ATURI, viewer syntax.DID, current bool) (*ProjectTarget, error) {
	from := `craftsky_project_memberships membership JOIN craftsky_posts p ON p.uri=membership.uri`
	if current {
		from = `craftsky_project_memberships membership
			JOIN craftsky_current_projects current_project ON current_project.did=membership.did AND current_project.make_uri=membership.make_uri
			JOIN craftsky_posts p ON p.uri=current_project.uri`
	}
	query := projectHistoryAnchor(projectHistoryPolicy(ctx)) + `
		SELECT ` + postSelectColumns + `, membership.make_uri, ` + projectTargetLabel("$3") + `, pp.common_craft_type, pp.common_status, ` + projectTargetOrder + `, NULL::text
		FROM ` + from + `
		JOIN craftsky_project_posts pp ON pp.uri=p.uri
		LEFT JOIN effective_profiles bp ON bp.did=p.did
		WHERE membership.uri=$1 AND EXISTS (SELECT 1 FROM anchor) ` + projectHistoryPolicy(ctx) + postUnwarnedPredicate
	target, _, err := s.scanProjectTarget(s.pool.QueryRow(ctx, query, anchor, viewer, projectCraftLabels))
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrPostNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("read project link target: %w", err)
	}
	return target, nil
}

func (s *PostStore) ListProjectSuggestions(ctx context.Context, owner syntax.DID, search string, limit int, cursor string, includePost bool) ([]ProjectTarget, string, error) {
	search = strings.TrimSpace(search)
	var priorOrder *int64
	var priorURI string
	if cursor != "" {
		data, err := envelope.DecodeCursor(cursor)
		if err != nil || len(data) != 4 || data["owner"] != owner.String() || data["q"] != search {
			return nil, "", envelope.ErrInvalidCursor
		}
		orderValue, _ := data["order"].(string)
		priorURI, _ = data["uri"].(string)
		order, err := strconv.ParseInt(orderValue, 10, 64)
		if err != nil || priorURI == "" {
			return nil, "", envelope.ErrInvalidCursor
		}
		priorOrder = &order
	}
	// All suggestions belong to the same owner. Resolve the cached handle once
	// as part of the query when returning compact post previews.
	query := `SELECT ` + postSelectColumns + `, current_project.make_uri, label.value, pp.common_craft_type, pp.common_status, ` + projectTargetOrder + `,
		CASE WHEN $7::boolean THEN COALESCE(NULLIF((SELECT handle FROM atproto_identity_cache WHERE did=$1), ''), 'handle.invalid') END
		FROM craftsky_current_projects current_project
		JOIN craftsky_posts p ON p.uri=current_project.uri
		JOIN craftsky_project_posts pp ON pp.uri=p.uri
		LEFT JOIN effective_profiles bp ON bp.did=p.did
		CROSS JOIN LATERAL (SELECT ` + projectTargetLabel("$4") + ` AS value) label
		WHERE current_project.did=$1
		  AND ($2='' OR strpos(lower(label.value),lower($2))>0)
		  AND ($5::bigint IS NULL OR (` + projectTargetOrder + `,p.uri COLLATE "C")<($5,$6::text COLLATE "C"))
		` + postVisibleModerationPredicate + postUnwarnedPredicate + `
		ORDER BY ` + projectTargetOrder + ` DESC, p.uri COLLATE "C" DESC LIMIT $3`
	rows, err := s.pool.Query(ctx, query, owner, search, limit+1, projectCraftLabels, priorOrder, priorURI, includePost)
	if err != nil {
		return nil, "", fmt.Errorf("read project suggestions: %w", err)
	}
	defer rows.Close()
	out := make([]ProjectTarget, 0, limit)
	var lastOrder int64
	for rows.Next() {
		target, order, err := s.scanProjectTarget(rows)
		if err != nil {
			return nil, "", fmt.Errorf("scan project suggestion: %w", err)
		}
		if len(out) == limit {
			next, err := envelope.EncodeCursor(map[string]any{
				"owner": owner.String(), "q": search, "order": strconv.FormatInt(lastOrder, 10), "uri": out[len(out)-1].PostRef.URI.String(),
			})
			return out, next, err
		}
		out = append(out, *target)
		lastOrder = order
	}
	return out, "", rows.Err()
}
