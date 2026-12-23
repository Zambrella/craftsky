package observability

import "testing"

func TestOAuthCompletionOnlyEmitsKnownStages(t *testing.T) {
	r := NewInMemoryMetricRecorder()
	o := New(Config{MetricRecorder: r})
	o.ObserveOAuthCompletion(t.Context(), "confirmed")
	o.ObserveOAuthCompletion(t.Context(), "code=secret-canary")
	calls := r.Calls()
	if len(calls) != 1 || len(calls[0].Attributes) != 1 || calls[0].Attributes["stage"] != "confirmed" {
		t.Fatal("unexpected completion metric")
	}
}
