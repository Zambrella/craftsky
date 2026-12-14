package auth

import (
	"context"
	"crypto/sha256"
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/ctxkeys"
)

type blueskyCapabilityFunc func(context.Context, syntax.DID, string, []string, OAuthSessionOperation) error

func (check blueskyCapabilityFunc) WithCapability(ctx context.Context, owner syntax.DID, session string, scopes []string, operation OAuthSessionOperation) error {
	return check(ctx, owner, session, scopes, operation)
}

type blueskyStarterFunc func(AuthInfo, HandoffMode, string, string) (BlueskyAuthorization, error)

func (start blueskyStarterFunc) StartBlueskyAuthorization(_ context.Context, info AuthInfo, mode HandoffMode, target, device string) (BlueskyAuthorization, error) {
	return start(info, mode, target, device)
}

func TestBlueskyConsentRoutesUseCurrentLease(t *testing.T) {
	for _, test := range []struct {
		name       string
		err        error
		wantStatus int
		wantBody   string
	}{
		{"granted", nil, 200, `{"authorized":true}`},
		{"missing", ErrPDSPermissionsRequired, 200, `{"authorized":false}`},
		{"provider unavailable", errors.New("private-provider-detail"), 503, `"error":"bluesky_unavailable"`},
	} {
		t.Run(test.name, func(t *testing.T) {
			checker := blueskyCapabilityFunc(func(_ context.Context, owner syntax.DID, session string, scopes []string, _ OAuthSessionOperation) error {
				if owner != "did:plc:bluesky-owner" || session != "current-parent" || !slices.Equal(scopes, []string{BlueskyPostCreateScope}) {
					t.Fatal("status used different lease or permissions")
				}
				return test.err
			})
			path := "/v1/projects/bluesky/status"
			w := httptest.NewRecorder()
			BlueskyStatusHandler(checker).ServeHTTP(w, blueskyConsentRequest("GET", path, ""))
			if w.Code != test.wantStatus || !strings.Contains(w.Body.String(), test.wantBody) ||
				strings.Contains(w.Body.String(), "private-provider-detail") {
				t.Fatalf("status=%d body=%s", w.Code, w.Body.String())
			}
		})
	}
}

func TestBlueskyConsentAuthorizationRejectsUnboundInput(t *testing.T) {
	calls := 0
	attemptID := blueskyConsentAttemptID("synthetic-state")
	starter := blueskyStarterFunc(func(info AuthInfo, mode HandoffMode, target, device string) (BlueskyAuthorization, error) {
		calls++
		if info.DID != "did:plc:bluesky-owner" || info.SessionID != "current-parent" ||
			info.ChildTokenHash != sha256.Sum256([]byte("current-child")) ||
			mode != HandoffVerifiedLink || target != "" || device != "current-device" {
			t.Fatal("wrong owner authorization binding")
		}
		return BlueskyAuthorization{AuthURL: "https://auth.example/authorize", AttemptID: attemptID}, nil
	})
	handler := BlueskyAuthorizationHandler(starter, false, DefaultWebAppOrigin, nil)
	const path = "/v1/projects/bluesky/authorization"
	for _, test := range []struct {
		path, body, bearer string
		want               int
	}{
		{path, `{"handoffMode":"verified_link"}`, "current-child", 200},
		{path, `{"handoffMode":"verified_link","did":"did:plc:someone-else"}`, "current-child", 400},
		{path, `{"handoffMode":"verified_link","caption":"private-draft"}`, "current-child", 400},
		{path, `{"handoffMode":"browser","browserRedirectUri":"https://malicious.example/auth/browser/complete"}`, "current-child", 400},
		{path, `{"handoffMode":"loopback","loopbackRedirectUri":"https://malicious.example/"}`, "current-child", 400},
		{path, `{"handoffMode":"dev_scheme"}`, "current-child", 400},
		{path + "?state=unbound", `{"handoffMode":"verified_link"}`, "current-child", 400},
		{path, `{"handoffMode":"verified_link"}`, "another-child", 401},
	} {
		r := blueskyConsentRequest("POST", test.path, test.body)
		r.Header.Set("Authorization", "Bearer "+test.bearer)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != test.want {
			t.Fatalf("status=%d want=%d body=%s", w.Code, test.want, w.Body.String())
		}
		if w.Code == 200 && (w.Header().Get("Cache-Control") != "no-store" || !strings.Contains(w.Body.String(), `"authUrl":"https://auth.example/authorize"`) ||
			!strings.Contains(w.Body.String(), `"attemptId":"`+attemptID+`"`) || strings.Contains(w.Body.String(), "synthetic-state")) {
			t.Fatal("authorization response missing its URL or attempt binding, or cacheable")
		}
	}
	if calls != 1 {
		t.Fatalf("provider authorization starts: %d", calls)
	}
}

func TestBlueskyConsentNativeFailureReturnsOnlyTheBoundOutcome(t *testing.T) {
	handler := &HTTPHandlers{LoginCompleteURL: "https://app.craftsky.social/auth/complete", AllowDevScheme: true}
	const oauthState = "private-provider-state"
	attemptID := blueskyConsentAttemptID(oauthState)
	for _, test := range []struct {
		mode   HandoffMode
		target string
		want   string
	}{
		{HandoffVerifiedLink, "", "https://app.craftsky.social/auth/complete?attemptId=" + attemptID + "&amp;error=bluesky_consent_denied"},
		{HandoffDevScheme, "", "?attemptId=" + attemptID},
		{HandoffLoopback, "http://127.0.0.1:8496/callback", `{error: "bluesky_consent_denied", attemptId: "` + attemptID + `"}`},
	} {
		t.Run(string(test.mode), func(t *testing.T) {
			meta := AuthRequestMetadata{
				Purpose: BlueskyCrossPostOAuthPurpose, Owner: "did:plc:bluesky-owner", OwnerGeneration: 1, AuthEpoch: 1,
				HandoffMode: test.mode, LoopbackURI: test.target, DeviceID: "current-device",
				BlueskyParentSessionID: "current-parent", BlueskyChildTokenHash: make([]byte, 32),
				RequestState: AuthRequestReady, ExpiresAt: time.Now().Add(time.Minute),
				ResourceServerOrigin: "https://pds.example", AuthorizationServerIssuer: "https://auth.example",
			}
			w := httptest.NewRecorder()
			failure := newBlueskyConsentFailure(meta, oauthState, "access_denied", errors.New("private-provider-detail"))
			if !handler.renderBlueskyConsentFailure(w, failure) || !strings.Contains(w.Body.String(), test.want) ||
				!strings.Contains(w.Body.String(), blueskyConsentDenied) ||
				strings.Contains(w.Body.String(), oauthState) || strings.Contains(w.Body.String(), "private-provider-detail") ||
				strings.Contains(w.Body.String(), "current-parent") {
				t.Fatal("native completion did not carry the bounded failure outcome")
			}
		})
	}
}

func blueskyConsentRequest(method, path, body string) *http.Request {
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	r.Header.Set("Authorization", "Bearer current-child")
	ctx := ctxkeys.WithDID(r.Context(), "did:plc:bluesky-owner")
	ctx = ctxkeys.WithOAuthSessionID(ctx, "current-parent")
	ctx = ctxkeys.WithDeviceID(ctx, "current-device")
	ctx = ctxkeys.WithChildTokenHash(ctx, sha256.Sum256([]byte("current-child")))
	return r.WithContext(ctx)
}
