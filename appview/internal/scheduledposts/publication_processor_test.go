package scheduledposts

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/ipfs/go-cid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/multiformats/go-multihash"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/pdseffects"
)

func TestIT016PublicationRecordUsesFrozenExternalAndPredictedThumbnail(t *testing.T) {
	t.Parallel()
	blob := map[string]any{
		"$type": "blob", "ref": map[string]any{"$link": "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},
		"mimeType": "image/png", "size": int64(3),
	}
	record, err := publicationRecord(Payload{
		Kind: PostKindStandard, Text: "pattern", Sponsored: true,
		External: &PayloadExternal{
			SourceURI: "https://source.example/pattern",
			URI:       "https://final.example/pattern#section", Title: "Frozen title",
			Description: "Frozen description", ThumbMediaID: "55555555-5555-4555-8555-555555555555",
		},
	}, []map[string]any{blob}, time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC))
	if err != nil {
		t.Fatalf("publicationRecord() error = %v", err)
	}
	if record["sponsored"] != true {
		t.Fatalf("sponsored = %#v, want true", record["sponsored"])
	}
	embed, ok := record["embed"].(map[string]any)
	if !ok || embed["$type"] != "app.bsky.embed.external" {
		t.Fatalf("embed = %#v", record["embed"])
	}
	external, ok := embed["external"].(map[string]any)
	if !ok || external["uri"] != "https://final.example/pattern#section" ||
		external["title"] != "Frozen title" || external["description"] != "Frozen description" {
		t.Fatalf("external = %#v", embed["external"])
	}
	gotThumb, _ := json.Marshal(external["thumb"])
	wantThumb, _ := json.Marshal(blob)
	if !bytes.Equal(gotThumb, wantThumb) {
		t.Fatalf("thumb = %s, want %s", gotThumb, wantThumb)
	}
	body, err := json.Marshal(record)
	if err != nil {
		t.Fatalf("marshal record: %v", err)
	}
	if bytes.Contains(body, []byte("source.example")) {
		t.Fatalf("private source identity leaked into record: %#v", record)
	}
}

func TestPublicationWorkerPublishesDuePostWithStablePutAndFinalizes(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	payload, _ := EncodePayload(Payload{
		Kind: PostKindStandard, Text: "publish me", Langs: []string{"en"},
		External: &PayloadExternal{
			SourceURI: "https://source.example/pattern", URI: "https://final.example/pattern",
			Title: "Frozen title", Description: "Frozen description",
		},
	})
	created, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
		RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload,
		PayloadHash: [32]byte{2}, PayloadVersion: 1,
	})
	if err != nil {
		t.Fatalf("create schedule: %v", err)
	}
	pds := &recordingScheduledPDS{onGet: func() {
		probe, err := store.pool.Acquire(ctx)
		if err != nil {
			t.Fatalf("acquire publication lock probe: %v", err)
		}
		defer probe.Release()
		var acquired bool
		if err := probe.QueryRow(ctx, `
			SELECT pg_try_advisory_lock(
				hashtextextended($1::text || ':' || $2::uuid::text, 0)
			)
		`, created.OwnerDID, created.ID).Scan(&acquired); err != nil {
			t.Fatalf("probe publication effect lock: %v", err)
		}
		if acquired {
			_, _ = probe.Exec(ctx, unlockScheduleEffectForSessionSQL, created.OwnerDID, created.ID)
			t.Fatal("PDS lookup started before the scheduled publication effect lock")
		}
	}}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store:       store,
		Sessions:    stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil),
		Objects:     newMemoryPrivateObjectStore(),
		Now:         func() time.Time { return now },
	})
	if err != nil {
		t.Fatalf("new publisher: %v", err)
	}
	worker, err := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }, BatchSize: 10})
	if err != nil {
		t.Fatalf("new worker: %v", err)
	}
	processed, err := worker.ProcessBatch(ctx)
	if err != nil || processed != 1 {
		t.Fatalf("process batch = %d, %v", processed, err)
	}
	if pds.putCalls != 1 || pds.rkey == "" || pds.record["createdAt"] != now.Format(time.RFC3339) {
		t.Fatalf("PDS writes=%d rkey=%q record=%#v", pds.putCalls, pds.rkey, pds.record)
	}
	embed := pds.record["embed"].(map[string]any)
	external := embed["external"].(map[string]any)
	if external["uri"] != "https://final.example/pattern" || external["title"] != "Frozen title" {
		t.Fatalf("published external = %#v", external)
	}
	if len(pds.expectedOwners) != 1 || pds.expectedOwners[0].Owner != "did:plc:alice" ||
		pds.expectedOwners[0].Generation != created.OwnerGeneration {
		t.Fatalf("effect generation fence=%+v, want alice generation %d", pds.expectedOwners, created.OwnerGeneration)
	}
	if len(pds.putRequests) != 1 {
		t.Fatalf("durable put requests=%d, want one", len(pds.putRequests))
	}
	request := pds.putRequests[0]
	wantCommandKey := scheduledPublicationCommandKey(PublishingClaim{
		ID: created.ID, OwnerGeneration: created.OwnerGeneration,
		PayloadVersion: created.PayloadVersion,
	}).String()
	if request.OperationID != wantCommandKey || request.MutationKey != wantCommandKey ||
		request.OwnerGeneration != created.OwnerGeneration ||
		len(request.ExpectedOwners) != 1 ||
		request.ExpectedOwners[0].Generation != created.OwnerGeneration {
		t.Fatalf("command put request=%+v, want key %q and exact generation", request, wantCommandKey)
	}
	if _, err := store.Get(ctx, "did:plc:alice", created.ID); !errors.Is(err, ErrScheduleNotFound) {
		t.Fatalf("finalized schedule get error=%v", err)
	}
}

