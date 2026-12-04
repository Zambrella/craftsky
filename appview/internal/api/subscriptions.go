package api

import (
	"context"
	"errors"
	"io"
	"net/http"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/subscriptions"
)

type BillingAccountStore interface {
	EnsureAccount(context.Context, syntax.DID) (subscriptions.BillingAccount, bool, error)
	OwnerAccount(context.Context, syntax.DID) (subscriptions.BillingAccount, error)
	OwnerState(context.Context, syntax.DID, time.Time) (subscriptions.BillingState, error)
	RequestReconciliation(context.Context, uuid.UUID, time.Time) error
}

type SubscriptionAccessStore interface {
	SelfAccess(context.Context, syntax.DID, time.Time) (subscriptions.SelfAccess, error)
}

type WebPriceStore interface {
	WebPrices(context.Context) ([]subscriptions.WebPrice, error)
}

func GetWebSubscriptionPricesHandler(store WebPriceStore) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if _, ok := subscriptionOwnerScope(w, r); !ok {
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
		defer cancel()
		prices, err := store.WebPrices(ctx)
		if err != nil {
			// Catalog availability is independent of access and billing status.
			envelope.WriteError(w, http.StatusServiceUnavailable, "web_prices_unavailable", "subscription prices are unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		envelope.WriteJSON(w, http.StatusOK, map[string]any{"items": prices})
	})
}

func EnsureBillingAccountHandler(store BillingAccountStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		owner, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		_, created, err := store.EnsureAccount(r.Context(), owner)
		if err != nil {
			writeBillingAccountError(w, r, err)
			return
		}
		status := http.StatusOK
		if created {
			status = http.StatusCreated
		}
		state, err := store.OwnerState(r.Context(), owner, now())
		if err != nil {
			writeBillingAccountError(w, r, err)
			return
		}
		envelope.WriteJSON(w, status, state)
	})
}

func GetBillingAccountHandler(store BillingAccountStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		owner, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		account, err := store.OwnerState(r.Context(), owner, now())
		if err != nil {
			writeBillingAccountError(w, r, err)
			return
		}
		envelope.WriteJSON(w, http.StatusOK, account)
	})
}

func GetSubscriptionAccessHandler(store SubscriptionAccessStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		did, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		access, err := store.SelfAccess(r.Context(), did, now())
		if err != nil {
			observability.ReportRequestFailure(r.Context(), err, "api.GetSubscriptionAccessHandler", "handler")
			envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "subscription access unavailable", middleware.GetRunID(r.Context()), nil)
			return
		}
		envelope.WriteJSON(w, http.StatusOK, access)
	})
}

func RequestSubscriptionReconciliationHandler(store BillingAccountStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		owner, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		account, err := store.OwnerAccount(r.Context(), owner)
		if err == nil {
			if resolver, ok := store.(interface {
				ResolveWebCheckoutForDeletion(context.Context, syntax.DID, time.Time) error
			}); ok {
				if resolveErr := resolver.ResolveWebCheckoutForDeletion(r.Context(), owner, now()); resolveErr != nil {
					writeBillingAccountError(w, r, resolveErr)
					return
				}
			}
			err = store.RequestReconciliation(r.Context(), account.ID, now())
		}
		if err != nil {
			writeBillingAccountError(w, r, err)
			return
		}
		envelope.WriteJSON(w, http.StatusAccepted, map[string]string{"status": "pending"})
	})
}

func subscriptionOwnerScope(w http.ResponseWriter, r *http.Request) (syntax.DID, bool) {
	// Billing responses can include private customer identifiers and checkout
	// capabilities. Prevent caches from retaining those or stale access state.
	w.Header().Set("Cache-Control", "no-store")
	owner, ok := middleware.GetDID(r.Context())
	if !ok || owner == "" {
		envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_scope", "authenticated account scope missing", middleware.GetRunID(r.Context()), nil)
		return "", false
	}
	return owner, true
}

func writeBillingAccountError(w http.ResponseWriter, r *http.Request, err error) {
	runID := middleware.GetRunID(r.Context())
	if errors.Is(err, ownerlifecycle.ErrOwnerNotActive) || errors.Is(err, ownerlifecycle.ErrGenerationChanged) {
		envelope.WriteError(w, http.StatusNotFound, "profile_not_found", "profile not found", runID, nil)
		return
	}
	if errors.Is(err, subscriptions.ErrBillingAccountNotFound) {
		envelope.WriteError(w, http.StatusNotFound, "billing_account_not_found", "billing account not found", runID, nil)
		return
	}
	observability.ReportRequestFailure(r.Context(), err, "billing.account", "store")
	envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "billing operation failed", runID, nil)
}

type WebSubscriptionCheckoutStore interface {
	WebCheckoutURL(context.Context, syntax.DID, subscriptions.Tier, time.Time) (string, error)
}

