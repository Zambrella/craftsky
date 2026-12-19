package push

import (
	"bytes"
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/notifications"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/testdb"
)

type permissiveLifecycleFence struct{}

type recordingLifecycleFence struct {
	owners []syntax.DID
}

func (permissiveLifecycleFence) WithActiveOwners(
	ctx context.Context,
	_ []syntax.DID,
	callback func(context.Context) error,
) error {
	return callback(ctx)
}

func (fence *recordingLifecycleFence) WithActiveOwners(
	ctx context.Context,
	owners []syntax.DID,
	callback func(context.Context) error,
) error {
	fence.owners = append([]syntax.DID(nil), owners...)
	return callback(ctx)
}

func newTestDispatcher(
	t *testing.T,
	pool *pgxpool.Pool,
	sender Sender,
	options DispatcherOptions,
) *Dispatcher {
	t.Helper()
	options.LifecycleFence = permissiveLifecycleFence{}
	dispatcher, err := NewDispatcherValidated(pool, sender, options)
	if err != nil {
		t.Fatalf("NewDispatcherValidated: %v", err)
	}
	return dispatcher
}

type blockingSender struct {
	mu       sync.Mutex
	results  []ProviderResult
	requests []SendRequest
	started  chan int
	release  chan struct{}
}

type advancingSender struct {
	now      *time.Time
	advance  time.Duration
	requests []SendRequest
}

type queueObserver struct {
	pending int
	age     time.Duration
}

type privacyObserver struct{ values []string }

type pushOperationObservation struct {
	stage, platform, semantics, outcome string
	duration                            time.Duration
	count                               int64
}

type operationObserver struct {
	mu         sync.Mutex
	operations []pushOperationObservation
}

type claimedDeliveryRowsStub struct {
	remaining int
	err       error
	closed    bool
}

func (rows *claimedDeliveryRowsStub) Next() bool {
	if rows.remaining == 0 {
		return false
	}
	rows.remaining--
	return true
}

func (*claimedDeliveryRowsStub) Scan(...any) error {
	return nil
}

func (rows *claimedDeliveryRowsStub) Err() error {
	return rows.err
}

func (rows *claimedDeliveryRowsStub) Close() {
	rows.closed = true
}

func TestScanClaimedDeliveriesRejectsPrefixOnTerminalError(t *testing.T) {
	sentinel := errors.New("claim iterator failed after prefix")
	rows := &claimedDeliveryRowsStub{remaining: 1, err: sentinel}

	deliveries, err := scanClaimedDeliveries(rows)
	if !errors.Is(err, sentinel) {
		t.Fatalf("error = %v, want terminal iterator error", err)
	}
	if len(deliveries) != 0 {
		t.Fatalf("deliveries = %v, want no usable partial prefix", deliveries)
	}
	if !rows.closed {
		t.Fatal("rows were not closed before returning")
	}
}

func (o *privacyObserver) ObservePushDelivery(platform, result string) {
	o.values = append(o.values, platform, result)
}
func (o *privacyObserver) ObservePushQueue(pending int, age time.Duration) {
	o.values = append(o.values, fmt.Sprint(pending), age.String())
}

func (*operationObserver) ObservePushDelivery(string, string) {}

func (*operationObserver) ObservePushQueue(int, time.Duration) {}

func (o *operationObserver) ObservePushOperation(
	stage string,
	platform string,
	semantics string,
	outcome string,
	duration time.Duration,
	count int64,
) {
	o.mu.Lock()
	defer o.mu.Unlock()
	o.operations = append(o.operations, pushOperationObservation{
		stage: stage, platform: platform, semantics: semantics, outcome: outcome,
		duration: duration, count: count,
	})
}

func (o *operationObserver) hasOperation(stage, outcome string, count int64) bool {
	o.mu.Lock()
	defer o.mu.Unlock()
	for _, operation := range o.operations {
		if operation.stage == stage && operation.outcome == outcome && operation.count == count {
			return true
		}
	}
	return false
}

func (o *operationObserver) operation(stage string) (pushOperationObservation, bool) {
	o.mu.Lock()
	defer o.mu.Unlock()
	for _, operation := range o.operations {
		if operation.stage == stage {
			return operation, true
		}
	}
	return pushOperationObservation{}, false
}

type sentinelFailureSender struct{ sentinel string }

func (s sentinelFailureSender) Send(context.Context, SendRequest) (ProviderResult, error) {
	return ProviderResult{Class: ResultRetryable}, errors.New("provider failure included " + s.sentinel)
}

type contextBlockingSender struct {
	request  SendRequest
	deadline time.Time
	started  chan struct{}
	canceled chan struct{}
}

type deadlineCaptureSender struct {
	request  SendRequest
	deadline time.Time
	calls    int
}

type closingSuccessSender struct{ pool *pgxpool.Pool }

func (sender closingSuccessSender) Send(
	context.Context,
	SendRequest,
) (ProviderResult, error) {
	sender.pool.Close()
	return ProviderResult{Class: ResultSuccess}, nil
}

func (s *deadlineCaptureSender) Send(
	ctx context.Context,
	request SendRequest,
) (ProviderResult, error) {
	s.calls++
	s.request = request
	s.deadline, _ = ctx.Deadline()
	return ProviderResult{Class: ResultSuccess}, nil
}

func (s *contextBlockingSender) Send(ctx context.Context, request SendRequest) (ProviderResult, error) {
	s.request = request
	s.deadline, _ = ctx.Deadline()
	if s.started != nil {
		close(s.started)
	}
	<-ctx.Done()
	if s.canceled != nil {
		close(s.canceled)
	}
	return ProviderResult{Class: ResultRetryable}, ctx.Err()
}

func (*queueObserver) ObservePushDelivery(string, string) {}
func (o *queueObserver) ObservePushQueue(pending int, age time.Duration) {
	o.pending = pending
	o.age = age
}

func (s *advancingSender) Send(_ context.Context, request SendRequest) (ProviderResult, error) {
	s.requests = append(s.requests, request)
	*s.now = s.now.Add(s.advance)
	return ProviderResult{Class: ResultSuccess}, nil
}

func (s *blockingSender) Send(_ context.Context, request SendRequest) (ProviderResult, error) {
	s.mu.Lock()
	call := len(s.requests)
	s.requests = append(s.requests, request)
	result := ProviderResult{Class: ResultSuccess}
	if call < len(s.results) {
		result = s.results[call]
	}
	s.mu.Unlock()
	s.started <- call
	<-s.release
	return result, nil
}

func (s *blockingSender) requestCount() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.requests)
}

type scriptedSender struct {
	mu       sync.Mutex
	results  []ProviderResult
	requests []SendRequest
	sent     chan struct{}
}

func (s *scriptedSender) Send(_ context.Context, request SendRequest) (ProviderResult, error) {
	s.mu.Lock()
	s.requests = append(s.requests, request)
	if s.sent != nil {
		select {
		case s.sent <- struct{}{}:
		default:
		}
	}
	if len(s.results) == 0 {
		s.mu.Unlock()
		return ProviderResult{Class: ResultSuccess}, nil
	}
	result := s.results[0]
	s.results = s.results[1:]
	s.mu.Unlock()
	if result.Class == ResultRetryable {
		return result, errors.New("provider unavailable")
	}
	return result, nil
}

func (s *scriptedSender) requestCount() int {
	s.mu.Lock()
	defer s.mu.Unlock()
	return len(s.requests)
}

func TestDispatcherIT001ProjectsCanonicalRoutingFacts(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	const sourceURI = "at://did:plc:actor/social.craftsky.feed.post/source"
	const subjectURI = "at://did:plc:recipient/social.craftsky.feed.post/subject"
	const rootURI = "at://did:plc:root/social.craftsky.feed.post/root"
	if _, err := pool.Exec(
		context.Background(),
		`UPDATE notification_events SET source_uri=$1,subject_uri=$2,root_uri=$3 WHERE id='00000000-0000-0000-0000-000000000001'`,
		sourceURI,
		subjectURI,
		rootURI,
	); err != nil {
		t.Fatal(err)
	}

	sender := &scriptedSender{}
	now := time.Now().UTC()
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: func() time.Time { return now }})
	if n, err := dispatcher.ProcessBatch(context.Background(), "worker"); err != nil || n != 1 {
		t.Fatalf("n=%d err=%v", n, err)
	}
	if len(sender.requests) != 1 {
		t.Fatalf("send requests = %d", len(sender.requests))
	}

	request := sender.requests[0]
	if request.RoutingFacts.ActorDID.String() != "did:plc:actor" ||
		request.RoutingFacts.SourceURI.String() != sourceURI ||
		request.RoutingFacts.SubjectURI.String() != subjectURI ||
		request.RoutingFacts.RootURI.String() != rootURI {
		t.Fatalf("routing facts = %#v", request.RoutingFacts)
	}
	if request.Token != "secret-token" ||
		request.Platform != "ios" ||
		request.AccountSubscriptionID != "30000000-0000-0000-0000-000000000001" ||
		request.ActorDisplayName != "Alice" ||
		request.TTL <= 0 {
		t.Fatalf("unchanged send metadata = %#v", request)
	}
}

