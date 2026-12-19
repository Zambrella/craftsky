// appview/internal/api/timeline_store.go
package api

import (
	"context"
	"encoding/json"
	"fmt"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api/envelope"
)

// TimelineFeedItemRow is a mixed home-timeline row. Authored posts and
// straight repost activity both carry a post; only repost items have Repost.
type TimelineFeedItemRow struct {
	ItemKind   string
	ItemKey    string
	ActivityAt time.Time
	Post       *PostRow
	Repost     *TimelineRepostReasonRow
	FollowedBy *TimelineFollowedByRow
}

// TimelineFollowedByRow identifies one visible first-degree connection who
// follows the post author. It is attribution, not feed ordering.
type TimelineFollowedByRow struct {
	DID         syntax.DID
	DisplayName *string
	AvatarCID   *string
	AvatarMime  *string
}

// TimelineRepostReasonRow is the store-level attribution for a straight
// repost timeline item.
type TimelineRepostReasonRow struct {
	URI               string
	CID               string
	DID               string
	CreatedAt         time.Time
	IndexedAt         time.Time
	AuthorDisplayName *string
	AuthorAvatarCID   *string
	AuthorAvatarMime  *string
}

// ListTimeline returns a viewer's home timeline from indexed AppView rows.
// Eligible authored posts and straight repost activity are authored by the
// viewer or by accounts actively followed by the viewer, are ordered by clamped
// activity chronology, and use ItemKey as the stable feed-item identity.
func (s *PostStore) ListTimeline(ctx context.Context, viewerDID string, limit int, cursor string) ([]*TimelineFeedItemRow, string, error) {
	return s.ListTimelineWithLanguages(ctx, viewerDID, []string{}, limit, cursor)
}

func (s *PostStore) ListTimelineWithLanguages(
	ctx context.Context,
	viewerDID string,
	contentLanguages []string,
	limit int,
	cursor string,
) ([]*TimelineFeedItemRow, string, error) {
	if contentLanguages == nil {
		contentLanguages = []string{}
	}
	var rows []*TimelineFeedItemRow
	var nextCursor string
	err := s.observeDB(ctx, "feed.timeline", "/v1/feed/timeline", func(ctx context.Context) error {
		var err error
		rows, nextCursor, err = s.listTimelineObserved(
			ctx,
			viewerDID,
			contentLanguages,
			limit,
			cursor,
		)
		return err
	})
	return rows, nextCursor, err
}

