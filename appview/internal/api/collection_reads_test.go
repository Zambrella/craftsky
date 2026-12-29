package api_test

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/collections"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/moderation"
	"social.craftsky/appview/internal/pdscommands"
)

func TestCollectionGuestIsolation(t *testing.T) {
	pool, _ := publicReadFixture(t)
	ctx := t.Context()
	const did = "did:plc:hidden"
	key := syntax.NewTIDNow(0).String()
	uri := seedSearchProject(t, pool, did, key, "test", api.ProjectCraftTypeKnitting, "Guest project", time.Now().UTC())
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) SELECT uri,'post',cid,'clear' FROM craftsky_posts WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET images='[{"cid":"bafkimage","mime":"image/jpeg","size":42,"alt":"SECRET"}]' WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	store := api.NewPostStore(pool)
	for _, viewer := range []syntax.DID{did, "", did} {
		m, err := store.CollectionMedia(ctx, did, viewer, []string{uri})
		if err != nil {
			t.Fatal(err)
		}
		if (len(m) > 0) != (viewer != "") {
			t.Fatalf("viewer %q received %d makes", viewer, len(m))
		}
	}
}

func TestCollectionGalleryFiltersBeforeCover(t *testing.T) {
	pool, pages := publicReadFixture(t)
	ctx := t.Context()
	const did = "did:plc:public"
	key := syntax.NewTIDNow(0).String()
	uri := seedSearchProject(t, pool, did, key, "test", api.ProjectCraftTypeKnitting, "Visible", time.Now())
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) SELECT uri,'post',cid,'clear' FROM craftsky_posts WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET images='[{"cid":"bafkimage","mime":"image/jpeg","size":42,"alt":"Socks"}]' WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest("GET", "/v1/profiles/me/project-suggestions?forCollection=true", nil)
	res := httptest.NewRecorder()
	api.ProjectSuggestionsHandler(api.NewPostStore(pool)).ServeHTTP(res, req.WithContext(middleware.WithDID(ctx, did)))
	if res.Code != 200 || !strings.Contains(res.Body.String(), `"choices":[`) || !strings.Contains(res.Body.String(), "Socks") {
		t.Fatal(res.Code, res.Body.String())
	}
	rec := `{"name":"Knits","items":[{"make":"3kabcde234567"},{"make":"` + key + `"}]}`
	if _, err := pool.Exec(ctx, `INSERT INTO project_collections(uri,owner_did,rkey,source_revision,position,cid,raw_record) VALUES ('at://did:plc:public/social.craftsky.project.collection/3kabcde234567','did:plc:public','3kabcde234567','r',100,'c',$1)`, rec); err != nil {
		t.Fatal(err)
	}
	report := httptest.NewRequest("POST", "/", strings.NewReader(`{"reasonType":"spam"}`))
	report.SetPathValue("did", did)
	report.SetPathValue("rkey", "3kabcde234567")
	ack := httptest.NewRecorder()
	api.PublicReportHandler(pages, nil, api.NewReportStore(pool, moderation.NewStore(pool)), "collection").ServeHTTP(ack, report)
	var cases int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM moderation_cases WHERE subject_type='collection' AND subject_cid_snapshot='c' AND subject_did=$1`, did).Scan(&cases); err != nil || cases != 1 || ack.Code != 201 {
		t.Fatal(ack.Code, ack.Body.String(), cases, err)
	}
	h := api.CollectionReadHandler(api.NewPostStore(pool), nil, true)
	membership := httptest.NewRequest("GET", "/v1/public/profiles/"+did+"/collections?post="+key, nil)
	membership.SetPathValue("handleOrDid", did)
	response := httptest.NewRecorder()
	h.ServeHTTP(response, membership)
	if response.Code != 200 || !strings.Contains(response.Body.String(), `"contains":true`) || strings.Contains(response.Body.String(), "choices") {
		t.Fatal(response.Code, response.Body.String())
	}
	read := func() *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", "/v1/public/collections/"+did+"/3kabcde234567", nil)
		r.SetPathValue("did", did)
		r.SetPathValue("rkey", "3kabcde234567")
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}
	w := read()
	if w.Code != 200 || !strings.Contains(w.Body.String(), `"count":1`) || !strings.Contains(w.Body.String(), "Socks") || strings.Contains(w.Body.String(), "choices") {
		t.Fatal(w.Code, w.Body.String())
	}
	if _, err := pool.Exec(ctx, `INSERT INTO moderation_outputs(id,source_did,subject_type,subject_did,subject_uri,subject_collection,subject_rkey,value,action)
