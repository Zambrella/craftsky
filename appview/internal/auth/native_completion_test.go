package auth

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"social.craftsky/appview/internal/ctxkeys"
	"strings"
	"testing"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"social.craftsky/appview/internal/testlog"
)

func TestNativeCompletion(t *testing.T) {
	for _, path := range []string{"/auth/complete?code=opaque", "/account-deletion/reauth-complete?job-id=job&proof=opaque", "/auth/complete?error=registration_incomplete"} {
		target := "https://app.craftsky.social" + path
		w := httptest.NewRecorder()
		if err := renderCallbackHTML(w, callbackPageData{Native: true, DeepLinkURL: target}); err != nil {
			t.Fatal(err)
		}
		if w.Code != 303 || w.Header().Get("Location") != target || w.Body.Len() != 0 || w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("Referrer-Policy") != "no-referrer" {
			t.Fatal("invalid native return")
		}
	}
	if validHandoffDestination(HandoffNative, "https://other.example") || !validHandoffDestination(HandoffNative, "") {
		t.Fatal("native destination must be server selected")
	}
}

func TestNativeCallbackUsesPurposeSpecificReturn(t *testing.T) {
	const origin = "https://app.craftsky.social"
	owner := syntax.DID("did:plc:native")
	for _, purpose := range []OAuthPurpose{LoginOAuthPurpose, RegistrationOAuthPurpose, ChatOAuthPurpose, BlueskyCrossPostOAuthPurpose, AccountDeletionOAuthPurpose} {
		t.Run(string(purpose), func(t *testing.T) {
			job := uuid.New()
			h := &HTTPHandlers{
				Logger: testlog.Discard(), LoginCompleteURL: origin + "/auth/complete", DeletionCompleteURL: origin + "/account-deletion/reauth-complete",
				OAuthFlow: &recordingDeletionOAuthFlow{result: OAuthCallbackResult{
					Handle:   syntax.Handle("alice.example"),
					Metadata: AuthRequestMetadata{Purpose: purpose, Owner: owner, HandoffMode: HandoffNative, JobID: job, DeviceID: "device"},
					Attempt:  CallbackAttempt{Owner: owner, OwnerGeneration: 1, AuthEpoch: 1, Purpose: purpose, State: "state", AttemptID: uuid.New()},
				}},
				NewPendingPDSClient: func(context.Context, CallbackAttempt) (PDSClient, error) { return devSchemePDSClient{}, nil },
				OnboardingProfile:   devSchemeOnboardingWriter{}, Handoffs: &fakeHandoffCoordinator{},
				DeletionOAuthCallbacks: &recordingDeletionOAuthCallbacks{metadata: AccountDeletionAuthRequest{Purpose: AccountDeletionOAuthPurpose, JobID: "job", Owner: owner}},
			}
			w := httptest.NewRecorder()
			h.CallbackHandler().ServeHTTP(w, httptest.NewRequest("GET", "/oauth/callback?state=state&code=provider-code&redirect_uri=https://other.example", nil))
			expected := origin + "/auth/complete?code=callback-code"
			if purpose == AccountDeletionOAuthPurpose {
				expected = origin + "/account-deletion/reauth-complete?job-id=job&proof=proof-secret"
			}
			if w.Code != 303 || w.Header().Get("Location") != expected || w.Body.Len() != 0 {
				t.Fatalf("unexpected callback response, status %d", w.Code)
			}
		})
	}
}

func TestProviderDenialNamesActionWithoutProviderData(t *testing.T) {
	for purpose, want := range map[OAuthPurpose]string{LoginOAuthPurpose: "Sign-in was declined", ChatOAuthPurpose: "Messaging permission was declined", AccountDeletionOAuthPurpose: "Account verification was declined"} {
		h := HTTPHandlers{OAuthFlow: &recordingDeletionOAuthFlow{err: &authorizationDenied{purpose: purpose, cause: providerCallbackDiagnostic("access_denied")}}}
		w := httptest.NewRecorder()
		h.CallbackHandler().ServeHTTP(w, httptest.NewRequest("GET", "/oauth/callback?error_description=secret-canary", nil))
		if w.Code != 400 || !strings.Contains(w.Body.String(), want) || strings.Contains(w.Body.String(), "secret-canary") {
			t.Fatalf("invalid denial page for %s", purpose)
		}
	}
}

func TestNativeStartDoesNotAcceptClientDestinations(t *testing.T) {
	for _, registration := range []bool{false, true} {
		for _, field := range []string{"", "browserRedirectUri", "loopbackRedirectUri"} {
			flow := &browserFlowRecorder{}
			h := HTTPHandlers{Logger: testlog.Discard(), OAuthFlow: flow}
			body := map[string]string{"handoffMode": "native_session"}
			handler := h.RegistrationHandler()
			if !registration {
				body["handle"] = "alice.example"
				handler = h.LoginHandler()
			}
			if field != "" {
				body[field] = "https://other.example"
			}
			raw, _ := json.Marshal(body)
			req := httptest.NewRequest("POST", "/", strings.NewReader(string(raw)))
			w := httptest.NewRecorder()
			handler.ServeHTTP(w, req.WithContext(ctxkeys.WithDeviceID(req.Context(), "device")))
			if field == "" {
				if w.Code != 200 || flow.mode != HandoffNative || flow.target != "" {
					t.Fatal("native request did not reach OAuth")
				}
			} else if w.Code != 400 || flow.calls != 0 {
				t.Fatalf("accepted %s", field)
			}
		}
	}
}
