package routes

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"social.craftsky/appview/internal/testdb"
)

func TestHomeFeedPreferenceRoutesSaveAndReadOnlyForTheAuthenticatedAccount(t *testing.T) {
	migration, err := testdb.ReadMigration("000143_home_feed_preferences.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	pool := testdb.WithSchema(t, `
		CREATE TABLE craftsky_profiles (did TEXT PRIMARY KEY);
		INSERT INTO craftsky_profiles (did) VALUES ('did:plc:alice'), ('did:plc:bob');
		CREATE TABLE owner_lifecycles (
			owner_did TEXT PRIMARY KEY,
			state TEXT NOT NULL,
			generation BIGINT NOT NULL,
			auth_epoch BIGINT NOT NULL,
			transition_reason TEXT NOT NULL,
			transitioned_at TIMESTAMPTZ NOT NULL,
			terminal_at TIMESTAMPTZ,
			purge_completed_at TIMESTAMPTZ,
			created_at TIMESTAMPTZ NOT NULL,
			updated_at TIMESTAMPTZ NOT NULL
		);
		INSERT INTO owner_lifecycles (
			owner_did, state, generation, auth_epoch, transition_reason,
			transitioned_at, created_at, updated_at
		) VALUES
			('did:plc:alice', 'active', 1, 1, 'test', now(), now(), now()),
			('did:plc:bob', 'active', 1, 1, 'test', now(), now(), now());
	`+string(migration))
	deps := testDeps()
	deps.DB = pool
	deps.OwnerLifecycles = newRouteOwnerLifecycleStore(t, pool)
	mux := http.NewServeMux()
	AddRoutes(t.Context(), mux, deps)

	const path = "/v1/home/feed-preferences"
	const defaults = `{"feedOrder":[],"hiddenFeedIds":[]}`
	const reordered = `{"feedOrder":["challenges","projects:knitting","following","extended-network"],"hiddenFeedIds":[]}`
	const hidden = `{"feedOrder":["challenges","projects:knitting","extended-network","following"],"hiddenFeedIds":["challenges","following"]}`
	const otherHidden = `{"feedOrder":["challenges","projects:knitting","following","extended-network"],"hiddenFeedIds":["extended-network"]}`

	withRevision := func(layout string, revision int) string {
		return fmt.Sprintf(`%s,"revision":%d}`, strings.TrimSuffix(layout, "}"), revision)
	}

	request := func(method, target, owner, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, target, strings.NewReader(body))
		if owner != "" {
			r.Header.Set("Authorization", "Bearer test")
			r.Header.Set("X-Dev-DID", owner)
			r.Header.Set("X-Craftsky-Device-Id", "test-device")
		}
		r.Header.Set("Content-Type", "application/json")
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	assertPreferences := func(w *httptest.ResponseRecorder, want string) {
		t.Helper()
		if w.Code != http.StatusOK || strings.TrimSpace(w.Body.String()) != want {
			t.Fatalf("status = %d, body = %s, want %s", w.Code, w.Body.String(), want)
		}
		if cacheControl := w.Header().Get("Cache-Control"); cacheControl != "no-store" {
			t.Fatalf("Cache-Control = %q, want no-store", cacheControl)
		}
	}

	for method, body := range map[string]string{http.MethodGet: "", http.MethodPut: withRevision(defaults, 0)} {
		if w := request(method, path, "", body); w.Code != http.StatusUnauthorized {
			t.Fatalf("guest %s status = %d, body = %s", method, w.Code, w.Body.String())
		}
	}
	assertPreferences(request(http.MethodGet, path, "did:plc:alice", ""), withRevision(defaults, 0))
	assertPreferences(request(http.MethodPut, path, "did:plc:alice", withRevision(defaults, 0)), withRevision(defaults, 1))
	assertPreferences(request(http.MethodGet, path, "did:plc:alice", ""), withRevision(defaults, 1))
	assertPreferences(request(http.MethodPut, path, "did:plc:alice", withRevision(reordered, 1)), withRevision(reordered, 2))
	assertPreferences(request(http.MethodGet, path, "did:plc:alice", ""), withRevision(reordered, 2))
	assertPreferences(request(http.MethodPut, path, "did:plc:alice", withRevision(hidden, 2)), withRevision(hidden, 3))

	for _, invalid := range []struct {
		name   string
		target string
		body   string
	}{
		{"all hidden", path, withRevision(`{"feedOrder":["following"],"hiddenFeedIds":["following"]}`, 3)},
		{"duplicate order", path, withRevision(`{"feedOrder":["following","following"],"hiddenFeedIds":[]}`, 3)},
		{"duplicate hidden IDs", path, withRevision(`{"feedOrder":["following","extended-network","projects:knitting"],"hiddenFeedIds":["following","following"]}`, 3)},
		{"hidden feed not listed", path, withRevision(`{"feedOrder":["following","extended-network"],"hiddenFeedIds":["projects:knitting"]}`, 3)},
		{"malformed feed ID", path, withRevision(`{"feedOrder":["following","projects:unknown/craft"],"hiddenFeedIds":[]}`, 3)},
		{"missing lists", path, `{"revision":3}`},
		{"missing revision", path, defaults},
		{"negative revision", path, withRevision(defaults, -1)},
		{"null revision", path, `{"feedOrder":[],"hiddenFeedIds":[],"revision":null}`},
		{"fractional revision", path, `{"feedOrder":[],"hiddenFeedIds":[],"revision":1.5}`},
		{"trailing body", path, withRevision(defaults, 3) + ` {}`},
		{"account in query", path + "?did=did:plc:bob", withRevision(defaults, 3)},
		{"account in body", path, `{"feedOrder":[],"hiddenFeedIds":[],"revision":3,"did":"did:plc:bob"}`},
	} {
		t.Run(invalid.name, func(t *testing.T) {
			w := request(http.MethodPut, invalid.target, "did:plc:alice", invalid.body)
			if w.Code != http.StatusBadRequest || !strings.Contains(w.Body.String(), `"error":"invalid_request"`) {
				t.Fatalf("status = %d, body = %s", w.Code, w.Body.String())
			}
		})
	}
	assertPreferences(request(http.MethodGet, path, "did:plc:alice", ""), withRevision(hidden, 3))
	assertPreferences(request(http.MethodGet, path, "did:plc:bob", ""), withRevision(defaults, 0))

	assertConflict := func(response *httptest.ResponseRecorder) {
		t.Helper()
		body := response.Body.String()
		if response.Code != http.StatusConflict || !strings.Contains(body, `"error":"home_feed_preferences_conflict"`) ||
			strings.Contains(body, `"feedOrder"`) || strings.Contains(body, `"hiddenFeedIds"`) {
			t.Fatalf("expected a conflict without preference data, got %d and %s", response.Code, body)
		}
	}
	assertConflict(request(http.MethodPut, path, "did:plc:bob", withRevision(hidden, 1)))
	assertPreferences(request(http.MethodGet, path, "did:plc:bob", ""), withRevision(defaults, 0))

	for _, revision := range []int{0, 1} {
		// Both editors began from the same revision. Only one may persist its
		// change, whether they race to create a row or to replace an existing one.
		type attempt struct {
			layout   string
			response *httptest.ResponseRecorder
		}
		start := make(chan struct{})
		results := make(chan attempt, 2)
		for _, layout := range []string{hidden, otherHidden} {
			go func() {
				<-start
				results <- attempt{layout: layout, response: request(http.MethodPut, path, "did:plc:bob", withRevision(layout, revision))}
			}()
		}
		close(start)
		winner, stale := <-results, <-results
		if winner.response.Code == http.StatusConflict {
			winner, stale = stale, winner
		}
		assertPreferences(winner.response, withRevision(winner.layout, revision+1))
		assertConflict(stale.response)
		assertPreferences(request(http.MethodGet, path, "did:plc:bob", ""), withRevision(winner.layout, revision+1))
	}

	const next = `{"feedOrder":["projects:knitting","following","extended-network"],"hiddenFeedIds":["following","extended-network"]}`
	assertPreferences(request(http.MethodPut, path, "did:plc:bob", withRevision(next, 2)), withRevision(next, 3))
	assertPreferences(request(http.MethodGet, path, "did:plc:bob", ""), withRevision(next, 3))
}
