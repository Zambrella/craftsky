package routes

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/accountdeletion"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/testdb"
)

func TestAccountDeletionIntentRouteAcceptsMobileAndBrowserRequests(t *testing.T) {
	const owner = syntax.DID("did:plc:alice")
	const device = "device-alice"
	const origin = "https://app.craftsky.social"
	const callback = origin + "/account-deletion/browser/reauth-complete?state=" + "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
	const browserBody = `{"browserRedirectUri":"` + callback + `"}`
	deps := testDeps()
	authService := &auth.MockAuthService{DefaultDID: owner}
	mux := http.NewServeMux()
	service := &recordingAccountDeletionService{}
	registerAccountDeletionRoutes(accountDeletionRouteBundle{
		mux:          mux,
		service:      service,
		webAppOrigin: origin,
		middleware: v1Middleware{
			member:            func(next http.Handler) http.Handler { return next },
			authCurrentMember: middleware.Authenticated(authService, deps.Logger, middleware.DevAuthPolicy{Mode: middleware.DevAuthDisabled}),
			authRecovery:      middleware.AuthenticatedRecovery(authService, deps.Logger, middleware.DevAuthPolicy{Mode: middleware.DevAuthDisabled}),
			deviceID:          middleware.DeviceID(nil, deps.Logger),
			bodyLimit:         middleware.BodyLimitConfig{DefaultJSONBytes: defaultJSONBodyLimitBytes},
			observer:          observability.New(observability.Config{Env: "test"}),
			suspension:        deps.SuspensionReader,
			eligibility:       deps.EligibilityReader,
		},
	})

	for _, tc := range []struct {
		name, body, wantRedirect, wantError string
		chunked, anonymous                  bool
		wantStatus                          int
	}{
		{name: "mobile empty body", wantStatus: http.StatusCreated},
		{name: "mobile empty chunked body", chunked: true, wantStatus: http.StatusCreated},
		{name: "browser JSON body", body: browserBody, wantRedirect: callback, wantStatus: http.StatusCreated},
		{name: "browser requires a session", body: browserBody, anonymous: true, wantStatus: http.StatusUnauthorized, wantError: "unauthorized"},
		{name: "reject trailing JSON", body: browserBody + `{}`, wantStatus: http.StatusBadRequest, wantError: "invalid_request"},
		{name: "reject oversized chunked body", body: browserBody + strings.Repeat(" ", 4096), chunked: true, wantStatus: http.StatusRequestEntityTooLarge, wantError: "request_body_too_large"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var body io.Reader = strings.NewReader(tc.body)
			if tc.chunked {
				body = io.NopCloser(body)
			}
			request := httptest.NewRequest(http.MethodPost, "/v1/account-deletion/intents", body)
			if tc.chunked {
				request.TransferEncoding = []string{"chunked"}
			}
			if !tc.anonymous {
				request.Header.Set("Authorization", "Bearer session")
			}
			request.Header.Set("Content-Type", "application/json")
			request.Header.Set("X-Craftsky-Device-Id", device)
			before := service.intentCalls
			response := httptest.NewRecorder()
			mux.ServeHTTP(response, request)
			if tc.wantError != "" {
				assertCanonicalDeletionError(t, response, tc.wantStatus, tc.wantError)
				if service.intentCalls != before {
					t.Fatal("rejected request reached the deletion service")
				}
				return
			}
			if response.Code != tc.wantStatus {
				t.Fatalf("status = %d, want %d; body = %s", response.Code, tc.wantStatus, response.Body.String())
			}
			want := accountdeletion.CreateIntentParams{Owner: owner, DeviceID: device, BrowserRedirectURI: tc.wantRedirect}
			if service.intentCalls != before+1 || service.intent != want {
				t.Fatalf("intent calls = %d, params = %+v; want one call with %+v", service.intentCalls-before, service.intent, want)
			}
		})
	}
}

