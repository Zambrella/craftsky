package ingestion_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/atcrypto"
	"github.com/bluesky-social/indigo/atproto/identity"
	atrepo "github.com/bluesky-social/indigo/atproto/repo"
	"github.com/bluesky-social/indigo/atproto/repo/mst"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	blockstore "github.com/ipfs/boxo/blockstore"
	blocks "github.com/ipfs/go-block-format"
	"github.com/ipfs/go-cid"
	"github.com/ipfs/go-datastore"
	"github.com/ipld/go-car"
	carutil "github.com/ipld/go-car/util"
	"github.com/ipld/go-ipld-prime/codec/dagcbor"
	"github.com/ipld/go-ipld-prime/codec/dagjson"
	"github.com/ipld/go-ipld-prime/node/basicnode"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/tap"
	"social.craftsky/appview/internal/testdb"
)

var errRepairInterrupted = errors.New("injected repair interruption")

// Push delivery holds a shared owner fence across remote I/O. Simulate that
// window without sleeps, using the original context for independent intake.
func TestIngestionDuringActiveEffect(t *testing.T) {
	ctx := t.Context()
	pool := testdb.WithMigratedSchema(t)
	store, owners, service := repairIntegrationService(t, pool, nil)
	dispatcher := repairIntegrationDispatcher(t)
	ingestion.NewWriteIndex(store, dispatcher.Project)
	if _, err := pool.Exec(ctx, `CREATE TABLE repair_projection_audit(
		uri TEXT PRIMARY KEY, owner_did TEXT NOT NULL, action TEXT NOT NULL,
		applications INTEGER NOT NULL DEFAULT 1
	)`); err != nil {
		t.Fatal(err)
	}
	repair, err := ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{
		Store: store, Ingestor: service, Projector: dispatcher.Project,
	})
	if err != nil {
		t.Fatal(err)
	}
	owner := syntax.DID("did:plc:ingestion-during-effect")
	profile := repairFixtureRecord(owner, "social.craftsky.actor.profile", "self", "knitting")
	follow := repairFixtureRecord(owner, "app.bsky.graph.follow", "3aaaaaaaaaaa2", "follow")
	if out, err := service.IngestRecord(ctx, profile.event(1, "3aaaaaaaaaaa2", "create")); err != nil || out.Kind != tap.OutcomeApplied {
		t.Fatalf("activate owner: %+v %v", out, err)
	}
	if _, err := pool.Exec(ctx, "INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,$2)", owner, profile.cid); err != nil {
		t.Fatal(err)
	}
	if out, err := service.IngestRecord(ctx, follow.event(2, "3aaaaaaaaaaa3", "create")); err != nil || out.Kind != tap.OutcomeApplied {
		t.Fatalf("seed follow: %+v %v", out, err)
	}
	current, err := owners.Get(ctx, owner)
	if err != nil {
		t.Fatal(err)
	}
	updated := repairFixtureRecord(owner, follow.collection, follow.rkey, "updated")
	post := repairFixtureRecord(owner, "social.craftsky.feed.post", "3aaaaaaaaaaa5", "from snapshot")
	snapshot := fetchSignedRepairSnapshot(t, owner, "3aaaaaaaaaaa6", []repairFixture{profile, updated, post})
	err = owners.WithActiveEffects(ctx, []ownerlifecycle.ExpectedOwner{{Owner: owner, Generation: current.Generation}}, func(context.Context) error {
		check := func(name string, out tap.Outcome, err error) {
			t.Helper()
			if err != nil || out.Kind != tap.OutcomeApplied {
				t.Errorf("%s: %+v %v", name, out, err)
			}
		}
		like := repairFixtureRecord(owner, "social.craftsky.feed.like", "3aaaaaaaaaaa4", "like")
		live := like.event(3, "3aaaaaaaaaaa4", "delete")
		live.Live = true
		out, err := service.IngestRecord(ctx, live)
		check("live like", out, err)
		if _, err := repair.Apply(ctx, snapshot, dispatcher); err != nil {
			return fmt.Errorf("repair during effect: %w", err)
		}
		out, err = service.IngestRecord(ctx, profile.event(4, "3aaaaaaaaaaa7", "update"))
		check("active profile", out, err)
		_, err = service.IngestRecord(ctx, profile.event(5, "3aaaaaaaaaaaa", "delete"))
		if !errors.Is(err, context.DeadlineExceeded) {
			t.Errorf("profile departure must still wait for the effect: %v", err)
		}
		return nil
	})
	if err != nil {
		t.Fatal(err)
	}
	assertLifecycleState(t, owners, owner, ownerlifecycle.StateActive)
	assertRepairProjection(t, pool, post.uri, "create", owner)
	after, err := store.Source(ctx, follow.uri)
	if err != nil || after.CID != updated.cid {
		t.Fatalf("reconciled CID=%s err=%v", after.CID, err)
	}
	if out, err := service.IngestRecord(ctx, profile.event(5, "3aaaaaaaaaaaa", "delete")); err != nil || out.Kind != tap.OutcomeApplied {
		t.Fatalf("departure after effect: %+v %v", out, err)
	}
	assertLifecycleState(t, owners, owner, ownerlifecycle.StateDeparted)
}

