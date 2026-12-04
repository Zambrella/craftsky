package scheduledposts

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/notifications"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/recordjson"
	"social.craftsky/appview/internal/tap"
	"social.craftsky/appview/internal/testdb"
	"social.craftsky/appview/internal/testlog"
)

func TestScheduledPublicationRecoversTheSameFrozenRecordAcrossCrashBoundaries(t *testing.T) {
	t.Run("before any PDS media upload", func(t *testing.T) {
		fixture := newPublicationRecoveryFixture(t, 1, true)
		fixture.pds.panicBeforeUploadAt = 1

		stopped := fixture.stop(t)
		if fixture.pds.uploadCalls != 0 || fixture.pds.putCalls != 0 {
			t.Fatalf("uploads=%d puts=%d, want zero before the stopped upload boundary", fixture.pds.uploadCalls, fixture.pds.putCalls)
		}
		frozen := fixture.frozenRecord(t)
		if len(frozen) == 0 {
			t.Fatal("record was not frozen before the stopped-upload boundary")
		}
		fixture.recover(t, stopped, frozen)
		fixture.assertFinalizedWithRecord(t, frozen)
	})

	t.Run("after a partial PDS media upload", func(t *testing.T) {
		fixture := newPublicationRecoveryFixture(t, 2, true)
		fixture.pds.panicBeforeUploadAt = 2

		stopped := fixture.stop(t)
		if fixture.pds.uploadCalls != 1 || fixture.pds.putCalls != 0 {
			t.Fatalf("uploads=%d puts=%d, want partial upload and no record", fixture.pds.uploadCalls, fixture.pds.putCalls)
		}
		frozen := fixture.frozenRecord(t)
		fixture.recover(t, stopped, frozen)
		fixture.assertFinalizedWithRecord(t, frozen)
	})

	t.Run("after media but before the record write", func(t *testing.T) {
		for _, variant := range []struct {
			name              string
			mediaCount        int
			externalThumbnail bool
		}{{"metadata only", 0, false}, {"external thumbnail", 1, true}} {
			t.Run(variant.name, func(t *testing.T) {
				fixture := newPublicationRecoveryFixture(t, variant.mediaCount, variant.externalThumbnail)
				fixture.pds.panicBeforeGet = true

				stopped := fixture.stop(t)
				if fixture.pds.uploadCalls != variant.mediaCount || fixture.pds.putCalls != 0 {
					t.Fatalf("uploads=%d puts=%d, want media complete before interrupted lookup", fixture.pds.uploadCalls, fixture.pds.putCalls)
				}
				frozen := fixture.frozenRecord(t)
				fixture.recover(t, stopped, frozen)
				fixture.assertFinalizedWithRecord(t, frozen)
			})
		}
	})

	t.Run("after PDS record success before local completion", func(t *testing.T) {
		for _, variant := range []struct {
			name              string
			mediaCount        int
			externalThumbnail bool
		}{{"metadata only", 0, false}, {"external thumbnail", 1, true}} {
			t.Run(variant.name, func(t *testing.T) {
				fixture := newPublicationRecoveryFixture(t, variant.mediaCount, variant.externalThumbnail)
				fixture.pds.panicAfterPut = true

				stopped := fixture.stop(t)
				if fixture.pds.putCalls != 1 || fixture.pds.record == nil {
					t.Fatalf("puts=%d record=%#v, want record committed before worker stop", fixture.pds.putCalls, fixture.pds.record)
				}
				frozen := fixture.frozenRecord(t)
				fixture.recover(t, stopped, frozen)
				if fixture.pds.putCalls != 1 {
					t.Fatalf("record writes=%d, want recovery to reconcile without a second write", fixture.pds.putCalls)
				}
				fixture.assertFinalizedWithRecord(t, frozen)
			})
		}
	})
}

