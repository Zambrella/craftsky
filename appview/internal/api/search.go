package api

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/relationships"
)

// SearchStore is the Postgres-backed composition root for independently owned
// search query capabilities and the narrow readers used to hydrate post-shaped
// results. HTTP consumers depend on their capability interfaces, not this type.
type SearchStore struct {
	pool               *pgxpool.Pool
	observer           *observability.Observer
	engagementReader   searchEngagementReader
	quoteReader        searchQuoteReader
	relationshipReader searchRelationshipReader
	blockedPairsReader searchBlockedPairsReader
	videoPlayback      PlaybackURLBuilder
}

// profileSearchReader is owned by the profile-search HTTP consumers. It keeps
// their query dependency independent from the other search capabilities.
type profileSearchReader interface {
	SearchProfiles(context.Context, string, ProfileSearchRequest) ([]ProfileSearchRow, string, error)
}

// hashtagSearchReader is owned by hashtag discovery consumers.
type hashtagSearchReader interface {
	SearchHashtags(context.Context, HashtagSearchRequest, time.Time) ([]HashtagSearchResult, string, error)
}

type searchSuggestionReader interface {
	profileSearchReader
	hashtagSearchReader
}

// Search post response hydration is an explicit composition of the four
// capabilities used by the canonical post response builder. Keeping these
// seams separate prevents query consumers from depending on PostStore.
type searchEngagementReader interface {
	EngagementSummaries(context.Context, string, []string, []string) (map[string]EngagementSummary, error)
}

type searchQuoteReader interface {
	QuoteViewRows(context.Context, []ResponseStrongRef) (map[string]*QuoteViewRow, error)
}

type searchRelationshipReader interface {
	RelationshipStates(context.Context, syntax.DID, []syntax.DID) (map[syntax.DID]relationships.State, error)
}

type searchBlockedPairsReader interface {
	BlockedPairs(context.Context, []RelationshipPair) (map[RelationshipPair]bool, error)
}

type searchPostHydrationReader interface {
	searchEngagementReader
	searchQuoteReader
	searchRelationshipReader
	searchBlockedPairsReader
}

type postSearchReader interface {
	SearchPostsWithLanguages(context.Context, string, []string, PostSearchRequest, time.Time) ([]SearchPostRow, string, error)
}

type postSearchHandlerStore interface {
	postSearchReader
	searchPostHydrationReader
}

type projectSearchReader interface {
	SearchProjectsWithLanguages(context.Context, string, []string, ProjectSearchRequest, time.Time) ([]SearchPostRow, string, error)
}

type projectSearchHandlerStore interface {
	projectSearchReader
	searchPostHydrationReader
}

type hashtagPostSearchReader interface {
	SearchHashtagPostsWithLanguages(context.Context, string, []string, string, SearchSort, int, string, time.Time) ([]SearchPostRow, string, error)
}

type hashtagPostSearchHandlerStore interface {
	hashtagPostSearchReader
	searchPostHydrationReader
}

type topHashtagReader interface {
	TopHashtags(context.Context, TopHashtagsRequest, time.Time) ([]TopHashtagGroup, error)
}

type recentSearchLister interface {
	ListRecentSearches(context.Context, string) ([]RecentSearchRow, error)
}

type recentSearchSaver interface {
	SaveRecentSearch(context.Context, string, SaveRecentSearchRequest, time.Time) (RecentSearchRow, error)
}

type recentSearchDeleter interface {
	DeleteRecentSearch(context.Context, string, string) error
}

func NewSearchStore(pool *pgxpool.Pool, observer *observability.Observer) *SearchStore {
	return NewSearchStoreWithPlayback(pool, observer, nil)
}

func NewSearchStoreWithPlayback(pool *pgxpool.Pool, observer *observability.Observer, playback PlaybackURLBuilder) *SearchStore {
	posts := NewPostStore(pool, observer)
	return &SearchStore{
		pool:               pool,
		observer:           observer,
		engagementReader:   posts,
		quoteReader:        posts,
		relationshipReader: posts,
		blockedPairsReader: posts,
		videoPlayback:      playback,
	}
}

