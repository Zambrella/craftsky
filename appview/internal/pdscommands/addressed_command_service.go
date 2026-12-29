package pdscommands

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/guestvisibility"
	"social.craftsky/appview/internal/ownerlifecycle"
)

var ErrRecordConflict = errors.New("PDS record changed")

type AddressedCommandServiceConfig struct {
	Store       *Store
	Lifecycles  *ownerlifecycle.Store
	NewBoundary ActivePDSBoundaryFactory
	Now         func() time.Time
	Sleep       func(time.Duration)
	Jitter      func(int) int
}

type AddressedCommandService struct {
	store       *Store
	lifecycles  *ownerlifecycle.Store
	newBoundary ActivePDSBoundaryFactory
	now         func() time.Time
	sleep       func(time.Duration)
	jitter      func(int) int
}

type AddressedDeleteCommandRequest struct {
	Owner           syntax.DID
	OwnerGeneration int64
	SessionID       string
	OperationKind   string
	OperationKey    uuid.UUID
	URI             syntax.ATURI
	ExpectedCID     syntax.CID
	Intent          json.RawMessage
	AcceptedAbsent  func() TerminalResult
	Rejected        func(error) TerminalResult
}

type AddressedPutCommandRequest struct {
	// AuthorizeDispatch runs in the transaction recording each fresh write
	// attempt. Returning an error rolls back the attempt before the PDS write.
	AuthorizeDispatch func(context.Context, pgx.Tx) error

	Owner           syntax.DID
	OwnerGeneration int64
	SessionID       string
	OperationKind   string
	OperationKey    uuid.UUID
	URI             syntax.ATURI
	ExpectedCID     syntax.CID
	Intent          json.RawMessage
	Blobs           []BlobReference
	// StrictExpectedCID rejects a stale base even when current content happens
	// to equal the desired content. Recovery still uses the stored dispatch.
	StrictExpectedCID bool
	// Only the shared-profile preference adapter may create a missing profile
	// while requiring write receipts; existing strict edit semantics stay intact.
	allowAbsentProfile bool
	// Only visibility recovery may settle from a newer authoritative profile.
	recoverGuestVisibility bool
	BuildRecord            func(AuthoritativeRecord) (json.RawMessage, error)
	// BuildPreparedRecord permits values such as edit time to use the durable
	// command timestamp. When set it takes precedence over BuildRecord.
	BuildPreparedRecord func(AuthoritativeRecord, PreparedCommand) (json.RawMessage, error)
	Accepted            func(AuthoritativeRecord) (TerminalResult, error)
	// FinalizeAccepted runs only for changed records, in the terminal command
	// transaction. Failure must roll back all local acceptance state.
	FinalizeAccepted func(context.Context, pgx.Tx, PreparedCommand, AuthoritativeRecord) error
	// FinalizeObserved is opt-in for commands that must persist local evidence
	// even when the desired record is already present. The observation is
	// bracketed by a stable repository head; completion and this hook are atomic.
	FinalizeObserved func(context.Context, pgx.Tx, PreparedCommand, AuthoritativeRecord) error
	// PrepareLocal commits a feature-specific fail-closed hold before remote IO.
	// It runs after owner/session fencing and must be idempotent for this command.
	PrepareLocal func(context.Context, pgx.Tx, PreparedCommand) error
	Rejected     func(error) TerminalResult
}

func NewAddressedCommandService(config AddressedCommandServiceConfig) (*AddressedCommandService, error) {
	if config.Store == nil || config.Lifecycles == nil || config.NewBoundary == nil {
		return nil, errors.New("addressed command service dependencies are unavailable")
	}
	if config.Now == nil {
		config.Now = time.Now
	}
	if config.Sleep == nil {
		config.Sleep = time.Sleep
	}
	return &AddressedCommandService{
		store: config.Store, lifecycles: config.Lifecycles, newBoundary: config.NewBoundary,
		now: config.Now, sleep: config.Sleep, jitter: config.Jitter,
	}, nil
}

