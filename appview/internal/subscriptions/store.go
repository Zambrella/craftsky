package subscriptions

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"slices"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/ownerlifecycle"
)

type Store struct {
	managementProvider ProviderClient
	pool               *pgxpool.Pool
	accessEnvironment  string
	observer           BillingObserver
	checkoutProvider   CheckoutProvider
	checkoutConfig     WebCheckoutConfig
}

func (s *Store) AccessEnvironment() string { return s.accessEnvironment }

func NewStore(pool *pgxpool.Pool, observers ...BillingObserver) *Store {
	return NewStoreForEnvironment(pool, "production", observers...)
}

// NewStoreForEnvironment selects the billing environment. Production also
// recognizes mapped Apple sandbox subscriptions, including TestFlight.
func NewStoreForEnvironment(pool *pgxpool.Pool, environment string, observers ...BillingObserver) *Store {
	if environment != "sandbox" {
		environment = "production"
	}
	store := &Store{pool: pool, accessEnvironment: environment}
	if len(observers) > 0 {
		store.observer = observers[0]
	}
	return store
}

func (s *Store) EnsureAccount(ctx context.Context, owner syntax.DID) (BillingAccount, bool, error) {
	var account BillingAccount
	var created bool
	err := pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		// Registration must not create a new billing identity after account
		// closure, or let a request from an earlier lifecycle generation act.
		if _, ok := ownerlifecycle.ExpectedGeneration(ctx); ok {
			if err := ownerlifecycle.GuardPrivateMutationTx(ctx, tx, owner, nil); err != nil {
				return err
			}
		} else {
			key, err := ownerlifecycle.FenceKey(owner)
			if err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock_shared($1)`, key); err != nil {
				return fmt.Errorf("fence billing account registration: %w", err)
			}
			var active bool
			if err := tx.QueryRow(ctx, `SELECT appview_owner_is_active($1)`, owner).Scan(&active); err != nil {
				return fmt.Errorf("read billing registration owner: %w", err)
			}
			if !active {
				return ownerlifecycle.ErrOwnerNotActive
			}
		}
		var err error
		account, created, err = ensureAccountUsing(ctx, tx, owner)
		return err
	})
	if err != nil {
		return BillingAccount{}, false, err
	}
	return account, created, err
}

func ensureAccountUsing(ctx context.Context, tx pgx.Tx, owner syntax.DID) (BillingAccount, bool, error) {
	row := tx.QueryRow(ctx, `
		INSERT INTO billing_accounts(
			owner_did, revenuecat_app_user_id, requested_generation,
			reconciliation_requested_at, next_attempt_at
		)
		VALUES ($1, gen_random_uuid(), 1, now(), now())
		ON CONFLICT (owner_did) DO NOTHING
		RETURNING id, owner_did, revenuecat_app_user_id,
			requested_generation, reconciled_generation,
			reconciliation_requested_at, reconciled_at
	`, owner)
	account, err := scanBillingAccount(row)
	if err == nil {
		return account, true, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return BillingAccount{}, false, fmt.Errorf("create billing account: %w", err)
	}

	account, err = ownerAccountUsing(ctx, tx, owner)
	if err != nil || account.ReconciledAt != nil || account.RequestedGeneration != account.ReconciledGeneration {
		return account, false, err
	}

	// Registration uses the normal durable worker, which creates a missing
	// RevenueCat customer with this exact UUID. Repair an earlier, unqueued
	// account without superseding an in-flight claim or resetting retry backoff.
	account, err = scanBillingAccount(tx.QueryRow(ctx, `
		UPDATE billing_accounts
		SET requested_generation=requested_generation+1,
			reconciliation_requested_at=now(),next_attempt_at=now(),updated_at=now()
		WHERE owner_did=$1 AND state='active' AND reconciled_at IS NULL
			AND requested_generation=reconciled_generation AND lease_token IS NULL
		RETURNING id, owner_did, revenuecat_app_user_id,
			requested_generation, reconciled_generation,
			reconciliation_requested_at, reconciled_at
	`, owner))
	if errors.Is(err, pgx.ErrNoRows) {
		// A concurrent ensure, worker or lifecycle transition won the row.
		account, err = ownerAccountUsing(ctx, tx, owner)
	}
	if err != nil {
		return BillingAccount{}, false, fmt.Errorf("queue billing account registration: %w", err)
	}
	return account, false, nil
}

func (s *Store) OwnerAccount(ctx context.Context, owner syntax.DID) (BillingAccount, error) {
	return ownerAccountUsing(ctx, s.pool, owner)
}

func ownerAccountUsing(ctx context.Context, db subscriptionAccessQuerier, owner syntax.DID) (BillingAccount, error) {
	account, err := scanBillingAccount(db.QueryRow(ctx, `
		SELECT id, owner_did, revenuecat_app_user_id,
			requested_generation, reconciled_generation,
			reconciliation_requested_at, reconciled_at
		FROM billing_accounts
		WHERE owner_did=$1 AND state='active'
	`, owner))
	if errors.Is(err, pgx.ErrNoRows) {
		return BillingAccount{}, ErrBillingAccountNotFound
	}
	if err != nil {
		return BillingAccount{}, fmt.Errorf("read billing account: %w", err)
	}
	return account, nil
}

func (s *Store) OwnerState(ctx context.Context, owner syntax.DID, now time.Time) (BillingState, error) {
	return s.ownerStateUsing(ctx, s.pool, owner, now)
}

type billingStateBeginner interface {
	BeginTx(context.Context, pgx.TxOptions) (pgx.Tx, error)
}

// ownerStateUsing reads through the caller's connection when an owner effect
// already holds one. All parts of checkout preflight must reflect the same
// committed snapshot, even when reconciliation finishes between queries.
func (s *Store) ownerStateUsing(ctx context.Context, db billingStateBeginner, owner syntax.DID, now time.Time) (BillingState, error) {
	tx, err := db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return BillingState{}, fmt.Errorf("begin billing state read: %w", err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	account, err := scanBillingAccount(tx.QueryRow(ctx, `
		SELECT id,owner_did,revenuecat_app_user_id,requested_generation,reconciled_generation,reconciliation_requested_at,reconciled_at
		FROM billing_accounts WHERE owner_did=$1 AND state='active'
	`, owner))
	if errors.Is(err, pgx.ErrNoRows) {
		return BillingState{}, ErrBillingAccountNotFound
	}
	if err != nil {
		return BillingState{}, fmt.Errorf("read billing state account: %w", err)
	}
	var checkoutPending bool
	if err := tx.QueryRow(ctx, `SELECT COALESCE((to_jsonb(account)->>'web_checkout_pending')::boolean,false) FROM billing_accounts account WHERE id=$1`, account.ID).Scan(&checkoutPending); err != nil {
		return BillingState{}, fmt.Errorf("read pending web checkout: %w", err)
	}
	state := BillingState{
		BillingAccountID: account.ID, RevenueCatAppUserID: account.RevenueCatAppUserID,
		RequestedGeneration: account.RequestedGeneration, ReconciledGeneration: account.ReconciledGeneration,
		ReconciliationRequested: account.ReconciliationRequested, ReconciledAt: account.ReconciledAt,
		ReconciliationStale:  account.RequestedGeneration > account.ReconciledGeneration,
		WebCheckoutAvailable: s.checkoutProvider != nil && ValidWebPaywallKey(s.checkoutConfig.RevenueCatWebKey, s.accessEnvironment),
		WebCheckoutPending:   checkoutPending,
		Subscriptions:        []BillingSubscription{}, Licenses: []BillingLicense{}, PromotionalGrants: []PromotionalGrant{},
	}
	rows, err := tx.Query(ctx, `
		SELECT id,product_id,store,status,gives_access,pending_payment,auto_renewal_status,
			current_period_starts_at,current_period_ends_at,ends_at,anomaly,mapped_tier,pending_mapped_tier
		FROM provider_subscriptions
		WHERE billing_account_id=$1
		  AND appview_subscription_environment_matches($2,environment,store,app_id)
		  AND store<>'promotional' AND status<>$3
		ORDER BY created_at,id
	`, account.ID, s.accessEnvironment, absentSubscriptionStatus)
	if err != nil {
		return BillingState{}, fmt.Errorf("read owner subscriptions: %w", err)
	}
	for rows.Next() {
		var subscription BillingSubscription
		if err := rows.Scan(&subscription.ID, &subscription.ProductID, &subscription.Store, &subscription.Status,
			&subscription.GivesAccess, &subscription.PendingPayment, &subscription.AutoRenewalStatus,
			&subscription.CurrentPeriodStartsAt, &subscription.CurrentPeriodEndsAt, &subscription.EndsAt,
			&subscription.Anomaly, &subscription.Tier, &subscription.PendingTier); err != nil {
			rows.Close()
			return BillingState{}, err
		}
		state.Subscriptions = append(state.Subscriptions, subscription)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return BillingState{}, err
	}
	rows.Close()
	rows, err = tx.Query(ctx, `
		SELECT license.id,subscription.id,license.tier,license.assigned_did,license.assigned_at,license.assignable,license.anomaly
		FROM billing_licenses license
		JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
		WHERE subscription.billing_account_id=$1
		  AND appview_subscription_environment_matches($2,subscription.environment,subscription.store,subscription.app_id)
		  AND subscription.store<>'promotional' AND subscription.status<>$3
		ORDER BY license.created_at,license.id
	`, account.ID, s.accessEnvironment, absentSubscriptionStatus)
	if err != nil {
		return BillingState{}, fmt.Errorf("read owner licenses: %w", err)
	}
	for rows.Next() {
		var license BillingLicense
		if err := rows.Scan(&license.ID, &license.SubscriptionID, &license.Tier, &license.AssignedDID, &license.AssignedAt, &license.Assignable, &license.Anomaly); err != nil {
			rows.Close()
			return BillingState{}, err
		}
		state.Licenses = append(state.Licenses, license)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return BillingState{}, err
	}
	rows.Close()
	rows, err = tx.Query(ctx, `
		SELECT id,tier,gives_access AND (expires_at IS NULL OR expires_at>$3),expires_at
		FROM billing_promotional_grants WHERE billing_account_id=$1 AND environment=$2
		ORDER BY created_at,id
	`, account.ID, s.accessEnvironment, accessTime(now))
	if err != nil {
		return BillingState{}, fmt.Errorf("read promotional grants: %w", err)
	}
	for rows.Next() {
		var grant PromotionalGrant
		if err := rows.Scan(&grant.ID, &grant.Tier, &grant.GivesAccess, &grant.ExpiresAt); err != nil {
			rows.Close()
			return BillingState{}, err
		}
		state.PromotionalGrants = append(state.PromotionalGrants, grant)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return BillingState{}, err
	}
	rows.Close()
	if err := tx.Commit(ctx); err != nil {
		return BillingState{}, err
	}
	return state, nil
}

type billingAccountRow interface {
	Scan(...any) error
}

func scanBillingAccount(row billingAccountRow) (BillingAccount, error) {
	var account BillingAccount
	err := row.Scan(
		&account.ID,
		&account.OwnerDID,
		&account.RevenueCatAppUserID,
		&account.RequestedGeneration,
		&account.ReconciledGeneration,
		&account.ReconciliationRequested,
		&account.ReconciledAt,
	)
	return account, err
}

const effectiveLicenseAccessSQL = `subscription.gives_access
	AND appview_subscription_environment_matches($2,subscription.environment,subscription.store,subscription.app_id)
	AND subscription.store<>'promotional'
	AND subscription.app_id IS NOT NULL
	AND subscription.mapped_tier=license.tier
	AND subscription.anomaly = 'none'
	AND EXISTS (SELECT 1 FROM billing_accounts customer
		WHERE customer.id=subscription.billing_account_id
		  AND customer.owner_did=license.assigned_did AND customer.state='active')`

func (s *Store) SelfAccess(ctx context.Context, did syntax.DID, now time.Time) (SelfAccess, error) {
	return s.selfAccessUsing(ctx, s.pool, did, now)
}

type subscriptionAccessQuerier interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

func (s *Store) selfAccessUsing(ctx context.Context, db subscriptionAccessQuerier, did syntax.DID, now time.Time) (SelfAccess, error) {
	var assignment LocalAssignment
	err := db.QueryRow(ctx, `
		SELECT tier,gives_access,access_ends_at
		FROM appview_effective_subscription_access($2,$3) WHERE owner_did=$1
	`, did, s.accessEnvironment, accessTime(now)).Scan(&assignment.Tier, &assignment.GivesAccess, &assignment.AccessEndsAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return ProjectSelfAccess(did, nil), nil
	}
	if err != nil {
		return SelfAccess{}, fmt.Errorf("read self subscription access: %w", err)
	}
	return ProjectSelfAccess(did, &assignment), nil
}

// EffectiveTiers projects a bounded set of DIDs with the same access rules as SelfAccess.
// Missing and dormant subscriptions are Free; only the customer DID receives access.
func (s *Store) EffectiveTiers(ctx context.Context, dids []syntax.DID) (map[syntax.DID]Tier, error) {
	result := make(map[syntax.DID]Tier, len(dids))
	values := make([]string, 0, len(dids))
	for _, did := range dids {
		if _, exists := result[did]; !exists {
			result[did] = TierFree
			values = append(values, did.String())
		}
	}
	if len(values) == 0 {
		return result, nil
	}
	rows, err := s.pool.Query(ctx, `
		SELECT owner_did,tier,gives_access
		FROM appview_effective_subscription_access($2) WHERE owner_did=ANY($1)
	`, values, s.accessEnvironment)
	if err != nil {
		return nil, fmt.Errorf("read effective subscription tiers: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		var did syntax.DID
		var tier Tier
		var active bool
		if err := rows.Scan(&did, &tier, &active); err != nil {
			return nil, fmt.Errorf("scan effective subscription tier: %w", err)
		}
		if active {
			result[did] = tier
		}
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate effective subscription tiers: %w", err)
	}
	return result, nil
}

func accessTime(now time.Time) time.Time {
	if now.IsZero() {
		return time.Now().UTC()
	}
	return now.UTC()
}

func (s *Store) ApplySnapshot(ctx context.Context, claim SnapshotClaim, snapshot CompleteSnapshot, catalog *Catalog) error {
	if !snapshot.Complete {
		return errors.New("incomplete subscription snapshot")
	}
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin subscription snapshot: %w", err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()

	var reconciledGeneration int64
	var state string
	var ownerDID *syntax.DID
	err = tx.QueryRow(ctx, `
		SELECT reconciled_generation, state, owner_did
		FROM billing_accounts
		WHERE id=$1 AND claimed_generation=$2 AND lease_token=$3
		FOR UPDATE
	`, claim.BillingAccountID, claim.Generation, claim.LeaseToken).Scan(&reconciledGeneration, &state, &ownerDID)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrStaleSnapshot
	}
	if err != nil {
		return fmt.Errorf("lock subscription snapshot claim: %w", err)
	}
	if state != "active" || claim.Generation <= reconciledGeneration || ownerDID == nil {
		return ErrStaleSnapshot
	}
	owner := *ownerDID

	priorPaid := make(map[syntax.DID]bool)
	rows, err := tx.Query(ctx, `
		SELECT license.assigned_did, license.tier,
			`+effectiveLicenseAccessSQL+`
		FROM provider_subscriptions subscription
		JOIN billing_licenses license ON license.provider_subscription_id=subscription.id
		WHERE subscription.billing_account_id=$1
	`, claim.BillingAccountID, s.accessEnvironment)
	if err != nil {
		return fmt.Errorf("read existing subscription assignments: %w", err)
	}
	for rows.Next() {
		var did *syntax.DID
		var tier Tier
		var active bool
		if err := rows.Scan(&did, &tier, &active); err != nil {
			rows.Close()
			return fmt.Errorf("scan existing subscription assignment: %w", err)
		}
		if did != nil {
			priorPaid[*did] = priorPaid[*did] || (active && tier.Paid())
		}
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return fmt.Errorf("iterate existing subscription assignments: %w", err)
	}
	rows.Close()
	var hadPromotionalAccess bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (
		SELECT 1 FROM billing_promotional_grants WHERE billing_account_id=$1 AND environment=$2 AND gives_access
	)`, claim.BillingAccountID, s.accessEnvironment).Scan(&hadPromotionalAccess); err != nil {
		return fmt.Errorf("read previous promotional access: %w", err)
	}
	priorPaid[owner] = false
	// Serialize any loss commit with a worker's final access check and append.
	affected := make([]syntax.DID, 0, len(priorPaid))
	for did := range priorPaid {
		affected = append(affected, did)
	}
	slices.Sort(affected)
	for _, did := range affected {
		if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock($1)`, accessFenceKey(did)); err != nil {
			return fmt.Errorf("fence subscription snapshot access: %w", err)
		}
	}
	// Evaluate timed grants after acquiring the access fence: a gift may expire
	// while a pin mutation or scheduled effect holds the shared lock.
	var priorEffective bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (
		SELECT 1 FROM appview_effective_subscription_access($2)
		WHERE owner_did=$1 AND gives_access
	)`, owner, s.accessEnvironment).Scan(&priorEffective); err != nil {
		return fmt.Errorf("read existing effective access: %w", err)
	}
	priorPaid[owner] = priorEffective
	// A timed gift may have expired between snapshots. Remove stale pins before
	// applying renewed access so a later gift or purchase cannot resurrect them.
	if hadPromotionalAccess && !priorEffective {
		if _, err := tx.Exec(ctx, `DELETE FROM profile_pins WHERE owner_did=$1`, owner); err != nil {
			return fmt.Errorf("clear expired subscription pins: %w", err)
		}
	}

	type mappedSubscription struct {
		snapshot ProviderSubscriptionSnapshot
		mapping  ProductMapping
		allowed  bool
	}
	mapped := make([]mappedSubscription, 0, len(snapshot.Subscriptions))
	candidatesByEnvironment := make(map[string][]LicenseCandidate)
	seen := make([]string, 0, len(snapshot.Subscriptions))
	promotional := make([]ProviderSubscriptionSnapshot, 0)
	for _, provider := range snapshot.Subscriptions {
		if provider.Store == "promotional" {
			promotional = append(promotional, provider)
			continue
		}
		mapping, allowed := catalog.Authorize(catalog.projectID, provider.Environment, provider.Store, provider.ProductID)
		item := mappedSubscription{snapshot: provider, mapping: mapping, allowed: allowed}
		mapped = append(mapped, item)
		seen = append(seen, provider.ID)
		if !allowed {
			continue
		}
		candidate := LicenseCandidate{
			SubscriptionID: provider.ID, Tier: mapping.Tier, GivesAccess: provider.GivesAccess,
		}
		candidatesByEnvironment[provider.Environment] = append(candidatesByEnvironment[provider.Environment], candidate)
	}
	if err := applyPromotionalGrants(ctx, tx, claim, promotional, catalog); err != nil {
		return err
	}
	// The Apple sandbox and live stores can each hold a subscription for the
	// same customer. Only concurrent purchases within an environment conflict.
	decisions := make(map[string]LicenseDecision)
	for _, candidates := range candidatesByEnvironment {
		maps.Copy(decisions, ClassifySnapshotAnomalies(candidates))
	}
	anomalyCount := len(mapped) - len(decisions)
	for _, decision := range decisions {
		if decision.Anomaly != AnomalyNone {
			anomalyCount++
		}
	}

	// The legacy license row is now an internal projection, never an assignable seat.
	// Clear the previous projection before choosing the one current subscription.
	if _, err := tx.Exec(ctx, `UPDATE billing_licenses license
		SET assigned_did=NULL,assigned_at=NULL,assignable=false,updated_at=now()
		FROM provider_subscriptions subscription
		WHERE subscription.id=license.provider_subscription_id AND subscription.billing_account_id=$1`, claim.BillingAccountID); err != nil {
		return fmt.Errorf("clear previous subscription projection: %w", err)
	}
	selected := selectAccountSubscription(snapshot.Subscriptions, catalog)
	for _, item := range mapped {
		var appID any
		var mappedTier any
		var pendingMappedTier any
		providerAnomaly := "unsupported"
		if item.allowed {
			appID = item.mapping.AppID
			mappedTier = item.mapping.Tier
			if pending, ok := catalog.Authorize(catalog.projectID, item.snapshot.Environment, item.snapshot.Store, item.snapshot.PendingProductID); ok && pending.AppID == item.mapping.AppID {
				pendingMappedTier = pending.Tier
			}
			providerAnomaly = anomalyValue(decisions[item.snapshot.ID].Anomaly)
		}
		var providerID uuid.UUID
		err := tx.QueryRow(ctx, `
			INSERT INTO provider_subscriptions(
				billing_account_id, project_id, revenuecat_subscription_id,
				product_id, pending_product_id, app_id, store, environment, status,
				gives_access, pending_payment, auto_renewal_status, starts_at,
				current_period_starts_at, current_period_ends_at, ends_at,
				mapped_tier, accepted_generation, anomaly,pending_mapped_tier
			) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20)
			ON CONFLICT (project_id, revenuecat_subscription_id) DO UPDATE SET
				product_id=EXCLUDED.product_id,
				pending_product_id=EXCLUDED.pending_product_id,
				app_id=EXCLUDED.app_id,
				store=EXCLUDED.store,
				environment=EXCLUDED.environment,
				status=EXCLUDED.status,
				gives_access=EXCLUDED.gives_access,
				pending_payment=EXCLUDED.pending_payment,
				auto_renewal_status=EXCLUDED.auto_renewal_status,
				starts_at=EXCLUDED.starts_at,
				current_period_starts_at=EXCLUDED.current_period_starts_at,
				current_period_ends_at=EXCLUDED.current_period_ends_at,
				ends_at=EXCLUDED.ends_at,
				mapped_tier=EXCLUDED.mapped_tier,
				pending_mapped_tier=EXCLUDED.pending_mapped_tier,
				accepted_generation=EXCLUDED.accepted_generation,
				anomaly=EXCLUDED.anomaly,
				updated_at=now()
			WHERE provider_subscriptions.billing_account_id=EXCLUDED.billing_account_id
			  AND provider_subscriptions.accepted_generation <= EXCLUDED.accepted_generation
			RETURNING id
		`, claim.BillingAccountID, catalog.projectID, item.snapshot.ID,
			item.snapshot.ProductID, nullableString(item.snapshot.PendingProductID), appID,
			item.snapshot.Store, item.snapshot.Environment, item.snapshot.Status,
			item.snapshot.GivesAccess, item.snapshot.PendingPayment,
			nullableString(item.snapshot.AutoRenewalStatus), item.snapshot.StartsAt,
			item.snapshot.CurrentPeriodStartsAt, item.snapshot.CurrentPeriodEndsAt,
			item.snapshot.EndsAt, mappedTier, claim.Generation, providerAnomaly, pendingMappedTier,
		).Scan(&providerID)
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrStaleSnapshot
		}
		if err != nil {
			return fmt.Errorf("upsert provider subscription: %w", err)
		}
		if item.allowed {
			decision := decisions[item.snapshot.ID]
			var assignedOwner any
			var assignedAt any
			if item.snapshot.ID == selected {
				assignedOwner = owner
				assignedAt = time.Now().UTC()
			}
			if _, err := tx.Exec(ctx, `
				INSERT INTO billing_licenses(provider_subscription_id,tier,assigned_did,assigned_at,assignable,anomaly)
				VALUES ($1,$2,$3,$4,false,$5)
				ON CONFLICT (provider_subscription_id) DO UPDATE SET
					tier=EXCLUDED.tier, assigned_did=EXCLUDED.assigned_did,assigned_at=EXCLUDED.assigned_at,
					assignable=false, anomaly=EXCLUDED.anomaly, updated_at=now()
			`, providerID, item.mapping.Tier, assignedOwner, assignedAt, anomalyValue(decision.Anomaly)); err != nil {
				return fmt.Errorf("upsert account subscription projection: %w", err)
			}
		} else if _, err := tx.Exec(ctx, `
			UPDATE billing_licenses
			SET assignable=false,updated_at=now()
			WHERE provider_subscription_id=$1
		`, providerID); err != nil {
			return fmt.Errorf("disable unsupported billing license: %w", err)
		}
	}

	// Keep the subscription identity and dates for history and to prevent the
	// same provider ID being claimed by another DID. The complete snapshot is
	// authoritative about which rows still describe this customer's billing.
	if _, err := tx.Exec(ctx, `
		UPDATE provider_subscriptions
		SET status=$4,gives_access=false,pending_payment=false,accepted_generation=$3,updated_at=now()
		WHERE billing_account_id=$1 AND project_id=$2 AND status<>$4
		  AND NOT (revenuecat_subscription_id=ANY($5))
	`, claim.BillingAccountID, catalog.projectID, claim.Generation, absentSubscriptionStatus, seen); err != nil {
		return fmt.Errorf("mark absent subscriptions: %w", err)
	}
	for _, did := range affected {
		if !priorPaid[did] && !hadPromotionalAccess {
			continue
		}
		var stillPaid bool
		if err := tx.QueryRow(ctx, `SELECT EXISTS (
			SELECT 1 FROM appview_effective_subscription_access($2)
			WHERE owner_did=$1 AND gives_access
		)`, did, s.accessEnvironment).Scan(&stillPaid); err != nil {
			return fmt.Errorf("read reconciled subscription access: %w", err)
		}
		if !stillPaid {
			if _, err := tx.Exec(ctx, `DELETE FROM profile_pins WHERE owner_did=$1`, did); err != nil {
				return fmt.Errorf("clear lapsed profile pins: %w", err)
			}
		}
	}

	command, err := tx.Exec(ctx, `
		UPDATE billing_accounts
		SET reconciled_generation=$2, reconciled_at=$3,
			claimed_generation=NULL, lease_token=NULL, lease_expires_at=NULL,
			reconciliation_attempts=0, next_attempt_at=NULL, updated_at=$3
		WHERE id=$1 AND claimed_generation=$2 AND lease_token=$4
	`, claim.BillingAccountID, claim.Generation, time.Now().UTC(), claim.LeaseToken)
	if err != nil {
		return fmt.Errorf("complete subscription snapshot claim: %w", err)
	}
	if command.RowsAffected() != 1 {
		return ErrStaleSnapshot
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit subscription snapshot: %w", err)
	}
	if s.observer != nil {
		s.observer.ObserveSubscriptionAnomalies(ctx, anomalyCount)
	}
	return nil
}

