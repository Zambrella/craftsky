package api

import (
	"errors"
	"net/http"
	"strings"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
)

func ProjectSuggestionsHandler(store *PostStore) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := r.Context()
		viewer, _ := middleware.GetDID(ctx)
		query := r.URL.Query()
		limit, err := validatePublicQuery(query, "q", "limit", "cursor", "includePost", "forCollection")
		search := strings.TrimSpace(query.Get("q"))
		includePost := query.Get("includePost")
		if err != nil || len(search) > 200 || (query.Has("includePost") && includePost != "true" && includePost != "false") {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid project search", middleware.GetRunID(ctx), nil)
			return
		}
		items, cursor, err := store.ListProjectSuggestions(ctx, viewer, search, limit, query.Get("cursor"), includePost == "true")
		if err != nil {
			writeProjectTargetError(w, r, err)
			return
		}
		if query.Get("forCollection") == "true" {
			keys := make([]string, len(items))
			for i, item := range items {
				keys[i] = item.MakeURI.String()
			}
			media, err := store.CollectionMedia(ctx, viewer, viewer, keys)
			if err != nil {
				writeProjectTargetError(w, r, err)
				return
			}
			eligible := items[:0]
			for _, item := range items {
				if m := media[item.MakeURI.String()]; m != nil && len(m.Choices) > 0 {
					item.Choices = m.Choices
					eligible = append(eligible, item)
				}
			}
			items = eligible
		}
		writeJSON(w, http.StatusOK, struct {
			Items  []ProjectTarget `json:"items"`
			Cursor string          `json:"cursor,omitempty"`
		}{items, cursor})
	})
}

func ProjectLinkTargetHandler(store *PostStore) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := r.Context()
		anchor, err := projectPostPath(r)
		if err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_identifier", "invalid post address", middleware.GetRunID(ctx), nil)
			return
		}
		viewer, _ := middleware.GetDID(ctx)
		target, err := store.ReadProjectLinkTarget(ctx, anchor, viewer)
		if err != nil {
			writeProjectTargetError(w, r, err)
			return
		}
		writeJSON(w, http.StatusOK, target)
	})
}

func ProjectUpdateSourceHandler(store *PostStore, read PostEditRecordReader) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := r.Context()
		anchor, err := projectPostPath(r)
		if err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_identifier", "invalid post address", middleware.GetRunID(ctx), nil)
			return
		}
		owner, _ := middleware.GetDID(ctx)
		generation, _ := middleware.GetOwnerGeneration(ctx)
		sessionID, _ := middleware.GetOAuthSessionID(ctx)
		seed, err := store.readProjectUpdateSeed(ctx, read, owner, anchor, generation, sessionID)
		if err != nil {
			writeProjectTargetError(w, r, err)
			return
		}
		writeJSON(w, http.StatusOK, seed)
	})
}

func writeProjectTargetError(w http.ResponseWriter, r *http.Request, err error) {
	runID := middleware.GetRunID(r.Context())
	switch {
	case errors.Is(err, envelope.ErrInvalidCursor):
		envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "cursor could not be decoded", runID, nil)
	case errors.Is(err, ErrPostNotFound), errors.Is(err, ErrProjectUpdateSourceUnavailable):
		envelope.WriteError(w, http.StatusNotFound, "post_not_found", "project post not found", runID, nil)
	default:
		observability.ReportRequestFailure(r.Context(), err, "api.ProjectTargetHandler", "query")
		envelope.WriteError(w, http.StatusServiceUnavailable, "unavailable", "project lookup is temporarily unavailable", runID, nil)
	}
}