func TestScheduledPublicationRechecksPlusAtLastEffectBoundary(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	payload, _ := EncodePayload(Payload{Kind: PostKindStandard, Text: "unlicensed"})
	created, err := store.Create(ctx, CreateParams{ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(), RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), PayloadVersion: 1})
	if err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	checks := 0
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store, Sessions: stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil), Objects: newMemoryPrivateObjectStore(), Now: func() time.Time { return now },
		WithPlusAccess: func(_ context.Context, did syntax.DID, _ func(context.Context) error) error {
			checks++
			if did != created.OwnerDID {
				t.Fatalf("checked %s, want owner %s", did, created.OwnerDID)
			}
			return ErrSubscriptionRequired
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, err := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	if processed, err := worker.ProcessBatch(ctx); err != nil || processed != 1 {
		t.Fatalf("processed=%d, err=%v", processed, err)
	}
	resource, err := store.Get(ctx, created.OwnerDID, created.ID)
	if err != nil || checks != 1 || pds.putCalls != 0 || resource.Status != StatusNeedsAttention {
		t.Fatalf("resource=%+v err=%v checks=%d putCalls=%d", resource, err, checks, pds.putCalls)
	}
	if resource.LastErrorCode != "subscription_required" {
		t.Fatalf("owner-visible error code = %q", resource.LastErrorCode)
	}
	var code string
	if err := store.pool.QueryRow(ctx, `SELECT last_error_code FROM scheduled_posts WHERE id=$1`, created.ID).Scan(&code); err != nil || code != "subscription_required" {
		t.Fatalf("code=%q err=%v", code, err)
	}
}

func TestDueWithoutSubscriptionIsNotReclassifiedAsAutomaticCutoff(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	payload, _ := EncodePayload(Payload{Kind: PostKindStandard, Text: "missed"})
	created, err := store.Create(ctx, CreateParams{ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(), RequestHash: [32]byte{1}, ScheduledAt: now.Add(-31 * time.Minute), PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), PayloadVersion: 1})
	if err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{Store: store,
		Sessions:    stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil), Objects: newMemoryPrivateObjectStore(), Now: func() time.Time { return now },
		CheckPlusAccess: func(context.Context, syntax.DID) (bool, error) { return false, nil },
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, err := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	var code string
	if err := store.pool.QueryRow(ctx, `SELECT last_error_code FROM scheduled_posts WHERE id=$1`, created.ID).Scan(&code); err != nil || code != "subscription_required" || pds.putCalls != 0 {
		t.Fatalf("code=%s err=%v pds=%d", code, err, pds.putCalls)
	}
}

func TestPublicationWorkerRejectsOversizedExternalThumbnailBeforeFreeze(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	mediaID := uuid.New()
	if _, err := mediaService.Put(ctx, PutPrivateMediaParams{
		ID: mediaID, OwnerDID: "did:plc:alice", OwnerGeneration: 1,
		MIMEType: "image/png", Bytes: []byte("thumbnail"), Now: now,
	}); err != nil {
		t.Fatal(err)
	}
	payload, _ := EncodePayload(Payload{
		Kind: PostKindStandard, Text: "external",
		External: &PayloadExternal{
			SourceURI: "https://source.example/pattern",
			URI:       "https://final.example/pattern", Title: "Pattern",
			Description: "Description", ThumbMediaID: mediaID.String(),
		},
	})
	created, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
		RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload,
		PayloadHash: sha256.Sum256(payload), PayloadVersion: 1,
		MediaIDs: []uuid.UUID{mediaID},
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.pool.Exec(ctx, `
		UPDATE scheduled_post_media SET size_bytes=$1 WHERE id=$2
	`, MaxExternalThumbnailBytes+1, mediaID); err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store, Sessions: stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil), Objects: objects,
		Now: func() time.Time { return now },
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, err := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	var frozen []byte
	if err := store.pool.QueryRow(ctx, `SELECT publication_record_bytes FROM scheduled_posts WHERE id=$1`, created.ID).Scan(&frozen); err != nil {
		t.Fatal(err)
	}
	if len(frozen) != 0 || pds.putCalls != 0 {
		t.Fatalf("frozen bytes=%d PDS puts=%d, want rejection before freeze", len(frozen), pds.putCalls)
	}
}

func TestPublicationWorkerRejectsSameCountDifferentMediaIdentityBeforeFreeze(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	mediaID := uuid.New()
	if _, err := mediaService.Put(ctx, PutPrivateMediaParams{
		ID: mediaID, OwnerDID: "did:plc:alice", OwnerGeneration: 1,
		MIMEType: "image/jpeg", Bytes: []byte("private image"), Now: now,
	}); err != nil {
		t.Fatal(err)
	}
	payload, _ := EncodePayload(Payload{
		Kind: PostKindStandard, Text: "identity",
		Media: []PayloadMedia{{ID: mediaID.String()}},
	})
	created, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
		RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload,
		PayloadHash: sha256.Sum256(payload), PayloadVersion: 1,
		MediaIDs: []uuid.UUID{mediaID},
	})
	if err != nil {
		t.Fatal(err)
	}
	tampered, _ := EncodePayload(Payload{
		Kind: PostKindStandard, Text: "identity",
		Media: []PayloadMedia{{ID: uuid.NewString()}},
	})
	tamperedHash := sha256.Sum256(tampered)
	if _, err := store.pool.Exec(ctx, `
		UPDATE scheduled_posts SET payload_bytes=$1, payload_hash=$2 WHERE id=$3
	`, tampered, tamperedHash[:], created.ID); err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store, Sessions: stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil), Objects: objects,
		Now: func() time.Time { return now },
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, _ := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }})
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	if pds.uploadCalls != 0 || pds.putCalls != 0 {
		t.Fatalf("uploads=%d puts=%d, want identity rejection before effects", pds.uploadCalls, pds.putCalls)
	}
	var frozen []byte
	if err := store.pool.QueryRow(ctx, `SELECT publication_record_bytes FROM scheduled_posts WHERE id=$1`, created.ID).Scan(&frozen); err != nil {
		t.Fatal(err)
	}
	if len(frozen) != 0 {
		t.Fatalf("frozen=%d, want identity rejection before freeze", len(frozen))
	}
}

