package routes

import (
	"bytes"
	"encoding/json"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/testdb"
)

func TestChallengePublicStartBoundary(t *testing.T) {
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration)+`
INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at,published) VALUES ('stitch-2027','Stitch2027','Stitch together','Stitch','2027-09-01Z','2027-10-01Z',true)`)
	start := time.Date(2027, 9, 1, 0, 0, 0, 0, time.UTC)
	now := start.Add(-time.Second)
	deps := testDeps()
	deps.DB = pool
	deps.Now = func() time.Time { return now }
	mux := http.NewServeMux()
	AddRoutes(t.Context(), mux, deps)
	const path = "/v1/public/challenges/stitch-2027"
	check := func(path string, code int, visible bool) {
		t.Helper()
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest("GET", path, nil))
		if w.Code != code || strings.Contains(w.Body.String(), "stitch-2027") != visible {
			t.Fatalf("%s at %v got %d %s want %d visible %v", path, now, w.Code, w.Body.String(), code, visible)
		}
	}
	check(path, 404, false)
	now = start
	check(path, 200, true)
	const list = "/v1/public/challenges"
	check(list, 200, true)
	for _, zone := range []string{"UTC", "America/Los_Angeles"} {
		loc, err := time.LoadLocation(zone)
		if err != nil {
			t.Fatal(err)
		}
		for _, instant := range []time.Time{start.Add(-time.Second), start, start.Add(24 * time.Hour), start.AddDate(0, 1, 0).Add(-time.Second), start.AddDate(0, 1, 0), start.AddDate(0, 1, 0).Add(time.Second)} {
			now = instant.In(loc)
			check(list, 200, !now.Before(start) && now.Before(start.AddDate(0, 1, 0)))
		}
	}
	now = start.AddDate(0, 1, 0)
	check(list, 200, false)
	check(path, 200, true)
	for _, target := range []string{list, path} {
		for _, method := range []string{"POST", "PUT", "DELETE", "PATCH"} {
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, httptest.NewRequest(method, target, nil))
			if w.Code < 400 {
				t.Fatal(method, target)
			}
		}
	}
	if _, err := pool.Exec(t.Context(), "UPDATE craftsky_challenges SET published=false"); err != nil {
		t.Fatal(err)
	}
	check(path, 404, false)
}

func TestChallengePermanentIdentity(t *testing.T) {
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration))
	exec := func(sql string, want bool) {
		t.Helper()
		if _, err := pool.Exec(t.Context(), sql); (err == nil) != want {
			t.Fatalf("%s success wanted %t got %v", sql, want, err)
		}
	}
	exec(`INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at) VALUES ('draft','draft','Stitch Together','Stitch',now()-interval '1 day',now()+interval '1 day')`, true)
	for _, size := range []int{64, 65} {
		exec("UPDATE craftsky_challenges SET hashtag='"+strings.Repeat("a", size)+"'", size == 64)
	}
	exec("UPDATE craftsky_challenges SET slug='stitch',hashtag='Stitch2027',published=true", true)
	for _, state := range []string{"name='New name'", "ends_at=now()", "published=false,starts_at=now()+interval '1 day',ends_at=now()+interval '2 days'"} {
		exec("UPDATE craftsky_challenges SET "+state, true)
		for _, change := range []string{"slug='new'", "hashtag='new'", "max_entries_per_person=0", "ends_at='10000-01-01 UTC'", "starts_at='0001-01-01 BC'", "starts_at=ends_at", "short_name=' '", "crafts='{invalid}'", "crafts='{sewing,sewing}'", "crafts='{{sewing,knitting}}'"} {
			exec("UPDATE craftsky_challenges SET "+change, false)
		}
		exec("DELETE FROM craftsky_challenges", false)
		exec("INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at) SELECT 'new','STITCH2027',name,short_name,starts_at,ends_at FROM craftsky_challenges", false)
	}
}

