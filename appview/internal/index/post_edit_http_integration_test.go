package index_test

import (
	"bytes"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"reflect"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/atdata"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/ipfs/go-cid"
	"github.com/multiformats/go-multihash"
	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/pdseffects"
	"social.craftsky/appview/internal/recordjson"
)

// IT-001 / IT-004 / IT-007: production HTTP handlers, durable commands and
// source projection converge over a real socket with a conditional PDS fixture.
// Authentication context is supplied by the fixture; policy gates have their
// separate routed tests. This does not contact an external PDS.
func TestPostEditHTTPCommandAndProjectionConverge(t *testing.T) {
	for _, indexed := range []bool{false, true} {
		name := "beforeTap"
		if indexed {
			name = "alreadyIndexed"
		}
		t.Run(name, func(t *testing.T) { testPostEditHTTPCommandAndProjectionConverge(t, indexed, projectEditFixture{}) })
	}
}

type projectEditFixture struct {
	craft, initialDetails, changes, wantDetails string
}

// IT-003 exercises the grouped project fields at both write and indexed read boundaries.
func TestPostProjectDetailsEditHTTPAndProjection(t *testing.T) {
	for _, tc := range []projectEditFixture{
		{
			craft:          "knitting",
			initialDetails: `{"$type":"social.craftsky.project.knitting#details","techniques":[{"technique":"colourwork","subtypes":[{"subtype":"intarsia"},{"subtype":"stranded","future":true}]},{"technique":"cables"}]}`,
			changes:        `{"techniques":[{"existingIndex":0,"subtypes":[{"existingIndex":1}]},{"existingIndex":1}]}`,
			wantDetails:    `{"$type":"social.craftsky.project.knitting#details","techniques":[{"technique":"colourwork","subtypes":[{"subtype":"stranded","future":true}]},{"technique":"cables"}]}`,
		},
		{
			craft:          "embroidery",
			initialDetails: `{"$type":"social.craftsky.project.embroidery#details","methods":[{"method":"hand","styles":[{"style":"sashiko"}]},{"method":"machine","future":"keep","styles":[{"style":"threeDimensionalPuff"}]}]}`,
			changes:        `{"methods":[{"existingIndex":1}]}`,
			wantDetails:    `{"$type":"social.craftsky.project.embroidery#details","methods":[{"method":"machine","future":"keep","styles":[{"style":"threeDimensionalPuff"}]}]}`,
		},
		{
			craft:       "macrame",
			changes:     `{"$type":"social.craftsky.project.macrame#details","cords":[{"material":"Cotton","construction":"threePly","diameterMm":"4.0"},{"material":"Jute","construction":"singleTwist","diameterMm":"2.0"}]}`,
			wantDetails: `{"$type":"social.craftsky.project.macrame#details","cords":[{"material":"Cotton","construction":"threePly","diameterMm":"4.0"},{"material":"Jute","construction":"singleTwist","diameterMm":"2.0"}]}`,
		},
		{
			craft:          "macrame",
			initialDetails: `{"$type":"social.craftsky.project.macrame#details","cords":[{"material":"Cotton","construction":"threePly","diameterMm":"4.0","future":9007199254740993},{"material":"Jute","construction":"singleTwist","diameterMm":"2.0"}]}`,
			changes:        `{"cords":[{"existingIndex":0},{"existingIndex":1,"diameterMm":"2.5"}]}`,
			wantDetails:    `{"$type":"social.craftsky.project.macrame#details","cords":[{"material":"Cotton","construction":"threePly","diameterMm":"4.0","future":9007199254740993},{"material":"Jute","construction":"singleTwist","diameterMm":"2.5"}]}`,
		},
	} {
		name := tc.craft + " update details"
		if tc.initialDetails == "" {
			name = tc.craft + " add details"
		}
		t.Run(name, func(t *testing.T) { testPostEditHTTPCommandAndProjectionConverge(t, true, tc) })
	}
}