func TestRepositoryRepairRevalidatesUnchangedHistoricalSource(t *testing.T) {
	pool := lifecycleIngestionPool(t)
	ctx := context.Background()
	if _, err := pool.Exec(ctx, `
		CREATE TABLE repair_projection_audit(
			uri TEXT PRIMARY KEY, owner_did TEXT NOT NULL, action TEXT NOT NULL,
			applications INTEGER NOT NULL DEFAULT 1
		)
	`); err != nil {
		t.Fatal(err)
	}
	store, _, service := repairIntegrationService(t, pool, nil)
	dispatcher := repairIntegrationDispatcher(t)
	owner := syntax.DID("did:plc:repair-historical-validation")
	profile := repairFixtureRecord(owner, "social.craftsky.actor.profile", "self", "knitting")
	follow := repairFixtureRecord(owner, "app.bsky.graph.follow", repairFixtureRkey("app.bsky.graph.follow", 0), "follow")
	seedRepairSource(t, service, store, dispatcher, profile.event(1, "3aaaaaaaaaaa2", "create"))
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,$2)`, owner, profile.cid); err != nil {
		t.Fatal(err)
	}
	seedRepairSource(t, service, store, dispatcher, follow.event(2, "3aaaaaaaaaaa2", "create"))
	if _, err := pool.Exec(ctx, `
		UPDATE index_source_records
		SET structural_validation_status='pending', semantic_validation_status='pending'
		WHERE uri=$1
	`, follow.uri); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `DELETE FROM repair_projection_audit WHERE uri=$1`, follow.uri); err != nil {
		t.Fatal(err)
	}

	snapshot := fetchSignedRepairSnapshot(t, owner, "3aaaaaaaaaaa2", []repairFixture{profile, follow})
	before, err := store.Source(ctx, follow.uri)
	if err != nil {
		t.Fatal(err)
	}
	comparisons, err := ingestion.DescribeRepositoryRepair(snapshot, []ingestion.SourceRecord{before}, dispatcher)
	if err != nil {
		t.Fatal(err)
	}
	for _, comparison := range comparisons {
		if comparison.URI == follow.uri && comparison.Action != ingestion.RepositoryRepairNoop {
			t.Fatalf("historical follow comparison = %s, want no-op", comparison.Action)
		}
	}
	repair, err := ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{
		Store: store, Ingestor: service, Projector: dispatcher.Project,
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repair.Apply(ctx, snapshot, dispatcher); err != nil {
		t.Fatalf("repair unchanged historical follow: %v", err)
	}
	source, err := store.Source(ctx, follow.uri)
	if err != nil {
		t.Fatal(err)
	}
	if source.StructuralValidationStatus != "valid" || source.SemanticValidationStatus != "valid" {
		t.Fatalf("historical follow validation = %s/%s, want valid/valid",
			source.StructuralValidationStatus, source.SemanticValidationStatus)
	}
	assertRepairProjection(t, pool, follow.uri, "update", owner)
}

func TestRepositoryRepairReconcilesNoopWithStaleProjectionGeneration(t *testing.T) {
	pool := lifecycleIngestionPool(t)
	ctx := context.Background()
	if _, err := pool.Exec(ctx, `
		CREATE TABLE repair_projection_audit(
			uri TEXT PRIMARY KEY, owner_did TEXT NOT NULL, action TEXT NOT NULL,
			applications INTEGER NOT NULL DEFAULT 1
		)
	`); err != nil {
		t.Fatal(err)
	}
	store, lifecycles, service := repairIntegrationService(t, pool, nil)
	dispatcher := repairIntegrationDispatcher(t)
	owner := syntax.DID("did:plc:repair-stale-generation")
	profile := repairFixtureRecord(owner, "social.craftsky.actor.profile", "self", "profile")
	seedRepairSource(t, service, store, dispatcher, profile.event(1, "3aaaaaaaaaaa2", "create"))
	lifecycle, err := lifecycles.Get(ctx, owner)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `
		UPDATE index_source_records
		SET projection_generation=$2-1,projection_disposition='blocked_departed'
		WHERE uri=$1
	`, profile.uri, lifecycle.Generation); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `
		UPDATE index_projection_jobs
		SET state='blocked',dependency_kind='repository_did',dependency_key=$2,
		    lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
		    last_reason_code='source_order_uncertain',completed_at=NULL
		WHERE source_uri=$1
	`, profile.uri, owner); err != nil {
		t.Fatal(err)
	}
	snapshot := fetchSignedRepairSnapshot(t, owner, "3aaaaaaaaaaa2", []repairFixture{profile})
	repair, err := ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{
		Store: store, Ingestor: service, Projector: dispatcher.Project,
	})
	if err != nil {
		t.Fatal(err)
	}
	if err := store.EnqueueRepositoryJob(ctx, owner, ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `DELETE FROM index_repository_jobs WHERE did=$1 AND job_kind='tap_add_repo'`, owner); err != nil {
		t.Fatal(err)
	}
	claim := claimRepairRepositoryJob(t, store)
	if err := store.RunRepositoryJob(ctx, claim, func(ctx context.Context, _ ingestion.RepositoryClaim) (string, error) {
		return repair.Apply(ctx, snapshot, dispatcher)
	}); err != nil {
		t.Fatalf("repair stale no-op projection: %v", err)
	}
	source, err := store.Source(ctx, profile.uri)
	if err != nil {
		t.Fatal(err)
	}
	job, err := store.RepositoryJob(ctx, owner, ingestion.RepositoryJobPDSReconcile)
	if err != nil || job.State != "complete" {
		t.Fatalf("repository job=%+v source generation=%d owner generation=%d err=%v, want complete", job, *source.ProjectionGeneration, lifecycle.Generation, err)
	}
	if source.ProjectionGeneration == nil || *source.ProjectionGeneration != lifecycle.Generation {
		t.Fatalf("projection generation=%v, want %d", source.ProjectionGeneration, lifecycle.Generation)
	}
}

func TestRepositoryRepairVerifiedSnapshotHoldsCompoundUpdate(t *testing.T) {
	testCompoundSnapshot(t, "inflight")
}
func TestAbandonedCompoundSnapshot(t *testing.T) {
	for _, action := range []string{"update", "delete"} {
		t.Run(action, func(t *testing.T) { testCompoundSnapshot(t, action) })
	}
}
func testCompoundSnapshot(t *testing.T, scenario string) {
	pool := testdb.WithMigratedSchema(t)
	if _, err := pool.Exec(context.Background(), `
		CREATE TABLE repair_projection_audit(
			uri TEXT PRIMARY KEY, owner_did TEXT NOT NULL, action TEXT NOT NULL,
			applications INTEGER NOT NULL DEFAULT 1
		)
	`); err != nil {
		t.Fatalf("create repair projection audit: %v", err)
	}
	ctx := context.Background()
	now := time.Date(2026, 11, 10, 12, 0, 0, 0, time.UTC)
	store, _, service := repairIntegrationServiceWithClock(t, pool, nil, func() time.Time { return now })
	dispatcher := repairIntegrationDispatcher(t)
	writes := ingestion.NewWriteIndex(store, dispatcher.Project)
	owner := syntax.DID("did:plc:repair-integration")

	profile := repairFixtureRecord(owner, "social.craftsky.actor.profile", "self", "profile-old")
	seedRepairSource(t, service, store, dispatcher, profile.event(1, "3aaaaaaaaaaa2", "create"))
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,$2)`, owner, profile.cid); err != nil {
		t.Fatalf("seed membership projection: %v", err)
	}

	// The signed snapshot proves presence but cannot say create versus update.
	// The pending PDS plan knows it is an update. Neither side can publish alone.
	bsky := repairFixtureRecord(owner, "app.bsky.actor.profile", "self", "new")
	sibling := repairFixtureRecord(owner, profile.collection, "self", "quilting")
	id := uuid.New()
	if _, err := pool.Exec(ctx, `INSERT INTO pds_commands(id,owner_did,owner_generation,operation_kind,operation_key,request_fingerprint_version,request_fingerprint,immutable_request,active_plan_version,state)
 SELECT $1,owner_did,generation,'profile.update',$1,1,$2,'{}',1,'dispatching' FROM owner_lifecycles WHERE owner_did=$3`, id, make([]byte, 32), owner); err != nil {
		t.Fatal(err)
	}
	for n, r := range []repairFixture{bsky, sibling} {
		if _, err := pool.Exec(ctx, `INSERT INTO pds_command_steps(command_id,plan_version,ordinal,action,repo_did,collection,rkey,record,selected_uri,planned_cid) VALUES($1,1,$2,'update',$3,$4,$5,$6,$7,$8)`, id, n, owner, r.collection, r.rkey, r.record, r.uri, r.cid); err != nil {
			t.Fatal(err)
		}
	}
	repair, err := ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{Store: store, Ingestor: service, Projector: dispatcher.Project})
	if err != nil {
		t.Fatal(err)
	}
	if scenario != "inflight" {
		if _, err := pool.Exec(ctx, `INSERT INTO pds_command_dispatches(id,command_id,attempt_ordinal,plan_version,dispatch_fingerprint_version,dispatch_fingerprint,repository_cid,remote_deadline,started_at)
 VALUES(gen_random_uuid(),$1,1,1,1,$2,$3,$4,$5)`, id, make([]byte, 32), profile.cid, now.Add(-time.Second), now.Add(-time.Minute)); err != nil {
			t.Fatal(err)
		}
		records := []repairFixture{profile}
		if scenario == "delete" {
			if _, err := pool.Exec(ctx, "UPDATE pds_command_steps SET action='delete',record=NULL,planned_cid=NULL WHERE ordinal=0"); err != nil {
				t.Fatal(err)
			}
			seedRepairSource(t, service, store, dispatcher, bsky.event(2, "3aaaaaaaaaaa3", "create"))
			if _, err := pool.Exec(ctx, "DELETE FROM repair_projection_audit WHERE uri=$1", bsky.uri); err != nil {
				t.Fatal(err)
			}
		} else {
			records = append(records, bsky)
		}
		event := bsky.event(3, "3aaaaaaaaaaa4", scenario)
		event.Live = true
		if _, err := service.IngestRecord(ctx, event); err != nil {
			t.Fatal(err)
		}
		if claims, err := store.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "partial", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1}); err != nil || len(claims) != 0 {
			t.Fatalf("partial group leaked %v %v", claims, err)
		}
		snapshot := fetchSignedRepairSnapshot(t, owner, event.Rev, records)
		// An expired deadline with no change to the swap head is insufficient.
		root, _, err := snapshot.Collection(owner, bsky.collection)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, "UPDATE pds_command_dispatches SET repository_cid=$1 WHERE command_id=$2", root, id); err != nil {
			t.Fatal(err)
		}
		if _, err := repair.Apply(ctx, snapshot, dispatcher); err == nil || !strings.Contains(err.Error(), "not settled") {
			t.Fatalf("unchanged swap head released hold: %v", err)
		}
		if _, err := pool.Exec(ctx, "UPDATE pds_command_dispatches SET repository_cid=$1 WHERE command_id=$2", profile.cid, id); err != nil {
			t.Fatal(err)
		}
		repaired := false
		worker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{Store: store, WorkerID: "repair", PollInterval: time.Second, LeaseDuration: time.Minute, BatchSize: 4, BackoffMin: time.Second, BackoffMax: time.Minute,
			Verify: func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
				t.Fatal("no accepted writes")
				return "", "", nil
			},
			Handler: func(ctx context.Context, c ingestion.RepositoryClaim) (string, error) {
				if c.Kind != ingestion.RepositoryJobPDSReconcile {
					return "", nil
				}
				repaired = true
				return repair.Apply(ctx, snapshot, dispatcher)
			}})
		if err != nil {
			t.Fatal(err)
		}
		if _, err = worker.RunOnce(ctx); err != nil || !repaired {
			t.Fatalf("scheduled repair=%v err=%v", repaired, err)
		}
		assertRepairProjection(t, pool, bsky.uri, scenario, owner)
		var settled int
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM pds_command_steps WHERE applied_at IS NOT NULL AND accepted_at IS NULL AND observed_live_at IS NULL").Scan(&settled); err != nil || settled != 2 {
			t.Fatalf("settled=%d err=%v", settled, err)
		}
		return
	}
	snapshot := fetchSignedRepairSnapshot(t, owner, "3aaaaaaaaaaa4", []repairFixture{bsky, sibling})
	_, err = repair.Apply(ctx, snapshot, dispatcher)
	var published bool
	if readErr := pool.QueryRow(ctx, `SELECT EXISTS(SELECT FROM repair_projection_audit WHERE uri=$1 OR applications>1)`, bsky.uri).Scan(&published); readErr != nil || published || err == nil || !strings.Contains(err.Error(), "not settled") {
		t.Fatalf("published=%v repair=%v read=%v", published, err, readErr)
	}
	// When the response arrives, the matching snapshot must not conflict with
	// the exact update, and cannot stand in for an actual live observation.
	if _, err := pool.Exec(ctx, `UPDATE pds_command_steps SET accepted_revision='3aaaaaaaaaaa4',accepted_cid=planned_cid,accepted_at=now(),apply_after=now() WHERE command_id=$1`, id); err != nil {
		t.Fatal(err)
	}
	var ready bool
	if err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		var applyErr error
		ready, applyErr = writes.Apply(ctx, tx, id)
		return applyErr
	}); err != nil || !ready {
		t.Fatalf("accepted pair after repair ready=%v err=%v", ready, err)
	}
	var applied int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM pds_command_steps WHERE command_id=$1 AND applied_at IS NOT NULL AND observed_live_at IS NULL`, id).Scan(&applied); err != nil || applied != 2 {
		t.Fatalf("applied=%d err=%v", applied, err)
	}

}
func TestRepositoryRepairVerifiedSnapshotConvergesThroughDurableProjection(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	if _, err := pool.Exec(context.Background(), `
		CREATE TABLE repair_projection_audit(
			uri TEXT PRIMARY KEY, owner_did TEXT NOT NULL, action TEXT NOT NULL,
			applications INTEGER NOT NULL DEFAULT 1
		)
	`); err != nil {
		t.Fatalf("create repair projection audit: %v", err)
	}
	ctx := context.Background()
	now := time.Date(2026, 11, 10, 12, 0, 0, 0, time.UTC)
	store, lifecycles, service := repairIntegrationServiceWithClock(t, pool, nil, func() time.Time { return now })
	dispatcher := repairIntegrationDispatcher(t)
	ingestion.NewWriteIndex(store, dispatcher.Project)
	owner := syntax.DID("did:plc:repair-integration")

	profile := repairFixtureRecord(owner, "social.craftsky.actor.profile", "self", "profile-old")
	seedRepairSource(t, service, store, dispatcher, profile.event(1, "3aaaaaaaaaaa2", "create"))
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,$2)`, owner, profile.cid); err != nil {
		t.Fatalf("seed membership projection: %v", err)
	}
	for i, collection := range dispatcher.Collections() {
		if collection == profile.collection {
			continue
		}
		record := repairFixtureRecord(owner, collection, repairFixtureRkey(collection, i), "old")
		seedRepairSource(t, service, store, dispatcher, record.event(uint64(i+2), "3aaaaaaaaaaa2", "create"))
	}
	records := make([]repairFixture, 0, 220)
	for i, collection := range dispatcher.Collections() {
		rkey := repairFixtureRkey(collection, i)
		switch collection {
		case "social.craftsky.feed.post": // authoritative create
			rkey = syntax.RecordKey(syntax.NewTIDFromInteger(uint64(i + 2000)).String())
		case "social.craftsky.business.event": // authoritative update
		case "social.craftsky.feed.repost": // authoritative delete: omit the seeded path
			continue
		}
		value := "old"
		if collection == "social.craftsky.business.event" {
			value = "updated"
		}
		if collection == "social.craftsky.actor.profile" {
			value = "profile-old"
		}
		records = append(records, repairFixtureRecord(owner, collection, rkey, value))
	}
	for i := 0; i < 101; i++ {
		rkey := syntax.RecordKey(syntax.NewTIDFromInteger(uint64(i + 3000)).String())
		if i == 0 {
			postIndex := slices.Index(dispatcher.Collections(), syntax.NSID("social.craftsky.feed.post"))
			rkey = repairFixtureRkey("social.craftsky.feed.post", postIndex)
		}
		records = append(records, repairFixtureRecord(owner, "social.craftsky.feed.post", rkey, fmt.Sprintf("new-%03d", i)))
	}

	// Cross a source page boundary with a changed record, an absence and two
	// tombstones. A tombstone still fences its URI, but is absent for comparison.
	var retargeted syntax.ATURI
	const followCollection = "app.bsky.graph.follow"
	for i := range ingestion.RepositoryRepairBatchSize + 5 {
		rkey := syntax.RecordKey(syntax.NewTIDFromInteger(uint64(i + 4000)).String())
		record := repairFixtureRecord(owner, followCollection, rkey, "unchanged")
		original := record.event(uint64(i+1000), "3aaaaaaaaaaa2", "create")
		if i == ingestion.RepositoryRepairBatchSize+1 {
			original.Live = true
			retargeted = record.uri
		}
		seedRepairSource(t, service, store, dispatcher, original)
		switch i - ingestion.RepositoryRepairBatchSize {
		case 1:
			// Change the follow target so its record CID changes.
			record = repairFixtureRecord(owner, followCollection, rkey, "updated")
		case 2:
			continue
		case 3, 4:
			seedRepairSource(t, service, store, dispatcher, record.event(uint64(i+2000), "3aaaaaaaaaaa3", "delete"))
			if i == ingestion.RepositoryRepairBatchSize+4 {
				continue
			}
		}
		records = append(records, record)
	}

	// A newer Tap source must remain authoritative over this older snapshot.
	defended := repairFixtureRecord(owner, "social.craftsky.feed.post", syntax.RecordKey(syntax.NewTIDFromInteger(5000).String()), "snapshot-old")
	newer := repairFixtureRecord(owner, defended.collection, defended.rkey, "tap-newer")
	removed := repairFixtureRecord(owner, defended.collection, syntax.RecordKey(syntax.NewTIDFromInteger(5001).String()), "removed")
	seedRepairSource(t, service, store, dispatcher, defended.event(898, "3aaaaaaaaaaax", "create"))
	seedRepairSource(t, service, store, dispatcher, removed.event(899, "3aaaaaaaaaaax", "create"))
	records = append(records, defended, removed)
	snapshot := fetchSignedRepairSnapshot(t, owner, "3aaaaaaaaaaay", records)
	// IT-014: advance live state after the signed snapshot is fetched.
	for _, event := range []tap.Event{newer.event(900, "3aaaaaaaaaaaz", "update"), removed.event(901, "3aaaaaaaaaaaz", "delete")} {
		event.Live = true
		seedRepairSource(t, service, store, dispatcher, event)
	}
	if _, err := pool.Exec(ctx, `DELETE FROM repair_projection_audit`); err != nil {
		t.Fatal(err)
	}
	var receipts int
	if err := pool.QueryRow(ctx, "SELECT count(*) FROM tap_ingestion_receipts").Scan(&receipts); err != nil {
		t.Fatal(err)
	}
	snapshotRecords, err := ingestion.DescribeRepositoryRepair(snapshot, nil, dispatcher)
	if err != nil {
		t.Fatalf("describe signed snapshot: %v", err)
	}
	collectionsSeen := make(map[syntax.NSID]int)
	for _, description := range snapshotRecords {
		collectionsSeen[description.Collection]++
	}
	if len(collectionsSeen) != len(dispatcher.Collections())-1 {
		t.Fatalf("signed snapshot collections=%v", collectionsSeen)
	}
	profileSource, err := store.Source(ctx, profile.uri)
	if err != nil {
		t.Fatalf("read profile source before repair: %v", err)
	}
	profileComparison, err := ingestion.DescribeRepositoryRepair(snapshot, []ingestion.SourceRecord{profileSource}, dispatcher)
	if err != nil {
		t.Fatalf("compare profile before repair: %v", err)
	}
	for _, description := range profileComparison {
		if description.URI == profile.uri && description.Action == ingestion.RepositoryRepairDelete {
			t.Fatalf("verified snapshot unexpectedly omitted profile: %+v", description)
		}
	}
	// This journey exercises snapshot repair, not the independently queued Tap registration.
	if _, err := pool.Exec(ctx, `DELETE FROM index_repository_jobs WHERE did=$1 AND job_kind='tap_add_repo'`, owner); err != nil {
		t.Fatalf("remove unrelated Tap registration job: %v", err)
	}
	if err := store.EnqueueRepositoryJob(ctx, owner, ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatalf("enqueue repair: %v", err)
	}
	claim := claimRepairRepositoryJob(t, store)
	var projected atomic.Int32
	interruptedProjector := func(ctx context.Context, tx pgx.Tx, source ingestion.SourceRecord) (tap.Outcome, error) {
		if projected.Add(1) == ingestion.RepositoryRepairBatchSize+1 {
			return tap.Outcome{}, errRepairInterrupted
		}
		return dispatcher.Project(ctx, tx, source)
	}
	repair, err := ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{
		Store: store, Ingestor: service, Projector: interruptedProjector,
	})
	if err != nil {
		t.Fatalf("new repair: %v", err)
	}
	err = store.RunRepositoryJob(ctx, claim, func(ctx context.Context, _ ingestion.RepositoryClaim) (string, error) {
		return repair.Apply(ctx, snapshot, dispatcher)
	})
	if !errors.Is(err, errRepairInterrupted) {
		t.Fatalf("interrupted repair error = %v", err)
	}
	if source, err := store.Source(ctx, retargeted); err != nil || source.Live {
		t.Fatalf("snapshot replacement inherited live origin: %v", err)
	}
	job, err := store.RepositoryJob(ctx, owner, ingestion.RepositoryJobPDSReconcile)
	if err != nil || job.State != "pending" || projected.Load() != ingestion.RepositoryRepairBatchSize+1 {
		t.Fatalf("interrupted job=%+v projected=%d err=%v", job, projected.Load(), err)
	}

	repair, err = ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{
		Store: store, Ingestor: service, Projector: dispatcher.Project,
	})
	if err != nil {
		t.Fatalf("new retry repair: %v", err)
	}
	// Advance the injected clock beyond retry backoff without relying on test speed.
	now = now.Add(2 * time.Second)
	claim = claimRepairRepositoryJob(t, store)
	if err := store.RunRepositoryJob(ctx, claim, func(ctx context.Context, _ ingestion.RepositoryClaim) (string, error) {
		return repair.Apply(ctx, snapshot, dispatcher)
	}); err != nil {
		t.Fatalf("retry repair: %v", err)
	}

	// A duplicate completed job must converge without applying any projection twice.
	if err := store.EnqueueRepositoryJob(ctx, owner, ingestion.RepositoryJobPDSReconcile); err != nil {
		t.Fatalf("enqueue duplicate repair: %v", err)
	}
	claim = claimRepairRepositoryJob(t, store)
	if err := store.RunRepositoryJob(ctx, claim, func(ctx context.Context, _ ingestion.RepositoryClaim) (string, error) {
		return repair.Apply(ctx, snapshot, dispatcher)
	}); err != nil {
		t.Fatalf("duplicate repair: %v", err)
	}

	job, err = store.RepositoryJob(ctx, owner, ingestion.RepositoryJobPDSReconcile)
	if err != nil || job.State != "complete" || job.AuthoritativeRevision != "3aaaaaaaaaaay" {
		t.Fatalf("completed job=%+v err=%v", job, err)
	}
	var duplicateApplications, wrongOwner int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM repair_projection_audit WHERE applications<>1`).Scan(&duplicateApplications); err != nil {
		t.Fatalf("count duplicate applications: %v", err)
	}
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM repair_projection_audit WHERE owner_did<>$1`, owner).Scan(&wrongOwner); err != nil {
		t.Fatalf("count wrong owners: %v", err)
	}
	if duplicateApplications != 0 || wrongOwner != 0 {
		t.Fatalf("projection audit duplicate=%d wrongOwner=%d", duplicateApplications, wrongOwner)
	}
	var creates, updates, deletes int
	if err := pool.QueryRow(ctx, `
		SELECT count(*) FILTER (WHERE action='create'),
		       count(*) FILTER (WHERE action='update'),
		       count(*) FILTER (WHERE action='delete')
		FROM repair_projection_audit
	`).Scan(&creates, &updates, &deletes); err != nil {
		t.Fatalf("count repair actions: %v", err)
	}
	if creates != 101 || updates != 4 || deletes != 2 {
		t.Fatalf("repair actions create/update/delete=%d/%d/%d, want 101/4/2", creates, updates, deletes)
	}
	for offset, action := range map[int]string{1: "update", 2: "delete", 3: "update"} {
		rkey := syntax.RecordKey(syntax.NewTIDFromInteger(uint64(4000 + ingestion.RepositoryRepairBatchSize + offset)).String())
		uri := repairFixtureRecord(owner, followCollection, rkey, "unchanged").uri
		assertRepairProjection(t, pool, uri, action, owner)
	}
	var unchangedApplications int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM repair_projection_audit WHERE uri=$1`,
		syntax.ATURI("at://"+owner.String()+"/app.bsky.actor.profile/self")).Scan(&unchangedApplications); err != nil || unchangedApplications != 0 {
		t.Fatalf("unchanged projection applications=%d err=%v", unchangedApplications, err)
	}
	missingCollection := syntax.NSID("social.craftsky.feed.repost")
	missingURI := syntax.ATURI("at://" + owner.String() + "/" + missingCollection.String() + "/" + repairFixtureRkey(missingCollection, slices.Index(dispatcher.Collections(), missingCollection)).String())
	assertRepairProjection(t, pool, missingURI, "delete", owner)
	updatedCollection := syntax.NSID("social.craftsky.business.event")
	updatedURI := syntax.ATURI("at://" + owner.String() + "/" + updatedCollection.String() + "/" + repairFixtureRkey(updatedCollection, slices.Index(dispatcher.Collections(), updatedCollection)).String())
	assertRepairProjection(t, pool, updatedURI, "update", owner)
	defendedSource, err := store.Source(ctx, defended.uri)
	if err != nil || defendedSource.Revision != "3aaaaaaaaaaaz" || defendedSource.CID != newer.cid {
		t.Fatalf("newer Tap source overwritten: source=%+v err=%v", defendedSource, err)
	}
	tombstone, err := store.Source(ctx, removed.uri)
	if err != nil || tombstone.Action != "delete" || tombstone.Revision != "3aaaaaaaaaaaz" {
		t.Fatalf("resurrected removal: %+v %v", tombstone, err)
	}
	var after, deliveries int
	if err := pool.QueryRow(ctx, `SELECT (SELECT count(*) FROM tap_ingestion_receipts),count(*) FROM index_source_records WHERE revision='3aaaaaaaaaaay' AND delivery_event_id IS NOT NULL`).Scan(&after, &deliveries); err != nil || after != receipts || deliveries != 0 {
		t.Fatalf("repair added %d receipts, %d delivery IDs: %v", after-receipts, deliveries, err)
	}
	lifecycle, err := lifecycles.Get(ctx, owner)
	if err != nil || lifecycle.State != ownerlifecycle.StateActive {
		t.Fatalf("repair owner lifecycle=%+v err=%v", lifecycle, err)
	}
}

func TestRepositoryRepairProfileAbsenceRequiresVerificationAndAppliesDeparture(t *testing.T) {
	pool := lifecycleIngestionPool(t)
	ctx := context.Background()
	owner := syntax.DID("did:plc:repair-profile-absence")
	if _, err := pool.Exec(ctx, `
		CREATE TABLE repair_projection_audit(uri TEXT PRIMARY KEY, owner_did TEXT NOT NULL, action TEXT NOT NULL, applications INTEGER NOT NULL DEFAULT 1);
		CREATE TABLE repair_member_work(owner_did TEXT PRIMARY KEY, state TEXT NOT NULL)
	`); err != nil {
		t.Fatalf("create member work fixture: %v", err)
	}
	participant := func(ctx context.Context, tx pgx.Tx, _, after ownerlifecycle.Lifecycle) error {
		_, err := tx.Exec(ctx, `UPDATE repair_member_work SET state='stopped' WHERE owner_did=$1`, after.Owner)
		return err
	}
	store, lifecycles, service := repairIntegrationService(t, pool, participant)
	dispatcher := repairIntegrationDispatcher(t)
	profile := repairFixtureRecord(owner, "social.craftsky.actor.profile", "self", "profile")
	seedRepairSource(t, service, store, dispatcher, profile.event(1, "3aaaaaaaaaaa2", "create"))
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,$2)`, owner, profile.cid); err != nil {
		t.Fatalf("seed membership projection: %v", err)
	}
	if _, err := pool.Exec(ctx, `INSERT INTO repair_member_work(owner_did,state) VALUES($1,'scheduled')`, owner); err != nil {
		t.Fatalf("seed member work: %v", err)
	}
	repair, err := ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{
		Store: store, Ingestor: service, Projector: dispatcher.Project,
	})
	if err != nil {
		t.Fatalf("new repair: %v", err)
	}

	if _, err := repair.Apply(ctx, ingestion.VerifiedRepositorySnapshot{}, dispatcher); !errors.Is(err, ingestion.ErrRepositorySnapshotUnverified) {
		t.Fatalf("unverified absence error=%v", err)
	}
	assertRepairLifecycleAndWork(t, lifecycles, pool, owner, ownerlifecycle.StateActive, "scheduled")

	snapshot := fetchSignedRepairSnapshot(t, owner, "3aaaaaaaaaaa3", []repairFixture{
		repairFixtureRecord(owner, "social.craftsky.business.profile", "self", "still-public"),
	})
	widerRegistry := append(repairIntegrationCollections(), "example.test.unstaged")
	if _, err := repair.Apply(ctx, snapshot, repairRegistry(widerRegistry)); !errors.Is(err, ingestion.ErrRepositorySnapshotUnverified) {
		t.Fatalf("repair outside verified collections error=%v", err)
	}
	assertRepairLifecycleAndWork(t, lifecycles, pool, owner, ownerlifecycle.StateActive, "scheduled")
	if _, err := repair.Apply(ctx, snapshot, dispatcher); err != nil {
		t.Fatalf("verified profile absence repair: %v", err)
	}
	assertRepairLifecycleAndWork(t, lifecycles, pool, owner, ownerlifecycle.StateDeparted, "stopped")
	lifecycle, err := lifecycles.Get(ctx, owner)
	if err != nil || lifecycle.TerminalAt != nil || lifecycle.TransitionReason != "profileDeleted" {
		t.Fatalf("verified absence terminalized owner: lifecycle=%+v err=%v", lifecycle, err)
	}
}

