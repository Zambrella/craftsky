package index_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/imagesafety"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/notifications"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/tap"
	"social.craftsky/appview/internal/testdb"
)

const notificationTarget = "at://did:plc:recipient/social.craftsky.feed.post/3aaaaaaaaaaa2"

type notificationPipeline struct {
	t          *testing.T
	pool       *pgxpool.Pool
	store      *ingestion.Store
	dispatcher *index.TransactionalDispatcher
}

func newNotificationPipeline(t *testing.T) *notificationPipeline {
	t.Helper()
	pool := testdb.WithMigratedSchema(t)
	store, err := ingestion.NewStore(pool, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	f := &notificationPipeline{t: t, pool: pool, store: store, dispatcher: index.NewTransactionalDispatcher()}
	for _, did := range []string{"did:plc:actor", "did:plc:recipient"} {
		seedCraftskyMember(t, pool, did)
		f.exec(`INSERT INTO owner_lifecycles(owner_did,state,generation,auth_epoch,transition_reason,transitioned_at,created_at,updated_at) VALUES($1,'active',1,1,'test',now(),now(),now())`, did)
	}
	post := index.NewCraftskyPost(pool, testLogger(), notifications.NewService())
	f.dispatcher.Register("social.craftsky.feed.post", index.NewImageSafetyCraftskyPost(post, imagesafety.ScanKey{ScannerID: "test", PolicyVersion: "1", CorpusVersion: "1"}))
	return f
}

func (f *notificationPipeline) exec(sql string, args ...any) {
	f.t.Helper()
	if _, err := f.pool.Exec(context.Background(), sql, args...); err != nil {
		f.t.Fatal(err)
	}
}

func (f *notificationPipeline) ingest(ev tap.Event) {
	f.t.Helper()
	if _, err := f.store.IngestRecord(context.Background(), ev); err != nil {
		f.t.Fatal(err)
	}
	f.exec(`UPDATE index_source_records SET projection_generation=1 WHERE uri=$1`, ev.URI)
}

func (f *notificationPipeline) drain() {
	f.t.Helper()
	for range 20 {
		claims, err := f.store.ClaimProjectionJobs(context.Background(), ingestion.ProjectionClaimRequest{Worker: "notifications-test", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1})
		if err != nil {
			f.t.Fatal(err)
		}
		if len(claims) == 0 {
			return
		}
		if err := f.store.Project(context.Background(), claims[0], f.dispatcher.Project); err != nil {
			f.t.Fatal(err)
		}
	}
	f.t.Fatal("projection jobs did not settle")
}

func notificationEvent(id uint64, actor, key, extra string) tap.Event {
	return tap.Event{Live: true, ID: id, URI: syntax.ATURI("at://" + actor + "/social.craftsky.feed.post/" + key), DID: syntax.DID(actor), Rkey: syntax.RecordKey(key), Collection: "social.craftsky.feed.post", Rev: "3aaaaaaaaaaa2", CID: syntax.CID(fmt.Sprintf("cid-%d", id)), Action: "create", Record: json.RawMessage(`{"$type":"social.craftsky.feed.post","text":"hello recipient","sponsored":false,"createdAt":"2026-05-04T12:00:00Z"` + extra + `}`)}
}

func replyExtra(target string) string {
	return `,"reply":{"root":{"uri":"` + target + `","cid":"bafyreig7k3sfss7d4efoww2cirg3gfkaglujbqxvxl7p6xwtfwswet7jby"},"parent":{"uri":"` + target + `","cid":"bafyreig7k3sfss7d4efoww2cirg3gfkaglujbqxvxl7p6xwtfwswet7jby"}}`
}
func quoteExtra(target string) string {
	return `,"embed":{"$type":"social.craftsky.feed.post#quoteEmbed","record":{"uri":"` + target + `","cid":"bafyreig7k3sfss7d4efoww2cirg3gfkaglujbqxvxl7p6xwtfwswet7jby"}}`
}
func mentionExtra(did string) string {
	return `,"facets":[{"index":{"byteStart":6,"byteEnd":15},"features":[{"$type":"app.bsky.richtext.facet#mention","did":"` + did + `"}]}]`
}

func (f *notificationPipeline) assertCount(sql string, want int) {
	f.t.Helper()
	var got int
	if err := f.pool.QueryRow(context.Background(), sql).Scan(&got); err != nil {
		f.t.Fatal(err)
	}
	if got != want {
		f.t.Fatalf("%s: got %d want %d", sql, got, want)
	}
}

func TestPostNotificationsConvergeAcrossDependencyOrder(t *testing.T) {
	for _, category := range []string{"reply", "quote", "replyOverQuoteAndMention"} {
		for _, targetFirst := range []bool{false, true} {
			t.Run(fmt.Sprintf("%s/targetFirst=%t", category, targetFirst), func(t *testing.T) {
				f := newNotificationPipeline(t)
				target := notificationEvent(1, "did:plc:recipient", "3aaaaaaaaaaa2", "")
				extra := replyExtra(notificationTarget)
				if category == "quote" {
					extra = quoteExtra(notificationTarget)
				}
				if category == "replyOverQuoteAndMention" {
					extra += quoteExtra(notificationTarget) + mentionExtra("did:plc:recipient")
				}
				response := notificationEvent(2, "did:plc:actor", "3aaaaaaaaaaa3", extra)
				if targetFirst {
					f.ingest(target)
					f.drain()
				}
				f.ingest(response)
				f.drain()
				f.assertCount(`SELECT count(*) FROM craftsky_posts WHERE rkey='3aaaaaaaaaaa3'`, 1)
				if !targetFirst {
					f.assertCount(`SELECT count(*) FROM notification_events`, 0)
					f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE projection_kind='social_craftsky_feed_post' AND state='complete'`, 1)
					f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE projection_kind='post_notifications' AND state='blocked' AND dependency_kind='subject_uri'`, 1)
					f.ingest(target)
					f.drain()
				}
				want := category
				if category == "replyOverQuoteAndMention" {
					want = "reply"
				}
				f.assertCount(`SELECT count(*) FROM notification_events WHERE category='`+want+`'`, 1)
				f.assertCount(`SELECT count(*) FROM notification_events WHERE activity_at='2026-05-04T12:00:00Z'`, 1)
				// Explicitly replay notification work and duplicate source delivery.
				f.exec(`UPDATE index_projection_jobs SET state='pending',completed_at=NULL WHERE projection_kind='post_notifications'`)
				f.drain()
				f.ingest(response)
				f.drain()
				f.assertCount(`SELECT count(*) FROM notification_events`, 1)
			})
		}
	}
}

