// appview/internal/api/post_create.go
package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"maps"
	"net/http"
	"path"
	"slices"
	"social.craftsky/appview/internal/collections"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/atclient"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/instagram"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/pdseffects"
	"social.craftsky/appview/internal/postpublication"
	"social.craftsky/appview/internal/postrecord"
	"social.craftsky/appview/internal/postutil"
	"social.craftsky/appview/internal/relationships"
	"social.craftsky/appview/internal/video"
)

type postAuthorReader interface {
	ReadAuthor(context.Context, string) (*PostAuthorRow, error)
}

type createPostStore interface {
	DirectedInteractionAuthorizer
	shareTargetReader
	postAuthorReader
	postQuoteHydrationStore
}

type VideoCompletionVerifier interface {
	Verify(context.Context, syntax.DID, string, video.Blob) (video.Blob, error)
}

type postVideoVerificationFailure struct {
	status  int
	code    string
	message string
	cause   error
}

func (err *postVideoVerificationFailure) Error() string { return err.message }
func (err *postVideoVerificationFailure) Unwrap() error { return err.cause }

func (err *postVideoVerificationFailure) write(w http.ResponseWriter, r *http.Request) {
	if err.cause != nil && err.status >= 500 {
		observability.ReportRequestFailure(r.Context(), err.cause, "api.CreatePostHandler", "handler")
	}
	envelope.WriteError(w, err.status, err.code, err.message, middleware.GetRunID(r.Context()), nil)
}

func verifyPostVideo(ctx context.Context, owner syntax.DID, jobID string, submitted video.Blob, verifier VideoCompletionVerifier, disabled bool) (video.Blob, *postVideoVerificationFailure) {
	if disabled {
		return video.Blob{}, &postVideoVerificationFailure{
			status: http.StatusServiceUnavailable, code: "video_disabled", message: "video publishing is unavailable",
		}
	}
	if verifier == nil {
		return video.Blob{}, &postVideoVerificationFailure{
			status: http.StatusBadGateway, code: "video_service_unavailable", message: "could not verify video",
		}
	}
	verified, err := verifier.Verify(ctx, owner, jobID, submitted)
	if err == nil {
		return verified, nil
	}
	var verificationError *video.VerificationError
	if errors.As(err, &verificationError) && verificationError.Kind == video.VerificationRejected {
		return video.Blob{}, &postVideoVerificationFailure{
			status: http.StatusUnprocessableEntity, code: "video_verification_failed", message: "video could not be verified", cause: err,
		}
	}
	return video.Blob{}, &postVideoVerificationFailure{
		status: http.StatusBadGateway, code: "video_service_unavailable", message: "could not verify video", cause: err,
	}
}

type CreatePostHandlerOptions struct {
	VideoCompletionVerifier VideoCompletionVerifier
	DisableVideo            bool
	Commands                AppendCommandExecutor
	InstagramAccounts       InstagramPostImportAccounts
	InstagramImports        InstagramPostImportLookup
	Bluesky                 ProjectBlueskyCrossPoster
}

type AppendCommandExecutor interface {
	Execute(context.Context, pdscommands.AppendCommandRequest) (pdscommands.CommandResult, error)
}

