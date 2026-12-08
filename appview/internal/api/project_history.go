package api

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
)

type projectHistoryItem struct {
	Kind string `json:"kind"`
	Post any    `json:"post"`
}

type projectHistoryPage struct {
	Items  []projectHistoryItem `json:"items"`
	Cursor string               `json:"cursor,omitempty"`
}

func ProjectHistoryHandler(store *PostStore, resolver HandleResolver, languages ...LanguagePreferenceReader) http.Handler {
	return serveProjectHistory(func(ctx context.Context, anchor syntax.ATURI, limit int, cursor string, direction projectHistoryDirection) (*projectHistoryPage, error) {
		viewer, _ := middleware.GetDID(ctx)
		contentLanguages, err := authoritativeContentLanguages(ctx, viewer, languages)
		if err != nil {
			return nil, err
		}
		if _, err := store.ReadProjectNavigation(ctx, anchor, viewer.String()); err != nil {
			return nil, err
		}
		entries, next, err := store.readProjectHistory(ctx, anchor, viewer.String(), limit, cursor, direction)
		if err != nil {
			return nil, err
		}
		rows, uris := make([]*PostRow, 0, len(entries)), make([]string, 0, len(entries))
		for _, entry := range entries {
			rows = append(rows, entry.Post)
			uris = append(uris, entry.Post.URI)
		}
		handles, err := resolveHandlesForRows(ctx, rows, resolver)
		if err != nil {
			return nil, err
		}
		summaries, err := store.EngagementSummaries(ctx, viewer.String(), contentLanguages, uris)
		if err != nil {
			return nil, err
		}
		page := &projectHistoryPage{Items: make([]projectHistoryItem, 0, len(entries)), Cursor: next}
		responses := make([]*PostResponse, 0, len(entries))
		for _, entry := range entries {
			post := buildPostResponse(entry.Post, handles[entry.Post.DID], store)
			applyEngagementSummary(post, summaries[entry.Post.URI])
			responses = append(responses, post)
			page.Items = append(page.Items, projectHistoryItem{Kind: entry.Kind, Post: post})
		}
		if err := attachQuoteViews(ctx, store, resolver, responses); err != nil {
			return nil, err
		}
		return page, nil
	})
}

func PublicProjectHistoryHandler(store *PublicPageStore) http.Handler {
	return serveProjectHistory(func(ctx context.Context, anchor syntax.ATURI, limit int, cursor string, direction projectHistoryDirection) (*projectHistoryPage, error) {
		ctx = withReadAudience(ctx, GuestAudience)
		if _, err := store.posts.ReadProjectNavigation(ctx, anchor, ""); err != nil {
			return nil, err
		}
		resource := "project-history"
		if direction != projectHistoryAll {
			resource += "/" + string(direction)
		}
		scope := publicCursorScope(resource, anchor)
		inner, err := decodePublicCursor(cursor, scope)
		if err != nil {
			return nil, err
		}
		entries, next, err := store.posts.readProjectHistory(ctx, anchor, "", limit, inner, direction)
		if err != nil {
			return nil, err
		}
		rows := make([]*PostRow, 0, len(entries))
		for _, entry := range entries {
			rows = append(rows, entry.Post)
		}
		posts, err := store.publicPostRows(ctx, rows, "")
		if err != nil {
			return nil, err
		}
		page := &projectHistoryPage{Items: make([]projectHistoryItem, 0, len(entries))}
		for i, post := range posts.Items {
			page.Items = append(page.Items, projectHistoryItem{Kind: entries[i].Kind, Post: post})
		}
		page.Cursor, err = encodePublicCursor(next, scope)
		return page, err
	})
}

func serveProjectHistory(load func(context.Context, syntax.ATURI, int, string, projectHistoryDirection) (*projectHistoryPage, error)) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), 8*time.Second)
		defer cancel()
		runID := middleware.GetRunID(ctx)
		anchor, err := projectPostPath(r)
		if err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_identifier", "invalid post address", runID, nil)
			return
		}
		query := r.URL.Query()
		limit, err := validatePublicQuery(query, "limit", "cursor", "direction")
		if err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid pagination parameters", runID, nil)
			return
		}
		direction := projectHistoryDirection(query.Get("direction"))
		if query.Has("direction") && direction != projectHistoryNewer && direction != projectHistoryOlder {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid history direction", runID, nil)
			return
		}
		page, err := load(ctx, anchor, limit, query.Get("cursor"), direction)
		switch {
		case errors.Is(err, envelope.ErrInvalidCursor):
			envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "cursor could not be decoded", runID, nil)
		case errors.Is(err, ErrPostNotFound), errors.Is(err, ErrProfileNotFound):
			envelope.WriteError(w, http.StatusNotFound, "post_not_found", "project post not found", runID, nil)
		case err != nil:
			observability.ReportRequestFailure(ctx, err, "api.ProjectHistoryHandler", "query")
			envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "could not load project history", runID, nil)
		default:
			writeJSON(w, http.StatusOK, page)
		}
	})
}

func projectPostPath(r *http.Request) (syntax.ATURI, error) {
	did, err := syntax.ParseDID(r.PathValue("did"))
	if err != nil {
		return "", err
	}
	key, err := syntax.ParseRecordKey(r.PathValue("rkey"))
	if err != nil {
		return "", err
	}
	return syntax.ATURI("at://" + did.String() + "/social.craftsky.feed.post/" + key.String()), nil
}