func TestChallengeOperatorExample(t *testing.T) {
	guide, err := os.ReadFile("../../../docs/operations/official-challenges.md")
	if err != nil {
		t.Fatal(err)
	}
	_, sql, found := strings.Cut(string(guide), "~~~sql")
	if !found {
		t.Fatal("missing example")
	}
	sql, _, _ = strings.Cut(sql, "~~~")
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration))
	if _, err := pool.Exec(t.Context(), sql); err != nil {
		t.Fatal(err)
	}
	var count int
	if err := pool.QueryRow(t.Context(), "SELECT count(*) FROM craftsky_challenges WHERE hashtag='Stitch2027' AND crafts='{sewing}' AND NOT published").Scan(&count); err != nil || count != 1 {
		t.Fatal(count, err)
	}
}

func TestChallengeContent(t *testing.T) {
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration)+`INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at,published,description,cover_image_url,icon_svg) VALUES ('stitch','Stitch','Stitch','Stitch',now()-interval '1 day',now()+interval '1 day',true,'**Safe** [bad](javascript:canary)','https://127.0.0.1/canary','<svg onload="canary"/>')`)
	deps := testDeps()
	var logs bytes.Buffer
	deps.Logger = slog.New(observability.NewDiagnosticHandler(slog.NewJSONHandler(&logs, nil)))
	deps.DB = pool
	mux := http.NewServeMux()
	AddRoutes(t.Context(), mux, deps)
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, httptest.NewRequest("GET", "/v1/public/challenges/stitch", nil))
	if !strings.Contains(logs.String(), "challenge artwork rejected") || strings.Contains(logs.String(), "canary") || strings.Contains(logs.String(), "127.0.0.1") {
		t.Fatal(logs.String())
	}
	body := w.Body.String()
	if !strings.Contains(body, `"strong":true`) || strings.Contains(body, "canary") || !strings.Contains(body, `"iconSvg":null`) {
		t.Fatal(body)
	}
}

func TestChallengeFailure(t *testing.T) {
	deps := testDeps()
	deps.DB = testdb.WithSchema(t, "CREATE TABLE unrelated(id int)")
	mux := http.NewServeMux()
	AddRoutes(t.Context(), mux, deps)
	w := httptest.NewRecorder()
	req := httptest.NewRequest("GET", "/v1/public/challenges/private-canary", nil)
	req.Header.Set("Authorization", "Bearer secret-canary")
	mux.ServeHTTP(w, req)
	if w.Code != 500 || !strings.Contains(w.Body.String(), "internal_error") || strings.Contains(w.Body.String(), "canary") || strings.Contains(w.Body.String(), "craftsky_challenges") {
		t.Fatal(w.Code, w.Body.String())
	}
}

func TestChallengeTargeting(t *testing.T) {
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration)+`
 CREATE TABLE craftsky_profiles (did text PRIMARY KEY, crafts text[]);
 INSERT INTO craftsky_profiles VALUES ('did:plc:alice','{sewing}'),('did:plc:bob','{crochet}'),('did:plc:empty','{}'),('did:plc:token','{social.craftsky.feed.defs#sewing}');
 INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at,published,crafts)
 SELECT tag,tag,tag,tag,now()-interval '1 day',now()+interval '1 day',true,target::text[] FROM (VALUES ('stitch','{sewing}'),('yarn','{crochet,knitting}'),('scrap','{}')) x(tag,target)`)
	deps := testDeps()
	deps.DB = pool
	mux := http.NewServeMux()
	AddRoutes(t.Context(), mux, deps)
	for _, viewer := range []string{"alice", "bob", "empty", "token", "alice"} {
		for _, path := range []string{"/v1/challenges", "/v1/public/challenges", "/v1/public/challenges/stitch"} {
			w := httptest.NewRecorder()
			req := httptest.NewRequest("GET", path, nil)
			req.Header.Set("Authorization", "Bearer test")
			req.Header.Set("X-Dev-DID", "did:plc:"+viewer)
			req.Header.Set("X-Craftsky-Device-Id", "test-device")
			mux.ServeHTTP(w, req)
			body := w.Body.String()
			all := path == "/v1/public/challenges" || viewer == "empty"
			if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" || strings.Contains(body, "stitch") != (all || viewer == "alice" || viewer == "token" || strings.HasSuffix(path, "/stitch")) || !strings.HasSuffix(path, "/stitch") && (!strings.Contains(body, "scrap") || strings.Contains(body, "yarn") != (all || viewer == "bob")) {
				t.Fatal(viewer, path, w.Code, body)
			}
		}
	}
}

