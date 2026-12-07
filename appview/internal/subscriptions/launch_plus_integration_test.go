package subscriptions

import (
	"context"
	"errors"
	"fmt"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/testdb"
)

const (
	launchTestProject     = "project"
	launchTestEntitlement = "entl-launch-plus"
)

type launchPlusTestProvider struct {
	listedCustomers []uuid.UUID
	grantCalls      int
	grantCustomer   uuid.UUID
	entitlement     string
	expiresAt       time.Time
	grantVisible    bool
	grantError      error
	validationError error
}

func (p *launchPlusTestProvider) ValidateLaunchPlusEntitlement(context.Context, string) error {
	return p.validationError
}

func (p *launchPlusTestProvider) ListCustomerSubscriptions(_ context.Context, customer uuid.UUID) (CompleteSnapshot, error) {
	p.listedCustomers = append(p.listedCustomers, customer)
	snapshot := CompleteSnapshot{Complete: true}
	if p.grantVisible && p.grantCustomer == customer {
		grant := promotionalSnapshot(TierPlus, &p.expiresAt)
		grant.Entitlements[0].ID = p.entitlement
		snapshot.Subscriptions = []ProviderSubscriptionSnapshot{grant}
	}
	return snapshot, nil
}

func (p *launchPlusTestProvider) GrantPromotionalEntitlement(_ context.Context, customer uuid.UUID, entitlement string, expiresAt time.Time) error {
	p.grantCalls++
	p.grantCustomer = customer
	p.entitlement = entitlement
	p.expiresAt = expiresAt
	return p.grantError
}

type launchPlusFixture struct {
	pool     *pgxpool.Pool
	store    *Store
	owners   *ownerlifecycle.Store
	provider *launchPlusTestProvider
	catalog  *Catalog
	startsAt time.Time
	now      time.Time
}

func newLaunchPlusFixture(t *testing.T) *launchPlusFixture {
	t.Helper()
	pool := testdb.WithMigratedSchema(t)
	// Put the injected worker clock just after fixture rows that default to DB now().
	now := time.Now().UTC().Truncate(time.Millisecond).Add(time.Minute)
	f := &launchPlusFixture{
		pool: pool, store: NewStore(pool), provider: &launchPlusTestProvider{},
		startsAt: now.Add(-time.Hour), now: now,
	}
	fencer, err := ownerlifecycle.NewFencer(pool, 5*time.Second)
	if err != nil {
		t.Fatal(err)
	}
	f.owners, err = ownerlifecycle.NewStore(pool, fencer, f.clock)
	if err != nil {
		t.Fatal(err)
	}
	f.catalog, err = NewCatalog(CatalogConfig{ProjectID: launchTestProject})
	if err != nil {
		t.Fatal(err)
	}
	return f
}

func (f *launchPlusFixture) clock() time.Time { return f.now }

func (f *launchPlusFixture) offer() *LaunchPlus {
	return NewLaunchPlus(f.store, f.owners, f.provider, f.catalog, f.startsAt, launchTestEntitlement, f.clock)
}

func (f *launchPlusFixture) reserve(ctx context.Context, offer *LaunchPlus, owner syntax.DID) error {
	ctx = ownerlifecycle.WithExpectedGeneration(ctx, 1)
	return pgx.BeginFunc(ctx, f.pool, func(tx pgx.Tx) error {
		if err := ownerlifecycle.GuardPrivateMutationTx(ctx, tx, owner, nil); err != nil {
			return err
		}
		return offer.Reserve(ctx, tx, owner)
	})
}

func TestLaunchPlusReservesAtMostFirstThousandAccounts(t *testing.T) {
	f := newLaunchPlusFixture(t)
	offer := f.offer()
	const first = 997
	owners := make([]syntax.DID, first+8)
	for i := range owners {
		owners[i] = syntax.DID(fmt.Sprintf("did:plc:launch-plus-%04d", i))
	}
	testdb.InsertActiveOwners(t, f.pool, owners...)
	for _, owner := range owners[:first] {
		if err := f.reserve(t.Context(), offer, owner); err != nil {
			t.Fatal(err)
		}
	}
	if err := f.reserve(t.Context(), offer, owners[0]); err != nil {
		t.Fatal(err)
	}
	start := make(chan struct{})
	concurrentOwners := append(owners[first:], owners[first])
	results := make(chan error, len(concurrentOwners))
	for _, owner := range concurrentOwners {
		go func() {
			<-start
			results <- f.reserve(t.Context(), offer, owner)
		}()
	}
	close(start)
	for range concurrentOwners {
		if err := <-results; err != nil {
			t.Fatal(err)
		}
	}
	var total, earlier, uniqueOwners, firstSlot, lastSlot int
	if err := f.pool.QueryRow(t.Context(), `
		SELECT count(*), count(*) FILTER (WHERE allocation.slot <= $1
			AND account.owner_did = 'did:plc:launch-plus-' || lpad((allocation.slot - 1)::text, 4, '0')),
			count(DISTINCT account.owner_did), min(allocation.slot), max(allocation.slot)
		FROM billing_launch_plus_grants allocation
		JOIN billing_accounts account ON account.id=allocation.billing_account_id
	`, first).Scan(&total, &earlier, &uniqueOwners, &firstSlot, &lastSlot); err != nil {
		t.Fatal(err)
	}
	if total != 1000 || earlier != first || uniqueOwners != 1000 || firstSlot != 1 || lastSlot != 1000 {
		t.Fatalf("launch allocations = %d total, %d earlier, %d unique, slots %d–%d", total, earlier, uniqueOwners, firstSlot, lastSlot)
	}
	if len(f.provider.listedCustomers) != 0 || f.provider.grantCalls != 0 {
		t.Fatal("signup performed synchronous RevenueCat I/O")
	}
}