func (service *AddressedCommandService) Delete(ctx context.Context, request AddressedDeleteCommandRequest) (CommandResult, error) {
	rkey, err := validateAddressedDeleteRequest(request)
	if err != nil {
		return CommandResult{}, err
	}
	conditions, err := json.Marshal(struct {
		OwnerGeneration int64      `json:"ownerGeneration"`
		ExpectedCID     syntax.CID `json:"expectedCid"`
	}{OwnerGeneration: request.OwnerGeneration, ExpectedCID: request.ExpectedCID})
	if err != nil {
		return CommandResult{}, err
	}
	fingerprint, err := RequestFingerprint(RequestFingerprintInput{
		AlgorithmVersion: 1, Owner: request.Owner, OperationKind: request.OperationKind,
		Intent: request.Intent, Conditions: conditions,
	})
	if err != nil {
		return CommandResult{}, err
	}
	prepared, err := service.store.PrepareOrReplay(ctx, PrepareRequest{
		Owner: request.Owner, OwnerGeneration: request.OwnerGeneration,
		OperationKind: request.OperationKind, OperationKey: request.OperationKey,
		FingerprintVersion: 1, Fingerprint: fingerprint, ImmutableRequest: request.Intent,
		SelectedURI: request.URI, SelectedRkey: rkey,
		ExpectedOwner: request.Owner, ExpectedOwnerGeneration: request.OwnerGeneration,
	})
	if err != nil {
		return CommandResult{}, err
	}
	if prepared.State == CommandAccepted || prepared.State == CommandRejected {
		return service.store.Result(ctx, prepared.ID)
	}
	lifecycle, err := service.lifecycles.Get(ctx, request.Owner)
	if err != nil {
		return CommandResult{}, err
	}
	if lifecycle.State == ownerlifecycle.StateTerminal {
		return service.reject(ctx, prepared.ID, request, ownerlifecycle.ErrTerminalOwner)
	}
	if lifecycle.State != ownerlifecycle.StateActive {
		return service.reject(ctx, prepared.ID, request, ownerlifecycle.ErrOwnerNotActive)
	}
	if lifecycle.Generation != request.OwnerGeneration {
		return service.reject(ctx, prepared.ID, request, ownerlifecycle.ErrGenerationChanged)
	}
	boundary, err := service.newBoundary(ctx, request.Owner, request.SessionID)
	if err != nil {
		return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
	}
	var result CommandResult
	err = boundary.WithActiveEffects(ctx, []ownerlifecycle.ExpectedOwner{{Owner: request.Owner, Generation: request.OwnerGeneration}}, func(operationCtx context.Context, client auth.PDSClient) error {
		operationCtx = context.WithValue(operationCtx, deferredApplication{}, prepared.ID)
		protocol, ok := client.(PDSProtocol)
		if !ok {
			return ErrDispatchUnavailable
		}
		transport, err := NewPDSTransport(protocol)
		if err != nil {
			return err
		}
		result, err = service.deleteFenced(operationCtx, transport, prepared, fingerprint, request)
		return err
	})
	if err != nil {
		return CommandResult{}, err
	}
	return service.store.readyResult(ctx, prepared.ID, result)
}