func TestDispatcherDispatchesActorlessModerationWithSafeAccountRouting(t *testing.T) {
	pool := dispatcherPool(t)
	seedModerationDelivery(t, pool, time.Now().Add(6*time.Hour))
	if _, err := pool.Exec(context.Background(), `
		CREATE OR REPLACE FUNCTION appview_owner_is_terminal(candidate_did TEXT)
		RETURNS BOOLEAN LANGUAGE SQL IMMUTABLE
		AS $$ SELECT candidate_did IS NULL $$
	`); err != nil {
		t.Fatal(err)
	}
	sender := &scriptedSender{}
	fence := &recordingLifecycleFence{}
	dispatcher, err := NewDispatcherValidated(pool, sender, DispatcherOptions{LifecycleFence: fence})
	if err != nil {
		t.Fatal(err)
	}

	if n, err := dispatcher.ProcessBatch(context.Background(), "worker"); err != nil || n != 1 {
		t.Fatalf("n=%d err=%v", n, err)
	}
	if len(sender.requests) != 1 {
		t.Fatalf("send requests=%d, want 1", len(sender.requests))
	}
	request := sender.requests[0]
	if request.Category != "moderation" || request.RoutingFacts.ActorDID != "" || request.ActorDisplayName != "" {
		t.Fatalf("actorless moderation request=%+v", request)
	}
	if request.AccountSubscriptionID != "30000000-0000-0000-0000-000000000001" ||
		request.RoutingFacts.CaseReference != "MOD-550e8400-e29b-41d4-a716-446655440000" {
		t.Fatalf("safe routing facts=%+v", request)
	}
	if len(fence.owners) != 1 || fence.owners[0] != "did:plc:viewer" {
		t.Fatalf("lifecycle owners=%v, want recipient only", fence.owners)
	}
}

func TestDispatcherSuppressesActorlessModerationWhenCurrentPreferenceIsDisabled(t *testing.T) {
	pool := dispatcherPool(t)
	seedModerationDelivery(t, pool, time.Now().Add(6*time.Hour))
	sender := &scriptedSender{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
		VALUES('did:plc:viewer','moderation','everyone',false)
	`); err != nil {
		t.Fatal(err)
	}

	if err := dispatcher.processClaim(context.Background(), items[0]); err != nil {
		t.Fatal(err)
	}
	if sender.requestCount() != 0 {
		t.Fatalf("provider sends=%d, want 0", sender.requestCount())
	}
	var status string
	if err := pool.QueryRow(context.Background(), `SELECT status FROM push_deliveries`).Scan(&status); err != nil {
		t.Fatal(err)
	}
	if status != "cancelled" {
		t.Fatalf("delivery status=%q, want cancelled", status)
	}
}

func TestDispatcherRetriesActorlessModerationWithSameSafeRouting(t *testing.T) {
	pool := dispatcherPool(t)
	seedModerationDelivery(t, pool, time.Now().UTC().Add(6*time.Hour))
	now := time.Now().UTC().Add(time.Second)
	sender := &scriptedSender{results: []ProviderResult{{Class: ResultRetryable}, {Class: ResultSuccess}}}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: func() time.Time { return now }})

	if n, err := dispatcher.ProcessBatch(context.Background(), "worker"); err != nil || n != 1 {
		t.Fatalf("first batch n=%d err=%v", n, err)
	}
	now = now.Add(2 * time.Second)
	if n, err := dispatcher.ProcessBatch(context.Background(), "worker"); err != nil || n != 1 {
		t.Fatalf("retry batch n=%d err=%v", n, err)
	}
	if len(sender.requests) != 2 {
		t.Fatalf("provider sends=%d, want 2", len(sender.requests))
	}
	for _, request := range sender.requests {
		if request.AccountSubscriptionID != "30000000-0000-0000-0000-000000000001" ||
			request.RoutingFacts.CaseReference != "MOD-550e8400-e29b-41d4-a716-446655440000" ||
			request.RoutingFacts.ActorDID != "" {
			t.Fatalf("retry routing changed or gained actor: %+v", request)
		}
	}
}

func TestDispatcherSuppressesRelationshipProtectedDeliveryBeforeProviderSend(t *testing.T) {
	for _, setup := range []struct {
		name string
		sql  string
	}{
		{name: "mute", sql: `INSERT INTO actor_mutes(owner_did,subject_did) VALUES('did:plc:viewer','did:plc:actor')`},
		{name: "inbound block", sql: `INSERT INTO pds_set_aggregates(kind,actor_did,subject_did) VALUES('block','did:plc:actor','did:plc:viewer')`},
	} {
		t.Run(setup.name, func(t *testing.T) {
			pool := dispatcherPool(t)
			seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
			if _, err := pool.Exec(context.Background(), setup.sql); err != nil {
				t.Fatal(err)
			}
			sender := &scriptedSender{}
			dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{})
			if n, err := dispatcher.ProcessBatch(context.Background(), "worker"); err != nil || n != 0 {
				t.Fatalf("n=%d err=%v", n, err)
			}
			if sender.requestCount() != 0 {
				t.Fatalf("provider sends = %d, want 0", sender.requestCount())
			}
		})
	}
}

func TestDispatcherRechecksNotificationPreferenceBeforeProviderSend(t *testing.T) {
	tests := []struct {
		name  string
		scope string
		push  bool
	}{
		{name: "category disabled", scope: "everyone", push: false},
		{name: "scope narrowed without follow", scope: "peopleIFollow", push: true},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			pool := dispatcherPool(t)
			seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
			sender := &scriptedSender{}
			dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{})
			items, err := dispatcher.claimOne(context.Background(), "worker")
			if err != nil || len(items) != 1 {
				t.Fatalf("claims=%d err=%v", len(items), err)
			}
			if _, err := pool.Exec(context.Background(), `
				INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
				VALUES('did:plc:viewer','like',$1,$2)
			`, test.scope, test.push); err != nil {
				t.Fatal(err)
			}

			if err := dispatcher.processClaim(context.Background(), items[0]); err != nil {
				t.Fatal(err)
			}
			if sender.requestCount() != 0 {
				t.Fatalf("provider sends=%d, want 0 after preference change", sender.requestCount())
			}
		})
	}
}

func TestDispatcherRechecksPeopleIFollowRelationshipBeforeProviderSend(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
		VALUES('did:plc:viewer','like','peopleIFollow',true);
		INSERT INTO pds_set_aggregates(kind,actor_did,subject_did)
		VALUES('follow','did:plc:viewer','did:plc:actor')
	`); err != nil {
		t.Fatal(err)
	}
	sender := &scriptedSender{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}
	if _, err := pool.Exec(context.Background(), `
		DELETE FROM pds_set_aggregates
		WHERE kind='follow' AND actor_did='did:plc:viewer' AND subject_did='did:plc:actor'
	`); err != nil {
		t.Fatal(err)
	}

	if err := dispatcher.processClaim(context.Background(), items[0]); err != nil {
		t.Fatal(err)
	}
	if sender.requestCount() != 0 {
		t.Fatalf("provider sends=%d, want 0 after unfollow", sender.requestCount())
	}
}

func TestDispatcherTerminallySettlesCurrentEligibilityInvalidation(t *testing.T) {
	tests := []struct {
		name        string
		beforeClaim func(*testing.T, *pgxpool.Pool)
		invalidate  func(*testing.T, *pgxpool.Pool)
		restore     func(*testing.T, *pgxpool.Pool)
	}{
		{
			name: "actor hidden after claim",
			invalidate: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(t.Context(), `
					INSERT INTO moderation_outputs(source_did,subject_type,subject_did,value,action,indexed_at)
					VALUES('did:plc:moderator','account','did:plc:actor','hide','apply',now())
				`); err != nil {
					t.Fatal(err)
				}
			},
			restore: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(t.Context(), `DELETE FROM moderation_outputs`); err != nil {
					t.Fatal(err)
				}
			},
		},
		{
			name: "route reactivated after claim",
			invalidate: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(t.Context(), `
					UPDATE push_account_subscriptions SET active=false,deactivated_at=clock_timestamp();
					UPDATE push_account_subscriptions SET active=true
				`); err != nil {
					t.Fatal(err)
				}
			},
			restore: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(t.Context(), `UPDATE push_account_subscriptions SET deactivated_at=NULL`); err != nil {
					t.Fatal(err)
				}
			},
		},
		{
			name: "category disabled",
			invalidate: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(context.Background(), `
					INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
					VALUES('did:plc:viewer','like','everyone',false)
				`); err != nil {
					t.Fatal(err)
				}
			},
			restore: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(context.Background(), `
					UPDATE notification_preferences SET push_enabled=true
					WHERE account_did='did:plc:viewer' AND category='like'
				`); err != nil {
					t.Fatal(err)
				}
			},
		},
		{
			name: "scope narrowed without follow",
			invalidate: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(context.Background(), `
					INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
					VALUES('did:plc:viewer','like','peopleIFollow',true)
				`); err != nil {
					t.Fatal(err)
				}
			},
			restore: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(context.Background(), `
					UPDATE notification_preferences SET scope='everyone'
					WHERE account_did='did:plc:viewer' AND category='like'
				`); err != nil {
					t.Fatal(err)
				}
			},
		},
		{
			name: "follow removed after claim",
			beforeClaim: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(context.Background(), `
					INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
					VALUES('did:plc:viewer','like','peopleIFollow',true);
					INSERT INTO pds_set_aggregates(kind,actor_did,subject_did)
					VALUES('follow','did:plc:viewer','did:plc:actor')
				`); err != nil {
					t.Fatal(err)
				}
			},
			invalidate: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(context.Background(), `
					DELETE FROM pds_set_aggregates
					WHERE kind='follow' AND actor_did='did:plc:viewer' AND subject_did='did:plc:actor'
				`); err != nil {
					t.Fatal(err)
				}
			},
			restore: func(t *testing.T, pool *pgxpool.Pool) {
				t.Helper()
				if _, err := pool.Exec(context.Background(), `
					INSERT INTO pds_set_aggregates(kind,actor_did,subject_did)
					VALUES('follow','did:plc:viewer','did:plc:actor')
				`); err != nil {
					t.Fatal(err)
				}
			},
		},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			pool := dispatcherPool(t)
			base := time.Now().UTC().Add(time.Second).Truncate(time.Microsecond)
			seedDelivery(t, pool, "pending", base.Add(6*time.Hour))
			if test.beforeClaim != nil {
				test.beforeClaim(t, pool)
			}
			now := base
			sender := &scriptedSender{}
			observer := &operationObserver{}
			dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{
				Now: func() time.Time { return now }, BatchSize: 1,
				LeaseDuration: time.Minute, Observer: observer,
			})
			items, err := dispatcher.claimOne(context.Background(), "worker")
			if err != nil || len(items) != 1 {
				t.Fatalf("claims=%d err=%v", len(items), err)
			}
			test.invalidate(t, pool)

			if err := dispatcher.processClaim(context.Background(), items[0]); err != nil {
				t.Fatal(err)
			}
			if sender.requestCount() != 0 {
				t.Fatalf("provider sends=%d, want 0 after eligibility invalidation", sender.requestCount())
			}
			var status string
			var leaseOwner sql.NullString
			var leaseExpiresAt sql.NullTime
			if err := pool.QueryRow(context.Background(), `
				SELECT status,lease_owner,lease_expires_at FROM push_deliveries
			`).Scan(&status, &leaseOwner, &leaseExpiresAt); err != nil {
				t.Fatal(err)
			}
			if status != "cancelled" || leaseOwner.Valid || leaseExpiresAt.Valid {
				t.Fatalf(
					"terminal settlement status=%q owner=%v expiry=%v, want cancelled with no lease",
					status, leaseOwner, leaseExpiresAt,
				)
			}
			if !observer.hasOperation("finalization", "cancelled", 1) {
				t.Fatalf("operations=%+v, want cancelled finalization", observer.operations)
			}

			test.restore(t, pool)
			now = base.Add(2 * time.Minute)
			processed, err := dispatcher.ProcessBatch(context.Background(), "later-worker")
			if err != nil {
				t.Fatal(err)
			}
			if processed != 0 || sender.requestCount() != 0 {
				t.Fatalf(
					"restored eligibility processed=%d sends=%d, want terminal delivery untouched",
					processed, sender.requestCount(),
				)
			}
		})
	}
}

