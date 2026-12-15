package main

import (
	"bytes"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestTapStatusUsesTelemetryWhenAvailable(t *testing.T) {
	for _, tt := range []struct {
		name, status, lag, lastEvent string
		connected                    bool
		wantExit                     int
		wantProgress, wantLag        string
	}{
		{"lag despite activity", "lagging", "9572.5", "2026-12-15T18:51:01Z", true, 1, "lagging", "9572.5s"},
		{"quiet feed", "progressing", "0", "", true, 0, "progressing", "0.0s"},
		{"stalled", "stalled", "null", "2026-12-15T18:51:01Z", true, 1, "stalled", "unknown"},
		{"unknown", "unknown", "null", "2026-12-15T18:51:01Z", true, 1, "unknown", "unknown"},
		{"unrecognized", "status-canary", "null", "2026-12-15T18:51:01Z", true, 1, "unknown", "unknown"},
		{"disconnected", "progressing", "1.3", "2026-12-15T18:51:01Z", false, 1, "progressing", "1.3s"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				fmt.Fprintf(w, `{"tap":{"connected":%t,"last_event_at":%q,"telemetry":{"status":%q,"relayLagSeconds":%s}}}`, tt.connected, tt.lastEvent, tt.status, tt.lag)
			}))
			defer srv.Close()
			var out bytes.Buffer
			code := tapStatus(srv.URL, "", &out)
			if code != tt.wantExit || !strings.Contains(out.String(), "progress:          "+tt.wantProgress) ||
				!strings.Contains(out.String(), "relay_lag:         "+tt.wantLag) || strings.Contains(out.String(), "canary") {
				t.Fatalf("exit code %d, output %q", code, out.String())
			}
		})
	}
}

func TestTapStatusExitConnected(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"status":"ok","db":"ok","tap":{"connected":true,"last_event_at":"2026-04-17T14:23:11Z","reconnect_attempt":0,"last_error":""}}`))
	}))
	defer srv.Close()

	code := tapStatus(srv.URL, "", nil)
	if code != 0 {
		t.Errorf("exit code = %d, want 0", code)
	}
}

func TestTapStatusExitDisconnected(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"status":"degraded","db":"ok","tap":{"connected":false,"last_event_at":"","reconnect_attempt":3,"last_error":"dial tcp: ..."}}`))
	}))
	defer srv.Close()

	code := tapStatus(srv.URL, "", nil)
	if code != 1 {
		t.Errorf("exit code = %d, want 1", code)
	}
}

func TestTapStatusExitTransport(t *testing.T) {
	// Point at a closed port.
	code := tapStatus("http://127.0.0.1:1", "", nil)
	if code != 2 {
		t.Errorf("exit code = %d, want 2", code)
	}
}

func TestTapStatusExitNon2xx(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
		_, _ = w.Write([]byte(`{"tap":{"connected":false}}`))
	}))
	defer srv.Close()

	code := tapStatus(srv.URL, "", nil)
	if code != 2 {
		t.Errorf("exit code = %d, want 2 (non-2xx should be transport error, not disconnected)", code)
	}
}

func TestTapStatusExitGarbageBody(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte("not json"))
	}))
	defer srv.Close()

	code := tapStatus(srv.URL, "", nil)
	if code != 2 {
		t.Errorf("exit code = %d, want 2 (parse error)", code)
	}
}

func TestTapStatusReportsCursor(t *testing.T) {
	appview := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"status":"ok","db":"ok","tap":{"connected":true,"last_event_at":"2026-04-17T14:23:11Z","reconnect_attempt":0,"last_error":""}}`))
	}))
	defer appview.Close()
	tapServer := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/stats/cursors" {
			http.NotFound(w, r)
			return
		}
		_, _ = w.Write([]byte(`{"firehose":33455313326,"list_repos":""}`))
	}))
	defer tapServer.Close()

	var out bytes.Buffer
	code := tapStatus(appview.URL, tapServer.URL, &out)
	if code != 0 {
		t.Fatalf("exit code = %d, want 0", code)
	}
	if !strings.Contains(out.String(), "firehose_cursor:   33455313326") {
		t.Fatalf("output = %q, want firehose cursor", out.String())
	}
}

func TestTapStatusConnectedWithoutEventsWarns(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"status":"degraded","db":"ok","tap":{"connected":true,"last_event_at":"","reconnect_attempt":0,"last_error":""}}`))
	}))
	defer srv.Close()

	var out bytes.Buffer
	code := tapStatus(srv.URL, "", &out)
	if code != 1 {
		t.Fatalf("exit code = %d, want 1", code)
	}
	if !strings.Contains(out.String(), "warning: connected but no Tap events received since AppView started") {
		t.Fatalf("output = %q, want no-events warning", out.String())
	}
}