func TestIT018ScheduledPublicationRetryTelemetryExcludesPrivateCanaries(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	owner := syntax.DID("did:plc:alice")
	mediaID := uuid.New()
	thumbnailCanary := []byte("scheduled-thumbnail-byte-canary")
	if _, err := mediaService.Put(ctx, PutPrivateMediaParams{
		ID: mediaID, OwnerDID: owner, OwnerGeneration: 1,
		MIMEType: "image/png", Bytes: thumbnailCanary, Now: now,
	}); err != nil {
		t.Fatal(err)
	}
	canaries := []string{
		owner.String(), "scheduled-post-text-canary", "scheduled-source-canary.invalid",
		"scheduled-final-canary.invalid", "scheduled-title-canary",
		"scheduled-description-canary", string(thumbnailCanary), "scheduled-dependency-error-canary",
	}
	payload, _ := EncodePayload(Payload{
		Kind: PostKindStandard, Text: canaries[1],
		External: &PayloadExternal{
			SourceURI: "https://" + canaries[2], URI: "https://" + canaries[3],
			Title: canaries[4], Description: canaries[5], ThumbMediaID: mediaID.String(),
		},
	})
	if _, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: owner, OperationID: uuid.New(), RequestHash: [32]byte{1},
		ScheduledAt: now, PayloadBytes: payload, PayloadHash: sha256.Sum256(payload),
		PayloadVersion: 1, MediaIDs: []uuid.UUID{mediaID},
	}); err != nil {
		t.Fatal(err)
	}
	metrics := observability.NewInMemoryMetricRecorder()
	var local bytes.Buffer
	observer := observability.New(observability.Config{MetricRecorder: metrics, Logger: slog.New(slog.NewJSONHandler(&local, nil))})
	pds := &recordingScheduledPDS{putErr: &pgconn.PgError{Code: "40001", Message: canaries[7]}}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store, Sessions: stubPublicationSessionSelector{wantOwner: owner, sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil), Objects: objects,
		Now: func() time.Time { return now }, Observer: observer,
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, _ := NewWorker(WorkerOptions{
		Store: store, Processor: processor, Now: func() time.Time { return now }, Observer: observer,
	})
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	if pds.uploadCalls != 1 || pds.putCalls != 1 {
		t.Fatalf("uploads=%d puts=%d, want publication retry after both effects", pds.uploadCalls, pds.putCalls)
	}
	for _, positive := range []string{owner.String(), "workflow_ref", "record_write", "retry", "40001"} {
		if !strings.Contains(local.String(), positive) {
			t.Fatalf("IT-007 private retry omitted %s: %s", positive, local.String())
		}
	}
	for _, private := range canaries[1:] {
		if strings.Contains(local.String(), private) {
			t.Fatalf("private failure leaked %s", private)
		}
	}
	captured := fmt.Sprint(metrics.Calls())
	for _, canary := range canaries {
		if strings.Contains(captured, canary) {
			t.Fatalf("scheduled publication telemetry leaked %q: %s", canary, captured)
		}
	}
}

func TestPublicationWorkerUploadsThePrivateCopyBeforeWritingImageRecord(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	mediaID := uuid.New()
	privateMarker := []byte("private-scheduled-marker")
	if _, err := mediaService.Put(ctx, PutPrivateMediaParams{ID: mediaID, OwnerDID: "did:plc:alice", OwnerGeneration: 1, MIMEType: "image/jpeg", Bytes: privateMarker, Now: now}); err != nil {
		t.Fatal(err)
	}
	payload, _ := EncodePayload(Payload{Kind: PostKindStandard, Text: "with image", Media: []PayloadMedia{{ID: mediaID.String(), Alt: "private alt", Width: 4, Height: 3}}})
	if _, err := store.Create(ctx, CreateParams{ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(), RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload, PayloadHash: [32]byte{2}, PayloadVersion: 1, MediaIDs: []uuid.UUID{mediaID}}); err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	processor, _ := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store, Sessions: stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil), Objects: objects, Now: func() time.Time { return now },
	})
	worker, _ := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }})
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(pds.uploadedBytes, privateMarker) {
		t.Fatalf("uploaded bytes=%q, want private marker", pds.uploadedBytes)
	}
	if len(pds.uploadRequests) != 1 ||
		pds.uploadRequests[0].OperationID != pds.uploadRequests[0].MutationKey ||
		pds.uploadRequests[0].OwnerGeneration != 1 ||
		!bytes.Contains([]byte(pds.uploadRequests[0].OperationID), []byte("/g1/v1/blob/0")) {
		t.Fatalf("durable upload request=%+v, want generation/version/ordinal identity", pds.uploadRequests)
	}
	images := pds.record["images"].([]any)
	image := images[0].(map[string]any)
	if image["alt"] != "private alt" {
		t.Fatalf("image record=%#v", image)
	}
}

func TestUnlicensedClaimCannotUploadMediaBeforeFinalEffectCheck(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	mediaID := uuid.New()
	if _, err := mediaService.Put(ctx, PutPrivateMediaParams{ID: mediaID, OwnerDID: "did:plc:alice", OwnerGeneration: 1, MIMEType: "image/jpeg", Bytes: []byte("private"), Now: now}); err != nil {
		t.Fatal(err)
	}
	payload, _ := EncodePayload(Payload{Kind: PostKindStandard, Text: "blocked image", Media: []PayloadMedia{{ID: mediaID.String(), Alt: "alt", Width: 4, Height: 3}}})
	created, err := store.Create(ctx, CreateParams{ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(), RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), PayloadVersion: 1, MediaIDs: []uuid.UUID{mediaID}})
	if err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store, Sessions: stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"},
		NewCommands: recordingGuardedFactory(pds, nil), Objects: objects, Now: func() time.Time { return now },
		WithPlusAccess: func(context.Context, syntax.DID, func(context.Context) error) error { return ErrSubscriptionRequired },
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, err := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	resource, err := store.Get(ctx, created.OwnerDID, created.ID)
	if err != nil || resource.Status != StatusNeedsAttention || resource.LastErrorCode != "subscription_required" || pds.uploadCalls != 0 || pds.putCalls != 0 {
		t.Fatalf("status=%s code=%s uploads=%d puts=%d err=%v", resource.Status, resource.LastErrorCode, pds.uploadCalls, pds.putCalls, err)
	}
}

