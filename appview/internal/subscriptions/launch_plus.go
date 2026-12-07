package subscriptions

import (
	"context"
	"errors"
	"fmt"
	"sync/atomic"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/ownerlifecycle"
)

const (
	launchPlusLimit      = 1000
	launchPlusClaimDelay = time.Minute
	launchPlusTimeout    = 45 * time.Second
)

type launchPlusProvider interface {
	ProviderClient
	ValidateLaunchPlusEntitlement(context.Context, string) error
	GrantPromotionalEntitlement(context.Context, uuid.UUID, string, time.Time) error
}

type LaunchPlus struct {
	store         *Store
	owners        *ownerlifecycle.Store
	provider      launchPlusProvider
	catalog       *Catalog
	startsAt      time.Time
	entitlementID string
	now           func() time.Time
	entitlementOK atomic.Bool
}

func NewLaunchPlus(store *Store, owners *ownerlifecycle.Store, provider launchPlusProvider, catalog *Catalog, startsAt time.Time, entitlementID string, now func() time.Time) *LaunchPlus {
	return &LaunchPlus{store: store, owners: owners, provider: provider, catalog: catalog, startsAt: startsAt, entitlementID: entitlementID, now: now}
}

// Reserve runs in the guarded first-onboarding-completion transaction. The
// campaign lock serializes slots, including rollbacks, without consuming a slot
// for a repeat request or creating a billing identity after the cap is reached.
func (p *LaunchPlus) Reserve(ctx context.Context, tx pgx.Tx, owner syntax.DID) error {
	if p.now().Before(p.startsAt) {
		return nil
	}
	var generation int64
	err := tx.QueryRow(ctx, `SELECT generation FROM owner_lifecycles
		WHERE owner_did=$1 AND created_at >= $2 AND state='active'`, owner, p.startsAt).Scan(&generation)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("check launch Plus eligibility: %w", err)
	}
	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('craftsky.billing'), hashtext('launch_plus'))`); err != nil {
		return fmt.Errorf("lock launch Plus allocation: %w", err)
	}
	var slot int
	if err := tx.QueryRow(ctx, `SELECT COALESCE(max(slot), 0)::integer + 1 FROM billing_launch_plus_grants`).Scan(&slot); err != nil {
		return fmt.Errorf("read launch Plus allocation: %w", err)
	}
	if slot > launchPlusLimit {
		return nil
	}
	_, err = reserveLaunchPlusUsing(ctx, tx, owner, generation, p.catalog.projectID, &slot)
	return err
}

func reserveLaunchPlusUsing(ctx context.Context, tx pgx.Tx, owner syntax.DID, generation int64, projectID string, slot *int) (bool, error) {
	account, _, err := ensureAccountUsing(ctx, tx, owner)
	if err != nil {
		return false, err
	}
	command, err := tx.Exec(ctx, `
		INSERT INTO billing_launch_plus_grants(
			slot, billing_account_id, owner_generation, project_id, expires_at, next_attempt_at
		) VALUES ($1,$2,$3,$4,
			date_trunc('milliseconds', (statement_timestamp() AT TIME ZONE 'UTC') + interval '6 months') AT TIME ZONE 'UTC',
			statement_timestamp())
		ON CONFLICT (billing_account_id) DO NOTHING`, slot, account.ID, generation, projectID)
	if err != nil {
		return false, fmt.Errorf("reserve launch Plus grant: %w", err)
	}
	return command.RowsAffected() == 1, nil
}

type launchPlusClaim struct {
	accountID       uuid.UUID
	customerID      uuid.UUID
	owner           syntax.DID
	ownerGeneration int64
	expiresAt       time.Time
	retryAt         time.Time
}

func (p *LaunchPlus) ProcessBatch(ctx context.Context) (int, error) {
	now := p.now()
	var claim launchPlusClaim
	err := p.store.pool.QueryRow(ctx, `
		WITH next_grant AS (
			SELECT account.id, account.revenuecat_app_user_id, account.owner_did
			FROM billing_launch_plus_grants offer
			JOIN billing_accounts account ON account.id=offer.billing_account_id AND account.state='active'
			JOIN owner_lifecycles owner ON owner.owner_did=account.owner_did
				AND owner.state='active' AND owner.generation=offer.owner_generation
			WHERE offer.granted_at IS NULL AND offer.expires_at > $1 AND offer.next_attempt_at <= $1
				AND offer.project_id=$3
			ORDER BY offer.next_attempt_at, offer.slot NULLS LAST, offer.billing_account_id
			FOR UPDATE OF offer SKIP LOCKED LIMIT 1
		)
		UPDATE billing_launch_plus_grants offer SET next_attempt_at=$2
		FROM next_grant
		WHERE offer.billing_account_id=next_grant.id
		RETURNING next_grant.id,next_grant.revenuecat_app_user_id,next_grant.owner_did,
			offer.owner_generation,offer.expires_at,offer.next_attempt_at`,
		now, now.Add(launchPlusClaimDelay), p.catalog.projectID).
		Scan(&claim.accountID, &claim.customerID, &claim.owner, &claim.ownerGeneration, &claim.expiresAt, &claim.retryAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, fmt.Errorf("claim launch Plus grant: %w", err)
	}

	ctx, cancel := context.WithTimeout(ctx, launchPlusTimeout)
	defer cancel()
	err = p.owners.WithActiveEffects(ctx, []ownerlifecycle.ExpectedOwner{{Owner: claim.owner, Generation: claim.ownerGeneration}}, func(effectCtx context.Context) error {
		return p.deliver(effectCtx, claim)
	})
	if errors.Is(err, ownerlifecycle.ErrOwnerNotActive) || errors.Is(err, ownerlifecycle.ErrGenerationChanged) || errors.Is(err, ownerlifecycle.ErrTerminalOwner) {
		return 1, nil
	}
	return 1, err
}

func (p *LaunchPlus) deliver(ctx context.Context, claim launchPlusClaim) error {
	// Listing also creates a missing customer using the exact AppView UUID.
	// On retry, recognize a grant whose response or local commit was lost.
	snapshot, err := p.provider.ListCustomerSubscriptions(ctx, claim.customerID)
	if err != nil {
		return fmt.Errorf("read launch Plus customer subscriptions: %w", err)
	}
	if !snapshot.Complete {
		return errors.New("launch Plus customer subscriptions are incomplete")
	}
	if !p.grantVisible(snapshot, claim.expiresAt) {
		if !p.entitlementOK.Load() {
			if err := p.provider.ValidateLaunchPlusEntitlement(ctx, p.entitlementID); err != nil {
				return fmt.Errorf("validate launch Plus entitlement: %w", err)
			}
			p.entitlementOK.Store(true)
		}
		if err := p.provider.GrantPromotionalEntitlement(ctx, claim.customerID, p.entitlementID, claim.expiresAt); err != nil {
			return fmt.Errorf("grant launch Plus entitlement: %w", err)
		}
		snapshot, err = p.provider.ListCustomerSubscriptions(ctx, claim.customerID)
		if err != nil {
			return fmt.Errorf("verify launch Plus customer subscriptions: %w", err)
		}
		if !p.grantVisible(snapshot, claim.expiresAt) {
			return errors.New("launch Plus entitlement is not visible in RevenueCat")
		}
	}

	return p.owners.WithActiveEffectTransaction(ctx, func(tx pgx.Tx) error {
		now := p.now()
		command, err := tx.Exec(ctx, `UPDATE billing_launch_plus_grants SET granted_at=$3
			WHERE billing_account_id=$1 AND next_attempt_at=$2 AND granted_at IS NULL`, claim.accountID, claim.retryAt, now)
		if err != nil {
			return fmt.Errorf("complete launch Plus grant: %w", err)
		}
		if command.RowsAffected() == 0 {
			return nil
		}
		_, err = tx.Exec(ctx, `UPDATE billing_accounts
			SET requested_generation=requested_generation+1,
				reconciliation_requested_at=$2,next_attempt_at=$2,updated_at=$2
			WHERE id=$1 AND state='active'`, claim.accountID, now)
		if err != nil {
			return fmt.Errorf("queue launch Plus reconciliation: %w", err)
		}
		return nil
	})
}

func (p *LaunchPlus) grantVisible(snapshot CompleteSnapshot, expiresAt time.Time) bool {
	if !snapshot.Complete {
		return false
	}
	for _, subscription := range snapshot.Subscriptions {
		if subscription.Store != "promotional" || subscription.Environment != "production" || !subscription.GivesAccess {
			continue
		}
		expiry := promotionalExpiry(subscription)
		if expiry == nil || expiry.UnixMilli() < expiresAt.UnixMilli() {
			continue
		}
		for _, entitlement := range subscription.Entitlements {
			if entitlement.ID == p.entitlementID && entitlement.ProjectID == p.catalog.projectID && entitlement.LookupKey == string(TierPlus) {
				return true
			}
		}
	}
	return false
}
