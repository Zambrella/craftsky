// appview/internal/scheduledposts/store.go
package scheduledposts

import (
	"context"
	"errors"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	MaximumActivePosts             = 3
	publishingEffectCleanupTimeout = 5 * time.Second
	tidClockIDCount                = 1 << 10
)

var (
	ErrCapacityReached                = errors.New("scheduled post capacity reached")
	ErrScheduleNotFound               = errors.New("scheduled post not found")
	ErrMutationLocked                 = errors.New("scheduled post mutation locked")
	ErrWorkerLeaseLost                = errors.New("scheduled post worker lease lost")
	ErrOperationConflict              = errors.New("scheduled post operation conflict")
	ErrScheduledMediaUnavailable      = errors.New("scheduled post media unavailable")
	ErrScheduledMediaInvalid          = errors.New("scheduled post media invalid")
	ErrProjectLinkLimit               = errors.New("scheduled post links to more than ten distinct projects")
	ErrProjectUpdateSourceUnavailable = errors.New("scheduled project update source unavailable")
)

type ProjectLinkPolicy func(context.Context, pgx.Tx, syntax.DID, Payload) error
type ProjectUpdateSourcePolicy func(context.Context, pgx.Tx, syntax.DID, ProjectUpdateSource, bool) error

type ProjectPolicies struct {
	ValidateLinks        ProjectLinkPolicy
	ValidateUpdateSource ProjectUpdateSourcePolicy
}

type Store struct {
	pool            *pgxpool.Pool
	observer        OperationalObserver
	projectPolicies ProjectPolicies
}

func NewStore(pool *pgxpool.Pool) *Store {
	return &Store{pool: pool}
}

func NewStoreWithProjectPolicies(pool *pgxpool.Pool, policies ProjectPolicies) *Store {
	return &Store{pool: pool, projectPolicies: policies}
}

func (policies ProjectPolicies) appliesTo(payload Payload) bool {
	return payload.ProjectUpdateSource != nil || (payload.Kind == PostKindStandard && policies.ValidateLinks != nil)
}

func (policies ProjectPolicies) validate(ctx context.Context, tx pgx.Tx, owner syntax.DID, payload Payload, allowMissingPredecessor bool) error {
	if source := payload.ProjectUpdateSource; source != nil {
		if payload.Kind != PostKindProject || len(payload.Project) == 0 || policies.ValidateUpdateSource == nil {
			return ErrProjectUpdateSourceUnavailable
		}
		return policies.ValidateUpdateSource(ctx, tx, owner, *source, allowMissingPredecessor)
	}
	if payload.Kind == PostKindStandard && policies.ValidateLinks != nil {
		return policies.ValidateLinks(ctx, tx, owner, payload)
	}
	return nil
}

func (s *Store) validateProjectAdmission(ctx context.Context, tx pgx.Tx, owner syntax.DID, encoded []byte) error {
	payload, err := DecodePayload(encoded)
	if err != nil {
		return err
	}
	return s.projectPolicies.validate(ctx, tx, owner, payload, false)
}

func (s *Store) SetOperationalObserver(observer OperationalObserver) {
	if s != nil {
		s.observer = observer
	}
}

func hasDuplicateUUIDs(values []uuid.UUID) bool {
	seen := make(map[uuid.UUID]struct{}, len(values))
	for _, value := range values {
		if value == uuid.Nil {
			return true
		}
		if _, exists := seen[value]; exists {
			return true
		}
		seen[value] = struct{}{}
	}
	return false
}
