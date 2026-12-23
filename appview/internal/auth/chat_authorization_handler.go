package auth

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"

	"log/slog"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/ctxkeys"
)

type ChatAuthorizationStarter interface {
	StartChatAuthorization(context.Context, AuthInfo, string, HandoffMode, string, string, *bool) (string, error)
}

func ChatAuthorizationHandler(starter ChatAuthorizationStarter, allowDev bool, loggers ...*slog.Logger) http.Handler {
	return ChatAuthorizationHandlerWithBrowser(starter, allowDev, DefaultWebAppOrigin, loggers...)
}

func ChatAuthorizationHandlerWithBrowser(starter ChatAuthorizationStarter, allowDev bool, webAppOrigin string, loggers ...*slog.Logger) http.Handler {
	logger := slog.Default()
	if len(loggers) > 0 && loggers[0] != nil {
		logger = loggers[0]
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fail := func(status int, code, message string) {
			envelope.WriteError(w, status, code, message, ctxkeys.GetRunID(r.Context()), nil)
		}
		if len(r.URL.Query()) != 0 {
			fail(400, "invalid_request", "unexpected messaging parameters")
			return
		}
		var request struct {
			ownerConsentHandoff
			PushEnabled *bool `json:"pushEnabled,omitempty"`
		}
		if err := decodeOwnerConsentRequest(w, r, &request); err != nil {
			var large *http.MaxBytesError
			if errors.As(err, &large) {
				fail(413, "body_too_large", "messaging request too large")
			} else {
				fail(400, "invalid_request", "invalid messaging authorization")
			}
			return
		}
		target, err := request.destination(allowDev, webAppOrigin)
		if err != nil {
			fail(400, "invalid_handoff_mode", err.Error())
			return
		}
		info, bearer, device, ok := ownerConsentSession(r)
		if !ok {
			fail(401, "unauthorized", "authentication required")
			return
		}
		if starter == nil {
			fail(503, "chat_unavailable", "messaging authorization unavailable")
			return
		}
		redirect, err := starter.StartChatAuthorization(r.Context(), info, bearer, request.HandoffMode, target, device, request.PushEnabled)
		if err != nil {
			if errors.Is(err, ErrOAuthFlowInvalid) {
				fail(401, "unauthorized", "messaging authorization expired")
				return
			}
			logger.Warn("messaging authorization failed", authLogErrorAttrs(r.Context(), ctxkeys.GetRunID(r.Context()), "chat.authorization", "authorization", err)...)
			fail(503, "chat_unavailable", "messaging authorization unavailable")
			return
		}
		writeConsentJSON(w, struct {
			AuthURL string `json:"authUrl"`
		}{redirect})
	})
}

type ownerConsentHandoff struct {
	HandoffMode HandoffMode `json:"handoffMode"`
	Loopback    string      `json:"loopbackRedirectUri,omitempty"`
	Browser     string      `json:"browserRedirectUri,omitempty"`
}

func (request ownerConsentHandoff) destination(allowDev bool, webAppOrigin string) (string, error) {
	switch request.HandoffMode {
	case HandoffBrowser:
		if request.Loopback != "" || ValidateBrowserCompletionURI(request.Browser, webAppOrigin, BrowserLoginCompletionPath) != nil {
			return "", errors.New("invalid browser handoff")
		}
		return request.Browser, nil
	case HandoffLoopback, HandoffVerifiedLink, HandoffNative, HandoffDevScheme:
		if request.HandoffMode == HandoffDevScheme && !allowDev {
			return "", errors.New("handoff mode unavailable")
		}
		if request.Browser != "" {
			return "", errors.New("unexpected browser handoff")
		}
		if request.HandoffMode == HandoffLoopback {
			if _, err := exactLoopbackOrigin(request.Loopback); err != nil {
				return "", errors.New("invalid loopback handoff")
			}
			return request.Loopback, nil
		}
		if request.Loopback != "" {
			return "", errors.New("unexpected loopback handoff")
		}
		return "", nil
	default:
		return "", errors.New("handoff mode unavailable")
	}
}

func decodeOwnerConsentRequest(w http.ResponseWriter, r *http.Request, request any) error {
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 64<<10))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(request); err != nil {
		return err
	}
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		return errors.New("unexpected authorization request data")
	}
	return nil
}

func ownerConsentSession(r *http.Request) (AuthInfo, string, string, bool) {
	owner, ownerOK := ctxkeys.GetDID(r.Context())
	parent, parentOK := ctxkeys.GetOAuthSessionID(r.Context())
	device, deviceOK := ctxkeys.GetDeviceID(r.Context())
	hash, hashOK := ctxkeys.GetChildTokenHash(r.Context())
	bearer := strings.TrimSpace(strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer "))
	ok := ownerOK && parentOK && deviceOK && hashOK && bearer != "" && sha256.Sum256([]byte(bearer)) == hash
	return AuthInfo{DID: owner, SessionID: parent, ChildTokenHash: hash}, bearer, device, ok
}