func TestIT010ScheduledFinalPublicationRecoversThroughCommandJournal(t *testing.T) {
	fixture := newPublicationRecoveryFixtureWithPool(
		t,
		testdb.WithMigratedSchema(t),
		0,
		false,
		true,
		nil,
	)
	fixture.pds.panicAfterPut = true

	stopped := fixture.stop(t)
	if fixture.pds.putCalls != 1 || fixture.pds.record == nil {
		t.Fatalf("puts=%d record=%#v, want committed record before restart", fixture.pds.putCalls, fixture.pds.record)
	}
	var commandID uuid.UUID
	var state, selectedURI, selectedRkey string
	if err := fixture.store.pool.QueryRow(context.Background(), `
		SELECT id,state,selected_uri,selected_rkey
		FROM pds_commands
		WHERE owner_did=$1 AND owner_generation=$2
		  AND operation_kind='scheduled_post_publish'
	`, fixture.owner, stopped.OwnerGeneration).Scan(
		&commandID, &state, &selectedURI, &selectedRkey,
	); err != nil {
		t.Fatalf("read stopped scheduled publication command: %v", err)
	}
	if commandID == uuid.Nil || state != "dispatching" ||
		selectedRkey != stopped.Rkey.String() ||
		selectedURI != "at://"+fixture.owner.String()+"/"+PostCollection+"/"+stopped.Rkey.String() {
		t.Fatalf(
			"stopped command id=%s state=%q uri=%q rkey=%q, want frozen publication identity",
			commandID, state, selectedURI, selectedRkey,
		)
	}

	frozen := fixture.frozenRecord(t)
	fixture.recover(t, stopped, frozen)
	if fixture.pds.putCalls != 1 {
		t.Fatalf("record writes=%d, want command reconciliation without redispatch", fixture.pds.putCalls)
	}
	if err := fixture.store.pool.QueryRow(context.Background(), `
		SELECT state FROM pds_commands WHERE id=$1
	`, commandID).Scan(&state); err != nil {
		t.Fatalf("read recovered scheduled publication command: %v", err)
	}
	if state != "accepted" {
		t.Fatalf("recovered command state=%q, want accepted", state)
	}
	var legacyRecordEffects int
	if err := fixture.store.pool.QueryRow(context.Background(), `
		SELECT count(*) FROM owner_effect_attempts
		WHERE operation_id=$1 AND effect_kind='pds_record'
	`, scheduledRecordEffectIdentity(stopped)).Scan(&legacyRecordEffects); err != nil {
		t.Fatalf("count legacy scheduled record effects: %v", err)
	}
	if legacyRecordEffects != 0 {
		t.Fatalf("legacy scheduled record effects=%d, want zero", legacyRecordEffects)
	}
	fixture.assertFinalizedWithRecord(t, frozen)
}

func TestIT010ScheduledFinalPublicationReconcilesLostResponseAfterPlusExpires(t *testing.T) {
	fixture := newPublicationRecoveryFixtureWithPool(
		t,
		testdb.WithMigratedSchema(t),
		0,
		false,
		true,
		nil,
	)
	frozen := reconcileScheduledPublicationLostResponse(t, fixture, func(retryAt time.Time) time.Time {
		processor := fixture.worker.processor.(*PublicationProcessor)
		processor.checkPlusAccess = func(context.Context, syntax.DID) (bool, error) {
			return false, nil
		}
		processor.withPlusAccess = func(context.Context, syntax.DID, func(context.Context) error) error {
			return ErrSubscriptionRequired
		}
		unpublished, err := fixture.store.Get(t.Context(), fixture.owner, fixture.id)
		if err != nil {
			t.Fatal(err)
		}
		update := UpdateParams{ID: fixture.id, OwnerDID: fixture.owner, Now: retryAt,
			ScheduledAt: retryAt.Add(time.Hour), PayloadBytes: unpublished.PayloadBytes,
			PayloadHash: sha256.Sum256(unpublished.PayloadBytes)}
		if _, err := fixture.store.Update(t.Context(), update); !errors.Is(err, ErrMutationLocked) {
			t.Fatalf("updating an ambiguous publication returned %v", err)
		}
		if _, err := fixture.store.PrepareManualPublication(t.Context(), update); !errors.Is(err, ErrMutationLocked) {
			t.Fatalf("manually republishing an ambiguous publication returned %v", err)
		}
		if err := fixture.store.Delete(t.Context(), fixture.owner, fixture.id, retryAt); !errors.Is(err, ErrMutationLocked) {
			t.Fatalf("deleting an ambiguous publication returned %v", err)
		}
		// Older workers could classify the unresolved command as terminal.
		if _, err := fixture.store.pool.Exec(t.Context(), `
			UPDATE scheduled_posts
			SET status='needs_attention', needs_attention_at=$2, needs_attention_expires_at=$2
			WHERE id=$1
		`, fixture.id, retryAt); err != nil {
			t.Fatal(err)
		}
		recoveryAt := fixture.now.Add(31 * time.Minute)
		if err := fixture.store.SweepExpiredLifecycle(t.Context(), recoveryAt); err != nil {
			t.Fatal(err)
		}
		fixture.pds.getErrOnce = errors.New("synthetic read timeout during reconciliation")
		*fixture.clock = recoveryAt
		processed, err := fixture.worker.ProcessBatch(t.Context())
		if err != nil || processed != 1 || fixture.status(t) != StatusPublishing {
			t.Fatalf("reconciliation should retain its final lease: processed=%d status=%s err=%v",
				processed, fixture.status(t), err)
		}
		return recoveryAt.Add(DefaultPublicationLeaseDuration)
	})
	fixture.assertFinalizedWithRecord(t, frozen)
}