func TestDispatcherMatchesSubscriptionActivationCapturedDuringFanout(t *testing.T) {
	pool := dispatcherPool(t)
	ctx := t.Context()
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	if _, err := pool.Exec(ctx, `UPDATE push_deliveries SET subscription_activation_generation = 1`); err != nil {
		t.Fatal(err)
	}

	// A projection may have opened its transaction before a concurrent
	// re-registration, then select the new active subscription at fan-out.
	fanout, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer fanout.Rollback(ctx)
	if _, err := pool.Exec(ctx, `UPDATE push_account_subscriptions SET active=false,deactivated_at=clock_timestamp()`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE push_account_subscriptions SET active=true,deactivated_at=NULL`); err != nil {
		t.Fatal(err)
	}
	if err := notifications.NewService().Activate(ctx, fanout, notifications.Activation{
		RecipientDID: "did:plc:viewer",
		ActorDID:     "did:plc:actor",
		Category:     notifications.Like,
		SubjectKey:   "new-subject",
		SourceURI:    "at://did:plc:actor/social.craftsky.feed.like/new-like",
		SourceRkey:   "new-like",
		SourceCID:    "new-cid",
		ActivityAt:   time.Now(),
	}); err != nil {
		t.Fatal(err)
	}
	if err := fanout.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	// Conversely an older activation is still stale if its timestamp looks new.
	if _, err := pool.Exec(ctx, `UPDATE push_deliveries SET created_at=clock_timestamp() WHERE subscription_activation_generation=1`); err != nil {
		t.Fatal(err)
	}
	var generation int64
	var wouldFailTimestampFence bool
	if err := pool.QueryRow(ctx, `
		SELECT d.subscription_activation_generation,d.created_at<=s.deactivated_at
		FROM push_deliveries d
		JOIN notification_events n ON n.id=d.notification_id
		JOIN push_account_subscriptions s ON s.id=d.account_subscription_id
		WHERE n.subject_key='new-subject'
	`).Scan(&generation, &wouldFailTimestampFence); err != nil || generation != 2 || !wouldFailTimestampFence {
		t.Fatalf("generation=%d old timestamp=%t err=%v", generation, wouldFailTimestampFence, err)
	}

	sender := &scriptedSender{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{BatchSize: 2, Concurrency: 1})
	if processed, err := dispatcher.ProcessBatch(ctx, "worker"); err != nil || processed != 2 {
		t.Fatalf("processed=%d err=%v", processed, err)
	}
	var older, newer string
	if err := pool.QueryRow(ctx, `
		SELECT max(status) FILTER (WHERE subscription_activation_generation=1),
		       max(status) FILTER (WHERE subscription_activation_generation=2)
		FROM push_deliveries
	`).Scan(&older, &newer); err != nil || sender.requestCount() != 1 || older != "cancelled" || newer != "succeeded" {
		t.Fatalf("sends=%d older=%s newer=%s err=%v", sender.requestCount(), older, newer, err)
	}
}

func TestDispatcherEligibilityCancellationDoesNotCancelAfterTokenRotation(t *testing.T) {
	pool := dispatcherPool(t)
	base := time.Now().UTC().Add(time.Second).Truncate(time.Microsecond)
	seedDelivery(t, pool, "pending", base.Add(6*time.Hour))
	now := base
	observer := &operationObserver{}
	dispatcher := newTestDispatcher(t, pool, &scriptedSender{}, DispatcherOptions{
		Now: func() time.Time { return now }, BatchSize: 1,
		LeaseDuration: time.Minute, Observer: observer,
	})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}
	item := items[0]
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
		VALUES('did:plc:viewer','like','everyone',false)
	`); err != nil {
		t.Fatal(err)
	}

	current, err := dispatcher.currentDeliveryStatus(context.Background(), pool, item, now)
	if err != nil {
		t.Fatal(err)
	}
	if !current.routeOwned || current.eligible {
		t.Fatalf("current delivery state=%+v, want owned but ineligible", current)
	}
	if _, err := pool.Exec(context.Background(), `
		UPDATE push_installations
		SET fcm_token='rotated-token',updated_at=now()
		WHERE id='10000000-0000-0000-0000-000000000001'
	`); err != nil {
		t.Fatal(err)
	}

	if err := dispatcher.cancelEligibilityInvalid(context.Background(), pool, item, now); err != nil {
		t.Fatal(err)
	}
	var status, token string
	var leaseOwner sql.NullString
	var leaseExpiresAt sql.NullTime
	if err := pool.QueryRow(context.Background(), `
		SELECT d.status,d.lease_owner,d.lease_expires_at,i.fcm_token
		FROM push_deliveries d
		JOIN push_account_subscriptions s ON s.id=d.account_subscription_id
		JOIN push_installations i ON i.id=s.installation_id
		WHERE d.id=$1
	`, item.id).Scan(&status, &leaseOwner, &leaseExpiresAt, &token); err != nil {
		t.Fatal(err)
	}
	if status != "leased" || leaseOwner.String != item.leaseToken ||
		!leaseExpiresAt.Time.Equal(item.leaseExpiresAt) || token != "rotated-token" {
		t.Fatalf(
			"rotated route status=%q owner=%q expiry=%s token=%q, want old lease untouched on rotated-token",
			status, leaseOwner.String, leaseExpiresAt.Time, token,
		)
	}
	if !observer.hasOperation("finalization", "stale", 1) {
		t.Fatalf("operations=%+v, want stale finalization after token rotation", observer.operations)
	}
}