func TestPublicationWorkerFreezesPredictedMediaBeforeFirstPDSUpload(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	mediaID := uuid.New()
	privateMarker := []byte("freeze-before-upload-private-marker")
	staged, err := mediaService.Put(ctx, PutPrivateMediaParams{
		ID: mediaID, OwnerDID: "did:plc:alice", OwnerGeneration: 1, MIMEType: "image/jpeg",
		Bytes: privateMarker, Now: now,
	})
	if err != nil {
		t.Fatal(err)
	}
	payload, _ := EncodePayload(Payload{
		Kind:  PostKindStandard,
		Text:  "frozen before upload",
		Media: []PayloadMedia{{ID: mediaID.String(), Alt: "private alt"}},
	})
	created, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
		RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload,
		PayloadHash: sha256.Sum256(payload), PayloadVersion: 1,
		MediaIDs: []uuid.UUID{mediaID},
	})
	if err != nil {
		t.Fatal(err)
	}

	var frozenBeforeUpload []byte
	pds := &recordingScheduledPDS{onUpload: func() {
		if err := store.pool.QueryRow(ctx, `
			SELECT publication_record_bytes
			FROM scheduled_posts
			WHERE owner_did=$1 AND id=$2
		`, syntax.DID("did:plc:alice"), created.ID).Scan(&frozenBeforeUpload); err != nil {
			t.Fatalf("read frozen record at upload boundary: %v", err)
		}
	}}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store,
		Sessions: stubPublicationSessionSelector{
			wantOwner: "did:plc:alice", sessionID: "owner-session",
		},
		NewCommands: recordingGuardedFactory(pds, nil),
		Objects:     objects,
		Now:         func() time.Time { return now },
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, err := NewWorker(WorkerOptions{
		Store: store, Processor: processor, Now: func() time.Time { return now },
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	if len(frozenBeforeUpload) == 0 {
		t.Fatal("publication record was not frozen before the first PDS upload")
	}
	if !bytes.Contains(frozenBeforeUpload, []byte(staged.BlobCID.String())) {
		t.Fatalf("frozen record %s does not contain predicted blob CID %q", frozenBeforeUpload, staged.BlobCID)
	}
}

func TestPublicationWorkerRejectsPDSBlobThatDiffersFromFrozenPrediction(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	mediaID := uuid.New()
	privateMarker := []byte("private-media-with-predicted-identity")
	if _, err := mediaService.Put(ctx, PutPrivateMediaParams{
		ID: mediaID, OwnerDID: "did:plc:alice", OwnerGeneration: 1, MIMEType: "image/jpeg",
		Bytes: privateMarker, Now: now,
	}); err != nil {
		t.Fatal(err)
	}
	payload, _ := EncodePayload(Payload{
		Kind:  PostKindStandard,
		Text:  "reject mismatched PDS blob",
		Media: []PayloadMedia{{ID: mediaID.String()}},
	})
	created, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
		RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload,
		PayloadHash: sha256.Sum256(payload), PayloadVersion: 1,
		MediaIDs: []uuid.UUID{mediaID},
	})
	if err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{uploadedBlob: &auth.UploadedBlob{
		Raw: map[string]any{
			"$type": "blob", "ref": map[string]any{"$link": "bafk-wrong"},
			"mimeType": "image/png", "size": len(privateMarker) + 1,
		},
		CID: "bafk-wrong", MIME: "image/png", Size: int64(len(privateMarker) + 1),
	}}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store,
		Sessions: stubPublicationSessionSelector{
			wantOwner: "did:plc:alice", sessionID: "owner-session",
		},
		NewCommands: recordingGuardedFactory(pds, nil),
		Objects:     objects,
		Now:         func() time.Time { return now },
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, _ := NewWorker(WorkerOptions{
		Store: store, Processor: processor, Now: func() time.Time { return now },
	})
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	resource, err := store.Get(ctx, "did:plc:alice", created.ID)
	if err != nil {
		t.Fatal(err)
	}
	if resource.Status != StatusNeedsAttention || pds.putCalls != 0 {
		t.Fatalf("status=%s record writes=%d, want needs_attention and zero", resource.Status, pds.putCalls)
	}
}

func TestPublicationWorkerRechecksCurrentMediaSizePolicy(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	mediaID := uuid.New()
	if _, err := mediaService.Put(ctx, PutPrivateMediaParams{
		ID: mediaID, OwnerDID: "did:plc:alice", OwnerGeneration: 1, MIMEType: "image/jpeg",
		Bytes: []byte("larger-than-current-policy"), Now: now,
	}); err != nil {
		t.Fatal(err)
	}
	payload, _ := EncodePayload(Payload{
		Kind:  PostKindStandard,
		Text:  "with image",
		Media: []PayloadMedia{{ID: mediaID.String()}},
	})
	created, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
		RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload,
		PayloadHash: [32]byte{2}, PayloadVersion: 1, MediaIDs: []uuid.UUID{mediaID},
	})
	if err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store, Sessions: stubPublicationSessionSelector{
			wantOwner: "did:plc:alice", sessionID: "owner-session",
		},
		NewCommands: recordingGuardedFactory(pds, nil),
		Objects:     objects, Now: func() time.Time { return now }, MaxMediaBytes: 1,
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, _ := NewWorker(WorkerOptions{
		Store: store, Processor: processor, Now: func() time.Time { return now },
	})
	if _, err := worker.ProcessBatch(ctx); err != nil {
		t.Fatal(err)
	}
	resource, err := store.Get(ctx, "did:plc:alice", created.ID)
	if err != nil {
		t.Fatal(err)
	}
	if resource.Status != StatusNeedsAttention || len(pds.uploadedBytes) != 0 {
		t.Fatalf("status=%s uploaded=%d, want needs_attention and no upload", resource.Status, len(pds.uploadedBytes))
	}
}