func anomalyValue(anomaly Anomaly) string {
	if anomaly == AnomalyNone {
		return "none"
	}
	return string(anomaly)
}

func nullableString(value string) any {
	if value == "" {
		return nil
	}
	return value
}

func (s *Store) RequestReconciliation(ctx context.Context, accountID uuid.UUID, now time.Time) error {
	command, err := s.pool.Exec(ctx, `
		UPDATE billing_accounts
		SET requested_generation=requested_generation+1,
			reconciliation_requested_at=$2, next_attempt_at=$2, updated_at=$2
		WHERE id=$1 AND state='active'
	`, accountID, now)
	if err != nil {
		return fmt.Errorf("request subscription reconciliation: %w", err)
	}
	if command.RowsAffected() != 1 {
		return ErrBillingAccountNotFound
	}
	return nil
}

// ScheduleActiveAccounts advances every active billing account through the same
// generation-fenced queue used by webhook and owner refresh triggers.
func (s *Store) ScheduleActiveAccounts(ctx context.Context, now time.Time) (int64, error) {
	command, err := s.pool.Exec(ctx, `
		UPDATE billing_accounts
		SET requested_generation=requested_generation+1,
			reconciliation_requested_at=$1, next_attempt_at=$1, updated_at=$1
		WHERE state='active'
	`, now)
	if err != nil {
		return 0, fmt.Errorf("schedule subscription reconciliation: %w", err)
	}
	return command.RowsAffected(), nil
}

