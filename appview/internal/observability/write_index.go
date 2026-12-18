package observability

import (
	"context"
	"time"
)

const (
	writeCount    = "craftsky_appview_write_index_total"
	writeDuration = "craftsky_appview_write_index_duration_seconds"
)

func writeLabels(stage, result string) map[string]string {
	switch stage {
	case "command", "accept", "apply", "project", "verify", "observe", "recover", "repair", "tap_first", "write_first", "readiness":
	default:
		stage = "unknown"
	}
	switch result {
	case "rolled_back", "denied", "blocked", "rejected", "ready", "pending", "retry", "matched", "changed", "error", "success", "stale", "conflict", "duplicate", "superseded", "throttled":
	default:
		result = "unknown"
	}
	return map[string]string{"stage": stage, "result": result}
}

func (o *Observer) StartWriteIndex(ctx context.Context, stage string) (context.Context, func(string)) {
	if o == nil {
		return ctx, func(string) {}
	}
	stage = writeLabels(stage, "")["stage"]
	start := time.Now()
	ctx, span := o.StartSpan(ctx, SpanContext{Operation: "pds.index." + stage, Component: "pds"})
	return ctx, func(result string) {
		result = writeLabels(stage, result)["result"]
		span.Finish(result)
		o.WriteIndexTiming(ctx, stage, result, time.Since(start))
	}
}

func (o *Observer) WriteIndexTiming(ctx context.Context, stage, result string, d time.Duration) {
	if o != nil && o.metricRecorder != nil {
		o.metricRecorder.WriteIndex(ctx, stage, result, d)
	}
}

func (noopMetricRecorder) WriteIndex(context.Context, string, string, time.Duration) {}
func (r *InMemoryMetricRecorder) WriteIndex(_ context.Context, stage, result string, d time.Duration) {
	attrs := writeLabels(stage, result)
	r.record(MetricCall{Name: writeCount, Kind: MetricKindCounter, Value: 1, Attributes: attrs})
	r.record(MetricCall{Name: writeDuration, Kind: MetricKindDistribution, Unit: "second", Value: d.Seconds(), Attributes: attrs})
}
func (r *sentryMetricRecorder) WriteIndex(ctx context.Context, stage, result string, d time.Duration) {
	attrs := writeLabels(stage, result)
	r.count(ctx, writeCount, 1, "", attrs)
	r.distribution(ctx, writeDuration, d.Seconds(), "second", attrs)
}

const (
	writePending = "craftsky_appview_write_index_pending"
	writeAge     = "craftsky_appview_write_index_oldest_seconds"
)

func (o *Observer) WriteIndexQueue(ctx context.Context, queue string, count int64, age time.Duration) {
	if o != nil && o.metricRecorder != nil {
		o.metricRecorder.WriteIndexQueue(ctx, queue, count, age)
	}
}

func queueLabels(queue string) map[string]string {
	if queue != "application" && queue != "observation" {
		queue = "unknown"
	}
	return map[string]string{"queue": queue}
}

func (noopMetricRecorder) WriteIndexQueue(context.Context, string, int64, time.Duration) {}
func (r *InMemoryMetricRecorder) WriteIndexQueue(_ context.Context, queue string, count int64, age time.Duration) {
	attrs := queueLabels(queue)
	r.record(MetricCall{Name: writePending, Kind: MetricKindGauge, Value: float64(count), Attributes: attrs})
	r.record(MetricCall{Name: writeAge, Kind: MetricKindGauge, Value: age.Seconds(), Unit: "second", Attributes: attrs})
}
func (r *sentryMetricRecorder) WriteIndexQueue(ctx context.Context, queue string, count int64, age time.Duration) {
	attrs := queueLabels(queue)
	r.gauge(ctx, writePending, float64(count), "", attrs)
	r.gauge(ctx, writeAge, age.Seconds(), "second", attrs)
}

const (
	arrivalCount = "craftsky_appview_write_arrival_total"
	arrivalGap   = "craftsky_appview_write_arrival_gap_seconds"
)

func (o *Observer) WriteArrival(ctx context.Context, accepted, live time.Time) {
	if o != nil && o.metricRecorder != nil {
		o.metricRecorder.WriteArrival(ctx, accepted, live)
	}
}

func arrivalLabels(accepted, live time.Time) (map[string]string, time.Duration) {
	order := "same_time"
	switch {
	case accepted.IsZero() || live.IsZero():
		order = "unknown"
	case accepted.Before(live):
		order = "acceptance_first"
	case live.Before(accepted):
		order = "tap_first"
	}
	return map[string]string{"order": order}, accepted.Sub(live).Abs()
}
func (noopMetricRecorder) WriteArrival(context.Context, time.Time, time.Time) {}
func (r *InMemoryMetricRecorder) WriteArrival(_ context.Context, accepted, live time.Time) {
	attrs, gap := arrivalLabels(accepted, live)
	r.record(MetricCall{Name: arrivalCount, Kind: MetricKindCounter, Value: 1, Attributes: attrs})
	if attrs["order"] != "unknown" {
		r.record(MetricCall{Name: arrivalGap, Kind: MetricKindDistribution, Value: gap.Seconds(), Unit: "second", Attributes: attrs})
	}
}
func (r *sentryMetricRecorder) WriteArrival(ctx context.Context, accepted, live time.Time) {
	attrs, gap := arrivalLabels(accepted, live)
	r.count(ctx, arrivalCount, 1, "", attrs)
	if attrs["order"] != "unknown" {
		r.distribution(ctx, arrivalGap, gap.Seconds(), "second", attrs)
	}
}

// WriteSignals buffers transaction-dependent telemetry on the synchronous
// transaction path. A released savepoint still depends on its outer commit.
type writeSignalsKey struct{}
type writeSignals struct{ callbacks []func(bool) }

func BeginWriteSignals(ctx context.Context) (context.Context, func(bool)) {
	batch := &writeSignals{}
	return context.WithValue(ctx, writeSignalsKey{}, batch), func(committed bool) {
		for _, fn := range batch.callbacks {
			if committed {
				OnWriteResult(ctx, fn)
			} else {
				fn(false)
			}
		}
		batch.callbacks = nil
	}
}

func OnWriteResult(ctx context.Context, fn func(bool)) {
	if batch, ok := ctx.Value(writeSignalsKey{}).(*writeSignals); ok {
		batch.callbacks = append(batch.callbacks, fn)
		return
	}
	fn(true)
}