func TestPostNotificationWaitsForRecipientMembership(t *testing.T) {
	f := newNotificationPipeline(t)
	f.exec(`DELETE FROM craftsky_profiles WHERE did='did:plc:recipient'`)
	f.ingest(notificationEvent(1, "did:plc:actor", "3aaaaaaaaaaa5", mentionExtra("did:plc:recipient")))
	f.drain()
	f.assertCount(`SELECT count(*) FROM craftsky_posts`, 1)
	f.assertCount(`SELECT count(*) FROM notification_events`, 0)
	f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE projection_kind='post_notifications' AND state='blocked' AND dependency_kind='member_did'`, 1)
	seedCraftskyMember(t, f.pool, "did:plc:recipient")
	if err := f.store.WakeDependency(context.Background(), tap.Dependency{Kind: "member_did", Key: "did:plc:recipient"}); err != nil {
		t.Fatal(err)
	}
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='mention'`, 1)
}

func TestPostNotificationDoesNotWaitForLowerPriorityQuoteToReplyRecipient(t *testing.T) {
	f := newNotificationPipeline(t)
	f.ingest(notificationEvent(1, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
	f.drain()

	missingQuote := "at://did:plc:recipient/social.craftsky.feed.post/3aaaaaaaaaaa4"
	f.ingest(notificationEvent(2, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget)+quoteExtra(missingQuote)))
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='reply' AND recipient_did='did:plc:recipient'`, 1)
	f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE projection_kind='post_notifications' AND state='blocked'`, 0)

	f.ingest(notificationEvent(3, "did:plc:recipient", "3aaaaaaaaaaa4", ""))
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events`, 1)
}

func TestPostNotificationDeleteWhileWaitingCannotNotify(t *testing.T) {
	f := newNotificationPipeline(t)
	ev := notificationEvent(1, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget))
	f.ingest(ev)
	f.drain()
	ev.ID = 2
	ev.Rev = "3aaaaaaaaaaa3"
	ev.Action = "delete"
	ev.Record = nil
	ev.CID = ""
	f.ingest(ev)
	f.drain()
	f.ingest(notificationEvent(3, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
	f.drain()
	f.assertCount(`SELECT count(*) FROM craftsky_posts WHERE rkey='3aaaaaaaaaaa3'`, 0)
	f.assertCount(`SELECT count(*) FROM notification_events`, 0)
	f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE projection_kind='post_notifications' AND state='blocked'`, 0)
}