type repairRecordIngestor interface {
	IngestRecord(context.Context, tap.Event) (tap.Outcome, error)
}

type repairAuditIndexer struct{}

func (repairAuditIndexer) Project(ctx context.Context, tx pgx.Tx, event ingestion.SourceRecord) (tap.Outcome, error) {
	_, err := tx.Exec(ctx, `
		INSERT INTO repair_projection_audit(uri,owner_did,action) VALUES($1,$2,$3)
		ON CONFLICT(uri) DO UPDATE SET owner_did=EXCLUDED.owner_did,
			action=EXCLUDED.action,applications=repair_projection_audit.applications+1
	`, event.URI, event.DID, event.Action)
	return tap.Applied(), err
}

func repairIntegrationDispatcher(t *testing.T) *index.TransactionalDispatcher {
	t.Helper()
	dispatcher := index.NewTransactionalDispatcher()
	for _, collection := range repairIntegrationCollections() {
		dispatcher.Register(collection, repairAuditIndexer{})
	}
	return dispatcher
}

func repairIntegrationService(t *testing.T, pool *pgxpool.Pool, participant ownerlifecycle.TransitionParticipant) (*ingestion.Store, *ownerlifecycle.Store, *ingestion.Service) {
	t.Helper()
	return repairIntegrationServiceWithClock(t, pool, participant, time.Now)
}

