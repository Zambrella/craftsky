package api_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"testing"
	"time"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/testdb"
	"social.craftsky/appview/internal/testlog"
)

const recentSearchStoreDDL = `
CREATE TABLE craftsky_recent_searches (
    id TEXT PRIMARY KEY,
    viewer_did TEXT NOT NULL,
    search_type TEXT NOT NULL CHECK (search_type IN ('query', 'hashtag', 'profile', 'post', 'project')),
    display_label TEXT NOT NULL,
    normalized_payload JSONB NOT NULL,
    normalized_payload_hash TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (viewer_did, search_type, normalized_payload_hash)
);
CREATE TABLE owner_lifecycles (
	owner_did TEXT PRIMARY KEY,
	state TEXT NOT NULL,
	generation BIGINT NOT NULL,
	auth_epoch BIGINT NOT NULL DEFAULT 1,
	transition_reason TEXT NOT NULL DEFAULT 'test',
	transitioned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	terminal_at TIMESTAMPTZ,
	purge_completed_at TIMESTAMPTZ,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO owner_lifecycles(owner_did,state,generation)
VALUES('did:plc:alice','active',1),('did:plc:bob','active',1);
`

func recentReq(t *testing.T, body string) api.SaveRecentSearchRequest {
	t.Helper()
	req := httptest.NewRequest("POST", "/v1/search/recent", bytes.NewBufferString(body))
	parsed, err := api.DecodeSaveRecentSearchRequest(req)
	if err != nil {
		t.Fatalf("DecodeSaveRecentSearchRequest: %v", err)
	}
	return parsed
}

func TestSearchStore_RecentSearchLifecycleDedupesPrunesAndHardDeletes(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, recentSearchStoreDDL+profileStoreDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	store := api.NewSearchStore(pool, nil)
	now := time.Date(2026, 6, 20, 12, 0, 0, 0, time.UTC)

	query := recentReq(t, `{"type":"query","displayLabel":"Alpaca socks","payload":{"q":" Alpaca socks "}}`)
	queryRow, err := store.SaveRecentSearch(ctx, "did:plc:alice", query, now.Add(-time.Minute))
	if err != nil {
		t.Fatalf("SaveRecentSearch query: %v", err)
	}
	var queryPayload map[string]string
	if err := json.Unmarshal(queryRow.NormalizedPayload, &queryPayload); err != nil {
		t.Fatalf("decode query payload: %v", err)
	}
	if queryRow.Type != "query" || queryPayload["q"] != "Alpaca socks" || len(queryPayload) != 1 {
		t.Fatalf("query row = %+v payload=%s", queryRow, queryRow.NormalizedPayload)
	}

	first := recentReq(t, `{"type":"hashtag","displayLabel":"#Sock","payload":{"tag":"#Sock"}}`)
	row, err := store.SaveRecentSearch(ctx, "did:plc:alice", first, now)
	if err != nil {
		t.Fatalf("SaveRecentSearch first: %v", err)
	}
	if row.DisplayLabel != "#Sock" || row.ID == "" {
		t.Fatalf("saved row = %+v", row)
	}
	dup := recentReq(t, `{"type":"hashtag","displayLabel":"#SOCK latest","payload":{"tag":"sock"}}`)
	refreshed, err := store.SaveRecentSearch(ctx, "did:plc:alice", dup, now.Add(time.Minute))
	if err != nil {
		t.Fatalf("SaveRecentSearch duplicate: %v", err)
	}
	if refreshed.ID != row.ID || refreshed.DisplayLabel != "#Sock" || !refreshed.UpdatedAt.After(row.UpdatedAt) {
		t.Fatalf("refreshed = %+v, original = %+v; want same ID, original label, newer updatedAt", refreshed, row)
	}
	if _, err := store.SaveRecentSearch(ctx, "did:plc:bob", first, now.Add(2*time.Minute)); err != nil {
		t.Fatalf("SaveRecentSearch bob: %v", err)
	}
	for i := 0; i < 51; i++ {
		req := recentReq(t, `{"type":"post","displayLabel":"post","payload":{"q":"query-`+string(rune('a'+i))+`"}}`)
		if _, err := store.SaveRecentSearch(ctx, "did:plc:alice", req, now.Add(time.Duration(i+3)*time.Minute)); err != nil {
			t.Fatalf("SaveRecentSearch prune %d: %v", i, err)
		}
	}
	aliceRows, err := store.ListRecentSearches(ctx, "did:plc:alice")
	if err != nil {
		t.Fatalf("ListRecentSearches alice: %v", err)
	}
	if len(aliceRows) != 50 {
		t.Fatalf("alice rows len = %d, want 50", len(aliceRows))
	}
	bobRows, err := store.ListRecentSearches(ctx, "did:plc:bob")
	if err != nil {
		t.Fatalf("ListRecentSearches bob: %v", err)
	}
	if len(bobRows) != 1 || bobRows[0].DisplayLabel != "#Sock" {
		t.Fatalf("bob rows = %+v", bobRows)
	}
	if err := store.DeleteRecentSearch(ctx, "did:plc:alice", bobRows[0].ID); err != nil {
		t.Fatalf("DeleteRecentSearch not-owned: %v", err)
	}
	bobRows, _ = store.ListRecentSearches(ctx, "did:plc:bob")
	if len(bobRows) != 1 {
		t.Fatalf("not-owned delete removed bob row: %+v", bobRows)
	}
	deleteID := aliceRows[0].ID
	if err := store.DeleteRecentSearch(ctx, "did:plc:alice", deleteID); err != nil {
		t.Fatalf("DeleteRecentSearch owned: %v", err)
	}
	if err := store.DeleteRecentSearch(ctx, "did:plc:alice", deleteID); err != nil {
		t.Fatalf("DeleteRecentSearch idempotent: %v", err)
	}
	aliceRows, _ = store.ListRecentSearches(ctx, "did:plc:alice")
	for _, row := range aliceRows {
		if row.ID == deleteID {
			t.Fatalf("hard-deleted row %s still listed", deleteID)
		}
	}
}