func (service *AddressedCommandService) Put(ctx context.Context, request AddressedPutCommandRequest) (CommandResult, error) {
	rkey, err := validateAddressedPutRequest(request)
	if err != nil {
		return CommandResult{}, err
	}
	var targetURI syntax.ATURI
	if request.StrictExpectedCID {
		targetURI = request.URI
	}
	conditions, err := json.Marshal(struct {
		OwnerGeneration int64        `json:"ownerGeneration"`
		ExpectedCID     syntax.CID   `json:"expectedCid"`
		TargetURI       syntax.ATURI `json:"targetUri,omitempty"`
	}{OwnerGeneration: request.OwnerGeneration, ExpectedCID: request.ExpectedCID, TargetURI: targetURI})
	if err != nil {
		return CommandResult{}, err
	}
	fingerprint, err := RequestFingerprint(RequestFingerprintInput{
		AlgorithmVersion: 1, Owner: request.Owner, OperationKind: request.OperationKind,
		Intent: request.Intent, Conditions: conditions, Blobs: request.Blobs,
	})
	if err != nil {
		return CommandResult{}, err
	}
	prepared, err := service.store.PrepareOrReplay(ctx, PrepareRequest{
		Owner: request.Owner, OwnerGeneration: request.OwnerGeneration,
		OperationKind: request.OperationKind, OperationKey: request.OperationKey,
		FingerprintVersion: 1, Fingerprint: fingerprint, ImmutableRequest: request.Intent,
		SelectedURI: request.URI, SelectedRkey: rkey,
		ExpectedOwner: request.Owner, ExpectedOwnerGeneration: request.OwnerGeneration,
	})
	if err != nil {
		return CommandResult{}, err
	}
	if prepared.State == CommandAccepted || prepared.State == CommandRejected {
		return service.store.Result(ctx, prepared.ID)
	}
	lifecycle, err := service.lifecycles.Get(ctx, request.Owner)
	if err != nil {
		return CommandResult{}, err
	}
	if lifecycle.State == ownerlifecycle.StateTerminal {
		return service.rejectPut(ctx, prepared.ID, request, ownerlifecycle.ErrTerminalOwner)
	}
	if lifecycle.State != ownerlifecycle.StateActive {
		return service.rejectPut(ctx, prepared.ID, request, ownerlifecycle.ErrOwnerNotActive)
	}
	if lifecycle.Generation != request.OwnerGeneration {
		return service.rejectPut(ctx, prepared.ID, request, ownerlifecycle.ErrGenerationChanged)
	}
	boundary, err := service.newBoundary(ctx, request.Owner, request.SessionID)
	if err != nil {
		return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
	}
	var result CommandResult
	err = boundary.WithActiveEffects(ctx, []ownerlifecycle.ExpectedOwner{{Owner: request.Owner, Generation: request.OwnerGeneration}}, func(operationCtx context.Context, client auth.PDSClient) error {
		operationCtx = context.WithValue(operationCtx, deferredApplication{}, prepared.ID)
		protocol, ok := client.(PDSProtocol)
		if !ok {
			return ErrDispatchUnavailable
		}
		transport, err := NewPDSTransport(protocol)
		if err != nil {
			return err
		}
		if request.PrepareLocal != nil {
			if err := service.store.withTransaction(operationCtx, func(tx pgx.Tx) error { return request.PrepareLocal(operationCtx, tx, prepared) }); err != nil {
				return err
			}
		}
		result, err = service.putFenced(operationCtx, transport, prepared, fingerprint, request)
		return err
	})
	if err != nil {
		return CommandResult{}, err
	}
	return service.store.readyResult(ctx, prepared.ID, result)
}

func validateAddressedPutRequest(request AddressedPutCommandRequest) (syntax.RecordKey, error) {
	if request.Owner == "" || request.OwnerGeneration < 1 || request.SessionID == "" || request.OperationKind == "" ||
		request.OperationKey == uuid.Nil || request.URI == "" || request.ExpectedCID == "" ||
		!json.Valid(request.Intent) || (request.BuildRecord == nil && request.BuildPreparedRecord == nil) || request.Accepted == nil || request.Rejected == nil {
		return "", ErrMalformedCommand
	}
	for _, blob := range request.Blobs {
		if blob.CID == "" || blob.MIMEType == "" || blob.Size < 0 {
			return "", ErrMalformedCommand
		}
	}
	parsed, err := syntax.ParseATURI(request.URI.String())
	if err != nil || parsed.Authority().DID() != request.Owner || parsed.Collection() == "" || parsed.RecordKey() == "" {
		return "", ErrMalformedCommand
	}
	if request.allowAbsentProfile && (parsed.Collection() != "app.bsky.actor.profile" || parsed.RecordKey() != "self" || request.ExpectedCID != "*") {
		return "", ErrMalformedCommand
	}
	return parsed.RecordKey(), nil
}

