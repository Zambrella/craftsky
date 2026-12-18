package pdscommands

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/recordjson"
)

type AppendCommandServiceConfig struct {
	Store        *Store
	Lifecycles   *ownerlifecycle.Store
	NewBoundary  ActivePDSBoundaryFactory
	NewRecordKey func() (syntax.RecordKey, error)
	Now          func() time.Time
	Sleep        func(time.Duration)
	Jitter       func(int) int
}

type AppendCommandService struct {
	store        *Store
	lifecycles   *ownerlifecycle.Store
	newBoundary  ActivePDSBoundaryFactory
	newRecordKey func() (syntax.RecordKey, error)
	now          func() time.Time
	sleep        func(time.Duration)
	jitter       func(int) int
}

type AppendCommandRequest struct {
	Owner           syntax.DID
	OwnerGeneration int64
	Targets         []syntax.DID
	SessionID       string
	OperationKind   string
	OperationKey    uuid.UUID
	Collection      syntax.NSID
	// SelectedRkey is optional for callers with a deterministic create-only identity.
	SelectedRkey    syntax.RecordKey
	SelectRecordKey func(context.Context, pgx.Tx) (syntax.RecordKey, error)
	// CheckPrepared validates a revocable reservation under the post publication
	// fence before the command can dispatch or recover a PDS write.
	CheckPrepared func(context.Context, pgx.Tx, PreparedCommand) (bool, error)
	// AuthorizeDispatch runs in the transaction that records each write attempt,
	// after potentially slow remote reads have finished.
	AuthorizeDispatch func(context.Context, pgx.Tx) error
	Intent            json.RawMessage
	Blobs             []BlobReference
	BuildRecord       func(time.Time) (json.RawMessage, error)
	Accepted          func(AuthoritativeRecord) (TerminalResult, error)
	FinalizeAccepted  func(context.Context, pgx.Tx, PreparedCommand, AuthoritativeRecord) error
	Rejected          func(error) TerminalResult
}

func NewAppendCommandService(config AppendCommandServiceConfig) (*AppendCommandService, error) {
	if config.Store == nil || config.Lifecycles == nil || config.NewBoundary == nil || config.NewRecordKey == nil {
		return nil, errors.New("append command service dependencies are unavailable")
	}
	if config.Now == nil {
		config.Now = time.Now
	}
	if config.Sleep == nil {
		config.Sleep = time.Sleep
	}
	return &AppendCommandService{
		store: config.Store, lifecycles: config.Lifecycles, newBoundary: config.NewBoundary,
		newRecordKey: config.NewRecordKey, now: config.Now, sleep: config.Sleep, jitter: config.Jitter,
	}, nil
}

func (service *AppendCommandService) LookupCommand(ctx context.Context, owner syntax.DID, kind string, key uuid.UUID) (*ReplayCommand, error) {
	return service.store.LookupCommand(ctx, owner, kind, key)
}