func (s *SearchStore) PostPlaybackURLBuilder() PlaybackURLBuilder {
	return s.videoPlayback
}

func (s *SearchStore) RelationshipStates(ctx context.Context, viewer syntax.DID, subjects []syntax.DID) (map[syntax.DID]relationships.State, error) {
	return s.relationshipReader.RelationshipStates(ctx, viewer, subjects)
}

func (s *SearchStore) BlockedPairs(ctx context.Context, pairs []RelationshipPair) (map[RelationshipPair]bool, error) {
	return s.blockedPairsReader.BlockedPairs(ctx, pairs)
}

func SearchHashtagPostsHandler(
	store hashtagPostSearchHandlerStore,
	resolver HandleResolver,
	logger *slog.Logger,
	preferenceReaders ...LanguagePreferenceReader,
) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		req, err := ParseExactHashtagPostsRequest(r)
		if err != nil {
			code := "validation_error"
			message := "invalid search query"
			if errors.Is(err, envelope.ErrInvalidCursor) {
				code = "invalid_cursor"
				message = "invalid cursor"
			}
			envelope.WriteError(w, http.StatusBadRequest, code, message, middleware.GetRunID(r.Context()), nil)
			return
		}
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		contentLanguages, err := authoritativeContentLanguages(r.Context(), viewerDID, preferenceReaders)
		if err != nil {
			logger.Error("hashtag search language preferences failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.hashtag_posts", "language_preferences", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "language preferences lookup failed", middleware.GetRunID(r.Context()), nil)
			return
		}
		rows, nextCursor, err := store.SearchHashtagPostsWithLanguages(
			r.Context(),
			viewerDID.String(),
			contentLanguages,
			req.Tag,
			req.Sort,
			req.Limit,
			req.Cursor,
			time.Now().UTC(),
		)
		if errors.Is(err, envelope.ErrInvalidCursor) {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "invalid cursor", middleware.GetRunID(r.Context()), nil)
			return
		}
		if err != nil {
			logger.Error("hashtag search failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.hashtag_posts", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		items, err := buildSearchPostResponses(r.Context(), rows, viewerDID.String(), contentLanguages, store, resolver)
		if err != nil {
			logger.Error("hashtag search response failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.hashtag_posts", "response_build", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		writeJSON(w, http.StatusOK, SearchPostPageResponse{Hashtag: req.Tag, Items: items, Cursor: nextCursor})
	})
}

func SearchProfilesHandler(store profileSearchReader, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		req, err := ParseProfileSearchRequest(r)
		if err != nil {
			code := "validation_error"
			status := http.StatusBadRequest
			message := "invalid profile search query"
			if errors.Is(err, envelope.ErrInvalidCursor) {
				code = "invalid_cursor"
				message = "invalid cursor"
			}
			envelope.WriteError(w, status, code, message, middleware.GetRunID(r.Context()), nil)
			return
		}
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		rows, nextCursor, err := store.SearchProfiles(r.Context(), viewerDID.String(), req)
		if errors.Is(err, envelope.ErrInvalidCursor) {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "invalid cursor", middleware.GetRunID(r.Context()), nil)
			return
		}
		if err != nil {
			logger.Error("profile search failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.profiles", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		items := make([]ProfileSearchSummary, 0, len(rows))
		for _, row := range rows {
			items = append(items, BuildProfileSearchSummary(row))
		}
		writeJSON(w, http.StatusOK, SearchProfilePageResponse{Items: items, Cursor: nextCursor})
	})
}

func SearchHashtagsHandler(store hashtagSearchReader, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		req, err := ParseHashtagSearchRequest(r)
		if err != nil {
			code := "validation_error"
			message := "invalid hashtag search query"
			if errors.Is(err, envelope.ErrInvalidCursor) {
				code = "invalid_cursor"
				message = "invalid cursor"
			}
			envelope.WriteError(w, http.StatusBadRequest, code, message, middleware.GetRunID(r.Context()), nil)
			return
		}
		items, nextCursor, err := store.SearchHashtags(r.Context(), req, time.Now().UTC())
		if errors.Is(err, envelope.ErrInvalidCursor) {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "invalid cursor", middleware.GetRunID(r.Context()), nil)
			return
		}
		if err != nil {
			logger.Error("hashtag query search failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.hashtags", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		writeJSON(w, http.StatusOK, HashtagSearchPageResponse{Items: items, Cursor: nextCursor})
	})
}

