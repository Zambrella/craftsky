package revenuecat

import (
	"bufio"
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"io"
	"log/slog"
	"net"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"social.craftsky/appview/internal/ctxkeys"
	"social.craftsky/appview/internal/subscriptions"
)

type recordingEventStore struct {
	events []subscriptions.RevenueCatEvent
	err    error
}

func TestWebhookStoreFailureReportsOriginalCauseWithoutPrivateEventData(t *testing.T) {
	cause := errors.New("private-store-detail-canary")
	store := &recordingEventStore{err: cause}
	handler, err := NewWebhookHandler(WebhookConfig{
		Authorization: "private-authorization-canary", SkipSignatureVerification: true,
		BodyLimit: 1024, IngressDeadline: time.Second,
	}, store, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	var local bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(&local, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	const body = `{"api_version":"1.0","event":{"id":"private-event-canary","type":"RENEWAL","app_user_id":"10000000-0000-0000-0000-000000000001","event_timestamp_ms":1788955200123,"receipt":"private-payment-canary"}}`
	request := httptest.NewRequest(http.MethodPost, "/integrations/revenuecat/webhook", strings.NewReader(body))
	request.Header.Set("Authorization", "private-authorization-canary")
	captures := 0
	request = request.WithContext(ctxkeys.WithDiagnosticBoundary(request.Context(), func(_ context.Context, original error, fields map[string]any) []slog.Attr {
		captures++
		if original != cause || fields["operation"] != "revenuecat.webhook" || fields["failure_stage"] != "store" || fields["http_status"] != http.StatusServiceUnavailable {
			t.Fatal("request owner lost original cause or selected failure facts")
		}
		return []slog.Attr{slog.String("error_type", "errors.errorString")}
	}))
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, request)
	if captures != 1 || response.Code != http.StatusServiceUnavailable {
		t.Fatalf("failure result changed or cause was duplicated: %d captures, status %d", captures, response.Code)
	}
	for _, retained := range []string{"revenuecat.webhook", `"failure_stage":"store"`, "errors.errorString"} {
		if !strings.Contains(local.String(), retained) {
			t.Fatalf("missing local diagnostic %s", retained)
		}
	}
	for _, private := range []string{"private-store-detail-canary", "private-event-canary", "private-payment-canary", "private-authorization-canary", "10000000-0000-0000-0000-000000000001"} {
		if strings.Contains(local.String()+response.Body.String(), private) {
			t.Fatalf("private webhook field escaped: %s", private)
		}
	}
}

type blockingRequestBody struct {
	closed chan struct{}
	once   sync.Once
}

func (body *blockingRequestBody) Read([]byte) (int, error) {
	<-body.closed
	return 0, context.Canceled
}

func (body *blockingRequestBody) Close() error {
	body.once.Do(func() { close(body.closed) })
	return nil
}

type recordingWebhookObserver struct {
	outcomes []string
}

func (observer *recordingWebhookObserver) ObserveRevenueCatWebhook(_ context.Context, outcome string, _ time.Duration) {
	observer.outcomes = append(observer.outcomes, outcome)
}

func (store *recordingEventStore) AcceptRevenueCatEvent(_ context.Context, event subscriptions.RevenueCatEvent, _ time.Time) (bool, error) {
	store.events = append(store.events, event)
	return len(store.events) == 1, store.err
}

func TestWebhookHandlerAuthenticatesBoundsAndQueuesSanitizedEvents(t *testing.T) {
	now := time.Unix(1788955200, 0)
	store := &recordingEventStore{}
	observer := &recordingWebhookObserver{}
	handler, err := NewWebhookHandler(WebhookConfig{
		Authorization:      "Bearer exact-webhook-secret",
		SigningSecret:      "hmac-secret",
		BodyLimit:          512,
		IngressDeadline:    2 * time.Second,
		SignatureTolerance: 5 * time.Minute,
		Observer:           observer,
	}, store, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	signedRequest := func(body string) *http.Request {
		timestamp := strconv.FormatInt(now.Unix(), 10)
		mac := hmac.New(sha256.New, []byte("hmac-secret"))
		_, _ = mac.Write([]byte(timestamp + "." + body))
		request := httptest.NewRequest(http.MethodPost, "/integrations/revenuecat/webhook", strings.NewReader(body))
		request.Header.Set("Authorization", "Bearer exact-webhook-secret")
		request.Header.Set("X-RevenueCat-Webhook-Signature", "t="+timestamp+",v1="+hex.EncodeToString(mac.Sum(nil)))
		return request
	}
	serve := func(request *http.Request) *httptest.ResponseRecorder {
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, request)
		return response
	}

	body := `{"api_version":"1.0","event":{"id":"event-unknown","type":"FUTURE_EVENT","app_user_id":"10000000-0000-0000-0000-000000000001","event_timestamp_ms":1788955200123,"receipt":"must-not-cross-boundary"}}`
	if response := serve(signedRequest(body)); response.Code != http.StatusOK {
		t.Fatalf("valid unknown event = %d, body=%s", response.Code, response.Body.String())
	}
	if response := serve(signedRequest(body)); response.Code != http.StatusOK {
		t.Fatalf("duplicate event = %d, body=%s", response.Code, response.Body.String())
	}
	if len(store.events) != 2 || store.events[0].ID != "event-unknown" || store.events[0].Type != "FUTURE_EVENT" ||
		len(store.events[0].CustomerIDs) != 1 || store.events[0].CustomerIDs[0].String() != "10000000-0000-0000-0000-000000000001" {
		t.Fatalf("sanitized events = %+v", store.events)
	}

	invalidAuth := signedRequest(body)
	invalidAuth.Header.Set("Authorization", "Bearer wrong")
	if response := serve(invalidAuth); response.Code != http.StatusUnauthorized || strings.Contains(response.Body.String(), "wrong") {
		t.Fatalf("invalid auth = %d %s", response.Code, response.Body.String())
	}
	if response := serve(signedRequest(`{"event":`)); response.Code != http.StatusBadRequest {
		t.Fatalf("malformed body = %d %s", response.Code, response.Body.String())
	}
	oversized := signedRequest(`{"padding":"` + strings.Repeat("x", 600) + `"}`)
	if response := serve(oversized); response.Code != http.StatusRequestEntityTooLarge {
		t.Fatalf("oversized body = %d %s", response.Code, response.Body.String())
	}
	store.err = context.DeadlineExceeded
	failureBody := strings.Replace(body, "event-unknown", "event-failure", 1)
	if response := serve(signedRequest(failureBody)); response.Code != http.StatusServiceUnavailable {
		t.Fatalf("persistence failure = %d %s", response.Code, response.Body.String())
	}
	if len(store.events) != 3 {
		t.Fatalf("invalid requests reached store: %d events", len(store.events))
	}
	wantOutcomes := []string{"accepted", "duplicate", "authentication_failed", "malformed", "oversized", "store_error"}
	if strings.Join(observer.outcomes, ",") != strings.Join(wantOutcomes, ",") {
		t.Fatalf("webhook outcomes = %v, want %v", observer.outcomes, wantOutcomes)
	}
}

func TestWebhookIngressDeadlineCoversBodyRead(t *testing.T) {
	store := &recordingEventStore{}
	handler, err := NewWebhookHandler(WebhookConfig{
		Authorization: "authorization", SigningSecret: "signature",
		BodyLimit: 512, IngressDeadline: 10 * time.Millisecond,
		SignatureTolerance: time.Minute,
	}, store, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	body := &blockingRequestBody{closed: make(chan struct{})}
	request := httptest.NewRequest(http.MethodPost, "/integrations/revenuecat/webhook", body)
	request.Header.Set("Authorization", "authorization")
	response := httptest.NewRecorder()
	done := make(chan struct{})
	go func() {
		handler.ServeHTTP(response, request)
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(250 * time.Millisecond):
		_ = body.Close()
		t.Fatal("handler did not enforce the ingress deadline while reading the body")
	}
	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("deadline response = %d, want %d", response.Code, http.StatusServiceUnavailable)
	}
	if len(store.events) != 0 {
		t.Fatalf("deadline persisted %d events", len(store.events))
	}
}

func TestWebhookIngressBoundsRealSocketBodyRead(t *testing.T) {
	store := &recordingEventStore{}
	handler, err := NewWebhookHandler(WebhookConfig{
		Authorization: "authorization", SkipSignatureVerification: true,
		BodyLimit: 512, IngressDeadline: 50 * time.Millisecond,
	}, store, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	server := httptest.NewServer(handler)
	defer server.Close()
	for _, test := range []struct {
		name string
		auth string
		want int
	}{
		{name: "authenticated", auth: "authorization", want: http.StatusServiceUnavailable},
		{name: "unauthenticated", auth: "wrong", want: http.StatusUnauthorized},
	} {
		t.Run(test.name, func(t *testing.T) {
			conn, err := net.DialTimeout("tcp", server.Listener.Addr().String(), time.Second)
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			if err := conn.SetDeadline(time.Now().Add(time.Second)); err != nil {
				t.Fatal(err)
			}
			if _, err := io.WriteString(conn, "POST /integrations/revenuecat/webhook HTTP/1.1\r\nHost: localhost\r\nContent-Length: 20\r\nAuthorization: "+test.auth+"\r\n\r\n{"); err != nil {
				t.Fatal(err)
			}
			response, err := http.ReadResponse(bufio.NewReader(conn), nil)
			if err != nil {
				t.Fatal(err)
			}
			defer response.Body.Close()
			if response.StatusCode != test.want {
				t.Fatalf("partial request response = %d, want %d", response.StatusCode, test.want)
			}
		})
	}
}

func TestWebhookHandlerHandlesDocumentedCustomerIdentityVariants(t *testing.T) {
	const source = "10000000-0000-0000-0000-000000000001"
	const destination = "10000000-0000-0000-0000-000000000002"
	for _, test := range []struct {
		name   string
		fields string
		queued []string
		ignore bool
	}{
		{name: "transfer", fields: `"type":"TRANSFER","transferred_from":["` + source + `","$RCAnonymousID:old"],"transferred_to":["` + destination + `"]`, queued: []string{source, destination}},
		{name: "redemption", fields: `"type":"PURCHASE_REDEEMED","redeemed_from":["$RCAnonymousID:purchase"],"redeemed_by":["` + destination + `"]`, queued: []string{destination}},
		{name: "anonymous", fields: `"type":"INITIAL_PURCHASE","app_user_id":"$RCAnonymousID:purchase"`},
		{name: "dashboard test", fields: `"type":"TEST","app_user_id":"` + source + `"`, ignore: true},
	} {
		t.Run(test.name, func(t *testing.T) {
			store := &recordingEventStore{}
			handler, err := NewWebhookHandler(WebhookConfig{
				Authorization: "test-authorization", SkipSignatureVerification: true,
				BodyLimit: 512, IngressDeadline: time.Second,
			}, store, time.Now)
			if err != nil {
				t.Fatal(err)
			}
			body := `{"api_version":"1.0","event":{"id":"event-id","event_timestamp_ms":1788955200123,` + test.fields + `}}`
			request := httptest.NewRequest(http.MethodPost, "/integrations/revenuecat/webhook", strings.NewReader(body))
			request.Header.Set("Authorization", "test-authorization")
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if response.Code != http.StatusOK {
				t.Fatalf("webhook status = %d, want 200", response.Code)
			}
			if test.ignore {
				if len(store.events) != 0 {
					t.Fatal("dashboard test event queued a reconciliation")
				}
				return
			}
			if len(store.events) != 1 || len(store.events[0].CustomerIDs) != len(test.queued) {
				t.Fatalf("accepted events = %+v, want one event for %v", store.events, test.queued)
			}
			for i, id := range store.events[0].CustomerIDs {
				if id.String() != test.queued[i] {
					t.Fatalf("customer ID = %s, want %s", id, test.queued[i])
				}
			}
		})
	}
}

func TestWebhookHandlerCanSkipSignatureButStillRequiresAuthorization(t *testing.T) {
	now := time.Unix(1788955200, 0)
	store := &recordingEventStore{}
	config := WebhookConfig{
		Authorization:             "Bearer exact-webhook-secret",
		SkipSignatureVerification: true,
		BodyLimit:                 512,
		IngressDeadline:           time.Second,
	}
	handler, err := NewWebhookHandler(config, store, func() time.Time { return now })
	if err != nil {
		t.Fatal(err)
	}
	body := `{"api_version":"1.0","event":{"id":"event-smee","type":"RENEWAL","app_user_id":"10000000-0000-0000-0000-000000000001","event_timestamp_ms":1788955200123}}`
	request := func(authorization string) *http.Request {
		req := httptest.NewRequest(http.MethodPost, "/integrations/revenuecat/webhook", strings.NewReader(body))
		if authorization != "" {
			req.Header.Set("Authorization", authorization)
		}
		return req
	}
	serve := func(req *http.Request) *httptest.ResponseRecorder {
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, req)
		return response
	}

	if response := serve(request("Bearer exact-webhook-secret")); response.Code != http.StatusOK {
		t.Fatalf("unsigned authorized webhook = %d, body=%s", response.Code, response.Body.String())
	}
	if response := serve(request("Bearer wrong")); response.Code != http.StatusUnauthorized {
		t.Fatalf("wrong authorization = %d, body=%s", response.Code, response.Body.String())
	}
	if response := serve(request("")); response.Code != http.StatusUnauthorized {
		t.Fatalf("missing authorization = %d, body=%s", response.Code, response.Body.String())
	}
	duplicateAuthorization := request("Bearer exact-webhook-secret")
	duplicateAuthorization.Header.Add("Authorization", "Bearer exact-webhook-secret")
	if response := serve(duplicateAuthorization); response.Code != http.StatusUnauthorized {
		t.Fatalf("duplicate authorization = %d, body=%s", response.Code, response.Body.String())
	}
	if len(store.events) != 1 || store.events[0].ID != "event-smee" {
		t.Fatalf("stored events = %+v", store.events)
	}

	config.SkipSignatureVerification = false
	if _, err := NewWebhookHandler(config, store, time.Now); err == nil {
		t.Fatal("signature-required handler accepted an empty signing secret")
	}
}