func validateAddressedDeleteRequest(request AddressedDeleteCommandRequest) (syntax.RecordKey, error) {
	if request.Owner == "" || request.OwnerGeneration < 1 || request.SessionID == "" || request.OperationKind == "" ||
		request.OperationKey == uuid.Nil || request.URI == "" || request.ExpectedCID == "" ||
		!json.Valid(request.Intent) || request.AcceptedAbsent == nil || request.Rejected == nil {
		return "", ErrMalformedCommand
	}
	parsed, err := syntax.ParseATURI(request.URI.String())
	if err != nil || parsed.Authority().DID() != request.Owner || parsed.Collection() == "" || parsed.RecordKey() == "" {
		return "", ErrMalformedCommand
	}
	return parsed.RecordKey(), nil
}

func (service *AddressedCommandService) deleteFenced(
	ctx context.Context,
	transport *PDSTransport,
	command PreparedCommand,
	requestFingerprint [32]byte,
	request AddressedDeleteCommandRequest,
) (CommandResult, error) {
	command, firstAttempt, err := service.store.ResumeKnownInvalidSwap(ctx, command)
	if err != nil {
		return CommandResult{}, err
	}
	if firstAttempt > 3 {
		return service.reject(ctx, command.ID, request, ErrRepositoryConflict)
	}
	for attemptNumber := firstAttempt; attemptNumber <= 3; attemptNumber++ {
		record, err := transport.GetRecord(ctx, request.Owner, request.URI)
		if errors.Is(err, auth.ErrRecordNotFound) {
			if service.store.index != nil && command.State != CommandPrepared {
				return service.store.recoverPlan(ctx, transport, command, request.Owner, "", request.AcceptedAbsent(), nil)
			}
			if service.store.index != nil {
				before, err := transport.LatestCommitMetadata(ctx, request.Owner)
				if err != nil {
					return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
				}
				_, err = transport.GetRecord(ctx, request.Owner, request.URI)
				if err == nil {
					return CommandResult{}, ErrRepositoryConflict
				}
				if !errors.Is(err, auth.ErrRecordNotFound) {
					return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
				}
				after, err := transport.LatestCommitMetadata(ctx, request.Owner)
				if err != nil || before != after {
					return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
				}
				return observedSuccess(request.Owner, request.OwnerGeneration, after.Revision, request.AcceptedAbsent(), AuthoritativeRecord{URI: request.URI}), nil
			}
			return service.accept(ctx, command.ID, request.AcceptedAbsent())
		}
		if err != nil {
			return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
		}
		if record.CID != request.ExpectedCID {
			if command.State != CommandPrepared {
				return service.store.UnresolvedResult(ctx, command)
			}
			return service.reject(ctx, command.ID, request, ErrRecordConflict)
		}
		if command.State != CommandPrepared {
			return service.store.UnresolvedResult(ctx, command)
		}
		head, err := transport.LatestCommit(ctx, request.Owner)
		if err != nil {
			return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
		}
		step := DispatchStep{Action: "delete", URI: request.URI, ExpectedCID: request.ExpectedCID}
		dispatchFingerprint, err := DispatchFingerprint(DispatchFingerprintInput{
			AlgorithmVersion: 1, RequestFingerprint: requestFingerprint, RepositoryHead: head, Steps: []DispatchStep{step},
		})
		if err != nil {
			return CommandResult{}, err
		}
		attempt, err := service.store.BeginDispatch(ctx, command.ID, ExactPlan{
			Version: command.ActivePlanVersion + attemptNumber, FingerprintVersion: 1,
			Fingerprint: dispatchFingerprint, RepositoryCID: head,
			RemoteDeadline: service.now().UTC().Add(30 * time.Second), Steps: []DispatchStep{step},
		})
		if err != nil {
			if errors.Is(err, ErrIllegalTransition) {
				return service.store.Result(ctx, command.ID)
			}
			return CommandResult{}, err
		}
		receipt, err := service.store.dispatch(ctx, transport, request.Owner, head, []DispatchStep{step})
		if errors.Is(err, ErrAtomicWritesUnsupported) {
			err = transport.DeleteRecordWithRepositorySwap(ctx, request.Owner, request.URI, head, request.ExpectedCID)
		}
		if errors.Is(err, ErrRepositorySwapConflict) {
			delay, retry := InvalidSwapRetryDelay(attemptNumber, service.jitter)
			if !retry {
				return service.rejectDeleteDispatch(ctx, attempt.ID, command.ID, request, "invalid_swap", ErrRepositoryConflict)
			}
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: DispatchInvalidSwap, ErrorClass: "invalid_swap"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			service.sleep(delay)
			command.ActivePlanVersion++
			continue
		}
		if err != nil {
			var limited *auth.RateLimitError
			if errors.As(err, &limited) {
				return CommandResult{}, service.store.CompleteRateLimitedDispatch(ctx, attempt.ID, err)
			}
			if errors.Is(err, ErrDispatchRejected) {
				return service.rejectDeleteDispatch(ctx, attempt.ID, command.ID, request, "rejected", err)
			}
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: CommandAmbiguous, RetryAfterSeconds: 1, ErrorClass: "transport"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			return service.store.Result(ctx, command.ID)
		}
		terminal := request.AcceptedAbsent()
		if service.store.index != nil && len(receipt.Records) == 0 {
			command.State = CommandDispatching
			command.ActivePlanVersion = attempt.PlanVersion
			return service.store.recoverPlan(ctx, transport, command, request.Owner, "", terminal, nil)
		}
		if err := service.store.CompleteDispatchAndCommand(
			ctx,
			attempt.ID,
			acceptedDispatch(receipt, nil),
			terminal,
		); err != nil {
			return CommandResult{}, err
		}
		return service.store.Result(ctx, command.ID)
	}
	return service.reject(ctx, command.ID, request, ErrRepositoryConflict)
}

