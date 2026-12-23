package pdscommands

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/ownerlifecycle"
)

type CompoundCommandServiceConfig struct {
	Store       *Store
	Lifecycles  *ownerlifecycle.Store
	NewBoundary ActivePDSBoundaryFactory
	Now         func() time.Time
	Sleep       func(time.Duration)
	Jitter      func(int) int
}

type CompoundCommandService struct {
	store       *Store
	lifecycles  *ownerlifecycle.Store
	newBoundary ActivePDSBoundaryFactory
	now         func() time.Time
	sleep       func(time.Duration)
	jitter      func(int) int
}

type CompoundPutRecordRequest struct {
	// ReadOnly includes a source in the stable snapshot but never dispatches a write.
	ReadOnly    bool
	URI         syntax.ATURI
	BuildRecord func(AuthoritativeRecord) (json.RawMessage, error)
	// Delete is reserved for explicit removal of an owner's profile-link record.
	Delete bool
}

type CompoundPutCommandRequest struct {
	Owner           syntax.DID
	OwnerGeneration int64
	SessionID       string
	OperationKind   string
	OperationKey    uuid.UUID
	Intent          json.RawMessage
	Blobs           []BlobReference
	Records         []CompoundPutRecordRequest
	// BuildRecords optionally builds a bounded set of interdependent records
	// from one stable repository snapshot (e.g. links and profile strong refs).
	BuildRecords func([]AuthoritativeRecord) ([]json.RawMessage, error)
	Accepted     func([]AuthoritativeRecord) (TerminalResult, error)
	Rejected     func(error) TerminalResult
}

func NewCompoundCommandService(config CompoundCommandServiceConfig) (*CompoundCommandService, error) {
	if config.Store == nil || config.Lifecycles == nil || config.NewBoundary == nil {
		return nil, errors.New("compound command service dependencies are unavailable")
	}
	if config.Now == nil {
		config.Now = time.Now
	}
	if config.Sleep == nil {
		config.Sleep = time.Sleep
	}
	return &CompoundCommandService{
		store: config.Store, lifecycles: config.Lifecycles, newBoundary: config.NewBoundary,
		now: config.Now, sleep: config.Sleep, jitter: config.Jitter,
	}, nil
}

func (service *CompoundCommandService) Put(ctx context.Context, request CompoundPutCommandRequest) (CommandResult, error) {
	rkeys, err := validateCompoundPutRequest(request)
	if err != nil {
		return CommandResult{}, err
	}
	uris := make([]syntax.ATURI, len(request.Records))
	for i, record := range request.Records {
		uris[i] = record.URI
	}
	conditions, err := json.Marshal(struct {
		OwnerGeneration int64          `json:"ownerGeneration"`
		URIs            []syntax.ATURI `json:"uris"`
	}{OwnerGeneration: request.OwnerGeneration, URIs: uris})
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
	selected := 0
	for selected < len(request.Records) && request.Records[selected].ReadOnly {
		selected++
	}
	if selected == len(request.Records) {
		return CommandResult{}, ErrMalformedCommand
	}
	prepared, err := service.store.PrepareOrReplay(ctx, PrepareRequest{
		Owner: request.Owner, OwnerGeneration: request.OwnerGeneration,
		OperationKind: request.OperationKind, OperationKey: request.OperationKey,
		FingerprintVersion: 1, Fingerprint: fingerprint, ImmutableRequest: request.Intent,
		SelectedURI: request.Records[selected].URI, SelectedRkey: rkeys[selected],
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
		result, err = service.putFenced(operationCtx, transport, prepared, fingerprint, request)
		return err
	})
	if err != nil {
		return CommandResult{}, err
	}
	return service.store.readyResult(ctx, prepared.ID, result)
}

func validateCompoundPutRequest(request CompoundPutCommandRequest) ([]syntax.RecordKey, error) {
	if request.Owner == "" || request.OwnerGeneration < 1 || request.SessionID == "" || request.OperationKind == "" ||
		request.OperationKey == uuid.Nil || !json.Valid(request.Intent) || len(request.Records) < 2 || len(request.Records) > 22 ||
		request.Accepted == nil || request.Rejected == nil {
		return nil, ErrMalformedCommand
	}
	rkeys := make([]syntax.RecordKey, len(request.Records))
	seen := make(map[syntax.ATURI]struct{}, len(request.Records))
	for index, record := range request.Records {
		if record.URI == "" || (record.BuildRecord == nil && request.BuildRecords == nil) {
			return nil, ErrMalformedCommand
		}
		parsed, err := syntax.ParseATURI(record.URI.String())
		if err != nil || parsed.Authority().DID() != request.Owner || parsed.Collection() == "" || parsed.RecordKey() == "" {
			return nil, ErrMalformedCommand
		}
		if record.ReadOnly && (record.Delete || parsed.Collection() != "app.bsky.actor.profile" || request.BuildRecords == nil) {
			return nil, ErrMalformedCommand
		}
		if record.Delete && parsed.Collection() != "app.bsky.actor.link" {
			return nil, ErrMalformedCommand
		}
		if _, duplicate := seen[record.URI]; duplicate {
			return nil, ErrMalformedCommand
		}
		seen[record.URI] = struct{}{}
		rkeys[index] = parsed.RecordKey()
	}
	for _, blob := range request.Blobs {
		if blob.CID == "" || blob.MIMEType == "" || blob.Size < 0 {
			return nil, ErrMalformedCommand
		}
	}
	return rkeys, nil
}

