package observability

import (
	"context"
	"errors"
	"log/slog"
	"sync"
	"time"

	"github.com/getsentry/sentry-go"
)

const defaultServiceName = "craftsky_appview"

var ErrSentryInitialization = errors.New("sentry client initialization failed")

// Config contains the safe, bounded process metadata exposed by telemetry.
type Config struct {
	Service             string
	Env                 string
	Release             string
	BuildVersion        string
	LogsEnabled         bool
	TracingEnabled      bool
	TracesSampleRate    float64
	MetricsEnabled      bool
	TapLagEnabled       bool
	TapTracingEnabled   bool
	TapTracesSampleRate float64
	MetricRecorder      MetricRecorder
	LogSink             LogSink
	SentryDSN           string
	SentryTransport     sentry.Transport
	Logger              *slog.Logger
	FlushFunc           func(time.Duration) bool
	DiagnosticClock     func() time.Time
}

// Observer owns AppView observability sinks behind local interfaces.
type Observer struct {
	logsEnabled         bool
	logSink             LogSink
	metricsEnabled      bool
	tapLagRecorder      *sentryMetricRecorder
	metricRecorder      MetricRecorder
	tracingEnabled      bool
	tapTracingEnabled   bool
	tapTracesSampleRate float64
	sentryClient        *sentry.Client
	sentryHub           *sentry.Hub
	logger              *slog.Logger
	flushFunc           func(time.Duration) bool
	tapLastEventAt      time.Time
	moderationMu        sync.Mutex
	adminAuthFailures   []time.Time
}

func New(cfg Config) *Observer {
	observer, err := newObserver(cfg)
	if err != nil && cfg.Logger != nil {
		cfg.Logger.Error("sentry client initialization failed",
			slog.String("component", "sentry"),
			slog.String("result", "error"))
	}
	return observer
}

// NewValidated returns a safe initialization error when an explicitly
// configured Sentry client cannot be constructed. Process startup uses this
// path so production cannot silently run without requested error reporting.
func NewValidated(cfg Config) (*Observer, error) {
	observer, err := newObserver(cfg)
	if err != nil && cfg.Logger != nil {
		cfg.Logger.Error("sentry client initialization failed",
			slog.String("component", "sentry"),
			slog.String("result", "error"))
	}
	return observer, err
}