func TestListRecentSearchesUsesCurrentProfileAvatar(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, recentSearchStoreDDL+profileStoreDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	store := api.NewSearchStore(pool, nil)
	const viewer = "did:plc:alice"
	const subject = "did:plc:bob"
	const avatarBase = "https://cdn.bsky.app/img/avatar/plain/" + subject + "/"
	req := recentReq(t, `{"type":"profile","displayLabel":"@bob.test","payload":{"did":"did:plc:bob","handle":"bob.test","avatar":"`+avatarBase+`old@jpeg"}}`)
	saved, err := store.SaveRecentSearch(ctx, viewer, req, time.Now())
	if err != nil {
		t.Fatal(err)
	}
	seedBskyProfile(t, pool, subject, "Bob", "new")

	handler := api.ListRecentSearchesHandler(store, testlog.Discard())
	assertAvatar := func(want string) {
		t.Helper()
		request := httptest.NewRequest(http.MethodGet, "/v1/search/recent", nil)
		request = request.WithContext(middleware.WithDID(request.Context(), viewer))
		recorder := httptest.NewRecorder()
		handler.ServeHTTP(recorder, request)
		if recorder.Code != http.StatusOK {
			t.Fatalf("list status = %d, body = %s", recorder.Code, recorder.Body)
		}
		var response api.RecentSearchPageResponse
		if err := json.Unmarshal(recorder.Body.Bytes(), &response); err != nil {
			t.Fatal(err)
		}
		if len(response.Items) != 1 || response.Items[0].ID != saved.ID {
			t.Fatalf("list items = %+v, want saved search %s", response.Items, saved.ID)
		}
		payload := response.Items[0].Payload.(map[string]any)
		avatar, present := payload["avatar"]
		if want == "" && present || want != "" && avatar != want {
			t.Fatalf("avatar = %v (present = %t), want %q", avatar, present, want)
		}
	}
	assertAvatar(avatarBase + "new@jpeg")

	if _, err := pool.Exec(ctx, "UPDATE bluesky_profiles SET avatar_cid = NULL, avatar_mime = NULL WHERE did = $1", subject); err != nil {
		t.Fatal(err)
	}
	assertAvatar("")
}

func TestSearchStoreDeleteRecentSearchRejectsStaleOwnerGeneration(t *testing.T) {
	pool := testdb.WithSchema(t, recentSearchStoreDDL)
	ctx := context.Background()
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_recent_searches(
			id,viewer_did,search_type,display_label,normalized_payload,normalized_payload_hash
		) VALUES('recent_stale','did:plc:alice','query','test','{"q":"test"}','hash');
		UPDATE owner_lifecycles SET generation=2 WHERE owner_did='did:plc:alice'
	`); err != nil {
		t.Fatal(err)
	}

	err := api.NewSearchStore(pool, nil).DeleteRecentSearch(
		ownerlifecycle.WithExpectedGeneration(ctx, 1),
		"did:plc:alice",
		"recent_stale",
	)
	if !errors.Is(err, ownerlifecycle.ErrGenerationChanged) {
		t.Fatalf("DeleteRecentSearch error = %v, want ErrGenerationChanged", err)
	}
	var count int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_recent_searches WHERE id='recent_stale'`).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 1 {
		t.Fatalf("recent search rows = %d, want 1", count)
	}
}