func TestAccountDeletionAcceptanceRouteIsAuthenticatedOwnerScopedAndStrict(t *testing.T) {
	t.Parallel()

	owner := syntax.DID("did:plc:alice")
	pool := testdb.WithSchema(t, `CREATE TABLE craftsky_profiles (did TEXT PRIMARY KEY);`)
	if _, err := pool.Exec(context.Background(), `INSERT INTO craftsky_profiles(did) VALUES($1)`, owner); err != nil {
		t.Fatal(err)
	}
	service := &recordingAccountDeletionService{}
	deps := testDeps()
	deps.DB = pool
	deps.AuthService = &auth.MockAuthService{DefaultDID: owner}
	deps.AccountDeletion = service
	catalogue, err := NewV1Catalogue(V1RoutePolicies(deps.Config.Env, deps.Config))
	if err != nil {
		t.Fatal(err)
	}
	policyMux := NewPolicyMux(http.NewServeMux(), catalogue)
	AddRoutes(context.Background(), policyMux, deps)
	if err := policyMux.Validate(); err != nil {
		t.Fatal(err)
	}
	mux := catalogue.RoutingHandler(policyMux)

	jobID := "10000000-0000-0000-0000-000000000001"
	path := "/v1/account-deletions/" + jobID
	var response *httptest.ResponseRecorder
	for _, body := range []string{
		`{"reauthProof":`,
		`{"reauthProof":"proof","confirmationDid":"did:plc:alice","targetDid":"did:plc:bob"}`,
		`{"reauthProof":"","confirmationDid":"did:plc:alice"}`,
	} {
		response = serveAccountDeletionRequest(mux, path, body, "bearer", "device-alice", "status-token")
		assertCanonicalDeletionError(t, response, http.StatusBadRequest, "invalid_request")
	}
	if service.acceptCalls != 0 {
		t.Fatalf("invalid requests mutated service %d times", service.acceptCalls)
	}

	response = serveAccountDeletionRequest(mux, path, `{"reauthProof":"stale","confirmationDid":"did:plc:alice"}`, "bearer", "device-alice", "status-token")
	assertCanonicalDeletionError(t, response, http.StatusUnauthorized, "reauthentication_required")
	if service.last.Owner != owner {
		t.Fatalf("service owner = %q, want authenticated Alice", service.last.Owner)
	}

	validBody := `{"reauthProof":"proof","confirmationDid":"did:plc:alice"}`
	response = serveAccountDeletionRequest(mux, path, validBody, "bearer", "device-alice", "status-token")
	if response.Code != http.StatusAccepted || response.Body.Len() != 0 {
		t.Fatalf("valid acceptance status = %d body = %s", response.Code, response.Body.String())
	}
	response = serveAccountDeletionRequest(mux, path, validBody, "bearer", "device-alice", "status-token")
	if response.Code != http.StatusAccepted || service.acceptedJobs[jobID] != 2 {
		t.Fatalf("duplicate acceptance status = %d calls = %d body = %s", response.Code, service.acceptedJobs[jobID], response.Body.String())
	}
	if service.last.Owner != owner {
		t.Fatalf("derived acceptance scope = %+v", service.last)
	}

	for _, removed := range []struct {
		method     string
		path       string
		bearer     string
		wantStatus int
	}{
		{method: http.MethodGet, path: path, bearer: "bearer", wantStatus: http.StatusMethodNotAllowed},
		{method: http.MethodPost, path: path + "/retry", bearer: "bearer", wantStatus: http.StatusNotFound},
		{method: http.MethodPost, path: path + "/reauth", bearer: "bearer", wantStatus: http.StatusNotFound},
		// The static recovery route is gone. The generic acceptance pattern
		// may parse "recover" as a job ID, but a former status credential can
		// no longer authorize it as a recovery endpoint.
		{method: http.MethodPost, path: "/v1/account-deletions/recover", wantStatus: http.StatusUnauthorized},
	} {
		request := httptest.NewRequest(removed.method, removed.path, strings.NewReader(`{}`))
		if removed.bearer != "" {
			request.Header.Set("Authorization", "Bearer "+removed.bearer)
		}
		request.Header.Set("X-Craftsky-Device-Id", "device-alice")
		request.Header.Set("X-Craftsky-Deletion-Status", "former-status-token")
		response := httptest.NewRecorder()
		mux.ServeHTTP(response, request)
		if response.Code != removed.wantStatus {
			t.Fatalf("removed endpoint %s %s status=%d want=%d body=%s", removed.method, removed.path, response.Code, removed.wantStatus, response.Body.String())
		}
	}
}

func serveAccountDeletionRequest(mux http.Handler, path, body, bearer, deviceID, statusCapability string) *httptest.ResponseRecorder {
	request := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
	if bearer != "" {
		request.Header.Set("Authorization", "Bearer "+bearer)
	}
	request.Header.Set("X-Craftsky-Device-Id", deviceID)
	request.Header.Set("X-Craftsky-Deletion-Status", statusCapability)
	response := httptest.NewRecorder()
	mux.ServeHTTP(response, request)
	return response
}

func assertCanonicalDeletionError(t *testing.T, response *httptest.ResponseRecorder, status int, code string) {
	t.Helper()
	if response.Code != status {
		t.Fatalf("error status = %d, want %d; body = %s", response.Code, status, response.Body.String())
	}
	var body map[string]any
	if err := json.Unmarshal(response.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode error envelope: %v; body = %s", err, response.Body.String())
	}
	if body["error"] != code || body["message"] == nil || body["requestId"] == nil {
		t.Fatalf("non-canonical error envelope = %#v", body)
	}
	if _, exists := body["request_id"]; exists {
		t.Fatalf("snake_case leaked into error envelope = %#v", body)
	}
}

type recordingAccountDeletionService struct {
	intentCalls  int
	intent       accountdeletion.CreateIntentParams
	acceptCalls  int
	last         accountdeletion.AcceptParams
	acceptedJobs map[string]int
}

func (service *recordingAccountDeletionService) CreateIntent(_ context.Context, params accountdeletion.CreateIntentParams) (accountdeletion.IntentResult, error) {
	service.intentCalls++
	service.intent = params
	return accountdeletion.IntentResult{
		JobID:     "10000000-0000-0000-0000-000000000099",
		AuthURL:   "https://auth.invalid/authorize",
		ExpiresAt: time.Date(2026, 8, 10, 15, 10, 0, 0, time.UTC),
	}, nil
}

func (service *recordingAccountDeletionService) CancelIntent(context.Context, string, syntax.DID) error {
	return nil
}

func (service *recordingAccountDeletionService) Accept(_ context.Context, params accountdeletion.AcceptParams) error {
	service.acceptCalls++
	service.last = params
	if params.ReauthProof == "stale" {
		return accountdeletion.ErrReauthenticationRequired
	}
	if service.acceptedJobs == nil {
		service.acceptedJobs = make(map[string]int)
	}
	service.acceptedJobs[params.JobID]++
	return nil
}

var _ accountdeletion.Service = (*recordingAccountDeletionService)(nil)