func repairIntegrationServiceWithClock(t *testing.T, pool *pgxpool.Pool, participant ownerlifecycle.TransitionParticipant, now func() time.Time) (*ingestion.Store, *ownerlifecycle.Store, *ingestion.Service) {
	t.Helper()
	fencer, err := ownerlifecycle.NewFencer(pool, time.Second)
	if err != nil {
		t.Fatalf("new repair owner fencer: %v", err)
	}
	lifecycles, err := ownerlifecycle.NewStore(pool, fencer, now)
	if err != nil {
		t.Fatalf("new repair lifecycle store: %v", err)
	}
	store, err := ingestion.NewStore(pool, now)
	if err != nil {
		t.Fatalf("new repair ingestion store: %v", err)
	}
	if participant == nil {
		participant = func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }
	}
	service, err := ingestion.NewService(ingestion.ServiceConfig{
		Store: store, Lifecycles: lifecycles, ProfileParticipant: participant,
	})
	if err != nil {
		t.Fatalf("new repair ingestion service: %v", err)
	}
	return store, lifecycles, service
}

func seedRepairSource(t *testing.T, ingestor repairRecordIngestor, store *ingestion.Store, dispatcher *index.TransactionalDispatcher, event tap.Event) {
	t.Helper()
	if outcome, err := ingestor.IngestRecord(context.Background(), event); err != nil || outcome.Kind != tap.OutcomeApplied {
		t.Fatalf("seed source %s: outcome=%+v err=%v", event.URI, outcome, err)
	}
	claim := claimOneProjection(t, store, "repair-seed")
	if claim.SourceURI != event.URI {
		t.Fatalf("seed projection claim=%s want=%s", claim.SourceURI, event.URI)
	}
	if err := store.Project(context.Background(), claim, dispatcher.Project); err != nil {
		t.Fatalf("seed projection %s: %v", event.URI, err)
	}
}

