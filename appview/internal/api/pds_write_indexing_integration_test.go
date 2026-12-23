package api_test

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/imagesafety"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/notifications"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/recordjson"
	"social.craftsky/appview/internal/tap"
	"social.craftsky/appview/internal/testdb"
)

const (
	initialIndexHead syntax.CID = "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m"
	nextIndexHead    syntax.CID = "bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq"
)

type indexingPDS struct {
	*endpointCommandPDS
	revision     syntax.TID
	onHead       func()
	beforeReturn func()
	reject       bool
}

func (p *indexingPDS) LatestCommitMetadata(context.Context, syntax.DID) (auth.RepositoryCommit, error) {
	if p.onHead != nil {
		p.onHead()
	}
	revision := p.revision
	if revision == "" {
		revision = "3aaaaaaaaaaa6"
	}
	return auth.RepositoryCommit{CID: p.head, Revision: revision}, nil
}
func (p *indexingPDS) ApplyWritesWithCommit(ctx context.Context, owner syntax.DID, head syntax.CID, writes []auth.RepositoryWrite) (auth.RepositoryWriteReceipt, error) {
	if p.reject {
		return auth.RepositoryWriteReceipt{}, auth.ErrRepositorySwapConflict
	}
	lost := p.loseResponse
	p.loseResponse = false
	if err := p.ApplyWrites(ctx, owner, head, writes); err != nil {
		return auth.RepositoryWriteReceipt{}, err
	}
	headBody, err := json.Marshal(map[string]any{"previous": head, "number": p.applyCalls})
	if err != nil {
		return auth.RepositoryWriteReceipt{}, err
	}
	p.head, err = recordjson.RecordCID(headBody)
	if err != nil {
		return auth.RepositoryWriteReceipt{}, err
	}
	receipt := auth.RepositoryWriteReceipt{Commit: auth.RepositoryCommit{CID: p.head, Revision: syntax.TID("3aaaaaaaaaaa" + string(rune('3'+p.applyCalls)))}}
	for _, write := range writes {
		uri := syntax.ATURI("at://" + owner.String() + "/" + write.Collection.String() + "/" + write.RKey.String())
		result := auth.RepositoryRecordResult{URI: uri, Type: "com.atproto.repo.applyWrites#" + write.Action + "Result"}
		if write.Action != "delete" {
			raw, err := json.Marshal(write.Record)
			if err != nil {
				return receipt, err
			}
			result.CID, err = recordjson.RecordCID(raw)
			if err != nil {
				return receipt, err
			}
			p.records[uri] = endpointCommandRecord{cid: result.CID, value: write.Record}
		} else {
			result.URI = ""
		}
		receipt.Records = append(receipt.Records, result)
	}
	if p.beforeReturn != nil {
		p.beforeReturn()
	}
	if lost {
		return auth.RepositoryWriteReceipt{}, context.DeadlineExceeded
	}
	return receipt, nil
}

