package ingestion

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/sourcevalidation"
	"social.craftsky/appview/internal/tap"
)

var (
	errProfileSourceDidNotWin          = errors.New("profile source did not win current state")
	errProfileSourceChangedDuringRetry = errors.New("profile source changed during fenced retry")
)

type ServiceConfig struct {
	Store               *Store
	Lifecycles          *ownerlifecycle.Store
	ProfileParticipant  ownerlifecycle.TransitionParticipant
	IdentityInvalidator IdentityInvalidator
}

type IdentityInvalidator interface {
	InvalidateIdentity(context.Context, syntax.DID, ...syntax.Handle)
}

// Service is the production Tap DurableIngestor. Profile events compose durable
// source/receipt state into the owner lifecycle's fenced transaction; ordinary
// records and identity refresh hints use Store's source-first transactions.
type Service struct {
	store               *Store
	lifecycles          *ownerlifecycle.Store
	profileParticipant  ownerlifecycle.TransitionParticipant
	identityInvalidator IdentityInvalidator
}

var _ tap.DurableIngestor = (*Service)(nil)

func NewService(config ServiceConfig) (*Service, error) {
	if config.Store == nil || config.Lifecycles == nil || config.ProfileParticipant == nil {
		return nil, errors.New("ingestion service requires store, lifecycle store, and profile lifecycle participant")
	}
	config.Store.lifecycleAware = true
	return &Service{
		store:               config.Store,
		lifecycles:          config.Lifecycles,
		profileParticipant:  config.ProfileParticipant,
		identityInvalidator: config.IdentityInvalidator,
	}, nil
}

func (service *Service) IngestRecord(ctx context.Context, event tap.Event) (tap.Outcome, error) {
	if err := validateRecordEvent(event); err != nil {
		return tap.Retryable(tap.ReasonMalformedRecord), err
	}
	return service.ingestRecord(ctx, event)
}

// IngestSnapshotRecord shares the lifecycle fence with live intake. Snapshot
// evidence never has a stream delivery or live notification semantics.
func (service *Service) IngestSnapshotRecord(ctx context.Context, event tap.Event) (tap.Outcome, error) {
	if err := validateRecordSource(event); err != nil {
		return tap.Retryable(tap.ReasonMalformedRecord), err
	}
	event.Live = false
	event.ID = 0
	return service.ingestRecord(ctx, event)
}

// lookupOrCreateOwner only routes intake. Writes re-read authority under a shared
// fence or check the generation during an exclusive transition. Only a missing
// owner needs the exclusive onboarding fence, which also handles racing creation.
func (service *Service) lookupOrCreateOwner(ctx context.Context, owner syntax.DID) (ownerlifecycle.Lifecycle, error) {
	current, err := service.lifecycles.Get(ctx, owner)
	if errors.Is(err, pgx.ErrNoRows) {
		return service.lifecycles.EnsureOnboardingOwner(ctx, owner)
	}
	return current, err
}