func TestManualPublicationPublishesImmediatelyAndRetainsDefiniteFailure(t *testing.T) {
	t.Run("success", func(t *testing.T) {
		store, now, created, payload := newManualPublicationFixture(t)
		pds := &recordingScheduledPDS{}
		processor, err := NewPublicationProcessor(PublicationProcessorOptions{
			Store: store,
			Sessions: stubPublicationSessionSelector{
				wantOwner: "did:plc:alice", sessionID: "owner-session",
			},
			NewCommands: recordingGuardedFactory(pds, nil),
			Objects:     newMemoryPrivateObjectStore(), Now: func() time.Time { return now },
		})
		if err != nil {
			t.Fatal(err)
		}
		service, _ := NewManualPublicationService(store, processor)
		outcome, err := service.PublishManual(context.Background(), UpdateParams{
			ID: created.ID, OwnerDID: "did:plc:alice", ScheduledAt: now,
			PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), Now: now,
		})
		if err != nil || outcome != ManualPublicationPublished {
			t.Fatalf("PublishManual = %s, %v", outcome, err)
		}
		if _, err := store.Get(context.Background(), "did:plc:alice", created.ID); !errors.Is(err, ErrScheduleNotFound) {
			t.Fatalf("published schedule remains: %v", err)
		}
	})

	t.Run("definite auth failure", func(t *testing.T) {
		store, now, created, payload := newManualPublicationFixture(t)
		processor, err := NewPublicationProcessor(PublicationProcessorOptions{
			Store: store,
			Sessions: stubPublicationSessionSelector{
				wantOwner: "did:plc:alice", err: auth.ErrNoUsableBackgroundSession,
			},
			NewCommands: recordingGuardedFactory(&recordingScheduledPDS{}, nil),
			Objects:     newMemoryPrivateObjectStore(), Now: func() time.Time { return now },
		})
		if err != nil {
			t.Fatal(err)
		}
		service, _ := NewManualPublicationService(store, processor)
		_, err = service.PublishManual(context.Background(), UpdateParams{
			ID: created.ID, OwnerDID: "did:plc:alice", ScheduledAt: now,
			PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), Now: now,
		})
		if !errors.Is(err, ErrManualPublicationFailed) {
			t.Fatalf("PublishManual error = %v", err)
		}
		resource, getErr := store.Get(context.Background(), "did:plc:alice", created.ID)
		if getErr != nil || resource.Status != StatusNeedsAttention {
			t.Fatalf("retained resource=%+v error=%v", resource, getErr)
		}
	})

	t.Run("ambiguous PDS write", func(t *testing.T) {
		store, now, created, payload := newManualPublicationFixture(t)
		pds := &recordingScheduledPDS{putErr: errors.New("connection reset")}
		processor, err := NewPublicationProcessor(PublicationProcessorOptions{
			Store: store,
			Sessions: stubPublicationSessionSelector{
				wantOwner: "did:plc:alice", sessionID: "owner-session",
			},
			NewCommands: recordingGuardedFactory(pds, nil),
			Objects:     newMemoryPrivateObjectStore(), Now: func() time.Time { return now },
		})
		if err != nil {
			t.Fatal(err)
		}
		service, _ := NewManualPublicationService(store, processor)
		outcome, err := service.PublishManual(context.Background(), UpdateParams{
			ID: created.ID, OwnerDID: "did:plc:alice", ScheduledAt: now,
			PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), Now: now,
		})
		if err != nil || outcome != ManualPublicationReconciling {
			t.Fatalf("PublishManual = %s, %v", outcome, err)
		}
		resource, getErr := store.Get(context.Background(), "did:plc:alice", created.ID)
		if getErr != nil || resource.Status != StatusPublishing {
			t.Fatalf("reconciling resource=%+v error=%v", resource, getErr)
		}
	})
}

func newManualPublicationFixture(
	t *testing.T,
) (*Store, time.Time, ScheduledPost, []byte) {
	t.Helper()
	store := NewStore(newScheduledPostStoreTestPool(t))
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	payload, _ := EncodePayload(Payload{Kind: PostKindStandard, Text: "post now"})
	created, err := store.Create(context.Background(), CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(),
		RequestHash: [32]byte{1}, ScheduledAt: now.Add(time.Hour),
		PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), PayloadVersion: 1,
	})
	if err != nil {
		t.Fatal(err)
	}
	return store, now, created, payload
}

type recordingScheduledPDS struct {
	putCalls            int
	rkey                string
	record              map[string]any
	uploadedBytes       []byte
	uploadCalls         int
	uploadErrAt         int
	putErr              error
	commitThenErr       bool
	getErrOnce          error
	onGet               func()
	onUpload            func()
	uploadedBlob        *auth.UploadedBlob
	panicBeforeUploadAt int
	panicBeforeGet      bool
	panicAfterPut       bool
	expectedOwners      []ownerlifecycle.ExpectedOwner
	putRequests         []pdseffects.PutRecordRequest
	uploadRequests      []pdseffects.UploadBlobRequest
}

func recordingGuardedFactory(
	pds *recordingScheduledPDS,
	factoryErr error,
) GuardedCommandCoordinatorFactory {
	return func(
		_ context.Context,
		owner syntax.DID,
		_ string,
	) (GuardedCommandCoordinator, error) {
		if factoryErr != nil {
			return nil, factoryErr
		}
		if pds == nil {
			return nil, ErrAuthUnavailable
		}
		return &recordingGuardedCoordinator{owner: owner, pds: pds}, nil
	}
}

type recordingGuardedCoordinator struct {
	owner syntax.DID
	pds   *recordingScheduledPDS
}