func TestDispatcherAllowsPeopleIFollowWhenRelationshipIsStillCurrent(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
		VALUES('did:plc:viewer','like','peopleIFollow',true);
		INSERT INTO pds_set_aggregates(kind,actor_did,subject_did)
		VALUES('follow','did:plc:viewer','did:plc:actor')
	`); err != nil {
		t.Fatal(err)
	}
	sender := &scriptedSender{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}
	if err := dispatcher.processClaim(context.Background(), items[0]); err != nil {
		t.Fatal(err)
	}
	if sender.requestCount() != 1 {
		t.Fatalf("provider sends=%d, want 1 for a current followed actor", sender.requestCount())
	}
}

func TestDispatcherNeverClaimsDeliveryForTerminalActor(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	if _, err := pool.Exec(context.Background(), `
		CREATE OR REPLACE FUNCTION appview_owner_is_terminal(candidate_did TEXT)
		RETURNS BOOLEAN
		LANGUAGE SQL
		IMMUTABLE
		AS $$ SELECT candidate_did = 'did:plc:actor' $$
	`); err != nil {
		t.Fatal(err)
	}

	sender := &scriptedSender{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{})
	if n, err := dispatcher.ProcessBatch(context.Background(), "terminal-fence"); err != nil || n != 0 {
		t.Fatalf("n=%d err=%v, want no claimed terminal delivery", n, err)
	}
	if sender.requestCount() != 0 {
		t.Fatalf("provider sends=%d, want 0", sender.requestCount())
	}
	var status string
	if err := pool.QueryRow(context.Background(), `
		SELECT status FROM push_deliveries
		WHERE id='40000000-0000-0000-0000-000000000001'
	`).Scan(&status); err != nil {
		t.Fatal(err)
	}
	if status != "pending" {
		t.Fatalf("delivery status=%q, want pending for later purge", status)
	}
}

func TestDispatcherIT012ProjectsTargetContentRole(t *testing.T) {
	tests := []struct {
		name       string
		category   string
		subjectURI string
		quotedURI  string
		want       ContentRole
	}{
		{"root post", "like", "at://did:plc:viewer/social.craftsky.feed.post/root", "", ContentRolePost},
		{"direct comment", "like", "at://did:plc:viewer/social.craftsky.feed.post/comment", "", ContentRoleComment},
		{"nested reply", "reply", "at://did:plc:viewer/social.craftsky.feed.post/reply", "", ContentRoleReply},
		{"quoted target", "quote", "at://did:plc:actor/social.craftsky.feed.post/quote", "at://did:plc:viewer/social.craftsky.feed.post/comment", ContentRoleComment},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			pool := dispatcherPool(t)
			seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
			if _, err := pool.Exec(context.Background(), `
				INSERT INTO craftsky_posts(uri,reply_root_uri,reply_parent_uri) VALUES
				('at://did:plc:viewer/social.craftsky.feed.post/root',NULL,NULL),
				('at://did:plc:viewer/social.craftsky.feed.post/comment','at://did:plc:viewer/social.craftsky.feed.post/root','at://did:plc:viewer/social.craftsky.feed.post/root'),
				('at://did:plc:viewer/social.craftsky.feed.post/reply','at://did:plc:viewer/social.craftsky.feed.post/root','at://did:plc:viewer/social.craftsky.feed.post/comment')
			`); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(
				context.Background(),
				`UPDATE notification_events SET category=$1,subject_uri=$2,quoted_uri=NULLIF($3,'') WHERE id='00000000-0000-0000-0000-000000000001'`,
				test.category,
				test.subjectURI,
				test.quotedURI,
			); err != nil {
				t.Fatal(err)
			}

			sender := &scriptedSender{}
			now := time.Now().UTC()
			dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: func() time.Time { return now }})
			if n, err := dispatcher.ProcessBatch(context.Background(), "worker"); err != nil || n != 1 {
				t.Fatalf("n=%d err=%v", n, err)
			}
			if got := sender.requests[0].RoutingFacts.TargetRole; got != test.want {
				t.Fatalf("target role = %q, want %q", got, test.want)
			}
		})
	}
}

func TestDispatcherRetriesThenSucceedsAndDoesNotResendSuccess(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	sender := &scriptedSender{results: []ProviderResult{{Class: ResultRetryable}, {Class: ResultSuccess}}}
	now := time.Now().UTC()
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{BatchSize: 10, LeaseDuration: time.Minute, Now: func() time.Time { return now }, Jitter: func() float64 { return 0 }})
	if n, err := dispatcher.ProcessBatch(context.Background(), "worker-1"); err != nil || n != 1 {
		t.Fatalf("first n=%d err=%v", n, err)
	}
	now = now.Add(2 * time.Second)
	if n, err := dispatcher.ProcessBatch(context.Background(), "worker-1"); err != nil || n != 1 {
		t.Fatalf("second n=%d err=%v", n, err)
	}
	if n, err := dispatcher.ProcessBatch(context.Background(), "worker-1"); err != nil || n != 0 {
		t.Fatalf("third n=%d err=%v", n, err)
	}
	var status string
	var attempts int
	if err := pool.QueryRow(context.Background(), `SELECT status,attempts FROM push_deliveries`).Scan(&status, &attempts); err != nil {
		t.Fatal(err)
	}
	if status != "succeeded" || attempts != 2 || len(sender.requests) != 2 {
		t.Fatalf("status=%s attempts=%d sends=%d", status, attempts, len(sender.requests))
	}
}

func TestDispatcherExpiresWithoutSendingAndInvalidTokenDeactivatesInstallation(t *testing.T) {
	t.Run("expired", func(t *testing.T) {
		pool := dispatcherPool(t)
		seedDelivery(t, pool, "pending", time.Now().Add(-time.Minute))
		sender := &scriptedSender{}
		d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 10, LeaseDuration: time.Minute})
		if n, err := d.ProcessBatch(context.Background(), "w"); err != nil || n != 1 {
			t.Fatalf("n=%d err=%v", n, err)
		}
		var status string
		_ = pool.QueryRow(context.Background(), `SELECT status FROM push_deliveries`).Scan(&status)
		if status != "expired" || len(sender.requests) != 0 {
			t.Fatalf("status=%s sends=%d", status, len(sender.requests))
		}
	})
	t.Run("invalid token", func(t *testing.T) {
		pool := dispatcherPool(t)
		seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
		sender := &scriptedSender{results: []ProviderResult{{Class: ResultInvalidToken}}}
		d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 10, LeaseDuration: time.Minute})
		if _, err := d.ProcessBatch(context.Background(), "w"); err != nil {
			t.Fatal(err)
		}
		var active bool
		_ = pool.QueryRow(context.Background(), `SELECT active FROM push_installations`).Scan(&active)
		if active {
			t.Fatal("installation still active")
		}
	})
}

func TestDispatchersClaimOneDeliveryOnceAndRecoverExpiredLease(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	sender := &scriptedSender{}
	d1 := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute})
	d2 := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute})
	var wg sync.WaitGroup
	wg.Add(2)
	errs := make(chan error, 2)
	go func() { defer wg.Done(); _, err := d1.ProcessBatch(context.Background(), "one"); errs <- err }()
	go func() { defer wg.Done(); _, err := d2.ProcessBatch(context.Background(), "two"); errs <- err }()
	wg.Wait()
	close(errs)
	for err := range errs {
		if err != nil {
			t.Fatal(err)
		}
	}
	if len(sender.requests) != 1 {
		t.Fatalf("concurrent sends=%d", len(sender.requests))
	}

	if _, err := pool.Exec(context.Background(), `UPDATE push_deliveries SET status='leased',sent_at=NULL,lease_owner='crashed',lease_expires_at=now()-interval '1 minute'`); err != nil {
		t.Fatal(err)
	}
	if _, err := d1.ProcessBatch(context.Background(), "recovery"); err != nil {
		t.Fatal(err)
	}
	if len(sender.requests) != 2 {
		t.Fatalf("lease recovery sends=%d", len(sender.requests))
	}
}

func TestDispatcherObservesRecoveredLeaseCount(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	if _, err := pool.Exec(context.Background(), `
		UPDATE push_deliveries
		SET status='leased',lease_owner='crashed',
		    lease_expires_at=now()-interval '1 minute'
	`); err != nil {
		t.Fatal(err)
	}

	observer := &operationObserver{}
	dispatcher := newTestDispatcher(t, pool, &scriptedSender{}, DispatcherOptions{
		Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute,
		Observer: observer,
	})
	if _, err := dispatcher.ProcessBatch(context.Background(), "recovery"); err != nil {
		t.Fatal(err)
	}
	if !observer.hasOperation("lease_recovery", "reclaimed", 1) {
		t.Fatalf("operations = %+v, want one reclaimed-lease observation", observer.operations)
	}
}

func TestDispatcherDoesNotSendClaimedDeliveryCancelledBeforeItsTurn(t *testing.T) {
	pool := dispatcherPool(t)
	deadline := time.Now().Add(6 * time.Hour)
	seedDelivery(t, pool, "pending", deadline)
	seedSecondDelivery(t, pool, deadline)
	sender := &blockingSender{started: make(chan int, 2), release: make(chan struct{}, 2)}
	d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 2, Concurrency: 1, LeaseDuration: time.Minute})

	done := make(chan error, 1)
	go func() { _, err := d.ProcessBatch(context.Background(), "worker"); done <- err }()
	if call := <-sender.started; call != 0 {
		t.Fatalf("first call = %d", call)
	}
	if _, err := pool.Exec(context.Background(), `UPDATE push_deliveries SET status='cancelled',lease_owner=NULL,lease_expires_at=NULL WHERE id='40000000-0000-0000-0000-000000000002'`); err != nil {
		t.Fatal(err)
	}
	sender.release <- struct{}{}
	select {
	case <-sender.started:
		sender.release <- struct{}{}
	case <-time.After(500 * time.Millisecond):
	}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	if got := sender.requestCount(); got != 1 {
		t.Fatalf("send calls = %d, want 1", got)
	}
	var status string
	if err := pool.QueryRow(context.Background(), `SELECT status FROM push_deliveries WHERE id='40000000-0000-0000-0000-000000000002'`).Scan(&status); err != nil {
		t.Fatal(err)
	}
	if status != "cancelled" {
		t.Fatalf("cancelled delivery status = %s", status)
	}
}

func TestDispatcherClaimsOnlyAvailableWorkerSlotsJustInTime(t *testing.T) {
	pool := dispatcherPool(t)
	deadline := time.Now().Add(6 * time.Hour)
	seedDelivery(t, pool, "pending", deadline)
	for index := 2; index <= 5; index++ {
		seedAdditionalDelivery(t, pool, index, deadline)
	}

	sender := &blockingSender{
		started: make(chan int, 5),
		release: make(chan struct{}, 5),
	}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{
		BatchSize:     5,
		Concurrency:   2,
		LeaseDuration: time.Minute,
	})
	done := make(chan struct {
		processed int
		err       error
	}, 1)
	go func() {
		processed, err := dispatcher.ProcessBatch(context.Background(), "worker")
		done <- struct {
			processed int
			err       error
		}{processed: processed, err: err}
	}()

	for started := 0; started < 2; started++ {
		select {
		case <-sender.started:
		case <-time.After(time.Second):
			t.Fatalf("provider calls started = %d, want 2 concurrent slots", started)
		}
	}

	var leased, pending int
	if err := pool.QueryRow(context.Background(), `
		SELECT
			count(*) FILTER (WHERE status='leased')::int,
			count(*) FILTER (WHERE status='pending')::int
		FROM push_deliveries
	`).Scan(&leased, &pending); err != nil {
		t.Fatal(err)
	}
	if leased != 2 || pending != 3 {
		t.Fatalf("leased=%d pending=%d, want only two active-slot claims", leased, pending)
	}

	for completed := 0; completed < 5; completed++ {
		sender.release <- struct{}{}
		if completed >= 3 {
			continue
		}
		select {
		case <-sender.started:
		case <-time.After(time.Second):
			t.Fatalf("provider calls did not refill available slot after %d completions", completed+1)
		}
	}

	select {
	case result := <-done:
		if result.err != nil || result.processed != 5 {
			t.Fatalf("processed=%d err=%v", result.processed, result.err)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("dispatcher did not finish bounded work budget")
	}
}

func TestDispatcherClaimPersistsExactLeaseExpiryAndTypedDIDs(t *testing.T) {
	pool := dispatcherPool(t)
	base := time.Now().UTC().Add(time.Second).Truncate(time.Microsecond)
	seedDelivery(t, pool, "pending", base.Add(6*time.Hour))
	dispatcher := newTestDispatcher(t, pool, &scriptedSender{}, DispatcherOptions{
		BatchSize:     1,
		Concurrency:   1,
		LeaseDuration: time.Minute,
		Now:           func() time.Time { return base },
	})

	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil {
		t.Fatal(err)
	}
	if len(items) != 1 {
		t.Fatalf("claims = %d, want 1", len(items))
	}
	item := items[0]
	wantExpiry := base.Add(time.Minute)
	if !item.leaseExpiresAt.Equal(wantExpiry) {
		t.Fatalf("claim expiry = %s, want %s", item.leaseExpiresAt, wantExpiry)
	}
	if item.recipientDID.String() != "did:plc:viewer" {
		t.Fatalf("recipient DID = %q", item.recipientDID)
	}
	if item.actorDID == nil || item.actorDID.String() != "did:plc:actor" {
		t.Fatalf("actor DID = %v", item.actorDID)
	}

	var persistedExpiry time.Time
	if err := pool.QueryRow(context.Background(), `
		SELECT lease_expires_at FROM push_deliveries WHERE id=$1
	`, item.id).Scan(&persistedExpiry); err != nil {
		t.Fatal(err)
	}
	if !persistedExpiry.Equal(item.leaseExpiresAt) {
		t.Fatalf("persisted expiry = %s, claim expiry = %s", persistedExpiry, item.leaseExpiresAt)
	}
}

func TestDispatcherAttemptDeadlineFitsInsidePersistedLease(t *testing.T) {
	pool := dispatcherPool(t)
	base := time.Now().UTC().Add(time.Second).Truncate(time.Microsecond)
	seedDelivery(t, pool, "pending", base.Add(time.Hour))
	now := base
	sender := &deadlineCaptureSender{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{
		BatchSize:          1,
		Concurrency:        1,
		LeaseDuration:      20 * time.Second,
		SendTimeout:        10 * time.Second,
		FinalizationMargin: 5 * time.Second,
		Now:                func() time.Time { return now },
	})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}
	item := items[0]
	now = base.Add(8 * time.Second)

	if err := dispatcher.processClaim(context.Background(), item); err != nil {
		t.Fatal(err)
	}
	wantDeadline := item.leaseExpiresAt.Add(-5 * time.Second)
	if sender.calls != 1 || !sender.deadline.Equal(wantDeadline) {
		t.Fatalf("calls=%d deadline=%s, want %s", sender.calls, sender.deadline, wantDeadline)
	}
	if !sender.deadline.Before(item.leaseExpiresAt) {
		t.Fatalf("attempt deadline=%s does not precede lease expiry=%s", sender.deadline, item.leaseExpiresAt)
	}
}

func TestDispatcherObservesLeaseSendAndFinalizationStages(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(time.Hour))
	observer := &operationObserver{}
	dispatcher := newTestDispatcher(t, pool, &scriptedSender{}, DispatcherOptions{
		BatchSize: 1, Concurrency: 1, LeaseDuration: time.Minute,
		Observer: observer,
	})

	if processed, err := dispatcher.ProcessBatch(context.Background(), "worker"); err != nil || processed != 1 {
		t.Fatalf("processed=%d err=%v", processed, err)
	}
	for _, expected := range []struct {
		stage   string
		outcome string
	}{
		{stage: "lease", outcome: "claimed"},
		{stage: "send", outcome: "success"},
		{stage: "finalization", outcome: "finalized"},
	} {
		operation, ok := observer.operation(expected.stage)
		if !ok {
			t.Fatalf("operations = %+v, missing %s stage", observer.operations, expected.stage)
		}
		if operation.platform != "ios" || operation.semantics != "unique_event" ||
			operation.outcome != expected.outcome || operation.duration < 0 || operation.count != 1 {
			t.Fatalf("%s operation = %+v", expected.stage, operation)
		}
	}
}

func TestDispatcherDoesNotSendWithoutLeaseFinalizationWindow(t *testing.T) {
	pool := dispatcherPool(t)
	base := time.Now().UTC().Add(time.Second).Truncate(time.Microsecond)
	seedDelivery(t, pool, "pending", base.Add(time.Hour))
	now := base
	sender := &deadlineCaptureSender{}
	observer := &operationObserver{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{
		BatchSize:          1,
		Concurrency:        1,
		LeaseDuration:      20 * time.Second,
		SendTimeout:        10 * time.Second,
		FinalizationMargin: 5 * time.Second,
		Now:                func() time.Time { return now },
		Observer:           observer,
	})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}
	now = items[0].leaseExpiresAt.Add(-dispatcher.options.FinalizationMargin)

	if err := dispatcher.processClaim(context.Background(), items[0]); err != nil {
		t.Fatal(err)
	}
	if sender.calls != 0 {
		t.Fatalf("provider calls=%d, want none without finalization window", sender.calls)
	}
	var status string
	var owner sql.NullString
	if err := pool.QueryRow(context.Background(), `
		SELECT status, lease_owner FROM push_deliveries WHERE id=$1
	`, items[0].id).Scan(&status, &owner); err != nil {
		t.Fatal(err)
	}
	if status != "retry" || owner.Valid {
		t.Fatalf("status=%q owner=%v, want released retry", status, owner)
	}
	if !observer.hasOperation("lease", "insufficient_window", 1) {
		t.Fatalf("operations = %+v, want insufficient-window observation", observer.operations)
	}
}

func TestDispatcherRejectsClaimWhenPersistedLeaseIdentityChanges(t *testing.T) {
	pool := dispatcherPool(t)
	base := time.Now().UTC().Add(time.Second).Truncate(time.Microsecond)
	seedDelivery(t, pool, "pending", base.Add(time.Hour))
	now := base
	sender := &scriptedSender{}
	dispatcher := newTestDispatcher(t, pool, sender, DispatcherOptions{
		BatchSize:     1,
		Concurrency:   1,
		LeaseDuration: time.Minute,
		Now:           func() time.Time { return now },
	})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}
	item := items[0]
	replacementLease := "replacement-lease-token"
	replacementExpiry := item.leaseExpiresAt.Add(time.Minute)
	if _, err := pool.Exec(context.Background(), `
		UPDATE push_deliveries SET lease_owner=$2,lease_expires_at=$3 WHERE id=$1
	`, item.id, replacementLease, replacementExpiry); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_preferences(account_did,category,scope,push_enabled)
		VALUES('did:plc:viewer','like','everyone',false)
	`); err != nil {
		t.Fatal(err)
	}

	if err := dispatcher.processClaim(context.Background(), item); err != nil {
		t.Fatal(err)
	}
	if sender.requestCount() != 0 {
		t.Fatalf("provider sends = %d, want stale claim rejected", sender.requestCount())
	}
	var status, leaseOwner string
	var leaseExpiresAt time.Time
	if err := pool.QueryRow(context.Background(), `
		SELECT status,lease_owner,lease_expires_at FROM push_deliveries WHERE id=$1
	`, item.id).Scan(&status, &leaseOwner, &leaseExpiresAt); err != nil {
		t.Fatal(err)
	}
	if status != "leased" || leaseOwner != replacementLease || !leaseExpiresAt.Equal(replacementExpiry) {
		t.Fatalf(
			"replacement lease status=%q owner=%q expiry=%s, want exact newer lease preserved",
			status, leaseOwner, leaseExpiresAt,
		)
	}
}

