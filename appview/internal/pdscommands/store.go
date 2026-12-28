package pdscommands

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/recordjson"
)

var ErrIdempotencyConflict = errors.New("idempotency key conflicts with an existing command")

var ErrIllegalTransition = errors.New("illegal command state transition")

type StoreConfig struct {
	Observer   *observability.Observer
	Index      *ingestion.WriteIndex
	Pool       *pgxpool.Pool
	Lifecycles *ownerlifecycle.Store
	Now        func() time.Time
	NewUUID    func() uuid.UUID
}

type Store struct {
	observer   *observability.Observer
	index      *ingestion.WriteIndex
	pool       *pgxpool.Pool
	lifecycles *ownerlifecycle.Store
	now        func() time.Time
	newUUID    func() uuid.UUID
}

type PrepareRequest struct {
	Owner                   syntax.DID
	OwnerGeneration         int64
	OperationKind           string
	OperationKey            uuid.UUID
	FingerprintVersion      int
	Fingerprint             [32]byte
	ImmutableRequest        json.RawMessage
	SelectedURI             syntax.ATURI
	SelectedRkey            syntax.RecordKey
	ExpectedOwner           syntax.DID
	ExpectedOwnerGeneration int64
	ExpectedTarget          syntax.DID
}

type PreparedCommand struct {
	ID                      uuid.UUID
	ScopedKey               ScopedCommandKey
	OwnerGeneration         int64
	Fingerprint             [32]byte
	State                   CommandState
	Replay                  bool
	SelectedURI             syntax.ATURI
	SelectedRkey            syntax.RecordKey
	ExpectedOwner           syntax.DID
	ExpectedOwnerGeneration int64
	ExpectedTarget          syntax.DID
	CreatedAt               time.Time
	ActivePlanVersion       int
}

type ExactPlan struct {
	Version            int
	FingerprintVersion int
	Fingerprint        [32]byte
	RepositoryCID      syntax.CID
	RepositoryRevision syntax.TID
	RemoteDeadline     time.Time
	Steps              []DispatchStep
}

type DispatchAttempt struct {
	ID             uuid.UUID
	CommandID      uuid.UUID
	AttemptOrdinal int
	PlanVersion    int
}

type DispatchCompletion struct {
	Records              []auth.RepositoryRecordResult
	Outcome              CommandState
	RetryAfterSeconds    int
	ErrorClass           string
	ResultCommitCID      syntax.CID
	ResultCommitRevision syntax.TID
	ObservationCID       syntax.CID
	ObservationRevision  syntax.TID
	ResultRecords        json.RawMessage
}

type TerminalResult struct {
	State           CommandState
	HTTPStatus      int
	ResponseBody    json.RawMessage
	ResponseHeaders json.RawMessage
}

type CommandResult struct {
	// AcceptedPendingIndex distinguishes a committed write awaiting projection
	// from a write whose PDS outcome is still unknown. Both return HTTP 202.
	AcceptedPendingIndex bool `json:"-"`
	observed             *observedResult
	// DiagnosticCause exists only for this dispatch; never persist or serialize it.
	DiagnosticCause error `json:"-"`
	TerminalResult
	RetryAfterSeconds int
}

// ReplayCommand carries the immutable inputs needed to resume an existing
// command without consulting a potentially changed serving projection.
type ReplayCommand struct {
	OwnerGeneration int64
	Intent          json.RawMessage
	SelectedRkey    syntax.RecordKey
	Result          CommandResult
}

func (replay ReplayCommand) MatchesIntent(intent json.RawMessage) (bool, error) {
	return equalCanonicalJSON(replay.Intent, intent)
}

func (store *Store) LookupCommand(ctx context.Context, owner syntax.DID, kind string, key uuid.UUID) (*ReplayCommand, error) {
	var replay ReplayCommand
	var commandID uuid.UUID
	var rkey *string
	err := store.pool.QueryRow(ctx, `
		SELECT id,owner_generation,immutable_request,selected_rkey
		FROM pds_commands WHERE owner_did=$1 AND operation_kind=$2 AND operation_key=$3
	`, owner, kind, key).Scan(&commandID, &replay.OwnerGeneration, &replay.Intent, &rkey)
	if errors.Is(err, pgx.ErrNoRows) {
		hash := ScopedKeyHash(owner, kind, key)
		var tombstoned bool
		if err := store.pool.QueryRow(ctx, `
			SELECT EXISTS(SELECT 1 FROM pds_command_tombstones
			WHERE owner_did=$1 AND operation_kind=$2 AND scoped_key_hash=$3)
		`, owner, kind, hash[:]).Scan(&tombstoned); err != nil {
			return nil, fmt.Errorf("check PDS command tombstone: %w", err)
		}
		if tombstoned {
			return nil, ErrIdempotencyConflict
		}
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("look up PDS command: %w", err)
	}
	if rkey != nil {
		replay.SelectedRkey = syntax.RecordKey(*rkey)
	}
	replay.Result, err = store.Result(ctx, commandID)
	if err != nil {
		return nil, err
	}
	return &replay, nil
}

func NewStore(config StoreConfig) (*Store, error) {
	if config.Pool == nil {
		return nil, errors.New("PDS command store requires a database pool")
	}
	if config.Now == nil {
		config.Now = time.Now
	}
	if config.NewUUID == nil {
		config.NewUUID = uuid.New
	}
	return &Store{
		observer: config.Observer, index: config.Index, pool: config.Pool, lifecycles: config.Lifecycles,
		now: config.Now, newUUID: config.NewUUID,
	}, nil
}

func (store *Store) PrepareOrReplay(ctx context.Context, request PrepareRequest) (PreparedCommand, error) {
	return store.prepareOrReplay(ctx, request, nil)
}