func (coordinator *recordingGuardedCoordinator) WithGuardedCommands(
	ctx context.Context,
	expected []ownerlifecycle.ExpectedOwner,
	operation GuardedCommandOperation,
) error {
	coordinator.pds.expectedOwners = append(
		[]ownerlifecycle.ExpectedOwner(nil), expected...,
	)
	effects := &recordingEffectExecutor{
		owner: coordinator.owner, expected: expected, pds: coordinator.pds,
	}
	return operation(ctx, effects, &recordingCommandExecutor{effects: effects})
}

type recordingCommandExecutor struct {
	effects *recordingEffectExecutor
}

type journaledRecordingGuardedCoordinator struct {
	executor *pdseffects.Executor
	append   *pdscommands.AppendCommandService
	client   auth.PDSClient
}

func journaledRecordingGuardedFactory(
	t *testing.T,
	pool *pgxpool.Pool,
	lifecycles *ownerlifecycle.Store,
	pds auth.PDSClient,
	now func() time.Time) GuardedCommandCoordinatorFactory {
	factory, _ := indexedRecordingGuardedFactory(t, pool, lifecycles, pds, now, nil)
	return factory
}
func indexedRecordingGuardedFactory(t *testing.T, pool *pgxpool.Pool, lifecycles *ownerlifecycle.Store, pds auth.PDSClient, now func() time.Time, writeIndex *ingestion.WriteIndex) (GuardedCommandCoordinatorFactory, PublicationCommandLookup) {
	t.Helper()
	commandStore, err := pdscommands.NewStore(pdscommands.StoreConfig{
		Pool: pool, Lifecycles: lifecycles, Now: now, Index: writeIndex,
	})
	if err != nil {
		t.Fatal(err)
	}
	appendService, err := pdscommands.NewAppendCommandService(pdscommands.AppendCommandServiceConfig{
		Store: commandStore, Lifecycles: lifecycles,
		NewBoundary: func(context.Context, syntax.DID, string) (auth.ActiveEffectPDSBoundary, error) {
			return &countingPublicationEffectBoundary{lifecycles: lifecycles, client: pds}, nil
		},
		NewRecordKey: func() (syntax.RecordKey, error) {
			return "unused", nil
		},
		Now: now,
	})
	if err != nil {
		t.Fatal(err)
	}
	return func(
		_ context.Context,
		owner syntax.DID,
		_ string,
	) (GuardedCommandCoordinator, error) {
		boundary := &countingPublicationEffectBoundary{
			lifecycles: lifecycles,
			client:     pds,
		}
		executor, err := pdseffects.NewExecutor(lifecycles, boundary, owner, time.Minute, now)
		if err != nil {
			return nil, err
		}
		return &journaledRecordingGuardedCoordinator{
			executor: executor, append: appendService, client: pds,
		}, nil
	}, appendService.LookupCommand
}

func (coordinator *journaledRecordingGuardedCoordinator) WithGuardedCommands(
	ctx context.Context,
	expected []ownerlifecycle.ExpectedOwner,
	operation GuardedCommandOperation,
) error {
	return coordinator.executor.WithGuardedEffects(
		ctx,
		expected,
		func(effectCtx context.Context, effects pdseffects.EffectExecutor) error {
			return coordinator.client.(auth.ActiveEffectPDSBoundary).WithActiveEffects(effectCtx, expected, func(commandCtx context.Context, client auth.PDSClient) error {
				commands, err := pdscommands.NewAlreadyFencedCommandExecutor(
					coordinator.append,
					client,
					expected,
				)
				if err != nil {
					return err
				}
				scoped, err := pdscommands.NewScopedAlreadyFencedCommandExecutor(commands)
				if err != nil {
					return err
				}
				defer scoped.CloseAndWait()
				return operation(commandCtx, effects, scoped)
			})
		},
	)
}

func (executor *recordingCommandExecutor) ExecuteAppend(
	ctx context.Context,
	request pdscommands.FencedAppendCommandRequest,
) (pdscommands.CommandResult, error) {
	record, err := request.Command.BuildRecord(time.Now().UTC())
	if err != nil {
		return pdscommands.CommandResult{}, err
	}
	var value map[string]any
	if err := json.Unmarshal(record, &value); err != nil {
		return pdscommands.CommandResult{}, err
	}
	result, err := executor.effects.PutRecord(ctx, pdseffects.PutRecordRequest{
		OperationID: request.Command.OperationKey.String(),
		MutationKey: request.Command.OperationKey.String(),
		Owner:       request.Command.Owner, OwnerGeneration: request.Command.OwnerGeneration,
		ExpectedOwners: executor.effects.expected,
		Collection:     request.Command.Collection, Rkey: request.SelectedRkey,
		Record: value,
	})
	if err != nil {
		if errors.Is(err, pdseffects.ErrOutcomeAmbiguous) {
			return pdscommands.CommandResult{
				TerminalResult:    pdscommands.TerminalResult{State: pdscommands.CommandAmbiguous},
				RetryAfterSeconds: 1, DiagnosticCause: err,
			}, nil
		}
		terminal := request.Command.Rejected(err)
		return pdscommands.CommandResult{TerminalResult: terminal, DiagnosticCause: err}, nil
	}
	terminal, err := request.Command.Accepted(pdscommands.AuthoritativeRecord{
		URI: result.URI, CID: result.CID, Record: record,
	})
	if err != nil {
		return pdscommands.CommandResult{}, err
	}
	return pdscommands.CommandResult{TerminalResult: terminal}, nil
}

type recordingEffectExecutor struct {
	owner    syntax.DID
	expected []ownerlifecycle.ExpectedOwner
	pds      *recordingScheduledPDS
}

func (executor *recordingEffectExecutor) ResolveExpectedOwners(
	context.Context,
	int64,
	[]syntax.DID,
) ([]ownerlifecycle.ExpectedOwner, error) {
	return append([]ownerlifecycle.ExpectedOwner(nil), executor.expected...), nil
}