func TestDispatcherStaleWorkerCannotOverwriteRecoveredSuccess(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	now := time.Now().UTC().Add(time.Second)
	staleSender := &blockingSender{results: []ProviderResult{{Class: ResultPermanentFailure}}, started: make(chan int, 1), release: make(chan struct{}, 1)}
	stale := newTestDispatcher(t, pool, staleSender, DispatcherOptions{Now: func() time.Time { return now }, BatchSize: 1, LeaseDuration: time.Minute})

	done := make(chan error, 1)
	go func() { _, err := stale.ProcessBatch(context.Background(), "appview"); done <- err }()
	<-staleSender.started
	now = now.Add(2 * time.Minute)
	freshSender := &blockingSender{started: make(chan int, 1), release: make(chan struct{}, 1)}
	fresh := newTestDispatcher(t, pool, freshSender, DispatcherOptions{Now: func() time.Time { return now }, BatchSize: 1, LeaseDuration: time.Minute})
	freshDone := make(chan error, 1)
	go func() { _, err := fresh.ProcessBatch(context.Background(), "appview"); freshDone <- err }()
	<-freshSender.started
	staleSender.release <- struct{}{}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	freshSender.release <- struct{}{}
	if err := <-freshDone; err != nil {
		t.Fatal(err)
	}
	var status, owner sql.NullString
	if err := pool.QueryRow(context.Background(), `SELECT status,lease_owner FROM push_deliveries`).Scan(&status, &owner); err != nil {
		t.Fatal(err)
	}
	if status.String != "succeeded" || owner.Valid {
		t.Fatalf("status=%s owner=%v", status.String, owner)
	}
}

func TestDispatcherCannotFinalizeAfterItsLeaseExpires(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	now := time.Now().UTC().Add(time.Second)
	sender := &blockingSender{started: make(chan int, 1), release: make(chan struct{}, 1)}
	observer := &operationObserver{}
	d := newTestDispatcher(t, pool, sender, DispatcherOptions{
		Now: func() time.Time { return now }, BatchSize: 1,
		LeaseDuration: time.Minute, Observer: observer,
	})
	done := make(chan error, 1)
	go func() { _, err := d.ProcessBatch(context.Background(), "appview"); done <- err }()
	<-sender.started
	now = now.Add(2 * time.Minute)
	sender.release <- struct{}{}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	var status string
	if err := pool.QueryRow(context.Background(), `SELECT status FROM push_deliveries`).Scan(&status); err != nil {
		t.Fatal(err)
	}
	if status == "succeeded" {
		t.Fatal("provider result finalized after lease expiry")
	}
	if !observer.hasOperation("finalization", "accepted_unfinalized", 1) {
		t.Fatalf("operations = %+v, want accepted-unfinalized ambiguity", observer.operations)
	}
}