func claimRepairRepositoryJob(t *testing.T, store *ingestion.Store) ingestion.RepositoryClaim {
	t.Helper()
	claims, err := store.ClaimRepositoryJobs(context.Background(), ingestion.RepositoryClaimRequest{
		Worker: "repair-integration", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1,
	})
	if err != nil || len(claims) != 1 {
		t.Fatalf("claim repair repository job: claims=%d err=%v", len(claims), err)
	}
	if claims[0].Kind != ingestion.RepositoryJobPDSReconcile {
		t.Fatalf("claimed %s job, want PDS reconciliation", claims[0].Kind)
	}
	return claims[0]
}

func assertRepairProjection(t *testing.T, pool interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, uri syntax.ATURI, action string, owner syntax.DID) {
	t.Helper()
	var gotAction string
	var gotOwner syntax.DID
	var applications int
	if err := pool.QueryRow(context.Background(), `SELECT action,owner_did,applications FROM repair_projection_audit WHERE uri=$1`, uri).Scan(&gotAction, &gotOwner, &applications); err != nil {
		t.Fatalf("read repair projection %s: %v", uri, err)
	}
	if gotAction != action || gotOwner != owner || applications != 1 {
		t.Fatalf("repair projection %s = %s/%s/%d", uri, gotAction, gotOwner, applications)
	}
}

