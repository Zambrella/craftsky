package ingestion

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/getsentry/sentry-go"
	"github.com/jackc/pgx/v5/pgconn"
	"social.craftsky/appview/internal/observability"
)

func TestWriteAttemptDiagnostics(t *testing.T) {
	var logs bytes.Buffer
	logger := slog.New(observability.NewDiagnosticHandler(slog.NewJSONHandler(&logs, nil)))
	transport := &sentry.MockTransport{}
	observer := observability.New(observability.Config{Env: "test", SentryDSN: "https://public@example.invalid/1", SentryTransport: transport})
	parent := observability.WithDiagnosticOccurrence(t.Context())
	cause := &pgconn.PgError{Code: "23505", Message: "private-record-canary", Detail: "private-record-canary"}
	for _, stage := range []string{"recover", "recover_group", "verify"} {
		err := runWriteAttempt(parent, logger, observer, stage, func(ctx context.Context) error { return cause })
		if !errors.Is(err, cause) {
			t.Fatalf("lost cause: %v", err)
		}
	}
	_ = runWriteAttempt(parent, logger, observer, "verify", func(context.Context) error { return writeClaimFailure{cause} })
	observer.Flush(time.Second)
	events := transport.Events()
	if len(events) != 3 {
		t.Fatalf("got %d events for three attempts and one claim failure", len(events))
	}
	payload, err := json.Marshal(events)
	if err != nil {
		t.Fatal(err)
	}
	for _, out := range []string{logs.String(), string(payload)} {
		if strings.Contains(out, "private-record-canary") {
			t.Fatal("leaked record data")
		}
		for _, want := range []string{"23505", "pgconn.PgError", "pds.index.recover", "pds.index.recover_group", "pds.index.verify"} {
			if !strings.Contains(out, want) {
				t.Fatalf("missing %s in %.800s", want, out)
			}
		}
	}
}