// PrepareOrReplayWithSelection invokes selectIdentity only when no command exists
// for the scoped operation key. The scoped advisory lock makes append identity
// allocation part of first preparation rather than every replay attempt.
func (store *Store) PrepareOrReplayWithSelection(
	ctx context.Context,
	request PrepareRequest,
	selectIdentity func() (syntax.ATURI, syntax.RecordKey, error),
) (PreparedCommand, error) {
	if selectIdentity == nil {
		return PreparedCommand{}, errors.New("command identity selector is unavailable")
	}
	return store.prepareOrReplay(ctx, request, func(context.Context, pgx.Tx) (syntax.ATURI, syntax.RecordKey, error) { return selectIdentity() })
}

// PrepareOrReplayWithTransactionalSelection also permits a domain-specific
// create identity to be reserved atomically with first command preparation.
func (store *Store) PrepareOrReplayWithTransactionalSelection(ctx context.Context, request PrepareRequest, selectIdentity func(context.Context, pgx.Tx) (syntax.ATURI, syntax.RecordKey, error)) (PreparedCommand, error) {
	if selectIdentity == nil {
		return PreparedCommand{}, errors.New("command identity selector is unavailable")
	}
	return store.prepareOrReplay(ctx, request, selectIdentity)
}

func (store *Store) prepareOrReplay(
	ctx context.Context,
	request PrepareRequest,
	selectIdentity func(context.Context, pgx.Tx) (syntax.ATURI, syntax.RecordKey, error),
) (PreparedCommand, error) {
	if request.Owner == "" || request.OwnerGeneration < 1 || request.OperationKind == "" ||
		request.OperationKey == uuid.Nil || request.FingerprintVersion < 1 || !json.Valid(request.ImmutableRequest) {
		return PreparedCommand{}, errors.New("invalid command preparation request")
	}
	if (request.ExpectedOwner == "") != (request.ExpectedOwnerGeneration == 0) || request.ExpectedOwnerGeneration < 0 {
		return PreparedCommand{}, errors.New("invalid command lifecycle expectation")
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	commandID := store.newUUID()
	var prepared PreparedCommand
	prepare := func(operationCtx context.Context) error {
		return store.withTransaction(operationCtx, func(tx pgx.Tx) error {
			if err := lockScopedCommandKey(operationCtx, tx, request.Owner, request.OperationKind, request.OperationKey); err != nil {
				return err
			}
			scopedHash := ScopedKeyHash(request.Owner, request.OperationKind, request.OperationKey)
			var tombstoned bool
			if err := tx.QueryRow(operationCtx, `
			SELECT EXISTS(
				SELECT 1 FROM pds_command_tombstones
				WHERE owner_did=$1 AND operation_kind=$2 AND scoped_key_hash=$3
			)
		`, request.Owner, request.OperationKind, scopedHash[:]).Scan(&tombstoned); err != nil {
				return fmt.Errorf("check command tombstone: %w", err)
			}
			if tombstoned {
				return ErrIdempotencyConflict
			}
			if selectIdentity != nil {
				var exists bool
				if err := tx.QueryRow(operationCtx, `
				SELECT EXISTS(
					SELECT 1 FROM pds_commands
					WHERE owner_did=$1 AND operation_kind=$2 AND operation_key=$3
				)
			`, request.Owner, request.OperationKind, request.OperationKey).Scan(&exists); err != nil {
					return fmt.Errorf("check existing PDS command: %w", err)
				}
				if !exists {
					selectedURI, selectedRkey, err := selectIdentity(operationCtx, tx)
					if err != nil {
						return err
					}
					request.SelectedURI = selectedURI
					request.SelectedRkey = selectedRkey
				}
			}
			result, err := tx.Exec(operationCtx, `
			INSERT INTO pds_commands(
				id,owner_did,owner_generation,operation_kind,operation_key,
				request_fingerprint_version,request_fingerprint,immutable_request,
				selected_uri,selected_rkey,expected_owner_did,expected_owner_generation,
				expected_target_did,created_at,updated_at
			) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$14)
			ON CONFLICT(owner_did,operation_kind,operation_key) DO NOTHING
		`, commandID, request.Owner, request.OwnerGeneration, request.OperationKind,
				request.OperationKey, request.FingerprintVersion, request.Fingerprint[:],
				request.ImmutableRequest, nullableCommandString(request.SelectedURI.String()),
				nullableCommandString(request.SelectedRkey.String()), nullableCommandString(request.ExpectedOwner.String()),
				nullableCommandInt64(request.ExpectedOwnerGeneration), nullableCommandString(request.ExpectedTarget.String()), now)
			if err != nil {
				return fmt.Errorf("insert PDS command: %w", err)
			}
			inserted := result.RowsAffected() == 1
			var fingerprint []byte
			var state string
			var selectedURI, selectedRkey, expectedOwner, expectedTarget *string
			var expectedOwnerGeneration *int64
			if err := tx.QueryRow(operationCtx, `
			SELECT id,owner_generation,request_fingerprint,state,selected_uri,selected_rkey,
				expected_owner_did,expected_owner_generation,expected_target_did,created_at,active_plan_version
			FROM pds_commands
			WHERE owner_did=$1 AND operation_kind=$2 AND operation_key=$3
			FOR UPDATE
		`, request.Owner, request.OperationKind, request.OperationKey).Scan(
				&prepared.ID, &prepared.OwnerGeneration, &fingerprint, &state, &selectedURI, &selectedRkey,
				&expectedOwner, &expectedOwnerGeneration, &expectedTarget, &prepared.CreatedAt, &prepared.ActivePlanVersion,
			); err != nil {
				return fmt.Errorf("read scoped PDS command: %w", err)
			}
			if prepared.OwnerGeneration != request.OwnerGeneration || !bytes.Equal(fingerprint, request.Fingerprint[:]) {
				return ErrIdempotencyConflict
			}
			if len(fingerprint) != len(prepared.Fingerprint) {
				return errors.New("invalid persisted request fingerprint")
			}
			copy(prepared.Fingerprint[:], fingerprint)
			prepared.ScopedKey = ScopedCommandKey{Owner: request.Owner, OperationKind: request.OperationKind, OperationKey: request.OperationKey}
			prepared.State = CommandState(state)
			prepared.Replay = !inserted
			if selectedURI != nil {
				prepared.SelectedURI = syntax.ATURI(*selectedURI)
			}
			if selectedRkey != nil {
				prepared.SelectedRkey = syntax.RecordKey(*selectedRkey)
			}
			if expectedOwner != nil {
				prepared.ExpectedOwner = syntax.DID(*expectedOwner)
			}
			if expectedOwnerGeneration != nil {
				prepared.ExpectedOwnerGeneration = *expectedOwnerGeneration
			}
			if expectedTarget != nil {
				prepared.ExpectedTarget = syntax.DID(*expectedTarget)
			}
			return nil
		})
	}
	var err error
	if store.lifecycles != nil && !store.lifecycles.HasActiveEffectScope(ctx) {
		err = store.lifecycles.WithActiveEffects(
			ctx,
			[]ownerlifecycle.ExpectedOwner{{Owner: request.Owner, Generation: request.OwnerGeneration}},
			prepare,
		)
	} else {
		err = prepare(ctx)
	}
	if err != nil {
		return PreparedCommand{}, err
	}
	return prepared, nil
}

// Accepted scheduled writes still need their result to finish local publication
// and enqueue media cleanup. The schedule row disappears on finalization.
const commandHeldForRecoverySQL = `(
	EXISTS (SELECT 1 FROM pds_command_steps step WHERE step.command_id=command.id
 AND (step.apply_after IS NOT NULL OR (step.verify_after IS NOT NULL AND step.accepted_at IS NOT NULL AND step.observed_live_at IS NULL AND step.verified_at IS NULL)))
 OR EXISTS (SELECT 1 FROM bluesky_profiles profile WHERE profile.guest_visibility_hold_key=command.id)
	OR (
		command.operation_kind='scheduled_post_publish' AND command.state='accepted'
		AND EXISTS (
			SELECT 1 FROM scheduled_posts AS scheduled
			WHERE scheduled.owner_did=command.owner_did
			  AND scheduled.owner_generation=command.owner_generation
			  AND scheduled.publication_rkey=command.selected_rkey
			  AND scheduled.publication_record_bytes IS NOT NULL
			  AND scheduled.id::text=command.immutable_request->>'scheduleId'
			  AND scheduled.payload_version::text=command.immutable_request->>'payloadVersion'
		)
	)
)`

func (store *Store) CompactExpired(ctx context.Context, limit int) (int, error) {
	if limit < 1 {
		return 0, errors.New("command compaction limit must be positive")
	}
	rows, err := store.pool.Query(ctx, `
		SELECT command.id FROM pds_commands AS command
		JOIN owner_lifecycles AS lifecycle ON lifecycle.owner_did=command.owner_did
		WHERE command.state IN ('accepted','rejected') AND command.replay_expires_at <= $1
		  AND lifecycle.state <> 'terminal'
		  AND NOT `+commandHeldForRecoverySQL+`
		ORDER BY command.replay_expires_at,command.id
		LIMIT $2
	`, store.now().UTC().Truncate(time.Microsecond), limit)
	if err != nil {
		return 0, fmt.Errorf("list expired PDS commands: %w", err)
	}
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			return 0, err
		}
		ids = append(ids, id)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return 0, err
	}
	rows.Close()
	compacted := 0
	for _, id := range ids {
		didCompact := false
		err := pgx.BeginFunc(ctx, store.pool, func(tx pgx.Tx) error {
			var owner syntax.DID
			var kind string
			var key uuid.UUID
			var ownerState ownerlifecycle.State
			// Lock the lifecycle before the command key so no tombstone can
			// be inserted after terminal purge is allowed to start.
			if err := tx.QueryRow(ctx, `
				SELECT command.owner_did,command.operation_kind,command.operation_key,lifecycle.state
				FROM pds_commands AS command
				JOIN owner_lifecycles AS lifecycle ON lifecycle.owner_did=command.owner_did
				WHERE command.id=$1
				FOR SHARE OF lifecycle
			`, id).Scan(&owner, &kind, &key, &ownerState); errors.Is(err, pgx.ErrNoRows) {
				return nil
			} else if err != nil {
				return err
			}
			if ownerState == ownerlifecycle.StateTerminal {
				return nil
			}
			if err := lockScopedCommandKey(ctx, tx, owner, kind, key); err != nil {
				return err
			}
			var state CommandState
			var replayExpiresAt time.Time
			if err := tx.QueryRow(ctx, `SELECT state,replay_expires_at FROM pds_commands WHERE id=$1 FOR UPDATE`, id).Scan(&state, &replayExpiresAt); errors.Is(err, pgx.ErrNoRows) {
				return nil
			} else if err != nil {
				return err
			}
			now := store.now().UTC().Truncate(time.Microsecond)
			if !ShouldCompact(state, replayExpiresAt, now) {
				return nil
			}
			// Recheck after locking the command in case a recovery hold was
			// added after the candidate scan.
			var held bool
			if err := tx.QueryRow(ctx, `SELECT `+commandHeldForRecoverySQL+` FROM pds_commands AS command WHERE command.id=$1`, id).Scan(&held); err != nil {
				return err
			}
			if held {
				return nil
			}
			hash := ScopedKeyHash(owner, kind, key)
			if _, err := tx.Exec(ctx, `
				INSERT INTO pds_command_tombstones(owner_did,operation_kind,scoped_key_hash,compacted_at)
				VALUES($1,$2,$3,$4)
				ON CONFLICT DO NOTHING
			`, owner, kind, hash[:], now); err != nil {
				return fmt.Errorf("insert PDS command tombstone: %w", err)
			}
			if _, err := tx.Exec(ctx, `DELETE FROM pds_commands WHERE id=$1`, id); err != nil {
				return fmt.Errorf("delete compacted PDS command: %w", err)
			}
			didCompact = true
			return nil
		})
		if err != nil {
			return compacted, err
		}
		if didCompact {
			compacted++
		}
	}
	return compacted, nil
}