func TestLaunchPlusExcludesAccountsCreatedBeforeLaunch(t *testing.T) {
	f := newLaunchPlusFixture(t)
	oldOwner := syntax.DID("did:plc:launch-plus-existing")
	newOwner := syntax.DID("did:plc:launch-plus-boundary")
	testdb.InsertActiveOwners(t, f.pool, oldOwner, newOwner)
	if _, err := f.pool.Exec(t.Context(), `
		UPDATE owner_lifecycles SET created_at=CASE WHEN owner_did=$1 THEN $3::timestamptz-interval '1 second' ELSE $3 END
		WHERE owner_did IN ($1,$2)
	`, oldOwner, newOwner, f.startsAt); err != nil {
		t.Fatal(err)
	}
	offer := f.offer()
	actualNow := f.now
	f.now = f.startsAt.Add(-time.Second)
	if err := f.reserve(t.Context(), offer, newOwner); err != nil {
		t.Fatal(err)
	}
	var count int
	if err := f.pool.QueryRow(t.Context(), `SELECT count(*) FROM billing_launch_plus_grants`).Scan(&count); err != nil || count != 0 {
		t.Fatalf("grants before launch = %d, err=%v", count, err)
	}
	f.now = actualNow
	if err := f.reserve(t.Context(), offer, oldOwner); err != nil {
		t.Fatal(err)
	}
	if err := f.reserve(t.Context(), offer, newOwner); err != nil {
		t.Fatal(err)
	}
	if _, err := f.store.OwnerAccount(t.Context(), oldOwner); !errors.Is(err, ErrBillingAccountNotFound) {
		t.Fatalf("pre-launch signup acquired billing identity: %v", err)
	}
	var firstOwner syntax.DID
	if err := f.pool.QueryRow(t.Context(), `
		SELECT account.owner_did FROM billing_launch_plus_grants allocation
		JOIN billing_accounts account ON account.id=allocation.billing_account_id WHERE allocation.slot=1
	`).Scan(&firstOwner); err != nil || firstOwner != newOwner {
		t.Fatalf("first eligible account = %q, err=%v", firstOwner, err)
	}
}