func (service *CompoundCommandService) putFenced(
	ctx context.Context,
	transport *PDSTransport,
	command PreparedCommand,
	requestFingerprint [32]byte,
	request CompoundPutCommandRequest,
) (CommandResult, error) {
	command, firstAttempt, err := service.store.ResumeKnownInvalidSwap(ctx, command)
	if err != nil {
		return CommandResult{}, err
	}
	if firstAttempt > 3 {
		return service.reject(ctx, command.ID, request, ErrRepositoryConflict)
	}
	for attemptNumber := firstAttempt; attemptNumber <= 3; attemptNumber++ {
		head, current, err := readStableCompoundRecords(ctx, transport, request.Owner, request.Records)
		if err != nil {
			if errors.Is(err, ErrRepositoryConflict) {
				delay, retry := InvalidSwapRetryDelay(attemptNumber, service.jitter)
				if retry {
					service.sleep(delay)
					continue
				}
				return service.reject(ctx, command.ID, request, err)
			}
			return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
		}
		desired := make([]json.RawMessage, len(request.Records))
		if request.BuildRecords != nil {
			desired, err = request.BuildRecords(current)
			if err != nil || len(desired) != len(current) {
				return service.reject(ctx, command.ID, request, errors.Join(ErrMalformedCommand, err))
			}
		}
		unchanged := make([]bool, len(request.Records))
		allMatch := true
		for index, record := range request.Records {
			// A snapshot-dependent builder can retain a source unchanged,
			// including a missing record or a link it decided not to delete.
			if record.ReadOnly || (request.BuildRecords != nil && bytes.Equal(desired[index], current[index].Record)) {
				unchanged[index] = true
				desired[index] = current[index].Record
				continue
			}
			if record.Delete {
				if len(desired[index]) != 0 {
					return service.reject(ctx, command.ID, request, ErrMalformedCommand)
				}
				unchanged[index] = current[index].CID == ""
				allMatch = allMatch && unchanged[index]
				continue
			}
			if request.BuildRecords == nil {
				desired[index], err = record.BuildRecord(current[index])
			}
			if err != nil || !json.Valid(desired[index]) {
				return service.reject(ctx, command.ID, request, errors.Join(ErrMalformedCommand, err))
			}
			if current[index].CID == "" {
				allMatch = false
				continue
			}
			matches, compareErr := equalCanonicalJSON(current[index].Record, desired[index])
			if compareErr != nil {
				return CommandResult{}, compareErr
			}
			unchanged[index] = matches
			allMatch = allMatch && matches
		}
		if allMatch {
			if service.store.index != nil && command.State != CommandPrepared {
				terminal, err := request.Accepted(current)
				if err != nil {
					return CommandResult{}, err
				}
				return service.store.recoverPlan(ctx, transport, command, request.Owner, head, terminal, current)
			}
			if service.store.index != nil {
				commit, err := transport.LatestCommitMetadata(ctx, request.Owner)
				if err != nil || commit.CID != head {
					return CommandResult{}, errors.Join(ErrDispatchUnavailable, err)
				}
				terminal, err := request.Accepted(current)
				if err != nil {
					return CommandResult{}, err
				}
				return observedSuccess(request.Owner, request.OwnerGeneration, commit.Revision, terminal, current...), nil
			}
			return service.acceptRecords(ctx, command.ID, request, current)
		}
		if command.State != CommandPrepared {
			return service.store.UnresolvedResult(ctx, command)
		}
		steps := make([]DispatchStep, 0, len(request.Records))
		for index, record := range request.Records {
			// A no-op update can produce a commit operation whose old and new
			// CIDs are identical, causing Tap to reject the whole commit.
			if unchanged[index] {
				continue
			}
			action := "update"
			if current[index].CID == "" {
				action = "create"
			}
			if record.Delete {
				action = "delete"
			}
			steps = append(steps, DispatchStep{
				Action: action, URI: record.URI, Body: desired[index], ExpectedCID: current[index].CID,
			})
		}
		dispatchFingerprint, err := DispatchFingerprint(DispatchFingerprintInput{
			AlgorithmVersion: 1, RequestFingerprint: requestFingerprint, RepositoryHead: head, Steps: steps,
		})
		if err != nil {
			return CommandResult{}, err
		}
		attempt, err := service.store.BeginDispatch(ctx, command.ID, ExactPlan{
			Version: command.ActivePlanVersion + attemptNumber, FingerprintVersion: 1,
			Fingerprint: dispatchFingerprint, RepositoryCID: head,
			RemoteDeadline: service.now().UTC().Add(30 * time.Second), Steps: steps,
		})
		if err != nil {
			if errors.Is(err, ErrIllegalTransition) {
				return service.store.Result(ctx, command.ID)
			}
			return CommandResult{}, err
		}
		receipt, err := service.store.dispatch(ctx, transport, request.Owner, head, steps)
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
			return service.store.Result(ctx, command.ID)
		}
		authoritative := current
		if len(receipt.Records) > 0 {
			ordinal := 0
			for i, same := range unchanged {
				if !same {
					authoritative[i] = acceptedRecord(receipt, ordinal, steps[ordinal])
					ordinal++
				}
			}
		} else {
			_, authoritative, err = readStableCompoundRecords(ctx, transport, request.Owner, request.Records)
		}
		if err != nil || !compoundRecordsMatch(authoritative, desired) {
			errorClass := "result_mismatch"
			if err != nil {
				errorClass = "result_read"
			}
			if completeErr := service.store.CompleteDispatch(ctx, attempt.ID, DispatchCompletion{Outcome: CommandAmbiguous, RetryAfterSeconds: 1, ErrorClass: errorClass}); completeErr != nil {
				return CommandResult{}, completeErr
			}
			return service.store.Result(ctx, command.ID)
		}
		resultRecords, err := json.Marshal(authoritative)
		if err != nil {
			return CommandResult{}, err
		}
		terminal, err := request.Accepted(authoritative)
		if err != nil {
			return CommandResult{}, err
		}
		if err := service.store.CompleteDispatchAndCommand(
			ctx,
			attempt.ID,
			acceptedDispatch(receipt, resultRecords),
			terminal,
		); err != nil {
			return CommandResult{}, err
		}
		return service.store.Result(ctx, command.ID)
	}
	return service.reject(ctx, command.ID, request, ErrRepositoryConflict)
}

