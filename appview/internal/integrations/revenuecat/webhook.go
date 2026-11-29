package revenuecat

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log/slog"
	"net/http"
	"os"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/google/uuid"

	"social.craftsky/appview/internal/ctxkeys"
	"social.craftsky/appview/internal/subscriptions"
)

type WebhookConfig struct {
	Authorization             string
	SigningSecret             string
	SkipSignatureVerification bool
	BodyLimit                 int64
	IngressDeadline           time.Duration
	SignatureTolerance        time.Duration
	Observer                  WebhookObserver
}

type WebhookObserver interface {
	ObserveRevenueCatWebhook(context.Context, string, time.Duration)
}

type EventStore interface {
	AcceptRevenueCatEvent(context.Context, subscriptions.RevenueCatEvent, time.Time) (bool, error)
}

func NewWebhookHandler(config WebhookConfig, store EventStore, now func() time.Time) (http.Handler, error) {
	if config.Authorization == "" || config.BodyLimit <= 0 ||
		config.IngressDeadline <= 0 || config.IngressDeadline > 10*time.Second ||
		(!config.SkipSignatureVerification && (config.SigningSecret == "" || config.SignatureTolerance <= 0)) ||
		store == nil || now == nil {
		return nil, errors.New("invalid RevenueCat webhook configuration")
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx, cancel := context.WithTimeout(r.Context(), config.IngressDeadline)
		defer cancel()
		r = r.WithContext(ctx)
		started := time.Now()
		observe := func(outcome string) {
			if config.Observer != nil {
				config.Observer.ObserveRevenueCatWebhook(r.Context(), outcome, time.Since(started))
			}
		}
		if err := verifyWebhookAuthorization(r.Header, config.Authorization); err != nil {
			w.Header().Set("Connection", "close")
			observe("authentication_failed")
			http.Error(w, "authentication failed", http.StatusUnauthorized)
			return
		}
		controller := http.NewResponseController(w)
		deadline, _ := ctx.Deadline()
		if err := controller.SetReadDeadline(deadline); err != nil {
			stopDeadlineClose := context.AfterFunc(ctx, func() { _ = r.Body.Close() })
			defer stopDeadlineClose()
		} else {
			defer func() { _ = controller.SetReadDeadline(time.Time{}) }()
		}
		body, err := io.ReadAll(io.LimitReader(r.Body, config.BodyLimit+1))
		if err != nil {
			w.Header().Set("Connection", "close")
			if errors.Is(ctx.Err(), context.DeadlineExceeded) || errors.Is(err, os.ErrDeadlineExceeded) {
				observe("deadline_exceeded")
				http.Error(w, "temporarily unavailable", http.StatusServiceUnavailable)
				return
			}
			observe("malformed")
			http.Error(w, "invalid request", http.StatusBadRequest)
			return
		}
		if int64(len(body)) > config.BodyLimit {
			w.Header().Set("Connection", "close")
			observe("oversized")
			http.Error(w, "request too large", http.StatusRequestEntityTooLarge)
			return
		}
		if errors.Is(ctx.Err(), context.DeadlineExceeded) {
			observe("deadline_exceeded")
			http.Error(w, "temporarily unavailable", http.StatusServiceUnavailable)
			return
		}
		acceptedAt := now()
		if !config.SkipSignatureVerification {
			if err := verifyWebhookSignature(r.Header, body, config.SigningSecret, acceptedAt, config.SignatureTolerance); err != nil {
				observe("authentication_failed")
				http.Error(w, "authentication failed", http.StatusUnauthorized)
				return
			}
		}
		var envelope struct {
			APIVersion string `json:"api_version"`
			Event      struct {
				ID                string   `json:"id"`
				Type              string   `json:"type"`
				AppUserID         string   `json:"app_user_id"`
				OriginalAppUserID string   `json:"original_app_user_id"`
				TransferredFrom   []string `json:"transferred_from"`
				TransferredTo     []string `json:"transferred_to"`
				RedeemedFrom      []string `json:"redeemed_from"`
				RedeemedBy        []string `json:"redeemed_by"`
				EventTimestampMS  int64    `json:"event_timestamp_ms"`
			} `json:"event"`
		}
		if json.Unmarshal(body, &envelope) != nil || envelope.APIVersion == "" ||
			strings.TrimSpace(envelope.Event.ID) == "" || strings.TrimSpace(envelope.Event.Type) == "" ||
			utf8.RuneCountInString(envelope.Event.Type) > 128 ||
			envelope.Event.EventTimestampMS <= 0 {
			observe("malformed")
			http.Error(w, "invalid request", http.StatusBadRequest)
			return
		}
		event := envelope.Event
		if event.Type == "TEST" {
			observe("accepted")
			w.WriteHeader(http.StatusOK)
			return
		}
		// These IDs are only reconciliation signals. The provider's owner
		// snapshots and AppView's ownership records determine access.
		var ids []string
		switch event.Type {
		case "TRANSFER":
			ids = append(event.TransferredFrom, event.TransferredTo...)
		case "PURCHASE_REDEEMED":
			ids = append(event.RedeemedFrom, event.RedeemedBy...)
		default:
			ids = []string{event.AppUserID, event.OriginalAppUserID}
		}
		customerIDs := make([]uuid.UUID, 0, len(ids))
		for _, id := range ids {
			if customerID, err := uuid.Parse(id); err == nil && customerID != uuid.Nil {
				customerIDs = append(customerIDs, customerID)
			}
		}
		accepted, err := store.AcceptRevenueCatEvent(ctx, subscriptions.RevenueCatEvent{
			ID: event.ID, Type: event.Type, CustomerIDs: customerIDs,
			OccurredAt: time.UnixMilli(event.EventTimestampMS).UTC(),
		}, acceptedAt)
		if err != nil {
			fields := map[string]any{"component": "revenuecat_webhook", "operation": "revenuecat.webhook", "failure_stage": "store", "result": "error", "http_status": http.StatusServiceUnavailable}
			attrs := ctxkeys.DiagnosticFailureAttrs(ctx, err, fields)
			for key, value := range fields {
				attrs = append(attrs, slog.Any(key, value))
			}
			if runID := ctxkeys.GetRunID(ctx); runID != "" {
				attrs = append(attrs, slog.String("run_id", runID))
			}
			slog.Default().LogAttrs(ctx, slog.LevelError, "RevenueCat webhook persistence failed", attrs...)
			observe("store_error")
			http.Error(w, "temporarily unavailable", http.StatusServiceUnavailable)
			return
		}
		if accepted {
			observe("accepted")
		} else {
			observe("duplicate")
		}
		w.WriteHeader(http.StatusOK)
	}), nil
}
