package scheduledposts

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/testdb"
)

func TestScheduledProjectUpdateUsesSavedSnapshotAndExactPredecessor(t *testing.T) {
	ctx := t.Context()
	project := json.RawMessage(`{"common":{"craftType":"social.craftsky.feed.defs#knitting","title":"Saved shawl"},"future":{"keep":true}}`)
	fixture := newPublicationRecoveryFixtureWithPool(t, testdb.WithMigratedSchema(t), 0, false, true, project)
	processor := fixture.worker.processor.(*PublicationProcessor)
	ref := ProjectUpdateSource{
		MakeURI:     "at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaaaaa2",
		PreviousURI: "at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaabb22",
	}
	var allowedMissing []bool
	predecessorAvailable := true
	policy := func(_ context.Context, tx pgx.Tx, owner syntax.DID, source ProjectUpdateSource, allowMissing bool) error {
		if tx == nil || owner != fixture.owner || source != ref {
			t.Fatalf("invalid project source admission: owner=%s source=%+v", owner, source)
		}
		allowedMissing = append(allowedMissing, allowMissing)
		if !predecessorAvailable && !allowMissing {
			return ErrProjectUpdateSourceUnavailable
		}
		return nil
	}
	fixture.store.projectPolicies.ValidateUpdateSource = policy
	processor.projectPolicies.ValidateUpdateSource = policy
	payload, err := EncodePayload(Payload{Kind: PostKindProject, Text: "Scheduled about my make", Project: project, ProjectUpdateSource: &ref})
	if err != nil {
		t.Fatal(err)
	}
	update := UpdateParams{ID: fixture.id, OwnerDID: fixture.owner, ScheduledAt: fixture.now, Now: fixture.now,
		PayloadBytes: payload, PayloadHash: sha256.Sum256(payload)}
	if _, err := fixture.store.Update(ctx, update); err != nil {
		t.Fatalf("save project update: %v", err)
	}
	if !slices.Equal(allowedMissing, []bool{false}) {
		t.Fatalf("new snapshot admission checks=%v, want an exact source check", allowedMissing)
	}
	predecessorAvailable = false
	newParams := CreateParams{ID: uuid.New(), OwnerDID: fixture.owner, OperationID: uuid.New(), RequestHash: [32]byte{5},
		ScheduledAt: fixture.now.Add(time.Hour), PayloadBytes: payload, PayloadHash: update.PayloadHash, PayloadVersion: 1}
	if _, err := fixture.store.Create(ctx, newParams); !errors.Is(err, ErrProjectUpdateSourceUnavailable) {
		t.Fatalf("new schedule with missing source: error=%v", err)
	}
	if _, err := fixture.store.PrepareManualPublication(ctx, update); !errors.Is(err, ErrProjectUpdateSourceUnavailable) {
		t.Fatalf("manual replacement with missing source: error=%v", err)
	}
	stored, err := fixture.store.Get(ctx, fixture.owner, fixture.id)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(stored.PayloadBytes, payload) || fixture.pds.putCalls != 0 {
		t.Fatalf("scheduled source changed before publication: payload=%s writes=%d", stored.PayloadBytes, fixture.pds.putCalls)
	}
	processed, err := fixture.worker.ProcessBatch(ctx)
	if err != nil || processed != 1 || fixture.pds.putCalls != 1 || !slices.Equal(allowedMissing, []bool{false, false, false, true}) {
		t.Fatalf("saved update publication: processed=%d writes=%d checks=%v err=%v", processed, fixture.pds.putCalls, allowedMissing, err)
	}
	if _, leaked := fixture.pds.record["projectUpdateSource"]; leaked {
		t.Fatal("private source input appeared at the top level of the published record")
	}
	publishedProject, ok := fixture.pds.record["project"].(map[string]any)
	if !ok {
		t.Fatalf("published project is invalid: %+v", fixture.pds.record)
	}
	publishedSource, ok := publishedProject["update"].(map[string]any)
	if !ok || publishedSource["makeUri"] != ref.MakeURI.String() || publishedSource["previousUri"] != ref.PreviousURI.String() {
		t.Fatalf("published relationship does not describe the saved predecessor: %+v", publishedProject)
	}
	if publishedProject["common"].(map[string]any)["title"] != "Saved shawl" || publishedProject["future"].(map[string]any)["keep"] != true {
		t.Fatalf("published snapshot changed reviewed or extension fields: %+v", publishedProject)
	}
}

func TestScheduledProjectUpdateRejectsPredecessorAfterSelectedPublicationKey(t *testing.T) {
	fixture := newPublicationRecoveryFixtureWithPool(t, testdb.WithMigratedSchema(t), 0, false, true,
		json.RawMessage(`{"common":{"craftType":"social.craftsky.feed.defs#knitting"}}`))
	policy := func(context.Context, pgx.Tx, syntax.DID, ProjectUpdateSource, bool) error { return nil }
	fixture.store.projectPolicies.ValidateUpdateSource = policy
	fixture.worker.processor.(*PublicationProcessor).projectPolicies.ValidateUpdateSource = policy
	resource, err := fixture.store.Get(t.Context(), fixture.owner, fixture.id)
	if err != nil {
		t.Fatal(err)
	}
	payload, err := DecodePayload(resource.PayloadBytes)
	if err != nil {
		t.Fatal(err)
	}
	future := syntax.NewTIDFromTime(fixture.now.Add(time.Hour), 1)
	payload.ProjectUpdateSource = &ProjectUpdateSource{
		MakeURI:     "at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaaaaa2",
		PreviousURI: syntax.ATURI("at://did:plc:alice/social.craftsky.feed.post/" + future.String()),
	}
	encoded, err := EncodePayload(payload)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := fixture.store.Update(t.Context(), UpdateParams{
		ID: fixture.id, OwnerDID: fixture.owner, ScheduledAt: fixture.now, Now: fixture.now,
		PayloadBytes: encoded, PayloadHash: sha256.Sum256(encoded),
	}); err != nil {
		t.Fatal(err)
	}
	if processed, err := fixture.worker.ProcessBatch(t.Context()); err != nil || processed != 1 {
		t.Fatalf("worker processed=%d err=%v", processed, err)
	}
	stopped, err := fixture.store.Get(t.Context(), fixture.owner, fixture.id)
	if err != nil || stopped.Status != StatusNeedsAttention || stopped.LastErrorCode != "project_update_source_unavailable" || fixture.pds.putCalls != 0 {
		t.Fatalf("future predecessor recovery: resource=%+v writes=%d err=%v", stopped, fixture.pds.putCalls, err)
	}
}