func (service *AppendCommandService) Execute(ctx context.Context, request AppendCommandRequest) (CommandResult, error) {
	if err := validateAppendCommandRequest(request); err != nil {
		return CommandResult{}, err
	}
	expected, err := service.resolveExpectedOwners(ctx, request)
	if err != nil {
		return CommandResult{}, err
	}
	fingerprint, err := appendRequestFingerprint(request, expected)
	if err != nil {
		return CommandResult{}, err
	}
	prepared, err := service.store.PrepareOrReplayWithTransactionalSelection(ctx, PrepareRequest{
		Owner: request.Owner, OwnerGeneration: request.OwnerGeneration,
		OperationKind: request.OperationKind, OperationKey: request.OperationKey,
		FingerprintVersion: 1, Fingerprint: fingerprint, ImmutableRequest: request.Intent,
		ExpectedOwner: request.Owner, ExpectedOwnerGeneration: request.OwnerGeneration,
	}, func(selectionCtx context.Context, tx pgx.Tx) (syntax.ATURI, syntax.RecordKey, error) {
		rkey := request.SelectedRkey
		var err error
		if request.SelectRecordKey != nil {
			rkey, err = request.SelectRecordKey(selectionCtx, tx)
		} else if rkey == "" {
			rkey, err = service.newRecordKey()
		}
		if err != nil {
			return "", "", fmt.Errorf("allocate append record key: %w", err)
		}
		if _, err := syntax.ParseRecordKey(rkey.String()); err != nil {
			return "", "", ErrMalformedCommand
		}
		uri := syntax.ATURI("at://" + request.Owner.String() + "/" + request.Collection.String() + "/" + rkey.String())
		return uri, rkey, nil
	})
	if err != nil {
		return CommandResult{}, err
	}
	if prepared.State == CommandAccepted || prepared.State == CommandRejected {
		return service.store.Result(ctx, prepared.ID)
	}
	record, err := request.BuildRecord(prepared.CreatedAt.UTC())
	if err != nil || !json.Valid(record) {
		return service.reject(ctx, prepared.ID, request, errors.Join(ErrMalformedCommand, err))
	}
	boundary, err := service.newBoundary(ctx, request.Owner, request.SessionID)
	if err != nil {
		return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
	}
	var result CommandResult
	err = boundary.WithActiveEffects(ctx, expected, func(operationCtx context.Context, client auth.PDSClient) error {
		operationCtx = context.WithValue(operationCtx, deferredApplication{}, prepared.ID)
		protocol, ok := client.(PDSProtocol)
		if !ok {
			return ErrDispatchUnavailable
		}
		transport, err := NewPDSTransport(protocol)
		if err != nil {
			return err
		}
		result, err = service.executeFenced(operationCtx, transport, prepared, fingerprint, record, request)
		return err
	})
	if err != nil {
		return CommandResult{}, err
	}
	return service.store.readyResult(ctx, prepared.ID, result)
}

func (service *AppendCommandService) executeAlreadyFenced(
	ctx context.Context,
	protocol PDSProtocol,
	expected []ownerlifecycle.ExpectedOwner,
	request FencedAppendCommandRequest,
) (CommandResult, error) {
	if err := validateAppendCommandRequest(request.Command); err != nil ||
		request.SelectedURI == "" || request.SelectedRkey == "" {
		return CommandResult{}, ErrMalformedCommand
	}
	if err := validateSelectedAppendIdentity(request); err != nil {
		return CommandResult{}, err
	}
	if !appendRequestMatchesFence(request.Command, expected) {
		return CommandResult{}, ownerlifecycle.ErrFenceRequired
	}
	fingerprint, err := appendRequestFingerprint(request.Command, expected)
	if err != nil {
		return CommandResult{}, err
	}
	prepared, err := service.store.PrepareOrReplay(ctx, PrepareRequest{
		Owner: request.Command.Owner, OwnerGeneration: request.Command.OwnerGeneration,
		OperationKind: request.Command.OperationKind, OperationKey: request.Command.OperationKey,
		FingerprintVersion: 1, Fingerprint: fingerprint, ImmutableRequest: request.Command.Intent,
		SelectedURI: request.SelectedURI, SelectedRkey: request.SelectedRkey,
		ExpectedOwner: request.Command.Owner, ExpectedOwnerGeneration: request.Command.OwnerGeneration,
	})
	if err != nil {
		return CommandResult{}, err
	}
	if prepared.SelectedURI != request.SelectedURI || prepared.SelectedRkey != request.SelectedRkey {
		return CommandResult{}, ErrIdempotencyConflict
	}
	// Scheduled publication reopens this journal entry after both guards exit.
	ctx = context.WithValue(ctx, deferredApplication{}, prepared.ID)
	if prepared.State == CommandAccepted || prepared.State == CommandRejected {
		return service.store.Result(ctx, prepared.ID)
	}
	record, err := request.Command.BuildRecord(prepared.CreatedAt.UTC())
	if err != nil || !json.Valid(record) {
		return service.reject(ctx, prepared.ID, request.Command, errors.Join(ErrMalformedCommand, err))
	}
	transport, err := NewPDSTransport(protocol)
	if err != nil {
		return CommandResult{}, err
	}
	return service.executeFenced(
		ctx,
		transport,
		prepared,
		fingerprint,
		record,
		request.Command,
	)
}