func assertRepairLifecycleAndWork(t *testing.T, lifecycles *ownerlifecycle.Store, pool interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, owner syntax.DID, state ownerlifecycle.State, work string) {
	t.Helper()
	lifecycle, err := lifecycles.Get(context.Background(), owner)
	if err != nil || lifecycle.State != state {
		t.Fatalf("owner lifecycle=%+v want=%s err=%v", lifecycle, state, err)
	}
	var got string
	if err := pool.QueryRow(context.Background(), `SELECT state FROM repair_member_work WHERE owner_did=$1`, owner).Scan(&got); err != nil || got != work {
		t.Fatalf("member work=%q want=%q err=%v", got, work, err)
	}
}

type repairFixture struct {
	collection syntax.NSID
	rkey       syntax.RecordKey
	uri        syntax.ATURI
	cid        syntax.CID
	record     json.RawMessage
}

func (record repairFixture) event(id uint64, revision syntax.TID, action string) tap.Event {
	event := tap.Event{ID: id, URI: record.uri, DID: record.uri.Authority().DID(), Collection: record.collection, Rkey: record.rkey, Rev: revision, Action: action}
	if action != "delete" {
		event.CID, event.Record = record.cid, record.record
	}
	return event
}

func repairFixtureRkey(collection syntax.NSID, index int) syntax.RecordKey {
	if collection == "social.craftsky.actor.profile" || collection == "social.craftsky.business.profile" || collection == "app.bsky.actor.profile" {
		return "self"
	}
	return syntax.RecordKey(syntax.NewTIDFromInteger(uint64(index + 1000)).String())
}

