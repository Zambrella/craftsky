package api_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/subscriptions"
	"social.craftsky/appview/internal/testdb"
)

func TestProfilePinMutationRechecksPaidAccessInsideTransaction(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	owner := syntax.DID("did:plc:pin-paid-owner")
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES ($1,'cid')`, owner); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `INSERT INTO owner_lifecycles(owner_did,state,generation,auth_epoch,transition_reason,transitioned_at,created_at,updated_at) VALUES ($1,'active',1,1,'test',now(),now(),now())`, owner); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_posts(uri,did,rkey,cid,text,record,created_at) VALUES ('at://did:plc:pin-paid-owner/social.craftsky.feed.post/post',$1,'post','cid','hello','{}',now())`, owner); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) VALUES ('at://did:plc:pin-paid-owner/social.craftsky.feed.post/post','post','cid','clear')`); err != nil {
		t.Fatal(err)
	}
	store := api.NewProfilePinStore(pool, api.ProfilePinStoreOptions{RequirePlus: true})
	_, err := store.Pin(ctx, owner, owner, "post")
	if !errors.Is(err, subscriptions.ErrFeatureAccessRequired) {
		t.Fatalf("free pin error=%v, want subscription required", err)
	}
	var count int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM profile_pins WHERE owner_did=$1`, owner).Scan(&count); err != nil || count != 0 {
		t.Fatalf("free pin rows=%d, err=%v", count, err)
	}

	t.Run("grant expires while waiting for the target lock", func(t *testing.T) {
		ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
		defer cancel()
		account, _, err := subscriptions.NewStore(pool).EnsureAccount(ctx, owner)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, `
			INSERT INTO billing_promotional_grants (
				billing_account_id, project_id, revenuecat_subscription_id,
				environment, tier, gives_access, expires_at, accepted_generation
			) VALUES ($1, 'project', 'gift', 'production', 'plus', true, now() + interval '1 hour', 1)
		`, account.ID); err != nil {
			t.Fatal(err)
		}
		barrier, err := pool.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = barrier.Rollback(context.Background()) }()
		if _, err := barrier.Exec(ctx, `SELECT uri FROM craftsky_posts WHERE did=$1 FOR UPDATE`, owner); err != nil {
			t.Fatal(err)
		}
		var barrierPID int32
		if err := barrier.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&barrierPID); err != nil {
			t.Fatal(err)
		}
		result := make(chan error, 1)
		go func() {
			_, err := store.Pin(ctx, owner, owner, "post")
			result <- err
		}()
		ticker := time.NewTicker(10 * time.Millisecond)
		defer ticker.Stop()
		for {
			var blocked bool
			if err := pool.QueryRow(ctx, `
				SELECT EXISTS (SELECT FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid)))
			`, barrierPID).Scan(&blocked); err != nil {
				t.Fatal(err)
			}
			if blocked {
				break
			}
			select {
			case err := <-result:
				t.Fatalf("pin returned before waiting on the target: %v", err)
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			case <-ticker.C:
			}
		}
		if _, err := pool.Exec(ctx, `
			UPDATE billing_promotional_grants SET expires_at = now() - interval '1 second'
			WHERE billing_account_id=$1
		`, account.ID); err != nil {
			t.Fatal(err)
		}
		if err := barrier.Commit(ctx); err != nil {
			t.Fatal(err)
		}
		if err := <-result; !errors.Is(err, subscriptions.ErrFeatureAccessRequired) {
			t.Fatalf("pin error=%v, want subscription required", err)
		}
		var count int
		if err := pool.QueryRow(ctx, `SELECT count(*) FROM profile_pins WHERE owner_did=$1`, owner).Scan(&count); err != nil || count != 0 {
			t.Fatalf("expired pin rows=%d, err=%v", count, err)
		}
	})
}

func TestProfilePinPermanentDeleteAndMembershipCascades(t *testing.T) {
	migration, err := testdb.ReadMigration("000035_profile_pins.up.sql")
	if err != nil {
		t.Fatalf("read profile pin migration: %v", err)
	}
	pool := testdb.WithSchema(t, postStoreDDL+string(migration))
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	owner := syntax.DID("did:plc:alice")
	seedMember(t, pool, owner.String())
	standardURI := seedPost(t, pool, owner.String(), "standard", "Standard", time.Now())
	projectURI := seedPost(t, pool, owner.String(), "project", "Project", time.Now())
	seedProjectMaterialization(t, pool, projectURI, "social.craftsky.feed.defs#knitting", "Project")
	store := api.NewProfilePinStore(pool)
	if _, err := store.Pin(ctx, owner, owner, syntax.RecordKey("standard")); err != nil {
		t.Fatalf("pin standard: %v", err)
	}
	if _, err := store.Pin(ctx, owner, owner, syntax.RecordKey("project")); err != nil {
		t.Fatalf("pin project: %v", err)
	}

	if _, err := pool.Exec(ctx, `DELETE FROM craftsky_posts WHERE uri = $1`, standardURI); err != nil {
		t.Fatalf("delete standard target: %v", err)
	}
	afterTargetDelete, err := store.Read(ctx, owner)
	if err != nil {
		t.Fatalf("read after target delete: %v", err)
	}
	if afterTargetDelete.StandardPostURI != nil || afterTargetDelete.ProjectPostURI == nil || afterTargetDelete.ProjectPostURI.String() != projectURI {
		t.Fatalf("state after target delete = %+v", afterTargetDelete)
	}

	if _, err := pool.Exec(ctx, `DELETE FROM craftsky_profiles WHERE did = $1`, owner); err != nil {
		t.Fatalf("delete owner membership: %v", err)
	}
	afterMembershipDelete, err := store.Read(ctx, owner)
	if err != nil {
		t.Fatalf("read after membership delete: %v", err)
	}
	if afterMembershipDelete.StandardPostURI != nil || afterMembershipDelete.ProjectPostURI != nil {
		t.Fatalf("state after membership delete = %+v", afterMembershipDelete)
	}
}