// CreatePostHandler serves POST /v1/posts.
func CreatePostHandler(
	store createPostStore,
	newEffects pdseffects.ExecutorFactory,
	resolver HandleResolver,
	limits MediaLimits,
	logger *slog.Logger,
	options ...CreatePostHandlerOptions,
) http.Handler {
	limits = normalizeMediaLimits(limits)
	var videoVerifier VideoCompletionVerifier
	disableVideo := false
	var commands AppendCommandExecutor
	var instagramAccounts InstagramPostImportAccounts
	var instagramImports InstagramPostImportLookup
	var bluesky ProjectBlueskyCrossPoster
	if len(options) > 0 {
		videoVerifier = options[0].VideoCompletionVerifier
		disableVideo = options[0].DisableVideo
		commands = options[0].Commands
		instagramAccounts = options[0].InstagramAccounts
		instagramImports = options[0].InstagramImports
		bluesky = options[0].Bluesky
	}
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
		var operationKey uuid.UUID
		if commands != nil {
			operationKey, ok = requireCommandOperationKey(w, r, runID)
			if !ok {
				return
			}
		}
		sessionID, _ := middleware.GetOAuthSessionID(r.Context())
		logger.Debug("post create: request started",
			pdsLogAttrs(runID, pdsOperationPostCreate, pdsStageRequestBuild)...)

		req, err := DecodePostCreate(r.Body)
		if err != nil {
			fe, isFE := err.(*FieldError)
			switch {
			case isFE && fe.Code == "malformed_body":
				envelope.WriteError(w, http.StatusBadRequest,
					"malformed_body", "could not parse body", runID, fe.Fields)
			case isFE:
				envelope.WriteError(w, http.StatusBadRequest,
					fe.Code, "request body rejected", runID, fe.Fields)
			default:
				envelope.WriteError(w, http.StatusBadRequest,
					"malformed_body", "could not parse body", runID, nil)
			}
			return
		}
		if err := ValidatePostCreateWithLimits(req, limits); err != nil {
			fe, isFE := err.(*FieldError)
			if isFE {
				status := http.StatusUnprocessableEntity
				if _, hasLanguageError := fe.Fields["langs"]; hasLanguageError {
					status = http.StatusBadRequest
				}
				logProjectValidationFailure(r.Context(), logger, fe, "post.create", status, fe.Code)
				envelope.WriteError(w, status,
					fe.Code, "validation failed", runID, fe.Fields)
				return
			}
			envelope.WriteError(w, http.StatusUnprocessableEntity,
				"validation_failed", "validation failed", runID, nil)
			return
		}
		var selectedRkey syntax.RecordKey
		var selectImportRecordKey func(context.Context, pgx.Tx) (syntax.RecordKey, error)
		var checkImportReservation func(context.Context, pgx.Tx, pdscommands.PreparedCommand) (bool, error)
		var authorizeImportDispatch func(context.Context, pgx.Tx) error
		var videoFailure *postVideoVerificationFailure
		if req.InstagramImport != nil {
			if !requireInstagramPostImportAccount(w, r, instagramAccounts, did) {
				return
			}
			if commands == nil {
				envelope.WriteError(w, http.StatusServiceUnavailable, "instagram_unavailable", "Instagram import publishing unavailable", runID, nil)
				return
			}
			original, _ := time.Parse(time.RFC3339Nano, req.InstagramImport.CreatedAt)
			selectedRkey, _ = instagram.PostImportRecordKey(req.InstagramImport.SourceKey, original)
			selectImportRecordKey = func(ctx context.Context, tx pgx.Tx) (syntax.RecordKey, error) {
				return instagram.ReservePostImport(ctx, tx, did, req.InstagramImport.SourceKey, selectedRkey, newImmediateRecordKey)
			}
			checkImportReservation = func(ctx context.Context, tx pgx.Tx, command pdscommands.PreparedCommand) (bool, error) {
				return instagram.PostImportReservationActive(ctx, tx, did, req.InstagramImport.SourceKey, command.SelectedURI)
			}
			authorizeImportDispatch = func(ctx context.Context, tx pgx.Tx) error {
				if videoFailure != nil {
					return videoFailure
				}
				return instagram.RequireVerifiedImportAccount(ctx, tx, did)
			}
			if instagramImports != nil {
				history, err := instagramImports.Lookup(r.Context(), did, []string{req.InstagramImport.SourceKey})
				if err != nil {
					observability.ReportRequestFailure(r.Context(), err, "instagram.post_import", "lookup")
					envelope.WriteError(w, http.StatusInternalServerError, "internal_error", "Could not read Instagram import history", runID, nil)
					return
				}
				for _, previous := range history {
					if previous.OperationKey != operationKey {
						envelope.WriteError(w, http.StatusConflict, "instagram_post_already_imported", "This Instagram post has already been imported", runID, nil)
						return
					}
				}
			}
		}
		var verifiedVideo *video.Blob
		if req.Embed != nil && req.Embed.Video != nil {
			allowReadRecovery := false
			if req.InstagramImport != nil {
				var handled bool
				allowReadRecovery, handled = existingInstagramVideoImport(w, r, commands, did, ownerGeneration, operationKey, req)
				if handled {
					return
				}
			}
			submitted := video.Blob{
				CID:      syntax.CID(req.Embed.Video.Blob.Ref.Link),
				MIMEType: req.Embed.Video.Blob.MIMEType,
				Size:     req.Embed.Video.Blob.Size,
			}
			verified, failure := verifyPostVideo(r.Context(), did, req.Embed.Video.JobID, submitted, videoVerifier, disableVideo)
			if failure != nil {
				if !allowReadRecovery {
					failure.write(w, r)
					return
				}
				// Use the original blob only for matching the prepared command's
				// fingerprint and reading its PDS record. The write guard checks
				// the missing proof if this command needs a fresh dispatch.
				verified = submitted
				videoFailure = failure
			}
			verifiedVideo = &verified
		}
		effectTargets := make([]syntax.DID, 0, 2)
		if req.Embed != nil && req.Embed.Quote != nil {
			target, err := validateQuoteShareTarget(r.Context(), store, *req.Embed.Quote)
			if err != nil {
				fe, isFE := err.(*FieldError)
				if isFE {
					envelope.WriteError(w, http.StatusUnprocessableEntity,
						fe.Code, "validation failed", runID, fe.Fields)
					return
				}
				if errors.Is(err, ErrPostNotFound) {
					envelope.WriteError(w, http.StatusNotFound,
						"post_not_found", "post not found", runID, nil)
					return
				}
				logger.Error("post: validate quote target failed",
					pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStageRequestBuild, err)...)
				envelope.WriteError(w, http.StatusInternalServerError,
					"internal_error", "could not resolve quote target", runID, nil)
				return
			}
			req.Embed.Quote.URI = target.URI
			req.Embed.Quote.CID = target.CID
			quoteDID, _ := subjectDIDFromATURI(target.URI)
			if !authorizeDirectedInteraction(w, r, store, did, quoteDID, relationships.OperationQuoteCreate) {
				return
			}
			effectTargets = append(effectTargets, quoteDID)
		}
		if req.Reply != nil {
			replyDID, err := subjectDIDFromATURI(req.Reply.Parent.URI)
			if err != nil {
				envelope.WriteError(w, http.StatusUnprocessableEntity,
					"validation_failed", "validation failed", runID, map[string]string{"reply.parent.uri": "must identify a DID-authored post"})
				return
			}
			if !authorizeDirectedInteraction(w, r, store, did, replyDID, relationships.OperationReplyCreate) {
				return
			}
			rootDID, err := subjectDIDFromATURI(req.Reply.Root.URI)
			if err != nil {
				envelope.WriteError(w, http.StatusUnprocessableEntity,
					"validation_failed", "validation failed", runID, map[string]string{"reply.root.uri": "must identify a DID-authored post"})
				return
			}
			effectTargets = append(effectTargets, replyDID, rootDID)
		}
		mentioned, err := mentionedDIDs(req)
		if err != nil {
			envelope.WriteError(w, http.StatusUnprocessableEntity,
				"validation_failed", "validation failed", runID, map[string]string{"facets": "mention DID is invalid"})
			return
		}
		for _, subject := range mentioned {
			if !authorizeDirectedInteraction(w, r, store, did, subject, relationships.OperationMentionCreate) {
				return
			}
			effectTargets = append(effectTargets, subject)
		}
		logger.Debug("post create: validated request",
			pdsLogAttrs(runID, pdsOperationPostCreate, pdsStageRequestBuild)...)
		isRegularPost := req.Project == nil && req.Reply == nil
		if commands != nil {
			var projectTargets []string
			var allocatedUpdateKey syntax.RecordKey
			if req.ProjectUpdateSource != nil {
				checkReservation := checkImportReservation
				checkImportReservation = func(ctx context.Context, tx pgx.Tx, command pdscommands.PreparedCommand) (bool, error) {
					allocatedUpdateKey = command.SelectedURI.RecordKey()
					if checkReservation != nil {
						return checkReservation(ctx, tx, command)
					}
					return true, nil
				}
			}
			if isRegularPost {
				projectTargets = postutil.ProjectLinkTargets(req.Text, req.Facets)
			}
			if req.ProjectUpdateSource != nil || len(projectTargets) > maxLinkedProjects {
				authorizeImport := authorizeImportDispatch
				authorizeImportDispatch = func(ctx context.Context, tx pgx.Tx) error {
					if authorizeImport != nil {
						if err := authorizeImport(ctx, tx); err != nil {
							return err
						}
					}
					if req.ProjectUpdateSource != nil {
						if allocatedUpdateKey <= req.ProjectUpdateSource.PreviousURI.RecordKey() {
							return ErrProjectUpdateSourceUnavailable
						}
						return ValidateProjectUpdateSource(ctx, tx, did, *req.ProjectUpdateSource, false)
					}
					return validateProjectLinkTargets(ctx, tx, did, projectTargets)
				}
			}
			intent, err := json.Marshal(req)
			if err != nil {
				observability.ReportRequestFailure(r.Context(), err, "api.CreatePostHandler", "handler")
				envelope.WriteError(w, http.StatusInternalServerError,
					"internal_error", "could not prepare post", runID, nil)
				return
			}
			var shareReservation BlueskyCrossPostReservation
			result, err := commands.Execute(r.Context(), pdscommands.AppendCommandRequest{
				Owner: did, OwnerGeneration: ownerGeneration, Targets: effectTargets,
				SessionID: sessionID, OperationKind: "post.create", OperationKey: operationKey,
				Collection: syntax.NSID(craftskyPostNSID), SelectedRkey: selectedRkey, SelectRecordKey: selectImportRecordKey,
				CheckPrepared: checkImportReservation, AuthorizeDispatch: authorizeImportDispatch,
				Intent: intent, Blobs: postCreateBlobReferences(req, verifiedVideo),
				BuildRecord: func(createdAt time.Time) (json.RawMessage, error) {
					body, err := lexiconRecordBodyAt(req, verifiedVideo, createdAt)
					if err != nil {
						return nil, err
					}
					return json.Marshal(body)
				},
				Accepted: func(record pdscommands.AuthoritativeRecord) (pdscommands.TerminalResult, error) {
					return acceptedPostCreateResult(r, store, resolver, did, req, verifiedVideo, record)
				},
				FinalizeAccepted: func(ctx context.Context, tx pgx.Tx, command pdscommands.PreparedCommand, record pdscommands.AuthoritativeRecord) error {
					if err := collections.QueuePublication(ctx, tx, did, ownerGeneration, record.URI, req.CollectionKeys); err != nil {
						return err
					}
					if err := postpublication.SeedAcceptedCreate(ctx, tx, record.URI, record.Record); err != nil {
						return err
					}
					if req.InstagramImport != nil {
						kind := "standard"
						if req.Project != nil {
							kind = "project"
						}
						return instagram.FinalizePostImport(ctx, tx, did, instagram.PostImport{SourceKey: req.InstagramImport.SourceKey, URI: record.URI, Kind: kind, OperationKey: operationKey})
					}
					if req.BlueskyCrossPost != nil && bluesky != nil {
						shareReservation = reserveProjectBluesky(ctx, tx, bluesky, command, record)
					}
					return nil
				},
				Rejected: func(err error) pdscommands.TerminalResult {
					if verifiedVideo != nil && pdsAPIErrorName(err) == "BlobNotFound" {
						observability.ReportRequestFailure(r.Context(), err, "post.create", "rejection")
						body, _ := json.Marshal(envelope.Error{
							Error: "video_blob_missing", Message: "processed video blob is unavailable", RequestID: runID,
						})
						return pdscommands.TerminalResult{State: pdscommands.CommandRejected, HTTPStatus: http.StatusBadGateway, ResponseBody: body}
					}
					return RejectedCommandResult(runID, err, r.Context())
				},
			})
			if errors.Is(err, ErrProjectLinkLimit) {
				failure := projectLinkLimitFieldError()
				envelope.WriteError(w, http.StatusUnprocessableEntity, failure.Code, "validation failed", runID, failure.Fields)
				return
			}
			if errors.Is(err, ErrProjectUpdateSourceUnavailable) {
				envelope.WriteError(w, http.StatusConflict, "project_update_source_unavailable", "reopen the project update from an available project post", runID, nil)
				return
			}
			if errors.Is(err, instagram.ErrPostAlreadyImported) {
				envelope.WriteError(w, http.StatusConflict, "instagram_post_already_imported", "This Instagram post has already been imported", runID, nil)
				return
			}
			if errors.Is(err, instagram.ErrInstagramVerificationRequired) {
				writeInstagramPostImportVerificationRequired(w, r)
				return
			}
			var proofFailure *postVideoVerificationFailure
			if errors.As(err, &proofFailure) {
				proofFailure.write(w, r)
				return
			}
			if err != nil {
				logger.Warn("post append command failed", slog.Any("error", err))
				WriteCommandError(w, runID, err, r.Context())
				return
			}
			if req.BlueskyCrossPost != nil && result.State == pdscommands.CommandAccepted {
				result = projectBlueskyCommandResult(r.Context(), result, bluesky, BlueskyCrossPostAttempt{
					Owner: did, OwnerGeneration: ownerGeneration, SessionID: sessionID, OperationKey: operationKey,
					Reservation: shareReservation, Intent: *req.BlueskyCrossPost,
				})
			}
			WriteCommandResponse(w, CommandResultFromStored(result))
			return
		}

		if req.ProjectUpdateSource != nil {
			envelope.WriteError(w, http.StatusServiceUnavailable, "unavailable", "project update publication is temporarily unavailable", runID, nil)
			return
		}
		if validator, ok := store.(projectLinkValidator); ok && isRegularPost {
			if err := validator.ValidateProjectLinks(r.Context(), did, req.Text, req.Facets); err != nil {
				if errors.Is(err, ErrProjectLinkLimit) {
					failure := projectLinkLimitFieldError()
					envelope.WriteError(w, http.StatusUnprocessableEntity, failure.Code, "validation failed", runID, failure.Fields)
				} else {
					observability.ReportRequestFailure(r.Context(), err, "api.CreatePostHandler", "project_link_limit")
					envelope.WriteError(w, http.StatusServiceUnavailable, "unavailable", "could not check project links", runID, nil)
				}
				return
			}
		}
		body, err := lexiconRecordBody(req, verifiedVideo)
		if err != nil {
			logger.Error("post create: generated record construction failed",
				pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStageRequestBuild, err)...)
			envelope.WriteError(w, http.StatusInternalServerError,
				"internal_error", "could not prepare post", runID, nil)
			return
		}
		logger.Debug("post create: prepared PDS record",
			pdsLogAttrs(runID, pdsOperationPostCreate, pdsStageRequestBuild)...)

		executor, err := newPDSEffectExecutor(r.Context(), newEffects, did, sessionID)
		if err != nil {
			logger.Error("post: durable effect executor unavailable",
				pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStageSessionResume, err)...)
			writePDSError(w, http.StatusBadGateway,
				"pds_unavailable", "could not contact PDS", runID, err)
			return
		}
		expectedOwners, err := executor.ResolveExpectedOwners(r.Context(), ownerGeneration, effectTargets)
		if err != nil {
			logger.Warn("post: durable effect scope rejected",
				pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStageRequestBuild, err)...)
			writePDSError(w, http.StatusBadGateway,
				"pds_write_failed", "could not write post", runID, err)
			return
		}
		rkey, err := newImmediateRecordKey()
		if err != nil {
			logger.Error("post: allocate record key failed",
				pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStageRequestBuild, err)...)
			envelope.WriteError(w, http.StatusInternalServerError,
				"internal_error", "could not prepare post", runID, nil)
			return
		}
		operationID, mutationKey := immediateEffectIdentity(runID, "post.create")
		result, err := executor.PutRecord(r.Context(), pdseffects.PutRecordRequest{
			OperationID: operationID, MutationKey: mutationKey,
			Owner: did, OwnerGeneration: ownerGeneration, ExpectedOwners: expectedOwners,
			Collection: syntax.NSID(craftskyPostNSID), Rkey: rkey, Record: body,
		})
		if err != nil {
			attrs := pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStagePDSRequest, err)
			if errorName := boundedPDSAPIErrorName(err); errorName != "" {
				attrs = append(attrs, "pds_error_name", errorName)
			}
			logger.Warn("post: durable PDS put failed",
				attrs...)
			if verifiedVideo != nil && pdsAPIErrorName(err) == "BlobNotFound" {
				envelope.WriteError(w, http.StatusBadGateway,
					"video_blob_missing", "processed video blob is unavailable", runID, nil)
				return
			}
			writePDSError(w, http.StatusBadGateway,
				"pds_write_failed", "could not write post", runID, err)
			return
		}
		logger.Debug("post create: PDS record created",
			pdsLogSuccessAttrs(runID, pdsOperationPostCreate, pdsStagePDSRequest)...)

		row, err := syntheticPostRow(r, store, did, result.URI, result.CID, req, verifiedVideo, time.Now().UTC())
		if err != nil {
			logger.Error("post: hydrate author failed",
				pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStagePDSRequest, err)...)
			envelope.WriteError(w, http.StatusInternalServerError,
				"internal_error", "post created but hydrate failed", runID, nil)
			return
		}
		handle, err := resolver.ResolveHandle(r.Context(), did)
		if err != nil {
			logger.Warn("post: ResolveHandle failed",
				pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStagePDSRequest, err)...)
			envelope.WriteError(w, http.StatusBadGateway,
				"identity_unavailable", "could not resolve handle", runID, nil)
			return
		}
		resp := buildPostResponse(row, handle, store)
		if err := attachQuoteView(r.Context(), store, resolver, resp); err != nil {
			logger.Error("post create: QuoteViewRows failed",
				pdsLogErrorAttrs(runID, pdsOperationPostCreate, pdsStagePDSRequest, err)...)
			envelope.WriteError(w, http.StatusInternalServerError,
				"internal_error", "post created but quote lookup failed", runID, nil)
			return
		}
		logger.Debug("post create: response ready",
			pdsLogSuccessAttrs(runID, pdsOperationPostCreate, pdsStagePDSRequest)...)
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		_ = json.NewEncoder(w).Encode(resp)
	})
}