SELECT 'hide-collection','did:plc:labeler','collection',owner_did,uri,'social.craftsky.project.collection',rkey,'hide','apply' FROM project_collections`); err != nil {
		t.Fatal(err)
	}
	if w = read(); w.Code != 404 || strings.Contains(w.Body.String(), "Knits") {
		t.Fatal(w.Code, w.Body.String())
	}
	if _, err := pool.Exec(ctx, "DELETE FROM moderation_outputs WHERE id='hide-collection'"); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, "DELETE FROM image_subject_states WHERE subject_uri=$1", uri); err != nil {
		t.Fatal(err)
	}
	if w = read(); w.Code != 404 || strings.Contains(w.Body.String(), "Knits") {
		t.Fatal(w.Code, w.Body.String())
	}
}

type collectionSession struct{}

func (collectionSession) Select(context.Context, syntax.DID) (string, error) {
	return "test-session", nil
}

func TestCollectionPublicationIndependentTargets(t *testing.T) {
	pool, _ := publicReadFixture(t)
	ctx := t.Context()
	const did = "did:plc:public"
	key := syntax.NewTIDNow(0).String()
	uri := seedSearchProject(t, pool, did, key, "test", api.ProjectCraftTypeKnitting, "Socks", time.Now())
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) SELECT uri,'post',cid,'clear' FROM craftsky_posts WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET images='[{"cid":"bafkimage","mime":"image/jpeg","size":42,"alt":"Socks"}]' WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	rec := json.RawMessage(`{"$type":"social.craftsky.project.collection","name":"Knits","position":100,"createdAt":"2026-12-24T00:00:00.000Z","items":[]}`)
	if _, err := pool.Exec(ctx, `INSERT INTO project_collections(uri,owner_did,rkey,source_revision,position,cid,raw_record) VALUES ('at://did:plc:public/social.craftsky.project.collection/3kabcde234567','did:plc:public','3kabcde234567','r',100,'c',$1)`, rec); err != nil {
		t.Fatal(err)
	}
	if err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		return collections.QueuePublication(ctx, tx, did, 1, syntax.ATURI(uri), []string{"3kabcde234567", "3kabcde234566"})
	}); err != nil {
		t.Fatal(err)
	}
	writer := &recordingAddressedPutCommands{put: func(r pdscommands.AddressedPutCommandRequest) (pdscommands.CommandResult, error) {
		body, err := r.BuildRecord(pdscommands.AuthoritativeRecord{Record: rec})
		if err != nil || !strings.Contains(string(body), key) || r.ExpectedCID != "c" || !r.StrictExpectedCID {
			t.Fatal(string(body), err)
		}
		return pdscommands.CommandResult{TerminalResult: pdscommands.TerminalResult{State: pdscommands.CommandAccepted, HTTPStatus: 204}}, nil
	}}
	worker := api.CollectionProcessor{Store: api.NewPostStore(pool), Commands: writer, Sessions: collectionSession{}}
	for range 3 {
		if _, err := worker.ProcessBatch(ctx); err != nil {
			t.Fatal(err)
		}
	}
	var complete, missing int
	if err := pool.QueryRow(ctx, `SELECT count(*) FILTER(WHERE state='complete'),count(*) FILTER(WHERE state='missing') FROM collection_publication_targets`).Scan(&complete, &missing); err != nil || complete != 1 || missing != 1 || writer.putCalls != 1 {
		t.Fatal(complete, missing, writer.putCalls, err)
	}
}

func TestCollectionHiddenProfileHasNoCursor(t *testing.T) {
	pool, _ := publicReadFixture(t)
	const did = "did:plc:public"
	for i := 0; i < 22; i++ {
		key := syntax.NewTIDNow(0).String()
		_, err := pool.Exec(t.Context(), `INSERT INTO project_collections(uri,owner_did,rkey,source_revision,position,cid,raw_record) VALUES($1,$2,$3,'r',$4,'c','{"name":"Hidden","items":[]}')`, "at://"+did+"/social.craftsky.project.collection/"+key, did, key, i)
		if err != nil {
			t.Fatal(err)
		}
	}
	h := api.CollectionReadHandler(api.NewPostStore(pool), nil, true)
	r := httptest.NewRequest("GET", "/", nil)
	r.SetPathValue("handleOrDid", did)
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	if w.Code != 200 || strings.TrimSpace(w.Body.String()) != `{"items":[]}` {
		t.Fatal(w.Code, w.Body.String())
	}

	// The owner must still be able to reach all 22, including the lookahead row.
	member := api.CollectionReadHandler(api.NewPostStore(pool), nil, false)
	var cursor string
	seen := map[string]bool{}
	for _, want := range []int{20, 2} {
		req := authedReq("GET", "/?cursor="+cursor, "", did)
		req.SetPathValue("handleOrDid", did)
		result := httptest.NewRecorder()
		member.ServeHTTP(result, req)
		var page struct {
			Items  []struct{ Rkey string }
			Cursor string
		}
		if result.Code != 200 || json.Unmarshal(result.Body.Bytes(), &page) != nil || len(page.Items) != want {
			t.Fatal(result.Code, result.Body.String())
		}
		for _, item := range page.Items {
			if seen[item.Rkey] {
				t.Fatal("duplicate", item.Rkey)
			}
			seen[item.Rkey] = true
		}
		cursor = page.Cursor
	}
	if cursor != "" {
		t.Fatal("unexpected continuation")
	}
}