func TestPDSWriteIndexingFollowerReadsBeforeTap(t *testing.T) { testIndexedPost(t, "normal") }
func TestPDSWriteIndexingEchoBeforeRecovery(t *testing.T)     { testIndexedPost(t, "receipt") }
func TestPDSWriteIndexingWorkerRecovery(t *testing.T)         { testIndexedPost(t, "worker") }
func TestPDSWriteIndexingProjectJourney(t *testing.T)         { testIndexedPost(t, "project") }
func TestPDSWriteIndexingInstagramImport(t *testing.T)        { testIndexedPost(t, "import") }
func TestPDSWriteIndexingLostResponse(t *testing.T)           { testIndexedPost(t, "lost") }
func TestPDSWriteIndexingOrderedEdits(t *testing.T)           { testIndexedPost(t, "edits") }
func TestPDSWriteIndexingJustInTimeEcho(t *testing.T)         { testIndexedPost(t, "just-in-time") }
func TestPDSWriteIndexingThrottle(t *testing.T)               { testIndexedPost(t, "throttle") }
func TestPDSWriteIndexingDeniedRetention(t *testing.T)        { testIndexedPost(t, "deniedRetention") }
func TestPDSWriteIndexingGenerationRetention(t *testing.T)    { testIndexedPost(t, "generation") }
func TestPDSWriteIndexingRetention(t *testing.T)              { testIndexedPost(t, "retention") }
func TestPDSWriteIndexingEarlyCheck(t *testing.T)             { testIndexedPost(t, "early") }
func TestPDSWriteIndexingHeldImageReplacement(t *testing.T)   { testIndexedPost(t, "held") }
func TestPDSWriteIndexingBlockedVerification(t *testing.T)    { testIndexedPost(t, "blocked") }
func TestPDSWriteIndexingCommitMetrics(t *testing.T)          { testIndexedPost(t, "commit") }
func TestPDSWriteIndexingQuarantine(t *testing.T)             { testIndexedPost(t, "invalid") }
func TestPDSWriteIndexingStaleOwner(t *testing.T)             { testIndexedPost(t, "stale") }
func testIndexedPost(t *testing.T, scenario string) {
	fail, lost := scenario == "receipt" || scenario == "worker" || scenario == "stale", scenario == "lost"

	pool := testdb.WithMigratedSchema(t)
	now := time.Now().UTC().Truncate(time.Microsecond)
	owner := syntax.DID("did:plc:alice")
	seedCommandOwners(t, pool, now, owner, "did:plc:bob")
	requestBody := `{"text":"hello","sponsored":false}`
	if scenario == "project" {
		requestBody = `{"text":"hello","sponsored":false,"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting"}}}`
	}
	if scenario == "import" {
		requestBody = `{"text":"hello","sponsored":false,"instagramImport":{"sourceKey":"` + instagramSourceKey + `","createdAt":"2020-06-15T12:00:00Z"}}`
		if _, err := pool.Exec(t.Context(), `INSERT INTO instagram_account_links(id,owner_did,state,igsid,igsid_digest_version,igsid_digest,username,username_normalized,discoverable,conflict_pending,verified_at,updated_at) VALUES($1,$2,'active','test-import',1,decode(repeat('ab',32),'hex'),'maker','maker',false,false,$3,$3)`, uuid.New(), owner, now); err != nil {
			t.Fatal(err)
		}
	}
	if scenario == "held" {
		requestBody = `{"text":"hello","sponsored":false,"images":[{"image":{"$type":"blob","ref":{"$link":"` + imageA + `"},"mimeType":"image/jpeg","size":42},"alt":"yarn"}]}`
	}
	seedMember(t, pool, owner.String())
	seedMember(t, pool, "did:plc:bob")
	seedSearchIdentity(t, pool, "did:plc:alice", "alice.example", "Alice", "")
	seedSearchIdentity(t, pool, "did:plc:bob", "bob.example", "Bob", "")
	ctx := t.Context()
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	fencer, err := ownerlifecycle.NewFencer(pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	lifecycles, err := ownerlifecycle.NewStore(pool, fencer, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	service, err := ingestion.NewService(ingestion.ServiceConfig{Store: store, Lifecycles: lifecycles, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
	if err != nil {
		t.Fatal(err)
	}
	dispatcher := index.NewTransactionalDispatcher()
	dispatcher.Register("app.bsky.graph.follow", index.NewBlueskyFollow(pool))
	dispatcher.Register("social.craftsky.feed.post", index.NewImageSafetyCraftskyPost(index.NewCraftskyPost(pool, nilLogger(), notifications.NewService()), imagesafety.ScanKey{ScannerID: "test", PolicyVersion: "1", CorpusVersion: "1"}))
	applications := 0
	project := func(ctx context.Context, tx pgx.Tx, source ingestion.SourceRecord) (tap.Outcome, error) {
		if lifecycles.HasActiveEffectScope(ctx) {
			t.Error("projection retained the remote effect scope")
		}
		if scenario == "blocked" {
			return tap.Blocked(tap.ReasonMissingSubject, tap.Dependency{Kind: "subject_uri", Key: source.URI.String()}), nil
		}
		if scenario == "deniedRetention" || scenario == "invalid" {
			return tap.PermanentInvalid(tap.ReasonMalformedRecord), nil
		}
		if fail {
			return tap.Retryable(tap.ReasonProjectionFailure), context.DeadlineExceeded
		}
		if source.ProjectionKind != ingestion.PostNotificationsProjection {
			applications++
		}
		return dispatcher.Project(ctx, tx, source)
	}
	writeIndex := ingestion.NewWriteIndex(store, project)
	pds := &endpointCommandPDS{loseResponse: lost, owner: owner, head: initialIndexHead, records: make(map[syntax.ATURI]endpointCommandRecord)}
	if _, err := service.IngestRecord(ctx, tap.Event{ID: 1, URI: "at://did:plc:bob/app.bsky.graph.follow/3aaaaaaaaaaa2", DID: "did:plc:bob", Collection: "app.bsky.graph.follow", Rkey: "3aaaaaaaaaaa2", Rev: "3aaaaaaaaaaa2", CID: "bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq", Action: "create", Record: []byte(`{"$type":"app.bsky.graph.follow","subject":"did:plc:alice","createdAt":"2026-09-23T12:00:00Z"}`)}); err != nil {
		t.Fatal(err)
	}
	jobs, err := store.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "fixture", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1})
	if err != nil || len(jobs) != 1 {
		t.Fatalf("follow fixture %v %v", jobs, err)
	}
	if err := store.Project(ctx, jobs[0], dispatcher.Project); err != nil {
		t.Fatal(err)
	}
	commandStore, err := pdscommands.NewStore(pdscommands.StoreConfig{Index: writeIndex, Pool: pool, Lifecycles: lifecycles, Now: func() time.Time { return now }, NewUUID: uuid.New})
	if err != nil {
		t.Fatal(err)
	}

	bob := &endpointCommandPDS{owner: "did:plc:bob", head: initialIndexHead, records: make(map[syntax.ATURI]endpointCommandRecord)}
	commands, err := pdscommands.NewAppendCommandService(pdscommands.AppendCommandServiceConfig{
		Store: commandStore, Lifecycles: lifecycles,
		NewBoundary: func(_ context.Context, did syntax.DID, _ string) (auth.ActiveEffectPDSBoundary, error) {
			client := pds
			if did == bob.owner {
				client = bob
			}
			return endpointCommandBoundary{client: &indexingPDS{endpointCommandPDS: client}, lifecycle: lifecycles}, nil
		},
		Now: func() time.Time { return now },
		NewRecordKey: func() (syntax.RecordKey, error) {

			return syntax.RecordKey(syntax.NewTIDFromTime(now, 0)), nil
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	handler := api.CreatePostHandler(
		api.NewPostStore(pool), nil, fakeResolver{handleFor: "alice.example"}, api.DefaultMediaLimits(), nilLogger(),
		api.CreatePostHandlerOptions{Commands: commands, InstagramAccounts: postImportAccounts{verifiedPostImportAccount()}},
	)
	key := "018f4d5c-7a61-7d40-a1a2-0123456789ad"
	request := func() *http.Request {
		req := httptest.NewRequest(http.MethodPost, "/v1/posts", strings.NewReader(requestBody))
		req.Header.Set("Idempotency-Key", key)
		requestCtx := middleware.WithDID(req.Context(), owner)
		requestCtx = middleware.WithOwnerGeneration(requestCtx, 1)
		requestCtx = middleware.WithOAuthSessionID(requestCtx, "session-alice")
		return req.WithContext(requestCtx)
	}

	metrics := observability.NewInMemoryMetricRecorder()
	if scenario == "commit" || scenario == "invalid" || scenario == "blocked" {
		store.SetWriteObserver(observability.New(observability.Config{Env: "test", MetricRecorder: metrics}))
	}
	if scenario == "commit" {
		if _, err := pool.Exec(ctx, `CREATE FUNCTION reject_readiness() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'simulated commit failure'; END $$;
 CREATE CONSTRAINT TRIGGER reject_ready AFTER UPDATE ON pds_command_steps DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.applied_at IS NOT NULL) EXECUTE FUNCTION reject_readiness()`); err != nil {
			t.Fatal(err)
		}
	}
	first := httptest.NewRecorder()
	handler.ServeHTTP(first, request())
	if scenario == "commit" || scenario == "invalid" || scenario == "blocked" {
		count := func(stage, result string) int {
			n := 0
			for _, c := range metrics.Calls() {
				if c.Name == "craftsky_appview_write_index_total" && c.Attributes["stage"] == stage && c.Attributes["result"] == result {
					n++
				}
			}
			return n
		}
		if first.Code != 202 || count("readiness", "ready") != 0 || count("project", "success") != 0 {
			t.Fatalf("false success status=%d metrics=%v", first.Code, metrics.Calls())
		}
		if scenario == "commit" {
			if _, err := pool.Exec(ctx, "DROP TRIGGER reject_ready ON pds_command_steps"); err != nil {
				t.Fatal(err)
			}
			for range 2 {
				retry := httptest.NewRecorder()
				handler.ServeHTTP(retry, request())
				if retry.Code != 201 || count("readiness", "ready") != 1 || count("project", "success") != 1 || pds.applyCalls != 1 {
					t.Fatalf("retry status=%d metrics=%v", retry.Code, metrics.Calls())
				}
			}
			return
		}
	}
	if scenario == "held" {
		testHeldReplacement(t, pool, store, service, pds, project, first, &now)
		return
	}
	if lost {
		if first.Code != 202 {
			t.Fatalf("lost response %d", first.Code)
		}
		first = httptest.NewRecorder()
		handler.ServeHTTP(first, request())
	}
	if fail {
		if first.Code != 202 || strings.TrimSpace(first.Body.String()) != `{"status":"ambiguous"}` || first.Header().Get("Retry-After") != "1" {
			t.Fatalf("pending %d %s", first.Code, first.Body)
		}
		down, err := testdb.ReadMigration("000155_pds_write_indexing.down.sql")
		if err != nil {
			t.Fatal(err)
		}
		if _, err = pool.Exec(ctx, string(down)); err == nil || !strings.Contains(err.Error(), "PDS write evidence") {
			t.Fatalf("rollback discarded accepted work: %v", err)
		}
		if scenario == "stale" {
			if _, err := pool.Exec(ctx, "UPDATE owner_lifecycles SET state='departed', generation=generation+1 WHERE owner_did=$1", owner); err != nil {
				t.Fatal(err)
			}
		}
		if scenario == "receipt" {
			uri := pds.createdURI
			raw, err := json.Marshal(pds.records[uri].value)
			if err != nil {
				t.Fatal(err)
			}
			e := tap.Event{ID: 91, Live: true, URI: uri, DID: owner, Collection: uri.Collection(), Rkey: uri.RecordKey(), CID: pds.records[uri].cid, Rev: "3aaaaaaaaaaa4", Action: "create", Record: raw}
			for range 2 {
				if _, err := service.IngestRecord(ctx, e); err != nil {
					t.Fatal(err)
				}
			}
			var pending bool
			if err := pool.QueryRow(ctx, `SELECT applied_at IS NULL AND observed_live_at IS NOT NULL AND apply_after IS NOT NULL AND (SELECT count(*) FROM tap_ingestion_receipts WHERE source_uri=$1)=1 FROM pds_command_steps WHERE selected_uri=$1`, uri).Scan(&pending); err != nil || !pending {
				t.Fatalf("receipt lost outstanding application: %v", err)
			}
			// A historical completion belongs to another source token.
			if _, err := pool.Exec(ctx, `UPDATE index_projection_jobs SET state='complete', completed_at=$2,source_event_id=source_event_id+900 WHERE source_uri=$1`, uri, now); err != nil {
				t.Fatal(err)
			}

		}
		fail = false
		now = now.Add(time.Minute)
		worker, err := ingestion.NewProjectionWorker(ingestion.ProjectionWorkerConfig{Store: store, Projector: project, WorkerID: "restart", PollInterval: time.Second, LeaseDuration: time.Minute, BatchSize: 10, BackoffMin: time.Second, BackoffMax: time.Minute})
		if err != nil {
			t.Fatal(err)
		}
		if _, err = worker.RunOnce(ctx); err != nil {
			t.Fatal(err)
		}
		if scenario == "stale" {
			var command uuid.UUID
			if err := pool.QueryRow(ctx, "SELECT command_id FROM pds_command_steps WHERE selected_uri=$1", pds.createdURI).Scan(&command); err != nil {
				t.Fatal(err)
			}
			result, err := commandStore.Result(ctx, command)
			if err == nil && result.State == pdscommands.CommandAccepted {
				t.Fatal("cancelled projection replayed success for a departed owner")
			}
			return
		}
		var applied bool
		if err = pool.QueryRow(ctx, "SELECT applied_at IS NOT NULL FROM pds_command_steps WHERE selected_uri=$1", pds.createdURI).Scan(&applied); err != nil || !applied {
			t.Fatalf("worker did not recover accepted write %v", err)
		}
		first = httptest.NewRecorder()
		handler.ServeHTTP(first, request())
	}
	if scenario == "deniedRetention" {
		if first.Code != 202 {
			t.Fatalf("denied status %d", first.Code)
		}
		for _, state := range []string{"departed", "active"} {
			if _, err := pool.Exec(ctx, "UPDATE owner_lifecycles SET state=$2,generation=generation+1 WHERE owner_did=$1", owner, state); err != nil {
				t.Fatal(err)
			}
		}
		now = now.Add(pdscommands.ReplayRetention)
		if err := store.VerifyNextWrite(ctx, func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
			t.Fatal("verified obsolete command")
			return "", "", nil
		}); err != nil {
			t.Fatal(err)
		}
		if n, err := commandStore.CompactExpired(ctx, 10); err != nil || n != 1 {
			t.Fatalf("denied command still retained %d %v", n, err)
		}
		return
	}
	if scenario == "invalid" || scenario == "blocked" {
		var receipts int
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM tap_ingestion_receipts WHERE event_type='quarantine'").Scan(&receipts); err != nil || receipts != 0 || first.Code != 202 {
			t.Fatalf("invalid local projection returned %d and generated %d stream receipts: %v", first.Code, receipts, err)
		}
		calls := 0
		check := func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
			calls++
			return "3aaaaaaaaaaa4", pds.records[pds.createdURI].cid, nil
		}
		now = now.Add(time.Hour - time.Second)
		if err := store.VerifyNextWrite(ctx, check); err != nil || calls != 0 {
			t.Fatalf("premature check %d %v", calls, err)
		}
		now = now.Add(time.Second)
		restart, err := ingestion.NewStore(pool, func() time.Time { return now })
		if err != nil {
			t.Fatal(err)
		}
		ingestion.NewWriteIndex(restart, project)
		if err := restart.VerifyNextWrite(ctx, check); err != nil || calls != 1 {
			t.Fatalf("unapplied verification calls=%d %v", calls, err)
		}
		var settled bool
		if err := pool.QueryRow(ctx, `SELECT applied_at IS NULL AND verified_at IS NOT NULL AND (apply_after IS NULL)=$2 FROM pds_command_steps WHERE selected_uri=$1`, pds.createdURI, scenario == "invalid").Scan(&settled); err != nil || !settled {
			t.Fatalf("unexpected %s application or verification state: %v", scenario, err)
		}

		return
	}
	if first.Code != http.StatusCreated || pds.applyCalls != 1 || pds.createdURI == "" {
		t.Fatalf("publish %d %s writes=%d", first.Code, first.Body, pds.applyCalls)
	}
	got := httptest.NewRecorder()
	api.GetPostHandler(api.NewPostStore(pool), fakeResolver{handleFor: "alice.example"}, nilLogger()).ServeHTTP(got, authedPostPathReq(http.MethodGet, "/v1/posts/"+owner.String()+"/"+pds.createdURI.RecordKey().String(), "", "did:plc:bob"))
	if got.Code != http.StatusOK || decodeResponseJSON[api.PostResponse](t, got).URI != pds.createdURI.String() {
		t.Fatalf("first follower read before Tap: %d %s", got.Code, got.Body)
	}

	if scenario == "import" {
		post := decodeResponseJSON[api.PostResponse](t, got)
		if post.ExternalImport == nil || post.ExternalImport.Source != "instagram" || !post.CreatedAt.Equal(time.Date(2020, 6, 15, 12, 0, 0, 0, time.UTC)) || strings.Contains(got.Body.String(), instagramSourceKey) {
			t.Fatalf("wrong imported post %s", got.Body)
		}
		replay := httptest.NewRecorder()
		handler.ServeHTTP(replay, request())
		if replay.Code != 201 || decodeResponseJSON[api.PostResponse](t, replay).URI != post.URI || pds.applyCalls != 1 {
			t.Fatalf("import replay %d %s", replay.Code, replay.Body)
		}
		var linked int
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM instagram_post_imports WHERE owner_did=$1 AND source_key=$2 AND post_uri=$3", owner, instagramSourceKey, post.URI).Scan(&linked); err != nil || linked != 1 {
			t.Fatalf("import linkage %d: %v", linked, err)
		}
	}
	if scenario == "receipt" {
		if applications != 1 {
			t.Fatalf("recovered %d times", applications)
		}
		return
	}
	readLists := func(term string) {
		t.Helper()
		resolver := fakeResolver{handleFor: "alice.example", handlesByDID: map[string]syntax.Handle{"did:plc:alice": "alice.example"}}
		posts := api.NewPostStore(pool)
		kind := "posts"
		author := api.ListPostsByAuthorHandler(posts, resolver, nilLogger(), nil)
		search := api.SearchPostsHandler(api.NewSearchStore(pool, nil), resolver, nilLogger())
		if scenario == "project" {
			kind = "projects"
			author = api.ListProjectsByAuthorHandler(posts, resolver, nilLogger(), nil)
			search = api.SearchProjectsHandler(api.NewSearchStore(pool, nil), resolver, nilLogger())
		}
		for _, surface := range []struct {
			path    string
			handler http.Handler
		}{
			{"/v1/profiles/@did:plc:alice/" + kind, author},
			{"/v1/feed/timeline", api.ListTimelineHandler(posts, resolver, nilLogger())},
			{"/v1/search/" + kind + "?q=" + term, search},
		} {
			req := authedReq(http.MethodGet, surface.path, "", "did:plc:bob")
			req.SetPathValue("handleOrDid", owner.String())
			w := httptest.NewRecorder()
			surface.handler.ServeHTTP(w, req)
			if w.Code != 200 {
				t.Fatalf("%s: %d %s", surface.path, w.Code, w.Body)
			}
			var items []*api.PostResponse
			if surface.path == "/v1/feed/timeline" {
				for _, item := range decodeResponseJSON[api.TimelinePage](t, w).Items {
					items = append(items, item.Post)
				}
			} else {
				items = decodeResponseJSON[api.SearchPostPageResponse](t, w).Items
			}
			if len(items) != 1 || items[0] == nil || items[0].URI != pds.createdURI.String() || items[0].CID != pds.records[pds.createdURI].cid.String() {
				t.Fatalf("expected current post once on %s: %s", surface.path, w.Body)
			}
		}
	}
	if scenario == "project" {
		readLists("hello")
		testProjectJourney(t, pool, service, pds, bob, handler, &now)
		return
	}
	if scenario == "normal" || scenario == "edits" {
		readLists("hello")
	}
	var independent bool
	if err := pool.QueryRow(ctx, `SELECT local.delivery_event_id IS NULL AND follow.delivery_event_id=1 AND local.source_event_id<>follow.source_event_id
 FROM index_source_records local CROSS JOIN index_source_records follow WHERE local.uri=$1 AND follow.did='did:plc:bob'`, pds.createdURI).Scan(&independent); err != nil || !independent {
		t.Fatalf("delivery identity %v %v", independent, err)
	}
	var n int
	if err := pool.QueryRow(ctx, "SELECT count(*) FROM tap_ingestion_receipts WHERE source_uri=$1", pds.createdURI).Scan(&n); err != nil || n != 0 {
		t.Fatalf("local write produced Tap receipt: %d %v", n, err)
	}
	var raw []byte
	if err := pool.QueryRow(ctx, "SELECT record FROM pds_command_steps WHERE selected_uri=$1", pds.createdURI).Scan(&raw); err != nil {
		t.Fatal(err)
	}
	if lost {
		var observation bool
		if err := pool.QueryRow(ctx, "SELECT verified_at IS NOT NULL AND observed_live_at IS NULL AND accepted_revision IS NULL FROM pds_command_steps WHERE selected_uri=$1", pds.createdURI).Scan(&observation); err != nil || !observation {
			t.Fatalf("incorrect observation proof %v", err)
		}
		return
	}
	if scenario == "edits" {
		uri := pds.createdURI
		path := "/v1/posts/" + owner.String() + "/" + uri.RecordKey().String()
		read := func(want string) {
			t.Helper()
			w := httptest.NewRecorder()
			api.GetPostHandler(api.NewPostStore(pool), fakeResolver{handleFor: "alice.example"}, nilLogger()).ServeHTTP(w, authedPostPathReq(http.MethodGet, path, "", "did:plc:bob"))
			post := decodeResponseJSON[api.PostResponse](t, w)
			if w.Code != 200 || post.Text != want || post.CID != pds.records[uri].cid.String() {
				t.Fatalf("follower expected %q, got %d %s", want, w.Code, w.Body)
			}
		}
		edits, err := pdscommands.NewAddressedCommandService(pdscommands.AddressedCommandServiceConfig{
			Store: commandStore, Lifecycles: lifecycles, NewBoundary: func(context.Context, syntax.DID, string) (auth.ActiveEffectPDSBoundary, error) {
				return endpointCommandBoundary{client: &indexingPDS{endpointCommandPDS: pds}, lifecycle: lifecycles}, nil
			}, Now: func() time.Time { return now }, Sleep: func(time.Duration) {},
		})
		if err != nil {
			t.Fatal(err)
		}
		edit := api.CommandEditPostHandler(api.NewPostStore(pool), edits, fakeResolver{handleFor: "alice.example"}, api.DefaultMediaLimits())
		events := []tap.Event{{Live: true, URI: uri, DID: owner, Collection: uri.Collection(), Rkey: uri.RecordKey(), CID: pds.records[uri].cid, Rev: "3aaaaaaaaaaa4", Action: "create", Record: raw}}
		now = time.Now().UTC().Add(time.Second)
		paused, err := store.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "paused", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1})
		if err != nil || len(paused) != 1 || paused[0].ProjectionKind != ingestion.PostNotificationsProjection {
			t.Fatalf("pause A: %v %v", paused, err)
		}
		if _, err := pool.Exec(ctx, `INSERT INTO push_installations(id,device_id,platform,fcm_token) VALUES('00000000-0000-0000-0000-000000000001','edit-install','ios','edit-token');
 INSERT INTO push_account_subscriptions(id,installation_id,account_did,routing_id) VALUES('00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001','did:plc:bob','00000000-0000-0000-0000-000000000003')`); err != nil {
			t.Fatal(err)
		}
		for i, want := range []string{"@bob second", "@bob third"} {
			now = now.Add(time.Second)
			req := httptest.NewRequest(http.MethodPatch, path, strings.NewReader(`{"changes":{"text":"`+want+`","facets":[{"index":{"byteStart":0,"byteEnd":4},"features":[{"$type":"app.bsky.richtext.facet#mention","did":"did:plc:bob"}]}]}}`))
			req.SetPathValue("did", owner.String())
			req.SetPathValue("rkey", uri.RecordKey().String())
			req.Header.Set("If-Match", pds.records[uri].cid.String())
			req.Header.Set("Idempotency-Key", uuid.NewString())
			w := httptest.NewRecorder()
			edit.ServeHTTP(w, req.WithContext(request().Context()))
			if w.Code != 200 {
				t.Fatalf("edit %d: %d %s", i, w.Code, w.Body)
			}
			read(want)
			readLists(strings.TrimPrefix(want, "@bob "))
			e := events[0]
			e.Action = "update"
			e.Rev = syntax.TID("3aaaaaaaaaaa" + string(rune('5'+i)))
			e.CID = pds.records[uri].cid
			e.Record, err = json.Marshal(pds.records[uri].value)
			if err != nil {
				t.Fatal(err)
			}
			events = append(events, e)
		}
		if err := store.Project(ctx, paused[0], project); !errors.Is(err, ingestion.ErrProjectionLeaseLost) {
			t.Fatalf("old worker resumed: %v", err)
		}
		read("@bob third")
		var closed int
		if err := pool.QueryRow(ctx, `SELECT count(*) FROM pds_command_steps WHERE selected_uri=$1 AND verification_basis='superseded' AND verified_at IS NOT NULL AND observed_live_at IS NULL`, uri).Scan(&closed); err != nil || closed != 2 {
			t.Fatalf("superseded %d: %v", closed, err)
		}
		// Y starts below the current revision of X but has its own version history.
		y := syntax.ATURI("at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaaaaa2")
		for i, action := range []string{"create", "update", "delete"} {
			e := events[0]
			e.URI, e.Rkey, e.ID, e.Action = y, y.RecordKey(), uint64(50+i), action
			e.Rev = []syntax.TID{"3aaaaaaaaaaa5", "3aaaaaaaaaaa7", "3aaaaaaaaaaab"}[i]
			if i == 1 {
				e.Record = []byte(strings.Replace(string(events[0].Record), "hello", "external", 1))
				e.CID, err = recordjson.RecordCID(e.Record)
				if err != nil {
					t.Fatal(err)
				}
			}
			if i == 2 {
				e.Record, e.CID = nil, ""
			}
			if _, err := service.IngestRecord(ctx, e); err != nil {
				t.Fatal(err)
			}
			jobs, err := store.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "other", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 10})
			if err != nil {
				t.Fatal(err)
			}
			for _, job := range jobs {
				if err := store.Project(ctx, job, project); err != nil {
					t.Fatal(err)
				}
			}
			w := httptest.NewRecorder()
			api.GetPostHandler(api.NewPostStore(pool), fakeResolver{handleFor: "alice.example"}, nilLogger()).ServeHTTP(w, authedPostPathReq(http.MethodGet, "/v1/posts/"+owner.String()+"/"+y.RecordKey().String(), "", "did:plc:bob"))
			if i == 2 {
				if w.Code != 404 {
					t.Fatalf("Y removal: %d %s", w.Code, w.Body)
				}
			} else if w.Code != 200 || decodeResponseJSON[api.PostResponse](t, w).CID != e.CID.String() {
				t.Fatalf("Y %s: %d %s", action, w.Code, w.Body)
			}
			read("@bob third")
		}
		assertMention := func() {
			t.Helper()
			var mentions, pushes int
			if err := pool.QueryRow(ctx, `SELECT (SELECT count(*) FROM notification_events WHERE recipient_did='did:plc:bob' AND category='mention'),(SELECT count(*) FROM push_deliveries)`).Scan(&mentions, &pushes); err != nil || mentions != 1 || pushes != 1 {
				t.Fatalf("mentions=%d pushes=%d err=%v", mentions, pushes, err)
			}
		}
		assertMention()
		conflict := events[0]
		conflict.ID = 19
		conflict.Record = events[1].Record
		if _, err := service.IngestRecord(ctx, conflict); err != nil {
			t.Fatal(err)
		}
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM pds_command_steps WHERE selected_uri=$1 AND observed_live_at IS NOT NULL", uri).Scan(&closed); err != nil || closed != 0 {
			t.Fatalf("conflicting bytes confirmed %d writes: %v", closed, err)
		}
		read("@bob third")
		for i, e := range events {
			for _, id := range []uint64{uint64(20 + i), uint64(20 + i), uint64(30 + i)} {
				e.ID = id
				if _, err := service.IngestRecord(ctx, e); err != nil {
					t.Fatal(err)
				}
				read("@bob third")
			}
		}
		if err := pool.QueryRow(ctx, "SELECT count(*) FROM pds_command_steps WHERE selected_uri=$1 AND observed_live_at IS NOT NULL", uri).Scan(&closed); err != nil || closed != 3 {
			t.Fatalf("live observations %d: %v", closed, err)
		}
		// Replay the deferred job independently of duplicate stream deliveries.
		for range 2 {
			if _, err := pool.Exec(ctx, "UPDATE index_projection_jobs SET state='pending',completed_at=NULL WHERE source_uri=$1 AND projection_kind='post_notifications'", uri); err != nil {
				t.Fatal(err)
			}
			claims, err := store.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "redelivery", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 10})
			if err != nil || len(claims) != 1 || claims[0].SourceURI != uri {
				t.Fatalf("notification replay: %v %v", claims, err)
			}
			if err := store.Project(ctx, claims[0], project); err != nil {
				t.Fatal(err)
			}
			assertMention()
		}
		return
	}
	restart := func() *ingestion.Store {
		t.Helper()
		restarted, err := ingestion.NewStore(pool, func() time.Time { return now })
		if err != nil {
			t.Fatal(err)
		}
		ingestion.NewWriteIndex(restarted, project)
		return restarted
	}
	unexpected := func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
		t.Fatal("unexpected verification")
		return "", "", nil
	}
	if scenario == "early" {
		now = now.Add(time.Hour - time.Second)
		event := tap.Event{ID: 21, Live: true, DID: owner, URI: "at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa5", Collection: "app.bsky.graph.follow", Rkey: "3aaaaaaaaaaa5", Rev: "3aaaaaaaaaaa5", Action: "delete"}
		other := event
		other.DID = "did:plc:bob"
		other.URI = "at://did:plc:bob/app.bsky.graph.follow/3aaaaaaaaaaa5"
		same := event
		same.Rev = "3aaaaaaaaaaa4"
		historical := event
		historical.Live = false
		filtered := event
		filtered.Collection = "other.example.record"
		filtered.URI = "at://did:plc:alice/other.example.record/3aaaaaaaaaaa5"
		for i, e := range []tap.Event{other, same, filtered, historical, event} {
			e.ID += uint64(i)
			_, err := service.IngestRecord(ctx, e)
			if (err != nil) != (e.Collection == filtered.Collection) {
				t.Fatalf("event %d: %v", i, err)
			}
			var due bool
			if err := pool.QueryRow(ctx, "SELECT verify_after<=$2 AND observed_live_at IS NULL AND verified_at IS NULL FROM pds_command_steps WHERE selected_uri=$1", pds.createdURI, now).Scan(&due); err != nil || due != (i == 4) {
				t.Fatalf("event %d due %v err %v", i, due, err)
			}
		}
		calls := 0
		if err := store.VerifyNextWrite(ctx, func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
			calls++
			now = now.Add(time.Second)
			if err := restart().VerifyNextWrite(ctx, unexpected); err != nil {
				t.Fatal(err)
			}
			return event.Rev, pds.records[pds.createdURI].cid, nil
		}); err != nil || calls != 1 {
			t.Fatalf("early verification %d %v", calls, err)
		}
		now = now.Add(time.Second)
		if err := restart().VerifyNextWrite(ctx, unexpected); err != nil {
			t.Fatal(err)
		}
	}
	if scenario == "throttle" {
		now = now.Add(time.Hour)
		limited := &auth.RateLimitError{RetryAfter: 15 * time.Minute}
		if err := store.VerifyNextWrite(ctx, func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) { return "", "", limited }); !errors.Is(err, limited) {
			t.Fatal(err)
		}
		now = now.Add(15*time.Minute - time.Second)
		if err := restart().VerifyNextWrite(ctx, unexpected); err != nil {
			t.Fatal(err)
		}
		now = now.Add(time.Second)
		calls := 0
		if err := restart().VerifyNextWrite(ctx, func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
			calls++
			return "3aaaaaaaaaaa5", pds.records[pds.createdURI].cid, nil
		}); err != nil || calls != 1 {
			t.Fatalf("retry %d: %v", calls, err)
		}
	}
	if scenario == "normal" {
		// Work for a different DID cannot delay this owner.
		if _, err := pool.Exec(ctx, "INSERT INTO pds_verification_leases VALUES('did:plc:bob',$1,$2)", uuid.New(), now.Add(2*time.Hour)); err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, `INSERT INTO index_repository_jobs(id,did,job_kind,state) VALUES($1,'did:plc:bob','pds_reconcile','pending')`, uuid.New()); err != nil {
			t.Fatal(err)
		}
		calls := 0
		verify := func(ctx context.Context, uri syntax.ATURI) (syntax.TID, syntax.CID, error) {
			calls++
			if uri != pds.createdURI {
				t.Fatal("checked a different URI")
			}
			return "3aaaaaaaaaaa5", pds.records[uri].cid, nil
		}
		now = now.Add(time.Hour - time.Second)
		if err := store.VerifyNextWrite(ctx, verify); err != nil || calls != 0 {
			t.Fatalf("early verification %d %v", calls, err)
		}
		now = now.Add(time.Second)
		for range 2 {
			if err := restart().VerifyNextWrite(ctx, verify); err != nil {
				t.Fatal(err)
			}
			now = now.Add(time.Second)
		}
		var resolved bool
		if err := pool.QueryRow(ctx, "SELECT verified_at IS NOT NULL AND observed_live_at IS NULL AND accepted_revision='3aaaaaaaaaaa4' AND observed_revision='3aaaaaaaaaaa5' FROM pds_command_steps WHERE selected_uri=$1", pds.createdURI).Scan(&resolved); err != nil || !resolved || calls != 1 {
			t.Fatalf("verification %d resolved=%v %v", calls, resolved, err)
		}
	}
	echo := tap.Event{ID: 2, URI: pds.createdURI, DID: owner, Collection: pds.createdURI.Collection(), Rkey: pds.createdURI.RecordKey(), CID: pds.records[pds.createdURI].cid, Rev: "3aaaaaaaaaaa4", Action: "create", Record: raw}
	if scenario == "generation" {
		for _, state := range []string{"departed", "active"} {
			if _, err := pool.Exec(ctx, "UPDATE owner_lifecycles SET state=$2,generation=generation+1 WHERE owner_did=$1", owner, state); err != nil {
				t.Fatal(err)
			}
		}
		now = now.Add(pdscommands.ReplayRetention)
		if err := restart().VerifyNextWrite(ctx, unexpected); err != nil {
			t.Fatal(err)
		}
		var cancelled bool
		if err := pool.QueryRow(ctx, `SELECT verify_after IS NULL AND verified_at IS NULL AND observed_live_at IS NULL AND verification_basis='owner_changed' FROM pds_command_steps WHERE selected_uri=$1`, echo.URI).Scan(&cancelled); err != nil || !cancelled {
			t.Fatalf("obsolete observation still pending: %v", err)
		}
		if n, err := commandStore.CompactExpired(ctx, 10); err != nil || n != 1 {
			t.Fatalf("retained obsolete command %d %v", n, err)
		}
		return
	}
	if scenario == "retention" {
		now = now.Add(pdscommands.ReplayRetention)
		compact := func(want int) {
			t.Helper()
			if n, err := commandStore.CompactExpired(ctx, 10); err != nil || n != want {
				t.Fatalf("compacted %d want %d: %v", n, want, err)
			}
		}
		compact(0)
		echo.Live = true
		if _, err := service.IngestRecord(ctx, echo); err != nil {
			t.Fatal(err)
		}
		compact(1)
		echo.ID++
		if _, err := service.IngestRecord(ctx, echo); err != nil {
			t.Fatal(err)
		}
		var retained bool
		if err := pool.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM index_source_records WHERE uri=$1) AND EXISTS(SELECT 1 FROM pds_command_tombstones WHERE owner_did=$2) AND NOT EXISTS(SELECT 1 FROM pds_live_observations)`, echo.URI, owner).Scan(&retained); err != nil || !retained {
			t.Fatalf("compaction lost state %v", err)
		}
		return
	}
	if scenario == "just-in-time" {
		now = now.Add(time.Hour - time.Second)
		echo.Live = true
		if _, err := service.IngestRecord(ctx, echo); err != nil {
			t.Fatal(err)
		}
		now = now.Add(2 * time.Second)
		if err := restart().VerifyNextWrite(ctx, unexpected); err != nil {
			t.Fatal(err)
		}
		return
	}
	for _, live := range []bool{false, true, true} {
		echo.ID++
		echo.Live = live
		if _, err := service.IngestRecord(ctx, echo); err != nil {
			t.Fatal(err)
		}
		var observed bool
		if err := pool.QueryRow(ctx, "SELECT observed_live_at IS NOT NULL FROM pds_command_steps WHERE selected_uri=$1", echo.URI).Scan(&observed); err != nil || observed != live {
			t.Fatalf("live=%v observed=%v err=%v", live, observed, err)
		}
	}
}

type profileReadInterleave struct{ save func() }

func (i *profileReadInterleave) TraceQueryStart(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryStartData) context.Context {
	if i.save != nil && strings.Contains(data.SQL, "FROM bluesky_profiles profile") {
		save := i.save
		i.save = nil
		save()
	}
	return ctx
}
func (*profileReadInterleave) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}
func TestPDSWriteIndexingProfileLinkSnapshot(t *testing.T)                                     { testIndexedProfile(t, "links") }
func TestPDSWriteIndexingCompoundProfile(t *testing.T)                                         { testIndexedProfile(t, "normal") }
func TestPDSWriteIndexingTapFirst(t *testing.T)                                                { testIndexedProfile(t, "tap") }
func TestPDSWriteIndexingUpgradeLostProfile(t *testing.T)                                      { testIndexedProfile(t, "upgrade") }
func TestPDSWriteIndexingLostProfile(t *testing.T)                                             { testIndexedProfile(t, "lost") }
func TestPDSWriteIndexingSupersededLostProfile(t *testing.T)                                   { testIndexedProfile(t, "superseded") }
func TestPDSWriteIndexingUnchangedProfile(t *testing.T)                                        { testIndexedProfile(t, "unchanged") }
func TestPDSWriteIndexingLostProfileReactivation(t *testing.T)                                 { testIndexedProfile(t, "reactivate") }
func TestPDSWriteIndexingMixedProfile(t *testing.T) {
	for _, scenario := range []string{"mixed", "mixedLost"} {
		t.Run(scenario, func(t *testing.T) { testIndexedProfile(t, scenario) })
	}
}
func TestPDSWriteIndexingLostProfileExpiredLeases(t *testing.T) { testIndexedProfile(t, "expired") }
func TestPDSWriteIndexingIndependentLostProfiles(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	runIndexedProfile(t, pool, "did:plc:blocked", "blockedPair")
	runIndexedProfile(t, pool, "did:plc:busy", "busy")
	runIndexedProfile(t, pool, "did:plc:alice", "competing")
	var visible bool
	if err := pool.QueryRow(t.Context(), "SELECT EXISTS(SELECT FROM bluesky_profiles WHERE did='did:plc:blocked' AND display_name='After')").Scan(&visible); err != nil || visible {
		t.Fatalf("blocked pair leaked: %v", err)
	}
}
func testIndexedProfile(t *testing.T, scenario string) {
	runIndexedProfile(t, testdb.WithMigratedSchema(t), "did:plc:alice", scenario)
}
func runIndexedProfile(t *testing.T, pool *pgxpool.Pool, owner syntax.DID, scenario string) {
	tapFirst, links := scenario == "tap", scenario == "links"
	lost := scenario == "upgrade" || scenario == "expired" || scenario == "competing" || scenario == "lost" || scenario == "superseded" || scenario == "reactivate" || scenario == "blockedPair"
	now := time.Date(2026, 9, 24, 0, 40, 0, 0, time.UTC)
	if scenario == "blockedPair" {
		now = now.Add(-time.Minute)
	}
	seedCommandOwners(t, pool, now, owner)
	bskyURI := syntax.ATURI("at://" + owner.String() + "/app.bsky.actor.profile/self")
	craftskyURI := syntax.ATURI("at://" + owner.String() + "/social.craftsky.actor.profile/self")
	pds := &endpointCommandPDS{
		owner: owner, head: initialIndexHead, loseResponse: lost,
		records: map[syntax.ATURI]endpointCommandRecord{
			bskyURI:     {cid: "bafy-old-bsky", value: map[string]any{"$type": "app.bsky.actor.profile", "displayName": "Before"}},
			craftskyURI: {cid: "bafy-old-craftsky", value: map[string]any{"$type": "social.craftsky.actor.profile", "crafts": []string{"sewing"}}},
		},
	}
	fencer, err := ownerlifecycle.NewFencer(pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	lifecycles, err := ownerlifecycle.NewStore(pool, fencer, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	seedMember(t, pool, owner.String())
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	dispatcher := index.NewTransactionalDispatcher()
	dispatcher.Register("app.bsky.actor.link", index.NewBlueskyProfileLink())
	dispatcher.Register("app.bsky.actor.profile", index.NewBlueskyProfile(pool))
	dispatcher.Register("social.craftsky.actor.profile", index.NewTransactionalCraftskyProfile(pool, nilLogger(), notifications.NoopActorDeletion{}))
	interrupt := false
	project := func(ctx context.Context, tx pgx.Tx, source ingestion.SourceRecord) (tap.Outcome, error) {
		if source.DID == "did:plc:blocked" && source.Collection == "social.craftsky.actor.profile" {
			return tap.Blocked(tap.ReasonOwnerDeparted, tap.Dependency{Kind: "member_did", Key: source.DID.String()}), nil
		}
		if interrupt && source.Collection == "app.bsky.actor.profile" {
			return tap.Retryable(tap.ReasonProjectionFailure), context.DeadlineExceeded
		}
		return dispatcher.Project(ctx, tx, source)
	}
	commandStore, err := pdscommands.NewStore(pdscommands.StoreConfig{
		Index: ingestion.NewWriteIndex(store, project), Lifecycles: lifecycles, Pool: pool, Now: func() time.Time { return now }, NewUUID: uuid.New,
	})
	if err != nil {
		t.Fatal(err)
	}
	client := &indexingPDS{endpointCommandPDS: pds}
	if tapFirst || links {
		service, err := ingestion.NewService(ingestion.ServiceConfig{Store: store, Lifecycles: lifecycles, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
		if err != nil {
			t.Fatal(err)
		}
		client.beforeReturn = func() {
			ctx, cancel := context.WithTimeout(t.Context(), 3*time.Second)
			defer cancel()
			earlyURI := bskyURI
			if links {
				if pds.applyCalls == 1 {
					return
				}
				if pds.applyCalls == 2 {
					earlyURI = "at://did:plc:alice/app.bsky.actor.link/3m5abc2345672"
				}
			}
			rev := syntax.TID("3aaaaaaaaaaa" + string(rune('3'+pds.applyCalls)))
			record := pds.records[earlyURI]
			raw, err := json.Marshal(record.value)
			if err != nil {
				t.Fatal(err)
			}
			if _, err = service.IngestRecord(ctx, tap.Event{ID: uint64(25 + pds.applyCalls), Live: true, URI: earlyURI, DID: owner, Collection: earlyURI.Collection(), Rkey: earlyURI.RecordKey(), Action: "update", CID: record.cid, Rev: rev, Record: raw}); err != nil {
				t.Fatal(err)
			}
			claims, err := store.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "early", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1})
			if err != nil || len(claims) != 0 {
				t.Fatalf("early half available for projection: %d %v", len(claims), err)
			}
			if links {
				previous := "Original"
				if pds.applyCalls == 3 {
					previous = "Replacement"
				}
				row, err := api.NewProfileStore(pool).Read(ctx, owner.String(), "did:plc:bob")
				if err != nil || row == nil || row.DisplayName == nil || *row.DisplayName != previous || len(row.Links) != 1 || row.Links[0].Title != previous {
					t.Fatalf("partial profile after first delivery of %s: %+v %v", earlyURI.Collection(), row, err)
				}
				return
			}
			// A worker with a pre-existing lease must respect the group at publication.
			legacy, err := ingestion.NewStore(pool, func() time.Time { return now })
			if err != nil {
				t.Fatal(err)
			}
			claims, err = legacy.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "repair", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1})
			if err != nil || len(claims) != 1 {
				t.Fatalf("fixture lease: %v %v", claims, err)
			}
			if err = store.Project(ctx, claims[0], dispatcher.Project); !errors.Is(err, ingestion.ErrProjectionLeaseLost) {
				t.Fatalf("held half published by leased worker: %v", err)
			}
			now = now.Add(2 * time.Minute)

		}
	}
	commands, err := pdscommands.NewCompoundCommandService(pdscommands.CompoundCommandServiceConfig{
		Store: commandStore, Lifecycles: lifecycles,
		NewBoundary: func(context.Context, syntax.DID, string) (auth.ActiveEffectPDSBoundary, error) {
			// Model the dispatch persisted before loss of the request's owner fence.
			// A real concurrent consumer waits for that fence to be released.
			if tapFirst || links {
				return endpointCommandBoundary{client: client}, nil
			}
			return endpointCommandBoundary{client: client, lifecycle: lifecycles}, nil
		},
		Now: func() time.Time { return now }, Sleep: func(time.Duration) {},
	})
	if err != nil {
		t.Fatal(err)
	}
	handler := api.PutMeProfileHandler(
		&fakeStore{}, fakeResolver{handleFor: "alice.example"}, nil,
		api.DefaultMediaLimits(), nilLogger(), commands,
	)
	key := "018f4d5c-7a61-7d40-a1a2-0123456789ac"
	profileBody := `{"displayName":"After","crafts":["quilting"]}`
	request := func() *http.Request {
		req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(profileBody))
		req.Header.Set("Idempotency-Key", key)
		requestCtx := middleware.WithDID(req.Context(), owner)
		requestCtx = middleware.WithOwnerGeneration(requestCtx, 1)
		requestCtx = middleware.WithOAuthSessionID(requestCtx, "session-alice")
		return req.WithContext(requestCtx)
	}

	if links {
		const linkURI syntax.ATURI = "at://did:plc:alice/app.bsky.actor.link/3m5abc2345672"
		save := func(title string, want int) {
			t.Helper()
			key = uuid.NewString()
			body, err := json.Marshal(map[string]any{"displayName": title, "crafts": []string{"quilting"}, "links": []api.ProfileLinkInput{{Rkey: linkURI.RecordKey(), CID: pds.records[linkURI].cid, Title: title, URL: "https://example.com/", CreatedAt: "2026-09-01T12:00:00Z"}}})
			if err != nil {
				t.Fatal(err)
			}
			profileBody = string(body)
			w := httptest.NewRecorder()
			handler.ServeHTTP(w, request())
			if w.Code != want {
				t.Fatalf("save %s: %d %s", title, w.Code, w.Body)
			}
		}
		read := func(reader *api.ProfileStore, want string) {
			t.Helper()
			row, err := reader.Read(t.Context(), owner.String(), "did:plc:bob")
			if err != nil {
				t.Fatal(err)
			}
			if row.DisplayName == nil || *row.DisplayName != want || len(row.Links) != 1 || row.Links[0].Title != want || len(row.EditableLinks) != 0 {
				t.Fatalf("expected complete %s pair, got name %v links %+v", want, row.DisplayName, row.Links)
			}
		}
		save("Original", 200)
		read(api.NewProfileStore(pool), "Original")
		tracer := &profileReadInterleave{save: func() { save("Replacement", 200) }}
		read(api.NewProfileStore(newFeedQueryCapturePool(t, pool, tracer)), "Original")
		if tracer.save != nil {
			t.Fatal("replacement did not run during read")
		}
		read(api.NewProfileStore(pool), "Replacement")
		guestTracer := &profileReadInterleave{save: func() { save("Latest", 200) }}
		guestPool := newFeedQueryCapturePool(t, pool, guestTracer)
		guest := api.NewPublicPageStore(guestPool, api.NewPostStore(guestPool), fakeResolver{handleFor: "alice.example"}, publicAccountTypeStub{})
		public, err := guest.PublicProfile(t.Context(), owner)
		if err != nil || guestTracer.save != nil || public.DisplayName == nil || *public.DisplayName != "Replacement" || len(public.Links) != 1 || public.Links[0].Title != "Replacement" {
			t.Fatalf("inconsistent guest read %+v %v", public, err)
		}
		read(api.NewProfileStore(pool), "Latest")
		// Fail between link and profile projection. The remote result is
		// durable, and the reader must still see the last complete pair.
		client.beforeReturn = nil
		interrupt = true
		save("Recovered", 202)
		read(api.NewProfileStore(pool), "Latest")
		interrupt = false
		now = now.Add(time.Minute)
		restarted, err := ingestion.NewStore(pool, func() time.Time { return now })
		if err != nil {
			t.Fatal(err)
		}
		ingestion.NewWriteIndex(restarted, project)
		worker, err := ingestion.NewProjectionWorker(ingestion.ProjectionWorkerConfig{Store: restarted, Projector: project, WorkerID: "profile-restart", PollInterval: time.Second, LeaseDuration: time.Minute, BatchSize: 10, BackoffMin: time.Second, BackoffMax: time.Minute})
		if err != nil {
			t.Fatal(err)
		}
		if _, err := worker.RunOnce(t.Context()); err != nil {
			t.Fatal(err)
		}
		read(api.NewProfileStore(pool), "Recovered")
		replay := httptest.NewRecorder()
		handler.ServeHTTP(replay, request())
		if replay.Code != 200 || pds.applyCalls != 4 {
			t.Fatalf("replay status=%d writes=%d", replay.Code, pds.applyCalls)
		}
		client.reject = true
		save("Rejected", 409)
		read(api.NewProfileStore(pool), "Recovered")
		return
	}
	first := httptest.NewRecorder()
	handler.ServeHTTP(first, request())
	if lost {
		if first.Code != 202 {
			t.Fatalf("lost profile response %d", first.Code)
		}
		if scenario == "upgrade" {
			// Remove the new columns from a populated dispatch and replay the real upgrade.
			if err := testdb.ApplyMigrations(t.Context(), pool, "000156_shared_index_tables.down.sql", "000155_pds_write_indexing.down.sql", "000155_pds_write_indexing.up.sql", "000156_shared_index_tables.up.sql"); err != nil {
				t.Fatal(err)
			}
			for range 2 {
				if err := ingestion.BackfillPlannedCIDs(t.Context(), pool); err != nil {
					t.Fatal(err)
				}
			}
		}
		// No request replay is needed for complete live evidence to become visible.
		restarted, err := ingestion.NewStore(pool, func() time.Time { return now })
		if err != nil {
			t.Fatal(err)
		}
		ingestion.NewWriteIndex(restarted, project)
		intake, err := ingestion.NewService(ingestion.ServiceConfig{Store: restarted, Lifecycles: lifecycles, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
		if err != nil {
			t.Fatal(err)
		}
		worker, err := ingestion.NewProjectionWorker(ingestion.ProjectionWorkerConfig{Store: restarted, Projector: project, WorkerID: "lost", PollInterval: time.Second, LeaseDuration: time.Minute, BatchSize: 10, BackoffMin: time.Second, BackoffMax: time.Minute})
		if err != nil {
			t.Fatal(err)
		}
		for n, uri := range []syntax.ATURI{bskyURI, craftskyURI} {
			r := pds.records[uri]
			raw, err := json.Marshal(r.value)
			if err != nil {
				t.Fatal(err)
			}
			rev := syntax.TID("3aaaaaaaaaaa4")
			if scenario == "superseded" && n == 1 {
				raw = []byte(`{"$type":"social.craftsky.actor.profile","crafts":["knitting"]}`)
				rev = "3aaaaaaaaaaa5"
				r.cid, err = recordjson.RecordCID(raw)
				if err != nil {
					t.Fatal(err)
				}
			}
			if _, err := intake.IngestRecord(t.Context(), tap.Event{ID: uint64(n + 1), Live: true, URI: uri, DID: owner, Collection: uri.Collection(), Rkey: "self", Rev: rev, Action: "update", CID: r.cid, Record: raw}); err != nil {
				t.Fatal(err)
			}
			if scenario == "upgrade" {
				var matches int
				if err := pool.QueryRow(t.Context(), "SELECT count(*) FROM pds_live_observations").Scan(&matches); err != nil || matches != n+1 {
					t.Fatalf("observations=%d err=%v", matches, err)
				}
			}
			if scenario == "expired" && n == 1 {
				tag, err := pool.Exec(t.Context(), `UPDATE index_projection_jobs SET state='processing',attempts=attempts+1,lease_owner='abandoned',lease_token=$1,lease_expires_at=$2 WHERE state='pending'`, uuid.New(), now.Add(time.Minute))
				if err != nil || tag.RowsAffected() != 2 {
					t.Fatalf("abandoned leases %d %v", tag.RowsAffected(), err)
				}
				if _, err := worker.RunOnce(t.Context()); err != nil {
					t.Fatal(err)
				}
				var held int
				if err := pool.QueryRow(t.Context(), "SELECT count(*) FROM index_projection_jobs WHERE lease_owner='abandoned'").Scan(&held); err != nil || held != 2 {
					t.Fatalf("live leases stolen: %d %v", held, err)
				}
				now = now.Add(time.Minute)
			}
			if scenario == "competing" {
				// Keep an independent accepted batch due on every poll.
				tag, err := pool.Exec(t.Context(), `UPDATE pds_command_steps SET applied_at=NULL,apply_after=$1 WHERE repo_did='did:plc:busy' AND accepted_at IS NOT NULL`, now)
				if err != nil || tag.RowsAffected() != 2 {
					t.Fatalf("missing competing work: %v", err)
				}
			}
			if _, err := worker.RunOnce(t.Context()); err != nil {
				t.Fatal(err)
			}
			var published, accepted bool
			if err := pool.QueryRow(t.Context(), `SELECT EXISTS(SELECT FROM bluesky_profiles WHERE did=$1 AND display_name='After'),EXISTS(SELECT FROM pds_commands WHERE owner_did=$1 AND state='accepted')`, owner).Scan(&published, &accepted); err != nil || published != (n == 1 && scenario != "blockedPair") || accepted {
				t.Fatalf("delivery %d published=%v accepted=%v err=%v", n, published, accepted, err)
			}
			if scenario == "reactivate" {
				for _, state := range []string{"departed", "active"} {
					if _, err := pool.Exec(t.Context(), "UPDATE owner_lifecycles SET state=$2,generation=generation+1 WHERE owner_did=$1", owner, state); err != nil {
						t.Fatal(err)
					}
				}
				if _, err := intake.IngestRecord(t.Context(), tap.Event{ID: 99, Live: true, URI: uri, DID: owner, Collection: uri.Collection(), Rkey: "self", Rev: "3aaaaaaaaaaa7", Action: "update", CID: r.cid, Record: raw}); err != nil {
					t.Fatal(err)
				}
				if _, err := worker.RunOnce(t.Context()); err != nil {
					t.Fatal(err)
				}
				if err := pool.QueryRow(t.Context(), "SELECT EXISTS(SELECT FROM bluesky_profiles WHERE did=$1 AND display_name='After')", owner).Scan(&published); err != nil || !published {
					t.Fatalf("old generation held current edit: %v", err)
				}
				return
			}
		}
		if scenario == "blockedPair" {
			var waiting int
			if err := pool.QueryRow(t.Context(), `SELECT count(*) FROM index_projection_jobs j JOIN index_source_records r ON r.uri=j.source_uri WHERE r.did=$1 AND j.state='pending' AND j.next_attempt_at>$2`, owner, now).Scan(&waiting); err != nil || waiting != 2 {
				t.Fatalf("deferred members=%d err=%v", waiting, err)
			}
			return
		}
		if scenario == "superseded" {
			row, err := api.NewProfileStore(pool).Read(t.Context(), owner.String(), "did:plc:bob")
			if err != nil || row == nil || len(row.Crafts) != 1 || row.Crafts[0] != "knitting" {
				t.Fatalf("superseding edit lost: %+v %v", row, err)
			}
			return
		}
		// A later standalone edit may restore the exact original bytes.
		original, err := json.Marshal(pds.records[craftskyURI].value)
		if err != nil {
			t.Fatal(err)
		}
		for i, raw := range [][]byte{[]byte(`{"$type":"social.craftsky.actor.profile","crafts":["knitting"]}`), original} {
			cid, err := recordjson.RecordCID(raw)
			if err != nil {
				t.Fatal(err)
			}
			rev := []syntax.TID{"3aaaaaaaaaaa5", "3aaaaaaaaaaa6"}[i]
			if _, err := intake.IngestRecord(t.Context(), tap.Event{ID: uint64(i + 3), Live: true, URI: craftskyURI, DID: owner, Collection: craftskyURI.Collection(), Rkey: "self", Rev: rev, Action: "update", CID: cid, Record: raw}); err != nil {
				t.Fatal(err)
			}
			if _, err := worker.RunOnce(t.Context()); err != nil {
				t.Fatal(err)
			}
			row, err := api.NewProfileStore(pool).Read(t.Context(), owner.String(), "did:plc:bob")
			want := []string{"knitting", "quilting"}[i]
			if err != nil || row == nil || len(row.Crafts) != 1 || row.Crafts[0] != want {
				t.Fatalf("revision %s expected %s: %+v %v", rev, want, row, err)
			}
		}
		first = httptest.NewRecorder()
		handler.ServeHTTP(first, request())
	}
	if first.Code != 200 || pds.applyCalls != 1 {
		t.Fatalf("profile %d %s calls=%d", first.Code, first.Body, pds.applyCalls)
	}
	if scenario == "busy" || scenario == "competing" {
		return
	}
	if scenario == "unchanged" || scenario == "mixed" || scenario == "mixedLost" {
		// Another client saved this exact desired record before Tap caught up.
		r := pds.records[bskyURI]
		r.value.(map[string]any)["displayName"] = "External"
		raw, err := json.Marshal(r.value)
		if err != nil {
			t.Fatal(err)
		}
		r.cid, err = recordjson.RecordCID(raw)
		if err != nil {
			t.Fatal(err)
		}
		pds.records[bskyURI] = r
		pds.head = r.cid
		profileBody = `{"displayName":"External","crafts":["quilting"]}`
		if scenario != "unchanged" {
			profileBody = `{"displayName":"External","crafts":["knitting"]}`
			pds.loseResponse = scenario == "mixedLost"
			key = uuid.NewString()
			mixed := httptest.NewRecorder()
			handler.ServeHTTP(mixed, request())
			if scenario == "mixedLost" {
				if mixed.Code != 202 {
					t.Fatalf("expected unknown outcome: %d", mixed.Code)
				}
				mixed = httptest.NewRecorder()
				handler.ServeHTTP(mixed, request())
			}
			row, err := api.NewProfileStore(pool).Read(t.Context(), owner.String(), "did:plc:bob")
			if err != nil || row == nil || row.DisplayName == nil || len(row.Crafts) != 1 {
				t.Fatalf("missing mixed profile %+v %v", row, err)
			}
			if *row.DisplayName != "External" || row.Crafts[0] != "knitting" || mixed.Code != 200 || pds.applyCalls != 2 || len(pds.lastWrites) != 1 {
				t.Fatalf("mixed status=%d name=%s crafts=%v writes=%d", mixed.Code, *row.DisplayName, row.Crafts, pds.applyCalls)
			}
			var steps int
			if err := pool.QueryRow(t.Context(), `SELECT count(*) FROM pds_command_steps WHERE selected_uri=$1`, bskyURI).Scan(&steps); err != nil || steps != 1 {
				t.Fatalf("unexpected dispatch steps %d %v", steps, err)
			}
			return
		}
		key = uuid.NewString()
		same := httptest.NewRecorder()
		handler.ServeHTTP(same, request())
		row, err := api.NewProfileStore(pool).Read(t.Context(), owner.String(), "did:plc:bob")
		if err != nil || row == nil || row.DisplayName == nil || *row.DisplayName != "External" || same.Code != 200 || pds.applyCalls != 1 {
			t.Fatalf("unchanged profile status=%d writes=%d row=%+v err=%v", same.Code, pds.applyCalls, row, err)
		}
	}
	var applied int
	if err = pool.QueryRow(t.Context(), "SELECT count(*) FROM pds_command_steps WHERE applied_at IS NOT NULL AND apply_after IS NULL").Scan(&applied); err != nil || applied != 2 {
		t.Fatalf("applied %d of two profile records: %v", applied, err)
	}
	if tapFirst {
		var observed int
		if err := pool.QueryRow(t.Context(), "SELECT count(*) FROM pds_command_steps WHERE observed_live_at IS NOT NULL").Scan(&observed); err != nil || observed != 1 {
			t.Fatalf("Tap-first observations %d %v", observed, err)
		}
	}
}

func TestPDSWriteIndexingMultipleDeletes(t *testing.T) { testIndexedSet(t, "multiple") }
func TestPDSWriteIndexingExistingBlock(t *testing.T)   { testIndexedSet(t, "block") }
func TestPDSWriteIndexingAbsentLike(t *testing.T)      { testIndexedSet(t, "like") }
func testIndexedSet(t *testing.T, scenario string) {
	pool := testdb.WithMigratedSchema(t)
	now := time.Date(2026, 9, 24, 2, 0, 0, 0, time.UTC)
	owner := syntax.DID("did:plc:alice")
	target := syntax.DID("did:plc:bob")
	seedCommandOwners(t, pool, now, owner, target)
	matchingRecord := func(createdAt time.Time) map[string]any {
		return map[string]any{
			"$type": "app.bsky.graph.follow", "subject": target.String(), "createdAt": createdAt.Format(time.RFC3339),
		}
	}
	pds := &endpointCommandPDS{owner: owner, head: initialIndexHead, records: map[syntax.ATURI]endpointCommandRecord{
		"at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa2": {cid: "bafy-follow-one", value: matchingRecord(now)},
		"at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa3": {cid: "bafy-follow-two", value: matchingRecord(now.Add(time.Second))},
		"at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa4": {cid: "bafy-follow-other", value: map[string]any{"$type": "app.bsky.graph.follow", "subject": "did:plc:carol", "createdAt": now.Format(time.RFC3339)}},
	}}
	fencer, err := ownerlifecycle.NewFencer(pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	lifecycles, err := ownerlifecycle.NewStore(pool, fencer, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	seedMember(t, pool, owner.String())
	seedMember(t, pool, target.String())
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	dispatcher := index.NewTransactionalDispatcher()
	dispatcher.Register("app.bsky.graph.follow", index.NewBlueskyFollow(pool))
	commandStore, err := pdscommands.NewStore(pdscommands.StoreConfig{
		Index: ingestion.NewWriteIndex(store, dispatcher.Project), Lifecycles: lifecycles, Pool: pool, Now: func() time.Time { return now }, NewUUID: uuid.New,
	})
	if err != nil {
		t.Fatal(err)
	}
	client := &indexingPDS{endpointCommandPDS: pds}
	commands, err := pdscommands.NewSetCommandService(pdscommands.SetCommandServiceConfig{
		Store: commandStore, Lifecycles: lifecycles,
		NewBoundary: func(context.Context, syntax.DID, string) (auth.ActiveEffectPDSBoundary, error) {
			return endpointCommandBoundary{client: client, lifecycle: lifecycles}, nil
		},
		Now: func() time.Time { return now }, Sleep: func(time.Duration) {},
	})
	if err != nil {
		t.Fatal(err)
	}

	if scenario == "like" {
		dispatcher.Register("social.craftsky.feed.like", index.NewCraftskyLike(pool, nilLogger(), notifications.NewService()))
		const uri syntax.ATURI = "at://did:plc:alice/social.craftsky.feed.like/3aaaaaaaaaaa2"
		const subject = "at://did:plc:bob/social.craftsky.feed.post/post1"
		const subjectCID = "bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq"
		if _, err := pool.Exec(t.Context(), `INSERT INTO craftsky_posts(uri,did,rkey,cid,text,record,created_at) VALUES($1,$2,'post1',$3,'subject','{}',$4)`, subject, target, subjectCID, now); err != nil {
			t.Fatal(err)
		}
		lookup := &fakePostStore{target: &api.PostTargetRef{URI: subject, CID: subjectCID}}
		installation := uuid.New()
		if _, err := pool.Exec(t.Context(), `INSERT INTO push_installations(id,device_id,platform,fcm_token) VALUES($1,'history-test','ios','test-token')`, installation); err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(t.Context(), `INSERT INTO push_account_subscriptions(id,installation_id,account_did,routing_id) VALUES($1,$2,$3,$4)`, uuid.New(), installation, target, uuid.New()); err != nil {
			t.Fatal(err)
		}
		body := map[string]any{"$type": uri.Collection().String(), "createdAt": time.Now().UTC().Format(time.RFC3339), "subject": map[string]any{"uri": subject, "cid": subjectCID}}
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		cid, err := recordjson.RecordCID(raw)
		if err != nil {
			t.Fatal(err)
		}
		pds.records[uri] = endpointCommandRecord{cid: cid, value: body}
		intake, err := ingestion.NewService(ingestion.ServiceConfig{Store: store, Lifecycles: lifecycles, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
		if err != nil {
			t.Fatal(err)
		}
		for _, active := range []bool{true, false} {
			handler := api.CommandLikePostHandler(lookup, commands, nilLogger())
			method, status := http.MethodPost, http.StatusOK
			if !active {
				delete(pds.records, uri)
				pds.head = nextIndexHead
				client.revision = "3aaaaaaaaaaa7"
				handler = api.CommandUnlikePostHandler(lookup, commands, nilLogger())
				method, status = http.MethodDelete, http.StatusNoContent
			}
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, commandPostRequest(method, uuid.NewString()))
			var got, steps bool
			if err := pool.QueryRow(t.Context(), `SELECT EXISTS(SELECT FROM pds_set_aggregates WHERE kind='like' AND actor_did=$1 AND scope_key=$2),EXISTS(SELECT FROM pds_command_steps)`, owner, subject).Scan(&got, &steps); err != nil || got != active || response.Code != status || steps || pds.applyCalls != 0 {
				t.Fatalf("%s status=%d body=%s active=%v steps=%v writes=%d err=%v", method, response.Code, response.Body, got, steps, pds.applyCalls, err)
			}
			if active {
				for pass := 0; pass < 3; pass++ {
					if pass > 0 {
						if _, err := intake.IngestRecord(t.Context(), tap.Event{ID: uint64(pass), Live: true, URI: uri, DID: owner, Collection: uri.Collection(), Rkey: uri.RecordKey(), Action: "create", Rev: "3aaaaaaaaaaa6", CID: cid, Record: raw}); err != nil {
							t.Fatal(err)
						}
						claims, err := store.ClaimProjectionJobs(t.Context(), ingestion.ProjectionClaimRequest{Worker: "notifications", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 5})
						if err != nil {
							t.Fatal(err)
						}
						for _, claim := range claims {
							if err := store.Project(t.Context(), claim, dispatcher.Project); err != nil {
								t.Fatal(err)
							}
						}
					}
					var count, pushes int
					if err := pool.QueryRow(t.Context(), `SELECT count(DISTINCT n.id),count(d.id) FILTER(WHERE d.status='pending') FROM notification_events n LEFT JOIN push_deliveries d ON d.notification_id=n.id WHERE n.source_uri=$1`, uri).Scan(&count, &pushes); err != nil || count != min(pass, 1) || pushes != count {
						t.Fatalf("live deliveries=%d alerts=%d pushes=%d err=%v", pass, count, pushes, err)
					}

				}
			}

		}
		return
	}
	if scenario == "block" {
		dispatcher.Register("app.bsky.graph.block", index.NewBlueskyBlock(pool))
		const uri syntax.ATURI = "at://did:plc:alice/app.bsky.graph.block/3aaaaaaaaaaa2"
		body := matchingRecord(now)
		body["$type"] = "app.bsky.graph.block"
		raw, _ := json.Marshal(body)
		cid, err := recordjson.RecordCID(raw)
		if err != nil {
			t.Fatal(err)
		}
		pds.records[uri] = endpointCommandRecord{cid: cid, value: body}
		pds.head = cid
		lookup := commandBlockStore{current: map[syntax.DID]bool{target: true}}
		resolver := fakeResolver{didFor: target}
		handler := api.CommandBlockProfileHandler(lookup, resolver, commands, nilLogger())
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, commandBlockRequest(http.MethodPost, uuid.NewString()))
		var active, steps bool
		if err := pool.QueryRow(t.Context(), `SELECT EXISTS(SELECT FROM pds_set_aggregates WHERE kind='block' AND actor_did=$1 AND scope_key=$2),EXISTS(SELECT FROM pds_command_steps)`, owner, target).Scan(&active, &steps); err != nil || response.Code != 200 || !active || steps || pds.applyCalls != 0 {
			t.Fatalf("existing block status=%d active=%v steps=%v writes=%d error=%v %s", response.Code, active, steps, pds.applyCalls, err, response.Body.String())
		}
		delete(pds.records, uri)
		pds.head = nextIndexHead
		client.revision = "3aaaaaaaaaaa7"
		// Tap persisted the deletion but its projection worker has not run.
		intake, err := ingestion.NewService(ingestion.ServiceConfig{Store: store, Lifecycles: lifecycles, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
		if err != nil {
			t.Fatal(err)
		}
		if _, err := intake.IngestRecord(t.Context(), tap.Event{ID: 75, URI: uri, DID: owner, Collection: uri.Collection(), Rkey: uri.RecordKey(), Action: "delete", Live: true, Rev: client.revision}); err != nil {
			t.Fatal(err)
		}
		response = httptest.NewRecorder()
		api.CommandUnblockProfileHandler(lookup, resolver, commands, nil, nilLogger()).ServeHTTP(response, commandBlockRequest(http.MethodDelete, uuid.NewString()))
		if err := pool.QueryRow(t.Context(), `SELECT EXISTS(SELECT FROM pds_set_aggregates WHERE kind='block' AND actor_did=$1 AND scope_key=$2),EXISTS(SELECT FROM pds_command_steps)`, owner, target).Scan(&active, &steps); err != nil || response.Code != http.StatusNoContent || active || steps || pds.applyCalls != 0 {
			t.Fatalf("absent block status=%d active=%v steps=%v writes=%d error=%v %s", response.Code, active, steps, pds.applyCalls, err, response.Body.String())
		}

		return
	}
	followerCount := 2
	handler := api.CommandUnfollowProfileHandler(
		&fakeFollowProfileStore{row: &api.ProfileRow{
			DID: target.String(), Crafts: []string{}, CreatedAt: now, IsCraftskyProfile: true,
			ViewerIsFollowing: true, FollowerCount: &followerCount,
		}},
		fakeResolver{didFor: target, handleFor: "bob.example"},
		commands,
		nilLogger(),
	)

	response := httptest.NewRecorder()
	handler.ServeHTTP(response, commandFollowRequest(http.MethodDelete, "018f4d5c-7a61-7d40-a1a2-0123456789ac"))
	if response.Code != http.StatusOK || pds.applyCalls != 1 || len(pds.lastWrites) != 2 {
		t.Fatalf("status=%d body=%q applyCalls=%d writes=%+v", response.Code, response.Body.String(), pds.applyCalls, pds.lastWrites)
	}
	var applied int
	if err := pool.QueryRow(t.Context(), `SELECT count(*) FROM pds_command_steps s JOIN index_source_records r ON r.uri=s.selected_uri
 WHERE s.applied_at IS NOT NULL AND r.action='delete' AND r.cid IS NULL AND r.delivery_event_id IS NULL`).Scan(&applied); err != nil || applied != 2 {
		t.Fatalf("applied %d deletes %v", applied, err)
	}
	now = now.Add(time.Hour)
	calls := 0
	for range 2 {
		if err := store.VerifyNextWrite(t.Context(), func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
			calls++
			second, err := ingestion.NewStore(pool, func() time.Time { return now })
			if err != nil {
				t.Fatal(err)
			}
			if err := second.VerifyNextWrite(t.Context(), func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error) {
				t.Fatal("second worker started a concurrent check for the same owner")
				return "", "", nil
			}); err != nil {
				t.Fatal(err)
			}

			return "3aaaaaaaaaaa5", "bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq", nil
		}); err != nil {
			t.Fatal(err)
		}
	}
	var repairs int
	if err := pool.QueryRow(t.Context(), "SELECT count(*) FROM index_repository_jobs WHERE did=$1 AND job_kind='pds_reconcile' AND state='pending'", owner).Scan(&repairs); err != nil || repairs != 1 || calls != 1 {
		t.Fatalf("same-owner checks=%d repairs=%d error=%v", calls, repairs, err)
	}
	t.Run("restart retains tombstones and permits a newer recreation", func(t *testing.T) {
		restart, err := ingestion.NewStore(pool, func() time.Time { return now })
		if err != nil {
			t.Fatal(err)
		}
		ingestion.NewWriteIndex(restart, dispatcher.Project)
		service, err := ingestion.NewService(ingestion.ServiceConfig{Store: restart, Lifecycles: lifecycles, ProfileParticipant: func(context.Context, pgx.Tx, ownerlifecycle.Lifecycle, ownerlifecycle.Lifecycle) error { return nil }})
		if err != nil {
			t.Fatal(err)
		}
		raw, err := json.Marshal(matchingRecord(now))
		if err != nil {
			t.Fatal(err)
		}
		cid, err := recordjson.RecordCID(raw)
		if err != nil {
			t.Fatal(err)
		}
		const uri syntax.ATURI = "at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa2"
		for _, tc := range []struct {
			id   uint64
			rev  syntax.TID
			want int
		}{
			{99, "3aaaaaaaaaaa3", 0}, {4, "3aaaaaaaaaaa5", 1}, {100, "3aaaaaaaaaaa3", 1}, {6, "3aaaaaaaaaaa5", 1},
		} {
			event := tap.Event{ID: tc.id, Rev: tc.rev, Live: true, Action: "create", URI: uri, DID: owner, Rkey: uri.RecordKey(), Collection: uri.Collection(), Record: raw, CID: cid}
			if _, err := service.IngestRecord(t.Context(), event); err != nil {
				t.Fatal(err)
			}
			jobs, err := restart.ClaimProjectionJobs(t.Context(), ingestion.ProjectionClaimRequest{Worker: "restart", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 10})
			if err != nil {
				t.Fatal(err)
			}
			if (tc.id == 4 && len(jobs) != 1) || (tc.id != 4 && len(jobs) != 0) {
				t.Fatalf("delivery %d created %d jobs", tc.id, len(jobs))
			}
			for _, job := range jobs {
				if err := restart.Project(t.Context(), job, dispatcher.Project); err != nil {
					t.Fatal(err)
				}
			}
			var visible int
			if err := pool.QueryRow(t.Context(), "SELECT count(*) FROM pds_set_aggregates WHERE representative_source_uri=$1", uri).Scan(&visible); err != nil || visible != tc.want {
				t.Fatalf("delivery %d visible=%d err=%v", tc.id, visible, err)
			}
		}
	})

}

func TestPDSWriteIndexingDeleteFallback(t *testing.T) { testDelete(t, false, false) }
func TestPDSWriteIndexingAlreadyDeleted(t *testing.T) {
	t.Run("post", func(t *testing.T) { testDelete(t, true, false) })
	t.Run("business profile", func(t *testing.T) { testDelete(t, true, true) })
}
func testDelete(t *testing.T, absent, business bool) {
	pool := testdb.WithMigratedSchema(t)
	now := time.Date(2026, 9, 24, 0, 45, 0, 0, time.UTC)
	owner := syntax.DID("did:plc:alice")
	seedCommandOwners(t, pool, now, owner)
	uri := syntax.ATURI("at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaaaaa7")
	path := "/v1/posts/did:plc:alice/3aaaaaaaaaaa7"
	exists := "SELECT EXISTS(SELECT FROM craftsky_posts WHERE uri=$1)"
	if business {
		uri = "at://did:plc:alice/social.craftsky.business.profile/self"
		path = "/v1/profiles/me/business"
		exists = "SELECT EXISTS(SELECT FROM craftsky_business_profiles WHERE uri=$1)"
	}
	pds := &endpointCommandPDS{
		owner: owner, head: initialIndexHead, loseResponse: false,
		records: map[syntax.ATURI]endpointCommandRecord{
			uri: {cid: postDeleteTestCID, value: map[string]any{"$type": "social.craftsky.feed.post", "text": "delete me"}},
		},
	}
	fencer, err := ownerlifecycle.NewFencer(pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	lifecycles, err := ownerlifecycle.NewStore(pool, fencer, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	seedMember(t, pool, owner.String())
	store, err := ingestion.NewStore(pool, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	dispatcher := index.NewTransactionalDispatcher()
	dispatcher.Register("social.craftsky.feed.post", index.NewCraftskyPost(pool, nilLogger()))
	dispatcher.Register("social.craftsky.business.profile", index.NewCraftskyBusinessProfile())
	commandStore, err := pdscommands.NewStore(pdscommands.StoreConfig{Index: ingestion.NewWriteIndex(store, dispatcher.Project), Lifecycles: lifecycles, Pool: pool, Now: func() time.Time { return now }, NewUUID: uuid.New})
	if err != nil {
		t.Fatal(err)
	}
	client := &indexingPDS{endpointCommandPDS: pds}
	commands, err := pdscommands.NewAddressedCommandService(pdscommands.AddressedCommandServiceConfig{
		Store: commandStore, Lifecycles: lifecycles,
		NewBoundary: func(context.Context, syntax.DID, string) (auth.ActiveEffectPDSBoundary, error) {
			return endpointCommandBoundary{client: &fallbackDeletePDS{client}, lifecycle: lifecycles}, nil
		},
		Now: func() time.Time { return now }, Sleep: func(time.Duration) {},
	})
	if err != nil {
		t.Fatal(err)
	}
	var handler http.Handler = api.CommandDeletePostHandler(commands, nilLogger())
	if business {
		handler = api.DeleteBusinessProfileHandler(nil, api.BusinessProfileHandlerOptions{DeleteCommands: commands})
	}
	key := "018f4d5c-7a61-7d40-a1a2-0123456789ae"
	request := func() *http.Request {
		req := httptest.NewRequest(http.MethodDelete, path, nil)
		req.SetPathValue("did", owner.String())
		req.SetPathValue("rkey", "3aaaaaaaaaaa7")
		req.Header.Set("Idempotency-Key", key)
		req.Header.Set("If-Match", postDeleteTestCID)
		requestCtx := middleware.WithDID(req.Context(), owner)
		requestCtx = middleware.WithOwnerGeneration(requestCtx, 1)
		requestCtx = middleware.WithOAuthSessionID(requestCtx, "session-alice")
		return req.WithContext(requestCtx)
	}

	if absent {
		delete(pds.records, uri)
		if business {
			if _, err := pool.Exec(t.Context(), `INSERT INTO craftsky_business_profiles(owner_did,uri,cid,raw_record,source_revision) VALUES($1,$2,$3,'{}','3aaaaaaaaaaa2')`, owner, uri, postDeleteTestCID); err != nil {
				t.Fatal(err)
			}
		} else if _, err := pool.Exec(t.Context(), `INSERT INTO craftsky_posts(uri,did,rkey,cid,text,record,created_at) VALUES($1,$2,$3,$4,'old','{}',$5)`, uri, owner, uri.RecordKey(), postDeleteTestCID, now); err != nil {
			t.Fatal(err)
		}
		heads := 0
		client.onHead = func() {
			heads++
			if heads == 2 {
				client.revision = "3aaaaaaaaaaa7"
			}
		}
		moving := httptest.NewRecorder()
		handler.ServeHTTP(moving, request())
		var retained bool
		if err := pool.QueryRow(t.Context(), exists, uri).Scan(&retained); err != nil || !retained || moving.Code == 204 {
			t.Fatalf("moving head deleted local state: %v %d %v", retained, moving.Code, err)
		}
		client.onHead = nil
		for range 2 {
			w := httptest.NewRecorder()
			handler.ServeHTTP(w, request())
			var visible, steps bool
			if err := pool.QueryRow(t.Context(), exists+`,EXISTS(SELECT FROM pds_command_steps)`, uri).Scan(&visible, &steps); err != nil || visible || steps || w.Code != 204 || pds.applyCalls != 0 {
				t.Fatalf("status=%d visible=%v steps=%v writes=%d err=%v", w.Code, visible, steps, pds.applyCalls, err)
			}
		}
		var id uuid.UUID
		if err := pool.QueryRow(t.Context(), "SELECT id FROM pds_commands WHERE operation_key=$1", key).Scan(&id); err != nil {
			t.Fatal(err)
		}
		for _, state := range []string{"departed", "active"} {
			if _, err := pool.Exec(t.Context(), "UPDATE owner_lifecycles SET state=$2,generation=generation+1 WHERE owner_did=$1", owner, state); err != nil {
				t.Fatal(err)
			}
			if result, err := commandStore.Result(t.Context(), id); !errors.Is(err, ownerlifecycle.ErrOwnerNotActive) {
				t.Fatalf("stale no-op replay after %s: state=%s err=%v", state, result.State, err)
			}
		}
		return
	}
	first := httptest.NewRecorder()
	handler.ServeHTTP(first, request())
	if first.Code != 204 || pds.applyCalls != 1 {
		t.Fatalf("fallback %d %s calls=%d", first.Code, first.Body, pds.applyCalls)
	}
	var applied bool
	if err := pool.QueryRow(t.Context(), `SELECT applied_at IS NOT NULL AND observed_revision IS NOT NULL AND accepted_revision IS NULL AND observed_live_at IS NULL FROM pds_command_steps WHERE selected_uri=$1`, uri).Scan(&applied); err != nil || !applied {
		t.Fatalf("fallback deletion missing %v", err)
	}
}

type fallbackDeletePDS struct{ *indexingPDS }

func (p *fallbackDeletePDS) ApplyWritesWithCommit(context.Context, syntax.DID, syntax.CID, []auth.RepositoryWrite) (auth.RepositoryWriteReceipt, error) {
	return auth.RepositoryWriteReceipt{}, auth.ErrApplyWritesUnsupported
}
func (p *fallbackDeletePDS) DeleteRecordWithRepositorySwap(ctx context.Context, did syntax.DID, collection syntax.NSID, key syntax.RecordKey, head, expected syntax.CID) error {
	err := p.ApplyWrites(ctx, did, head, []auth.RepositoryWrite{{Collection: collection, RKey: key, Action: "delete", ExpectedCID: expected}})
	if err == nil {
		p.head = nextIndexHead
	}
	return err
}

func TestPDSWriteIndexingOnboardingWaitsForActivation(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := t.Context()
	owner := syntax.DID("did:plc:alice")
	now := time.Now()
	clock := func() time.Time { return now }
	fencer, err := ownerlifecycle.NewFencer(pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	life, err := ownerlifecycle.NewStore(pool, fencer, clock)
	if err != nil {
		t.Fatal(err)
	}
	store, err := ingestion.NewStore(pool, clock)
	if err != nil {
		t.Fatal(err)
	}
	dispatcher := index.NewTransactionalDispatcher()
	dispatcher.Register("social.craftsky.actor.profile", index.NewTransactionalCraftskyProfile(pool, nilLogger(), notifications.NoopActorDeletion{}))
	commands, err := pdscommands.NewStore(pdscommands.StoreConfig{Lifecycles: life, Pool: pool, Now: clock, Index: ingestion.NewWriteIndex(store, dispatcher.Project)})
	if err != nil {
		t.Fatal(err)
	}
	service, err := pdscommands.NewOnboardingProfileService(commands, life)
	if err != nil {
		t.Fatal(err)
	}
	pds := &indexingPDS{endpointCommandPDS: &endpointCommandPDS{owner: owner, head: initialIndexHead, records: make(map[syntax.ATURI]endpointCommandRecord)}}
	worker, err := ingestion.NewProjectionWorker(ingestion.ProjectionWorkerConfig{Store: store, Projector: dispatcher.Project, WorkerID: "activation", PollInterval: time.Second, LeaseDuration: time.Minute, BatchSize: 1, BackoffMin: time.Second, BackoffMax: time.Minute})
	if err != nil {
		t.Fatal(err)
	}
	err = life.WithOnboardingAuth(ctx, owner, func(authCtx context.Context, authority ownerlifecycle.Lifecycle) error {
		_, err := service.PutProfile(authCtx, pds, owner, authority.Generation, map[string]any{"$type": "social.craftsky.actor.profile", "crafts": []string{}})
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err = worker.RunOnce(ctx); err != nil {
		t.Fatal(err)
	}
	var pending bool
	if err = pool.QueryRow(ctx, `SELECT accepted_revision IS NOT NULL AND applied_at IS NULL AND NOT EXISTS(SELECT 1 FROM craftsky_profiles WHERE did=$1) FROM pds_command_steps WHERE repo_did=$1`, owner).Scan(&pending); err != nil || !pending {
		t.Fatalf("missing receipt or premature activation %v", err)
	}
	err = life.WithOnboardingAuth(ctx, owner, func(authCtx context.Context, authority ownerlifecycle.Lifecycle) error {
		return life.ActivateOnboardingProfile(authCtx, authority, func(ctx context.Context, tx pgx.Tx, _, _ ownerlifecycle.Lifecycle) error {
			// The OAuth callback has projected this exact CID before activation.
			_, err := tx.Exec(ctx, `INSERT INTO craftsky_profiles(did,crafts,record_cid) VALUES($1,'{}',$2)`, owner, pds.records[pds.createdURI].cid)
			return err
		})
	})
	if err != nil {
		t.Fatal(err)
	}
	now = now.Add(time.Minute)
	if _, err = worker.RunOnce(ctx); err != nil {
		t.Fatal(err)
	}
	var applied bool
	if err = pool.QueryRow(ctx, `SELECT applied_at IS NOT NULL AND EXISTS(SELECT 1 FROM craftsky_profiles WHERE did=$1) FROM pds_command_steps WHERE repo_did=$1`, owner).Scan(&applied); err != nil || !applied || pds.applyCalls != 1 {
		t.Fatalf("missing activation projection %v", err)
	}
}

const imageA = "bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe"
const imageB = "bafkreidjq52a7nre4puzipwf3gwfkgnxftvbwnp3jppfogo7her2g3ai64"

func testHeldReplacement(t *testing.T, pool *pgxpool.Pool, store *ingestion.Store, service *ingestion.Service, pds *endpointCommandPDS, project ingestion.Projector, first *httptest.ResponseRecorder, clock *time.Time) {
	t.Helper()
	owner, ctx := pds.owner, t.Context()

	if first.Code != 202 {
		t.Fatalf("held publication %d %s", first.Code, first.Body)
	}
	uri := pds.createdURI
	*clock = time.Now().UTC().Add(time.Minute)
	path := "/v1/posts/" + owner.String() + "/" + uri.RecordKey().String()
	posts := api.NewPostStore(pool)
	resolver := fakeResolver{handleFor: "alice.example"}
	guest := api.NewPublicPageStore(pool, posts, resolver, publicAccountTypeStub{})
	check := func(visible bool) {
		t.Helper()
		for _, viewer := range []string{"did:plc:bob", owner.String()} {
			for _, route := range []struct {
				path string
				h    http.Handler
			}{
				{path, api.GetPostHandler(posts, resolver, nilLogger())},
				{"/v1/feed/timeline", api.ListTimelineHandler(posts, resolver, nilLogger())},
				{"/v1/search/posts?q=hello&sort=chronological", api.SearchPostsHandler(api.NewSearchStore(pool, nil), resolver, nilLogger())},
			} {
				req := authedReq(http.MethodGet, route.path, "", viewer)
				req.SetPathValue("did", owner.String())
				req.SetPathValue("rkey", uri.RecordKey().String())
				w := httptest.NewRecorder()
				route.h.ServeHTTP(w, req)
				want := 200
				if route.path == path && !visible {
					want = 404
				}
				hasB := strings.Contains(w.Body.String(), imageB)
				if w.Code != want || strings.Contains(w.Body.String(), imageA) || hasB != visible {
					t.Fatalf("%s %s visible=%v: %d %s", viewer, route.path, visible, w.Code, w.Body)
				}
			}
		}
		preview, err := guest.PublicPost(ctx, owner, uri.RecordKey())
		if !visible {
			if err == nil || preview != nil {
				t.Fatal("held preview was public")
			}
		} else {
			body, _ := json.Marshal(preview)
			if err != nil || !strings.Contains(string(body), imageB) || strings.Contains(string(body), imageA) {
				t.Fatalf("wrong public preview: %s %v", body, err)
			}
		}
	}
	check(false)
	raw, err := json.Marshal(pds.records[uri].value)
	if err != nil {
		t.Fatal(err)
	}
	a := tap.Event{ID: 70, Live: true, URI: uri, DID: owner, Collection: uri.Collection(), Rkey: uri.RecordKey(), Rev: "3aaaaaaaaaaa4", Action: "create", Record: raw, CID: pds.records[uri].cid}
	b := a
	b.ID, b.Rev, b.Action = 71, "3aaaaaaaaaaa5", "update"
	b.Record = []byte(strings.Replace(string(raw), imageA, imageB, 1))
	b.CID, err = recordjson.RecordCID(b.Record)
	if err != nil {
		t.Fatal(err)
	}
	apply := func() {
		t.Helper()
		jobs, err := store.ClaimProjectionJobs(ctx, ingestion.ProjectionClaimRequest{Worker: "scan", LeaseToken: uuid.New(), LeaseDuration: time.Minute, Limit: 1})
		if err != nil || len(jobs) != 1 {
			t.Fatalf("scan jobs %v %v", jobs, err)
		}
		if err := store.Project(ctx, jobs[0], project); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := service.IngestRecord(ctx, b); err != nil {
		t.Fatal(err)
	}
	apply()
	approve := func(blob string) {
		t.Helper()
		tag, err := pool.Exec(ctx, "UPDATE image_scan_results SET state='clear',completed_at=now(),updated_at=now() WHERE blob_cid=$1", blob)
		if err != nil || tag.RowsAffected() != 1 {
			t.Fatalf("scan result %v %v", tag, err)
		}
		if err := store.WakeDependency(ctx, tap.Dependency{Kind: "image_subject_uri", Key: uri.String()}); err != nil {
			t.Fatal(err)
		}
		apply()
	}
	approve(imageA)
	if _, err := service.IngestRecord(ctx, a); err != nil {
		t.Fatal(err)
	}
	check(false)
	approve(imageB)
	check(true)
	profile := tap.Event{ID: 72, URI: syntax.ATURI("at://" + owner.String() + "/app.bsky.actor.profile/self"), DID: owner, Collection: "app.bsky.actor.profile", Rkey: "self", Action: "update", Live: true, Rev: "3aaaaaaaaaaa6", Record: json.RawMessage(`{"$type":"app.bsky.actor.profile","labels":{"$type":"com.atproto.label.defs#selfLabels","values":[{"val":"!no-unauthenticated"}]}}`)}
	profile.CID, err = recordjson.RecordCID(profile.Record)
	if err != nil {
		t.Fatal(err)
	}
	if err := index.NewBlueskyProfile(pool).Handle(ctx, profile); err != nil {
		t.Fatal(err)
	}
	if _, err := guest.PublicPost(ctx, owner, uri.RecordKey()); !errors.Is(err, api.ErrPublicAuthenticationRequired) {
		t.Fatalf("opt-out failed: %v", err)
	}
}

func testProjectJourney(t *testing.T, pool *pgxpool.Pool, service *ingestion.Service, maker, follower *endpointCommandPDS, create http.Handler, now *time.Time) {
	t.Helper()
	original := maker.createdURI
	read := func(uri syntax.ATURI, viewer syntax.DID) api.PostResponse {
		t.Helper()
		w := httptest.NewRecorder()
		path := "/v1/posts/" + uri.Authority().String() + "/" + uri.RecordKey().String()
		api.GetPostHandler(api.NewPostStore(pool), fakeResolver{handleFor: "maker.example"}, nilLogger()).ServeHTTP(w, authedPostPathReq(http.MethodGet, path, "", viewer.String()))
		if w.Code != 200 {
			t.Fatalf("read %s: %d %s", uri, w.Code, w.Body)
		}
		return decodeResponseJSON[api.PostResponse](t, w)
	}
	publish := func(client *endpointCommandPDS, body string) {
		t.Helper()
		*now = now.Add(time.Second)
		req := httptest.NewRequest(http.MethodPost, "/v1/posts", strings.NewReader(body))
		req.Header.Set("Idempotency-Key", uuid.NewString())
		generation := int64(1)
		if client == follower {
			generation = 2
		}
		ctx := middleware.WithOAuthSessionID(middleware.WithOwnerGeneration(middleware.WithDID(req.Context(), client.owner), generation), "session-"+client.owner.String())
		w := httptest.NewRecorder()
		create.ServeHTTP(w, req.WithContext(ctx))
		if w.Code != 201 {
			t.Fatalf("publication %d %s", w.Code, w.Body)
		}
	}
	initial := read(original, maker.owner)
	if initial.Project == nil || initial.ReplyCount != 0 {
		t.Fatal("missing initial project")
	}
	ref := `{"uri":"` + original.String() + `","cid":"` + initial.CID + `"}`
	publish(follower, `{"text":"lovely","sponsored":false,"reply":{"root":`+ref+`,"parent":`+ref+`}}`)
	if reply := read(follower.createdURI, maker.owner); reply.Text != "lovely" || reply.Reply == nil {
		t.Fatal("reply missing before Tap")
	}
	if post := read(original, maker.owner); post.ReplyCount != 1 {
		t.Fatalf("immediate replies %d", post.ReplyCount)
	}
	publish(maker, `{"text":"project progress","sponsored":false,"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting"}},"projectUpdateSource":{"makeUri":"`+original.String()+`","previousUri":"`+original.String()+`"}}`)
	check := func() {
		t.Helper()
		root := read(original, follower.owner)
		update := read(maker.createdURI, follower.owner)
		if root.ReplyCount != 1 || !root.CreatedAt.Equal(initial.CreatedAt) || root.ProjectNavigation == nil || root.ProjectNavigation.LatestPost == nil || root.ProjectNavigation.LatestPost.URI != maker.createdURI || update.ProjectNavigation == nil || update.ProjectNavigation.PreviousPost == nil || update.ProjectNavigation.PreviousPost.URI != original {
			t.Fatalf("replies=%d root=%+v update=%+v", root.ReplyCount, root.ProjectNavigation, update.ProjectNavigation)
		}
	}
	check()
	for i, uri := range []syntax.ATURI{original, follower.createdURI, maker.createdURI} {
		var e tap.Event
		e.URI, e.DID, e.Rkey, e.Collection, e.Live, e.Action = uri, uri.Authority().DID(), uri.RecordKey(), uri.Collection(), true, "create"
		if err := pool.QueryRow(t.Context(), "SELECT accepted_revision,accepted_cid,record FROM pds_command_steps WHERE selected_uri=$1 AND observed_live_at IS NULL", uri).Scan(&e.Rev, &e.CID, &e.Record); err != nil {
			t.Fatal(err)
		}
		for j := range 2 {
			e.ID = uint64(10 + 2*i + j)
			if _, err := service.IngestRecord(t.Context(), e); err != nil {
				t.Fatal(err)
			}
		}
	}
	check()
}
