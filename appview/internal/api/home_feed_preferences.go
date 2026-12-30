package api

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"regexp"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/homefeeddb"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
)

const (
	maxHomeFeedPreferenceCount = 64
	maxHomeFeedIDLength        = 80
)

var projectHomeFeedID = regexp.MustCompile(`^projects:[a-z0-9]+(-[a-z0-9]+)*$`)
var errHomeFeedPreferencesConflict = errors.New("home feed preferences revision changed")

type homeFeedLayout struct {
	FeedOrder     []string `json:"feedOrder"`
	HiddenFeedIDs []string `json:"hiddenFeedIds"`
}

type homeFeedPreferences struct {
	homeFeedLayout
	Revision int64 `json:"revision"`
}

func HomeFeedPreferencesHandler(pool *pgxpool.Pool) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		ctx := r.Context()
		runID := middleware.GetRunID(ctx)
		owner, ok := middleware.GetDID(ctx)
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_did", "authenticated DID missing", runID, nil)
			return
		}
		if len(r.URL.Query()) != 0 {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "home feed preferences do not accept query parameters", runID, nil)
			return
		}

		var preferences homeFeedPreferences
		var err error
		if r.Method == http.MethodPut {
			var request struct {
				homeFeedLayout
				Revision *int64 `json:"revision"`
			}
			decoder := json.NewDecoder(r.Body)
			decoder.DisallowUnknownFields()
			if decoder.Decode(&request) != nil || ensureJSONEOF(decoder) != nil ||
				request.Revision == nil || *request.Revision < 0 || !request.homeFeedLayout.valid() {
				envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid home feed preferences", runID, nil)
				return
			}
			preferences.homeFeedLayout = request.homeFeedLayout
			preferences.Revision, err = putHomeFeedPreferences(ctx, pool, owner, request.homeFeedLayout, *request.Revision)
		} else {
			preferences, err = getHomeFeedPreferences(ctx, pool, owner)
		}
		if errors.Is(err, errHomeFeedPreferencesConflict) {
			envelope.WriteError(w, http.StatusConflict, "home_feed_preferences_conflict", "home feed preferences have changed", runID, nil)
			return
		}
		if errors.Is(err, ownerlifecycle.ErrOwnerNotActive) || errors.Is(err, ownerlifecycle.ErrGenerationChanged) {
			envelope.WriteError(w, http.StatusNotFound, "profile_not_found", "profile not found", runID, nil)
			return
		}
		if err != nil {
			observability.ReportRequestFailure(ctx, err, "home.feed_preferences", "store")
			envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "home feed preferences operation failed", runID, nil)
			return
		}
		writeJSON(w, http.StatusOK, preferences)
	})
}

func (layout homeFeedLayout) valid() bool {
	order, hidden := layout.FeedOrder, layout.HiddenFeedIDs
	if order == nil || hidden == nil || len(order) > maxHomeFeedPreferenceCount || len(hidden) > len(order) {
		return false
	}
	if len(order) != 0 && len(hidden) == len(order) {
		return false
	}
	ordered := make(map[string]bool, len(order))
	for _, id := range order {
		if _, exists := ordered[id]; exists || !validHomeFeedID(id) {
			return false
		}
		ordered[id] = false
	}
	for _, id := range hidden {
		alreadyHidden, exists := ordered[id]
		if !exists || alreadyHidden {
			return false
		}
		ordered[id] = true
	}
	return true
}

func validHomeFeedID(id string) bool {
	return id == "challenges" || id == "following" || id == "extended-network" ||
		(len(id) <= maxHomeFeedIDLength && projectHomeFeedID.MatchString(id))
}

func getHomeFeedPreferences(ctx context.Context, pool *pgxpool.Pool, owner syntax.DID) (homeFeedPreferences, error) {
	row, err := homefeeddb.New(pool).GetHomeFeedPreferences(ctx, owner.String())
	if errors.Is(err, pgx.ErrNoRows) {
		return homeFeedPreferences{homeFeedLayout: homeFeedLayout{FeedOrder: []string{}, HiddenFeedIDs: []string{}}}, nil
	}
	if err != nil {
		return homeFeedPreferences{}, observability.WrapError("read home feed preferences", err)
	}
	return homeFeedPreferences{
		homeFeedLayout: homeFeedLayout{FeedOrder: row.FeedOrder, HiddenFeedIDs: row.HiddenFeedIds},
		Revision:       row.Revision,
	}, nil
}

func putHomeFeedPreferences(ctx context.Context, pool *pgxpool.Pool, owner syntax.DID, layout homeFeedLayout, expectedRevision int64) (int64, error) {
	var revision int64
	err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) (err error) {
		if err := ownerlifecycle.GuardPrivateMutationTx(ctx, tx, owner, nil); err != nil {
			return observability.WrapError("authorize home feed preference write", err)
		}
		queries := homefeeddb.New(tx)
		if expectedRevision == 0 {
			revision, err = queries.CreateHomeFeedPreferences(ctx, homefeeddb.CreateHomeFeedPreferencesParams{
				AccountDid: owner.String(), FeedOrder: layout.FeedOrder, HiddenFeedIds: layout.HiddenFeedIDs,
			})
		} else {
			revision, err = queries.UpdateHomeFeedPreferences(ctx, homefeeddb.UpdateHomeFeedPreferencesParams{
				AccountDid: owner.String(), FeedOrder: layout.FeedOrder, HiddenFeedIds: layout.HiddenFeedIDs, ExpectedRevision: expectedRevision,
			})
		}
		if errors.Is(err, pgx.ErrNoRows) {
			return errHomeFeedPreferencesConflict
		}
		return err
	})
	if err != nil {
		return 0, observability.WrapError("save home feed preferences", err)
	}
	return revision, nil
}
