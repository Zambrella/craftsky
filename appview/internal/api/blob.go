package api

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"social.craftsky/appview/internal/observability"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/federatedhttp"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdseffects"
)

type ImageBlobUploadResponse struct {
	Blob map[string]any `json:"blob"`
	CID  string         `json:"cid"`
	MIME string         `json:"mime"`
	Size int64          `json:"size"`
}

type BlobEffectExecutor interface {
	UploadBlob(context.Context, pdseffects.UploadBlobRequest) (*auth.UploadedBlob, error)
}

type BlobEffectFactory func(context.Context, syntax.DID, string) (BlobEffectExecutor, error)

// ImageBlobUploadHandler serves POST /v1/blobs/images.
func ImageBlobUploadHandler(
	newEffects BlobEffectFactory,
	limits MediaLimits,
	validator ImageValidator,
	logger *slog.Logger,
) http.Handler {
	if validator == nil {
		panic("image validator is required")
	}
	if logger == nil {
		logger = slog.Default()
	}
	limits = normalizeMediaLimits(limits)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		runID := middleware.GetRunID(r.Context())
		did, ok := middleware.GetDID(r.Context())
		if !ok {
			envelope.WriteError(w, http.StatusInternalServerError,
				"internal_error", "no did in context", runID, nil)
			return
		}
		ownerGeneration, ok := requirePDSEffectGeneration(w, r, runID)
		if !ok {
			return
		}
		sessionID, _ := middleware.GetOAuthSessionID(r.Context())
		logger.Debug("blob upload: request started",
			append(pdsLogAttrs(runID, pdsOperationBlobUpload, pdsStageRequestBuild),
				slog.String("content_type", r.Header.Get("Content-Type")),
				slog.Int64("content_length", r.ContentLength))...)

		uploadReq, payload, err := DecodeImageBlobUploadWithLimits(r.Header.Get("Content-Type"), r.Body, limits)
		if err != nil {
			if fe, ok := err.(*FieldError); ok {
				switch fe.Code {
				case "malformed_body":
					envelope.WriteError(w, http.StatusBadRequest,
						"malformed_body", "could not parse body", runID, fe.Fields)
					return
				case "validation_failed":
					envelope.WriteError(w, http.StatusUnprocessableEntity,
						"validation_failed", "validation failed", runID, fe.Fields)
					return
				}
			}
			envelope.WriteError(w, http.StatusBadRequest,
				"malformed_body", "could not parse body", runID, nil)
			return
		}
		logger.Debug("blob upload: validated payload",
			append(pdsLogAttrs(runID, pdsOperationBlobUpload, pdsStageRequestBuild),
				slog.String("content_type", uploadReq.ContentType),
				slog.Int64("size", uploadReq.SizeBytes))...)
		if _, err := validator.Validate(r.Context(), uploadReq.ContentType, payload); err != nil {
			if errors.Is(err, context.Canceled) || errors.Is(err, context.DeadlineExceeded) {
				return
			}
			if errors.Is(err, ErrImageDecodeSaturated) {
				w.Header().Set("Retry-After", "1")
				observability.ReportRequestFailure(r.Context(), err, "api.ImageBlobUploadHandler", "handler")
				envelope.WriteError(w, http.StatusServiceUnavailable,
					"upload_capacity_unavailable", "image validation capacity unavailable", runID, nil)
				return
			}
			envelope.WriteError(w, http.StatusUnprocessableEntity,
				"validation_failed", "validation failed", runID,
				map[string]string{"image": "must be a valid image within 4000 x 4000 pixels"})
			return
		}

		if newEffects == nil {
			logger.Error("blob upload: durable effect factory unavailable",
				pdsLogErrorAttrs(runID, pdsOperationBlobUpload, pdsStageSessionResume, errors.New("effect factory unavailable"))...)
			envelope.WriteError(w, http.StatusServiceUnavailable,
				"pds_unavailable", "could not contact PDS", runID, nil)
			return
		}
		effects, err := newEffects(r.Context(), did, sessionID)
		if err != nil {
			logger.Error("blob upload: durable effect executor unavailable",
				pdsLogErrorAttrs(runID, pdsOperationBlobUpload, pdsStageSessionResume, err)...)
			if !errors.Is(err, auth.ErrPDSPermissionsRequired) && !errors.Is(err, auth.ErrPDSSessionExpired) {
				observability.ReportRequestFailure(r.Context(), err, "api.ImageBlobUploadHandler", string(pdsStageSessionResume))
			}
			writePDSError(w, http.StatusBadGateway,
				"pds_unavailable", "could not contact PDS", runID, err)
			return
		}
		if effects == nil {
			logger.Error("blob upload: durable effect executor unavailable",
				pdsLogErrorAttrs(runID, pdsOperationBlobUpload, pdsStageSessionResume, errors.New("nil effect executor"))...)
			envelope.WriteError(w, http.StatusServiceUnavailable,
				"pds_unavailable", "could not contact PDS", runID, nil)
			return
		}

		operationID, mutationKey := immediateEffectIdentity(runID, "blob.upload")
		uploaded, err := effects.UploadBlob(r.Context(), pdseffects.UploadBlobRequest{
			OperationID: operationID, MutationKey: mutationKey,
			Owner: did, OwnerGeneration: ownerGeneration,
			ExpectedOwners: []ownerlifecycle.ExpectedOwner{{Owner: did, Generation: ownerGeneration}},
			MIME:           uploadReq.ContentType, Bytes: payload,
		})
		if err != nil {
			logger.Warn("blob upload: UploadBlob failed",
				append(pdsLogErrorAttrs(runID, pdsOperationBlobUpload, pdsStagePDSRequest, err),
					slog.String("content_type", uploadReq.ContentType),
					slog.Int64("size", uploadReq.SizeBytes))...)
			if !errors.Is(err, auth.ErrPDSPermissionsRequired) && !errors.Is(err, auth.ErrPDSSessionExpired) {
				observability.ReportRequestFailure(r.Context(), err, "api.ImageBlobUploadHandler", string(pdsStagePDSRequest))
			}
			if federatedhttp.Classify(err) == federatedhttp.KindTimeout {
				writePDSError(w, http.StatusBadGateway, "image_upload_timeout", "image upload timed out", runID, err)
				return
			}
			writePDSError(w, http.StatusBadGateway,
				"pds_write_failed", "could not upload image", runID, err)
			return
		}

		resp := ImageBlobUploadResponse{
			Blob: uploaded.Raw,
			CID:  uploaded.CID,
			MIME: uploaded.MIME,
			Size: uploaded.Size,
		}
		logger.Debug("blob upload: uploaded to PDS",
			append(pdsLogSuccessAttrs(runID, pdsOperationBlobUpload, pdsStagePDSRequest),
				slog.String("content_type", uploaded.MIME),
				slog.Int64("size", uploaded.Size))...)
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusOK)
		_ = json.NewEncoder(w).Encode(resp)
	})
}