func TestDispatcherObservesProviderAcceptanceWhenDatabaseFinalizationFails(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	observer := &operationObserver{}
	dispatcher := newTestDispatcher(t, pool, closingSuccessSender{pool: pool}, DispatcherOptions{
		Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute, Observer: observer,
	})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claims=%d err=%v", len(items), err)
	}

	if err := dispatcher.processClaim(context.Background(), items[0]); err == nil {
		t.Fatal("finalization against a closed database unexpectedly succeeded")
	}
	if !observer.hasOperation("finalization", "accepted_unfinalized", 1) {
		t.Fatalf("operations = %+v, want accepted-unfinalized ambiguity", observer.operations)
	}
}

func TestDispatcherInvalidTokenResultCannotDeactivateRotatedInstallation(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	sender := &blockingSender{results: []ProviderResult{{Class: ResultInvalidToken}}, started: make(chan int, 1), release: make(chan struct{}, 1)}
	d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute})

	done := make(chan error, 1)
	go func() { _, err := d.ProcessBatch(context.Background(), "worker"); done <- err }()
	<-sender.started
	if _, err := pool.Exec(context.Background(), `UPDATE push_installations SET fcm_token='rotated-token',updated_at=now() WHERE id='10000000-0000-0000-0000-000000000001'`); err != nil {
		t.Fatal(err)
	}
	sender.release <- struct{}{}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	var active bool
	var token, status string
	if err := pool.QueryRow(context.Background(), `SELECT i.active,i.fcm_token,d.status FROM push_installations i JOIN push_account_subscriptions s ON s.installation_id=i.id JOIN push_deliveries d ON d.account_subscription_id=s.id`).Scan(&active, &token, &status); err != nil {
		t.Fatal(err)
	}
	if !active || token != "rotated-token" || status == "permanent_failure" {
		t.Fatalf("active=%v token=%s status=%s", active, token, status)
	}
}

func TestDispatcherSuccessForOldTokenCannotFinalizeAfterRotation(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	sender := &blockingSender{started: make(chan int, 1), release: make(chan struct{}, 1)}
	d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute})
	done := make(chan error, 1)
	go func() { _, err := d.ProcessBatch(context.Background(), "worker"); done <- err }()
	<-sender.started
	if _, err := pool.Exec(context.Background(), `UPDATE push_installations SET fcm_token='rotated-token',updated_at=now() WHERE id='10000000-0000-0000-0000-000000000001'`); err != nil {
		t.Fatal(err)
	}
	sender.release <- struct{}{}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	var status string
	if err := pool.QueryRow(context.Background(), `SELECT status FROM push_deliveries`).Scan(&status); err != nil {
		t.Fatal(err)
	}
	if status == "succeeded" {
		t.Fatal("old-token result finalized after token rotation")
	}
}

func TestDispatcherRechecksDeadlineBeforeEachSend(t *testing.T) {
	pool := dispatcherPool(t)
	base := time.Now().UTC().Add(time.Second)
	seedDelivery(t, pool, "pending", base.Add(time.Hour))
	seedSecondDelivery(t, pool, base.Add(time.Second))
	sender := &advancingSender{now: &base, advance: 2 * time.Second}
	d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: func() time.Time { return base }, BatchSize: 2, Concurrency: 1, LeaseDuration: time.Minute})
	if n, err := d.ProcessBatch(context.Background(), "worker"); err != nil || n != 2 {
		t.Fatalf("n=%d err=%v", n, err)
	}
	if len(sender.requests) != 1 {
		t.Fatalf("send calls=%d, want 1", len(sender.requests))
	}
	if sender.requests[0].TTL <= 0 || sender.requests[0].TTL > time.Hour {
		t.Fatalf("first TTL=%s", sender.requests[0].TTL)
	}
	var status string
	if err := pool.QueryRow(context.Background(), `SELECT status FROM push_deliveries WHERE id='40000000-0000-0000-0000-000000000002'`).Scan(&status); err != nil {
		t.Fatal(err)
	}
	if status != "expired" {
		t.Fatalf("second status=%s, want expired", status)
	}
}

func TestDispatcherBoundsInFlightSendByAbsoluteDeadline(t *testing.T) {
	pool := dispatcherPool(t)
	deadline := time.Now().UTC().Add(250 * time.Millisecond)
	seedDelivery(t, pool, "pending", deadline)
	sender := &contextBlockingSender{started: make(chan struct{}), canceled: make(chan struct{})}
	d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute, SendTimeout: time.Second})
	type processResult struct {
		n   int
		err error
	}
	result := make(chan processResult, 1)
	go func() {
		n, err := d.ProcessBatch(context.Background(), "appview")
		result <- processResult{n: n, err: err}
	}()
	select {
	case <-sender.started:
	case <-time.After(time.Second):
		t.Fatal("provider send did not start")
	}
	select {
	case <-sender.canceled:
	case <-time.After(time.Second):
		t.Fatal("delivery deadline did not cancel provider send")
	}
	processed := <-result
	if processed.err != nil || processed.n != 1 {
		t.Fatalf("n=%d err=%v", processed.n, processed.err)
	}
	if sender.deadline.After(deadline.Add(25 * time.Millisecond)) {
		t.Fatalf("provider context deadline=%s delivery deadline=%s", sender.deadline, deadline)
	}
	if sender.request.TTL <= 0 || sender.request.TTL > 250*time.Millisecond {
		t.Fatalf("provider TTL=%s", sender.request.TTL)
	}
	var status string
	var updatedAt time.Time
	if err := pool.QueryRow(context.Background(), `SELECT status,updated_at FROM push_deliveries`).Scan(&status, &updatedAt); err != nil {
		t.Fatal(err)
	}
	if status != "expired" || updatedAt.Before(deadline.Add(-25*time.Millisecond)) {
		t.Fatalf("status=%s updatedAt=%s deadline=%s", status, updatedAt, deadline)
	}
}

func TestDispatcherRunRecoversFromTransientStoreFailure(t *testing.T) {
	pool := testdb.WithSchema(t, `
		CREATE TABLE bluesky_profiles(did TEXT PRIMARY KEY,display_name TEXT,avatar_cid TEXT,record_cid TEXT);
CREATE VIEW effective_profiles AS SELECT * FROM bluesky_profiles;
		CREATE TABLE craftsky_posts(uri TEXT PRIMARY KEY,did TEXT NOT NULL DEFAULT 'did:plc:viewer',text TEXT NOT NULL DEFAULT '',reply_root_uri TEXT,reply_parent_uri TEXT,quote_uri TEXT);
        CREATE TABLE craftsky_project_posts(uri TEXT PRIMARY KEY,raw_project JSONB);
        CREATE TABLE craftsky_post_mentions(post_uri TEXT,mentioned_did TEXT);
        CREATE TABLE moderation_outputs(source_did TEXT,subject_type TEXT,subject_did TEXT,subject_uri TEXT,value TEXT,action TEXT,expires_at TIMESTAMPTZ,indexed_at TIMESTAMPTZ);
		CREATE TABLE actor_mutes(owner_did TEXT NOT NULL, subject_did TEXT NOT NULL, PRIMARY KEY(owner_did, subject_did));
		CREATE TABLE pds_set_aggregates(kind TEXT NOT NULL, actor_did TEXT NOT NULL, subject_did TEXT);
	`)
	sender := &scriptedSender{sent: make(chan struct{}, 1)}
	d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute})
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- d.Run(ctx, 10*time.Millisecond, "worker") }()

	select {
	case err := <-done:
		t.Fatalf("worker exited on transient store failure: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	if err := testdb.ApplyMigrations(context.Background(), pool, "000021_appview_notifications.up.sql", "000131_push_subscription_activation.up.sql"); err != nil {
		t.Fatal(err)
	}
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	select {
	case <-sender.sent:
	case <-time.After(2 * time.Second):
		t.Fatal("dispatcher did not send after store recovery")
	}
	if sender.requestCount() != 1 {
		t.Fatalf("send calls=%d after store recovery", sender.requestCount())
	}
	cancel()
	select {
	case err := <-done:
		if !errors.Is(err, context.Canceled) {
			t.Fatalf("Run error=%v", err)
		}
	case <-time.After(time.Second):
		t.Fatal("worker did not stop after cancellation")
	}
}

func TestDispatcherObservesPersistedQueueDepthAndOldestAge(t *testing.T) {
	pool := dispatcherPool(t)
	base := time.Now().UTC().Add(time.Second)
	seedDelivery(t, pool, "pending", base.Add(6*time.Hour))
	seedSecondDelivery(t, pool, base.Add(6*time.Hour))
	if _, err := pool.Exec(context.Background(), `UPDATE push_deliveries SET created_at=$1`, base.Add(-2*time.Minute)); err != nil {
		t.Fatal(err)
	}
	observer := &queueObserver{}
	d := newTestDispatcher(t, pool, &scriptedSender{}, DispatcherOptions{Now: func() time.Time { return base }, BatchSize: 1, LeaseDuration: time.Minute, Observer: observer})
	if _, err := d.ProcessBatch(context.Background(), "worker"); err != nil {
		t.Fatal(err)
	}
	if observer.pending != 2 || observer.age < 2*time.Minute || observer.age >= 2*time.Minute+time.Second {
		t.Fatalf("pending=%d age=%s", observer.pending, observer.age)
	}
}

func TestDispatcherTelemetryNeverExposesProviderSentinels(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	const sentinel = "SENTINEL_SECRET_FCM_TOKEN"
	if _, err := pool.Exec(context.Background(), `UPDATE push_installations SET fcm_token=$1`, sentinel); err != nil {
		t.Fatal(err)
	}
	observer := &privacyObserver{}
	d := newTestDispatcher(t, pool, sentinelFailureSender{sentinel: sentinel}, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute, Observer: observer})
	if _, err := d.ProcessBatch(context.Background(), "worker"); err != nil {
		t.Fatal(err)
	}
	var resultClass string
	if err := pool.QueryRow(context.Background(), `SELECT provider_result_class FROM push_deliveries`).Scan(&resultClass); err != nil {
		t.Fatal(err)
	}
	observable := strings.Join(append(observer.values, resultClass), " ")
	if strings.Contains(observable, sentinel) || strings.Contains(observable, "did:plc:") {
		t.Fatalf("telemetry leaked sentinel: %s", observable)
	}
}