func TestScheduledPublicationFinalizesAcceptedJournalWithoutAPDSSession(t *testing.T) {
	fixture := newPublicationRecoveryFixtureWithPool(t, testdb.WithMigratedSchema(t), 0, false, true, nil)
	processor := fixture.worker.processor.(*PublicationProcessor)
	cause := errors.New("synthetic local finalization failure")
	processor.store = diagnosticFinalizationFailureStore{Store: fixture.store, cause: cause}
	if _, err := fixture.worker.ProcessBatch(t.Context()); !errors.Is(err, cause) {
		t.Fatalf("first publication returned %v, want local finalization failure", err)
	}
	frozen := fixture.frozenRecord(t)
	processor.store = fixture.store
	processor.sessions = stubPublicationSessionSelector{
		wantOwner: fixture.owner, err: ErrAuthUnavailable,
	}
	*fixture.clock = fixture.now.Add(DefaultPublicationLeaseDuration)
	processed, err := fixture.worker.ProcessBatch(t.Context())
	if err != nil || processed != 1 {
		t.Fatalf("recovery worker processed=%d error=%v", processed, err)
	}
	if fixture.pds.putCalls != 1 {
		t.Fatalf("record writes=%d, want accepted receipt replay without redispatch", fixture.pds.putCalls)
	}
	fixture.assertFinalizedWithRecord(t, frozen)
}

