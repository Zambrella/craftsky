package revenuecat

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	"social.craftsky/appview/internal/subscriptions"
	"social.craftsky/appview/internal/testdb"
)

func TestAppleSandboxWebhookReconcilesTestFlightAccess(t *testing.T) {
	ctx := t.Context()
	pool := testdb.WithMigratedSchema(t)
	store := subscriptions.NewStore(pool)
	const owner = "did:plc:testflight-subscriber"
	testdb.InsertActiveOwners(t, pool, owner)
	account, _, err := store.EnsureAccount(ctx, owner)
	if err != nil {
		t.Fatal(err)
	}
	catalog, err := subscriptions.NewCatalog(subscriptions.CatalogConfig{
		ProjectID: "project", AppIDs: []string{"app-ios"},
		Products: map[string]subscriptions.ProductMapping{"business": {AppID: "app-ios", Tier: subscriptions.TierBusiness}},
	})
	if err != nil {
		t.Fatal(err)
	}
	var body string
	client, err := NewClient(ClientConfig{BaseURL: "https://revenuecat.invalid/v2", APIKey: "fixture", ProjectID: "project"}, &http.Client{
		Transport: responseTransport(func(request *http.Request) *http.Response {
			if request.URL.Query().Has("environment") {
				t.Fatal("reconciliation must fetch both provider environments")
			}
			return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(body)), Header: make(http.Header)}
		}),
	})
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC()
	reconciler := subscriptions.NewReconciler(store, client, catalog, time.Minute, func() time.Time { return now })
	const auth = "fixture-authorization"
	const secret = "fixture-signing-secret"
	handler, err := NewWebhookHandler(WebhookConfig{
		Authorization: auth, SigningSecret: secret, BodyLimit: 1024,
		IngressDeadline: time.Second, SignatureTolerance: time.Minute,
	}, store, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}

	for _, step := range []struct {
		event, status string
		tier          subscriptions.Tier
		wantAccess    bool
	}{
		{"INITIAL_PURCHASE", "active", subscriptions.TierBusiness, true},
		{"RENEWAL", "active", subscriptions.TierBusiness, true},
		{"EXPIRATION", "expired", subscriptions.TierFree, false},
	} {
		t.Run(step.event, func(t *testing.T) {
			now = now.Add(time.Minute)
			timestamp := strconv.FormatInt(now.Unix(), 10)
			event := fmt.Sprintf(`{"api_version":"1.0","event":{"id":%q,"type":%q,"app_user_id":%q,"environment":"SANDBOX","store":"APP_STORE","event_timestamp_ms":%d}}`,
				step.event, step.event, account.RevenueCatAppUserID.String(), now.UnixMilli())
			mac := hmac.New(sha256.New, []byte(secret))
			_, _ = mac.Write([]byte(timestamp + "." + event))
			request := httptest.NewRequest(http.MethodPost, "/integrations/revenuecat/webhook", strings.NewReader(event))
			request.Header.Set("Authorization", auth)
			request.Header.Set("X-RevenueCat-Webhook-Signature", "t="+timestamp+",v1="+hex.EncodeToString(mac.Sum(nil)))
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if response.Code != http.StatusOK {
				t.Fatalf("webhook response = %d: %s", response.Code, response.Body.String())
			}
			periodEnd := now.Truncate(time.Millisecond)
			if step.wantAccess {
				periodEnd = periodEnd.Add(time.Hour)
			}
			body = fmt.Sprintf(`{"items":[{"id":"sub-testflight","product_id":"business","store":"app_store","environment":"sandbox","status":%q,"gives_access":%t,"pending_payment":false,"current_period_ends_at":%d}]}`,
				step.status, step.wantAccess, periodEnd.UnixMilli())
			if processed, err := reconciler.ProcessOne(ctx); !processed || err != nil {
				t.Fatalf("reconciliation = %t, error %v", processed, err)
			}
			access, err := store.SelfAccess(ctx, owner, now)
			if err != nil || access.EffectiveTier != step.tier || access.GivesAccess != step.wantAccess {
				t.Fatalf("effective access = %+v, error %v", access, err)
			}
			if access.AccessEndsAt == nil || !access.AccessEndsAt.Equal(periodEnd) {
				t.Fatalf("access period ends at %v, want %v", access.AccessEndsAt, periodEnd)
			}
			state, err := store.OwnerState(ctx, owner, now)
			if err != nil || len(state.Subscriptions) != 1 || len(state.Licenses) != 1 || state.Subscriptions[0].Status != step.status || state.Subscriptions[0].GivesAccess != step.wantAccess {
				t.Fatalf("owner billing state = %+v, error %v", state, err)
			}
			var environment string
			if err := pool.QueryRow(ctx, `SELECT environment FROM provider_subscriptions WHERE revenuecat_subscription_id='sub-testflight'`).Scan(&environment); err != nil || environment != "sandbox" {
				t.Fatalf("stored provider environment = %q, error %v", environment, err)
			}
		})
	}
}
