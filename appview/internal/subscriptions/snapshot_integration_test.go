package subscriptions

import (
	"context"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/testdb"
)

func TestApplyCompleteSnapshotsIsFencedIdempotentAndFailClosed(t *testing.T) {
	migration, err := os.ReadFile("../../migrations/000076_subscription_accounts.up.sql")
	migration = append(migration, []byte(`ALTER TABLE provider_subscriptions ADD COLUMN pending_mapped_tier TEXT;`)...)
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSubscriptionAccessSchema(t, string(migration)+`CREATE TABLE profile_pins(owner_did TEXT, slot TEXT);`)
	observer := &recordingBillingObserver{}
	store := NewStore(pool, observer)
	ctx := context.Background()
	account, _, err := store.EnsureAccount(ctx, syntax.DID("did:plc:snapshot-owner"))
	if err != nil {
		t.Fatal(err)
	}
	catalog, err := NewCatalog(CatalogConfig{
		ProjectID: "proj-production",
		AppIDs:    []string{"app-ios"},
		Products: map[string]ProductMapping{
			"prod-plus":     {AppID: "app-ios", Tier: TierPlus},
			"prod-business": {AppID: "app-ios", Tier: TierBusiness},
			"prod-bad-app":  {AppID: "app-unconfigured", Tier: TierPlus},
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	claim := func(generation int64) SnapshotClaim {
		t.Helper()
		token := uuid.New()
		_, err := pool.Exec(ctx, `
			UPDATE billing_accounts
			SET requested_generation=GREATEST(requested_generation,$2),
				claimed_generation=$2, lease_token=$3,
				lease_expires_at=now()+interval '1 minute', reconciliation_requested_at=now()
			WHERE id=$1
		`, account.ID, generation, token)
		if err != nil {
			t.Fatal(err)
		}
		return SnapshotClaim{BillingAccountID: account.ID, Generation: generation, LeaseToken: token}
	}

	periodEnd := time.Date(2026, 10, 1, 0, 0, 0, 0, time.UTC)
	first := CompleteSnapshot{Complete: true, Subscriptions: []ProviderSubscriptionSnapshot{
		{ID: "sub-plus-old", ProductID: "prod-plus", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true, CurrentPeriodEndsAt: &periodEnd},
	}}
	if err := store.ApplySnapshot(ctx, claim(1), first, catalog); err != nil {
		t.Fatalf("apply first snapshot: %v", err)
	}
	beneficiary := account.OwnerDID

	second := CompleteSnapshot{Complete: true, Subscriptions: []ProviderSubscriptionSnapshot{
		{ID: "sub-plus-old", ProductID: "prod-plus", Store: "app_store", Environment: "production", Status: "expired"},
		{ID: "sub-business-new", ProductID: "prod-business", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true},
		{ID: "sub-sandbox", ProductID: "prod-plus", Store: "app_store", Environment: "sandbox", Status: "active", GivesAccess: true},
		{ID: "sub-unknown", ProductID: "prod-unknown", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true},
		{ID: "sub-bad-app", ProductID: "prod-bad-app", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true},
	}}
	if err := store.ApplySnapshot(ctx, claim(2), second, catalog); err != nil {
		t.Fatalf("apply second snapshot: %v", err)
	}
	if access, err := store.SelfAccess(ctx, beneficiary, time.Now()); err != nil || access.EffectiveTier != TierBusiness {
		t.Fatalf("live Business with active Apple sandbox Plus = %+v, error %v", access, err)
	}
	if err := store.ApplySnapshot(ctx, SnapshotClaim{BillingAccountID: account.ID, Generation: 1, LeaseToken: uuid.New()}, first, catalog); !errors.Is(err, ErrStaleSnapshot) {
		t.Fatalf("older snapshot error = %v, want ErrStaleSnapshot", err)
	}

	var assigned *string
	var givesAccess bool
	if err := pool.QueryRow(ctx, `
		SELECT license.assigned_did, subscription.gives_access
		FROM billing_licenses license
		JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
		WHERE subscription.revenuecat_subscription_id='sub-plus-old'
	`).Scan(&assigned, &givesAccess); err != nil {
		t.Fatal(err)
	}
	if assigned != nil || givesAccess {
		t.Fatalf("dormant same-ID assignment = %v, access=%t", assigned, givesAccess)
	}
	if err := pool.QueryRow(ctx, `
		SELECT assigned_did FROM billing_licenses license
		JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
		WHERE subscription.revenuecat_subscription_id='sub-business-new'
	`).Scan(&assigned); err != nil || assigned == nil || *assigned != beneficiary.String() {
		t.Fatalf("live subscription assignment = %v, error %v; want %s", assigned, err, beneficiary)
	}
	var unsupportedLicenses int
	if err := pool.QueryRow(ctx, `
		SELECT count(*) FROM billing_licenses license
		JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
		WHERE subscription.revenuecat_subscription_id IN ('sub-unknown','sub-bad-app')
	`).Scan(&unsupportedLicenses); err != nil || unsupportedLicenses != 0 {
		t.Fatalf("unsupported production licenses = %d, error %v", unsupportedLicenses, err)
	}

	recovery := first
	if err := store.ApplySnapshot(ctx, claim(3), recovery, catalog); err != nil {
		t.Fatal(err)
	}
	if err := pool.QueryRow(ctx, `
		SELECT license.assigned_did, subscription.gives_access
		FROM billing_licenses license
		JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
		WHERE subscription.revenuecat_subscription_id='sub-plus-old'
	`).Scan(&assigned, &givesAccess); err != nil || assigned == nil || *assigned != beneficiary.String() || !givesAccess {
		t.Fatalf("same-ID recovery assignment = %v, access=%t, error=%v", assigned, givesAccess, err)
	}

	duplicate := CompleteSnapshot{Complete: true, Subscriptions: []ProviderSubscriptionSnapshot{
		first.Subscriptions[0],
		{ID: "sub-plus-extra", ProductID: "prod-plus", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true},
	}}
	if err := store.ApplySnapshot(ctx, claim(4), duplicate, catalog); err != nil {
		t.Fatal(err)
	}
	var assignable bool
	var anomaly string
	if err := pool.QueryRow(ctx, `
		SELECT license.assignable, license.anomaly FROM billing_licenses license
		JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
		WHERE subscription.revenuecat_subscription_id='sub-plus-extra'
	`).Scan(&assignable, &anomaly); err != nil || assignable || anomaly != "same_tier_duplicate" {
		t.Fatalf("duplicate decision = assignable %t anomaly %q error %v", assignable, anomaly, err)
	}

	crossTier := CompleteSnapshot{Complete: true, Subscriptions: []ProviderSubscriptionSnapshot{
		{ID: "sub-plus-old", ProductID: "prod-plus", PendingProductID: "prod-business", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true},
		{ID: "sub-business-new", ProductID: "prod-business", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true},
	}}
	if err := store.ApplySnapshot(ctx, claim(5), crossTier, catalog); err != nil {
		t.Fatal(err)
	}
	var crossTierCount int
	if err := pool.QueryRow(ctx, `
		SELECT count(*) FROM billing_licenses license
		JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
		WHERE subscription.revenuecat_subscription_id IN ('sub-plus-old','sub-business-new')
		  AND license.assignable=false AND license.anomaly='cross_tier_conflict'
	`).Scan(&crossTierCount); err != nil || crossTierCount != 2 {
		t.Fatalf("cross-tier contained licenses = %d, error %v", crossTierCount, err)
	}

	for generation, unsupported := range []ProviderSubscriptionSnapshot{
		{ID: "sub-plus-old", ProductID: "prod-unknown", Store: "app_store", Environment: "production", Status: "active", GivesAccess: true},
		{ID: "sub-plus-old", ProductID: "prod-plus", Store: "test_store", Environment: "sandbox", Status: "active", GivesAccess: true},
	} {
		if err := store.ApplySnapshot(ctx, claim(int64(generation+6)), CompleteSnapshot{
			Complete: true, Subscriptions: []ProviderSubscriptionSnapshot{unsupported},
		}, catalog); err != nil {
			t.Fatalf("apply previously licensed unsupported snapshot: %v", err)
		}
		access, err := store.SelfAccess(ctx, beneficiary, time.Now())
		if err != nil {
			t.Fatal(err)
		}
		if access.EffectiveTier != TierFree || access.GivesAccess {
			t.Fatalf("unsupported assigned access = %+v, want free with dormant Plus assignment", access)
		}
		var productID, environment, providerAnomaly string
		if err := pool.QueryRow(ctx, `
			SELECT subscription.product_id,subscription.environment,subscription.anomaly
			FROM provider_subscriptions subscription
			JOIN billing_licenses license ON license.provider_subscription_id=subscription.id
			WHERE subscription.revenuecat_subscription_id='sub-plus-old'
		`).Scan(&productID, &environment, &providerAnomaly); err != nil {
			t.Fatal(err)
		}
		if productID != unsupported.ProductID || environment != unsupported.Environment || providerAnomaly != "unsupported" {
			t.Fatalf("owner-visible unsupported state = %q/%q/%q", productID, environment, providerAnomaly)
		}
	}

	concurrentClaim := claim(8)
	concurrentSnapshot := CompleteSnapshot{Complete: true, Subscriptions: []ProviderSubscriptionSnapshot{first.Subscriptions[0]}}
	results := make(chan error, 2)
	for range 2 {
		go func() { results <- store.ApplySnapshot(ctx, concurrentClaim, concurrentSnapshot, catalog) }()
	}
	var applied, rejected int
	for range 2 {
		err := <-results
		switch {
		case err == nil:
			applied++
		case errors.Is(err, ErrStaleSnapshot):
			rejected++
		default:
			t.Fatalf("concurrent snapshot apply error = %v", err)
		}
	}
	if applied != 1 || rejected != 1 {
		t.Fatalf("concurrent snapshot ordering = applied %d rejected %d, want 1/1", applied, rejected)
	}
	if len(observer.anomalies) != 8 || observer.anomalies[len(observer.anomalies)-1] != 0 {
		t.Fatalf("committed snapshot anomaly observations = %v", observer.anomalies)
	}
}

func TestSnapshotRetiresAbsentBillingWithoutReleasingItsOwnerIdentity(t *testing.T) {
	ctx := t.Context()
	pool := testdb.WithMigratedSchema(t)
	store := NewStore(pool)
	owner := syntax.DID("did:plc:missing-subscription-owner")
	other := syntax.DID("did:plc:missing-subscription-other")
	testdb.InsertActiveOwners(t, pool, owner, other)
	account, _, err := store.EnsureAccount(ctx, owner)
	if err != nil {
		t.Fatal(err)
	}
	catalog, err := NewCatalog(CatalogConfig{
		ProjectID: "project", AppIDs: []string{"apple"},
		Products: map[string]ProductMapping{"prod-plus": {AppID: "apple", Tier: TierPlus}},
	})
	if err != nil {
		t.Fatal(err)
	}
	claim := func() SnapshotClaim {
		t.Helper()
		claim, ok, err := store.ClaimReconciliation(ctx, time.Now().Add(time.Second), time.Minute)
		if err != nil || !ok {
			t.Fatalf("claim reconciliation = %t, error %v", ok, err)
		}
		return claim
	}
	end := time.Now().Add(24 * time.Hour)
	initial := CompleteSnapshot{Complete: true, Subscriptions: []ProviderSubscriptionSnapshot{{
		ID: "sub-plus", ProductID: "prod-plus", Store: "app_store", Environment: "production", Status: "active",
		GivesAccess: true, PendingPayment: true, AutoRenewalStatus: "will_renew", EndsAt: &end,
	}}}
	if err := store.ApplySnapshot(ctx, claim(), initial, catalog); err != nil {
		t.Fatal(err)
	}
	before, err := store.OwnerState(ctx, owner, time.Now())
	if err != nil || !errors.Is(checkoutPreflight(before, time.Now()), ErrSubscriptionAlreadyExists) {
		t.Fatalf("initial checkout preflight = %v, owner read error %v", checkoutPreflight(before, time.Now()), err)
	}
	if err := store.RequestReconciliation(ctx, account.ID, time.Now()); err != nil {
		t.Fatal(err)
	}
	if err := store.ApplySnapshot(ctx, claim(), CompleteSnapshot{Complete: true}, catalog); err != nil {
		t.Fatal(err)
	}
	state, err := store.OwnerState(ctx, owner, time.Now())
	if err != nil || len(state.Subscriptions) != 0 || len(state.Licenses) != 0 || checkoutPreflight(state, time.Now()) != nil {
		t.Fatalf("reconciled checkout state = %+v, error %v", state, err)
	}
	access, err := store.SelfAccess(ctx, owner, time.Now())
	if err != nil || access.AllowsPlus() {
		t.Fatalf("reconciled access = %+v, error %v", access, err)
	}
	if _, _, err := store.EnsureAccount(ctx, other); err != nil {
		t.Fatal(err)
	}
	if err := store.ApplySnapshot(ctx, claim(), initial, catalog); !errors.Is(err, ErrStaleSnapshot) {
		t.Fatalf("apply another owner's provider identity = %v, want stale snapshot", err)
	}

	participant := NewDeletionParticipant()
	if err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		_, err := participant.BeginDeletion(ctx, tx, owner, time.Now())
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if err := store.ApplySnapshot(ctx, claim(), CompleteSnapshot{Complete: true}, catalog); err != nil {
		t.Fatal(err)
	}
	if err := store.RequestReconciliation(ctx, account.ID, time.Now()); err != nil {
		t.Fatal(err)
	}
	confirm := func() error {
		return pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
			closed, err := participant.ConfirmDeletion(ctx, tx, owner, time.Now())
			if err == nil && !closed {
				t.Error("expected a billing account closure")
			}
			return err
		})
	}
	if err := confirm(); !errors.Is(err, ErrProviderBillingMustBeResolved) {
		t.Fatalf("deletion with a newer pending reconciliation = %v", err)
	}
	if err := store.ApplySnapshot(ctx, claim(), CompleteSnapshot{Complete: true}, catalog); err != nil {
		t.Fatal(err)
	}
	if err := confirm(); err != nil {
		t.Fatalf("deletion after the authoritative empty snapshot: %v", err)
	}
	if _, err := pool.Exec(ctx, `UPDATE owner_lifecycles SET state='deleting',generation=2,transitioned_at=now(),updated_at=now() WHERE owner_did=$1`, owner); err != nil {
		t.Fatal(err)
	}
	oldSession := ownerlifecycle.WithExpectedGeneration(ctx, 1)
	if _, _, err := store.EnsureAccount(oldSession, owner); !errors.Is(err, ownerlifecycle.ErrOwnerNotActive) {
		t.Fatalf("stale request after billing closure = %v, want inactive owner", err)
	}
}
