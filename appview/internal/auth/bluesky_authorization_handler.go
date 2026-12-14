package auth

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/ctxkeys"
)

type BlueskyAuthorizationStarter interface {
	StartBlueskyAuthorization(context.Context, AuthInfo, HandoffMode, string, string) (BlueskyAuthorization, error)
}

type BlueskyAuthorization struct {
	AuthURL   string `json:"authUrl"`
	AttemptID string `json:"attemptId"`
}

type BlueskyCapabilityChecker interface {
	WithCapability(context.Context, syntax.DID, string, []string, OAuthSessionOperation) error
}

func BlueskyStatusHandler(checker BlueskyCapabilityChecker) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		info, _, _, ok := ownerConsentSession(r)
		if !ok {
			envelope.WriteError(w, 401, "unauthorized", "authentication required", ctxkeys.GetRunID(r.Context()), nil)
			return
		}
		if checker == nil {
			writeBlueskyAuthorizationUnavailable(w, r)
			return
		}
		err := checker.WithCapability(r.Context(), info.DID, info.SessionID, []string{BlueskyPostCreateScope}, func(context.Context, *oauth.ClientSession) error { return nil })
		if err != nil && !errors.Is(err, ErrPDSPermissionsRequired) {
			writeBlueskyAuthorizationUnavailable(w, r)
			return
		}
		writeConsentJSON(w, struct {
			Authorized bool `json:"authorized"`
		}{err == nil})
	})
}

func BlueskyAuthorizationHandler(starter BlueskyAuthorizationStarter, allowDev bool, webAppOrigin string, logger *slog.Logger) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fail := func(status int, code, message string) {
			envelope.WriteError(w, status, code, message, ctxkeys.GetRunID(r.Context()), nil)
		}
		info, _, device, ok := ownerConsentSession(r)
		if !ok {
			fail(401, "unauthorized", "authentication required")
			return
		}
		if len(r.URL.Query()) != 0 {
			fail(400, "invalid_request", "unexpected authorization parameters")
			return
		}
		var request ownerConsentHandoff
		if err := decodeOwnerConsentRequest(w, r, &request); err != nil {
			var large *http.MaxBytesError
			if errors.As(err, &large) {
				fail(413, "body_too_large", "authorization request too large")
			} else {
				fail(400, "invalid_request", "invalid Bluesky authorization")
			}
			return
		}
		target, err := request.destination(allowDev, webAppOrigin)
		if err != nil {
			fail(400, "invalid_handoff_mode", err.Error())
			return
		}
		if starter == nil {
			writeBlueskyAuthorizationUnavailable(w, r)
			return
		}
		authorization, err := starter.StartBlueskyAuthorization(r.Context(), info, request.HandoffMode, target, device)
		if err != nil {
			if errors.Is(err, ErrOAuthFlowInvalid) {
				fail(401, "unauthorized", "Bluesky authorization expired")
				return
			}
			if logger != nil {
				logger.Warn("Bluesky authorization failed", authLogErrorAttrs(r.Context(), ctxkeys.GetRunID(r.Context()), "oauth.bluesky.authorization", "authorization", err)...)
			}
			writeBlueskyAuthorizationUnavailable(w, r)
			return
		}
		writeConsentJSON(w, authorization)
	})
}

func writeBlueskyAuthorizationUnavailable(w http.ResponseWriter, r *http.Request) {
	envelope.WriteError(w, 503, "bluesky_unavailable", "Bluesky authorization unavailable", ctxkeys.GetRunID(r.Context()), nil)
}

func writeConsentJSON(w http.ResponseWriter, response any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	_ = json.NewEncoder(w).Encode(response)
}