func boundedPDSAPIErrorName(err error) string {
	name := pdsAPIErrorName(err)
	if name == "" {
		return ""
	}
	switch name {
	case "BlobNotFound", "InvalidMimeType", "InvalidSize", "InvalidRecord":
		return name
	default:
		return "other"
	}
}

func pdsAPIErrorName(err error) string {
	var apiErr *atclient.APIError
	if !errors.As(err, &apiErr) {
		return ""
	}
	return apiErr.Name
}

func acceptedPostCreateResult(
	r *http.Request,
	store createPostStore,
	resolver HandleResolver,
	did syntax.DID,
	req PostCreateRequest,
	verifiedVideo *video.Blob,
	record pdscommands.AuthoritativeRecord,
) (pdscommands.TerminalResult, error) {
	var stamped struct {
		CreatedAt string   `json:"createdAt"`
		Project   *Project `json:"project"`
	}
	if json.Unmarshal(record.Record, &stamped) != nil {
		return pdscommands.TerminalResult{}, pdscommands.ErrMalformedCommand
	}
	createdAt, err := time.Parse(time.RFC3339Nano, stamped.CreatedAt)
	if err != nil {
		return pdscommands.TerminalResult{}, pdscommands.ErrMalformedCommand
	}
	req.Project = stamped.Project
	row, err := syntheticPostRow(r, store, did, record.URI, record.CID, req, verifiedVideo, createdAt)
	if err != nil {
		return pdscommands.TerminalResult{}, err
	}
	handle, err := resolver.ResolveHandle(r.Context(), did)
	if err != nil {
		return pdscommands.TerminalResult{}, err
	}
	response := buildPostResponse(row, handle, store)
	if err := attachQuoteView(r.Context(), store, resolver, response); err != nil {
		return pdscommands.TerminalResult{}, err
	}
	body, err := json.Marshal(response)
	if err != nil {
		return pdscommands.TerminalResult{}, err
	}
	return pdscommands.TerminalResult{
		State: pdscommands.CommandAccepted, HTTPStatus: http.StatusCreated, ResponseBody: body,
	}, nil
}