func readStableCompoundRecords(
	ctx context.Context,
	transport *PDSTransport,
	owner syntax.DID,
	requests []CompoundPutRecordRequest,
) (syntax.CID, []AuthoritativeRecord, error) {
	headBefore, err := transport.LatestCommit(ctx, owner)
	if err != nil {
		return "", nil, err
	}
	records := make([]AuthoritativeRecord, len(requests))
	for index, request := range requests {
		records[index], err = transport.GetRecord(ctx, owner, request.URI)
		if errors.Is(err, auth.ErrRecordNotFound) {
			records[index] = AuthoritativeRecord{URI: request.URI}
			continue
		}
		if err != nil {
			return "", nil, err
		}
	}
	headAfter, err := transport.LatestCommit(ctx, owner)
	if err != nil {
		return "", nil, err
	}
	if headBefore != headAfter {
		return "", nil, ErrRepositoryConflict
	}
	return headAfter, records, nil
}

func compoundRecordsMatch(records []AuthoritativeRecord, desired []json.RawMessage) bool {
	if len(records) != len(desired) {
		return false
	}
	for index := range records {
		if len(desired[index]) == 0 {
			if records[index].CID != "" {
				return false
			}
			continue
		}
		if records[index].CID == "" {
			return false
		}
		matches, err := equalCanonicalJSON(records[index].Record, desired[index])
		if err != nil || !matches {
			return false
		}
	}
	return true
}

func (service *CompoundCommandService) acceptRecords(
	ctx context.Context,
	commandID uuid.UUID,
	request CompoundPutCommandRequest,
	records []AuthoritativeRecord,
) (CommandResult, error) {
	terminal, err := request.Accepted(records)
	if err != nil {
		return CommandResult{}, err
	}
	if err := service.store.CompleteCommand(ctx, commandID, terminal); err != nil {
		if errors.Is(err, ErrIllegalTransition) {
			return service.store.Result(ctx, commandID)
		}
		return CommandResult{}, err
	}
	return service.store.Result(ctx, commandID)
}

func (service *CompoundCommandService) reject(
	ctx context.Context,
	commandID uuid.UUID,
	request CompoundPutCommandRequest,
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

func (service *CompoundCommandService) rejectDispatch(
	ctx context.Context,
	attemptID uuid.UUID,
	commandID uuid.UUID,
	request CompoundPutCommandRequest,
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