func SearchSuggestionsHandler(store searchSuggestionReader, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		req, err := ParseSearchSuggestionsRequest(r)
		if err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "validation_error", "invalid suggestion query", middleware.GetRunID(r.Context()), nil)
			return
		}
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		resp := SearchSuggestionsResponse{
			Profiles: SuggestionProfileSection{Items: []ProfileSearchSummary{}},
			Hashtags: SuggestionHashtagSection{Items: []HashtagSearchResult{}},
		}
		if req.Types[SearchSuggestionTypeProfiles] {
			rows, nextCursor, err := store.SearchProfiles(r.Context(), viewerDID.String(), ProfileSearchRequest{Query: req.Query, Limit: req.ProfileLimit})
			if err != nil {
				logger.Error("profile suggestions failed",
					apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.suggestions", "store", err)...)
				envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
				return
			}
			resp.Profiles.Items = make([]ProfileSearchSummary, 0, len(rows))
			for _, row := range rows {
				resp.Profiles.Items = append(resp.Profiles.Items, BuildProfileSearchSummary(row))
			}
			resp.Profiles.HasMore = nextCursor != ""
		}
		if req.Types[SearchSuggestionTypeHashtags] {
			items, nextCursor, err := store.SearchHashtags(r.Context(), HashtagSearchRequest{Query: req.Query, Limit: req.HashtagLimit}, time.Now().UTC())
			if err != nil {
				logger.Error("hashtag suggestions failed",
					apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.suggestions", "store", err)...)
				envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
				return
			}
			resp.Hashtags.Items = items
			resp.Hashtags.HasMore = nextCursor != ""
		}
		writeJSON(w, http.StatusOK, resp)
	})
}

