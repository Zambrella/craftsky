package scheduledposts

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/recordjson"
	"social.craftsky/appview/internal/tap"
	"social.craftsky/appview/internal/testdb"
	"social.craftsky/appview/internal/testlog"
)

type publicationReceiptPDS struct{ *recordingScheduledPDS }

func (p *publicationReceiptPDS) WithActiveEffects(ctx context.Context, _ []ownerlifecycle.ExpectedOwner, op auth.ActiveEffectPDSOperation) error {
	return op(ctx, p)
}
func (p *publicationReceiptPDS) LatestCommitMetadata(context.Context, syntax.DID) (auth.RepositoryCommit, error) {
	return auth.RepositoryCommit{CID: "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m", Revision: "3aaaaaaaaaaa2"}, nil
}
func (p *publicationReceiptPDS) ApplyWritesWithCommit(ctx context.Context, did syntax.DID, head syntax.CID, writes []auth.RepositoryWrite) (auth.RepositoryWriteReceipt, error) {
	if err := p.ApplyWrites(ctx, did, head, writes); err != nil {
		return auth.RepositoryWriteReceipt{}, err
	}
	body, err := json.Marshal(p.record)
	if err != nil {
		return auth.RepositoryWriteReceipt{}, err
	}
	cid, err := recordjson.RecordCID(body)
	if err != nil {
		return auth.RepositoryWriteReceipt{}, err
	}
	uri := syntax.ATURI("at://" + did.String() + "/" + PostCollection + "/" + p.rkey)
	return auth.RepositoryWriteReceipt{Commit: auth.RepositoryCommit{CID: "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m", Revision: "3aaaaaaaaaaa3"}, Records: []auth.RepositoryRecordResult{{URI: uri, CID: cid, Type: "com.atproto.repo.applyWrites#createResult"}}}, nil
}

// IT-022. Crash inside the projection transaction, after durable acceptance.
// Rebuild the command service before reclaiming the expired publication.
func TestWriteIndexScheduledRecovery(t *testing.T) {
	for _, action := range []string{"unchanged", "update", "delete", "unproven"} {
		t.Run(action, func(t *testing.T) { testScheduledRecovery(t, action) })
	}
}
func testScheduledRecovery(t *testing.T, action string) {
	pool := testdb.WithMigratedSchema(t)
	f := newPublicationRecoveryFixtureWithPool(t, pool, 0, false, true, nil)
	now := func() time.Time { return *f.clock }
	life, err := ownerlifecycle.NewStore(pool, newScheduledTestOwnerFencer(t, pool), now)
	if err != nil {
		t.Fatal(err)
	}
	dispatcher := index.NewTransactionalDispatcher()
	dispatcher.Register(PostCollection, index.NewCraftskyPost(pool, testlog.Discard()))
	pds := &publicationReceiptPDS{f.pds}
	var current *ingestion.Store
	configure := func(project ingestion.Projector) {
		store, err := ingestion.NewStore(pool, now)
		if err != nil {
			t.Fatal(err)
		}
		current = store
		processor := f.worker.processor.(*PublicationProcessor)
		processor.newCommands, processor.lookupCommand = indexedRecordingGuardedFactory(t, pool, life, pds, now, ingestion.NewWriteIndex(store, project))
	}
	crashed := false
	configure(func(ctx context.Context, _ pgx.Tx, _ ingestion.SourceRecord) (tap.Outcome, error) {
		if life.HasActiveEffectScope(ctx) || ctx.Value(publishingEffectConnectionKey{}) != nil {
			t.Error("scheduled projection retained remote or publishing guard")
		}
		crashed = true
		panic("simulated stop before local application")
	})
	if action == "unproven" {
		// The remote write committed but its result was lost. By restart the
		// record has disappeared, so there is no proof that publication succeeded.
		pds.panicAfterPut = true
		stopped := f.stop(t)
		if crashed || pds.putCalls != 1 || pds.record == nil {
			t.Fatal("wrong crash boundary")
		}
		pds.record = nil
		configure(dispatcher.Project)
		*f.clock = f.now.Add(DefaultPublicationLeaseDuration)
		processed, err := f.worker.ProcessBatch(t.Context())
		if processed != 1 {
			t.Fatalf("reclaim: %d %v", processed, err)
		}
		var pending bool
		if err := pool.QueryRow(t.Context(), `SELECT c.state IN ('dispatching','ambiguous') AND s.accepted_at IS NULL AND s.applied_at IS NULL AND EXISTS(SELECT 1 FROM scheduled_posts WHERE id=$2 AND publication_rkey=$1) FROM pds_commands c JOIN pds_command_steps s ON c.id=s.command_id WHERE c.selected_rkey=$1`, stopped.Rkey, f.id).Scan(&pending); err != nil || !pending || pds.putCalls != 1 {
			t.Fatalf("unproven publication pending=%v writes=%d error=%v", pending, pds.putCalls, err)
		}
		return
	}
	stopped := f.stop(t)
	if !crashed {
		t.Fatal("worker stopped before projector")
	}
	uri := syntax.ATURI("at://" + f.owner.String() + "/" + PostCollection + "/" + stopped.Rkey.String())
	check := func(want bool) {
		t.Helper()
		var n int
		if err := pool.QueryRow(t.Context(), `SELECT count(*) FROM pds_command_steps s JOIN pds_commands c ON c.id=s.command_id WHERE c.state='accepted' AND s.selected_uri=$1 AND s.accepted_at IS NOT NULL AND (s.applied_at IS NOT NULL)=$2 AND s.observed_live_at IS NULL`, uri, want).Scan(&n); err != nil || n != 1 || pds.putCalls != 1 {
			t.Fatalf("applied=%v matches=%d puts=%d err=%v", want, n, pds.putCalls, err)
		}
	}
	check(false)
	frozen := f.frozenRecord(t)
	configure(dispatcher.Project)
	if action != "unchanged" {
		service, err := ingestion.NewService(ingestion.ServiceConfig{Store: current, Lifecycles: life, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
		if err != nil {
			t.Fatal(err)
		}
		e := tap.Event{ID: 14, URI: uri, DID: f.owner, Collection: PostCollection, Rkey: stopped.Rkey, Action: action, Live: true, Rev: "3aaaaaaaaaaa4"}
		if action == "update" {
			var record map[string]any
			if err := json.Unmarshal(frozen, &record); err != nil {
				t.Fatal(err)
			}
			record["text"] = "newer publication"
			e.Record, err = json.Marshal(record)
			if err != nil {
				t.Fatal(err)
			}
			e.CID, err = recordjson.RecordCID(e.Record)
			if err != nil {
				t.Fatal(err)
			}
		}
		if _, err := service.IngestRecord(t.Context(), e); err != nil {
			t.Fatal(err)
		}
	}
	f.worker.processor.(*PublicationProcessor).sessions = nil
	f.recover(t, stopped, frozen)
	check(true)
	if action != "unchanged" {
		source, err := current.Source(t.Context(), uri)
		if err != nil || source.Action != action || source.Revision != "3aaaaaaaaaaa4" {
			t.Fatalf("newer %s overwritten: %v", action, err)
		}
		var superseded bool
		if err := pool.QueryRow(t.Context(), "SELECT verification_basis='superseded' AND verified_at IS NOT NULL FROM pds_command_steps WHERE selected_uri=$1", uri).Scan(&superseded); err != nil || !superseded {
			t.Fatalf("supersession %v %v", superseded, err)
		}
	}
	f.assertFinalizedWithRecord(t, frozen)
}