func (service *Service) ingestRecord(ctx context.Context, event tap.Event) (tap.Outcome, error) {
	lifecycle, err := service.lookupOrCreateOwner(ctx, event.DID)
	if err != nil {
		return tap.Retryable(tap.ReasonStorageUnavailable), err
	}
	if event.Collection != "social.craftsky.actor.profile" {
		fingerprint, err := recordFingerprint(event)
		if err != nil {
			return tap.Retryable(tap.ReasonMalformedRecord), err
		}
		now := service.store.now().UTC().Truncate(time.Microsecond)
		var outcome tap.Outcome
		ctx, settle := observability.BeginWriteSignals(ctx)
		err = service.lifecycles.WithOwnerStates(ctx, []syntax.DID{event.DID}, func(
			ctx context.Context,
			tx pgx.Tx,
			existing map[syntax.DID]ownerlifecycle.Lifecycle,
		) error {
			current, exists := existing[event.DID]
			if !exists {
				return ownerlifecycle.ErrOwnerNotActive
			}
			var ingestErr error
			outcome, ingestErr = service.store.ingestRecordTx(
				ctx, tx, event, fingerprint, now, &sourceAuthority{Lifecycle: current},
			)
			if ingestErr != nil {
				return ingestErr
			}
			return service.store.observeLiveTx(ctx, tx, event, current.Generation, now)
		})
		settle(err == nil)
		if err != nil {
			return tap.Retryable(tap.ReasonStorageUnavailable), err
		}
		return outcome, nil
	}
	if lifecycle.State == ownerlifecycle.StateTerminal {
		return service.ingestTerminalDeniedProfile(ctx, event, lifecycle)
	}
	validation := sourcevalidation.Validate(event)
	if validation.StructuralStatus == sourcevalidation.Invalid || validation.SemanticStatus == sourcevalidation.Invalid {
		return service.ingestProfileWithoutTransition(ctx, event, lifecycle.Generation, false)
	}

	target, transition := profileTransition(lifecycle.State, event.Action)
	if transition {
		var outcome tap.Outcome
		transitionCtx, settle := observability.BeginWriteSignals(ctx)
		_, err := service.lifecycles.TransitionWith(transitionCtx, ownerlifecycle.TransitionRequest{
			Owner: event.DID, ExpectedGeneration: lifecycle.Generation,
			To: target, Reason: profileTransitionReason(event.Action),
		}, func(ctx context.Context, tx pgx.Tx, before, after ownerlifecycle.Lifecycle) error {
			var won bool
			var writeErr error
			outcome, won, writeErr = service.store.ingestProfileTx(ctx, tx, event, after, service.store.now().UTC().Truncate(time.Microsecond), true)
			if writeErr != nil {
				return writeErr
			}
			if !won {
				return errProfileSourceDidNotWin
			}
			if service.profileParticipant != nil {
				return service.profileParticipant(ctx, tx, before, after)
			}
			return nil
		})
		settle(err == nil)
		if errors.Is(err, errProfileSourceDidNotWin) {
			// The lifecycle update rolled back. Persist duplicate/stale/uncertain
			// recognition under the same owner fence without changing authority.
			// Profile source order is part of the lifecycle decision, so even the
			// no-transition outcome must not fall back to an unfenced store write.
			return service.ingestProfileWithoutTransition(ctx, event, lifecycle.Generation, true)
		}
		if err != nil {
			return tap.Retryable(tap.ReasonStorageUnavailable), err
		}
		return outcome, nil
	}

	return service.ingestProfileWithoutTransition(ctx, event, lifecycle.Generation, false)
}

func (service *Service) ingestProfileWithoutTransition(ctx context.Context, event tap.Event, expectedGeneration int64, rejectWinner bool) (tap.Outcome, error) {
	var outcome tap.Outcome
	ctx, settle := observability.BeginWriteSignals(ctx)
	err := service.lifecycles.WithNonTerminalOwners(ctx, []syntax.DID{event.DID}, func(ctx context.Context, tx pgx.Tx, existing map[syntax.DID]ownerlifecycle.Lifecycle) error {
		current, exists := existing[event.DID]
		if !exists || current.State == ownerlifecycle.StateTerminal {
			return ownerlifecycle.ErrTerminalOwner
		}
		// A concurrent lifecycle change can make this event require a transition.
		if current.Generation != expectedGeneration {
			return ownerlifecycle.ErrGenerationChanged
		}
		var writeErr error
		var won bool
		outcome, won, writeErr = service.store.ingestProfileTx(ctx, tx, event, current, service.store.now().UTC().Truncate(time.Microsecond), true)
		if writeErr == nil && rejectWinner && won {
			return errProfileSourceChangedDuringRetry
		}
		return writeErr
	})
	settle(err == nil)
	if errors.Is(err, ownerlifecycle.ErrTerminalOwner) {
		current, getErr := service.lifecycles.Get(ctx, event.DID)
		if getErr != nil {
			return tap.Retryable(tap.ReasonStorageUnavailable), getErr
		}
		return service.ingestTerminalDeniedProfile(ctx, event, current)
	}
	if err != nil {
		if errors.Is(err, errProfileSourceChangedDuringRetry) {
			return tap.Retryable(tap.ReasonSourceOrderUncertain), err
		}
		return tap.Retryable(tap.ReasonStorageUnavailable), err
	}
	return outcome, nil
}

