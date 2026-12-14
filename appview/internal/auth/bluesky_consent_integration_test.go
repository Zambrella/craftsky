package auth_test

import (
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/identity"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/ctxkeys"
	"social.craftsky/appview/internal/testdb"
)

// IT-003 / AC-007 to AC-010. Exercise the production PAR, callback, and
// confirmation with a stand-in provider and a real, isolated Postgres schema.
func TestBlueskyConsentBindsSourceAndPreservesGrants(t *testing.T) {
	for _, scenario := range []struct {
		name         string
		failure      string
		providerDeny bool
		wrongSubject bool
		missingGrant bool
		dropGrant    bool
		staleSource  bool
	}{
		{name: "same account granted"},
		{name: "provider denied", providerDeny: true, failure: "bluesky_consent_denied"},
		{name: "wrong subject", wrongSubject: true, failure: "bluesky_consent_unavailable"},
		{name: "missing grant", missingGrant: true, failure: "bluesky_consent_unavailable"},
		{name: "grant lost before confirmation", dropGrant: true},
		{name: "source device changed before confirmation", staleSource: true},
	} {
		t.Run(scenario.name, func(t *testing.T) {
			f := newRecoveryFixture(t)
			const device = "recovery-device"
			source := sha256.Sum256([]byte("old-bearer"))
			chatScope := auth.OptionalChatScopes()[0]
			oldScopes := []string{"atproto", chatScope}
			if _, err := f.pool.Exec(t.Context(), `UPDATE oauth_sessions SET data=jsonb_build_object('scopes',$2::text[])
				WHERE account_did=$1 AND session_id='old-parent'`, f.owner, oldScopes); err != nil {
				t.Fatal(err)
			}
			if _, err := f.pool.Exec(t.Context(), `UPDATE craftsky_sessions SET last_device_id=$2 WHERE token_hash=$1`, source[:], device); err != nil {
				t.Fatal(err)
			}
			grant := append(slices.Clone(oldScopes), auth.BlueskyPostCreateScope)
			if scenario.missingGrant {
				grant = oldScopes
			}
			subject := f.owner
			if scenario.wrongSubject {
				subject = "did:plc:another-account"
			}
			var par url.Values
			parRequests := 0
			tokenRequests := 0
			flow := blueskyTestOAuthFlow(t, f, func(path string, body io.Reader) (int, string, error) {
				switch path {
				case "/par":
					parRequests++
					raw, err := io.ReadAll(body)
					if err != nil {
						return 0, "", err
					}
					par, err = url.ParseQuery(string(raw))
					return http.StatusCreated, fmt.Sprintf(`{"request_uri":"urn:synthetic:consent:%d","expires_in":600}`, parRequests), err
				case "/token":
					tokenRequests++
					raw, err := json.Marshal(oauth.TokenResponse{Subject: subject.String(), Scope: strings.Join(grant, " "), AccessToken: "access", RefreshToken: "refresh"})
					return http.StatusOK, string(raw), err
				default:
					return 0, "", fmt.Errorf("unexpected provider path %q", path)
				}
			})
			browserState := base64.RawURLEncoding.EncodeToString(make([]byte, 32))
			target := auth.DefaultWebAppOrigin + auth.BrowserLoginCompletionPath + "?state=" + browserState
			info := auth.AuthInfo{DID: f.owner, SessionID: "old-parent", ChildTokenHash: source}
			if _, err := flow.StartBlueskyAuthorization(t.Context(), info, auth.HandoffBrowser, target, "wrong-device"); !errors.Is(err, auth.ErrOAuthFlowInvalid) || par != nil {
				t.Fatalf("wrong device reached authorization: %v", err)
			}
			authorization, err := flow.StartBlueskyAuthorization(t.Context(), info, auth.HandoffBrowser, target, device)
			if err != nil {
				t.Fatal(err)
			}
			wantScopes := []string{"atproto", auth.BlueskyPostCreateScope, chatScope}
			if par.Get("login_hint") != f.owner.String() || !slices.Equal(strings.Fields(par.Get("scope")), wantScopes) || par.Get("state") == "" {
				t.Fatalf("unexpected PAR owner or scopes: %s", par.Get("scope"))
			}
			state := par.Get("state")
			fingerprint := sha256.Sum256([]byte(state))
			if authorization.AuthURL == "" || authorization.AttemptID != base64.RawURLEncoding.EncodeToString(fingerprint[:]) {
				t.Fatal("authorization did not bind the opaque attempt ID to the provider request")
			}
			metadata, err := f.store.LoadAuthRequestMetadata(t.Context(), state)
			if err != nil || metadata.Purpose != auth.BlueskyCrossPostOAuthPurpose || metadata.BlueskyParentSessionID != info.SessionID ||
				string(metadata.BlueskyChildTokenHash) != string(source[:]) || metadata.LoopbackURI != target {
				t.Fatalf("consent did not bind the source lease and return: %v", err)
			}

			params := url.Values{"state": {state}, "iss": {"https://auth.example.com"}, "code": {"one-use-code"}}
			if scenario.providerDeny {
				params.Del("code")
				params.Set("error", "access_denied")
				params.Set("error_description", "private-provider-detail")
			}
			httpHandlers := &auth.HTTPHandlers{OAuthFlow: flow, Handoffs: f.handoffs, WebAppOrigin: auth.DefaultWebAppOrigin}
			w := httptest.NewRecorder()
			httpHandlers.CallbackHandler().ServeHTTP(w, httptest.NewRequest("GET", "/oauth/callback?"+params.Encode(), nil))
			location, err := url.Parse(w.Header().Get("Location"))
			if err != nil || w.Code != http.StatusSeeOther || location.Host != "app.craftsky.social" ||
				location.Path != auth.BrowserLoginCompletionPath || location.Query().Get("state") != browserState || location.Query().Has("attemptId") {
				t.Fatalf("unexpected browser callback: %d %v", w.Code, err)
			}
			if _, err := f.children.Lookup(t.Context(), "old-bearer"); err != nil {
				t.Fatalf("initiating ordinary session lost: %v", err)
			}
			if tokenRequests != map[bool]int{true: 0, false: 1}[scenario.providerDeny] {
				t.Fatalf("token endpoint requests: %d", tokenRequests)
			}
			if scenario.failure != "" {
				if location.Query().Get("error") != scenario.failure || location.Query().Has("code") || strings.Contains(location.String(), "private-provider-detail") {
					t.Fatal("failed consent did not produce only a bounded outcome")
				}
				return
			}
			code := location.Query().Get("code")
			exchange, err := exchangeBlueskyConsent(t, httpHandlers, code, device)
			if err != nil || exchange.Purpose != auth.BlueskyCrossPostOAuthPurpose || exchange.SourceTokenHash != base64.RawURLEncoding.EncodeToString(source[:]) ||
				exchange.AttemptID != authorization.AttemptID {
				t.Fatalf("exchange lost source proof or purpose: %v", err)
			}
			replay, err := exchangeBlueskyConsent(t, httpHandlers, code, device)
			if err != nil || replay.AttemptID != exchange.AttemptID || replay.ReceiptID != exchange.ReceiptID || replay.Token != exchange.Token {
				t.Fatalf("exchange retry lost consent binding: %v", err)
			}
			if scenario.dropGrant {
				if _, err := f.pool.Exec(t.Context(), `UPDATE oauth_sessions SET data=jsonb_set(data,'{scopes}','["atproto"]')
					WHERE account_did=$1 AND session_id=$2`, f.owner, state); err != nil {
					t.Fatal(err)
				}
			}
			if scenario.staleSource {
				if _, err := f.pool.Exec(t.Context(), `UPDATE craftsky_sessions SET last_device_id='changed-device' WHERE token_hash=$1`, source[:]); err != nil {
					t.Fatal(err)
				}
			}
			err = f.handoffs.Confirm(t.Context(), exchange.Token, exchange.ReceiptID, device)
			if scenario.dropGrant || scenario.staleSource {
				if !errors.Is(err, auth.ErrHandoffInvalid) {
					t.Fatalf("stale handoff was allowed: %v", err)
				}
				if _, err := f.children.Lookup(t.Context(), exchange.Token); err == nil {
					t.Fatal("unconfirmed replacement token became usable")
				}
				return
			}
			if err != nil {
				t.Fatal(err)
			}
			if _, err := f.children.Lookup(t.Context(), exchange.Token); err != nil {
				t.Fatalf("confirmed replacement unusable: %v", err)
			}
			if f.repositoryJobs != 0 || f.departures != 0 || f.pds.applyCalls != 0 {
				t.Fatal("optional consent caused unrelated onboarding activity")
			}
			if _, err := flow.StartChatAuthorization(t.Context(), auth.AuthInfo{DID: f.owner, SessionID: state}, exchange.Token,
				auth.HandoffBrowser, target, device, nil); err != nil {
				t.Fatalf("start chat consent after Bluesky: %v", err)
			}
			if !auth.HasEffectiveScopes(strings.Fields(par.Get("scope")), []string{auth.BlueskyPostCreateScope}) {
				t.Fatal("subsequent chat consent would drop Bluesky grant")
			}
		})
	}
}

