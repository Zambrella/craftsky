package observability

import (
	"context"
	"encoding/json"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/getsentry/sentry-go"
	"social.craftsky/appview/internal/auth"
)

func TestInMemoryMetricsRecordAppViewDomainMethods(t *testing.T) {
	recorder := NewInMemoryMetricRecorder()
	ctx := context.Background()

	recorder.HTTPRequestStarted(ctx, "GET", "/v1/whoami")
	recorder.HTTPRequestFinished(ctx, "GET", "/v1/whoami", 200, 150*time.Millisecond, 42)
	recorder.DBOperation(ctx, "search.posts", "/v1/search/posts", "some", 25*time.Millisecond)
	recorder.PDSOperation(ctx, "post.create", "pds_request", "success", "none", 40*time.Millisecond)
	recorder.TapConnected(ctx, true)
	recorder.TapEventReceived(ctx, "record")
	recorder.TapEventAcknowledged(ctx, "success")
	recorder.TapIndexerRecord(ctx, "social.craftsky.feed.post", "indexed", "none", 10*time.Millisecond)

	calls := recorder.Calls()
	for _, want := range []string{
		"craftsky_appview_http_requests_in_flight",
		"craftsky_appview_http_requests_total",
		"craftsky_appview_http_request_duration_seconds",
		"craftsky_appview_http_response_size_bytes",
		"craftsky_appview_db_operation_duration_seconds",
		"craftsky_appview_pds_write_duration_seconds",
		"craftsky_appview_tap_connected",
		"craftsky_appview_tap_events_received_total",
		"craftsky_appview_tap_events_acknowledged_total",
		"craftsky_appview_tap_indexer_records_total",
		"craftsky_appview_tap_indexer_handling_duration_seconds",
	} {
		if !metricCallsContain(calls, want) {
			t.Fatalf("metric calls missing %q: %#v", want, calls)
		}
	}
	for _, call := range calls {
		for key, value := range call.Attributes {
			if key == "run_id" {
				t.Fatalf("metric call includes high-cardinality run_id attribute: %#v", call)
			}
			if strings.Contains(value, "did:") || strings.Contains(value, "secret") {
				t.Fatalf("metric call includes forbidden attribute value: %#v", call)
			}
		}
	}
}

func TestObserverSentryMetricsRequireExplicitMetricsGate(t *testing.T) {
	ctx := context.Background()

	disabledTransport := &sentry.MockTransport{}
	disabled := New(Config{
		Env:             "test",
		SentryDSN:       "https://public@example.invalid/1",
		SentryTransport: disabledTransport,
	})
	disabled.ObserveTapRelayLag(60)
	disabled.ObserveHTTPRequest("GET", "/v1/whoami", 200, time.Millisecond, 12)
	if !disabled.Flush(50 * time.Millisecond) {
		t.Fatal("disabled Flush returned false")
	}
	if metrics := sentryMetricNames(disabledTransport.Events()); len(metrics) != 0 {
		t.Fatalf("DSN-only observer emitted metrics %v, want none", metrics)
	}

	enabledTransport := &sentry.MockTransport{}
	enabled := New(Config{
		Env:             "test",
		SentryDSN:       "https://public@example.invalid/1",
		SentryTransport: enabledTransport,
		MetricsEnabled:  true,
	})
	enabled.BeginHTTPRequest("GET", "/v1/whoami")
	enabled.EndHTTPRequest("GET", "/v1/whoami")
	enabled.ObserveHTTPRequest("GET", "/v1/whoami", 200, time.Millisecond, 12)
	enabled.ObserveDB(ctx, DBOperation{Operation: "search.posts", RoutePattern: "/v1/search/posts"}, func(context.Context) error {
		return nil
	})
	if !enabled.Flush(time.Second) {
		t.Fatal("enabled Flush returned false")
	}

	names := sentryMetricNames(enabledTransport.Events())
	for _, want := range []string{
		"craftsky_appview_http_requests_total",
		"craftsky_appview_http_request_duration_seconds",
		"craftsky_appview_http_response_size_bytes",
		"craftsky_appview_db_operation_duration_seconds",
	} {
		if !slices.Contains(names, want) {
			t.Fatalf("Sentry metric names missing %q in %v", want, names)
		}
	}
}