func TestPostNotificationUpdateCannotIntroduceWaitingQuoteRecipient(t *testing.T) {
	f := newNotificationPipeline(t)
	ev := notificationEvent(1, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget))
	f.ingest(ev)
	f.drain()
	updated := notificationEvent(2, "did:plc:actor", "3aaaaaaaaaaa3", quoteExtra("at://did:plc:recipient/social.craftsky.feed.post/3aaaaaaaaaaa4"))
	updated.Action = "update"
	updated.Rev = "3aaaaaaaaaaa3"
	f.ingest(updated)
	f.drain()
	f.ingest(notificationEvent(3, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='reply'`, 1)
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='quote'`, 0)
	f.ingest(notificationEvent(4, "did:plc:recipient", "3aaaaaaaaaaa4", ""))
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='reply'`, 1)
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='quote'`, 0)
}

func TestPostNotificationRetryRespectsPreferences(t *testing.T) {
	f := newNotificationPipeline(t)
	f.exec(`INSERT INTO notification_preferences(account_did,category,scope,push_enabled) VALUES('did:plc:recipient','reply','peopleIFollow',false)`)
	f.ingest(notificationEvent(1, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget)))
	f.drain()
	f.ingest(notificationEvent(2, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events`, 0)
	f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE state='blocked'`, 0)
}

func TestPostNotificationTimerRecoversMissedDependencyWake(t *testing.T) {
	f := newNotificationPipeline(t)
	f.ingest(notificationEvent(1, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget)))
	f.drain()
	// Model the dependency becoming visible during the blocked-job commit,
	// when the dependency's wake query cannot yet see the waiting job.
	if err := index.NewCraftskyPost(f.pool, testLogger()).Handle(context.Background(), notificationEvent(2, "did:plc:recipient", "3aaaaaaaaaaa2", "")); err != nil {
		t.Fatal(err)
	}
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events`, 0)
	f.exec(`UPDATE index_projection_jobs SET next_attempt_at=now()-interval '1 second' WHERE projection_kind='post_notifications'`)
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='reply'`, 1)
}