func SearchPostsHandler(
	store postSearchHandlerStore,
	resolver HandleResolver,
	logger *slog.Logger,
	preferenceReaders ...LanguagePreferenceReader,
) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		req, err := ParsePostSearchRequest(r)
		if err != nil {
			code := "validation_error"
			message := "invalid post search query"
			if errors.Is(err, envelope.ErrInvalidCursor) {
				code = "invalid_cursor"
				message = "invalid cursor"
			}
			envelope.WriteError(w, http.StatusBadRequest, code, message, middleware.GetRunID(r.Context()), nil)
			return
		}
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		contentLanguages, err := authoritativeContentLanguages(r.Context(), viewerDID, preferenceReaders)
		if err != nil {
			logger.Error("post search language preferences failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.posts", "language_preferences", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "language preferences lookup failed", middleware.GetRunID(r.Context()), nil)
			return
		}
		rows, nextCursor, err := store.SearchPostsWithLanguages(r.Context(), viewerDID.String(), contentLanguages, req, time.Now().UTC())
		if errors.Is(err, envelope.ErrInvalidCursor) {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "invalid cursor", middleware.GetRunID(r.Context()), nil)
			return
		}
		if err != nil {
			logger.Error("post search failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.posts", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		items, err := buildSearchPostResponses(r.Context(), rows, viewerDID.String(), contentLanguages, store, resolver)
		if err != nil {
			logger.Error("post search response failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.posts", "response_build", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		writeJSON(w, http.StatusOK, SearchPostPageResponse{Items: items, Cursor: nextCursor})
	})
}

func SearchProjectsHandler(
	store projectSearchHandlerStore,
	resolver HandleResolver,
	logger *slog.Logger,
	preferenceReaders ...LanguagePreferenceReader,
) http.Handler {
	return projectSearchHandler(ParseProjectSearchRequest, store, resolver, logger, preferenceReaders...)
}

func AdvancedSearchHandler(
	store projectSearchHandlerStore,
	resolver HandleResolver,
	logger *slog.Logger,
	preferenceReaders ...LanguagePreferenceReader,
) http.Handler {
	return projectSearchHandler(parseAdvancedRequest, store, resolver, logger, preferenceReaders...)
}

func projectSearchHandler(
	parse func(*http.Request) (ProjectSearchRequest, error),
	store projectSearchHandlerStore,
	resolver HandleResolver,
	logger *slog.Logger,
	preferenceReaders ...LanguagePreferenceReader,
) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "private, no-store")
		req, err := parse(r)
		if err != nil {
			code := "validation_error"
			message := "invalid project search query"
			if errors.Is(err, envelope.ErrInvalidCursor) {
				code = "invalid_cursor"
				message = "invalid cursor"
			}
			envelope.WriteError(w, http.StatusBadRequest, code, message, middleware.GetRunID(r.Context()), nil)
			return
		}
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		contentLanguages, err := authoritativeContentLanguages(r.Context(), viewerDID, preferenceReaders)
		if err != nil {
			logger.Error("project search language preferences failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.projects", "language_preferences", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "language preferences lookup failed", middleware.GetRunID(r.Context()), nil)
			return
		}
		rows, nextCursor, err := store.SearchProjectsWithLanguages(r.Context(), viewerDID.String(), contentLanguages, req, time.Now().UTC())
		if errors.Is(err, envelope.ErrInvalidCursor) {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "invalid cursor", middleware.GetRunID(r.Context()), nil)
			return
		}
		if err != nil {
			logger.Error("project search failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.projects", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		items, err := buildSearchPostResponses(r.Context(), rows, viewerDID.String(), contentLanguages, store, resolver)
		if err != nil {
			logger.Error("project search response failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "search.projects", "response_build", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		writeJSON(w, http.StatusOK, SearchPostPageResponse{Items: items, Cursor: nextCursor})
	})
}

func ListProjectsHandler(
	store projectSearchHandlerStore,
	resolver HandleResolver,
	logger *slog.Logger,
	preferenceReaders ...LanguagePreferenceReader,
) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		req, err := ParseProjectListRequest(r)
		if err != nil {
			code := "validation_error"
			message := "invalid projects query"
			if errors.Is(err, envelope.ErrInvalidCursor) {
				code = "invalid_cursor"
				message = "invalid cursor"
			}
			envelope.WriteError(w, http.StatusBadRequest, code, message, middleware.GetRunID(r.Context()), nil)
			return
		}
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		contentLanguages, err := authoritativeContentLanguages(r.Context(), viewerDID, preferenceReaders)
		if err != nil {
			logger.Error("project list language preferences failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "projects.list", "language_preferences", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "language preferences lookup failed", middleware.GetRunID(r.Context()), nil)
			return
		}
		rows, nextCursor, err := store.SearchProjectsWithLanguages(
			r.Context(),
			viewerDID.String(),
			contentLanguages,
			ProjectSearchRequest{Sort: req.Sort, Limit: req.Limit, Cursor: req.Cursor, Filters: req.Filters, SelfDrafted: req.SelfDrafted},
			time.Now().UTC(),
		)
		if errors.Is(err, envelope.ErrInvalidCursor) {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_cursor", "invalid cursor", middleware.GetRunID(r.Context()), nil)
			return
		}
		if err != nil {
			logger.Error("project list failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "projects.list", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "projects_unavailable", "projects unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		items, err := buildSearchPostResponses(r.Context(), rows, viewerDID.String(), contentLanguages, store, resolver)
		if err != nil {
			logger.Error("project list response failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "projects.list", "response_build", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "projects_unavailable", "projects unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		writeJSON(w, http.StatusOK, SearchPostPageResponse{Items: items, Cursor: nextCursor})
	})
}

func TopHashtagsHandler(store topHashtagReader, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		req, err := ParseTopHashtagsRequest(r)
		if err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "validation_error", "invalid top hashtag query", middleware.GetRunID(r.Context()), nil)
			return
		}
		groups, err := store.TopHashtags(r.Context(), req, time.Now().UTC())
		if err != nil {
			logger.Error("top hashtags failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "hashtags.top", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "search_unavailable", "search unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		writeJSON(w, http.StatusOK, TopHashtagsResponse{Groups: groups})
	})
}

func ListRecentSearchesHandler(store recentSearchLister, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		rows, err := store.ListRecentSearches(r.Context(), viewerDID.String())
		if err != nil {
			logger.Error("list recent searches failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "recent_searches.list", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "recent_searches_unavailable", "recent searches unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		// Older clients decode a closed enum and reject the entire page on an unknown type.
		includeAdvanced := r.URL.Query().Get("includeAdvanced") == "true"
		items := make([]RecentSearchResponse, 0, len(rows))
		for _, row := range rows {
			if row.Type == "advanced" && !includeAdvanced {
				continue
			}
			item, err := BuildRecentSearchResponse(row)
			if err != nil {
				observability.ReportRequestFailure(r.Context(), err, "api.ListRecentSearchesHandler", "handler")
				envelope.WriteError(w, http.StatusInternalServerError, "recent_searches_unavailable", "recent searches unavailable", middleware.GetRunID(r.Context()), nil)
				return
			}
			items = append(items, item)
		}
		writeJSON(w, http.StatusOK, RecentSearchPageResponse{Items: items})
	})
}

func SaveRecentSearchHandler(store recentSearchSaver, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		req, err := DecodeSaveRecentSearchRequest(r)
		if err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "validation_error", "invalid recent search", middleware.GetRunID(r.Context()), nil)
			return
		}
		row, err := store.SaveRecentSearch(r.Context(), viewerDID.String(), req, time.Now().UTC())
		if err != nil {
			logger.Error("save recent search failed",
				append(apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "recent_searches.save", "store", err),
					slog.String("type", req.Type))...)
			envelope.WriteError(w, http.StatusInternalServerError, "recent_searches_unavailable", "recent searches unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		item, err := BuildRecentSearchResponse(row)
		if err != nil {
			observability.ReportRequestFailure(r.Context(), err, "api.SaveRecentSearchHandler", "handler")
			envelope.WriteError(w, http.StatusInternalServerError, "recent_searches_unavailable", "recent searches unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		writeJSON(w, http.StatusOK, item)
	})
}