func repairFixtureRecord(owner syntax.DID, collection syntax.NSID, rkey syntax.RecordKey, value string) repairFixture {
	created := "2026-09-03T12:00:00Z"
	record := map[string]any{"$type": collection.String()}
	switch collection {
	case "social.craftsky.actor.profile":
		record["crafts"] = []string{value}
	case "social.craftsky.feed.post":
		record["text"], record["sponsored"], record["createdAt"] = value, false, created
	case "social.craftsky.feed.like", "social.craftsky.feed.repost":
		record["subject"] = map[string]any{"uri": "at://did:plc:subject/social.craftsky.feed.post/3subject0000", "cid": "bafysubject"}
		record["createdAt"] = created
	case "social.craftsky.business.profile":
		record["tagline"] = value
	case "social.craftsky.business.event":
		record["name"], record["startsAt"], record["endsAt"], record["createdAt"] = value, created, "2026-09-03T13:00:00Z", created
		record["roles"] = []string{"vendor"}
	case "app.bsky.actor.profile":
		record["displayName"] = value
	case "app.bsky.graph.follow", "app.bsky.graph.block":
		record["subject"], record["createdAt"] = "did:plc:subject", created
		if value == "updated" {
			record["subject"] = "did:plc:updated"
		}
	}
	encoded, _ := json.Marshal(record)
	return repairFixture{
		collection: collection, rkey: rkey,
		uri: syntax.ATURI("at://" + owner.String() + "/" + collection.String() + "/" + rkey.String()),
		cid: repairFixtureCID(encoded), record: encoded,
	}
}

func repairFixtureCID(encoded []byte) syntax.CID {
	block, _ := repairFixtureBlock(encoded)
	return syntax.CID(block.Cid().String())
}

func fetchSignedRepairSnapshot(t *testing.T, did syntax.DID, revision syntax.TID, records []repairFixture) ingestion.VerifiedRepositorySnapshot {
	t.Helper()
	key := repairSnapshotKey(t)
	body := buildSignedRepairCAR(t, did, revision, key, records)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/xrpc/com.atproto.sync.getRepo" || r.URL.Query().Get("did") != did.String() {
			t.Errorf("unexpected getRepo request %s %s", r.Method, r.URL.String())
		}
		w.Header().Set("Content-Type", "application/vnd.ipld.car")
		_, _ = w.Write(body)
	}))
	t.Cleanup(server.Close)
	public, err := key.PublicKey()
	if err != nil {
		t.Fatalf("snapshot public key: %v", err)
	}
	directory := repairDirectoryFunc(func(context.Context, syntax.DID) (*identity.Identity, error) {
		return &identity.Identity{
			DID:      did,
			Keys:     map[string]identity.VerificationMethod{"atproto": {Type: "Multikey", PublicKeyMultibase: public.Multibase()}},
			Services: map[string]identity.ServiceEndpoint{"atproto_pds": {Type: "AtprotoPersonalDataServer", URL: server.URL}},
		}, nil
	})
	fetcher, err := ingestion.NewDiskRepositorySnapshotFetcher(directory, server.Client())
	if err != nil {
		t.Fatalf("new snapshot fetcher: %v", err)
	}
	registry := repairRegistry(repairIntegrationCollections())
	snapshot, err := fetcher.Fetch(context.Background(), did, registry)
	if err != nil {
		t.Fatalf("fetch signed repair snapshot: %v: %v", err, errors.Unwrap(err))
	}
	t.Cleanup(func() {
		if err := snapshot.Close(); err != nil {
			t.Errorf("close signed repair snapshot: %v", err)
		}
	})
	return snapshot
}

