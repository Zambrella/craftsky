package tap

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/ipld/go-ipld-prime/codec/dagcbor"
	"github.com/ipld/go-ipld-prime/codec/dagjson"
	"github.com/ipld/go-ipld-prime/node/basicnode"
)

func TestRelayMatchesProductionTap(t *testing.T) {
	config, err := os.ReadFile("../../../render.yaml")
	if err != nil {
		t.Fatal(err)
	}
	found := regexp.MustCompile(`- key: TAP_RELAY_URL\s+value: https://([^\s]+)`).FindSubmatch(config)
	if len(found) != 2 || productionRelayURL != "wss://"+string(found[1])+"/xrpc/com.atproto.sync.subscribeRepos" {
		t.Fatal("lag probe must sample the same relay as production Tap")
	}
}

func relayFrame(t *testing.T, header, body string) []byte {
	t.Helper()
	var buf bytes.Buffer
	for _, raw := range []string{header, body} {
		nb := basicnode.Prototype.Map.NewBuilder()
		if err := dagjson.Decode(nb, strings.NewReader(raw)); err != nil {
			t.Fatal(err)
		}
		if err := dagcbor.Encode(nb.Build(), &buf); err != nil {
			t.Fatal(err)
		}
	}
	return buf.Bytes()
}

func TestDecodeRelayTime(t *testing.T) {
	const header = `{"op":1,"t":"#commit"}`
	const body = `{"seq":36520593977,"time":"2026-12-15T16:09:56.159Z","ops":[{"time":"other"}]}`
	for _, kind := range []string{"#commit", "#account", "#identity", "#sync"} {
		stamp, err := decodeRelayTime(relayFrame(t, strings.Replace(header, "#commit", kind, 1), body), 36520593977)
		if err != nil || stamp.Format(time.RFC3339Nano) != "2026-12-15T16:09:56.159Z" {
			t.Fatalf("%s: %s, %v", kind, stamp, err)
		}
	}
	for name, frame := range map[string][]byte{
		"truncated":         {0xa2, 0x61},
		"control":           relayFrame(t, `{"op":1,"t":"#info"}`, body),
		"error":             relayFrame(t, `{"op":-1,"t":"#commit"}`, body),
		"unrelated cursor":  relayFrame(t, header, strings.Replace(body, "36520593977", "36520593978", 1)),
		"timestamp missing": relayFrame(t, header, `{"seq":36520593977}`),
		"invalid time":      relayFrame(t, header, `{"seq":36520593977,"time":"invalid"}`),
		"trailing data":     append(relayFrame(t, header, body), 0),
	} {
		if _, err := decodeRelayTime(frame, 36520593977); err == nil {
			t.Errorf("accepted %s", name)
		}
	}
}

