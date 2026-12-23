package api

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"

	"social.craftsky/appview/internal/accountdeletion"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
)

func CreateAccountDeletionIntentHandler(service accountdeletion.Service, browserOrigins ...string) http.Handler {
	webAppOrigin := auth.DefaultWebAppOrigin
	if len(browserOrigins) > 0 {
		webAppOrigin = browserOrigins[0]
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		runID := middleware.GetRunID(r.Context())
		owner, ok := accountDeletionScope(w, r)
		if !ok {
			return
		}
		if service == nil {
			envelope.WriteError(w, http.StatusServiceUnavailable, "account_deletion_unavailable", "account deletion is unavailable", runID, nil)
			return
		}
		deviceID, ok := middleware.GetDeviceID(r.Context())
		if !ok || deviceID == "" {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "device identity is required", runID, nil)
			return
		}
		var body struct {
			NativeSession      bool   `json:"nativeSession,omitempty"`
			BrowserRedirectURI string `json:"browserRedirectUri,omitempty"`
		}
		if r.Body != nil && r.ContentLength != 0 {
			decoder := json.NewDecoder(r.Body)
			decoder.DisallowUnknownFields()
			err := decoder.Decode(&body)
			if !errors.Is(err, io.EOF) && (err != nil || !errors.Is(decoder.Decode(&struct{}{}), io.EOF)) {
				envelope.WriteError(w, 400, "invalid_request", "invalid account deletion request", runID, nil)
				return
			}
		}
		if body.BrowserRedirectURI != "" && (body.NativeSession || auth.ValidateBrowserCompletionURI(body.BrowserRedirectURI, webAppOrigin, auth.BrowserDeletionCompletionPath) != nil) {
			envelope.WriteError(w, 400, "invalid_request", "invalid browser account deletion handoff", runID, nil)
			return
		}
		result, err := service.CreateIntent(r.Context(), accountdeletion.CreateIntentParams{
			Owner:              owner,
			DeviceID:           deviceID,
			BrowserRedirectURI: body.BrowserRedirectURI,
			NativeSession:      body.NativeSession,
		})
		if err != nil {
			writeAccountDeletionError(w, r, err, "account.deletion.intent")
			return
		}
		envelope.WriteJSON(w, http.StatusCreated, result)
	})
}

func AcceptAccountDeletionHandler(service accountdeletion.Service) http.Handler {
	type requestBody struct {
		ReauthProof     string     `json:"reauthProof"`
		ConfirmationDID syntax.DID `json:"confirmationDid"`
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		runID := middleware.GetRunID(r.Context())
		owner, ok := accountDeletionScope(w, r)
		if !ok {
			return
		}
		jobID := r.PathValue("jobId")
		if _, err := uuid.Parse(jobID); err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid account deletion request", runID, nil)
			return
		}
		var body requestBody
		decoder := json.NewDecoder(r.Body)
		decoder.DisallowUnknownFields()
		if decoder.Decode(&body) != nil || body.ReauthProof == "" || body.ConfirmationDID == "" {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid account deletion request", runID, nil)
			return
		}
		if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid account deletion request", runID, nil)
			return
		}
		if service == nil {
			envelope.WriteError(w, http.StatusServiceUnavailable, "account_deletion_unavailable", "account deletion is unavailable", runID, nil)
			return
		}
		err := service.Accept(r.Context(), accountdeletion.AcceptParams{
			JobID:           jobID,
			Owner:           owner,
			ReauthProof:     body.ReauthProof,
			ConfirmationDID: body.ConfirmationDID,
		})
		if err != nil {
			writeAccountDeletionError(w, r, err, "account.deletion.accept")
			return
		}
		w.WriteHeader(http.StatusAccepted)
	})
}

func CancelAccountDeletionIntentHandler(service accountdeletion.Service) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		runID := middleware.GetRunID(r.Context())
		owner, ok := accountDeletionScope(w, r)
		if !ok {
			return
		}
		jobID := r.PathValue("jobId")
		if _, err := uuid.Parse(jobID); err != nil {
			envelope.WriteError(w, http.StatusBadRequest, "invalid_request", "invalid account deletion request", runID, nil)
			return
		}
		if service == nil {
			envelope.WriteError(w, http.StatusServiceUnavailable, "account_deletion_unavailable", "account deletion is unavailable", runID, nil)
			return
		}
		if err := service.CancelIntent(r.Context(), jobID, owner); err != nil {
			writeAccountDeletionError(w, r, err, "account.deletion.cancel")
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
}

func accountDeletionScope(w http.ResponseWriter, r *http.Request) (owner syntax.DID, ok bool) {
	did, didOK := middleware.GetDID(r.Context())
	if !didOK || did == "" {
		envelope.WriteError(w, http.StatusInternalServerError, "missing_authenticated_scope", "authenticated account scope missing", middleware.GetRunID(r.Context()), nil)
		return "", false
	}
	return did, true
}

func writeAccountDeletionError(w http.ResponseWriter, r *http.Request, err error, operation string) {
	runID := middleware.GetRunID(r.Context())
	switch {
	case errors.Is(err, accountdeletion.ErrReauthenticationRequired):
		envelope.WriteError(w, http.StatusUnauthorized, "reauthentication_required", "fresh account reauthentication is required", runID, nil)
	case errors.Is(err, accountdeletion.ErrConfirmationDIDMismatch):
		envelope.WriteError(w, http.StatusBadRequest, "confirmation_did_mismatch", "confirmation DID does not match", runID, nil)
	case errors.Is(err, accountdeletion.ErrDeletionAlreadyPending):
		envelope.WriteError(w, http.StatusConflict, "deletion_already_pending", "account deletion is already pending", runID, nil)
	case errors.Is(err, accountdeletion.ErrIdentityUnavailable):
		observability.ReportRequestFailure(r.Context(), err, operation, "identity")
		envelope.WriteError(w, http.StatusServiceUnavailable, "identity_unavailable", "identity verification is temporarily unavailable", runID, nil)
	case errors.Is(err, accountdeletion.ErrPointOfNoReturn):
		envelope.WriteError(w, http.StatusConflict, "deletion_already_accepted", "account deletion has already been accepted", runID, nil)
	case errors.Is(err, accountdeletion.ErrProviderBillingMustBeResolved):
		envelope.WriteError(w, http.StatusConflict, "provider_billing_must_be_resolved", "Resolve provider billing and refresh subscription status before deleting this account.", runID, nil)
	default:
		observability.ReportRequestFailure(r.Context(), err, operation, "store")
		envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "account deletion operation failed", runID, nil)
	}
}