func profileTransition(state ownerlifecycle.State, action string) (ownerlifecycle.State, bool) {
	if action == "delete" {
		if state == ownerlifecycle.StateActive || state == ownerlifecycle.StateDeletionPending {
			return ownerlifecycle.StateDeparted, true
		}
		return state, false
	}
	switch state {
	case ownerlifecycle.StateDeparted:
		return ownerlifecycle.StateActive, true
	default:
		return state, false
	}
}

func profileTransitionReason(action string) string {
	if action == "delete" {
		return "profileDeleted"
	}
	return "profileActivated"
}

func (service *Service) IngestIdentity(ctx context.Context, event tap.IdentityEvent) (tap.Outcome, error) {
	if event.ID == 0 || event.DID == "" {
		return tap.Retryable(tap.ReasonInvalidIdentity), errors.New("invalid Tap identity event")
	}
	policy, err := classifyIdentityEvent(event)
	if err != nil {
		return tap.Retryable(tap.ReasonInvalidIdentity), err
	}
	if policy.enqueueRefresh {
		return service.store.ingestOrdinaryIdentity(ctx, event, service.identityInvalidator)
	}
	return tap.Retryable(tap.ReasonInvalidIdentity), errors.New("tap identity event produced no refresh hint")
}

func (service *Service) Quarantine(ctx context.Context, event tap.InvalidEvent) (tap.Outcome, error) {
	return service.store.Quarantine(ctx, event)
}