func postCreateBlobReferences(req PostCreateRequest, verifiedVideo *video.Blob) []pdscommands.BlobReference {
	var blobs []pdscommands.BlobReference
	var walk func(any)
	walk = func(value any) {
		switch typed := value.(type) {
		case []any:
			for _, item := range typed {
				walk(item)
			}
		case map[string]any:
			if typed["$type"] == "blob" {
				ref, _ := typed["ref"].(map[string]any)
				cid, _ := ref["$link"].(string)
				mimeType, _ := typed["mimeType"].(string)
				size, ok := jsonNumberInt64(typed["size"])
				if cid != "" && mimeType != "" && ok {
					blobs = append(blobs, pdscommands.BlobReference{CID: syntax.CID(cid), MIMEType: mimeType, Size: size})
				}
			}
			for _, item := range typed {
				walk(item)
			}
		}
	}
	for _, image := range req.Images {
		walk(image.Image)
	}
	if req.Embed != nil && req.Embed.External != nil {
		walk(req.Embed.External.Thumb)
	}
	if verifiedVideo != nil {
		blobs = append(blobs, pdscommands.BlobReference{
			CID: verifiedVideo.CID, MIMEType: verifiedVideo.MIMEType, Size: verifiedVideo.Size,
		})
	}
	slices.SortFunc(blobs, func(left, right pdscommands.BlobReference) int {
		if compared := strings.Compare(left.CID.String(), right.CID.String()); compared != 0 {
			return compared
		}
		if compared := strings.Compare(left.MIMEType, right.MIMEType); compared != 0 {
			return compared
		}
		return int(left.Size - right.Size)
	})
	return slices.Compact(blobs)
}