func TestTelemetryRelayPoll(t *testing.T) {
	var cursor atomic.Int64
	adminServer := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprintf(w, `{"firehose":%d,"resync_buffer":2,"outbox_buffer":0}`, cursor.Load())
	}))
	defer adminServer.Close()
	admin, err := NewAdminClient(adminServer.URL, adminServer.Client())
	if err != nil {
		t.Fatal(err)
	}
	frames := map[string][][]byte{}
	now := time.Now().UTC()
	for i, age := range []time.Duration{time.Second, time.Hour, 0, time.Second, 2 * time.Second} {
		if i == 2 {
			continue
		}
		key := fmt.Sprint(i * 5)
		for j := range 5 {
			eventAge := age
			if i == 3 && j == 4 {
				eventAge = -time.Hour
			}
			frames[key] = append(frames[key], relayFrame(t, `{"op":1,"t":"#commit"}`,
				fmt.Sprintf(`{"seq":%d,"time":%q,"repo":"relay-private-canary"}`, i*5+j+1, now.Add(-eventAge).Format(time.RFC3339Nano))))
		}
	}
	var requests atomic.Int64
	relay := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		key := r.URL.Query().Get("cursor")
		if key != fmt.Sprint(cursor.Load()-5) || r.Header.Get("Authorization") != "" {
			t.Error("unexpected relay request")
		}
		window, ok := frames[key]
		if !ok {
			http.Error(w, "relay-private-canary", http.StatusBadGateway)
			return
		}
		conn, err := websocket.Accept(w, r, nil)
		if err != nil {
			t.Error(err)
			return
		}
		defer conn.CloseNow()
		for _, frame := range window {
			if err := conn.Write(r.Context(), websocket.MessageBinary, frame); err != nil {
				t.Error(err)
				return
			}
		}
	}))
	defer relay.Close()
	var reported []float64
	c := WithTelemetry(waitingConsumer{}, admin, true, func(seconds float64) { reported = append(reported, seconds) }).(*telemetryConsumer)
	if c.relayURL != productionRelayURL {
		t.Fatal("production probe disabled")
	}
	c.relayURL = relay.URL
	for i, want := range []string{"unknown", "progressing", "lagging", "unknown", "unknown", "progressing"} {
		cursor.Store(int64(i * 5))
		before := len(reported)
		c.poll(t.Context())
		s := c.Telemetry()
		if s.RelayLagSeconds == nil {
			if len(reported) != before {
				t.Fatal("reported unavailable lag")
			}
		} else if len(reported) != before+1 || reported[before] != *s.RelayLagSeconds {
			t.Fatal("expected one gauge matching health telemetry")
		}
		if s.Status != want || *s.FirehoseCursor != cursor.Load() || *s.ResyncDepth != 2 || requests.Load() != int64(i) {
			t.Fatalf("cursor %d: got %+v, requests %d", i, s, requests.Load())
		}
		if i == 2 && (s.RelayLagSeconds == nil || *s.RelayLagSeconds < 3599 || s.LastCursorAdvanceAt == nil) {
			t.Fatal("a progressing cursor with a backlog must expose measured lag")
		}
		if (i == 0 || i == 3 || i == 4) && s.RelayLagSeconds != nil {
			t.Fatal("unavailable timestamp reported as measured")
		}
		if i == 5 && (s.RelayLagSeconds == nil || *s.RelayLagSeconds > 10) {
			t.Fatal("fresh sample did not recover")
		}
		data, err := json.Marshal(s)
		if err != nil || bytes.Contains(data, []byte("canary")) {
			t.Fatal("unsafe public telemetry")
		}
	}
}

func TestRelayLagThresholdAndStall(t *testing.T) {
	now := time.Now().UTC()
	c := &telemetryConsumer{relayURL: productionRelayURL}
	record := func(cursor int64, age time.Duration, at time.Time) {
		seconds := age.Seconds()
		c.record(Telemetry{FirehoseCursor: &cursor, RelayLagSeconds: &seconds}, nil, at)
	}
	record(1, time.Second, now.Add(-time.Minute))
	record(2, 5*time.Minute-time.Millisecond, now)
	if c.snapshot(now).Status != "progressing" {
		t.Fatal("premature lag alert")
	}
	record(3, 5*time.Minute, now)
	if c.snapshot(now).Status != "lagging" {
		t.Fatal("missed threshold")
	}
	if s := c.snapshot(now.Add(3 * time.Minute)); s.Status != "unknown" || s.RelayLagSeconds != nil {
		t.Fatal("stale measurement")
	}
	record(3, 15*time.Minute, now.Add(10*time.Minute))
	if c.snapshot(now.Add(10*time.Minute)).Status != "stalled" {
		t.Fatal("stall must take precedence")
	}
}