func appendRequestFingerprint(
	request AppendCommandRequest,
	expected []ownerlifecycle.ExpectedOwner,
) ([32]byte, error) {
	conditions, err := json.Marshal(struct {
		Owners []ownerlifecycle.ExpectedOwner `json:"owners"`
		Rkey   syntax.RecordKey               `json:"selectedRkey,omitempty"`
	}{Owners: expected, Rkey: request.SelectedRkey})
	if err != nil {
		return [32]byte{}, err
	}
	return RequestFingerprint(RequestFingerprintInput{
		AlgorithmVersion: 1,
		Owner:            request.Owner,
		OperationKind:    request.OperationKind,
		Intent:           request.Intent,
		Conditions:       conditions,
		Blobs:            request.Blobs,
	})
}

func appendRequestMatchesFence(
	request AppendCommandRequest,
	expected []ownerlifecycle.ExpectedOwner,
) bool {
	if len(request.Targets) != 0 || len(expected) != 1 {
		return false
	}
	return expected[0].Owner == request.Owner &&
		expected[0].Generation == request.OwnerGeneration &&
		!expected[0].AllowMissing
}

func validateAppendCommandRequest(request AppendCommandRequest) error {
	if request.Owner == "" || request.OwnerGeneration < 1 || request.SessionID == "" || request.OperationKind == "" ||
		request.OperationKey == uuid.Nil || request.Collection == "" || !json.Valid(request.Intent) ||
		request.BuildRecord == nil || request.Accepted == nil || request.Rejected == nil {
		return ErrMalformedCommand
	}
	if request.SelectedRkey != "" {
		if _, err := syntax.ParseRecordKey(request.SelectedRkey.String()); err != nil {
			return ErrMalformedCommand
		}
	}
	for _, blob := range request.Blobs {
		if blob.CID == "" || blob.MIMEType == "" || blob.Size < 0 {
			return ErrMalformedCommand
		}
	}
	return nil
}

func (service *AppendCommandService) executeFenced(
	ctx context.Context,
	transport *PDSTransport,
	command PreparedCommand,
	requestFingerprint [32]byte,
	record json.RawMessage,
	request AppendCommandRequest,
) (CommandResult, error) {
	if request.CheckPrepared == nil {
		return service.executePrepared(ctx, transport, command, requestFingerprint, record, request)
	}
	var result CommandResult
	err := service.lifecycles.WithPostPublicationFence(ctx, command.SelectedURI, func(postCtx context.Context) error {
		var active bool
		err := service.store.withTransaction(postCtx, func(tx pgx.Tx) error {
			var err error
			active, err = request.CheckPrepared(postCtx, tx, command)
			return err
		})
		if err != nil {
			return err
		}
		if !active {
			result, err = service.reject(postCtx, command.ID, request, ErrRecordConflict)
		} else {
			result, err = service.executePrepared(postCtx, transport, command, requestFingerprint, record, request)
		}
		return err
	})
	return result, err
}

