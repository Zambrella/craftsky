package auth_test

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/bluesky-social/indigo/atproto/atcrypto"
	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/ownerlifecycle"
)

// IT-006. The same fenced DPoP transport used for project cross-posts may
// answer a provider's pre-write nonce challenge. An indeterminate write
// response cannot cause another create submission.
func TestBlueskyCreateTransportDoesNotRepeatSubmittedWrites(t *testing.T) {
	for _, test := range []struct {
		name      string
		challenge bool
		status    int
		timeout   bool
	}{
		{name: "nonce then accepted", challenge: true, status: 200},
		{name: "server error after submit", status: 500},
		{name: "timeout after submit", timeout: true},
		{name: "nonce then timeout after submit", challenge: true, timeout: true},
	} {
		t.Run(test.name, func(t *testing.T) {
			pool := withAuthSchema(t)
			owners := newAuthOwnerStore(t, pool)
			storeConfig := testStoreConfig()
			storeConfig.OwnerLifecycles = owners
			store := auth.NewPostgresAuthStore(pool, storeConfig)
			const owner syntax.DID = "did:plc:bluesky-write-owner"
			const sessionID = "bluesky-create-parent"
			const collection = "app.bsky.feed.post"
			const access = "synthetic-bluesky-access"
			const rpcURL = "https://pds.example.com/xrpc/com.atproto.repo.createRecord"
			key, err := atcrypto.GeneratePrivateKeyP256()
			if err != nil {
				t.Fatal(err)
			}
			data := validOAuthSession(owner, sessionID)
			data.Scopes = append(data.Scopes, auth.BlueskyPostCreateScope)
			data.AccessToken, data.RefreshToken = access, "synthetic-bluesky-refresh"
			data.DPoPPrivateKeyMultibase = key.Multibase()
			seedActiveStoredOAuthSession(t, pool, data)

			var requests, submitted int
			var firstProof string
			resource := &http.Client{Transport: callbackRoundTripFunc(func(r *http.Request) (*http.Response, error) {
				requests++
				proof := r.Header.Get("DPoP")
				if r.URL.String() != rpcURL || r.Method != http.MethodPost || r.Header.Get("Authorization") != "DPoP "+access ||
					r.Header.Get("Atproto-Proxy") != "" || proof == "" {
					t.Fatal("create escaped the authenticated owner PDS")
				}
				var request struct {
					Repo       syntax.DID
					Collection string
					Record     struct {
						Type string `json:"$type"`
						Text string
					}
				}
				if err := json.NewDecoder(r.Body).Decode(&request); err != nil || request.Repo != owner ||
					request.Collection != collection || request.Record.Type != collection || request.Record.Text != "caption canary" {
					t.Fatal("create request body changed during dispatch")
				}
				if test.challenge && requests == 1 {
					firstProof = proof
					header := make(http.Header)
					header.Set("WWW-Authenticate", `DPoP error="use_dpop_nonce"`)
					header.Set("DPoP-Nonce", "synthetic-pds-nonce")
					return &http.Response{StatusCode: 401, Header: header, Body: io.NopCloser(strings.NewReader(`{"error":"use_dpop_nonce"}`)), Request: r}, nil
				}
				if test.challenge {
					parts := strings.Split(proof, ".")
					if len(parts) != 3 || proof == firstProof {
						t.Fatal("post-challenge request reused its proof")
					}
					claims, err := base64.RawURLEncoding.DecodeString(parts[1])
					var payload struct{ Nonce string }
					if err != nil || json.Unmarshal(claims, &payload) != nil || payload.Nonce != "synthetic-pds-nonce" {
						t.Fatal("post-challenge proof omitted the provider nonce")
					}
				}
				submitted++
				if test.timeout {
					return nil, context.DeadlineExceeded
				}
				body := `{"uri":"at://did:plc:bluesky-write-owner/app.bsky.feed.post/3ljzfc7ntw22a","cid":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"}`
				if test.status == 500 {
					body = `{"error":"SyntheticServerFailure"}`
				}
				return &http.Response{StatusCode: test.status, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
			})}
			oauthClient := &http.Client{Transport: callbackRoundTripFunc(func(r *http.Request) (*http.Response, error) {
				return nil, errors.New("unexpected OAuth backchannel request")
			})}
			config := oauth.NewPublicConfig("https://appview.example/oauth-client-metadata.json", "https://appview.example/oauth/callback", []string{"atproto"})
			coordinator, err := auth.NewOAuthSessionCoordinator(auth.OAuthSessionCoordinatorOptions{
				App: &oauth.ClientApp{Client: oauthClient, Config: &config}, Store: store, Owners: owners,
				AuthorityVerifier: &fakeOAuthAuthorityVerifier{authority: auth.OAuthAuthority{DID: owner, PDSOrigin: data.HostURL, IssuerOrigin: data.AuthServerURL}},
			})
			if err != nil {
				t.Fatal(err)
			}
			err = coordinator.WithCapabilityEffect(t.Context(), []ownerlifecycle.ExpectedOwner{{Owner: owner, Generation: 1}}, owner, sessionID,
				[]string{auth.BlueskyPostCreateScope}, func(ctx context.Context, session *oauth.ClientSession) error {
					client, err := auth.CapabilityAPIClient(session, resource)
					if err != nil {
						return err
					}
					var receipt struct{ URI, CID string }
					err = client.Post(ctx, "com.atproto.repo.createRecord", map[string]any{
						"repo": owner, "collection": collection, "record": map[string]string{"$type": collection, "text": "caption canary"},
					}, &receipt)
					if test.status == 200 && (receipt.URI == "" || receipt.CID == "") {
						t.Fatal("successful create lost the provider receipt")
					}
					return err
				})
			expectedRequests := 1
			if test.challenge {
				expectedRequests++
			}
			if requests != expectedRequests || submitted != 1 || (err == nil) != (test.status == 200) {
				t.Fatalf("requests=%d, submitted=%d, err=%v", requests, submitted, err)
			}
		})
	}
}
