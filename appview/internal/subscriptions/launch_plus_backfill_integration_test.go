package subscriptions

import (
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/testdb"
)

func TestLaunchPlusBackfillPreviewsQueuesAndPreservesSignupSlots(t *testing.T) {
	f := newLaunchPlusFixture(t)
	ctx := t.Context()
	const (
		existing       syntax.DID = "did:plc:launch-backfill-existing"
		billed         syntax.DID = "did:plc:launch-backfill-billed"
		departed       syntax.DID = "did:plc:launch-backfill-departed"
		withoutProfile syntax.DID = "did:plc:launch-backfill-no-profile"
		newSignup      syntax.DID = "did:plc:launch-backfill-new"
	)
	testdb.InsertActiveOwners(t, f.pool, existing, billed, departed, withoutProfile, newSignup)
	if _, err := f.pool.Exec(ctx, `UPDATE owner_lifecycles
		SET created_at=CASE WHEN owner_did=$1 THEN $2::timestamptz ELSE $2::timestamptz-interval '1 day' END`,
		newSignup, f.startsAt); err != nil {
		t.Fatal(err)
	}
	if _, err := f.pool.Exec(ctx, `INSERT INTO craftsky_profiles(did, record_cid)
		SELECT owner, 'launch-backfill-test' FROM unnest($1::text[]) AS owner`,
		[]syntax.DID{existing, billed, departed, newSignup}); err != nil {
		t.Fatal(err)
	}
	if _, err := f.owners.Transition(ctx, ownerlifecycle.TransitionRequest{
		Owner: departed, ExpectedGeneration: 1, To: ownerlifecycle.StateDeparted, Reason: "testDeparture",
	}); err != nil {
		t.Fatal(err)
	}
	account, _, err := f.store.EnsureAccount(ctx, billed)
	if err != nil {
		t.Fatal(err)
	}

	preview, err := BackfillLaunchPlus(ctx, f.pool, launchTestProject, f.startsAt, false)
	if err != nil || preview.Candidates != 2 || preview.Queued != 0 {
		t.Fatalf("launch Plus preview = %+v, err=%v", preview, err)
	}
	var accounts, grants int
	if err := f.pool.QueryRow(ctx, `SELECT (SELECT count(*) FROM billing_accounts),
		(SELECT count(*) FROM billing_launch_plus_grants)`).Scan(&accounts, &grants); err != nil || accounts != 1 || grants != 0 {
		t.Fatalf("preview left %d billing accounts and %d grants, err=%v", accounts, grants, err)
	}

	applied, err := BackfillLaunchPlus(ctx, f.pool, launchTestProject, f.startsAt, true)
	if err != nil || applied.Candidates != 2 || applied.Queued != 2 {
		t.Fatalf("launch Plus apply = %+v, err=%v", applied, err)
	}
	if len(f.provider.listedCustomers) != 0 || f.provider.grantCalls != 0 {
		t.Fatal("backfill performed synchronous RevenueCat I/O")
	}
	billedAfter, err := f.store.OwnerAccount(ctx, billed)
	if err != nil || billedAfter.RevenueCatAppUserID != account.RevenueCatAppUserID {
		t.Fatalf("backfill failed to preserve the existing billing identity, err=%v", err)
	}
	var earliestExpiry, latestExpiry time.Time
	var occupiedSlots, correctOwners int
	var allExpiriesCorrect bool
	if err := f.pool.QueryRow(ctx, `SELECT count(slot), count(*) FILTER (WHERE owner_did=ANY($1)),
		min(expires_at), max(expires_at), bool_and(expires_at =
			date_trunc('milliseconds', (offer.next_attempt_at AT TIME ZONE 'UTC') + interval '6 months') AT TIME ZONE 'UTC')
		FROM billing_launch_plus_grants offer JOIN billing_accounts account ON account.id=offer.billing_account_id`,
		[]syntax.DID{existing, billed}).Scan(&occupiedSlots, &correctOwners, &earliestExpiry, &latestExpiry, &allExpiriesCorrect); err != nil ||
		occupiedSlots != 0 || correctOwners != 2 || !allExpiriesCorrect {
		t.Fatalf("backfill reserved %d signup slots for %d eligible owners, six-month expiries=%t, err=%v",
			occupiedSlots, correctOwners, allExpiriesCorrect, err)
	}

	repeated, err := BackfillLaunchPlus(ctx, f.pool, launchTestProject, f.startsAt, true)
	if err != nil || repeated.Candidates != 0 || repeated.Queued != 0 {
		t.Fatalf("launch Plus rerun = %+v, err=%v", repeated, err)
	}
	var rerunEarliest, rerunLatest time.Time
	if err := f.pool.QueryRow(ctx, `SELECT min(expires_at), max(expires_at) FROM billing_launch_plus_grants`).Scan(&rerunEarliest, &rerunLatest); err != nil ||
		!earliestExpiry.Equal(rerunEarliest) || !latestExpiry.Equal(rerunLatest) {
		t.Fatalf("backfill rerun changed the original expiry dates, err=%v", err)
	}

	offer := f.offer()
	f.provider.grantVisible = true
	for range 2 {
		if processed, err := offer.ProcessBatch(ctx); err != nil || processed != 1 {
			t.Fatalf("worker processed %d backfill grants, err=%v", processed, err)
		}
	}
	if err := f.pool.QueryRow(ctx, `SELECT count(*) FROM billing_launch_plus_grants WHERE granted_at IS NOT NULL`).Scan(&grants); err != nil || grants != 2 {
		t.Fatalf("worker confirmed %d backfill grants, err=%v", grants, err)
	}
	if err := f.reserve(ctx, offer, newSignup); err != nil {
		t.Fatal(err)
	}
	var firstSignup syntax.DID
	if err := f.pool.QueryRow(ctx, `SELECT account.owner_did FROM billing_launch_plus_grants offer
		JOIN billing_accounts account ON account.id=offer.billing_account_id WHERE offer.slot=1`).Scan(&firstSignup); err != nil || firstSignup != newSignup {
		t.Fatalf("first signup slot belongs to %q, err=%v", firstSignup, err)
	}
}
