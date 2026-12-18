package api

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strconv"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/api/envelope"
)

type ProjectHistoryRow struct {
	Post *PostRow
	Kind string
}

type projectHistoryDirection string

const (
	projectHistoryAll   projectHistoryDirection = ""
	projectHistoryNewer projectHistoryDirection = "newer"
	projectHistoryOlder projectHistoryDirection = "older"
)

const projectHistoryOrder = `COALESCE(p.publication_order, (EXTRACT(EPOCH FROM p.profile_sort_at)*1000000)::bigint)`

type projectNavigationReader interface {
	ReadProjectNavigation(context.Context, syntax.ATURI, string) (*ProjectNavigation, error)
}

type PostAddress struct {
	URI  syntax.ATURI     `json:"uri"`
	DID  syntax.DID       `json:"did"`
	Rkey syntax.RecordKey `json:"rkey"`
}

type ProjectNavigation struct {
	PreviousPost *PostAddress `json:"previousPost,omitempty"`
	LatestPost   *PostAddress `json:"latestPost,omitempty"`
	HasHistory   bool         `json:"hasHistory"`
}

func postAddress(uri syntax.ATURI) *PostAddress {
	if uri == "" {
		return nil
	}
	return &PostAddress{URI: uri, DID: uri.Authority().DID(), Rkey: uri.RecordKey()}
}

func (s *PostStore) ReadProjectNavigation(ctx context.Context, anchor syntax.ATURI, viewer string) (*ProjectNavigation, error) {
	policy := projectHistoryPolicy(ctx)
	query := projectHistoryAnchor(policy) + `
	SELECT COALESCE((SELECT p.uri
		FROM craftsky_project_memberships previous
		JOIN craftsky_posts p ON p.uri=previous.uri
		WHERE previous.uri=anchor.declared_previous_uri AND previous.top_level
		  AND previous.did=anchor.did AND previous.make_uri=anchor.make_uri ` + policy + `), ''),
	       COALESCE((SELECT p.uri
		FROM craftsky_current_projects current_project
		JOIN craftsky_posts p ON p.uri=current_project.uri
		WHERE current_project.did=anchor.did AND current_project.make_uri=anchor.make_uri AND p.uri<>$1 ` + policy + `), '')
	FROM anchor`
	var previous, latest syntax.ATURI
	err := s.pool.QueryRow(ctx, query, anchor, viewer).Scan(&previous, &latest)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrPostNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("read project navigation: %w", err)
	}
	return &ProjectNavigation{PreviousPost: postAddress(previous), LatestPost: postAddress(latest), HasHistory: true}, nil
}

func (s *PostStore) ReadProjectHistory(ctx context.Context, anchor syntax.ATURI, viewer string, limit int, cursor string) ([]ProjectHistoryRow, string, error) {
	return s.readProjectHistory(ctx, anchor, viewer, limit, cursor, projectHistoryAll)
}