func TestLaunchPlusRecoversAmbiguousGrantAndReconcilesAccess(t *testing.T) {
	f := newLaunchPlusFixture(t)
	ctx := t.Context()
	owner := syntax.DID("did:plc:launch-plus-retry")
	testdb.InsertActiveOwners(t, f.pool, owner)
	if err := f.reserve(ctx, f.offer(), owner); err != nil {
		t.Fatal(err)
	}
	account, created, err := f.store.EnsureAccount(ctx, owner)
	if err != nil || created {
		t.Fatalf("client billing setup did not reuse the reserved identity: created=%t, err=%v", created, err)
	}
	reconciler := NewReconciler(f.store, f.provider, f.catalog, time.Minute, f.clock)
	if worked, err := reconciler.ProcessOne(ctx); err != nil || !worked {
		t.Fatalf("initial RevenueCat customer reconciliation = %t, err=%v", worked, err)
	}
	var wantExpiry time.Time
	if err := f.pool.QueryRow(ctx, `
		SELECT date_trunc('milliseconds', (next_attempt_at AT TIME ZONE 'UTC') + interval '6 months') AT TIME ZONE 'UTC'
		FROM billing_launch_plus_grants WHERE billing_account_id=$1
	`, account.ID).Scan(&wantExpiry); err != nil {
		t.Fatal(err)
	}
	f.provider.grantError = errors.New("grant response interrupted after submission")
	if _, err := f.offer().ProcessBatch(ctx); !errors.Is(err, f.provider.grantError) {
		t.Fatalf("ambiguous grant did not preserve the provider error: %v", err)
	}
	var expiry time.Time
	var nextAttempt, grantedAt *time.Time
	if err := f.pool.QueryRow(ctx, `
		SELECT expires_at, next_attempt_at, granted_at FROM billing_launch_plus_grants WHERE billing_account_id=$1
	`, account.ID).Scan(&expiry, &nextAttempt, &grantedAt); err != nil {
		t.Fatal(err)
	}
	if f.provider.grantCalls != 1 || f.provider.grantCustomer != account.RevenueCatAppUserID ||
		f.provider.entitlement != launchTestEntitlement || !f.provider.expiresAt.Equal(wantExpiry) ||
		!expiry.Equal(wantExpiry) || nextAttempt == nil || !nextAttempt.After(f.now) || grantedAt != nil {
		t.Fatalf("ambiguous attempt: calls=%d expiry=%s next=%v granted=%v", f.provider.grantCalls, expiry, nextAttempt, grantedAt)
	}
	if worked, err := f.offer().ProcessBatch(ctx); err != nil || worked != 0 {
		t.Fatalf("grant attempted during retry delay: processed=%d, err=%v", worked, err)
	}
	f.now = nextAttempt.Add(time.Millisecond)
	f.provider.grantVisible = true
	if worked, err := f.offer().ProcessBatch(ctx); err != nil || worked != 1 {
		t.Fatalf("recovered grant: processed=%d, err=%v", worked, err)
	}
	if err := f.pool.QueryRow(ctx, `
		SELECT expires_at, granted_at FROM billing_launch_plus_grants WHERE billing_account_id=$1
	`, account.ID).Scan(&expiry, &grantedAt); err != nil || !expiry.Equal(wantExpiry) || grantedAt == nil || f.provider.grantCalls != 1 {
		t.Fatalf("recovered grant: expiry=%s granted=%v calls=%d err=%v", expiry, grantedAt, f.provider.grantCalls, err)
	}
	if worked, err := reconciler.ProcessOne(ctx); err != nil || !worked {
		t.Fatalf("recovered grant did not queue normal reconciliation: %t, err=%v", worked, err)
	}
	access, err := f.store.SelfAccess(ctx, owner, f.now)
	if err != nil || access.EffectiveTier != TierPlus {
		t.Fatalf("reconciled launch access = %+v, err=%v", access, err)
	}
	access, err = f.store.SelfAccess(ctx, owner, expiry)
	if err != nil || access.EffectiveTier != TierFree {
		t.Fatalf("access at launch grant expiry = %+v, err=%v", access, err)
	}
}

func TestLaunchPlusSkipsClosedDepartedAndReactivatedAccounts(t *testing.T) {
	f := newLaunchPlusFixture(t)
	ctx := t.Context()
	closed := syntax.DID("did:plc:launch-plus-closed")
	departed := syntax.DID("did:plc:launch-plus-departed")
	reactivated := syntax.DID("did:plc:launch-plus-reactivated")
	testdb.InsertActiveOwners(t, f.pool, closed, departed, reactivated)
	offer := f.offer()
	for _, owner := range []syntax.DID{closed, departed, reactivated} {
		if err := f.reserve(ctx, offer, owner); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := f.pool.Exec(ctx, `UPDATE billing_accounts SET owner_did=NULL,state='closed',closed_at=$2 WHERE owner_did=$1`, closed, f.now); err != nil {
		t.Fatal(err)
	}
	for _, owner := range []syntax.DID{departed, reactivated} {
		if _, err := f.owners.Transition(ctx, ownerlifecycle.TransitionRequest{
			Owner: owner, ExpectedGeneration: 1, To: ownerlifecycle.StateDeparted, Reason: "testDeparture",
		}); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := f.owners.Transition(ctx, ownerlifecycle.TransitionRequest{
		Owner: reactivated, ExpectedGeneration: 2, To: ownerlifecycle.StateActive, Reason: "testReactivation",
	}); err != nil {
		t.Fatal(err)
	}
	for range 3 {
		worked, err := offer.ProcessBatch(ctx)
		if err != nil {
			t.Fatal(err)
		}
		if worked == 0 {
			break
		}
	}
	if len(f.provider.listedCustomers) != 0 || f.provider.grantCalls != 0 {
		t.Fatalf("ineligible pending grants accessed RevenueCat: %d listings, %d grants", len(f.provider.listedCustomers), f.provider.grantCalls)
	}
	var consumed int
	if err := f.pool.QueryRow(ctx, `SELECT count(*) FROM billing_launch_plus_grants WHERE granted_at IS NULL`).Scan(&consumed); err != nil || consumed != 3 {
		t.Fatalf("abandoned grants left %d allocated slots, err=%v", consumed, err)
	}
}

func TestLaunchPlusDoesNotGrantAnUnverifiedEntitlement(t *testing.T) {
	f := newLaunchPlusFixture(t)
	owner := syntax.DID("did:plc:launch-plus-unverified")
	testdb.InsertActiveOwners(t, f.pool, owner)
	offer := f.offer()
	if err := f.reserve(t.Context(), offer, owner); err != nil {
		t.Fatal(err)
	}
	f.provider.validationError = errors.New("configured entitlement is not Plus")
	if _, err := offer.ProcessBatch(t.Context()); !errors.Is(err, f.provider.validationError) || f.provider.grantCalls != 0 {
		t.Fatalf("unverified entitlement reached grant: calls=%d, err=%v", f.provider.grantCalls, err)
	}
}