// IT-004 proves that the worker and source projection retain the revised project
// shape after an ambiguous append has reconciled to the single committed post.
func TestScheduledProjectRetryPreservesPublishedProjection(t *testing.T) {
	for _, tc := range []struct{ craft, project string }{
		{"knitting", `{"common":{"craftType":"social.craftsky.feed.defs#knitting","tags":["one","two","three","four","five","six","seven","eight","nine"],"patterns":[{"name":"Cuffs","url":"https://patterns.example/cuffs"},{"name":"Collar #lace","nameFacets":[{"index":{"byteStart":7,"byteEnd":12},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"lace"}]}],"designer":"Woven Studio"}]},"details":{"$type":"social.craftsky.project.knitting#details","needleSizesMm":["4.0mm","4.5mm"],"techniques":[{"technique":"colourwork","subtypes":[{"subtype":"intarsia"},{"subtype":"stranded"}]}]}}`},
		{"macrame", `{"common":{"craftType":"social.craftsky.feed.defs#macrame"},"details":{"$type":"social.craftsky.project.macrame#details","projectType":"social.craftsky.project.macrame#plantHanger","projectSubtype":"Window herb sling","cords":[{"material":"Cotton","construction":"threePly","diameterMm":"4.0"},{"material":"Jute","construction":"singleTwist","diameterMm":"2.5"}]}}`},
	} {
		t.Run(tc.craft, func(t *testing.T) {
			pool := testdb.WithMigratedSchema(t)
			// Freeze canonical JSON so the fixture can check wire equality after
			// its PDS double re-encodes the published object.
			parsed, err := recordjson.Parse([]byte(tc.project))
			if err != nil {
				t.Fatal(err)
			}
			project, err := json.Marshal(parsed)
			if err != nil {
				t.Fatal(err)
			}
			fixture := newPublicationRecoveryFixtureWithPool(t, pool, 0, false, true, project)
			resource, err := fixture.store.Get(t.Context(), fixture.owner, fixture.id)
			if err != nil {
				t.Fatal(err)
			}
			payload, err := DecodePayload(resource.PayloadBytes)
			if err != nil {
				t.Fatal(err)
			}
			assertScheduledProjectValue(t, "reopened schedule", payload.Project, project)
			frozen := reconcileScheduledPublicationLostResponse(t, fixture, nil)
			fixture.assertSingleFinalizedRecord(t, frozen)
			published, err := json.Marshal(fixture.pds.record)
			if err != nil {
				t.Fatal(err)
			}
			var record struct{ Project json.RawMessage }
			if err := json.Unmarshal(published, &record); err != nil {
				t.Fatal(err)
			}
			assertScheduledProjectValue(t, "PDS record", record.Project, project)
			rkey, err := syntax.ParseRecordKey(fixture.pds.rkey)
			if err != nil {
				t.Fatal(err)
			}
			event := tap.Event{
				DID: fixture.owner, Rkey: rkey, Collection: "social.craftsky.feed.post", Action: "create",
				URI: syntax.ATURI("at://" + fixture.owner.String() + "/social.craftsky.feed.post/" + rkey.String()),
				CID: "bafyreischeduled", Rev: "3aaaaaaaaaaa2", Record: published,
			}
			postIndex := index.NewCraftskyPost(pool, testlog.Discard(), notifications.NewService())
			if err := postIndex.Handle(t.Context(), event); err != nil {
				t.Fatal(err)
			}
			var projected json.RawMessage
			if err := pool.QueryRow(t.Context(), `SELECT raw_project FROM craftsky_project_posts WHERE uri=$1`, event.URI).Scan(&projected); err != nil {
				t.Fatal(err)
			}
			assertScheduledProjectValue(t, "indexed project", projected, project)
			if tc.craft == "knitting" {
				var tags []string
				if err := pool.QueryRow(t.Context(), `SELECT tags FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&tags); err != nil {
					t.Fatal(err)
				}
				if len(tags) != 10 || !slices.Contains(tags, "lace") {
					t.Fatalf("indexed tags = %v, want nine project tags and the later pattern tag", tags)
				}
			}
		})
	}
}

func assertScheduledProjectValue(t *testing.T, boundary string, actual, expected json.RawMessage) {
	t.Helper()
	want, err := recordjson.Parse(expected)
	if err != nil {
		t.Fatal(err)
	}
	got, err := recordjson.Parse(actual)
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("%s project = %s, want %s: %v", boundary, actual, expected, err)
	}
}

func reconcileScheduledPublicationLostResponse(t *testing.T, fixture *publicationRecoveryFixture, beforeRetry func(time.Time) time.Time) []byte {
	t.Helper()
	fixture.pds.commitThenErr = true
	fixture.pds.putErr = errors.New("synthetic lost create response")

	processed, err := fixture.worker.ProcessBatch(context.Background())
	if err != nil || processed != 1 {
		t.Fatalf("lost-response worker processed=%d error=%v", processed, err)
	}
	if fixture.pds.putCalls != 1 || fixture.status(t) != StatusRetrying {
		t.Fatalf("writes=%d status=%s, want one committed write and retrying schedule", fixture.pds.putCalls, fixture.status(t))
	}
	var commandID uuid.UUID
	var commandState string
	if err := fixture.store.pool.QueryRow(context.Background(), `
		SELECT id,state FROM pds_commands
		WHERE owner_did=$1 AND operation_kind='scheduled_post_publish'
	`, fixture.owner).Scan(&commandID, &commandState); err != nil {
		t.Fatal(err)
	}
	if commandState != "ambiguous" {
		t.Fatalf("lost-response command state=%q, want ambiguous", commandState)
	}
	frozen := fixture.frozenRecord(t)
	var nextAttempt time.Time
	if err := fixture.store.pool.QueryRow(context.Background(), `
		SELECT next_attempt_at FROM scheduled_posts WHERE owner_did=$1 AND id=$2
	`, fixture.owner, fixture.id).Scan(&nextAttempt); err != nil {
		t.Fatal(err)
	}
	fixture.pds.putErr = nil
	fixture.pds.commitThenErr = false
	if beforeRetry != nil {
		nextAttempt = beforeRetry(nextAttempt)
	}
	*fixture.clock = nextAttempt
	processed, err = fixture.worker.ProcessBatch(context.Background())
	if err != nil || processed != 1 {
		t.Fatalf("recovery worker processed=%d error=%v", processed, err)
	}
	if fixture.pds.putCalls != 1 {
		t.Fatalf("record writes=%d, want reconciliation without redispatch", fixture.pds.putCalls)
	}
	if err := fixture.store.pool.QueryRow(context.Background(), `
		SELECT state FROM pds_commands WHERE id=$1
	`, commandID).Scan(&commandState); err != nil {
		t.Fatal(err)
	}
	if commandState != "accepted" {
		t.Fatalf("recovered command state=%q, want accepted", commandState)
	}
	return frozen
}

type publicationRecoveryFixture struct {
	store             *Store
	objects           *memoryPrivateObjectStore
	pds               *recordingScheduledPDS
	owner             syntax.DID
	id                uuid.UUID
	now               time.Time
	clock             *time.Time
	media             []PrivateMedia
	bodies            [][]byte
	worker            *Worker
	externalThumbnail bool
}

func newPublicationRecoveryFixture(t *testing.T, mediaCount int, externalThumbnail bool) *publicationRecoveryFixture {
	t.Helper()
	return newPublicationRecoveryFixtureWithPool(
		t,
		newScheduledPostStoreTestPool(t),
		mediaCount,
		externalThumbnail,
		false,
		nil,
	)
}

func newPublicationRecoveryFixtureWithPool(
	t *testing.T,
	pool *pgxpool.Pool,
	mediaCount int,
	externalThumbnail bool,
	journaled bool,
	project json.RawMessage,
) *publicationRecoveryFixture {
	t.Helper()
	store := NewStore(pool)
	objects := newMemoryPrivateObjectStore()
	mediaService, _ := newScheduledTestMediaService(t, store, objects)
	owner := syntax.DID("did:plc:alice")
	now := time.Date(2026, 8, 2, 12, 0, 0, 0, time.UTC)
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO owner_lifecycles(
			owner_did,state,generation,auth_epoch,transition_reason,
			transitioned_at,created_at,updated_at
		) VALUES($1,'active',1,1,'test',$2,$2,$2)
		ON CONFLICT(owner_did) DO NOTHING
	`, owner, now); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO craftsky_profiles(did,record_cid,created_at)
		VALUES($1,'bafyreiaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',$2)
		ON CONFLICT(did) DO NOTHING
	`, owner, now); err != nil {
		t.Fatal(err)
	}
	current := now
	media := make([]PrivateMedia, 0, mediaCount)
	bodies := make([][]byte, 0, mediaCount)
	payloadMedia := make([]PayloadMedia, 0, mediaCount)
	mediaIDs := make([]uuid.UUID, 0, mediaCount)
	thumbMediaID := ""
	for index := range mediaCount {
		id := uuid.New()
		body := []byte{byte(index + 1), 'p', 'r', 'i', 'v', 'a', 't', 'e'}
		staged, err := mediaService.Put(context.Background(), PutPrivateMediaParams{
			ID: id, OwnerDID: owner, OwnerGeneration: 1,
			MIMEType: "image/jpeg", Bytes: body, Now: now,
		})
		if err != nil {
			t.Fatal(err)
		}
		media = append(media, staged)
		bodies = append(bodies, body)
		if externalThumbnail && index == mediaCount-1 {
			thumbMediaID = id.String()
		} else {
			payloadMedia = append(payloadMedia, PayloadMedia{ID: id.String(), Alt: "private"})
		}
		mediaIDs = append(mediaIDs, id)
	}
	contents := Payload{
		Kind: PostKindStandard, Text: "recover exactly once", Media: payloadMedia,
		External: &PayloadExternal{
			SourceURI: "https://source.example/recovery", URI: "https://final.example/recovery",
			Title: "Frozen recovery", Description: "Never refetched", ThumbMediaID: thumbMediaID,
		},
	}
	if project != nil {
		contents.Kind = PostKindProject
		contents.Project = project
		contents.External = nil
	}
	payload, err := EncodePayload(contents)
	if err != nil {
		t.Fatal(err)
	}
	id := uuid.New()
	if _, err := store.Create(context.Background(), CreateParams{
		ID: id, OwnerDID: owner, OperationID: uuid.New(), RequestHash: [32]byte{1},
		ScheduledAt: now, PayloadBytes: payload, PayloadHash: sha256.Sum256(payload),
		PayloadVersion: 1, MediaIDs: mediaIDs,
	}); err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	newCommands := recordingGuardedFactory(pds, nil)
	if journaled {
		lifecycles, err := ownerlifecycle.NewStore(
			pool,
			newScheduledTestOwnerFencer(t, pool),
			func() time.Time { return current },
		)
		if err != nil {
			t.Fatal(err)
		}
		newCommands = journaledRecordingGuardedFactory(
			t, pool, lifecycles, pds, func() time.Time { return current },
		)
	}
	processor, err := NewPublicationProcessor(PublicationProcessorOptions{
		Store: store,
		Sessions: stubPublicationSessionSelector{
			wantOwner: owner, sessionID: "owner-session",
		},
		NewCommands: newCommands,
		Objects:     objects,
		Now:         func() time.Time { return current },
	})
	if err != nil {
		t.Fatal(err)
	}
	worker, err := NewWorker(WorkerOptions{
		Store: store, Processor: processor, Now: func() time.Time { return current },
	})
	if err != nil {
		t.Fatal(err)
	}
	return &publicationRecoveryFixture{
		store: store, objects: objects, pds: pds, owner: owner, id: id,
		now: now, clock: &current, media: media, bodies: bodies, worker: worker,
		externalThumbnail: externalThumbnail,
	}
}

func (f *publicationRecoveryFixture) frozenRecord(t *testing.T) []byte {
	t.Helper()
	var frozen []byte
	if err := f.store.pool.QueryRow(context.Background(), `
		SELECT publication_record_bytes
		FROM scheduled_posts
		WHERE owner_did=$1 AND id=$2
	`, f.owner, f.id).Scan(&frozen); err != nil {
		t.Fatalf("read frozen publication: %v", err)
	}
	return frozen
}

func (f *publicationRecoveryFixture) stop(t *testing.T) PublishingClaim {
	t.Helper()
	stopped := false
	func() {
		defer func() {
			if recover() != nil {
				stopped = true
			}
		}()
		_, _ = f.worker.ProcessBatch(context.Background())
	}()
	if !stopped {
		t.Fatal("publication worker did not stop at the injected crash boundary")
	}
	if status := f.status(t); status != StatusPublishing {
		t.Fatalf("status after stopped worker = %s, want %s until lease recovery", status, StatusPublishing)
	}
	var claim PublishingClaim
	var rkey string
	if err := f.store.pool.QueryRow(context.Background(), `
		SELECT id, owner_did, owner_generation, lease_token, payload_version,
		       publication_rkey, publication_created_at
		FROM scheduled_posts
		WHERE owner_did=$1 AND id=$2
	`, f.owner, f.id).Scan(
		&claim.ID, &claim.OwnerDID, &claim.OwnerGeneration,
		&claim.LeaseToken, &claim.PayloadVersion,
		&rkey, &claim.CreatedAt,
	); err != nil {
		t.Fatalf("read stopped publication claim: %v", err)
	}
	parsed, err := syntax.ParseRecordKey(rkey)
	if err != nil {
		t.Fatalf("parse stopped publication rkey: %v", err)
	}
	claim.Rkey = parsed
	return claim
}

func (f *publicationRecoveryFixture) recover(
	t *testing.T,
	stopped PublishingClaim,
	frozen []byte,
) {
	t.Helper()
	*f.clock = f.now.Add(DefaultPublicationLeaseDuration)
	claims, err := f.store.ClaimDue(
		context.Background(),
		1,
		*f.clock,
		DefaultPublicationLeaseDuration,
	)
	if err != nil || len(claims) != 1 {
		t.Fatalf("recover expired publication claim=%#v error=%v", claims, err)
	}
	recovered := claims[0]
	if recovered.ID != stopped.ID || recovered.Rkey != stopped.Rkey ||
		!recovered.CreatedAt.Equal(stopped.CreatedAt) ||
		recovered.PayloadVersion != stopped.PayloadVersion ||
		recovered.LeaseToken == stopped.LeaseToken {
		t.Fatalf("recovery changed frozen identity or reused lease: stopped=%#v recovered=%#v", stopped, recovered)
	}
	if err := f.store.SaveFrozenRecord(context.Background(), FrozenRecordParams{
		ID: stopped.ID, OwnerDID: stopped.OwnerDID, OwnerGeneration: stopped.OwnerGeneration,
		LeaseToken: stopped.LeaseToken, PayloadVersion: stopped.PayloadVersion,
		RecordBytes: frozen, RecordHash: sha256.Sum256(frozen), Now: *f.clock,
	}); !errors.Is(err, ErrWorkerLeaseLost) {
		t.Fatalf("stale worker completion error=%v, want %v", err, ErrWorkerLeaseLost)
	}
	claimStore := &recordingClaimStore{items: []WorkItem{{
		ID: recovered.ID, OwnerDID: recovered.OwnerDID,
		OwnerGeneration: recovered.OwnerGeneration,
		LeaseToken:      recovered.LeaseToken, PayloadVersion: recovered.PayloadVersion,
		Rkey: recovered.Rkey, CreatedAt: recovered.CreatedAt,
	}}}
	restarted, err := NewWorker(WorkerOptions{
		Store: claimStore, Processor: f.worker.processor,
		Now: func() time.Time { return *f.clock },
	})
	if err != nil {
		t.Fatalf("construct restarted worker: %v", err)
	}
	processed, err := restarted.ProcessBatch(context.Background())
	if err != nil || processed != 1 {
		t.Fatalf("restarted worker processed=%d error=%v", processed, err)
	}
}

func (f *publicationRecoveryFixture) status(t *testing.T) Status {
	t.Helper()
	var status Status
	if err := f.store.pool.QueryRow(context.Background(), `
		SELECT status
		FROM scheduled_posts
		WHERE owner_did=$1 AND id=$2
	`, f.owner, f.id).Scan(&status); err != nil {
		t.Fatalf("read scheduled publication status: %v", err)
	}
	return status
}

func (f *publicationRecoveryFixture) assertSingleFinalizedRecord(t *testing.T, frozen []byte) {
	t.Helper()
	if _, err := f.store.Get(context.Background(), f.owner, f.id); !errors.Is(err, ErrScheduleNotFound) {
		t.Fatalf("finalized schedule get error = %v", err)
	}
	actual, err := json.Marshal(f.pds.record)
	if err != nil {
		t.Fatal(err)
	}
	if !bytes.Equal(actual, frozen) {
		t.Fatalf("published record changed across recovery:\nactual: %s\nfrozen: %s", actual, frozen)
	}
	if f.pds.putCalls != 1 {
		t.Fatalf("record writes = %d, want exactly one visible record write", f.pds.putCalls)
	}
}

func (f *publicationRecoveryFixture) assertFinalizedWithRecord(t *testing.T, frozen []byte) {
	t.Helper()
	f.assertSingleFinalizedRecord(t, frozen)
	embed := f.pds.record["embed"].(map[string]any)
	external := embed["external"].(map[string]any)
	thumb, hasThumb := external["thumb"]
	if hasThumb != f.externalThumbnail {
		t.Fatalf("external thumb present=%t, want %t", hasThumb, f.externalThumbnail)
	}
	if f.externalThumbnail {
		encodedThumb, err := json.Marshal(thumb)
		if err != nil || !bytes.Contains(encodedThumb, []byte(f.media[len(f.media)-1].BlobCID.String())) {
			t.Fatalf("external thumb=%#v, want media CID %q", thumb, f.media[len(f.media)-1].BlobCID)
		}
	}
	for _, staged := range f.media {
		if !bytes.Contains(frozen, []byte(staged.BlobCID.String())) {
			t.Fatalf("frozen record does not contain predicted blob CID %q", staged.BlobCID)
		}
	}
}