func (service *AddressedCommandService) putFenced(
	ctx context.Context,
	transport *PDSTransport,
	command PreparedCommand,
	requestFingerprint [32]byte,
	request AddressedPutCommandRequest,
) (CommandResult, error) {
	command, firstAttempt, err := service.store.ResumeKnownInvalidSwap(ctx, command)
	if err != nil {
		return CommandResult{}, err
	}
	if firstAttempt > 3 {
		return service.rejectPut(ctx, command.ID, request, ErrRepositoryConflict)
	}
	if request.StrictExpectedCID && command.State != CommandPrepared {
		var record AuthoritativeRecord
		var observeErr error
		if request.recoverGuestVisibility {
			record, observeErr = observeGuestProfile(ctx, transport, request.Owner)
		} else {
			record, observeErr = transport.observeRecord(ctx, request.Owner, request.URI)
		}
		if observeErr != nil {
			return service.store.UnresolvedResult(ctx, command)
		}
		dispatched, err := service.store.addressedUpdateBody(ctx, command, request.URI)
		if err != nil {
			return CommandResult{}, err
		}
		matches, err := equalCanonicalJSON(record.Record, dispatched)
		if err != nil {
			return CommandResult{}, err
		}
		recoverPreference := request.recoverGuestVisibility && guestProfilePreference(record.Record) != guestvisibility.Unknown && guestProfilePreference(dispatched) != guestvisibility.Unknown
		if matches || recoverPreference {
			terminal, err := request.Accepted(record)
			if !matches && guestProfilePreference(record.Record) != guestProfilePreference(dispatched) {
				terminal = request.Rejected(ErrRecordConflict)
				if terminal.State == "" {
					terminal.State = CommandRejected
				}
			}
			if err != nil {
				return CommandResult{}, err
			}
			if err := service.store.completeAddressedRecovery(ctx, command, record, terminal, !matches, func(tx pgx.Tx) error {
				if request.FinalizeAccepted != nil {
					return request.FinalizeAccepted(ctx, tx, command, record)
				}
				return nil
			}); err != nil {
				if errors.Is(err, ErrIllegalTransition) {
					return service.store.Result(ctx, command.ID)
				}
				return CommandResult{}, err
			}
			return service.store.Result(ctx, command.ID)
		}
		return service.store.UnresolvedResult(ctx, command)
	}
	for attemptNumber := firstAttempt; attemptNumber <= 3; attemptNumber++ {
		record, err := transport.GetRecord(ctx, request.Owner, request.URI)
		absent := errors.Is(err, auth.ErrRecordNotFound)
		if absent && request.ExpectedCID != "*" {
			if command.State != CommandPrepared {
				return service.store.UnresolvedResult(ctx, command)
			}
			return service.rejectPut(ctx, command.ID, request, ErrRecordConflict)
		}
		if err != nil && !absent {
			return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
		}
		if absent {
			record = AuthoritativeRecord{URI: request.URI}
		}

		if request.StrictExpectedCID && command.State == CommandPrepared && ((absent && !request.allowAbsentProfile) || (!absent && record.CID != request.ExpectedCID)) {
			return service.rejectPut(ctx, command.ID, request, ErrRecordConflict)
		}
		var desired json.RawMessage
		var buildErr error
		if request.BuildPreparedRecord != nil {
			desired, buildErr = request.BuildPreparedRecord(record, command)
		} else {
			desired, buildErr = request.BuildRecord(record)
		}
		if buildErr != nil || !json.Valid(desired) {
			if request.StrictExpectedCID && errors.Is(buildErr, ErrDispatchUnavailable) {
				return CommandResult{}, buildErr
			}
			return service.rejectPut(ctx, command.ID, request, errors.Join(ErrMalformedCommand, buildErr))
		}
		if !absent {
			matches, compareErr := equalCanonicalJSON(record.Record, desired)
			if compareErr != nil {
				return CommandResult{}, compareErr
			}
			if matches {
				if request.FinalizeObserved != nil {
					observed, observeErr := transport.observeRecord(ctx, request.Owner, request.URI)
					if observeErr != nil {
						return CommandResult{}, errors.Join(ErrDispatchUnavailable, observeErr)
					}
					stillMatches, compareErr := equalCanonicalJSON(observed.Record, desired)
					if compareErr != nil {
						return CommandResult{}, compareErr
					}
					if !stillMatches || observed.CID != record.CID {
						return CommandResult{}, ErrRepositoryConflict
					}
					record = observed
				}
				return service.acceptRecord(ctx, command, request, record)
			}
			if request.ExpectedCID == "*" || record.CID != request.ExpectedCID {
				if command.State != CommandPrepared {
					return service.store.UnresolvedResult(ctx, command)
				}
				return service.rejectPut(ctx, command.ID, request, ErrRecordConflict)
			}
		}
		if command.State != CommandPrepared {
			return service.store.UnresolvedResult(ctx, command)
		}
		var head syntax.CID
		var headRevision syntax.TID
		if request.StrictExpectedCID {
			if !transport.hasWriteReceipts() {
				return CommandResult{}, errors.Join(ErrDispatchUnavailable, auth.ErrCommitMetadataUnavailable)
			}
			commit, readErr := transport.LatestCommitMetadata(ctx, request.Owner)
			head, headRevision, err = commit.CID, commit.Revision, readErr
		} else {
			head, err = transport.LatestCommit(ctx, request.Owner)
		}
		if err != nil {
			return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
		}
		action := "update"
		expectedCID := request.ExpectedCID
		if request.ExpectedCID == "*" {
			action = "create"
			expectedCID = ""
		}
		step := DispatchStep{Action: action, URI: request.URI, Body: desired, ExpectedCID: expectedCID}
		dispatchFingerprint, err := DispatchFingerprint(DispatchFingerprintInput{
			AlgorithmVersion: 1, RequestFingerprint: requestFingerprint, RepositoryHead: head, Steps: []DispatchStep{step},
		})
		if err != nil {
			return CommandResult{}, err
		}
		attempt, err := service.store.beginDispatch(ctx, command.ID, ExactPlan{
			Version: command.ActivePlanVersion + attemptNumber, FingerprintVersion: 1,
			Fingerprint: dispatchFingerprint, RepositoryCID: head, RepositoryRevision: headRevision,
			RemoteDeadline: service.now().UTC().Add(30 * time.Second), Steps: []DispatchStep{step},
		}, request.AuthorizeDispatch)
		if err != nil {
			if errors.Is(err, ErrIllegalTransition) {
				return service.store.Result(ctx, command.ID)
			}
			return CommandResult{}, err
		}
		var receipt auth.RepositoryWriteReceipt
		if request.StrictExpectedCID || (service.store.index != nil && transport.hasWriteReceipts()) {
			receipt, err = transport.ApplyWritesWithCommit(ctx, request.Owner, head, []DispatchStep{step})
			if err == nil && (receipt.Commit.CID == "" || receipt.Commit.Revision == "" || len(receipt.Records) != 1 || receipt.Records[0].URI != request.URI || receipt.Records[0].CID == "") {
				err = auth.ErrCommitMetadataUnavailable
			}
		} else {
			err = transport.ApplyWrites(ctx, request.Owner, head, []DispatchStep{step})
		}
		if errors.Is(err, ErrRepositorySwapConflict) {
			delay, retry := InvalidSwapRetryDelay(attemptNumber, service.jitter)
			if !retry {
				return service.rejectPutDispatch(ctx, attempt.ID, command.ID, request, "invalid_swap", ErrRepositoryConflict)
			}
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: DispatchInvalidSwap, ErrorClass: "invalid_swap"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			service.sleep(delay)
			command.ActivePlanVersion++
			continue
		}
		if err != nil {
			var limited *auth.RateLimitError
			if errors.As(err, &limited) {
				return CommandResult{}, service.store.CompleteRateLimitedDispatch(ctx, attempt.ID, err)
			}
			if errors.Is(err, ErrAtomicWritesUnsupported) || errors.Is(err, ErrDispatchRejected) {
				errorClass := "rejected"
				if errors.Is(err, ErrAtomicWritesUnsupported) {
					errorClass = "unsupported"
				}
				return service.rejectPutDispatch(ctx, attempt.ID, command.ID, request, errorClass, err)
			}
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: CommandAmbiguous, RetryAfterSeconds: 1, ErrorClass: "transport"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			return service.store.Result(ctx, command.ID)
		}
		var authoritative AuthoritativeRecord
		if receipt.Commit.CID != "" && receipt.Commit.Revision != "" && len(receipt.Records) == 1 && receipt.Records[0].URI == request.URI && receipt.Records[0].CID != "" {
			authoritative = AuthoritativeRecord{URI: request.URI, CID: receipt.Records[0].CID, Record: desired, CommitCID: receipt.Commit.CID, Revision: receipt.Commit.Revision}
		} else {
			authoritative, err = transport.GetRecord(ctx, request.Owner, request.URI)
			if request.StrictExpectedCID {
				authoritative.CommitCID = receipt.Commit.CID
				authoritative.Revision = receipt.Commit.Revision
			}
		}
		if err != nil {
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: CommandAmbiguous, RetryAfterSeconds: 1, ErrorClass: "result_read"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			return service.store.Result(ctx, command.ID)
		}
		matches, compareErr := equalCanonicalJSON(authoritative.Record, desired)
		if compareErr != nil || !matches {
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: CommandAmbiguous, RetryAfterSeconds: 1, ErrorClass: "result_mismatch"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			return service.store.Result(ctx, command.ID)
		}
		terminal, err := request.Accepted(authoritative)
		if err != nil {
			return CommandResult{}, err
		}
		if err := service.store.completeDispatchAndCommand(
			ctx,
			attempt.ID,
			acceptedDispatch(receipt, authoritative.Record),
			terminal,
			func(tx pgx.Tx) error {
				if request.FinalizeAccepted != nil {
					return request.FinalizeAccepted(ctx, tx, command, authoritative)
				}
				return nil
			},
		); err != nil {
			return CommandResult{}, err
		}
		return service.store.Result(ctx, command.ID)
	}
	return service.rejectPut(ctx, command.ID, request, ErrRepositoryConflict)
}