func jsonNumberInt64(value any) (int64, bool) {
	switch typed := value.(type) {
	case float64:
		return int64(typed), typed == float64(int64(typed))
	case int:
		return int64(typed), true
	case int64:
		return typed, true
	case json.Number:
		parsed, err := typed.Int64()
		return parsed, err == nil
	default:
		return 0, false
	}
}

func validateQuoteShareTarget(ctx context.Context, store shareTargetReader, ref StrongRef) (*ShareTargetRef, error) {
	aturi, err := syntax.ParseATURI(ref.URI)
	if err != nil {
		return nil, &FieldError{Code: "validation_failed", Fields: map[string]string{"embed.quote.uri": "must be a valid AT-URI"}}
	}
	if aturi.Collection().String() != craftskyPostNSID || aturi.RecordKey().String() == "" {
		return nil, &FieldError{Code: "validation_failed", Fields: map[string]string{"target": "must reference a Craftsky post"}}
	}
	did, err := syntax.ParseDID(aturi.Authority().String())
	if err != nil {
		return nil, &FieldError{Code: "validation_failed", Fields: map[string]string{"target": "must reference a DID-authored Craftsky post"}}
	}
	target, err := store.ResolveShareTarget(ctx, did.String(), aturi.RecordKey().String())
	if err != nil {
		return nil, err
	}
	if target.IsReply {
		return nil, &FieldError{Code: "validation_failed", Fields: map[string]string{"target": "reply posts cannot be quoted"}}
	}
	return target, nil
}