func ResumeWebSubscriptionCheckoutHandler(store WebSubscriptionCheckoutStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		owner, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		var body struct {
			Tier         subscriptions.Tier `json:"tier"`
			Presentation string             `json:"presentation"`
		}
		if err := decodeStrictJSONObject(r, &body); err != nil || !body.Tier.Paid() || (body.Presentation != "" && body.Presentation != "embedded") {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "choose a valid subscription tier", middleware.GetRunID(r.Context()), nil)
			return
		}
		var result any
		var err error
		if body.Presentation == "embedded" {
			embedded, ok := store.(interface {
				EmbeddedWebCheckout(context.Context, syntax.DID, subscriptions.Tier, time.Time) (subscriptions.EmbeddedCheckout, error)
			})
			if !ok {
				err = subscriptions.ErrWebCheckoutUnavailable
			} else {
				result, err = embedded.EmbeddedWebCheckout(r.Context(), owner, body.Tier, now())
			}
		} else {
			var destination string
			destination, err = store.WebCheckoutURL(r.Context(), owner, body.Tier, now())
			result = map[string]string{"url": destination}
		}
		if err != nil {
			switch {
			case errors.Is(err, subscriptions.ErrWebCheckoutUnavailable):
				envelope.WriteError(w, http.StatusServiceUnavailable, "web_checkout_unavailable", "web checkout is unavailable", middleware.GetRunID(r.Context()), nil)
			case errors.Is(err, subscriptions.ErrSubscriptionReconciliationRequired):
				envelope.WriteError(w, http.StatusConflict, "subscription_reconciliation_required", "refresh subscription status before checkout", middleware.GetRunID(r.Context()), nil)
			case errors.Is(err, subscriptions.ErrWebCheckoutPending):
				envelope.WriteError(w, http.StatusConflict, "web_checkout_pending", "finish or wait for the existing subscription checkout", middleware.GetRunID(r.Context()), nil)
			case errors.Is(err, subscriptions.ErrSubscriptionAlreadyExists):
				envelope.WriteError(w, http.StatusConflict, "subscription_already_exists", "this account already has a subscription", middleware.GetRunID(r.Context()), nil)
			default:
				writeBillingAccountError(w, r, err)
			}
			return
		}
		envelope.WriteJSON(w, http.StatusOK, result)
	})
}

type WebSubscriptionManagementStore interface {
	WebManagementURL(context.Context, syntax.DID, time.Time) (string, error)
}

func CreateWebSubscriptionManagementHandler(store WebSubscriptionManagementStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		owner, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		// The route accepts no body; server-side identity is the only authority.
		var probe [1]byte
		if r.Body != nil {
			n, err := r.Body.Read(probe[:])
			if n != 0 || (err != nil && err != io.EOF) {
				envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "billing management accepts no request body", middleware.GetRunID(r.Context()), nil)
				return
			}
		}
		destination, err := store.WebManagementURL(r.Context(), owner, now())
		if err != nil {
			if errors.Is(err, subscriptions.ErrWebManagementUnavailable) || errors.Is(err, subscriptions.ErrWebCheckoutUnavailable) {
				envelope.WriteError(w, http.StatusServiceUnavailable, "web_management_unavailable", "subscription management is unavailable", middleware.GetRunID(r.Context()), nil)
			} else {
				writeBillingAccountError(w, r, err)
			}
			return
		}
		envelope.WriteJSON(w, http.StatusOK, map[string]string{"url": destination})
	})
}

type WebCheckoutCancellationStore interface {
	CancelPendingWebCheckout(context.Context, syntax.DID, time.Time) error
}

func CancelPendingWebCheckoutHandler(store WebCheckoutCancellationStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		owner, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		var probe [1]byte
		if r.Body != nil {
			n, err := r.Body.Read(probe[:])
			if n != 0 || (err != nil && err != io.EOF) {
				envelope.WriteError(w, 400, "invalid_request", "checkout cancellation accepts no request body", middleware.GetRunID(r.Context()), nil)
				return
			}
		}

		if err := store.CancelPendingWebCheckout(r.Context(), owner, now()); err != nil {
			switch {
			case errors.Is(err, subscriptions.ErrSubscriptionAlreadyExists):
				envelope.WriteError(w, http.StatusConflict, "subscription_already_exists", "payment already completed; refresh subscription status", middleware.GetRunID(r.Context()), nil)
			case errors.Is(err, subscriptions.ErrWebCheckoutUnavailable):
				envelope.WriteError(w, http.StatusServiceUnavailable, "web_checkout_unavailable", "checkout cancellation is unavailable", middleware.GetRunID(r.Context()), nil)
			default:
				writeBillingAccountError(w, r, err)
			}
			return
		}
		envelope.WriteJSON(w, 200, map[string]string{"status": "canceled"})
	})
}

type WebPaywallStore interface {
	PrepareWebPaywall(context.Context, syntax.DID, subscriptions.Tier, time.Time) (subscriptions.WebPaywall, error)
}

func PrepareWebPaywallHandler(store WebPaywallStore, now func() time.Time) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		owner, ok := subscriptionOwnerScope(w, r)
		if !ok {
			return
		}
		var body struct {
			Tier subscriptions.Tier `json:"tier"`
		}
		if err := decodeStrictJSONObject(r, &body); err != nil || !body.Tier.Paid() {
			envelope.WriteError(w, 400, "invalid_request", "choose a valid subscription tier", middleware.GetRunID(r.Context()), nil)
			return
		}
		result, err := store.PrepareWebPaywall(r.Context(), owner, body.Tier, now())
		if err != nil {
			code := "web_checkout_unavailable"
			status := 503
			switch {
			case errors.Is(err, subscriptions.ErrWebCheckoutPending):
				code = "web_checkout_pending"
				status = 409
			case errors.Is(err, subscriptions.ErrSubscriptionAlreadyExists):
				code = "subscription_already_exists"
				status = 409
			case errors.Is(err, subscriptions.ErrSubscriptionReconciliationRequired):
				code = "subscription_reconciliation_required"
				status = 409
			}
			envelope.WriteError(w, status, code, "subscription checkout cannot open yet", middleware.GetRunID(r.Context()), nil)
			return
		}
		envelope.WriteJSON(w, 200, result)
	})
}