func TestIT007PushProviderFailureRetainsCauseWithoutPrivateRouting(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	const workflow = "40000000-0000-4000-8000-000000000001"
	if _, err := pool.Exec(context.Background(), `UPDATE push_deliveries SET id=$1`, workflow); err != nil {
		t.Fatal(err)
	}
	const sentinel = "PRIVATE_PROVIDER_TOKEN_AND_REPLY"
	var output bytes.Buffer
	observer := observability.New(observability.Config{Logger: slog.New(slog.NewJSONHandler(&output, nil))})
	d := newTestDispatcher(t, pool, sentinelFailureSender{sentinel: sentinel}, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute, Observer: observer})
	if processed, err := d.ProcessBatch(context.Background(), "worker"); err != nil || processed != 1 {
		t.Fatalf("processed=%d error=%v", processed, err)
	}
	log := output.String()
	for _, selected := range []string{"did:plc:viewer", workflow, "push.send", "provider", "retry", "errorString"} {
		if !strings.Contains(log, selected) {
			t.Errorf("missing %q in %s", selected, log)
		}
	}
	for _, private := range []string{sentinel, "secret-token", "did:plc:actor", "30000000-", "20000000-", "10000000-", "Alice"} {
		if strings.Contains(log, private) {
			t.Errorf("private field %q leaked", private)
		}
	}
	var status string
	if err := pool.QueryRow(context.Background(), `SELECT status FROM push_deliveries`).Scan(&status); err != nil || status != "retry" {
		t.Fatalf("status=%s error=%v", status, err)
	}
}

func TestModerationQueueStatsCountOnlyEligibleWork(t *testing.T) {
	pool := dispatcherPool(t)
	now := time.Date(2026, 9, 10, 12, 0, 0, 0, time.UTC)
	seedModerationDelivery(t, pool, now.Add(time.Hour))
	if _, err := pool.Exec(context.Background(), `UPDATE push_deliveries SET created_at=$1,updated_at=$1`, now.Add(-20*time.Minute)); err != nil {
		t.Fatal(err)
	}

	// Disabled preferences make otherwise routable moderation work ineligible.
	if _, err := pool.Exec(context.Background(), `INSERT INTO notification_preferences(account_did,category,scope,push_enabled) VALUES('did:plc:viewer','moderation','everyone',false)`); err != nil {
		t.Fatal(err)
	}
	d := newTestDispatcher(t, pool, nil, DispatcherOptions{Now: func() time.Time { return now }, BatchSize: 1, LeaseDuration: time.Minute})
	pending, age, err := d.moderationQueueStats(context.Background(), now)
	if err != nil {
		t.Fatal(err)
	}
	if pending != 0 || age != 0 {
		t.Fatalf("disabled preference: pending=%d age=%s, want zero eligible work", pending, age)
	}

	if _, err := pool.Exec(context.Background(), `UPDATE notification_preferences SET push_enabled=true; UPDATE push_account_subscriptions SET active=false`); err != nil {
		t.Fatal(err)
	}
	pending, age, err = d.moderationQueueStats(context.Background(), now)
	if err != nil {
		t.Fatal(err)
	}
	if pending != 0 || age != 0 {
		t.Fatalf("inactive routing: pending=%d age=%s, want zero eligible work", pending, age)
	}

	if _, err := pool.Exec(context.Background(), `UPDATE push_account_subscriptions SET active=true`); err != nil {
		t.Fatal(err)
	}
	pending, age, err = d.moderationQueueStats(context.Background(), now)
	if err != nil {
		t.Fatal(err)
	}
	if pending != 1 || age != 20*time.Minute {
		t.Fatalf("eligible moderation work: pending=%d age=%s, want 1 and 20m", pending, age)
	}
}

type dispatcherModerationLogEvent struct {
	message string
	attrs   observability.EventContext
}

type dispatcherModerationLogSink struct {
	events []dispatcherModerationLogEvent
}

func (s *dispatcherModerationLogSink) Emit(_ context.Context, _ slog.Level, message string, attrs observability.EventContext) {
	s.events = append(s.events, dispatcherModerationLogEvent{message: message, attrs: attrs})
}

func TestDispatcherProcessBatchAlertsOnStaleEligibleModerationWork(t *testing.T) {
	const (
		ownerSentinel  = "did:plc:SENTINEL_PUSH_OWNER"
		deviceSentinel = "SENTINEL_PUSH_DEVICE"
		tokenSentinel  = "SENTINEL_PUSH_SECRET"
	)
	pool := dispatcherPool(t)
	now := time.Date(2026, 9, 10, 12, 0, 0, 0, time.UTC)
	seedModerationDelivery(t, pool, now.Add(6*time.Hour))
	for _, update := range []struct {
		query string
		args  []any
	}{
		{`UPDATE notification_events SET recipient_did=$1`, []any{ownerSentinel}},
		{`UPDATE push_account_subscriptions SET account_did=$1`, []any{ownerSentinel}},
		{`UPDATE push_installations SET device_id=$1,fcm_token=$2`, []any{deviceSentinel, tokenSentinel}},
		{`UPDATE push_deliveries SET created_at=$1,updated_at=$1,next_attempt_at=$2`, []any{now.Add(-15*time.Minute + time.Second), now.Add(time.Hour)}},
	} {
		if _, err := pool.Exec(context.Background(), update.query, update.args...); err != nil {
			t.Fatal(err)
		}
	}
	recorder := observability.NewInMemoryMetricRecorder()
	sink := &dispatcherModerationLogSink{}
	var logOutput bytes.Buffer
	observer := observability.New(observability.Config{
		SentryDSN: "https://public@example.invalid/1", LogsEnabled: true, MetricsEnabled: true,
		MetricRecorder: recorder, LogSink: sink, Logger: slog.New(slog.NewJSONHandler(&logOutput, nil)),
	})
	d := newTestDispatcher(t, pool, &scriptedSender{}, DispatcherOptions{
		Now: func() time.Time { return now }, BatchSize: 1, LeaseDuration: time.Minute, Observer: observer,
	})
	if processed, err := d.ProcessBatch(context.Background(), "worker"); err != nil || processed != 0 {
		t.Fatalf("below-threshold batch = %d, %v", processed, err)
	}
	if _, err := pool.Exec(context.Background(), `UPDATE push_deliveries SET created_at=$1,updated_at=$1`, now.Add(-15*time.Minute)); err != nil {
		t.Fatal(err)
	}
	if processed, err := d.ProcessBatch(context.Background(), "worker"); err != nil || processed != 0 {
		t.Fatalf("threshold batch = %d, %v", processed, err)
	}

	workCalls := map[string][]float64{}
	for _, call := range recorder.Calls() {
		if strings.HasPrefix(call.Name, "craftsky_appview_moderation_work_") || call.Name == "craftsky_appview_moderation_alert_active" {
			if len(call.Attributes) != 1 || call.Attributes["kind"] != "notification_delivery" {
				t.Fatalf("moderation queue metric attrs = %#v", call.Attributes)
			}
			workCalls[call.Name] = append(workCalls[call.Name], call.Value)
		}
	}
	if got := workCalls["craftsky_appview_moderation_work_pending"]; fmt.Sprint(got) != "[1 1]" {
		t.Fatalf("pending metrics = %v", got)
	}
	if got := workCalls["craftsky_appview_moderation_work_oldest_age_seconds"]; fmt.Sprint(got) != "[899 900]" {
		t.Fatalf("age metrics = %v", got)
	}
	if got := workCalls["craftsky_appview_moderation_alert_active"]; fmt.Sprint(got) != "[0 1]" {
		t.Fatalf("alert metrics = %v", got)
	}
	if len(sink.events) != 1 || sink.events[0].message != "moderation notification queue alert" ||
		sink.events[0].attrs["service"] != "craftsky_appview" || sink.events[0].attrs["component"] != "moderation" ||
		sink.events[0].attrs["operation"] != "notification_delivery" || sink.events[0].attrs["result"] != "alert" {
		t.Fatalf("queue alert logs = %#v", sink.events)
	}
	observable := logOutput.String()
	for _, call := range recorder.Calls() {
		observable += fmt.Sprintf("%s%v", call.Name, call.Attributes)
	}
	for _, event := range sink.events {
		observable += event.message + fmt.Sprint(event.attrs)
	}
	for _, sensitive := range []string{ownerSentinel, deviceSentinel, tokenSentinel, "did:plc:"} {
		if strings.Contains(observable, sensitive) {
			t.Fatalf("dispatcher alert telemetry leaked %q: %s", sensitive, observable)
		}
	}
}

func dispatcherPool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	pool := testdb.WithSchema(t, `
		CREATE TABLE index_source_records(uri TEXT PRIMARY KEY);
 CREATE TABLE bluesky_profiles(did TEXT PRIMARY KEY,display_name TEXT,avatar_cid TEXT,record_cid TEXT);
CREATE VIEW effective_profiles AS SELECT * FROM bluesky_profiles;
		CREATE TABLE craftsky_posts(uri TEXT PRIMARY KEY,did TEXT NOT NULL DEFAULT 'did:plc:viewer',text TEXT NOT NULL DEFAULT '',reply_root_uri TEXT,reply_parent_uri TEXT,quote_uri TEXT);
        CREATE TABLE craftsky_project_posts(uri TEXT PRIMARY KEY,raw_project JSONB);
        CREATE TABLE craftsky_post_mentions(post_uri TEXT,mentioned_did TEXT);
        CREATE TABLE moderation_outputs(source_did TEXT,subject_type TEXT,subject_did TEXT,subject_uri TEXT,value TEXT,action TEXT,expires_at TIMESTAMPTZ,indexed_at TIMESTAMPTZ);
		CREATE TABLE actor_mutes(owner_did TEXT NOT NULL, subject_did TEXT NOT NULL, PRIMARY KEY(owner_did, subject_did));
		CREATE TABLE pds_set_aggregates(kind TEXT NOT NULL, actor_did TEXT NOT NULL, subject_did TEXT);
	`)
	if err := testdb.ApplyMigrations(context.Background(), pool,
		"000021_appview_notifications.up.sql",
		"000106_post_publication_facts.up.sql",
		"000131_push_subscription_activation.up.sql",
	); err != nil {
		t.Fatal(err)
	}
	return pool
}