func subjectDIDFromATURI(uri string) (syntax.DID, error) {
	aturi, err := syntax.ParseATURI(uri)
	if err != nil {
		return "", err
	}
	return syntax.ParseDID(aturi.Authority().String())
}

func mentionedDIDs(req PostCreateRequest) ([]syntax.DID, error) {
	if req.Project != nil && req.Project.Common.Patterns != nil && req.Project.Common.Pattern != nil {
		project := *req.Project
		project.Common.Pattern = nil
		req.Project = &project
	}
	raw, err := json.Marshal(req)
	if err != nil {
		return nil, err
	}
	var value any
	if err := json.Unmarshal(raw, &value); err != nil {
		return nil, err
	}
	seen := map[syntax.DID]struct{}{}
	var walk func(any) error
	walk = func(node any) error {
		switch typed := node.(type) {
		case []any:
			for _, item := range typed {
				if err := walk(item); err != nil {
					return err
				}
			}
		case map[string]any:
			if typed["$type"] == "app.bsky.richtext.facet#mention" {
				did, err := syntax.ParseDID(fmt.Sprint(typed["did"]))
				if err != nil {
					return err
				}
				seen[did] = struct{}{}
			}
			for _, item := range typed {
				if err := walk(item); err != nil {
					return err
				}
			}
		}
		return nil
	}
	if err := walk(value); err != nil {
		return nil, err
	}
	out := make([]syntax.DID, 0, len(seen))
	for did := range seen {
		out = append(out, did)
	}
	slices.Sort(out)
	return out, nil
}

// lexiconRecordBody translates the wire request into the lexicon-shaped
// record body that goes to the PDS. Facets are pass-through raw JSON so
// the PDS sees exactly what the client sent (including any "$type"
// discriminators on union variants).
func lexiconRecordBody(req PostCreateRequest, verifiedVideo *video.Blob) (map[string]any, error) {
	return lexiconRecordBodyAt(req, verifiedVideo, time.Now().UTC())
}

