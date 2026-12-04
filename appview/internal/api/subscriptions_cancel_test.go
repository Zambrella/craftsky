package api_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/subscriptions"
)

type cancellationStore struct {
	owner syntax.DID
	calls int
	err   error
}

func (s *cancellationStore) CancelPendingWebCheckout(_ context.Context, owner syntax.DID, _ time.Time) error {
	s.owner = owner
	s.calls++
	return s.err
}

func TestCancelCheckoutReportsProviderUnavailable(t *testing.T) {
	store := &cancellationStore{err: subscriptions.ErrWebCheckoutUnavailable}
	request := httptest.NewRequest(http.MethodPost, "/v1/billing/web-checkout/cancel", nil)
	request = request.WithContext(middleware.WithDID(request.Context(), syntax.DID("did:plc:owner")))
	response := httptest.NewRecorder()
	api.CancelPendingWebCheckoutHandler(store, time.Now).ServeHTTP(response, request)
	if response.Code != http.StatusServiceUnavailable || !strings.Contains(response.Body.String(), `"error":"web_checkout_unavailable"`) {
		t.Fatalf("cancel response status=%d body=%s", response.Code, response.Body)
	}
}
func TestCancelCheckoutUsesOnlyAuthenticatedScope(t *testing.T) {
	for _, body := range []string{"", `{"sessionId":"other-session"}`} {
		t.Run(body, func(t *testing.T) {
			store := &cancellationStore{}
			request := httptest.NewRequest(http.MethodPost, "/v1/billing/web-checkout/cancel", strings.NewReader(body))
			request = request.WithContext(middleware.WithDID(request.Context(), syntax.DID("did:plc:owner")))
			response := httptest.NewRecorder()
			api.CancelPendingWebCheckoutHandler(store, time.Now).ServeHTTP(response, request)
			if body == "" {
				if response.Code != 200 || store.calls != 1 || store.owner != "did:plc:owner" {
					t.Fatal("wrong cancellation scope")
				}
			} else if response.Code != 400 || store.calls != 0 {
				t.Fatal("accepted caller-chosen session")
			}
		})
	}
}
