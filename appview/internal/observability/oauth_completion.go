package observability

import "context"

const oauthCompletionMetric = "craftsky_appview_oauth_completion_events_total"

// Count events, not unique users. Retries can repeat exchange and confirmation.
func (o *Observer) ObserveOAuthCompletion(ctx context.Context, stage string) {
	if o == nil {
		return
	}
	switch stage {
	case "native_callback", "link_callback", "exchanged", "confirmed":
		o.metricRecorder.OAuthCompletion(ctx, stage)
	}
}

func (r *InMemoryMetricRecorder) OAuthCompletion(_ context.Context, stage string) {
	r.record(MetricCall{Name: oauthCompletionMetric, Kind: MetricKindCounter, Value: 1, Attributes: map[string]string{"stage": stage}})
}

func (r *sentryMetricRecorder) OAuthCompletion(ctx context.Context, stage string) {
	r.count(ctx, oauthCompletionMetric, 1, "", map[string]string{"stage": stage})
}
