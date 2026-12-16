package tap

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"sync"
	"time"
)

const (
	telemetryPollInterval = 30 * time.Second
	telemetryStaleAfter   = 2 * time.Minute
	telemetryStallAfter   = 10 * time.Minute
	telemetryLagAfter     = 5 * time.Minute
)

// Telemetry is a cached, public-safe summary. RelayLagSeconds is the age of
// the relay event at FirehoseCursor when sampled, or nil if unmeasured.
type Telemetry struct {
	Status              string     `json:"status"`
	FirehoseCursor      *int64     `json:"firehoseCursor"`
	OutboxDepth         *int64     `json:"outboxDepth"`
	ResyncDepth         *int64     `json:"resyncDepth"`
	SampledAt           *time.Time `json:"sampledAt"`
	LastCursorAdvanceAt *time.Time `json:"lastCursorAdvanceAt"`
	RelayLagSeconds     *float64   `json:"relayLagSeconds"`
}

type telemetryConsumer struct {
	Consumer
	admin      *AdminClient
	relayURL   string
	observeLag func(float64)
	mu         sync.RWMutex
	sample     Telemetry
	baselineAt time.Time
	failed     bool
	warning    lagWarning
}

// WithTelemetry polls independently of health requests. Only production
// probes the public relay. Local and test stacks can run entirely offline.
func WithTelemetry(consumer Consumer, admin *AdminClient, monitorRelay bool, observeLag func(float64)) Consumer {
	c := &telemetryConsumer{Consumer: consumer, admin: admin}
	if monitorRelay {
		c.relayURL = productionRelayURL
		c.observeLag = observeLag
	}
	return c
}

func (c *telemetryConsumer) Run(ctx context.Context) error {
	ctx, cancel := context.WithCancel(ctx)
	done := make(chan struct{})
	go func() {
		defer close(done)
		c.poll(ctx)
		ticker := time.NewTicker(telemetryPollInterval)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				return
			case <-ticker.C:
				c.poll(ctx)
			}
		}
	}()
	err := c.Consumer.Run(ctx)
	cancel()
	<-done
	return err
}

func (c *telemetryConsumer) poll(ctx context.Context) {
	statsCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	sample, err := c.admin.telemetry(statsCtx)
	sampledAt := time.Now().UTC()
	if err == nil && c.relayURL != "" && *sample.FirehoseCursor > 0 {
		// A failed reference must not discard Tap's own counters or turn
		// a missing measurement into zero lag.
		if stamp, probeErr := relayEventTime(ctx, c.relayURL, *sample.FirehoseCursor); probeErr == nil && !stamp.After(sampledAt.Add(5*time.Second)) {
			seconds := max(0, sampledAt.Sub(stamp).Seconds())
			sample.RelayLagSeconds = &seconds
		}
	}
	c.record(sample, err, sampledAt)
	if sample.RelayLagSeconds != nil && c.observeLag != nil {
		c.observeLag(*sample.RelayLagSeconds)
	}
}

func (c *telemetryConsumer) record(sample Telemetry, err error, now time.Time) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.failed = err != nil
	c.warning.update(now, sample.RelayLagSeconds)
	if err != nil {
		return
	}
	previous := c.sample
	if previous.FirehoseCursor == nil || *sample.FirehoseCursor < *previous.FirehoseCursor {
		// Tap restart or cursor reset: establish a new observation baseline.
		c.baselineAt = now
	} else {
		sample.LastCursorAdvanceAt = previous.LastCursorAdvanceAt
		if *sample.FirehoseCursor > *previous.FirehoseCursor {
			sample.LastCursorAdvanceAt = &now
		}
	}
	sample.SampledAt = &now
	c.sample = sample
}

func (c *telemetryConsumer) Telemetry() Telemetry {
	return c.snapshot(time.Now().UTC())
}

func (c *telemetryConsumer) snapshot(now time.Time) Telemetry {
	c.mu.RLock()
	defer c.mu.RUnlock()
	s := c.sample
	s.Status = "unknown"
	if c.failed || s.SampledAt == nil || now.Sub(*s.SampledAt) > telemetryStaleAfter {
		s.RelayLagSeconds = nil
		return s
	}
	last := c.baselineAt
	if s.LastCursorAdvanceAt != nil {
		last = *s.LastCursorAdvanceAt
	}
	switch {
	case now.Sub(last) >= telemetryStallAfter:
		s.Status = "stalled"
	case s.RelayLagSeconds != nil && *s.RelayLagSeconds >= telemetryLagAfter.Seconds():
		s.Status = "lagging"
	case s.LastCursorAdvanceAt != nil && (c.relayURL == "" || s.RelayLagSeconds != nil):
		s.Status = "progressing"
	}
	return s
}

func (c *AdminClient) telemetry(ctx context.Context) (Telemetry, error) {
	var cursor struct {
		Firehose *int64 `json:"firehose"`
	}
	var outbox struct {
		Depth *int64 `json:"outbox_buffer"`
	}
	var resync struct {
		Depth *int64 `json:"resync_buffer"`
	}
	for _, request := range []struct {
		path   string
		target any
	}{
		{"/stats/cursors", &cursor},
		{"/stats/outbox-buffer", &outbox},
		{"/stats/resync-buffer", &resync},
	} {
		if err := c.getStat(ctx, request.path, request.target); err != nil {
			return Telemetry{}, err
		}
	}
	if cursor.Firehose == nil || outbox.Depth == nil || resync.Depth == nil || *cursor.Firehose < 0 || *outbox.Depth < 0 || *resync.Depth < 0 {
		return Telemetry{}, fmt.Errorf("invalid tap statistics")
	}
	return Telemetry{FirehoseCursor: cursor.Firehose, OutboxDepth: outbox.Depth, ResyncDepth: resync.Depth}, nil
}

func (c *AdminClient) getStat(ctx context.Context, path string, target any) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, c.baseURL+path, nil)
	if err != nil {
		return err
	}
	resp, err := c.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("tap statistics HTTP %d", resp.StatusCode)
	}
	return json.NewDecoder(io.LimitReader(resp.Body, 64*1024)).Decode(target)
}

// lagWarning tracks consecutive measurements independently of HTTP polling.
// Missing samples interrupt both timers but cannot clear an active warning.
type lagWarning struct {
	active      bool
	since, last time.Time
}

func (w *lagWarning) update(now time.Time, seconds *float64) {
	if now.Sub(w.last) > 2*telemetryPollInterval {
		w.since = time.Time{}
	}
	w.last = now
	if seconds == nil || (!w.active && *seconds < 60) || (w.active && *seconds >= 10) {
		w.since = time.Time{}
		return
	}
	if w.since.IsZero() {
		w.since = now
	}
	required := 2 * time.Minute
	if w.active {
		required = time.Minute
	}
	if now.Sub(w.since) >= required {
		w.active = !w.active
		w.since = time.Time{}
	}
}

func (c *telemetryConsumer) TapLagWarning() bool {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return c.warning.active
}
