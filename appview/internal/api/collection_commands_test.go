package api_test

import (
	"github.com/jackc/pgx/v5"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/pdscommands"
)

func TestDeleteCollectionBoundary(t *testing.T) {
	commands := &recordingAddressedCommands{result: pdscommands.CommandResult{TerminalResult: pdscommands.TerminalResult{State: pdscommands.CommandAccepted, HTTPStatus: 204}}}
	h := api.DeleteCollectionHandler(commands)
	const alice = "did:plc:alice"
	const key = "3kabcde234567"
	for _, tc := range []struct {
		owner, rkey, cid string
		want             int
	}{
		{"did:plc:bob", key, postDeleteTestCID, 403},
		{alice, "social.craftsky.feed.post/" + key, postDeleteTestCID, 400},
		{alice, key, "*", 409},
		{alice, key, postDeleteTestCID, 204},
	} {
		r := authedPostPathReq(http.MethodDelete, "/v1/collections/"+tc.owner+"/"+tc.rkey, "", alice)
		r.SetPathValue("did", tc.owner)
		r.SetPathValue("rkey", tc.rkey)
		r.Header.Set("If-Match", tc.cid)
		r.Header.Set("Idempotency-Key", "018f4d5c-7a61-7d40-a1a2-666666666666")
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != tc.want {
			t.Errorf("want %d got %d", tc.want, w.Code)
		}
	}
	if commands.calls != 1 || commands.request.URI != "at://did:plc:alice/social.craftsky.project.collection/"+key || commands.request.ExpectedCID != postDeleteTestCID {
		t.Fatalf("unexpected dispatch: %+v", commands)
	}
}

func TestCollectionCreateCommand(t *testing.T) {
	pool, _ := publicReadFixture(t)
	const owner = "did:plc:public"
	const key = "3kabcde234567"
	uri := seedSearchProject(t, pool, owner, key, "test", api.ProjectCraftTypeKnitting, "Socks", time.Now())
	if _, err := pool.Exec(t.Context(), `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) SELECT uri,'post',cid,'clear' FROM craftsky_posts WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(t.Context(), `UPDATE craftsky_posts SET images='[{"cid":"bafkimage","mime":"image/jpeg","size":42,"alt":"Socks"}]' WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	commands := &recordingAppendCommands{result: pdscommands.CommandResult{TerminalResult: pdscommands.TerminalResult{State: pdscommands.CommandAmbiguous}, RetryAfterSeconds: 2}}
	handler := api.SaveCollectionHandler(api.NewPostStore(pool), commands, nil, "production")
	for _, tc := range []struct {
		items  string
		status int
	}{
		{"[]", 400}, {`[{"make":"3kabcde23456a"}]`, 400}, {`[{"make":"3kabcde234567"}]`, 202},
	} {
		r := authedReq("POST", "/v1/collections", `{"name":"Knits","items":`+tc.items+`}`, owner)
		r.Header.Set("Idempotency-Key", "018f4d5c-7a61-7d40-a1a2-666666666666")
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != tc.status {
			t.Fatalf("%d %s", w.Code, w.Body.String())
		}
	}
	if commands.calls != 1 || commands.request.AuthorizeDispatch == nil || commands.request.Collection != "social.craftsky.project.collection" {
		t.Fatal("expected one quota-guarded collection command")
	}

	if err := pgx.BeginFunc(t.Context(), pool, func(tx pgx.Tx) error { return commands.request.AuthorizeDispatch(t.Context(), tx) }); err != nil {
		t.Fatal(err)
	}
	// An already accepted command must still replay after the project disappears.
	if _, err := pool.Exec(t.Context(), "UPDATE craftsky_posts SET images='[]' WHERE uri=$1", uri); err != nil {
		t.Fatal(err)
	}
	accepted := pdscommands.CommandResult{TerminalResult: pdscommands.TerminalResult{State: pdscommands.CommandAccepted, HTTPStatus: 201}}
	replay := &replayingVideoImportCommands{replay: pdscommands.ReplayCommand{OwnerGeneration: commands.request.OwnerGeneration, Intent: commands.request.Intent, Result: accepted}}
	replay.result = accepted
	r := authedReq("POST", "/v1/collections", `{"name":"Knits","items":[{"make":"3kabcde234567"}]}`, owner)
	r.Header.Set("Idempotency-Key", commands.request.OperationKey.String())
	w := httptest.NewRecorder()
	api.SaveCollectionHandler(api.NewPostStore(pool), replay, nil, "production").ServeHTTP(w, r)
	if w.Code != 201 {
		t.Fatalf("replay: %d %s", w.Code, w.Body.String())
	}
	for _, state := range []pdscommands.CommandState{pdscommands.CommandAmbiguous, pdscommands.CommandDispatching, pdscommands.CommandPrepared} {
		replay.replay.Result.State = state
		req := authedReq("POST", "/v1/collections", string(commands.request.Intent), owner)
		req.Header.Set("Idempotency-Key", commands.request.OperationKey.String())
		res := httptest.NewRecorder()
		api.SaveCollectionHandler(api.NewPostStore(pool), replay, nil, "production").ServeHTTP(res, req)
		want := 201
		if state == pdscommands.CommandPrepared {
			want = 400
		}
		if res.Code != want {
			t.Errorf("%s: got %d want %d", state, res.Code, want)
		}
	}
}