func (executor *recordingEffectExecutor) ReadRecord(
	ctx context.Context,
	request pdseffects.ReadRecordRequest,
	out any,
) (syntax.CID, error) {
	cid, err := executor.pds.GetRecord(
		ctx,
		request.Owner,
		request.Collection.String(),
		request.Rkey.String(),
		out,
	)
	return syntax.CID(cid), err
}

func (executor *recordingEffectExecutor) PutRecord(
	ctx context.Context,
	request pdseffects.PutRecordRequest,
) (pdseffects.RecordResult, error) {
	executor.pds.putRequests = append(executor.pds.putRequests, request)
	uri := syntax.ATURI(
		"at://" + request.Owner.String() + "/" + request.Collection.String() + "/" + request.Rkey.String(),
	)
	var existing map[string]any
	cid, err := executor.pds.GetRecord(
		ctx,
		request.Owner,
		request.Collection.String(),
		request.Rkey.String(),
		&existing,
	)
	if err == nil {
		actual, _ := json.Marshal(existing)
		expected, _ := json.Marshal(request.Record)
		if !bytes.Equal(actual, expected) {
			return pdseffects.RecordResult{}, &pdseffects.ConflictError{
				OperationID: request.OperationID,
			}
		}
		return pdseffects.RecordResult{URI: uri, CID: syntax.CID(cid)}, nil
	}
	if !errors.Is(err, auth.ErrRecordNotFound) {
		return pdseffects.RecordResult{}, &pdseffects.OutcomeAmbiguousError{
			OperationID: request.OperationID, Cause: err,
		}
	}
	if err := executor.pds.PutRecord(
		ctx,
		request.Owner,
		request.Collection.String(),
		request.Rkey.String(),
		request.Record,
	); err != nil {
		return pdseffects.RecordResult{}, &pdseffects.OutcomeAmbiguousError{
			OperationID: request.OperationID, Cause: err,
		}
	}
	cid, err = executor.pds.GetRecord(
		ctx,
		request.Owner,
		request.Collection.String(),
		request.Rkey.String(),
		&existing,
	)
	if err != nil {
		return pdseffects.RecordResult{}, &pdseffects.OutcomeAmbiguousError{
			OperationID: request.OperationID, Cause: err,
		}
	}
	return pdseffects.RecordResult{URI: uri, CID: syntax.CID(cid)}, nil
}

func (*recordingEffectExecutor) DeleteRecord(
	context.Context,
	pdseffects.DeleteRecordRequest,
) (pdseffects.RecordResult, error) {
	return pdseffects.RecordResult{}, errors.New("unexpected durable DeleteRecord")
}

func (executor *recordingEffectExecutor) UploadBlob(
	ctx context.Context,
	request pdseffects.UploadBlobRequest,
) (*auth.UploadedBlob, error) {
	executor.pds.uploadRequests = append(executor.pds.uploadRequests, request)
	uploaded, err := executor.pds.UploadBlob(ctx, request.MIME, request.Bytes)
	if err != nil {
		return nil, &pdseffects.OutcomeAmbiguousError{
			OperationID: request.OperationID, Cause: err,
		}
	}
	return uploaded, nil
}

func (p *recordingScheduledPDS) WithActiveEffects(
	ctx context.Context,
	expected []ownerlifecycle.ExpectedOwner,
	operation auth.ActiveEffectPDSOperation,
) error {
	p.expectedOwners = append([]ownerlifecycle.ExpectedOwner(nil), expected...)
	return operation(ctx, p)
}

func (p *recordingScheduledPDS) GetRecord(_ context.Context, repo syntax.DID, collection, rkey string, out any) (string, error) {
	if p.onGet != nil {
		p.onGet()
	}
	if p.panicBeforeGet {
		p.panicBeforeGet = false
		panic("synthetic worker stop before PDS record lookup")
	}
	if p.getErrOnce != nil {
		err := p.getErrOnce
		p.getErrOnce = nil
		return "", err
	}
	if p.record == nil || rkey != p.rkey {
		return "", auth.ErrRecordNotFound
	}
	encoded, _ := json.Marshal(p.record)
	_ = json.Unmarshal(encoded, out)
	return "bafyreischeduled", nil
}
func (p *recordingScheduledPDS) PutRecord(_ context.Context, _ syntax.DID, _ string, rkey string, record any) error {
	p.putCalls++
	if p.putErr != nil && !p.commitThenErr {
		return p.putErr
	}
	p.rkey = rkey
	encoded, _ := json.Marshal(record)
	if err := json.Unmarshal(encoded, &p.record); err != nil {
		return err
	}
	if p.panicAfterPut {
		p.panicAfterPut = false
		panic("synthetic worker stop after committed PDS record")
	}
	if p.putErr != nil {
		return p.putErr
	}
	return nil
}
func (*recordingScheduledPDS) CreateRecord(context.Context, syntax.DID, string, any) (syntax.ATURI, syntax.CID, error) {
	return "", "", errors.New("unexpected CreateRecord")
}
func (*recordingScheduledPDS) DeleteRecord(context.Context, syntax.DID, string, string) error {
	return errors.New("unexpected DeleteRecord")
}
func (p *recordingScheduledPDS) LatestCommit(context.Context, syntax.DID) (syntax.CID, error) {
	return "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m", nil
}
func (p *recordingScheduledPDS) ListRecords(
	context.Context,
	syntax.DID,
	string,
	string,
	int,
) ([]auth.PDSRecord, string, error) {
	if p.record == nil {
		return nil, "", nil
	}
	return []auth.PDSRecord{{
		URI: syntax.ATURI("at://did:plc:alice/" + PostCollection + "/" + p.rkey),
		CID: "bafyreischeduled", Value: p.record,
	}}, "", nil
}
func (p *recordingScheduledPDS) ApplyWrites(
	ctx context.Context,
	repo syntax.DID,
	_ syntax.CID,
	writes []auth.RepositoryWrite,
) error {
	for _, write := range writes {
		if write.Action != "create" {
			return errors.New("unexpected repository write action")
		}
		if err := p.PutRecord(
			ctx, repo, write.Collection.String(), write.RKey.String(), write.Record,
		); err != nil {
			return err
		}
	}
	return nil
}
func (*recordingScheduledPDS) DeleteRecordWithRepositorySwap(
	context.Context,
	syntax.DID,
	syntax.NSID,
	syntax.RecordKey,
	syntax.CID,
	syntax.CID,
) error {
	return errors.New("unexpected repository delete")
}
func (p *recordingScheduledPDS) UploadBlob(_ context.Context, contentType string, body []byte) (*auth.UploadedBlob, error) {
	if p.panicBeforeUploadAt > 0 && p.uploadCalls+1 == p.panicBeforeUploadAt {
		p.panicBeforeUploadAt = 0
		panic("synthetic worker stop before PDS blob upload")
	}
	p.uploadCalls++
	p.uploadedBytes = append([]byte(nil), body...)
	if p.onUpload != nil {
		p.onUpload()
	}
	if p.uploadErrAt > 0 && p.uploadCalls == p.uploadErrAt {
		return nil, errors.New("synthetic PDS blob upload failure")
	}
	if p.uploadedBlob != nil {
		return p.uploadedBlob, nil
	}
	digest, err := multihash.Sum(body, multihash.SHA2_256, -1)
	if err != nil {
		return nil, err
	}
	blobCID := cid.NewCidV1(cid.Raw, digest).String()
	return &auth.UploadedBlob{
		Raw: map[string]any{
			"$type": "blob", "ref": map[string]any{"$link": blobCID},
			"mimeType": contentType, "size": len(body),
		},
		CID: blobCID, MIME: contentType, Size: int64(len(body)),
	}, nil
}