func seedDelivery(t *testing.T, pool *pgxpool.Pool, status string, deadline time.Time) {
	t.Helper()
	statements := []struct {
		sql  string
		args []any
	}{
		{`INSERT INTO bluesky_profiles(did,display_name,record_cid) VALUES('did:plc:actor','Alice','profile-cid')`, nil},
		{`INSERT INTO notification_events(id,recipient_did,actor_did,category,subject_key,source_uri,source_cid,source_rkey,eligibility_scope,recipient_followed_actor,push_enabled_snapshot,state,first_activity_at,activity_at,indexed_at,initial_push_evaluated_at) VALUES('00000000-0000-0000-0000-000000000001','did:plc:viewer','did:plc:actor','like','subject','source','cid','r','everyone',false,true,'active',now(),now(),now(),now())`, nil},
		{`INSERT INTO push_installations(id,device_id,platform,fcm_token) VALUES('10000000-0000-0000-0000-000000000001','device','ios','secret-token')`, nil},
		{`INSERT INTO push_account_subscriptions(id,installation_id,account_did,routing_id) VALUES('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','did:plc:viewer','30000000-0000-0000-0000-000000000001')`, nil},
		{`INSERT INTO push_deliveries(id,notification_id,account_subscription_id,status,next_attempt_at,deadline_at) VALUES('40000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001',$1,now(),$2)`, []any{status, deadline}},
	}
	for _, statement := range statements {
		if _, err := pool.Exec(context.Background(), statement.sql, statement.args...); err != nil {
			t.Fatal(err)
		}
	}
}

func seedModerationDelivery(t *testing.T, pool *pgxpool.Pool, deadline time.Time) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `
		ALTER TABLE notification_events
			DROP CONSTRAINT notification_events_category_check,
			ALTER COLUMN actor_did DROP NOT NULL,
			ALTER COLUMN source_uri DROP NOT NULL,
			ALTER COLUMN source_cid DROP NOT NULL,
			ALTER COLUMN source_rkey DROP NOT NULL,
			ADD COLUMN moderation_case_reference TEXT,
			ADD CONSTRAINT notification_events_category_check CHECK (category IN (
				'like','follow','reply','mention','quote','repost','everythingElse','moderation'
			));
		ALTER TABLE notification_preferences
			DROP CONSTRAINT notification_preferences_category_check,
			ADD CONSTRAINT notification_preferences_category_check CHECK (category IN (
				'like','follow','reply','mention','quote','repost','everythingElse','moderation'
			))
	`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_events(
			id,recipient_did,category,subject_key,moderation_case_reference,
			eligibility_scope,recipient_followed_actor,push_enabled_snapshot,state,
			first_activity_at,activity_at,indexed_at,initial_push_evaluated_at
		) VALUES(
			'00000000-0000-0000-0000-000000000001','did:plc:viewer','moderation','event-1',
			'MOD-550e8400-e29b-41d4-a716-446655440000','everyone',false,true,'active',
			now(),now(),now(),now()
		);
		INSERT INTO push_installations(id,device_id,platform,fcm_token)
		VALUES('10000000-0000-0000-0000-000000000001','device','ios','secret-token');
		INSERT INTO push_account_subscriptions(id,installation_id,account_did,routing_id)
		VALUES(
			'20000000-0000-0000-0000-000000000001',
			'10000000-0000-0000-0000-000000000001','did:plc:viewer',
			'30000000-0000-0000-0000-000000000001'
		)
	`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO push_deliveries(
			id,notification_id,account_subscription_id,status,next_attempt_at,deadline_at
		) VALUES(
			'40000000-0000-0000-0000-000000000001',
			'00000000-0000-0000-0000-000000000001',
			'20000000-0000-0000-0000-000000000001','pending',now(),$1
		)
	`, deadline); err != nil {
		t.Fatal(err)
	}
}

func seedSecondDelivery(t *testing.T, pool *pgxpool.Pool, deadline time.Time) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_events(id,recipient_did,actor_did,category,subject_key,source_uri,source_cid,source_rkey,eligibility_scope,recipient_followed_actor,push_enabled_snapshot,state,first_activity_at,activity_at,indexed_at,initial_push_evaluated_at)
		VALUES('00000000-0000-0000-0000-000000000002','did:plc:viewer','did:plc:actor','like','subject-2','source-2','cid-2','r-2','everyone',false,true,'active',now(),now(),now(),now())`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO push_deliveries(id,notification_id,account_subscription_id,status,next_attempt_at,deadline_at)
		VALUES('40000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001','pending',now(),$1)`, deadline); err != nil {
		t.Fatal(err)
	}
}

func seedAdditionalDelivery(
	t *testing.T,
	pool *pgxpool.Pool,
	index int,
	deadline time.Time,
) {
	t.Helper()
	notificationID := fmt.Sprintf("00000000-0000-0000-0000-%012d", index)
	deliveryID := fmt.Sprintf("40000000-0000-0000-0000-%012d", index)
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO notification_events(
			id,recipient_did,actor_did,category,subject_key,source_uri,
			source_cid,source_rkey,eligibility_scope,recipient_followed_actor,
			push_enabled_snapshot,state,first_activity_at,activity_at,indexed_at,
			initial_push_evaluated_at
		) VALUES($1,'did:plc:viewer','did:plc:actor','like',$2,$3,$4,$5,
			'everyone',false,true,'active',now(),now(),now(),now())
	`, notificationID, fmt.Sprintf("subject-%d", index), fmt.Sprintf("source-%d", index), fmt.Sprintf("cid-%d", index), fmt.Sprintf("r-%d", index)); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO push_deliveries(
			id,notification_id,account_subscription_id,status,next_attempt_at,deadline_at
		) VALUES($1,$2,'20000000-0000-0000-0000-000000000001','pending',now(),$3)
	`, deliveryID, notificationID, deadline); err != nil {
		t.Fatal(err)
	}
}

type closingFailureSender struct {
	pool  *pgxpool.Pool
	cause error
}

func (s closingFailureSender) Send(context.Context, SendRequest) (ProviderResult, error) {
	s.pool.Close()
	return ProviderResult{Class: ResultRetryable}, s.cause
}

func TestIT007PushFinalizationFailureRetainsProviderCauseAndOriginalOutcome(t *testing.T) {
	pool := dispatcherPool(t)
	seedDelivery(t, pool, "pending", time.Now().Add(6*time.Hour))
	if _, err := pool.Exec(context.Background(), `UPDATE push_deliveries SET id='40000000-0000-4000-8000-000000000001'`); err != nil {
		t.Fatal(err)
	}
	var output bytes.Buffer
	observer := observability.New(observability.Config{Logger: slog.New(slog.NewJSONHandler(&output, nil))})
	cause := &pgconn.PgError{Code: "40001", Message: "PRIVATE_PROVIDER_RESPONSE"}
	dispatcher := newTestDispatcher(t, pool, closingFailureSender{pool: pool, cause: cause}, DispatcherOptions{Now: time.Now, BatchSize: 1, LeaseDuration: time.Minute, Observer: observer})
	items, err := dispatcher.claimOne(context.Background(), "worker")
	if err != nil || len(items) != 1 {
		t.Fatalf("claim: %v", err)
	}
	if err := dispatcher.processClaim(context.Background(), items[0]); err == nil {
		t.Fatal("finalization outcome changed")
	}
	for _, field := range []string{"40001", "finalization", "did:plc:viewer", items[0].id.String()} {
		if !strings.Contains(output.String(), field) {
			t.Errorf("missing %s: %s", field, output.String())
		}
	}
	for _, private := range []string{"PRIVATE_", "secret-token", "did:plc:actor", "30000000-", "20000000-", "10000000-", "Alice"} {
		if strings.Contains(output.String(), private) {
			t.Errorf("private routing leaked %s", private)
		}
	}
}

func TestDispatcherLoadsVisibleSourceTextAndProjectContext(t *testing.T) {
	for _, category := range []string{"reply", "mention", "quote"} {
		t.Run(category, func(t *testing.T) {
			pool := dispatcherPool(t)
			now := time.Now().UTC()
			seedDelivery(t, pool, "pending", now.Add(time.Hour))
			const source = "at://did:plc:actor/social.craftsky.feed.post/source"
			const target = "at://did:plc:viewer/social.craftsky.feed.post/project"
			if _, err := pool.Exec(t.Context(), `INSERT INTO craftsky_posts(uri,did,text) VALUES($1,'did:plc:actor','New content'),($2,'did:plc:viewer','Parent content')`, source, target); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(t.Context(), `INSERT INTO craftsky_project_posts(uri,raw_project) VALUES($1,'{"common":{"title":"Winter scarf"}}')`, target); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(t.Context(), `UPDATE notification_events SET category=$1,source_uri=$2,subject_uri=CASE WHEN $1='reply' THEN $3 ELSE $2 END,root_uri=$3,quoted_uri=CASE WHEN $1='quote' THEN $3 ELSE NULL END`, category, source, target); err != nil {
				t.Fatal(err)
			}
			now = time.Now().UTC()
			sender := &scriptedSender{}
			d := newTestDispatcher(t, pool, sender, DispatcherOptions{Now: func() time.Time { return now }})
			if n, err := d.ProcessBatch(t.Context(), "worker"); err != nil || n != 1 {
				t.Fatalf("n=%d err=%v", n, err)
			}
			if len(sender.requests) != 1 {
				t.Fatalf("requests=%d", len(sender.requests))
			}
			preview := sender.requests[0].Preview
			if preview == nil || preview.Text != "New content" || preview.ProjectTitle != "Winter scarf" {
				t.Fatalf("preview=%+v", preview)
			}
		})
	}
}