func TestAdvancedRecentOwner(t *testing.T) {
	pool, store, now := searchFixture(t)
	seedMember(t, pool, "did:plc:other")
	seedCommandOwners(t, pool, now, "did:plc:author")
	seedCommandOwners(t, pool, now, "did:plc:other")
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	req := recentReq(t, `{"type":"advanced","displayLabel":"My images","payload":{"v":1,"media":"images","author":"me"}}`)
	row, err := store.SaveRecentSearch(ctx, "did:plc:author", req, now)
	if err != nil {
		t.Fatal(err)
	}
	if err := store.DeleteRecentSearch(ctx, "did:plc:other", row.ID); err != nil {
		t.Fatal(err)
	}
	for did, want := range map[string]int{"did:plc:author": 1, "did:plc:other": 0} {
		rows, err := store.ListRecentSearches(ctx, did)
		if err != nil || len(rows) != want {
			t.Errorf("history size=%d want=%d err=%v", len(rows), want, err)
		}
	}
}

func TestAdvancedRecentKeywordIdentity(t *testing.T) {
	save := func(words string) api.SaveRecentSearchRequest {
		return recentReq(t, `{"type":"advanced","displayLabel":"Search","payload":{"v":1,"keywords":[`+words+`]}}`)
	}
	ordered := save(`"work","in","progress","blue"`)
	if save(`"sweater","jumper"`).PayloadHash != save(`"jumper","sweater"`).PayloadHash {
		t.Error("reordered words should share history")
	}
	if ordered.PayloadHash != save(`"blue","work","in","progress"`).PayloadHash {
		t.Error("equivalent searches should share a history entry")
	}
	if ordered.PayloadHash != save(`"in","progress","work","blue"`).PayloadHash {
		t.Error("reordering independent terms should preserve history identity")
	}
	if save(`"blue","scarf"`).PayloadHash != save(`"scarf","blue"`).PayloadHash {
		t.Error("independent words should be interchangeable")
	}
	if save(`"wip","work","in","progress"`).PayloadHash != save(`"wip","in","progress","work"`).PayloadHash {
		t.Error("WIP is an independent term")
	}
	first := recentReq(t, `{"type":"advanced","displayLabel":"Any","payload":{"v":1,"keywordMode":"any","keywords":["work","in","progress"]}}`)
	second := recentReq(t, `{"type":"advanced","displayLabel":"Any","payload":{"v":1,"keywordMode":"any","keywords":["in","progress","work"]}}`)
	if first.PayloadHash != second.PayloadHash {
		t.Error("Any treats each term as an independent alternative")
	}
}

func TestAdvancedRecentKeywordOrder(t *testing.T) {
	ordered := recentReq(t, `{"type":"advanced","displayLabel":"Search","payload":{"v":1,"keywords":["work","in","progress","blue"]}}`)
	pool, store, now := searchFixture(t)
	seedCommandOwners(t, pool, now, "did:plc:author")
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	uri := searchFixturePost(t, pool, false, "in-progress", "Blue progress in my work", nil, now)
	saved, err := store.SaveRecentSearch(ctx, "did:plc:author", ordered, now)
	if err != nil {
		t.Fatal(err)
	}
	var a api.AdvancedCriteria
	if err := json.Unmarshal(saved.NormalizedPayload, &a); err != nil {
		t.Fatal(err)
	}
	if !slices.Equal(a.Keywords, []string{"work", "in", "progress", "blue"}) {
		t.Fatalf("lost submitted order in history: %v", a.Keywords)
	}
	rows, _, err := store.SearchProjects(ctx, api.ProjectSearchRequest{Advanced: &a, Sort: "relevant", Limit: 20}, now)
	if err != nil || !slices.Equal(searchURIs(rows), []string{uri}) {
		t.Fatalf("restoring search should match independent words: %v, %v", searchURIs(rows), err)
	}
}

type mixedRecentHistory struct{}

func (mixedRecentHistory) ListRecentSearches(context.Context, string) ([]api.RecentSearchRow, error) {
	return []api.RecentSearchRow{
		{Type: "advanced", NormalizedPayload: json.RawMessage(`{"v":1,"media":"images"}`)},
		{Type: "query", NormalizedPayload: json.RawMessage(`{"q":"wool"}`)},
	}, nil
}

func TestRecentHistoryRequiresAdvancedOptIn(t *testing.T) {
	handler := api.ListRecentSearchesHandler(mixedRecentHistory{}, testlog.Discard())
	for _, query := range []string{"", "?includeAdvanced=false", "?includeAdvanced=true"} {
		r := httptest.NewRequest(http.MethodGet, "/v1/search/recent"+query, nil)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r.WithContext(middleware.WithDID(r.Context(), "did:plc:alice")))
		var page api.RecentSearchPageResponse
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &page) != nil {
			t.Fatal(w.Body.String())
		}
		var types []string
		for _, item := range page.Items {
			types = append(types, item.Type)
		}
		want := []string{"query"}
		if query == "?includeAdvanced=true" {
			want = []string{"advanced", "query"}
		}
		if !slices.Equal(types, want) {
			t.Errorf("%s got %v, want %v", query, types, want)
		}
	}
}