// The editing transaction starts before the scheduled launch. No visitor
// or background job has updated the row when the operator tries to rename it.
func TestChallengeScheduledIdentity(t *testing.T) {
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration))
	ctx := t.Context()
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "SELECT now()"); err != nil {
		t.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at,published) VALUES ('scheduled','Scheduled','Scheduled','Soon',clock_timestamp()+interval '100 milliseconds',now()+interval '1 day',true)`); err != nil {
		t.Fatal(err)
	}
	if _, err = tx.Exec(ctx, "SELECT pg_sleep(GREATEST(0,extract(epoch FROM starts_at-clock_timestamp()))) FROM craftsky_challenges"); err != nil {
		t.Fatal(err)
	}
	if _, err = tx.Exec(ctx, "UPDATE craftsky_challenges SET slug='changed'"); err == nil || !strings.Contains(err.Error(), "Public challenge identity is permanent") {
		t.Fatalf("rename after scheduled start: %v", err)
	}
}

func TestChallengePagination(t *testing.T) {
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration)+`
 INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at,published,display_priority)
 SELECT tag,tag,tag,tag,now()-interval '1 day',now()+interval '1 day',true,priority FROM (VALUES ('yarn',10),('stitch',10),('scrap',5)) x(tag,priority)`)
	deps := testDeps()
	deps.DB = pool
	mux := http.NewServeMux()
	AddRoutes(t.Context(), mux, deps)
	read := func(query string, want int) []byte {
		t.Helper()
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest("GET", "/v1/public/challenges?"+query, nil))
		if w.Code != want {
			t.Fatalf("%s returned %d: %s", query, w.Code, w.Body.String())
		}
		return w.Body.Bytes()
	}
	query := "limit=1"
	for i, want := range []string{"scrap", "stitch", "yarn"} {
		var page struct {
			Items  []struct{ Slug string }
			Cursor string
		}
		if err := json.Unmarshal(read(query, 200), &page); err != nil {
			t.Fatal(err)
		}
		if len(page.Items) != 1 || page.Items[0].Slug != want || (page.Cursor == "") != (i == 2) {
			t.Fatal(page)
		}
		query = "limit=1&cursor=" + page.Cursor
	}
	for _, bad := range []string{"limit=0", "limit=21", "limit=2&limit=1", "cursor=!", "cursor=eyJTbHVnIjoieWFybiJ9", "crafts=knitting"} {
		read(bad, 400)
	}
}

func TestChallengeEditSpanningLaunch(t *testing.T) {
	migration, err := testdb.ReadMigration("000163_challenges.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, string(migration))
	ctx := t.Context()
	if _, err = pool.Exec(ctx, `INSERT INTO craftsky_challenges(slug,hashtag,name,short_name,starts_at,ends_at,published) VALUES ('scheduled','Scheduled','Scheduled','Soon',clock_timestamp()+interval '500 milliseconds',now()+interval '1 day',true)`); err != nil {
		t.Fatal(err)
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "UPDATE craftsky_challenges SET slug='changed'"); err != nil {
		t.Fatal(err)
	}
	if _, err = pool.Exec(ctx, "SELECT pg_sleep(GREATEST(0,extract(epoch FROM starts_at-clock_timestamp()))) FROM craftsky_challenges"); err != nil {
		t.Fatal(err)
	}
	check := func() {
		var slug string
		if err := pool.QueryRow(ctx, "SELECT slug FROM craftsky_challenges WHERE published AND starts_at<=clock_timestamp()").Scan(&slug); err != nil || slug != "scheduled" {
			t.Fatalf("visible slug %q: %v", slug, err)
		}
	}
	check()
	if err = tx.Commit(ctx); err == nil {
		t.Fatal("committed rename after public availability")
	}
	check()
}