func (service *AddressedCommandService) acceptRecord(
	ctx context.Context,
	command PreparedCommand,
	request AddressedPutCommandRequest,
	record AuthoritativeRecord,
) (CommandResult, error) {
	terminal, err := request.Accepted(record)
	if err != nil {
		return CommandResult{}, err
	}
	if request.FinalizeObserved == nil {
		return service.accept(ctx, command.ID, terminal)
	}
	err = service.store.completeCommandWithHook(ctx, command.ID, terminal, func(tx pgx.Tx) error {
		return request.FinalizeObserved(ctx, tx, command, record)
	})
	if errors.Is(err, ErrIllegalTransition) {
		return service.store.Result(ctx, command.ID)
	}
	if err != nil {
		return CommandResult{}, err
	}
	return service.store.Result(ctx, command.ID)
}

func (service *AddressedCommandService) accept(ctx context.Context, commandID uuid.UUID, terminal TerminalResult) (CommandResult, error) {
	if err := service.store.CompleteCommand(ctx, commandID, terminal); err != nil {
		if errors.Is(err, ErrIllegalTransition) {
			return service.store.Result(ctx, commandID)
		}
		return CommandResult{}, err
	}
	return service.store.Result(ctx, commandID)
}

func (service *AddressedCommandService) reject(
	ctx context.Context,
	commandID uuid.UUID,
	request AddressedDeleteCommandRequest,
	cause error,
) (CommandResult, error) {
	terminal := request.Rejected(cause)
	if terminal.State == "" {
		terminal.State = CommandRejected
	}
	if err := service.store.CompleteCommand(ctx, commandID, terminal); err != nil {
		if errors.Is(err, ErrIllegalTransition) {
			return service.store.Result(ctx, commandID)
		}
		return CommandResult{}, err
	}
	return service.store.Result(ctx, commandID)
}