func DeleteRecentSearchHandler(store recentSearchDeleter, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		viewerDID, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", middleware.GetRunID(r.Context()), nil)
			return
		}
		if err := store.DeleteRecentSearch(r.Context(), viewerDID.String(), r.PathValue("id")); err != nil {
			logger.Error("delete recent search failed",
				apiLogErrorAttrs(r.Context(), middleware.GetRunID(r.Context()), "recent_searches.delete", "store", err)...)
			envelope.WriteError(w, http.StatusInternalServerError, "recent_searches_unavailable", "recent searches unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
}

func buildSearchPostResponses(ctx context.Context, rows []SearchPostRow, viewerDID string, contentLanguages []string, store searchPostHydrationReader, resolver HandleResolver) ([]*PostResponse, error) {
	items := make([]*PostResponse, 0, len(rows))
	uris := make([]string, 0, len(rows))
	for _, row := range rows {
		uris = append(uris, row.Post.URI)
	}
	summaries, err := store.EngagementSummaries(ctx, viewerDID, contentLanguages, uris)
	if err != nil {
		return nil, err
	}
	for _, row := range rows {
		handle := syntax.HandleInvalid
		if resolver != nil {
			if resolved, err := resolver.ResolveHandle(ctx, syntax.DID(row.Post.DID)); err == nil && resolved != "" {
				handle = resolved
			}
		}
		resp := buildPostResponse(row.Post, handle, store)
		applyEngagementSummary(resp, summaries[row.Post.URI])
		items = append(items, resp)
	}
	if err := attachQuoteViews(ctx, store, resolver, items); err != nil {
		return nil, err
	}
	return items, nil
}