func (s *PostStore) readProjectHistory(ctx context.Context, anchor syntax.ATURI, viewer string, limit int, cursor string, direction projectHistoryDirection) ([]ProjectHistoryRow, string, error) {
	var cursorOrder *int64
	var cursorURI string
	if cursor != "" {
		data, err := envelope.DecodeCursor(cursor)
		if err != nil || data["anchor"] != anchor.String() {
			return nil, "", envelope.ErrInvalidCursor
		}
		if direction == projectHistoryAll {
			if len(data) != 3 || data["direction"] != nil {
				return nil, "", envelope.ErrInvalidCursor
			}
		} else if len(data) != 4 || data["direction"] != string(direction) {
			return nil, "", envelope.ErrInvalidCursor
		}
		value, orderOK := data["order"].(string)
		uri, uriOK := data["uri"].(string)
		order, err := strconv.ParseInt(value, 10, 64)
		if !orderOK || !uriOK || err != nil || uri == "" {
			return nil, "", envelope.ErrInvalidCursor
		}
		cursorOrder, cursorURI = &order, uri
	}

	comparison, sortOrder := "<", "DESC"
	if direction == projectHistoryNewer {
		comparison, sortOrder = ">", "ASC"
	}
	const historyKey = `(history.history_order, p.uri COLLATE "C")`
	anchorBoundary := ""
	if direction != projectHistoryAll {
		anchorBoundary = ` AND ` + historyKey + ` ` + comparison + ` ((SELECT history_order FROM anchor), $1::text COLLATE "C")`
	}
	policy := projectHistoryPolicy(ctx)
	// The anchor remains an eligible link target while only the other posts are paginated.
	query := projectHistoryAnchor(policy) + `, updates AS MATERIALIZED (
		SELECT p.uri, ` + projectHistoryOrder + ` AS history_order,
		       (` + postModerationWarningKind + `) IS NULL AS link_eligible
		FROM anchor
		JOIN craftsky_project_memberships membership ON membership.did=anchor.did AND membership.make_uri=anchor.make_uri
		JOIN craftsky_posts p ON p.uri=membership.uri
		WHERE membership.top_level ` + policy + `
	), history AS (
		SELECT uri, history_order, 'projectUpdate' AS kind FROM updates
		UNION ALL
		SELECT DISTINCT p.uri, ` + projectHistoryOrder + `, 'linkedPost'
		FROM updates
		JOIN craftsky_project_link_edges edge ON edge.target_uri=updates.uri AND updates.link_eligible
		JOIN craftsky_posts p ON p.uri=edge.source_uri
		WHERE NOT p.is_project AND p.reply_root_uri IS NULL AND p.reply_parent_uri IS NULL ` + policy + `
	)
	SELECT ` + postSelectColumns + `, history.history_order, history.kind
	FROM history
	JOIN craftsky_posts p ON p.uri=history.uri
	LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri
	LEFT JOIN effective_profiles bp ON bp.did=p.did
	WHERE p.uri<>$1` + anchorBoundary + `
	  AND ($3::bigint IS NULL OR ` + historyKey + ` ` + comparison + ` ($3, $4::text COLLATE "C"))
	ORDER BY history.history_order ` + sortOrder + `, p.uri COLLATE "C" ` + sortOrder + `
	LIMIT $5`
	rows, err := s.pool.Query(ctx, query, anchor, viewer, cursorOrder, cursorURI, limit+1)
	if err != nil {
		return nil, "", fmt.Errorf("read project history: %w", err)
	}
	defer rows.Close()
	out := make([]ProjectHistoryRow, 0, limit)
	var lastOrder int64
	var next string
	for rows.Next() {
		var entry ProjectHistoryRow
		var order int64
		entry.Post, err = scanPostRowWithExtra(rows, &order, &entry.Kind)
		if err != nil {
			return nil, "", fmt.Errorf("scan project history: %w", err)
		}
		if len(out) == limit {
			cursorPayload := map[string]any{
				"anchor": anchor.String(), "order": strconv.FormatInt(lastOrder, 10), "uri": out[len(out)-1].Post.URI,
			}
			if direction != projectHistoryAll {
				cursorPayload["direction"] = direction
			}
			next, err = envelope.EncodeCursor(cursorPayload)
			if err != nil {
				return nil, "", err
			}
			break
		}
		lastOrder = order
		out = append(out, entry)
	}
	// Page from the anchor outward, but present both windows newest first.
	if direction == projectHistoryNewer {
		slices.Reverse(out)
	}
	return out, next, rows.Err()
}

func projectHistoryAnchor(policy string) string {
	return `WITH anchor AS MATERIALIZED (
		SELECT membership.make_uri, membership.did, membership.declared_previous_uri,
		       ` + projectHistoryOrder + ` AS history_order
		FROM craftsky_project_memberships membership
		JOIN craftsky_posts p ON p.uri=membership.uri
		WHERE membership.uri=$1 AND membership.top_level ` + policy + `
	)`
}

func projectHistoryPolicy(ctx context.Context) string {
	return postReadPredicate(ctx) + relationshipTopLevelPredicate("$2")
}