func exchangeBlueskyConsent(t *testing.T, handlers *auth.HTTPHandlers, code, device string) (auth.HandoffExchangeResult, error) {
	t.Helper()
	request := httptest.NewRequestWithContext(ctxkeys.WithDeviceID(t.Context(), device), http.MethodPost,
		"/v1/auth/handoffs/exchange", strings.NewReader(fmt.Sprintf(`{"code":%q}`, code)))
	w := httptest.NewRecorder()
	handlers.HandoffExchangeHandler().ServeHTTP(w, request)
	if w.Code != http.StatusOK || strings.Contains(w.Body.String(), code) {
		t.Fatalf("unexpected or unbounded exchange response: status=%d", w.Code)
	}
	var result auth.HandoffExchangeResult
	err := json.Unmarshal(w.Body.Bytes(), &result)
	return result, err
}

func TestBlueskyConsentMigrationRollbackKeepsOrdinaryRequests(t *testing.T) {
	f := newRecoveryFixture(t)
	now := time.Now().UTC()
	const quarantined = "rollback-quarantined-consent"
	seedRevokedBlueskyCredential(t, f, quarantined, now)
	source := sha256.Sum256([]byte("old-bearer"))
	if _, err := f.pool.Exec(t.Context(), `INSERT INTO oauth_auth_requests(
		state,data,purpose,owner_did,owner_generation,auth_epoch,request_uri,handoff_mode,device_id,
		resource_server_origin,authorization_server_issuer,bluesky_parent_session_id,bluesky_child_token_hash)
		SELECT 'rollback-consent',data,'blueskyCrossPost',owner_did,owner_generation,auth_epoch,'urn:rollback:consent',
			handoff_mode,device_id,resource_server_origin,authorization_server_issuer,'old-parent',$2
		FROM oauth_auth_requests WHERE state=$1`, f.state, source[:]); err != nil {
		t.Fatal(err)
	}
	for _, direction := range []string{"down", "up"} {
		path := "000145_bluesky_cross_post_consent." + direction + ".sql"
		migration, err := testdb.ReadMigration(path)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := f.pool.Exec(t.Context(), string(migration)); err != nil {
			t.Fatalf("apply %s migration: %v", direction, err)
		}
	}
	var loginCount, consentCount int
	if err := f.pool.QueryRow(t.Context(), `SELECT count(*) FILTER (WHERE state=$1 AND purpose='login'),
		count(*) FILTER (WHERE state='rollback-consent') FROM oauth_auth_requests`, f.state).Scan(&loginCount, &consentCount); err != nil {
		t.Fatal(err)
	}
	if loginCount != 1 || consentCount != 0 {
		t.Fatalf("rollback retained %d login and %d unfinished consent requests", loginCount, consentCount)
	}
	var purpose, state string
	err := f.pool.QueryRow(t.Context(), `SELECT request.purpose,request.request_state FROM oauth_auth_requests request
		JOIN oauth_unverified_credentials credential ON credential.request_state=request.state
		WHERE request.state=$1`, quarantined).Scan(&purpose, &state)
	if err != nil || purpose != string(auth.LoginOAuthPurpose) || state != string(auth.AuthRequestCleanupPending) {
		t.Fatalf("rollback lost or reopened quarantined credentials: purpose=%s state=%s err=%v", purpose, state, err)
	}
	assertBlueskyCredentialRevoked(t, f, now)
}