func TestObserverHTTPInFlightRecordsConcurrentActiveCounts(t *testing.T) {
	recorder := NewInMemoryMetricRecorder()
	observer := New(Config{Env: "test", MetricRecorder: recorder})

	firstRoutePattern := observer.BeginHTTPRequest("GET", "/v1/whoami")
	secondRoutePattern := observer.BeginHTTPRequest("GET", "/v1/whoami")
	observer.EndHTTPRequest("GET", firstRoutePattern)
	observer.EndHTTPRequest("GET", secondRoutePattern)

	var values []float64
	for _, call := range recorder.Calls() {
		if call.Name == "craftsky_appview_http_requests_in_flight" {
			values = append(values, call.Value)
		}
	}
	if !slices.Equal(values, []float64{1, 2, 1, 0}) {
		t.Fatalf("in-flight values = %v, want [1 2 1 0]", values)
	}
}

func TestObserverMetricRecorderCoversRepresentativeOperations(t *testing.T) {
	recorder := NewInMemoryMetricRecorder()
	observer := New(Config{Env: "test", MetricRecorder: recorder})
	ctx := context.Background()

	observer.BeginHTTPRequest("GET", "/v1/whoami")
	observer.EndHTTPRequest("GET", "/v1/whoami")
	observer.ObserveHTTPRequest("GET", "/v1/whoami", 200, time.Millisecond, 12)
	if err := observer.ObserveDB(ctx, DBOperation{Operation: "search.posts", RoutePattern: "/v1/search/posts"}, func(context.Context) error {
		return nil
	}); err != nil {
		t.Fatalf("ObserveDB: %v", err)
	}
	wrappedFactory := observer.WrapPDSFactory(func(context.Context, syntax.DID, string) (auth.PDSClient, error) {
		return fakePDSClient{}, nil
	})
	client, err := wrappedFactory(ctx, syntax.DID("did:plc:writer"), "session-secret")
	if err != nil {
		t.Fatalf("wrappedFactory: %v", err)
	}
	_, _, _ = client.CreateRecord(ctx, syntax.DID("did:plc:writer"), "social.craftsky.feed.post", map[string]any{"text": "secret body"})
	observer.SetTapConnected(true)
	observer.ObserveTapEventReceived("record")
	observer.ObserveTapEventAcknowledged(nil)
	observer.ObserveIndexerHandled("social.craftsky.feed.post", nil, time.Millisecond)

	calls := recorder.Calls()
	for _, want := range []string{
		"craftsky_appview_http_requests_total",
		"craftsky_appview_db_operation_duration_seconds",
		"craftsky_appview_pds_write_duration_seconds",
		"craftsky_appview_tap_connected",
		"craftsky_appview_tap_events_received_total",
		"craftsky_appview_tap_events_acknowledged_total",
		"craftsky_appview_tap_indexer_records_total",
	} {
		if !metricCallsContain(calls, want) {
			t.Fatalf("metric recorder calls missing %q: %#v", want, calls)
		}
	}
	for _, call := range calls {
		if err := ValidateMetricCall(call); err != nil {
			t.Fatalf("metric call failed validation: %v; call=%#v", err, call)
		}
	}
}

func metricCallsContain(calls []MetricCall, name string) bool {
	for _, call := range calls {
		if call.Name == name {
			return true
		}
	}
	return false
}

func sentryMetricNames(events []*sentry.Event) []string {
	var names []string
	for _, event := range events {
		for _, metric := range event.Metrics {
			names = append(names, metric.Name)
		}
	}
	slices.Sort(names)
	return slices.Compact(names)
}

func TestTapLagOnlyMetric(t *testing.T) {
	transport := &sentry.MockTransport{}
	observer := New(Config{Env: "prod", SentryDSN: "https://public@example.invalid/1", SentryTransport: transport, TapLagEnabled: true})
	observer.ObserveHTTPRequest("GET", "/private-canary", 200, time.Second, 5)
	observer.ObserveTapRelayLag(60.25)
	if !observer.Flush(time.Second) {
		t.Fatal("flush failed")
	}
	if names := sentryMetricNames(transport.Events()); !slices.Equal(names, []string{"tap.relay_lag_seconds"}) {
		t.Fatalf("unexpected metrics %v", names)
	}
	for _, event := range transport.Events() {
		for _, m := range event.Metrics {
			raw, err := json.Marshal(m)
			if err != nil || !strings.Contains(string(raw), `"value":60.25`) || strings.Contains(string(raw), "private-canary") || m.Unit != "second" || m.Type != "gauge" {
				t.Fatalf("unexpected gauge %+v", m)
			}
		}
	}
}

func TestWriteIndexTelemetry(t *testing.T) {
	recorder := NewInMemoryMetricRecorder()
	o := &Observer{metricRecorder: recorder}
	_, finish := o.StartWriteIndex(t.Context(), "project")
	finish("ready")
	_, finish = o.StartWriteIndex(t.Context(), "did:plc:canary")
	finish("secret-canary")
	calls := recorder.Calls()
	raw, err := json.Marshal(calls)
	if err != nil || len(calls) != 4 || calls[0].Attributes["stage"] != "project" || calls[0].Attributes["result"] != "ready" || strings.Contains(string(raw), "canary") {
		t.Fatalf("unexpected serialized metrics %s %v", raw, err)
	}
}