func TestTapHTTPBaseURL(t *testing.T) {
	tests := []struct {
		name string
		in   string
		want string
	}{
		{name: "ws channel", in: "ws://tap:2480/channel", want: "http://tap:2480"},
		{name: "wss channel", in: "wss://tap.example/channel", want: "https://tap.example"},
		{name: "http base", in: "http://tap:2480", want: "http://tap:2480"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, err := tapHTTPBaseURL(tt.in)
			if err != nil {
				t.Fatalf("tapHTTPBaseURL: %v", err)
			}
			if got != tt.want {
				t.Fatalf("tapHTTPBaseURL(%q) = %q, want %q", tt.in, got, tt.want)
			}
		})
	}
}

func TestTapHTTPBaseURLUnsupportedScheme(t *testing.T) {
	if _, err := tapHTTPBaseURL("ftp://tap/channel"); err == nil {
		t.Fatal("tapHTTPBaseURL unsupported scheme err = nil, want error")
	}
}

func TestDiffRepoRecords(t *testing.T) {
	indexedAt := time.Date(2026, 6, 27, 20, 0, 0, 0, time.UTC)
	local := map[string]repoRecord{
		"at://did:plc:a/social.craftsky.feed.post/stale":    {URI: "at://did:plc:a/social.craftsky.feed.post/stale", CID: "local-stale", Rkey: "stale", IndexedAt: indexedAt},
		"at://did:plc:a/social.craftsky.feed.post/same":     {URI: "at://did:plc:a/social.craftsky.feed.post/same", CID: "same", Rkey: "same"},
		"at://did:plc:a/social.craftsky.feed.post/mismatch": {URI: "at://did:plc:a/social.craftsky.feed.post/mismatch", CID: "old", Rkey: "mismatch"},
	}
	remote := map[string]repoRecord{
		"at://did:plc:a/social.craftsky.feed.post/same":     {URI: "at://did:plc:a/social.craftsky.feed.post/same", CID: "same", Rkey: "same"},
		"at://did:plc:a/social.craftsky.feed.post/mismatch": {URI: "at://did:plc:a/social.craftsky.feed.post/mismatch", CID: "new", Rkey: "mismatch"},
		"at://did:plc:a/social.craftsky.feed.post/missing":  {URI: "at://did:plc:a/social.craftsky.feed.post/missing", CID: "remote-missing", Rkey: "missing"},
	}

	diff := diffRepoRecords(local, remote)
	if len(diff.StaleLocal) != 1 || diff.StaleLocal[0].Rkey != "stale" {
		t.Fatalf("stale local = %+v, want stale", diff.StaleLocal)
	}
	if len(diff.MissingLocal) != 1 || diff.MissingLocal[0].Rkey != "missing" {
		t.Fatalf("missing local = %+v, want missing", diff.MissingLocal)
	}
	if len(diff.CIDMismatch) != 1 || diff.CIDMismatch[0].LocalCID != "old" || diff.CIDMismatch[0].PDSCID != "new" {
		t.Fatalf("cid mismatch = %+v, want old/new", diff.CIDMismatch)
	}
}

func TestRkeyFromURI(t *testing.T) {
	got := rkeyFromURI("at://did:plc:a/social.craftsky.feed.post/3abc")
	if got != "3abc" {
		t.Fatalf("rkeyFromURI = %q, want 3abc", got)
	}
}