func TestRevokedBlueskyConsentCredentialSurvivesSweepUntilRevoked(t *testing.T) {
	f := newRecoveryFixture(t)
	now := time.Now().UTC()
	const state = "revoked-bluesky-consent"
	seedRevokedBlueskyCredential(t, f, state, now)
	if _, err := f.store.SweepAuthRequests(t.Context(), 10); err != nil {
		t.Fatal(err)
	}
	var retained bool
	if err := f.pool.QueryRow(t.Context(), `SELECT EXISTS(SELECT 1 FROM oauth_unverified_credentials WHERE request_state=$1)`, state).Scan(&retained); err != nil || !retained {
		t.Fatalf("revoked request credential was removed before provider revocation: %v", err)
	}
	assertBlueskyCredentialRevoked(t, f, now)
}

func seedRevokedBlueskyCredential(t *testing.T, f *recoveryFixture, state string, now time.Time) {
	t.Helper()
	source := sha256.Sum256([]byte("old-bearer"))
	old := now.Add(-48 * time.Hour)
	if _, err := f.pool.Exec(t.Context(), `INSERT INTO oauth_auth_requests(
		state,data,purpose,owner_did,owner_generation,auth_epoch,request_uri,handoff_mode,device_id,
		resource_server_origin,authorization_server_issuer,bluesky_parent_session_id,bluesky_child_token_hash,
		request_state,exchange_attempt_id,exchange_started_at,exchange_finished_at,consumed_at)
		SELECT $2,data,'blueskyCrossPost',owner_did,owner_generation,auth_epoch,'urn:fixture:'||$2,
			handoff_mode,device_id,resource_server_origin,authorization_server_issuer,'old-parent',$3,
			'revoked',$4,$5,$5,$5
		FROM oauth_auth_requests WHERE state=$1`, f.state, state, source[:], uuid.New(), old); err != nil {
		t.Fatal(err)
	}
	credential, err := json.Marshal(validOAuthSession(f.owner, state))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := f.pool.Exec(t.Context(), `INSERT INTO oauth_unverified_credentials(request_state,data,status,eligible_at,expires_at,created_at)
		VALUES($1,$2,'held',$3,$4,$3)`, state, credential, now.Add(-time.Minute), now.Add(time.Hour)); err != nil {
		t.Fatal(err)
	}
}