func (s *PostStore) listTimelineObserved(
	ctx context.Context,
	viewerDID string,
	contentLanguages []string,
	limit int,
	cursor string,
) ([]*TimelineFeedItemRow, string, error) {
	curActivityAt, curItemKey, err := decodeTimelineCursor(cursor)
	if err != nil {
		return nil, "", err
	}

	q := `
		WITH eligible_authors AS (
			SELECT $1::text AS did
			UNION
			SELECT f.subject_did
			FROM pds_set_aggregates f
			JOIN craftsky_profiles followed_cp ON followed_cp.did = f.subject_did
			WHERE f.kind = 'follow'
			  AND f.actor_did = $1
			  AND NOT appview_owner_is_terminal(f.actor_did)
			  AND NOT appview_owner_is_terminal(f.subject_did)
			  AND NOT EXISTS (
				SELECT 1 FROM actor_mutes m
				WHERE m.owner_did = $1 AND m.subject_did = f.subject_did
			  )
			  AND NOT EXISTS (
				SELECT 1 FROM pds_set_aggregates b
				WHERE b.kind = 'block'
				  AND ((b.actor_did = $1 AND b.subject_did = f.subject_did)
				   OR (b.actor_did = f.subject_did AND b.subject_did = $1))
			  )
		), feed AS (
			SELECT
				'post'::text AS item_kind,
				'post:' || p.uri AS item_key,
				LEAST(p.created_at, p.indexed_at, p.profile_sort_at) AS activity_at,
				p.uri AS post_uri,
				NULL::text AS repost_uri,
				NULL::text AS repost_cid,
				NULL::text AS repost_did,
				NULL::timestamptz AS repost_created_at,
				NULL::timestamptz AS repost_indexed_at
			FROM craftsky_posts p
			JOIN eligible_authors a ON a.did = p.did
			WHERE p.reply_root_uri IS NULL
			  AND p.reply_parent_uri IS NULL
			  AND p.external_import_source IS DISTINCT FROM 'instagram'
			` + postVisibleModerationPredicate + `
			` + languageVisibilityPredicate("p", "$1", "$2") + `

			UNION ALL

			SELECT
				'repost'::text AS item_kind,
				'repost:' || r.actor_did || ':' || r.scope_key AS item_key,
				r.activated_at AS activity_at,
				r.subject_uri AS post_uri,
				r.representative_source_uri AS repost_uri,
				tsr.cid AS repost_cid,
				r.actor_did AS repost_did,
				source.activity_at AS repost_created_at,
				tsr.updated_at AS repost_indexed_at
			FROM pds_set_aggregates r
			JOIN pds_set_sources source
			  ON source.source_uri = r.representative_source_uri
			 AND source.kind = r.kind
			 AND source.actor_did = r.actor_did
			 AND source.scope_key = r.scope_key
			JOIN index_source_records tsr ON tsr.uri = r.representative_source_uri
			JOIN eligible_authors a ON a.did = r.actor_did
			JOIN craftsky_posts p ON p.uri = r.subject_uri
			JOIN craftsky_profiles subject_cp ON subject_cp.did = p.did
			WHERE r.kind = 'repost'
			  AND NOT appview_owner_is_terminal(r.actor_did)
			  AND p.reply_root_uri IS NULL
			  AND p.reply_parent_uri IS NULL
			  AND NOT EXISTS (
				SELECT 1 FROM actor_mutes m
				WHERE m.owner_did = $1 AND m.subject_did = p.did
			  )
			  AND NOT EXISTS (
				SELECT 1 FROM pds_set_aggregates b
				WHERE b.kind = 'block'
				  AND ((b.actor_did = $1 AND b.subject_did = p.did)
				   OR (b.actor_did = p.did AND b.subject_did = $1))
			  )
			` + postVisibleModerationPredicate + `
			` + languageVisibilityPredicate("p", "$1", "$2") + `
		)
		SELECT
			feed.item_kind, feed.item_key, feed.activity_at,
			feed.repost_uri, feed.repost_cid, feed.repost_did,
			feed.repost_created_at, feed.repost_indexed_at,
			rbp.display_name, rbp.avatar_cid, rbp.avatar_mime,
			` + postSelectColumns + `
		FROM feed
		JOIN craftsky_posts p ON p.uri = feed.post_uri
		LEFT JOIN craftsky_project_posts pp ON pp.uri = p.uri
		LEFT JOIN effective_profiles bp ON bp.did = p.did
		LEFT JOIN effective_profiles rbp ON rbp.did = feed.repost_did
		WHERE ($3::timestamptz IS NULL
		       OR (feed.activity_at, feed.item_key) < ($3::timestamptz, $4::text))
		ORDER BY feed.activity_at DESC, feed.item_key DESC
		LIMIT $5
	`
	queryLimit := limit + 1
	rows, err := s.pool.Query(
		ctx,
		q,
		viewerDID,
		contentLanguages,
		curActivityAt,
		curItemKey,
		queryLimit,
	)
	if err != nil {
		return nil, "", fmt.Errorf("timeline list %s: %w", viewerDID, err)
	}
	defer rows.Close()

	out := make([]*TimelineFeedItemRow, 0, queryLimit)
	for rows.Next() {
		row, scanErr := scanTimelineFeedItemRow(rows)
		if scanErr != nil {
			return nil, "", fmt.Errorf("timeline list scan: %w", scanErr)
		}
		out = append(out, row)
	}
	if err := rows.Err(); err != nil {
		return nil, "", fmt.Errorf("timeline list iter: %w", err)
	}
	if len(out) <= limit {
		return out, "", nil
	}
	out = out[:limit]
	last := out[len(out)-1]
	next, err := envelope.EncodeCursor(map[string]any{
		"activityAt": last.ActivityAt.UTC().Format(time.RFC3339Nano),
		"itemKey":    last.ItemKey,
	})
	if err != nil {
		return nil, "", fmt.Errorf("encode timeline cursor: %w", err)
	}
	return out, next, nil
}

