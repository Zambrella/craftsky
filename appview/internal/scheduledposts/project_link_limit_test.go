package scheduledposts

import (
	"bytes"
	"context"
	"crypto/sha256"
	"errors"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/testdb"
)

func TestScheduledProjectLinkAdmissionAndRecovery(t *testing.T) {
	ctx := t.Context()
	t.Run("save checks new writes and preserves replay", func(t *testing.T) {
		store := NewStore(newScheduledPostStoreTestPool(t))
		var decision error
		var calls int
		store.projectPolicies.ValidateLinks = func(_ context.Context, tx pgx.Tx, owner syntax.DID, payload Payload) error {
			calls++
			if tx == nil || owner != "did:plc:alice" || payload.Text != "project links" {
				t.Fatalf("invalid scheduled admission context: owner=%s payload=%+v", owner, payload)
			}
			return decision
		}
		now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
		payload, err := EncodePayload(Payload{Kind: PostKindStandard, Text: "project links"})
		if err != nil {
			t.Fatal(err)
		}
		params := CreateParams{
			ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
			RequestHash: [32]byte{1}, ScheduledAt: now.Add(time.Hour), PayloadBytes: payload,
			PayloadHash: sha256.Sum256(payload), PayloadVersion: 1,
		}
		if _, err := store.Create(ctx, params); err != nil {
			t.Fatal(err)
		}
		decision = ErrProjectLinkLimit
		if _, err := store.Create(ctx, params); err != nil || calls != 1 {
			t.Fatalf("accepted operation replay should bypass changed policy: calls=%d err=%v", calls, err)
		}
		newParams := params
		newParams.ID, newParams.OperationID = uuid.New(), uuid.New()
		if _, err := store.Create(ctx, newParams); !errors.Is(err, ErrProjectLinkLimit) {
			t.Fatalf("new schedule error = %v, want project link limit", err)
		}
		replacement := UpdateParams{ID: params.ID, OwnerDID: params.OwnerDID, ScheduledAt: params.ScheduledAt,
			PayloadBytes: payload, PayloadHash: params.PayloadHash, Now: now}
		if _, err := store.Update(ctx, replacement); !errors.Is(err, ErrProjectLinkLimit) {
			t.Fatalf("schedule update error = %v, want project link limit", err)
		}
		if _, err := store.PrepareManualPublication(ctx, replacement); !errors.Is(err, ErrProjectLinkLimit) {
			t.Fatalf("manual publication replacement error = %v, want project link limit", err)
		}
		resource, err := store.Get(ctx, params.OwnerDID, params.ID)
		if err != nil || resource.Status != StatusScheduled || resource.PayloadVersion != 1 {
			t.Fatalf("rejected replacements changed schedule: resource=%+v err=%v", resource, err)
		}
	})
	t.Run("worker revalidates before a new public write", func(t *testing.T) {
		fixture := newPublicationRecoveryFixtureWithPool(t, testdb.WithMigratedSchema(t), 0, false, true, nil)
		processor := fixture.worker.processor.(*PublicationProcessor)
		var decision error
		var calls int
		processor.projectPolicies.ValidateLinks = func(_ context.Context, tx pgx.Tx, owner syntax.DID, payload Payload) error {
			calls++
			if tx == nil || owner != fixture.owner || payload.Text != "recover exactly once" {
				t.Fatalf("invalid scheduled dispatch context: owner=%s payload=%+v", owner, payload)
			}
			return decision
		}
		original, err := fixture.store.Get(ctx, fixture.owner, fixture.id)
		if err != nil {
			t.Fatal(err)
		}
		decision = ErrProjectLinkLimit
		processed, err := fixture.worker.ProcessBatch(ctx)
		if err != nil || processed != 1 || calls != 1 || fixture.pds.putCalls != 0 {
			t.Fatalf("over-limit dispatch: processed=%d checks=%d puts=%d err=%v", processed, calls, fixture.pds.putCalls, err)
		}
		resource, err := fixture.store.Get(ctx, fixture.owner, fixture.id)
		if err != nil || resource.Status != StatusNeedsAttention || resource.LastErrorCode != "project_link_limit" || !bytes.Equal(resource.PayloadBytes, original.PayloadBytes) {
			t.Fatalf("over-limit publication did not retain the draft: resource=%+v err=%v", resource, err)
		}
	})
	t.Run("worker reconciles an accepted record ahead of changed policy", func(t *testing.T) {
		fixture := newPublicationRecoveryFixtureWithPool(t, testdb.WithMigratedSchema(t), 0, false, true, nil)
		processor := fixture.worker.processor.(*PublicationProcessor)
		var decision error
		var calls int
		processor.projectPolicies.ValidateLinks = func(context.Context, pgx.Tx, syntax.DID, Payload) error {
			calls++
			return decision
		}
		frozen := reconcileScheduledPublicationLostResponse(t, fixture, func(retryAt time.Time) time.Time {
			decision = ErrProjectLinkLimit
			return retryAt
		})
		fixture.assertFinalizedWithRecord(t, frozen)
		if calls != 1 || fixture.pds.putCalls != 1 {
			t.Fatalf("recovery should skip re-admission and redispatch: checks=%d puts=%d", calls, fixture.pds.putCalls)
		}
	})
}