func assertBlueskyCredentialRevoked(t *testing.T, f *recoveryFixture, now time.Time) {
	t.Helper()
	revoker := &blockingCredentialRevoker{}
	processor := newOAuthRevocationProcessor(t, f.pool, revoker, func() time.Time { return now }, 3, time.Minute)
	processed, err := processor.ProcessBatch(t.Context())
	if err != nil || processed != 1 || revoker.calls.Load() != 1 {
		t.Fatalf("cleanup processed %d requests with %d provider calls: %v", processed, revoker.calls.Load(), err)
	}
	var retained int
	if err := f.pool.QueryRow(t.Context(), `SELECT count(*) FROM oauth_unverified_credentials`).Scan(&retained); err != nil || retained != 0 {
		t.Fatalf("cleanup retained %d credentials: %v", retained, err)
	}
}

func blueskyTestOAuthFlow(t *testing.T, f *recoveryFixture, operation func(string, io.Reader) (int, string, error)) *auth.OAuthFlowService {
	t.Helper()
	client := &http.Client{Transport: callbackRoundTripFunc(func(r *http.Request) (*http.Response, error) {
		var body string
		status := http.StatusOK
		switch r.URL.Path {
		case "/.well-known/oauth-protected-resource":
			body = `{"authorization_servers":["https://auth.example.com"]}`
		case "/.well-known/oauth-authorization-server":
			body = `{"issuer":"https://auth.example.com","authorization_endpoint":"https://auth.example.com/authorize","token_endpoint":"https://auth.example.com/token","pushed_authorization_request_endpoint":"https://auth.example.com/par","revocation_endpoint":"https://auth.example.com/revoke","response_types_supported":["code"],"grant_types_supported":["authorization_code","refresh_token"],"code_challenge_methods_supported":["S256"],"token_endpoint_auth_methods_supported":["none","private_key_jwt"],"token_endpoint_auth_signing_alg_values_supported":["ES256"],"scopes_supported":["atproto"],"dpop_signing_alg_values_supported":["ES256"],"authorization_response_iss_parameter_supported":true,"require_pushed_authorization_requests":true,"client_id_metadata_document_supported":true}`
		default:
			var err error
			status, body, err = operation(r.URL.Path, r.Body)
			if err != nil {
				return nil, err
			}
		}
		return &http.Response{StatusCode: status, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	})}
	cfg := oauth.NewPublicConfig("https://appview.example/oauth-client-metadata.json", "https://appview.example/oauth/callback", []string{"atproto"})
	dir := &callbackDirectory{identity: &identity.Identity{DID: f.owner, Handle: syntax.Handle("recover.example"),
		Services: map[string]identity.ServiceEndpoint{"atproto_pds": {Type: "AtprotoPersonalDataServer", URL: "https://pds.example.com"}}}}
	flow, err := auth.NewOAuthFlowService(auth.OAuthFlowServiceOptions{
		App:   &oauth.ClientApp{Config: &cfg, Client: client, Resolver: &oauth.Resolver{Client: client}, Dir: dir},
		Store: f.store, Owners: f.owners, AuthorityVerifier: &fakeOAuthAuthorityVerifier{
			authority: auth.OAuthAuthority{DID: f.owner, PDSOrigin: "https://pds.example.com", IssuerOrigin: "https://auth.example.com"}},
	})
	if err != nil {
		t.Fatal(err)
	}
	return flow
}