func TestRelayRefusesRedirectsAndHonorsCancellation(t *testing.T) {
	started := make(chan struct{})
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/redirect":
			http.Redirect(w, r, "/unexpected", http.StatusTemporaryRedirect)
		case "/wait":
			conn, err := websocket.Accept(w, r, nil)
			if err != nil {
				t.Error(err)
				return
			}
			defer conn.CloseNow()
			close(started)
			_, _, _ = conn.Read(r.Context())
		default:
			t.Error("followed relay redirect")
		}
	}))
	defer server.Close()
	if _, err := relayMedianTime(t.Context(), server.URL+"/redirect", 5, time.Now()); err == nil {
		t.Fatal("accepted redirect")
	}
	ctx, cancel := context.WithCancel(t.Context())
	defer cancel()
	done := make(chan error, 1)
	go func() { _, err := relayMedianTime(ctx, server.URL+"/wait", 5, time.Now()); done <- err }()
	select {
	case <-started:
	case <-time.After(2 * time.Second):
		t.Fatal("relay did not connect")
	}
	cancel()
	select {
	case err := <-done:
		if err == nil {
			t.Fatal("cancellation ignored")
		}
	case <-time.After(time.Second):
		t.Fatal("relay probe delayed shutdown")
	}
}

func TestRelayMedianWindow(t *testing.T) {
	sampledAt := time.Date(2026, 12, 16, 15, 55, 52, 907860935, time.UTC)
	for _, tc := range []struct {
		name string
		ages []int
		want int
	}{
		{"observed outlier", []int{352, 286, 257349726, 303, 144}, 303},
		{"two old including cursor", []int{500000, 250, 120, 180, 600000}, 250},
		{"majority delayed", []int{1, 900000, 800000, 2, 700000}, 700000},
		{"truncated", []int{100, 200, 300, 400}, -1},
		{"gap", []int{100, 200, 300, 400, 500}, -1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var frames [][]byte
			for i, ms := range tc.ages {
				seq := 101 + i
				if tc.name == "gap" && i == 4 {
					seq++
				}
				frames = append(frames, relayFrame(t, `{"op":1,"t":"#commit"}`, fmt.Sprintf(`{"seq":%d,"time":%q}`, seq, sampledAt.Add(-time.Duration(ms)*time.Millisecond).Format(time.RFC3339Nano))))
			}
			server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Query().Get("cursor") != "100" {
					t.Error("wrong window")
				}
				conn, err := websocket.Accept(w, r, nil)
				if err != nil {
					t.Error(err)
					return
				}
				defer conn.CloseNow()
				for _, frame := range frames {
					if err := conn.Write(r.Context(), websocket.MessageBinary, frame); err != nil {
						t.Error(err)
						return
					}
				}
			}))
			defer server.Close()
			stamp, err := relayMedianTime(t.Context(), server.URL, 105, sampledAt)
			if tc.want < 0 {
				if err == nil {
					t.Fatal("accepted invalid window")
				}
				return
			}
			if err != nil || sampledAt.Sub(stamp) != time.Duration(tc.want)*time.Millisecond {
				t.Fatalf("got age %v, err %v", sampledAt.Sub(stamp), err)
			}
		})
	}
}

func TestRelayDeadlineDuringWindow(t *testing.T) {
	now := time.Now().UTC()
	first := relayFrame(t, `{"op":1,"t":"#commit"}`, fmt.Sprintf(`{"seq":101,"time":%q}`, now.Format(time.RFC3339Nano)))
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		conn, err := websocket.Accept(w, r, nil)
		if err != nil {
			t.Error(err)
			return
		}
		defer conn.CloseNow()
		if err := conn.Write(r.Context(), websocket.MessageBinary, first); err != nil {
			t.Error(err)
			return
		}
		_, _, _ = conn.Read(r.Context())
	}))
	defer server.Close()
	ctx, cancel := context.WithTimeout(t.Context(), 500*time.Millisecond)
	defer cancel()
	if _, err := relayMedianTime(ctx, server.URL, 105, now); err == nil || ctx.Err() != context.DeadlineExceeded {
		t.Fatalf("expected deadline on partial window, got %v", err)
	}
}