func newObserver(cfg Config) (*Observer, error) {
	if cfg.Logger != nil {
		cfg.Logger = slog.New(newDiagnosticHandler(cfg.Logger.Handler(), cfg.DiagnosticClock))
	}
	if cfg.Service == "" {
		cfg.Service = defaultServiceName
	}
	observer := &Observer{
		logsEnabled:         cfg.SentryDSN != "" && cfg.LogsEnabled,
		logSink:             cfg.LogSink,
		metricsEnabled:      cfg.SentryDSN != "" && cfg.MetricsEnabled,
		metricRecorder:      cfg.MetricRecorder,
		tracingEnabled:      cfg.TracingEnabled,
		tapTracingEnabled:   cfg.SentryDSN != "" && cfg.TapTracingEnabled,
		tapTracesSampleRate: cfg.TapTracesSampleRate,
		logger:              cfg.Logger,
		flushFunc:           cfg.FlushFunc,
	}

	var sentryClient *sentry.Client
	var sentryHub *sentry.Hub
	if cfg.SentryDSN != "" {
		transport := cfg.SentryTransport
		if transport != nil {
			transport = guardedTransport{Transport: transport, observer: observer}
		}
		client, err := sentry.NewClient(sentry.ClientOptions{
			Dsn:              cfg.SentryDSN,
			Environment:      cfg.Env,
			Release:          cfg.Release,
			EnableTracing:    cfg.TracingEnabled,
			TracesSampleRate: cfg.TracesSampleRate,
			DataCollection: &sentry.DataCollection{
				UserInfo:    sentry.Set(false),
				Cookies:     &sentry.KeyValueCollectionBehavior{Mode: sentry.CollectionOff},
				HTTPHeaders: &sentry.HeaderCollectionConfig{Request: &sentry.KeyValueCollectionBehavior{Mode: sentry.CollectionOff}, Response: &sentry.KeyValueCollectionBehavior{Mode: sentry.CollectionOff}},
				HTTPBodies:  []sentry.BodyType{},
				QueryParams: &sentry.KeyValueCollectionBehavior{Mode: sentry.CollectionOff},
			},
			Transport:             transport,
			BeforeSend:            protectSDKEvent,
			BeforeBreadcrumb:      protectSDKBreadcrumb,
			BeforeSendTransaction: protectSDKTransaction,
			BeforeSendLog: func(log *sentry.Log) *sentry.Log {
				if !cfg.LogsEnabled {
					return nil
				}
				return protectSDKLog(log)
			},
		})
		if err != nil {
			return observer, ErrSentryInitialization
		}
		sentryClient = client
		sentryHub = sentry.NewHub(client, sentry.NewScope())
	}
	observer.sentryClient = sentryClient
	observer.sentryHub = sentryHub
	// Keep the single operational gauge independent of high-volume application metrics.
	if cfg.TapLagEnabled && sentryHub != nil {
		observer.tapLagRecorder = &sentryMetricRecorder{hub: sentryHub}
	}

	if observer.metricRecorder == nil {
		if observer.metricsEnabled {
			observer.metricRecorder = newSentryMetricRecorder(sentryHub)
		} else {
			observer.metricRecorder = noopMetricRecorder{}
		}
	}
	if observer.logSink == nil {
		if observer.logsEnabled {
			observer.logSink = newSentryLogSink(sentryHub)
		} else {
			observer.logSink = noopLogSink{}
		}
	}
	if observer.logger != nil {
		if handler, ok := observer.logger.Handler().(*diagnosticHandler); ok {
			handler.export.bind(observer.logSink, EventContext{"service": cfg.Service, "environment": cfg.Env, "release": cfg.Release})
		}
	}

	return observer, nil
}

func (o *Observer) BeginHTTPRequest(method, routePattern string) string {
	if routePattern == "" {
		routePattern = unmatchedRoutePattern
	}
	if o == nil {
		return routePattern
	}
	o.metricRecorder.HTTPRequestStarted(context.Background(), method, routePattern)
	return routePattern
}

func (o *Observer) EndHTTPRequest(method, routePattern string) {
	if o == nil {
		return
	}
	if routePattern == "" {
		routePattern = unmatchedRoutePattern
	}
	o.metricRecorder.HTTPRequestEnded(context.Background(), method, routePattern)
}

func (o *Observer) ObserveHTTPRequest(method, routePattern string, status int, duration time.Duration, responseBytes int) {
	if o == nil {
		return
	}
	if routePattern == "" {
		routePattern = unmatchedRoutePattern
	}
	o.metricRecorder.HTTPRequestFinished(context.Background(), method, routePattern, status, duration, responseBytes)
}

type videoMetricRecorder interface {
	VideoOperation(context.Context, string, string, string, time.Duration)
}

func (o *Observer) ObserveVideoOperation(ctx context.Context, operation, result, reason string, duration time.Duration) {
	if o == nil {
		return
	}
	if recorder, ok := o.metricRecorder.(videoMetricRecorder); ok {
		recorder.VideoOperation(ctx, operation, result, reason, duration)
	}
}

func (o *Observer) Flush(timeout time.Duration) (success bool) {
	defer func() {
		if recover() != nil {
			success = false
		}
		if !success && o != nil {
			o.localFailure(context.Background(), "telemetry flush failed", EventContext{"component": "telemetry", "operation": "telemetry.flush", "result": "error"}, nil)
		}
	}()
	if o == nil {
		return true
	}
	if o.flushFunc != nil {
		return o.flushFunc(timeout)
	}
	if o.sentryClient != nil {
		return o.sentryClient.Flush(timeout)
	}
	return true
}