func (service *AppendCommandService) executePrepared(
	ctx context.Context,
	transport *PDSTransport,
	command PreparedCommand,
	requestFingerprint [32]byte,
	record json.RawMessage,
	request AppendCommandRequest,
) (CommandResult, error) {
	var firstAttempt int
	var err error
	command, firstAttempt, err = service.store.ResumeKnownInvalidSwap(ctx, command)
	if err != nil {
		return CommandResult{}, err
	}
	if firstAttempt > 3 {
		return service.reject(ctx, command.ID, request, ErrRepositoryConflict)
	}
	for attemptNumber := firstAttempt; attemptNumber <= 3; attemptNumber++ {
		authoritative, err := transport.GetRecord(ctx, request.Owner, command.SelectedURI)
		switch {
		case err == nil:
			equal, compareErr := equalCanonicalJSON(authoritative.Record, record)
			if compareErr != nil || !equal {
				if command.State != CommandPrepared {
					return service.store.UnresolvedResult(ctx, command)
				}
				return service.reject(ctx, command.ID, request, ErrIdempotencyConflict)
			}
			if service.store.index != nil && command.State != CommandPrepared {
				observed, observeErr := transport.observeRecord(ctx, request.Owner, command.SelectedURI)
				expected, cidErr := recordjson.RecordCID(record)
				actual, bodyErr := recordjson.RecordCID(observed.Record)
				if observeErr != nil || cidErr != nil || bodyErr != nil || observed.CID != expected || actual != expected || observed.URI != command.SelectedURI {
					return service.store.UnresolvedResult(ctx, command)
				}
				authoritative = observed
			}
			return service.acceptRecord(ctx, command, request, authoritative)
		case !errors.Is(err, auth.ErrRecordNotFound):
			return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
		}
		if command.State != CommandPrepared {
			return service.store.UnresolvedResult(ctx, command)
		}
		head, err := transport.LatestCommit(ctx, request.Owner)
		if err != nil {
			return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
		}
		step := DispatchStep{Action: "create", URI: command.SelectedURI, Body: record}
		generated, err := json.Marshal(struct {
			Rkey      syntax.RecordKey `json:"rkey"`
			CreatedAt time.Time        `json:"createdAt"`
		}{Rkey: command.SelectedRkey, CreatedAt: command.CreatedAt.UTC()})
		if err != nil {
			return CommandResult{}, err
		}
		dispatchFingerprint, err := DispatchFingerprint(DispatchFingerprintInput{
			AlgorithmVersion: 1, RequestFingerprint: requestFingerprint,
			RepositoryHead: head, Generated: generated, Steps: []DispatchStep{step},
		})
		if err != nil {
			return CommandResult{}, err
		}
		attempt, err := service.store.beginDispatch(ctx, command.ID, ExactPlan{
			Version: command.ActivePlanVersion + attemptNumber, FingerprintVersion: 1,
			Fingerprint: dispatchFingerprint, RepositoryCID: head,
			RemoteDeadline: service.now().UTC().Add(30 * time.Second), Steps: []DispatchStep{step},
		}, request.AuthorizeDispatch)
		if err != nil {
			if errors.Is(err, ErrIllegalTransition) {
				return service.store.Result(ctx, command.ID)
			}
			return CommandResult{}, err
		}
		receipt, err := service.store.dispatch(ctx, transport, request.Owner, head, []DispatchStep{step})
		if errors.Is(err, ErrRepositorySwapConflict) {
			delay, retry := InvalidSwapRetryDelay(attemptNumber, service.jitter)
			if !retry {
				return service.rejectDispatch(ctx, attempt.ID, command.ID, request, "invalid_swap", ErrRepositoryConflict)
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
				return service.rejectDispatch(ctx, attempt.ID, command.ID, request, errorClass, err)
			}
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: CommandAmbiguous, RetryAfterSeconds: 1, ErrorClass: "transport"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			return service.resultWithDiagnosticCause(ctx, command.ID, err)
		}
		if receipt.Commit.Revision != "" {
			authoritative = AuthoritativeRecord{URI: step.URI, CID: receipt.Records[0].CID, Record: record, CommitCID: receipt.Commit.CID, Revision: receipt.Commit.Revision}
		} else {
			authoritative, err = transport.GetRecord(ctx, request.Owner, command.SelectedURI)
		}
		if err != nil {
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: CommandAmbiguous, RetryAfterSeconds: 1, ErrorClass: "result_read"}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			return service.resultWithDiagnosticCause(ctx, command.ID, err)
		}
		equal, compareErr := equalCanonicalJSON(authoritative.Record, record)
		if compareErr != nil || !equal {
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
	return service.reject(ctx, command.ID, request, ErrRepositoryConflict)
}

func validateSelectedAppendIdentity(request FencedAppendCommandRequest) error {
	parsed, err := syntax.ParseATURI(request.SelectedURI.String())
	if err != nil || parsed.Authority().DID() != request.Command.Owner ||
		parsed.Collection() != request.Command.Collection ||
		parsed.RecordKey() != request.SelectedRkey {
		return ErrMalformedCommand
	}
	return nil
}

func (service *AppendCommandService) resolveExpectedOwners(
	ctx context.Context,
	request AppendCommandRequest,
) ([]ownerlifecycle.ExpectedOwner, error) {
	owners := append([]syntax.DID{request.Owner}, request.Targets...)
	canonical, err := ownerlifecycle.CanonicalOwners(owners)
	if err != nil {
		return nil, err
	}
	expected := make([]ownerlifecycle.ExpectedOwner, 0, len(canonical))
	for _, owner := range canonical {
		lifecycle, err := service.lifecycles.Get(ctx, owner)
		if errors.Is(err, pgx.ErrNoRows) && owner != request.Owner {
			expected = append(expected, ownerlifecycle.ExpectedOwner{Owner: owner, AllowMissing: true})
			continue
		}
		if err != nil {
			return nil, err
		}
		if lifecycle.State == ownerlifecycle.StateTerminal {
			return nil, ownerlifecycle.ErrTerminalOwner
		}
		if lifecycle.State != ownerlifecycle.StateActive {
			return nil, ownerlifecycle.ErrOwnerNotActive
		}
		if owner == request.Owner && lifecycle.Generation != request.OwnerGeneration {
			return nil, ownerlifecycle.ErrGenerationChanged
		}
		expected = append(expected, ownerlifecycle.ExpectedOwner{Owner: owner, Generation: lifecycle.Generation})
	}
	return expected, nil
}

func (service *AppendCommandService) acceptRecord(
	ctx context.Context,
	command PreparedCommand,
	request AppendCommandRequest,
	record AuthoritativeRecord,
) (CommandResult, error) {
	terminal, err := request.Accepted(record)
	if err != nil {
		return CommandResult{}, err
	}
	finalize := func(tx pgx.Tx) error {
		if request.FinalizeAccepted != nil {
			return request.FinalizeAccepted(ctx, tx, command, record)
		}
		return nil
	}
	if record.ObservationRevision != "" {
		err = service.store.completeAddressedRecovery(ctx, command, record, terminal, false, finalize)
		if err != nil && !errors.Is(err, ErrIllegalTransition) {
			return CommandResult{}, err
		}
		return service.store.Result(ctx, command.ID)
	}
	return service.accept(ctx, command.ID, terminal, finalize)
}

func (service *AppendCommandService) accept(ctx context.Context, commandID uuid.UUID, terminal TerminalResult, finalize func(pgx.Tx) error) (CommandResult, error) {
	if err := service.store.completeCommandWithHook(ctx, commandID, terminal, finalize); err != nil {
		if errors.Is(err, ErrIllegalTransition) {
			return service.store.Result(ctx, commandID)
		}
		return CommandResult{}, err
	}
	return service.store.Result(ctx, commandID)
}

func (service *AppendCommandService) reject(
	ctx context.Context,
	commandID uuid.UUID,
	request AppendCommandRequest,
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
	return service.resultWithDiagnosticCause(ctx, commandID, cause)
}

func (service *AppendCommandService) rejectDispatch(
	ctx context.Context,
	attemptID uuid.UUID,
	commandID uuid.UUID,
	request AppendCommandRequest,
	errorClass string,
	cause error,
) (CommandResult, error) {
	terminal := request.Rejected(cause)
	if terminal.State == "" {
		terminal.State = CommandRejected
	}
	if err := service.store.CompleteDispatchAndCommand(
		ctx,
		attemptID,
		DispatchCompletion{Outcome: CommandRejected, ErrorClass: errorClass},
		terminal,
	); err != nil {
		return CommandResult{}, err
	}
	return service.resultWithDiagnosticCause(ctx, commandID, cause)
}

func (service *AppendCommandService) resultWithDiagnosticCause(ctx context.Context, commandID uuid.UUID, cause error) (CommandResult, error) {
	result, err := service.store.Result(ctx, commandID)
	if err == nil {
		result.DiagnosticCause = cause
	}
	return result, err
}
