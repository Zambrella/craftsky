package subscriptions

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/testdb"
)

func TestOwnerStateReadsOneCommittedReconciliationSnapshot(t *testing.T) {
	migration, err := os.ReadFile("../../migrations/000076_subscription_accounts.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSubscriptionAccessSchema(t, string(migration)+`ALTER TABLE provider_subscriptions ADD COLUMN pending_mapped_tier TEXT;`)
	ctx := t.Context()
	store := NewStore(pool)
	owner := syntax.DID("did:plc:snapshot-owner")
	account, _, err := store.EnsureAccount(ctx, owner)
	if err != nil {
		t.Fatal(err)
	}
	// Commit the new generation after the first owner-state query reads the
	// account, but before the following queries read the subscription rows.
	db := ownerStateQueryHook{pool, func() {
		_, err := pool.Exec(ctx, `
			WITH reconciled AS (
				UPDATE billing_accounts SET reconciled_generation=requested_generation,reconciled_at=now() WHERE id=$1 RETURNING id
			)
			INSERT INTO provider_subscriptions(billing_account_id,project_id,revenuecat_subscription_id,product_id,app_id,store,environment,status,gives_access,mapped_tier,accepted_generation)
			SELECT id,'project','provider-subscription','plus','app','app_store','production','active',true,'plus',1 FROM reconciled
		`, account.ID)
		if err != nil {
			t.Fatal(err)
		}
	}}
	state, err := store.ownerStateUsing(ctx, db, owner, time.Now())
	if err != nil || !state.ReconciliationStale || len(state.Subscriptions) != 0 {
		t.Fatalf("initial read: stale=%t subscriptions=%d err=%v", state.ReconciliationStale, len(state.Subscriptions), err)
	}
	state, err = store.OwnerState(ctx, owner, time.Now())
	if err != nil || state.ReconciliationStale || len(state.Subscriptions) != 1 {
		t.Fatalf("next read: stale=%t subscriptions=%d err=%v", state.ReconciliationStale, len(state.Subscriptions), err)
	}
}

type ownerStateQueryHook struct {
	billingStateBeginner
	afterFirstScan func()
}

func (b ownerStateQueryHook) BeginTx(ctx context.Context, opts pgx.TxOptions) (pgx.Tx, error) {
	tx, err := b.billingStateBeginner.BeginTx(ctx, opts)
	if err != nil {
		return nil, err
	}
	return &ownerStateHookTx{tx, b.afterFirstScan}, nil
}

type ownerStateHookTx struct {
	pgx.Tx
	afterFirstScan func()
}

func (tx *ownerStateHookTx) QueryRow(ctx context.Context, query string, args ...any) pgx.Row {
	row := tx.Tx.QueryRow(ctx, query, args...)
	if hook := tx.afterFirstScan; hook != nil {
		tx.afterFirstScan = nil
		return ownerStateHookRow{row, hook}
	}
	return row
}

type ownerStateHookRow struct {
	pgx.Row
	afterScan func()
}

func (r ownerStateHookRow) Scan(dest ...any) error {
	if err := r.Row.Scan(dest...); err != nil {
		return err
	}
	r.afterScan()
	return nil
}