func lexiconRecordBodyAt(req PostCreateRequest, verifiedVideo *video.Blob, createdAt time.Time) (map[string]any, error) {
	if req.InstagramImport != nil {
		original, err := time.Parse(time.RFC3339Nano, req.InstagramImport.CreatedAt)
		if err != nil {
			return nil, err
		}
		createdAt = original
	}
	body := map[string]any{
		"$type":     craftskyPostNSID,
		"text":      req.Text,
		"sponsored": req.Sponsored,
		"createdAt": createdAt.UTC().Format(time.RFC3339Nano),
	}
	if req.InstagramImport != nil {
		body["externalImport"] = map[string]any{"source": "instagram"}
	}
	if len(req.Facets) > 0 {
		body["facets"] = req.Facets
	}
	if len(req.Crafts) > 0 {
		body["crafts"] = req.Crafts
	}
	if len(req.Langs) > 0 {
		body["langs"] = req.Langs
	}
	if req.Reply != nil {
		body["reply"] = map[string]any{
			"root":   map[string]any{"uri": req.Reply.Root.URI, "cid": req.Reply.Root.CID},
			"parent": map[string]any{"uri": req.Reply.Parent.URI, "cid": req.Reply.Parent.CID},
		}
	}
	if req.Embed != nil && req.Embed.Quote != nil {
		body["embed"] = map[string]any{
			"$type": craftskyPostNSID + "#quoteEmbed",
			"record": map[string]any{
				"uri": req.Embed.Quote.URI,
				"cid": req.Embed.Quote.CID,
			},
		}
	}
	if req.Embed != nil && req.Embed.Quote != nil && req.Embed.ImageCID != nil {
		body["embed"].(map[string]any)["imageCid"] = *req.Embed.ImageCID
	}
	if req.Embed != nil && req.Embed.External != nil {
		embed, err := externalEmbedRecord(*req.Embed.External)
		if err != nil {
			return nil, err
		}
		body["embed"] = embed
	}
	if req.Embed != nil && req.Embed.Video != nil {
		if verifiedVideo == nil {
			return nil, errors.New("verified video is required")
		}
		body["embed"] = videoEmbedRecord(*req.Embed.Video, *verifiedVideo)
	}
	if len(req.Images) > 0 {
		images := make([]map[string]any, 0, len(req.Images))
		for _, img := range req.Images {
			one := map[string]any{
				"image": img.Image,
			}
			if strings.TrimSpace(img.Alt) != "" {
				one["alt"] = strings.TrimSpace(img.Alt)
			}
			if img.AspectRatio != nil {
				one["aspectRatio"] = map[string]any{
					"width":  img.AspectRatio.Width,
					"height": img.AspectRatio.Height,
				}
			}
			images = append(images, one)
		}
		body["images"] = images
	}
	if req.Project != nil {
		project, err := promotedProject(req.Project)
		if err != nil {
			return nil, err
		}
		project, err = projectForPublication(project)
		if err != nil {
			return nil, err
		}
		if req.ProjectUpdateSource != nil {
			update, err := json.Marshal(req.ProjectUpdateSource)
			if err != nil {
				return nil, err
			}
			project.ExtraFields = maps.Clone(project.ExtraFields)
			if project.ExtraFields == nil {
				project.ExtraFields = make(map[string]json.RawMessage)
			}
			project.ExtraFields["update"] = update
		}
		body["project"] = project
	}
	return body, nil
}

func videoEmbedRecord(request VideoEmbedRequest, verified video.Blob) map[string]any {
	embed := map[string]any{
		"$type": "app.bsky.embed.video",
		"video": map[string]any{
			"$type":    "blob",
			"ref":      map[string]any{"$link": string(verified.CID)},
			"mimeType": verified.MIMEType,
			"size":     verified.Size,
		},
	}
	if request.Alt != "" {
		embed["alt"] = request.Alt
	}
	if request.AspectRatio != nil {
		embed["aspectRatio"] = map[string]any{
			"width":  request.AspectRatio.Width,
			"height": request.AspectRatio.Height,
		}
	}
	return embed
}

func externalEmbedRecord(external ExternalEmbedRequest) (map[string]any, error) {
	return postrecord.ExternalEmbed(
		external.URI, external.Title, external.Description, external.Thumb,
	)
}