func ScopedKeyHash(owner syntax.DID, operationKind string, operationKey uuid.UUID) [32]byte {
	return sha256.Sum256([]byte("craftsky-pds-command-scoped-key-v1\n" + owner.String() + "\n" + operationKind + "\n" + operationKey.String()))
}

func lockScopedCommandKey(ctx context.Context, tx pgx.Tx, owner syntax.DID, operationKind string, operationKey uuid.UUID) error {
	key := owner.String() + "\n" + operationKind + "\n" + operationKey.String()
	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0))`, key); err != nil {
		return fmt.Errorf("lock scoped PDS command key: %w", err)
	}
	return nil
}

func (store *Store) BeginDispatch(ctx context.Context, commandID uuid.UUID, plan ExactPlan) (DispatchAttempt, error) {
	return store.beginDispatch(ctx, commandID, plan, nil)
}

func (store *Store) beginDispatch(ctx context.Context, commandID uuid.UUID, plan ExactPlan, authorize func(context.Context, pgx.Tx) error) (DispatchAttempt, error) {
	if commandID == uuid.Nil || plan.Version < 1 || plan.FingerprintVersion < 1 || len(plan.Steps) == 0 {
		return DispatchAttempt{}, errors.New("invalid exact dispatch plan")
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	remoteDeadline := plan.RemoteDeadline.UTC().Truncate(time.Microsecond)
	if remoteDeadline.IsZero() {
		remoteDeadline = now
	}
	attempt := DispatchAttempt{ID: store.newUUID(), CommandID: commandID, PlanVersion: plan.Version}
	err := store.withTransaction(ctx, func(tx pgx.Tx) error {
		var rawState string
		var activePlanVersion int
		if err := tx.QueryRow(ctx, `SELECT state,active_plan_version FROM pds_commands WHERE id=$1 FOR UPDATE`, commandID).Scan(&rawState, &activePlanVersion); err != nil {
			return fmt.Errorf("lock PDS command for dispatch: %w", err)
		}
		canDispatch := CanTransition(CommandState(rawState), CommandDispatching)
		if CommandState(rawState) == CommandDispatching && plan.Version > activePlanVersion {
			var lastOutcome string
			if err := tx.QueryRow(ctx, `
				SELECT outcome FROM pds_command_dispatches
				WHERE command_id=$1 ORDER BY attempt_ordinal DESC LIMIT 1
			`, commandID).Scan(&lastOutcome); err != nil {
				return fmt.Errorf("read previous PDS dispatch outcome: %w", err)
			}
			canDispatch = lastOutcome == string(DispatchInvalidSwap) || lastOutcome == string(DispatchRateLimited)
			if lastOutcome == string(DispatchRateLimited) {
				var retryAt time.Time
				if err := tx.QueryRow(ctx, `SELECT retry_not_before FROM pds_command_dispatches WHERE command_id=$1 ORDER BY attempt_ordinal DESC LIMIT 1`, commandID).Scan(&retryAt); err != nil {
					return err
				}
				if now.Before(retryAt) {
					return &auth.RateLimitError{RetryAfter: retryAt.Sub(now)}
				}
			}
		}
		if !canDispatch || plan.Version < activePlanVersion {
			return ErrIllegalTransition
		}
		for ordinal, step := range plan.Steps {
			repo, collection, rkey, err := dispatchStepIdentity(step.URI)
			if err != nil {
				return err
			}
			var record any
			var planned syntax.CID
			if step.Action != "delete" {
				if !json.Valid(step.Body) {
					return errors.New("dispatch create/update step requires valid record JSON")
				}
				record = step.Body
				if store.index != nil {
					planned, err = recordjson.RecordCID(step.Body)
					if err != nil {
						return errors.Join(ErrMalformedCommand, err)
					}
				}
			}
			if _, err := tx.Exec(ctx, `
				INSERT INTO pds_command_steps(
					command_id,plan_version,ordinal,action,repo_did,collection,rkey,
					record,expected_cid,selected_uri,planned_cid
				) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)
				ON CONFLICT(command_id,plan_version,ordinal) DO NOTHING
			`, commandID, plan.Version, ordinal, step.Action, repo, collection, rkey,
				record, nullableCommandString(step.ExpectedCID.String()), step.URI, nullableCommandString(planned.String())); err != nil {
				return fmt.Errorf("persist PDS command step: %w", err)
			}
		}
		if err := tx.QueryRow(ctx, `SELECT COALESCE(max(attempt_ordinal),0)+1 FROM pds_command_dispatches WHERE command_id=$1`, commandID).Scan(&attempt.AttemptOrdinal); err != nil {
			return fmt.Errorf("allocate dispatch attempt ordinal: %w", err)
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO pds_command_dispatches(
				id,command_id,attempt_ordinal,plan_version,
				dispatch_fingerprint_version,dispatch_fingerprint,
				repository_cid,repository_revision,remote_deadline,started_at
			) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
		`, attempt.ID, commandID, attempt.AttemptOrdinal, plan.Version,
			plan.FingerprintVersion, plan.Fingerprint[:], nullableCommandString(plan.RepositoryCID.String()),
			nullableCommandString(plan.RepositoryRevision.String()), remoteDeadline, now); err != nil {
			return fmt.Errorf("persist PDS dispatch intent: %w", err)
		}
		if _, err := tx.Exec(ctx, `
			UPDATE pds_commands
			SET state='dispatching',active_plan_version=$2,retry_after_seconds=NULL,updated_at=$3
			WHERE id=$1
		`, commandID, plan.Version, now); err != nil {
			return fmt.Errorf("mark PDS command dispatching: %w", err)
		}
		if authorize != nil {
			return authorize(ctx, tx)
		}
		return nil
	})
	if err != nil {
		return DispatchAttempt{}, err
	}
	return attempt, nil
}