func (service *AddressedCommandService) rejectPut(
	ctx context.Context,
	commandID uuid.UUID,
	request AddressedPutCommandRequest,
	cause error,
) (CommandResult, error) {
	terminal := request.Rejected(cause)
	if terminal.State == "" {
		terminal.State = CommandRejected
	}
	if err := service.store.CompleteCommand(ctx, commandID, terminal); err != nil {
		if errors.Is(err, ErrIllegalTransition) {
			return service.store.Result(ctx, commandID)
		}
		return CommandResult{}, err
	}
	return service.store.Result(ctx, commandID)
}

func (service *AddressedCommandService) rejectDeleteDispatch(
	ctx context.Context,
	attemptID uuid.UUID,
	commandID uuid.UUID,
	request AddressedDeleteCommandRequest,
	errorClass string,
	cause error,
) (CommandResult, error) {
	terminal := request.Rejected(cause)
	if terminal.State == "" {
		terminal.State = CommandRejected
	}
	if err := service.store.CompleteDispatchAndCommand(ctx, attemptID, DispatchCompletion{Outcome: CommandRejected, ErrorClass: errorClass}, terminal); err != nil {
		return CommandResult{}, err
	}
	return service.store.Result(ctx, commandID)
}

func (service *AddressedCommandService) rejectPutDispatch(
	ctx context.Context,
	attemptID uuid.UUID,
	commandID uuid.UUID,
	request AddressedPutCommandRequest,
	errorClass string,
	cause error,
) (CommandResult, error) {
	terminal := request.Rejected(cause)
	if terminal.State == "" {
		terminal.State = CommandRejected
	}
	if err := service.store.CompleteDispatchAndCommand(ctx, attemptID, DispatchCompletion{Outcome: CommandRejected, ErrorClass: errorClass}, terminal); err != nil {
		return CommandResult{}, err
	}
	return service.store.Result(ctx, commandID)
}