func TestWriteIndexQueueMetrics(t *testing.T) {
	r := NewInMemoryMetricRecorder()
	o := &Observer{metricRecorder: r}
	o.WriteIndexQueue(t.Context(), "application", 2, 3*time.Second)
	o.WriteIndexQueue(t.Context(), "observation", 5, time.Hour)
	calls := r.Calls()
	if len(calls) != 4 || calls[0].Value != 2 || calls[1].Value != 3 || calls[2].Value != 5 || calls[3].Value != 3600 || calls[0].Attributes["queue"] == calls[2].Attributes["queue"] {
		t.Fatalf("queue gauges %+v", calls)
	}
}

func TestWriteIndexArrivalOrder(t *testing.T) {
	base := time.Unix(100, 0)
	for _, tc := range []struct {
		accepted, live time.Time
		order          string
		seconds        float64
	}{
		{base.Add(7 * time.Second), base.Add(2 * time.Second), "tap_first", 5},
		{base.Add(2 * time.Second), base.Add(7 * time.Second), "acceptance_first", 5},
		{base, base, "same_time", 0},
		{time.Time{}, base, "unknown", -1},
		{base, time.Time{}, "unknown", -1},
	} {
		r := NewInMemoryMetricRecorder()
		o := &Observer{metricRecorder: r}
		o.WriteArrival(t.Context(), tc.accepted, tc.live)
		calls := r.Calls()
		if len(calls) == 0 || calls[0].Attributes["order"] != tc.order || (tc.seconds < 0 && len(calls) != 1) || (tc.seconds >= 0 && (len(calls) != 2 || calls[1].Value != tc.seconds)) {
			t.Errorf("%s got %+v", tc.order, calls)
		}
	}
}

func TestWriteIndexSerializedSignalGates(t *testing.T) {
	for _, tc := range []struct {
		name             string
		metrics, tracing bool
		sample           float64
	}{
		{"both", true, true, 1}, {"zero sampling", true, true, 0}, {"metrics only", true, false, 0}, {"traces only", false, true, 1}, {"disabled", false, false, 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			transport := &sentry.MockTransport{}
			o := New(Config{Env: "test", SentryDSN: "https://public@example.invalid/1", SentryTransport: transport, MetricsEnabled: tc.metrics, TracingEnabled: tc.tracing, TracesSampleRate: tc.sample})
			ctx := WithPrivateDiagnosticContext(t.Context(), "did:plc:protectedowner", "private-schedule")
			ctx, finish := o.StartWriteIndex(ctx, "apply")
			_, end := o.StartWriteIndex(ctx, "project")
			end("success")
			_, bad := o.StartWriteIndex(ctx, "https://private.example/raw?token=secret-token")
			bad("private-payload")
			finish("ready")
			o.WriteArrival(ctx, time.Unix(7, 0), time.Unix(2, 0))
			o.WriteIndexQueue(ctx, "observation", 3, time.Second)
			if !o.Flush(2 * time.Second) {
				t.Fatal("flush failed")
			}
			events := transport.Events()
			names := sentryMetricNames(events)
			for _, name := range []string{writeCount, writeDuration, arrivalCount, arrivalGap, writePending, writeAge} {
				if slices.Contains(names, name) != tc.metrics {
					t.Errorf("missing or unexpected metric %s in %v", name, names)
				}
			}
			traces := 0
			for _, event := range events {
				if event.Transaction != "" {
					traces++
					if event.Transaction != "pds.index.apply" || len(event.Spans) != 2 || event.Spans[0].Op != "pds.index.project" || event.Spans[0].Data["result"] != "success" {
						t.Errorf("missing projection span on %q: %v", event.Transaction, event.Spans)
					}
				}
			}
			if (traces == 1) != (tc.tracing && tc.sample == 1) || traces > 1 {
				t.Errorf("transactions=%d", traces)
			}
			raw, err := json.Marshal(events)
			if err != nil {
				t.Fatal(err)
			}
			for _, canary := range []string{"protectedowner", "private-schedule", "private.example", "secret-token", "private-payload"} {
				if strings.Contains(string(raw), canary) {
					t.Errorf("serialized protected value %s", canary)
				}
			}
			if tc.metrics {
				for _, label := range []string{"tap_first", "observation", "ready", "project"} {
					if !strings.Contains(string(raw), label) {
						t.Errorf("missing %s", label)
					}
				}
			}
		})
	}
}