func (store *Store) CompleteDispatch(ctx context.Context, attemptID uuid.UUID, completion DispatchCompletion) error {
	if completion.Outcome != CommandAccepted && completion.Outcome != CommandAmbiguous && completion.Outcome != CommandRejected && completion.Outcome != DispatchInvalidSwap && completion.Outcome != DispatchRateLimited {
		return errors.New("invalid dispatch completion outcome")
	}
	if completion.Outcome == CommandAmbiguous && (completion.RetryAfterSeconds < 1 || completion.RetryAfterSeconds > 5) {
		return errors.New("ambiguous dispatch requires bounded retry guidance")
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	return store.withWriteTransaction(ctx, func(ctx context.Context, tx pgx.Tx) error {
		return store.completeDispatchTx(ctx, tx, attemptID, completion, now)
	})
}

func (store *Store) CompleteDispatchAndCommand(
	ctx context.Context,
	attemptID uuid.UUID,
	completion DispatchCompletion,
	result TerminalResult,
) error {
	return store.completeDispatchAndCommand(ctx, attemptID, completion, result, nil)
}

func (store *Store) completeDispatchAndCommand(ctx context.Context, attemptID uuid.UUID, completion DispatchCompletion, result TerminalResult, finalize func(pgx.Tx) error) error {
	if completion.Outcome != CommandAccepted && completion.Outcome != CommandRejected {
		return errors.New("terminal dispatch completion must be accepted or rejected")
	}
	if completion.Outcome != result.State {
		return errors.New("dispatch and command terminal outcomes must match")
	}
	if err := validateTerminalResult(result); err != nil {
		return err
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	ctx, finish := store.observer.StartWriteIndex(ctx, "accept")
	var created time.Time
	err := store.withWriteTransaction(ctx, func(ctx context.Context, tx pgx.Tx) error {
		var commandID uuid.UUID
		if err := tx.QueryRow(ctx, `SELECT d.command_id,c.created_at FROM pds_command_dispatches d JOIN pds_commands c ON c.id=d.command_id WHERE d.id=$1`, attemptID).Scan(&commandID, &created); err != nil {
			return fmt.Errorf("read terminal PDS dispatch command: %w", err)
		}
		if err := store.completeDispatchTx(ctx, tx, attemptID, completion, now); err != nil {
			return err
		}
		if err := completeCommandTx(ctx, tx, commandID, result, now); err != nil {
			return err
		}
		if finalize != nil {
			return finalize(tx)
		}
		return nil
	})
	if err != nil {
		finish("error")
	} else if completion.Outcome == CommandAccepted {
		finish("success")
		store.observer.WriteIndexTiming(ctx, "command", "success", max(0, now.Sub(created)))
	} else {
		finish("rejected")
	}
	return err
}

func (store *Store) completeDispatchTx(
	ctx context.Context,
	tx pgx.Tx,
	attemptID uuid.UUID,
	completion DispatchCompletion,
	now time.Time,
) error {
	return store.completeObservedDispatchTx(ctx, tx, attemptID, completion, now, false)
}

// allowSupersession is private and used only after the owner-profile recovery
// transaction proves a stable head has invalidated the original swapCommit.
func (store *Store) completeObservedDispatchTx(ctx context.Context, tx pgx.Tx, attemptID uuid.UUID, completion DispatchCompletion, now time.Time, allowSupersession bool) error {
	var commandID uuid.UUID
	var dispatchOutcome, rawState string
	if err := tx.QueryRow(ctx, `
			SELECT dispatch.command_id,dispatch.outcome,command.state
			FROM pds_command_dispatches dispatch
			JOIN pds_commands command ON command.id=dispatch.command_id
			WHERE dispatch.id=$1
			FOR UPDATE OF dispatch,command
		`, attemptID).Scan(&commandID, &dispatchOutcome, &rawState); err != nil {
		return fmt.Errorf("lock PDS dispatch completion: %w", err)
	}
	validTransition := CanTransition(CommandState(rawState), completion.Outcome)
	if completion.Outcome == DispatchInvalidSwap || completion.Outcome == DispatchRateLimited {
		validTransition = CommandState(rawState) == CommandDispatching
	}
	recoveredTerminal := dispatchOutcome == "ambiguous" && rawState == "ambiguous" && (completion.Outcome == CommandAccepted || (allowSupersession && completion.Outcome == CommandRejected))
	if (dispatchOutcome != "dispatching" && !recoveredTerminal) || !validTransition {
		return ErrIllegalTransition
	}
	if _, err := tx.Exec(ctx, `
			UPDATE pds_command_dispatches
			SET outcome=$2,error_class=$3,result_commit_cid=$4,result_records=$5,completed_at=$6,retry_not_before=$7,
			result_commit_revision=$8,observation_cid=$9,observation_revision=$10
			WHERE id=$1
		`, attemptID, completion.Outcome, nullableCommandString(completion.ErrorClass),
		nullableCommandString(completion.ResultCommitCID.String()), nullableCommandJSON(completion.ResultRecords), now, dispatchRetryAt(completion, now),
		nullableCommandString(completion.ResultCommitRevision.String()), nullableCommandString(completion.ObservationCID.String()), nullableCommandString(completion.ObservationRevision.String())); err != nil {
		return fmt.Errorf("complete PDS dispatch: %w", err)
	}
	if completion.Outcome == CommandAccepted && store.index != nil && completion.ResultCommitRevision != "" {
		for ordinal, record := range completion.Records {
			tag, err := tx.Exec(ctx, `UPDATE pds_command_steps s SET activation_generation=CASE WHEN c.operation_kind='oauth_onboarding_profile' AND s.collection='social.craftsky.actor.profile' AND s.rkey='self' AND s.action='create' THEN c.owner_generation+1 END,accepted_revision=$2,accepted_cid=NULLIF($3,''),accepted_at=$4,applied_at=NULL,apply_after=$4,verify_after=$4::timestamptz + interval '1 hour'
  FROM pds_command_dispatches d JOIN pds_commands c ON c.id=d.command_id WHERE d.id=$1 AND s.command_id=d.command_id AND s.plan_version=d.plan_version AND s.ordinal=$5 AND s.selected_uri=$6`, attemptID, completion.ResultCommitRevision, record.CID, now, ordinal, record.URI)
			if err != nil {
				return fmt.Errorf("stage accepted record: %w", err)
			}
			if tag.RowsAffected() != 1 {
				return ErrMalformedCommand
			}
		}
	}
	if completion.ObservationRevision != "" && completion.Outcome == CommandAccepted {
		observability.OnWriteResult(ctx, func(ok bool) {
			if ok {
				store.observer.WriteArrival(ctx, time.Time{}, time.Time{})
			}
		})
	}
	if len(completion.Records) > 0 {
		rows, err := tx.Query(ctx, `UPDATE pds_command_steps s SET observed_live_at=o.received_at
 FROM pds_live_observations o WHERE s.command_id=$1 AND s.command_id=o.command_id
 AND s.plan_version=o.plan_version AND s.ordinal=o.ordinal AND s.accepted_revision=o.revision
 AND COALESCE(s.accepted_cid,'')=o.cid AND s.observed_live_at IS NULL RETURNING o.received_at`, commandID)
		if err != nil {
			return err
		}
		times, err := pgx.CollectRows(rows, pgx.RowTo[time.Time])
		for _, received := range times {
			observability.OnWriteResult(ctx, func(ok bool) {
				if ok {
					store.observer.WriteArrival(ctx, now, received)
				}
			})
		}
		if err != nil {
			return err
		}
	}
	if completion.Outcome == CommandAmbiguous {
		if _, err := tx.Exec(ctx, `UPDATE pds_commands SET state='ambiguous',retry_after_seconds=$2,updated_at=$3 WHERE id=$1`, commandID, completion.RetryAfterSeconds, now); err != nil {
			return fmt.Errorf("mark PDS command ambiguous: %w", err)
		}
		return nil
	}
	return nil
}

func (store *Store) MarkOpenDispatchAmbiguous(
	ctx context.Context,
	commandID uuid.UUID,
	retryAfterSeconds int,
	errorClass string,
) error {
	if commandID == uuid.Nil || retryAfterSeconds < 1 || retryAfterSeconds > 5 {
		return errors.New("invalid open dispatch ambiguity")
	}
	return store.withTransaction(ctx, func(tx pgx.Tx) error {
		var attemptID uuid.UUID
		if err := tx.QueryRow(ctx, `
			SELECT id FROM pds_command_dispatches
			WHERE command_id=$1 AND outcome='dispatching'
			ORDER BY attempt_ordinal DESC LIMIT 1
			FOR UPDATE
		`, commandID).Scan(&attemptID); errors.Is(err, pgx.ErrNoRows) {
			var commandState, latestOutcome string
			if err := tx.QueryRow(ctx, `
				SELECT command.state,dispatch.outcome
				FROM pds_commands command
				JOIN pds_command_dispatches dispatch ON dispatch.command_id=command.id
				WHERE command.id=$1
				ORDER BY dispatch.attempt_ordinal DESC LIMIT 1
				FOR UPDATE OF command,dispatch
			`, commandID).Scan(&commandState, &latestOutcome); err != nil {
				return fmt.Errorf("read completed PDS dispatch for recovery: %w", err)
			}
			if CommandState(commandState) != CommandDispatching || latestOutcome != string(DispatchInvalidSwap) {
				return ErrIllegalTransition
			}
			if _, err := tx.Exec(ctx, `
				UPDATE pds_commands
				SET state='ambiguous',retry_after_seconds=$2,updated_at=$3
				WHERE id=$1
			`, commandID, retryAfterSeconds, store.now().UTC().Truncate(time.Microsecond)); err != nil {
				return fmt.Errorf("mark completed invalid-swap dispatch ambiguous: %w", err)
			}
			return nil
		} else if err != nil {
			return fmt.Errorf("read open PDS dispatch: %w", err)
		}
		return store.completeDispatchTx(ctx, tx, attemptID, DispatchCompletion{
			Outcome: CommandAmbiguous, RetryAfterSeconds: retryAfterSeconds, ErrorClass: errorClass,
		}, store.now().UTC().Truncate(time.Microsecond))
	})
}

// UnresolvedResult preserves the exact attempted plan after response loss.
// Current PDS state alone cannot prove a later external change did not occur.
func (store *Store) UnresolvedResult(ctx context.Context, command PreparedCommand) (CommandResult, error) {
	if command.State == CommandDispatching {
		if err := store.MarkOpenDispatchAmbiguous(ctx, command.ID, 1, "recovery_required"); err != nil {
			return CommandResult{}, err
		}
	}
	return store.Result(ctx, command.ID)
}

// addressedUpdateBody reads immutable dispatch evidence for read-only recovery.
// It cannot be used to construct a new plan from a later repository snapshot.
func (store *Store) addressedUpdateBody(ctx context.Context, command PreparedCommand, uri syntax.ATURI) (json.RawMessage, error) {
	var body json.RawMessage
	err := store.withTransaction(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT record FROM pds_command_steps
			WHERE command_id=$1 AND plan_version=$2 AND ordinal=0
			AND (action='update' OR (action='create' AND $4)) AND selected_uri=$3`, command.ID, command.ActivePlanVersion, uri,
			command.ScopedKey.OperationKind == "profile.guest_visibility" && uri == guestProfileURI(command.ExpectedOwner)).Scan(&body)
	})
	if err != nil {
		return nil, fmt.Errorf("read addressed update dispatch evidence: %w", err)
	}
	return body, nil
}

// completeAddressedRecovery records a read-only observation separately from an
// exact write receipt, in the same transaction as terminal command completion.
func (store *Store) completeAddressedRecovery(ctx context.Context, command PreparedCommand, record AuthoritativeRecord, result TerminalResult, requireAdvancedGuestHead bool, finalize func(pgx.Tx) error) error {
	if err := validateTerminalResult(result); err != nil {
		return err
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	return store.withWriteTransaction(ctx, func(ctx context.Context, tx pgx.Tx) error {
		var attemptID uuid.UUID
		if err := tx.QueryRow(ctx, `SELECT id FROM pds_command_dispatches
			WHERE command_id=$1 AND plan_version=$2 ORDER BY attempt_ordinal DESC LIMIT 1`, command.ID, command.ActivePlanVersion).Scan(&attemptID); err != nil {
			return fmt.Errorf("read addressed recovery dispatch: %w", err)
		}
		if requireAdvancedGuestHead {
			// A stable, strictly later head invalidates the original swapCommit,
			// including a remote request still in flight. Restrict semantic
			// recovery to this one owner profile operation, never generic edits.
			var head syntax.CID
			var revision syntax.TID
			var kind string
			if err := tx.QueryRow(ctx, `SELECT dispatch.repository_cid,dispatch.repository_revision,command.operation_kind
                FROM pds_command_dispatches dispatch JOIN pds_commands command ON command.id=dispatch.command_id
                WHERE dispatch.id=$1 FOR UPDATE OF dispatch,command`, attemptID).Scan(&head, &revision, &kind); err != nil {
				return err
			}
			if kind != "profile.guest_visibility" || command.SelectedURI != guestProfileURI(command.ExpectedOwner) ||
				head == "" || revision == "" || record.ObservationCID == "" || record.ObservationCID == head || record.ObservationRevision <= revision {
				return ErrRepositoryConflict
			}
		}
		if err := store.completeObservedDispatchTx(ctx, tx, attemptID, DispatchCompletion{
			Outcome: result.State, ResultRecords: record.Record,
			ObservationCID: record.ObservationCID, ObservationRevision: record.ObservationRevision,
		}, now, requireAdvancedGuestHead); err != nil {
			return err
		}
		if store.index != nil && result.State == CommandAccepted && record.ObservationRevision != "" && !requireAdvancedGuestHead {
			tag, err := tx.Exec(ctx, `UPDATE pds_command_steps SET observed_revision=$3,accepted_cid=$4,accepted_at=$5,applied_at=NULL,verified_at=$5,verification_basis='stable_record',apply_after=$5
 WHERE command_id=$1 AND plan_version=$2 AND selected_uri=$6 AND record::jsonb=$7::jsonb`, command.ID, command.ActivePlanVersion, record.ObservationRevision, record.CID, now, record.URI, string(record.Record))
			if err != nil {
				return err
			}
			if tag.RowsAffected() != 1 {
				return ErrMalformedCommand
			}
		}
		if err := completeCommandTx(ctx, tx, command.ID, result, now); err != nil {
			return err
		}
		if finalize != nil {
			return finalize(tx)
		}
		return nil
	})
}

// ResumeKnownInvalidSwap permits a fresh head-bound plan only after a definite
// non-application response (head conflict or rate limit). Uncertain outcomes
// continue through read-only reconciliation. Rate limits do not use the swap budget.
func (store *Store) ResumeKnownInvalidSwap(ctx context.Context, command PreparedCommand) (PreparedCommand, int, error) {
	if command.State == CommandPrepared {
		return command, 1, nil
	}
	var swaps int
	var outcome string
	var retryAt *time.Time
	err := store.withTransaction(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT outcome,retry_not_before,
   (SELECT count(*) FROM pds_command_dispatches WHERE command_id=$1 AND outcome='invalid_swap')
   FROM pds_command_dispatches WHERE command_id=$1 ORDER BY attempt_ordinal DESC LIMIT 1`, command.ID).Scan(&outcome, &retryAt, &swaps)
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return command, 1, nil
	}
	if err != nil {
		return command, 0, fmt.Errorf("read last PDS dispatch for recovery: %w", err)
	}
	if outcome == string(DispatchRateLimited) && retryAt != nil && store.now().Before(*retryAt) {
		return command, 0, &auth.RateLimitError{RetryAfter: retryAt.Sub(store.now())}
	}
	if outcome == string(DispatchInvalidSwap) || outcome == string(DispatchRateLimited) {
		command.State = CommandPrepared // local planning only; durable state remains dispatching
		return command, swaps + 1, nil
	}
	return command, 1, nil
}

func dispatchRetryAt(completion DispatchCompletion, now time.Time) *time.Time {
	if completion.Outcome != DispatchRateLimited {
		return nil
	}
	retryAt := now.Add(time.Duration(max(1, completion.RetryAfterSeconds)) * time.Second)
	return &retryAt
}

func (store *Store) CompleteRateLimitedDispatch(ctx context.Context, attemptID uuid.UUID, err error) error {
	var limited *auth.RateLimitError
	if !errors.As(err, &limited) {
		return err
	}
	if completeErr := store.CompleteDispatch(ctx, attemptID, DispatchCompletion{Outcome: DispatchRateLimited, ErrorClass: "rate_limited", RetryAfterSeconds: limited.RetrySeconds()}); completeErr != nil {
		// Persistence failure must surface as unavailable, not as an upstream throttle.
		return completeErr
	}
	return err
}

func (store *Store) CompleteCommand(ctx context.Context, commandID uuid.UUID, result TerminalResult) error {
	return store.completeCommandWithHook(ctx, commandID, result, nil)
}

func (store *Store) completeCommandWithHook(ctx context.Context, commandID uuid.UUID, result TerminalResult, finalize func(pgx.Tx) error) error {
	if err := validateTerminalResult(result); err != nil {
		return err
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	return store.withTransaction(ctx, func(tx pgx.Tx) error {
		if err := completeCommandTx(ctx, tx, commandID, result, now); err != nil {
			return err
		}
		if finalize != nil {
			return finalize(tx)
		}
		return nil
	})
}

func validateTerminalResult(result TerminalResult) error {
	if result.State != CommandAccepted && result.State != CommandRejected || result.HTTPStatus < 100 || result.HTTPStatus > 599 {
		return errors.New("invalid terminal command result")
	}
	return nil
}

func completeCommandTx(
	ctx context.Context,
	tx pgx.Tx,
	commandID uuid.UUID,
	result TerminalResult,
	now time.Time,
) error {
	var rawState string
	if err := tx.QueryRow(ctx, `SELECT state FROM pds_commands WHERE id=$1 FOR UPDATE`, commandID).Scan(&rawState); err != nil {
		return fmt.Errorf("lock terminal PDS command: %w", err)
	}
	if !CanTransition(CommandState(rawState), result.State) {
		return ErrIllegalTransition
	}
	if _, err := tx.Exec(ctx, `
		UPDATE pds_commands
		SET state=$2,terminal_http_status=$3,terminal_response_body=$4,
			terminal_response_headers=$5,retry_after_seconds=NULL,
			terminal_at=$6,replay_expires_at=$7,updated_at=$6
		WHERE id=$1
	`, commandID, result.State, result.HTTPStatus, nullableCommandJSON(result.ResponseBody),
		nullableCommandJSON(result.ResponseHeaders), now, ReplayExpiresAt(now)); err != nil {
		return fmt.Errorf("complete terminal PDS command: %w", err)
	}
	return nil
}

func (store *Store) Result(ctx context.Context, commandID uuid.UUID) (CommandResult, error) {
	var result CommandResult
	err := store.withTransaction(ctx, func(tx pgx.Tx) error {
		var rawState string
		var body, headers []byte
		var status, retryAfter *int
		if err := tx.QueryRow(ctx, `
			SELECT state,terminal_http_status,terminal_response_body,terminal_response_headers,retry_after_seconds
			FROM pds_commands WHERE id=$1
		`, commandID).Scan(&rawState, &status, &body, &headers, &retryAfter); err != nil {
			return err
		}
		result.State = CommandState(rawState)
		if status != nil {
			result.HTTPStatus = *status
		}
		result.ResponseBody = json.RawMessage(body)
		result.ResponseHeaders = json.RawMessage(headers)
		if retryAfter != nil {
			result.RetryAfterSeconds = *retryAfter
		}
		return nil
	})
	if err != nil {
		return CommandResult{}, fmt.Errorf("read PDS command result: %w", err)
	}
	if ctx.Value(deferredApplication{}) == commandID {
		return result, nil
	}
	return store.readyResult(ctx, commandID, result)
}

// Only the command owning this ordinary remote call can defer the readiness
// check. Its caller must finish the check after releasing the OAuth scope.
type deferredApplication struct{}

func (store *Store) readyResult(ctx context.Context, commandID uuid.UUID, result CommandResult) (CommandResult, error) {
	if snapshot := result.observed; snapshot != nil {
		ctx, settle := observability.BeginWriteSignals(ctx)
		err := store.completeCommandWithHook(ctx, commandID, result.TerminalResult, func(tx pgx.Tx) error {
			return store.index.ReconcileObserved(ctx, tx, snapshot.owner, snapshot.generation, snapshot.revision, snapshot.events)
		})
		settle(err == nil)
		if err != nil && !errors.Is(err, ErrIllegalTransition) {
			return CommandResult{}, err
		}
		return store.Result(ctx, commandID)
	}
	if result.State == CommandAccepted && store.index != nil {
		ctx, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		ctx, finish := store.observer.StartWriteIndex(ctx, "apply")
		var ready bool
		err := store.withWriteTransaction(ctx, func(ctx context.Context, tx pgx.Tx) error {
			var applyErr error
			ready, applyErr = store.index.Apply(ctx, tx, commandID)
			return applyErr
		})
		if errors.Is(err, ownerlifecycle.ErrOwnerNotActive) {
			finish("stale")
			return CommandResult{}, err
		}
		if err != nil || !ready {
			finish("pending")
			return CommandResult{TerminalResult: TerminalResult{State: CommandAmbiguous}, RetryAfterSeconds: 1, AcceptedPendingIndex: true, DiagnosticCause: err}, nil
		}
		finish("ready")
	}
	return result, nil
}

func (store *Store) withTransaction(
	ctx context.Context,
	callback func(pgx.Tx) error,
) error {
	if store.lifecycles != nil && store.lifecycles.HasActiveEffectScope(ctx) {
		return store.lifecycles.WithActiveEffectTransaction(ctx, callback)
	}
	return pgx.BeginFunc(ctx, store.pool, callback)
}

func dispatchStepIdentity(uri syntax.ATURI) (syntax.DID, syntax.NSID, syntax.RecordKey, error) {
	parsed, err := syntax.ParseATURI(uri.String())
	if err != nil {
		return "", "", "", err
	}
	return parsed.Authority().DID(), parsed.Collection(), parsed.RecordKey(), nil
}

func nullableCommandString(value string) any {
	if value == "" {
		return nil
	}
	return value
}

func nullableCommandJSON(value json.RawMessage) any {
	if len(value) == 0 {
		return nil
	}
	return value
}

func nullableCommandInt64(value int64) any {
	if value == 0 {
		return nil
	}
	return value
}

func (store *Store) withWriteTransaction(ctx context.Context, fn func(context.Context, pgx.Tx) error) error {
	ctx, settle := observability.BeginWriteSignals(ctx)
	err := store.withTransaction(ctx, func(tx pgx.Tx) error { return fn(ctx, tx) })
	settle(err == nil)
	return err
}