func decodeTimelineCursor(cursor string) (any, any, error) {
	cur, err := envelope.DecodeCursor(cursor)
	if err != nil {
		return nil, nil, err
	}
	if cursor == "" {
		return nil, nil, nil
	}
	return decodeTimelineCursorPayload(cur)
}

func decodeTimelineCursorPayload(cur map[string]any) (any, any, error) {
	if len(cur) != 2 {
		return nil, nil, envelope.ErrInvalidCursor
	}
	timeValue, ok := cur["activityAt"].(string)
	if !ok || timeValue == "" {
		return nil, nil, envelope.ErrInvalidCursor
	}
	parsedTime, err := time.Parse(time.RFC3339Nano, timeValue)
	if err != nil {
		return nil, nil, envelope.ErrInvalidCursor
	}
	itemKey, ok := cur["itemKey"].(string)
	if !ok || itemKey == "" {
		return nil, nil, envelope.ErrInvalidCursor
	}
	return parsedTime, itemKey, nil
}

func scanTimelineFeedItemRow(scanner interface{ Scan(...any) error }) (*TimelineFeedItemRow, error) {
	out := &TimelineFeedItemRow{Post: &PostRow{}}
	var repostURI, repostCID, repostDID *string
	var repostCreatedAt, repostIndexedAt *time.Time
	var repostAuthorDisplayName, repostAuthorAvatarCID, repostAuthorAvatarMime *string
	var rawProject *json.RawMessage
	err := scanner.Scan(
		&out.ItemKind, &out.ItemKey, &out.ActivityAt,
		&repostURI, &repostCID, &repostDID,
		&repostCreatedAt, &repostIndexedAt,
		&repostAuthorDisplayName, &repostAuthorAvatarCID, &repostAuthorAvatarMime,
		&out.Post.URI, &out.Post.DID, &out.Post.Rkey, &out.Post.CID, &out.Post.Text, &out.Post.Sponsored, &out.Post.Facets, &out.Post.Images, &out.Post.RawEmbed, &out.Post.Crafts,
		&out.Post.ReplyRootURI, &out.Post.ReplyRootCID, &out.Post.ReplyParentURI, &out.Post.ReplyParentCID,
		&out.Post.QuoteURI, &out.Post.QuoteCID, &out.Post.Tags, &out.Post.Langs, &out.Post.CreatedAt, &out.Post.IndexedAt,
		&out.Post.EditedAt, &out.Post.RecordRevision,
		&out.Post.ExternalImportSource, &out.Post.ProfileSortAt,
		&out.Post.IsProject, &out.Post.ProjectCraftType, &rawProject,
		&out.Post.AuthorDisplayName, &out.Post.AuthorAvatarCID, &out.Post.AuthorAvatarMime,
		&out.Post.ModerationWarningKind,
	)
	if err != nil {
		return out, err
	}
	if repostURI != nil && repostCID != nil && repostDID != nil && repostCreatedAt != nil && repostIndexedAt != nil {
		out.Repost = &TimelineRepostReasonRow{
			URI:               *repostURI,
			CID:               *repostCID,
			DID:               *repostDID,
			CreatedAt:         repostCreatedAt.UTC(),
			IndexedAt:         repostIndexedAt.UTC(),
			AuthorDisplayName: repostAuthorDisplayName,
			AuthorAvatarCID:   repostAuthorAvatarCID,
			AuthorAvatarMime:  repostAuthorAvatarMime,
		}
	}
	out.ActivityAt = out.ActivityAt.UTC()
	if rawProject != nil && len(*rawProject) > 0 {
		out.Post.RawProject = append(json.RawMessage(nil), (*rawProject)...)
		var project Project
		if err := json.Unmarshal(*rawProject, &project); err != nil {
			return out, err
		}
		out.Post.Project = &project
	}
	return out, nil
}