func (store *Store) ingestOrdinaryIdentity(ctx context.Context, event tap.IdentityEvent, invalidator IdentityInvalidator) (tap.Outcome, error) {
	fingerprint, err := identityFingerprint(event)
	if err != nil {
		return tap.Retryable(tap.ReasonInvalidIdentity), err
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	outcome := tap.Applied()
	var inserted bool
	var oldHandle syntax.Handle
	err = pgx.BeginFunc(ctx, store.pool, func(tx pgx.Tx) error {
		var err error
		inserted, err = insertReceiptIfNew(ctx, tx, fingerprint, event.ID, "identity", outcome, "", tap.ReasonNone, now)
		if err != nil || !inserted {
			return err
		}
		var storedHandle string
		if err := tx.QueryRow(ctx, `
			SELECT handle FROM atproto_identity_cache WHERE did=$1 FOR UPDATE
		`, event.DID).Scan(&storedHandle); err == nil {
			if parsed, parseErr := syntax.ParseHandle(storedHandle); parseErr == nil {
				oldHandle = parsed
			}
		} else if !errors.Is(err, pgx.ErrNoRows) {
			return fmt.Errorf("read Tap identity cached handle %s: %w", event.DID, err)
		}
		return enqueueIdentityRefreshTx(ctx, tx, event.DID, event.ID, now)
	})
	if err != nil {
		return tap.Retryable(tap.ReasonStorageUnavailable), err
	}
	if inserted && invalidator != nil {
		handles := make([]syntax.Handle, 0, 2)
		if oldHandle != "" {
			handles = append(handles, oldHandle)
		}
		if eventHandle, parseErr := syntax.ParseHandle(event.Handle); parseErr == nil {
			handles = append(handles, eventHandle)
		}
		invalidator.InvalidateIdentity(ctx, event.DID, handles...)
	}
	return outcome, nil
}

func identityFingerprint(event tap.IdentityEvent) ([32]byte, error) {
	encoded, err := json.Marshal(struct {
		ID       uint64 `json:"id"`
		DID      string `json:"did"`
		Handle   string `json:"handle,omitempty"`
		IsActive bool   `json:"isActive"`
		Status   string `json:"status"`
	}{event.ID, event.DID.String(), event.Handle, event.IsActive, event.Status})
	if err != nil {
		return [32]byte{}, fmt.Errorf("fingerprint Tap identity: %w", err)
	}
	return sha256.Sum256(encoded), nil
}

func (store *Store) ingestProfileTx(
	ctx context.Context,
	tx pgx.Tx,
	event tap.Event,
	lifecycle ownerlifecycle.Lifecycle,
	now time.Time,
	enqueueAddRepo bool,
) (tap.Outcome, bool, error) {
	fingerprint, err := recordFingerprint(event)
	if err != nil {
		return tap.Outcome{}, false, err
	}
	sourceFingerprint, err := repositorySourceFingerprint(event)
	if err != nil {
		return tap.Outcome{}, false, err
	}
	decision, err := lockSourceVersionTx(ctx, tx, event)
	if err != nil {
		return tap.Outcome{}, false, err
	}
	if err := store.observeLiveTx(ctx, tx, event, lifecycle.Generation, now); err != nil {
		return tap.Outcome{}, false, err
	}
	switch decision {
	case sourceVersionStale:
		outcome := tap.Applied()
		return outcome, false, insertReceipt(ctx, tx, fingerprint, event.ID, "record", outcome, event.URI, tap.ReasonStaleSource, now)
	case sourceVersionDuplicate:
		outcome, err := readCurrentJobOutcome(ctx, tx, event.URI)
		if err != nil {
			return tap.Outcome{}, false, err
		}
		return outcome, false, insertReceipt(ctx, tx, fingerprint, event.ID, "record", outcome, event.URI, outcome.Reason, now)
	case sourceVersionConflict:
		outcome, err := markSourceConflictTx(ctx, tx, event, fingerprint, now)
		return outcome, false, err
	}

	outcome := tap.Applied()
	orderingStatus := "authoritative"
	disposition := "eligible"
	projectionGeneration := lifecycle.Generation
	state := "pending"
	var dependencyKind, dependencyKey, completedAt any
	if lifecycle.State == ownerlifecycle.StateTerminal {
		disposition = "denied_terminal"
		state = "permanent_denied"
		completedAt = now
	}
	if err := store.installSourceProjectionTx(
		ctx, tx, event, sourceFingerprint, orderingStatus, disposition,
		projectionGeneration, nil, state, dependencyKind,
		dependencyKey, completedAt, outcome.Reason, now,
	); err != nil {
		return tap.Outcome{}, false, err
	}
	if enqueueAddRepo && event.Action != "delete" {
		if err := enqueueRepositoryJob(ctx, tx, event.DID, string(RepositoryJobTapAddRepo), now); err != nil {
			return tap.Outcome{}, false, err
		}
	}
	if orderingStatus == "uncertain" {
		if err := enqueueRepositoryJob(ctx, tx, event.DID, string(RepositoryJobPDSReconcile), now); err != nil {
			return tap.Outcome{}, false, err
		}
	}
	if err := insertReceipt(ctx, tx, fingerprint, event.ID, "record", outcome, event.URI, outcome.Reason, now); err != nil {
		return tap.Outcome{}, false, err
	}
	return outcome, true, nil
}

func (service *Service) ingestTerminalDeniedProfile(
	ctx context.Context,
	event tap.Event,
	lifecycle ownerlifecycle.Lifecycle,
) (tap.Outcome, error) {
	now := service.store.now().UTC().Truncate(time.Microsecond)
	outcome := tap.Applied()
	err := service.lifecycles.WithOwnerStates(ctx, []syntax.DID{event.DID}, func(
		ctx context.Context,
		tx pgx.Tx,
		states map[syntax.DID]ownerlifecycle.Lifecycle,
	) error {
		current, exists := states[event.DID]
		if !exists || current.State != ownerlifecycle.StateTerminal || current.Generation != lifecycle.Generation {
			return ownerlifecycle.ErrGenerationChanged
		}
		_, _, err := service.store.ingestProfileTx(ctx, tx, event, current, now, false)
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `
			UPDATE index_source_records
			SET projection_disposition='denied_terminal',
			    projection_generation=$2,
			    updated_at=$3
			WHERE uri=$1
		`, event.URI, current.Generation, now); err != nil {
			return fmt.Errorf("deny terminal profile source: %w", err)
		}
		if _, err := tx.Exec(ctx, `
			UPDATE index_projection_jobs
			SET state='permanent_denied',dependency_kind=NULL,dependency_key=NULL,
			    lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
			    last_reason_code=$2,completed_at=COALESCE(completed_at,$3),updated_at=$3
			WHERE source_uri=$1
		`, event.URI, tap.ReasonOwnerTerminal, now); err != nil {
			return fmt.Errorf("deny terminal profile projection: %w", err)
		}
		return nil
	})
	if err != nil {
		return tap.Retryable(tap.ReasonStorageUnavailable), err
	}
	return outcome, nil
}