func buildSignedRepairCAR(t *testing.T, did syntax.DID, revision syntax.TID, key atcrypto.PrivateKey, records []repairFixture) []byte {
	t.Helper()
	ctx := context.Background()
	store := blockstore.NewBlockstore(datastore.NewMapDatastore())
	tree := mst.NewEmptyTree()
	blockCIDs := make([]cid.Cid, 0, len(records)+8)
	for _, record := range records {
		block, err := repairFixtureBlock(record.record)
		if err != nil {
			t.Fatalf("encode repair record %s: %v", record.uri, err)
		}
		if err := store.Put(ctx, block); err != nil {
			t.Fatalf("store repair record: %v", err)
		}
		blockCIDs = append(blockCIDs, block.Cid())
		if _, err := tree.Insert([]byte(record.collection.String()+"/"+record.rkey.String()), block.Cid()); err != nil {
			t.Fatalf("insert repair MST record: %v", err)
		}
	}
	walked := 0
	if err := tree.Walk(func([]byte, cid.Cid) error { walked++; return nil }); err != nil || walked != len(records) {
		t.Fatalf("repair fixture MST records=%d want=%d err=%v", walked, len(records), err)
	}
	dataRoot, err := writeCompleteRepairMST(ctx, store, tree.Root, &blockCIDs)
	if err != nil {
		t.Fatalf("write repair MST: %v", err)
	}
	commit := atrepo.Commit{DID: did.String(), Version: atrepo.ATPROTO_REPO_VERSION, Data: *dataRoot, Rev: revision.String()}
	if err := commit.Sign(key); err != nil {
		t.Fatalf("sign repair commit: %v", err)
	}
	var commitBytes bytes.Buffer
	if err := commit.MarshalCBOR(&commitBytes); err != nil {
		t.Fatalf("marshal repair commit: %v", err)
	}
	commitCID, err := cid.Prefix{Version: 1, Codec: cid.DagCBOR, MhType: 0x12, MhLength: -1}.Sum(commitBytes.Bytes())
	if err != nil {
		t.Fatalf("CID repair commit: %v", err)
	}
	commitBlock, err := blocks.NewBlockWithCid(commitBytes.Bytes(), commitCID)
	if err != nil {
		t.Fatalf("build repair commit block: %v", err)
	}
	if err := store.Put(ctx, commitBlock); err != nil {
		t.Fatalf("store repair commit: %v", err)
	}
	var output bytes.Buffer
	if err := car.WriteHeader(&car.CarHeader{Roots: []cid.Cid{commitBlock.Cid()}, Version: 1}, &output); err != nil {
		t.Fatalf("write repair CAR header: %v", err)
	}
	all := blockCIDs
	slices.SortFunc(all, func(a, b cid.Cid) int { return strings.Compare(a.String(), b.String()) })
	all = slices.CompactFunc(all, func(a, b cid.Cid) bool { return a.Equals(b) })
	all = append([]cid.Cid{commitBlock.Cid()}, all...)
	for _, blockCID := range all {
		block, err := store.Get(ctx, blockCID)
		if err != nil {
			t.Fatalf("load repair CAR block %s: %v", blockCID, err)
		}
		if err := carutil.LdWrite(&output, blockCID.Bytes(), block.RawData()); err != nil {
			t.Fatalf("write repair CAR block %s: %v", blockCID, err)
		}
	}
	loadedCommit, loadedRepo, err := atrepo.LoadRepoFromCAR(ctx, bytes.NewReader(output.Bytes()))
	if err != nil {
		t.Fatalf("load generated repair CAR: %v", err)
	}
	loaded := 0
	if err := loadedRepo.MST.Walk(func([]byte, cid.Cid) error { loaded++; return nil }); err != nil || loaded != len(records) {
		t.Fatalf("generated repair CAR records=%d want=%d commit=%s err=%v", loaded, len(records), loadedCommit.Rev, err)
	}
	return output.Bytes()
}

func writeCompleteRepairMST(ctx context.Context, store blockstore.Blockstore, node *mst.Node, blockCIDs *[]cid.Cid) (*cid.Cid, error) {
	if node == nil {
		return nil, errors.New("nil repair MST node")
	}
	for i := range node.Entries {
		entry := &node.Entries[i]
		if entry.Child == nil {
			continue
		}
		childCID, err := writeCompleteRepairMST(ctx, store, entry.Child, blockCIDs)
		if err != nil {
			return nil, err
		}
		entry.ChildCID = childCID
	}
	nodeData := node.NodeData()
	encoded, nodeCID, err := nodeData.Bytes()
	if err != nil {
		return nil, err
	}
	block, err := blocks.NewBlockWithCid(encoded, *nodeCID)
	if err != nil {
		return nil, err
	}
	if err := store.Put(ctx, block); err != nil {
		return nil, err
	}
	*blockCIDs = append(*blockCIDs, *nodeCID)
	return nodeCID, nil
}

func repairFixtureBlock(raw []byte) (blocks.Block, error) {
	builder := basicnode.Prototype.Any.NewBuilder()
	if err := dagjson.Decode(builder, bytes.NewReader(raw)); err != nil {
		return nil, err
	}
	var encoded bytes.Buffer
	if err := dagcbor.Encode(builder.Build(), &encoded); err != nil {
		return nil, err
	}
	recordCID, err := cid.Prefix{Version: 1, Codec: cid.DagCBOR, MhType: 0x12, MhLength: -1}.Sum(encoded.Bytes())
	if err != nil {
		return nil, err
	}
	return blocks.NewBlockWithCid(encoded.Bytes(), recordCID)
}

func repairSnapshotKey(t *testing.T) atcrypto.PrivateKey {
	t.Helper()
	raw := make([]byte, 32)
	raw[len(raw)-1] = 7
	key, err := atcrypto.ParsePrivateBytesP256(raw)
	if err != nil {
		t.Fatalf("parse repair snapshot key: %v", err)
	}
	return key
}

type repairDirectoryFunc func(context.Context, syntax.DID) (*identity.Identity, error)

func (resolve repairDirectoryFunc) LookupDID(ctx context.Context, did syntax.DID) (*identity.Identity, error) {
	return resolve(ctx, did)
}
func (repairDirectoryFunc) LookupHandle(context.Context, syntax.Handle) (*identity.Identity, error) {
	return nil, errors.New("unexpected handle lookup")
}
func (repairDirectoryFunc) Lookup(context.Context, syntax.AtIdentifier) (*identity.Identity, error) {
	return nil, errors.New("unexpected identifier lookup")
}
func (repairDirectoryFunc) Purge(context.Context, syntax.AtIdentifier) error { return nil }

type repairRegistry []syntax.NSID

func (registry repairRegistry) Collections() []syntax.NSID {
	return append([]syntax.NSID(nil), registry...)
}

func repairIntegrationCollections() []syntax.NSID {
	return []syntax.NSID{
		"social.craftsky.actor.profile", "social.craftsky.feed.post", "social.craftsky.feed.like",
		"social.craftsky.feed.repost", "social.craftsky.business.profile", "social.craftsky.business.event",
		"app.bsky.actor.profile", "app.bsky.graph.follow", "app.bsky.graph.block",
	}
}