func (s *Store) ClaimReconciliation(ctx context.Context, now time.Time, leaseDuration time.Duration) (SnapshotClaim, bool, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return SnapshotClaim{}, false, err
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	var claim SnapshotClaim
	err = tx.QueryRow(ctx, `
		SELECT id, revenuecat_app_user_id, requested_generation
		FROM billing_accounts
		WHERE state='active'
		  AND requested_generation > reconciled_generation
		  AND (next_attempt_at IS NULL OR next_attempt_at <= $1)
		  AND (lease_expires_at IS NULL OR lease_expires_at <= $1)
		ORDER BY reconciliation_requested_at, id
		FOR UPDATE SKIP LOCKED
		LIMIT 1
	`, now).Scan(&claim.BillingAccountID, &claim.RevenueCatAppUserID, &claim.Generation)
	if errors.Is(err, pgx.ErrNoRows) {
		return SnapshotClaim{}, false, nil
	}
	if err != nil {
		return SnapshotClaim{}, false, fmt.Errorf("claim subscription reconciliation: %w", err)
	}
	claim.LeaseToken = uuid.New()
	if _, err := tx.Exec(ctx, `
		UPDATE billing_accounts
		SET claimed_generation=$2, lease_token=$3, lease_expires_at=$4,
			reconciliation_attempts=reconciliation_attempts+1, updated_at=$1
		WHERE id=$5
	`, now, claim.Generation, claim.LeaseToken, now.Add(leaseDuration), claim.BillingAccountID); err != nil {
		return SnapshotClaim{}, false, fmt.Errorf("save subscription reconciliation claim: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return SnapshotClaim{}, false, err
	}
	return claim, true, nil
}

func (s *Store) AcceptRevenueCatEvent(ctx context.Context, event RevenueCatEvent, acceptedAt time.Time) (bool, error) {
	tx, err := s.pool.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer func() { _ = tx.Rollback(context.Background()) }()

	rows, err := tx.Query(ctx, `
		SELECT id, state FROM billing_accounts WHERE revenuecat_app_user_id=ANY($1::uuid[])
		ORDER BY id FOR UPDATE
	`, event.CustomerIDs)
	if err != nil {
		return false, fmt.Errorf("map RevenueCat event account: %w", err)
	}
	var mapped, active []uuid.UUID
	for rows.Next() {
		var accountID uuid.UUID
		var state string
		if err := rows.Scan(&accountID, &state); err != nil {
			rows.Close()
			return false, fmt.Errorf("scan RevenueCat event account: %w", err)
		}
		mapped = append(mapped, accountID)
		if state == "active" {
			active = append(active, accountID)
		}
	}
	if err := rows.Err(); err != nil {
		return false, fmt.Errorf("read RevenueCat event accounts: %w", err)
	}
	var accountID *uuid.UUID
	if len(mapped) == 1 {
		accountID = &mapped[0]
	}
	outcome := "ignored_unmapped"
	if len(active) > 0 {
		outcome = "reconciliation_queued"
	} else if len(mapped) > 0 {
		outcome = "ignored_closed"
	}
	command, err := tx.Exec(ctx, `
		INSERT INTO revenuecat_events(
			event_id,event_type,billing_account_id,event_occurred_at,accepted_at,outcome
		) VALUES($1,$2,$3,$4,$5,$6)
		ON CONFLICT (event_id) DO NOTHING
	`, event.ID, event.Type, accountID, nullableTime(event.OccurredAt), acceptedAt, outcome)
	if err != nil {
		return false, fmt.Errorf("persist RevenueCat event: %w", err)
	}
	if command.RowsAffected() == 0 {
		if err := tx.Commit(ctx); err != nil {
			return false, err
		}
		return false, nil
	}
	if len(active) > 0 {
		if _, err := tx.Exec(ctx, `
			UPDATE billing_accounts
			SET requested_generation=requested_generation+1,
				reconciliation_requested_at=$2, next_attempt_at=$2, updated_at=$2
			WHERE id=ANY($1::uuid[]) AND state='active'
		`, active, acceptedAt); err != nil {
			return false, fmt.Errorf("queue RevenueCat event reconciliation: %w", err)
		}
	}
	if err := tx.Commit(ctx); err != nil {
		return false, err
	}
	return true, nil
}

func (s *Store) FailReconciliation(ctx context.Context, claim SnapshotClaim, now time.Time, retryDelay time.Duration) error {
	_, err := s.pool.Exec(ctx, `
		UPDATE billing_accounts
		SET claimed_generation=NULL, lease_token=NULL, lease_expires_at=NULL,
			next_attempt_at=$4, updated_at=$3
		WHERE id=$1 AND claimed_generation=$2 AND lease_token=$5 AND state='active'
	`, claim.BillingAccountID, claim.Generation, now, now.Add(retryDelay), claim.LeaseToken)
	if err != nil {
		return fmt.Errorf("release failed reconciliation claim: %w", err)
	}
	return nil
}

func nullableTime(value time.Time) any {
	if value.IsZero() {
		return nil
	}
	return value
}