func TestPostNotificationUpdateInvalidatesClaimedLease(t *testing.T) {
	f := newNotificationPipeline(t)
	ev := notificationEvent(1, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget))
	f.ingest(ev)
	claim := func() ingestion.ProjectionClaim {
		t.Helper()
		claims, err := f.store.ClaimProjectionJobs(context.Background(), ingestion.ProjectionClaimRequest{Worker: "stale-test", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1})
		if err != nil || len(claims) != 1 {
			t.Fatalf("claims=%v err=%v", claims, err)
		}
		return claims[0]
	}
	if err := f.store.Project(context.Background(), claim(), f.dispatcher.Project); err != nil {
		t.Fatal(err)
	}
	stale := claim()
	if stale.ProjectionKind != ingestion.PostNotificationsProjection {
		t.Fatalf("unexpected claim: %+v", stale)
	}
	ev.ID = 2
	ev.Rev = "3aaaaaaaaaaa3"
	ev.Action = "delete"
	ev.Record = nil
	ev.CID = ""
	f.ingest(ev)
	if err := f.store.Project(context.Background(), stale, f.dispatcher.Project); !errors.Is(err, ingestion.ErrProjectionLeaseLost) {
		t.Fatalf("stale projection err=%v", err)
	}
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events`, 0)
}

func TestPostNotificationAvailableRecipientDoesNotWaitForOtherMember(t *testing.T) {
	f := newNotificationPipeline(t)
	f.ingest(notificationEvent(1, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
	f.drain()
	f.ingest(notificationEvent(2, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget)+mentionExtra("did:plc:outsider")))
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='reply'`, 1)
	f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE state='blocked' AND dependency_key='did:plc:outsider'`, 1)
	seedCraftskyMember(t, f.pool, "did:plc:outsider")
	f.exec(`UPDATE index_projection_jobs SET next_attempt_at=now()-interval '1 second' WHERE projection_kind='post_notifications' AND state='blocked'`)
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='mention'`, 1)
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='reply'`, 1)
}

func TestPostNotificationAvailableRecipientDoesNotWaitForUnrelatedMissingSubject(t *testing.T) {
	f := newNotificationPipeline(t)
	seedCraftskyMember(t, f.pool, "did:plc:mentioned")
	f.ingest(notificationEvent(1, "did:plc:actor", "3aaaaaaaaaaa3", replyExtra(notificationTarget)+mentionExtra("did:plc:mentioned")))
	f.drain()

	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='mention' AND recipient_did='did:plc:mentioned'`, 1)
	f.assertCount(`SELECT count(*) FROM notification_events WHERE recipient_did='did:plc:recipient'`, 0)
	f.assertCount(`SELECT count(*) FROM index_projection_jobs WHERE projection_kind='post_notifications' AND state='blocked' AND dependency_kind='subject_uri'`, 1)

	f.ingest(notificationEvent(2, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
	f.drain()
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='reply' AND recipient_did='did:plc:recipient'`, 1)
	f.assertCount(`SELECT count(*) FROM notification_events WHERE category='mention'`, 1)
}

func TestWriteIndexHistoricalPostThenLive(t *testing.T) {
	for name, extra := range map[string]string{"reply": replyExtra(notificationTarget), "mention": mentionExtra("did:plc:recipient")} {
		t.Run(name, func(t *testing.T) {
			f := newNotificationPipeline(t)
			ingestion.NewWriteIndex(f.store, f.dispatcher.Project)
			f.ingest(notificationEvent(1, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
			f.drain()
			ev := notificationEvent(2, "did:plc:actor", "3aaaaaaaaaaa3", extra)
			for i := range 3 {
				ev.ID = uint64(i + 2)
				ev.Live = i > 0
				f.ingest(ev)
				f.drain()
				f.assertCount("SELECT count(*) FROM notification_events", min(i, 1))
			}
		})
	}
}

func TestWriteIndexRepairedCreateRedelivery(t *testing.T) {
	t.Run("eligible", func(t *testing.T) { testRepairedCreate(t, false) })
	t.Run("deleted publication stays silent", func(t *testing.T) { testRepairedCreate(t, true) })
}
func testRepairedCreate(t *testing.T, deleted bool) {
	ctx := t.Context()
	f := newNotificationPipeline(t)
	ingestion.NewWriteIndex(f.store, f.dispatcher.Project)
	fence, err := ownerlifecycle.NewFencer(f.pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	owners, err := ownerlifecycle.NewStore(f.pool, fence, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	svc, err := ingestion.NewService(ingestion.ServiceConfig{Store: f.store, Lifecycles: owners, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
	if err != nil {
		t.Fatal(err)
	}
	install := uuid.New()
	f.exec(`INSERT INTO push_installations(id,device_id,platform,fcm_token) VALUES($1,'repair','ios','test-token')`, install)
	f.exec(`INSERT INTO push_account_subscriptions(id,installation_id,account_did,routing_id) VALUES($1,$2,'did:plc:recipient',$3)`, uuid.New(), install, uuid.New())
	f.ingest(notificationEvent(1, "did:plc:recipient", "3aaaaaaaaaaa2", ""))
	ev := notificationEvent(2, "did:plc:actor", "3aaaaaaaaaaa3", mentionExtra("did:plc:recipient"))
	ev.Record = []byte(strings.Replace(string(ev.Record), "2026-05-04T12:00:00Z", time.Now().UTC().Format(time.RFC3339), 1))
	prior := ev
	prior.Live = false
	want := 1
	if deleted {
		prior.Action, prior.Record, prior.CID = "delete", nil, ""
		want = 0
	} else {
		prior.Rev = "3aaaaaaaaaaa3"
	}
	f.ingest(prior)
	f.drain()
	old, err := f.store.Source(ctx, ev.URI)
	if err != nil {
		t.Fatal(err)
	}
	ev.Rev = "3aaaaaaaaaaa3"
	if _, err := svc.ReconcileSource(ctx, ingestion.ReconciledSource{URI: ev.URI, DID: ev.DID, ExpectedEventID: old.SourceEventID, ExpectedFingerprint: old.SourceFingerprint, Revision: ev.Rev, CID: ev.CID, Record: ev.Record, Present: true}); err != nil {
		t.Fatal(err)
	}
	for range 2 {
		ev.ID++
		if _, err := svc.IngestRecord(ctx, ev); err != nil {
			t.Fatal(err)
		}
	}
	current, err := f.store.Source(ctx, ev.URI)
	if err != nil || current.OrderingStatus != "authoritative" || current.Action != "create" {
		t.Fatalf("redelivery ordering=%s action=%s err=%v", current.OrderingStatus, current.Action, err)
	}
	f.drain()
	f.assertCount("SELECT count(*) FROM index_repository_jobs WHERE job_kind='pds_reconcile'", 0)
	f.assertCount("SELECT count(*) FROM notification_events", want)
	f.assertCount("SELECT count(*) FROM push_deliveries WHERE status='pending'", want)
	// A genuinely different live action at this revision still requires repair.
	ev.ID++
	ev.Action = "update"
	if _, err := svc.IngestRecord(ctx, ev); err != nil {
		t.Fatal(err)
	}
	f.assertCount("SELECT count(*) FROM index_source_records WHERE ordering_status='uncertain'", 1)
	f.assertCount("SELECT count(*) FROM index_repository_jobs WHERE job_kind='pds_reconcile'", 1)
}