// syntheticPostRow assembles the PostRow that BuildPostResponse needs
// from the request body, the PDS-assigned (uri, cid), and a single
// author lookup against the store. We don't wait for the firehose to
// land the row.
//
// Tags are extracted from req.Facets via a non-strict decode into the
// indigo richtext-facet typed slice. Errors on that decode produce
// empty tags (the PDS will still validate the lexicon shape) — we
// don't fail the whole request just because tag extraction couldn't
// parse facets the PDS may yet accept.
func syntheticPostRow(
	r *http.Request,
	store postAuthorReader,
	did syntax.DID,
	uri syntax.ATURI,
	cid syntax.CID,
	req PostCreateRequest,
	verifiedVideo *video.Blob,
	createdAt time.Time,
) (*PostRow, error) {
	now := createdAt.UTC()
	row := &PostRow{
		URI:       string(uri),
		DID:       did.String(),
		Rkey:      path.Base(string(uri)),
		CID:       string(cid),
		Text:      req.Text,
		Sponsored: req.Sponsored,
		Tags:      postutil.LimitTags(extractRequestTags(req.Text, req.Facets), requestProjectTags(req.Project)),
		Langs:     append([]string(nil), req.Langs...),
		CreatedAt: now,
		IndexedAt: now,
		Project:   req.Project,
	}
	if req.InstagramImport != nil {
		row.ExternalImportSource = strPtr("instagram")
	}
	if len(req.Crafts) > 0 {
		crafts, err := json.Marshal(req.Crafts)
		if err != nil {
			return nil, err
		}
		row.Crafts = crafts
	}
	if len(req.Facets) > 0 {
		row.Facets = req.Facets
	}
	if req.Reply != nil {
		row.ReplyRootURI = strPtr(req.Reply.Root.URI)
		row.ReplyRootCID = strPtr(req.Reply.Root.CID)
		row.ReplyParentURI = strPtr(req.Reply.Parent.URI)
		row.ReplyParentCID = strPtr(req.Reply.Parent.CID)
	}
	if req.Embed != nil && req.Embed.Quote != nil {
		row.QuoteURI = strPtr(req.Embed.Quote.URI)
		row.QuoteCID = strPtr(req.Embed.Quote.CID)
		embed := map[string]any{"$type": craftskyPostNSID + "#quoteEmbed", "record": req.Embed.Quote}
		if req.Embed.ImageCID != nil {
			embed["imageCid"] = *req.Embed.ImageCID
		}
		rawEmbed, err := json.Marshal(embed)
		if err != nil {
			return nil, err
		}
		row.RawEmbed = rawEmbed
	}
	if req.Embed != nil && req.Embed.External != nil {
		embed, err := externalEmbedRecord(*req.Embed.External)
		if err != nil {
			return nil, err
		}
		rawEmbed, err := json.Marshal(embed)
		if err != nil {
			return nil, err
		}
		row.RawEmbed = rawEmbed
	}
	if req.Embed != nil && req.Embed.Video != nil && verifiedVideo != nil {
		rawEmbed, err := json.Marshal(videoEmbedRecord(*req.Embed.Video, *verifiedVideo))
		if err != nil {
			return nil, err
		}
		row.RawEmbed = rawEmbed
	}
	if len(req.Images) > 0 {
		imagesJSON, err := syntheticPostImagesJSON(req.Images)
		if err != nil {
			return nil, err
		}
		row.Images = imagesJSON
	}

	author, err := store.ReadAuthor(r.Context(), did.String())
	if err != nil {
		return nil, err
	}
	if author != nil {
		row.AuthorDisplayName = author.DisplayName
		row.AuthorAvatarCID = author.AvatarCID
		row.AuthorAvatarMime = author.AvatarMime
	}
	return row, nil
}

func requestProjectTags(project *Project) []string {
	if project == nil {
		return nil
	}
	var patterns []postutil.FacetedText
	for _, pattern := range project.Common.effectivePatterns() {
		patterns = append(patterns, requestPatternFacetedTexts(pattern)...)
	}
	return postutil.ExtractProjectTags(
		project.Common.Tags,
		patterns,
		requestMaterialFacetedTexts(project.Common.Materials),
	)
}

func requestPatternFacetedTexts(pattern *ProjectPattern) []postutil.FacetedText {
	if pattern == nil {
		return nil
	}
	return []postutil.FacetedText{
		{Text: stringPtrValue(pattern.Name), Facets: postutil.DecodeFacets(pattern.NameFacets)},
		{Text: stringPtrValue(pattern.Designer), Facets: postutil.DecodeFacets(pattern.DesignerFacets)},
		{Text: stringPtrValue(pattern.Publisher), Facets: postutil.DecodeFacets(pattern.PublisherFacets)},
	}
}

func requestMaterialFacetedTexts(materials []ProjectMaterial) []postutil.FacetedText {
	out := make([]postutil.FacetedText, 0, len(materials))
	for _, material := range materials {
		out = append(out, postutil.FacetedText{
			Text:   material.Text,
			Facets: postutil.DecodeFacets(material.Facets),
		})
	}
	return out
}

func syntheticPostImagesJSON(images []PostImage) (json.RawMessage, error) {
	out := make([]storedPostImage, 0, len(images))
	for _, img := range images {
		ref, _ := img.Image["ref"].(map[string]any)
		cid, _ := ref["$link"].(string)
		mime, _ := img.Image["mimeType"].(string)
		out = append(out, storedPostImage{
			CID:         cid,
			MIME:        mime,
			Size:        int64FromJSONNumber(img.Image["size"]),
			Alt:         strings.TrimSpace(img.Alt),
			AspectRatio: img.AspectRatio,
		})
	}
	return json.Marshal(out)
}

func int64FromJSONNumber(value any) int64 {
	switch n := value.(type) {
	case float64:
		return int64(n)
	case int:
		return int64(n)
	case int64:
		return n
	case json.Number:
		v, _ := n.Int64()
		return v
	default:
		return 0
	}
}

// extractRequestTags decodes the raw facets JSON into the indigo typed
// slice (best effort) and returns the same tag set the indexer would
// produce when this record arrives via the firehose. Returns an empty
// (non-nil) slice on decode failure so the response always carries a
// valid tags array.
func extractRequestTags(text string, raw json.RawMessage) []string {
	if len(raw) == 0 {
		return []string{}
	}
	typed := postutil.DecodeFacets(raw)
	if len(typed) == 0 {
		return []string{}
	}
	return postutil.ExtractTagsForText(text, typed)
}

func strPtr(s string) *string { return &s }