type diagnosticSnapshotFailureStore struct {
	publicationProcessorStoreFake
	cause error
}

func (s diagnosticSnapshotFailureStore) publicationSnapshot(context.Context, PublishingClaim) (publicationSnapshot, error) {
	return publicationSnapshot{}, s.cause
}

func TestIT007ScheduledSnapshotFailureRetainsReturnedCause(t *testing.T) {
	cause := &pgconn.PgError{Code: "08006", Detail: "PRIVATE_SNAPSHOT"}
	var local bytes.Buffer
	observer := observability.New(observability.Config{Logger: slog.New(slog.NewJSONHandler(&local, nil))})
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{Store: diagnosticSnapshotFailureStore{cause: cause}, Sessions: stubPublicationSessionSelector{}, NewCommands: recordingGuardedFactory(&recordingScheduledPDS{}, nil), Objects: newMemoryPrivateObjectStore(), Observer: observer, Now: time.Now})
	if err != nil {
		t.Fatal(err)
	}
	item := WorkItem{ID: uuid.New(), OwnerDID: syntax.DID("did:plc:owner"), OwnerGeneration: 1, LeaseToken: uuid.New()}
	if err := processor.Process(context.Background(), item); !errors.Is(err, cause) {
		t.Fatalf("lost return cause %v", err)
	}
	for _, selected := range []string{"08006", "did:plc:owner", item.ID.String(), "snapshot"} {
		if !strings.Contains(local.String(), selected) {
			t.Errorf("missing %s in %s", selected, local.String())
		}
	}
	if strings.Contains(local.String(), "PRIVATE_SNAPSHOT") || strings.Contains(local.String(), item.LeaseToken.String()) {
		t.Error("private data leaked")
	}
	if os.Getenv("CRAFTSKY_DIAGNOSTIC_EVIDENCE") == "1" {
		t.Logf("private scheduled snapshot local diagnostics:\n%s", local.String())
	}
}

type diagnosticFinalizationFailureStore struct {
	*Store
	cause error
}

func (s diagnosticFinalizationFailureStore) FinalizePublication(context.Context, FinalizePublicationParams) (FinalizePublicationResult, error) {
	return FinalizePublicationResult{}, s.cause
}
func TestIT007ScheduledFinalizationFailureRetainsStageAndCause(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	ctx := context.Background()
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	payload, _ := EncodePayload(Payload{Kind: PostKindStandard, Text: "PRIVATE_SCHEDULE_PAYLOAD"})
	created, err := store.Create(ctx, CreateParams{ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(), RequestHash: [32]byte{1}, ScheduledAt: now, PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), PayloadVersion: 1})
	if err != nil {
		t.Fatal(err)
	}
	cause := &pgconn.PgError{Code: "08006", Message: "PRIVATE_FINALIZATION_DETAIL"}
	var local bytes.Buffer
	observer := observability.New(observability.Config{Logger: slog.New(slog.NewJSONHandler(&local, nil))})
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{Store: diagnosticFinalizationFailureStore{Store: store, cause: cause}, Sessions: stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "PRIVATE_SESSION"}, NewCommands: recordingGuardedFactory(&recordingScheduledPDS{}, nil), Objects: newMemoryPrivateObjectStore(), Observer: observer, Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	worker, err := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: func() time.Time { return now }, BatchSize: 1})
	if err != nil {
		t.Fatal(err)
	}
	_, err = worker.ProcessBatch(ctx)
	if !errors.Is(err, cause) {
		t.Fatalf("lost cause: %v", err)
	}
	for _, value := range []string{"08006", "finalization", "did:plc:alice", created.ID.String()} {
		if !strings.Contains(local.String(), value) {
			t.Fatalf("missing %s in %s", value, local.String())
		}
	}
	for _, value := range []string{"PRIVATE_SCHEDULE_PAYLOAD", "PRIVATE_FINALIZATION_DETAIL", "PRIVATE_SESSION"} {
		if strings.Contains(local.String(), value) {
			t.Fatalf("private context: %s", local.String())
		}
	}
}

func TestPublicationRecordDefaultsUntaggedScheduleToEnglish(t *testing.T) {
	record, err := publicationRecord(Payload{Kind: PostKindStandard, Text: "legacy"}, nil, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	if tags, ok := record["langs"].([]string); !ok || len(tags) != 1 || tags[0] != "en" {
		t.Fatalf("langs = %v", record["langs"])
	}
}
