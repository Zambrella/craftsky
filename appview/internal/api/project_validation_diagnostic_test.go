package api_test

import (
	"bytes"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/getsentry/sentry-go"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
)

func TestProjectPublishValidationDiagnostics(t *testing.T) {
	const owner = "did:plc:projectowner"
	const title = "Private title canary"
	const caption = "Private caption canary"
	const privateType = "private-union-value-canary"
	const privateKey = "private-unknown-key-canary"

	for _, tc := range []struct {
		name, extra, field, rule, message string
		scheduled                         bool
	}{
		{
			name:  "nested entry",
			extra: `,"details":{"$type":"social.craftsky.project.embroidery#details","methods":[{}]}`,
			field: "project.details.methods[0].method", rule: "required", message: "Add a value.",
		},
		{
			name:  "mistyped field in scheduled project",
			extra: `,"details":{"$type":"social.craftsky.project.embroidery#details","methods":[{"method":["` + privateType + `"]}],"` + privateKey + `":true}`,
			field: "project.details.methods[0].method", rule: "type", message: "Re-enter or select a value for this field.",
			scheduled: true,
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var local bytes.Buffer
			transport := &sentry.MockTransport{}
			logger := slog.New(observability.NewDiagnosticHandler(slog.NewJSONHandler(&local, nil)))
			observer := observability.New(observability.Config{
				Env: "test", Logger: logger, SentryDSN: "https://public@example.invalid/1",
				SentryTransport: transport, LogsEnabled: true,
			})
			body := fmt.Sprintf(`{"text":%q,"sponsored":false,"project":{"common":{"craftType":"social.craftsky.feed.defs#embroidery","title":%q}%s}}`, caption, title, tc.extra)
			path, operation, code := "/v1/posts", "post.create", "validation_failed"
			handler := api.CreatePostHandler(nil, nil, nil, api.DefaultMediaLimits(), logger)
			if tc.scheduled {
				path, operation, code = "/v1/scheduled-posts", "scheduled.post.create", "scheduled_post_invalid"
				now := time.Date(2026, 12, 12, 8, 0, 0, 0, time.UTC)
				handler = api.CreateScheduledPostHandler(nil, api.DefaultMediaLimits(), func() time.Time { return now }, logger)
				body = `{"operationId":"00000000-0000-4000-8000-000000000620","scheduledAt":"2026-12-12T08:30:00Z","payload":{"kind":"project",` + body[1:] + "}"
			}
			handler = middleware.Logging(logger)(middleware.HTTPMetrics(observer)(handler))
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, authedReq(http.MethodPost, path, body, owner))
			rejection := decodeResponseJSON[envelope.Error](t, response)
			if response.Code != http.StatusUnprocessableEntity || rejection.Error != code ||
				rejection.Fields[tc.field] != tc.message || rejection.RequestID == "" ||
				response.Header().Get("X-Request-ID") != rejection.RequestID {
				t.Fatalf("unexpected rejection: %d %s", response.Code, response.Body)
			}

			if !observer.Flush(time.Second) {
				t.Fatal("flush failed")
			}
			var logs []sentry.Log
			for _, event := range transport.Events() {
				if len(event.Exception) != 0 {
					t.Fatal("validation rejection created a Sentry issue")
				}
				for _, log := range event.Logs {
					if log.Attributes["operation"].AsString() == operation {
						logs = append(logs, log)
					}
				}
			}
			if len(logs) != 1 {
				t.Fatalf("exported rejection logs = %d, want 1", len(logs))
			}
			remote, err := json.Marshal(logs[0])
			if err != nil {
				t.Fatal(err)
			}
			for _, output := range []string{local.String(), string(remote)} {
				for _, expected := range []string{rejection.RequestID, owner, operation, code, tc.field + "." + tc.rule} {
					if !strings.Contains(output, expected) {
						t.Errorf("diagnostics missing %q: %s", expected, output)
					}
				}
			}
			for _, output := range []string{local.String(), string(remote), response.Body.String()} {
				for _, canary := range []string{title, caption, privateType, privateKey} {
					if strings.Contains(output, canary) {
						t.Errorf("output leaked %q", canary)
					}
				}
			}
		})
	}
}