func testPostEditHTTPCommandAndProjectionConverge(t *testing.T, indexed bool, project projectEditFixture) {
	f := newNotificationPipeline(t)
	ctx := context.Background()
	extra := `,"futureValue":9007199254740993`
	if project.craft != "" {
		extra += `,"project":{"common":{"craftType":"social.craftsky.feed.defs#` + project.craft + `"}`
		if project.initialDetails != "" {
			extra += `,"details":` + project.initialDetails
		}
		extra += `}`
	}
	event := notificationEvent(901, "did:plc:actor", "3aaaaaaaaaaa5", extra)
	event.CID = httpEditRecordCID(t, event.Record)
	originalCID := event.CID
	if indexed {
		f.ingest(event)
		f.drain()
	}
	pds := &httpEditPDS{t: t, uri: event.URI, record: event.Record, recordCID: event.CID,
		commit: auth.RepositoryCommit{CID: httpEditRecordCID(t, json.RawMessage(`{"head":1}`)), Revision: event.Rev}}
	store, err := pdscommands.NewStore(pdscommands.StoreConfig{Pool: f.pool, Now: time.Now, NewUUID: uuid.New})
	if err != nil {
		t.Fatal(err)
	}
	fence, err := ownerlifecycle.NewFencer(f.pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	lifecycle, err := ownerlifecycle.NewStore(f.pool, fence, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	observedFactory := observability.New(observability.Config{Env: "test"}).WrapPDSFactory(func(context.Context, syntax.DID, string) (auth.PDSClient, error) { return pds, nil })
	observedClient, err := observedFactory(ctx, event.DID, "http-edit-session")
	if err != nil {
		t.Fatal(err)
	}
	observedBoundary := observedClient.(auth.ActiveEffectPDSBoundary)
	commands, err := pdscommands.NewAddressedCommandService(pdscommands.AddressedCommandServiceConfig{
		Store: store, Lifecycles: lifecycle, Now: time.Now, Sleep: func(time.Duration) {},
		NewBoundary: func(context.Context, syntax.DID, string) (auth.ActiveEffectPDSBoundary, error) {
			return observedBoundary, nil
		},
	})
	if err != nil {
		t.Fatal(err)
	}
	posts := api.NewPostStore(f.pool)
	mux := http.NewServeMux()
	mux.Handle("GET /v1/posts/{did}/{rkey}/edit", api.GetPostEditHandler(posts, postEditProjectionResolver{}, api.NewPostEditSeedLoader(posts, api.NewPostEditRecordReader(func(_ context.Context, owner syntax.DID, _ string) (pdseffects.EffectExecutor, error) {
		return pdseffects.NewExecutor(lifecycle, pds, owner, time.Second, time.Now)
	}))))
	mux.Handle("PATCH /v1/posts/{did}/{rkey}", api.CommandEditPostHandler(posts, commands, postEditProjectionResolver{}, api.DefaultMediaLimits()))
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := middleware.WithDID(r.Context(), event.DID)
		ctx = middleware.WithOwnerGeneration(ctx, 1)
		ctx = middleware.WithOAuthSessionID(ctx, "http-edit-session")
		mux.ServeHTTP(w, r.WithContext(ctx))
	}))
	defer server.Close()
	path := "/v1/posts/" + event.DID.String() + "/" + event.Rkey.String()
	call := func(method, suffix, body, key string, expected syntax.CID) (int, []byte) {
		t.Helper()
		req, err := http.NewRequestWithContext(ctx, method, server.URL+path+suffix, bytes.NewBufferString(body))
		if err != nil {
			t.Fatal(err)
		}
		if key != "" {
			req.Header.Set("Idempotency-Key", key)
		}
		if expected != "" {
			req.Header.Set("If-Match", expected.String())
		}
		response, err := server.Client().Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer response.Body.Close()
		raw, err := io.ReadAll(response.Body)
		if err != nil {
			t.Fatal(err)
		}
		return response.StatusCode, raw
	}
	if status, raw := call("GET", "/edit", "", "", ""); status != 200 || !bytes.Contains(raw, []byte(event.CID)) {
		t.Fatalf("seed=%d %s", status, raw)
	}
	if !indexed {
		var count int
		if err := f.pool.QueryRow(ctx, `SELECT count(*) FROM index_source_records`).Scan(&count); err != nil || count != 0 {
			t.Fatalf("seed waits for/mutates Tap: %d %v", count, err)
		}
	}
	key := uuid.NewString()
	body := `{"changes":{"text":"edited over HTTP"}}`
	if project.changes != "" {
		body = `{"changes":{"text":"edited over HTTP","project":{"details":` + project.changes + `}}}`
	}
	status, raw := call("PATCH", "", body, key, event.CID)
	if status != 200 {
		t.Fatalf("save=%d %s", status, raw)
	}
	var accepted api.PostEditResult
	if err := json.Unmarshal(raw, &accepted); err != nil {
		t.Fatal(err)
	}
	if !accepted.Changed || accepted.AcceptedCID != pds.recordCID || accepted.EditedAt == nil || pds.writes != 1 {
		t.Fatalf("acceptance=%s writes=%d", raw, pds.writes)
	}
	if !bytes.Contains(pds.record, []byte(`9007199254740993`)) {
		t.Fatalf("lost opaque value: %s", pds.record)
	}
	if project.wantDetails != "" {
		var published struct{ Project api.Project }
		if err := json.Unmarshal(pds.record, &published); err != nil {
			t.Fatal(err)
		}
		assertProjectJSON(t, "PDS project details", published.Project.Details, project.wantDetails)
	}
	event.ID++
	event.Action = "update"
	event.CID = pds.recordCID
	event.Record = pds.record
	event.Rev = pds.commit.Revision
	f.ingest(event)
	f.drain()
	if project.wantDetails != "" {
		post, err := posts.ReadPostByURI(ctx, event.URI.String())
		if err != nil {
			t.Fatal(err)
		}
		if post.URI != event.URI.String() || post.CID != event.CID.String() || post.Project == nil {
			t.Fatalf("indexed project did not retain URI and accepted CID: %+v", post)
		}
		assertProjectJSON(t, "indexed project details", post.Project.Details, project.wantDetails)
	}
	status, raw = call("PATCH", "", body, key, syntax.CID("bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq"))
	// An operation key cannot be reused with a different expected CID.
	if status != 409 || pds.writes != 1 {
		t.Fatalf("mutated retry=%d %s writes=%d", status, raw, pds.writes)
	}
	// Replay the exact immutable request; it hydrates only the accepted visible version.
	status, raw = call("PATCH", "", body, key, originalCID)
	var replay api.PostEditResult
	if err := json.Unmarshal(raw, &replay); err != nil {
		t.Fatal(err)
	}
	if status != 200 || replay.AcceptedCID != accepted.AcceptedCID || pds.writes != 1 {
		t.Fatalf("replay=%d %s writes=%d", status, raw, pds.writes)
	}
	status, raw = call("PATCH", "", `{"changes":{"text":"edited over HTTP"}}`, uuid.NewString(), event.CID)
	var unchanged api.PostEditResult
	if err := json.Unmarshal(raw, &unchanged); err != nil {
		t.Fatal(err)
	}
	if status != 200 || unchanged.Changed || unchanged.AcceptedCID != event.CID || unchanged.EditedAt == nil || !unchanged.EditedAt.Equal(*accepted.EditedAt) || pds.writes != 1 {
		t.Fatalf("no-op=%d %s writes=%d", status, raw, pds.writes)
	}
	status, raw = call("PATCH", "", `{"changes":{"text":"stale overwrite"}}`, uuid.NewString(), originalCID)
	if status != 409 || pds.writes != 1 {
		t.Fatalf("stale=%d %s writes=%d", status, raw, pds.writes)
	}
}

func assertProjectJSON(t *testing.T, name string, actual json.RawMessage, expected string) {
	t.Helper()
	want, err := recordjson.Parse([]byte(expected))
	if err != nil {
		t.Fatal(err)
	}
	got, err := recordjson.Parse(actual)
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("%s = %s, want %s: %v", name, actual, expected, err)
	}
}

type httpEditPDS struct {
	auth.PDSClient
	auth.RepositoryCommandPDSClient
	auth.PDSRecordLister
	t         *testing.T
	uri       syntax.ATURI
	record    json.RawMessage
	recordCID syntax.CID
	commit    auth.RepositoryCommit
	writes    int
}

func (p *httpEditPDS) WithActiveEffects(ctx context.Context, _ []ownerlifecycle.ExpectedOwner, op auth.ActiveEffectPDSOperation) error {
	return op(ctx, p)
}
func (p *httpEditPDS) GetRecord(_ context.Context, _ syntax.DID, _, _ string, out any) (string, error) {
	return p.recordCID.String(), recordjson.Unmarshal(p.record, out)
}
func (p *httpEditPDS) LatestCommit(context.Context, syntax.DID) (syntax.CID, error) {
	return p.commit.CID, nil
}
func (p *httpEditPDS) LatestCommitMetadata(context.Context, syntax.DID) (auth.RepositoryCommit, error) {
	return p.commit, nil
}
func (p *httpEditPDS) ApplyWrites(ctx context.Context, did syntax.DID, head syntax.CID, writes []auth.RepositoryWrite) error {
	_, err := p.ApplyWritesWithCommit(ctx, did, head, writes)
	return err
}
func (p *httpEditPDS) ApplyWritesWithCommit(_ context.Context, _ syntax.DID, head syntax.CID, writes []auth.RepositoryWrite) (auth.RepositoryWriteReceipt, error) {
	if head != p.commit.CID {
		return auth.RepositoryWriteReceipt{}, auth.ErrRepositorySwapConflict
	}
	if len(writes) != 1 || writes[0].Action != "update" || writes[0].ExpectedCID != p.recordCID {
		return auth.RepositoryWriteReceipt{}, auth.ErrRepositorySwapConflict
	}
	raw, err := json.Marshal(writes[0].Record)
	if err != nil {
		return auth.RepositoryWriteReceipt{}, err
	}
	p.writes++
	p.record = raw
	p.recordCID = httpEditRecordCID(p.t, raw)
	p.commit = auth.RepositoryCommit{CID: httpEditRecordCID(p.t, json.RawMessage(`{"head":2}`)), Revision: "3aaaaaaaaaaa3"}
	return auth.RepositoryWriteReceipt{Commit: p.commit, Records: []auth.RepositoryRecordResult{{Type: "com.atproto.repo.applyWrites#updateResult", URI: p.uri, CID: p.recordCID}}}, nil
}
func httpEditRecordCID(t *testing.T, raw json.RawMessage) syntax.CID {
	t.Helper()
	object, err := recordjson.Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	encoded, err := atdata.MarshalCBOR(object)
	if err != nil {
		t.Fatal(err)
	}
	id, err := (cid.Prefix{Version: 1, Codec: cid.DagCBOR, MhType: multihash.SHA2_256, MhLength: 32}).Sum(encoded)
	if err != nil {
		t.Fatal(err)
	}
	return syntax.CID(id.String())
}
