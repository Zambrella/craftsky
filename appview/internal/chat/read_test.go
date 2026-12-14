package chat

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"testing"

	"social.craftsky/appview/internal/auth"
)

// UT-004 / IT-007 / FR-007: only an explicit presented message is marked;
// reading a request never accepts it or advances to an unseen watermark.
func TestReadNamesPresentedMessageWithoutAcceptingRequest(t *testing.T) {
	reads := 0
	service, _, info := newServiceFixture(t, true, append([]string{"atproto"}, auth.OptionalChatScopes()...), roundTripFunc(func(r *http.Request) (*http.Response, error) {
		body := `{"chatDisabled":false}`
		switch r.URL.Path {
		case "/xrpc/chat.bsky.actor.getStatus":
		case "/xrpc/chat.bsky.convo.getConvo":
			body = `{"convo":{"id":"direct-1","status":"request","unreadCount":72,"members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:external-peer"}]}}`
		case "/xrpc/chat.bsky.convo.updateRead":
			reads++
			var request map[string]any
			if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
				t.Fatal(err)
			}
			if request["messageId"] != "presented-M" || request["convoId"] != "direct-1" {
				t.Fatal("read advanced past presented watermark")
			}
			body = `{"convo":{"id":"direct-1","status":"request","unreadCount":1,"members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:external-peer"}]}}`
		default:
			t.Fatalf("read implicitly invoked another action: %s", r.URL.Path)
		}
		return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	}))
	result, err := service.UpdateRead(t.Context(), info, "direct-1", "presented-M")
	if err != nil || result.Status != "request" || result.UnreadCount != 1 || reads != 1 {
		t.Fatalf("result=%+v reads=%d err=%v", result, reads, err)
	}
	if _, err := service.UpdateRead(t.Context(), info, "direct-1", "bad/id"); err == nil || reads != 1 {
		t.Fatal("invalid watermark reached provider")
	}
}

func TestMarkAllReadOnlyUpdatesUnreadDirectRequests(t *testing.T) {
	reads := 0
	service, _, info := newServiceFixture(t, true, append([]string{"atproto"}, auth.OptionalChatScopes()...), roundTripFunc(func(r *http.Request) (*http.Response, error) {
		body := `{"chatDisabled":false}`
		switch r.URL.Path {
		case "/xrpc/chat.bsky.actor.getStatus":
		case "/xrpc/chat.bsky.convo.listConvos":
			query := r.URL.Query()
			if query.Get("kind") != "direct" || query.Get("status") != "request" || query.Get("readState") != "unread" {
				t.Fatal("bulk read must select only unread direct requests")
			}
			body = `{"convos":[
				{"$type":"chat.bsky.convo.defs#convoView","id":"direct-1","status":"request","unreadCount":2,
					"members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:peer"}]},
				{"$type":"chat.bsky.convo.defs#convoView","id":"direct-2","status":"request","unreadCount":0,
					"members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:sender"}]},
				{"$type":"chat.bsky.convo.defs#convoView","id":"group-1","status":"request","unreadCount":2,
					"kind":{"$type":"chat.bsky.convo.defs#groupConvo"},
					"members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:sender"}]}
			]}`
		case "/xrpc/chat.bsky.convo.updateRead":
			reads++
			raw, err := io.ReadAll(r.Body)
			if err != nil || string(raw) != `{"convoId":"direct-1"}` {
				t.Fatal("bulk read selected a hidden, read or group conversation")
			}
			body = `{"convo":{"id":"direct-1","status":"request","unreadCount":0,"members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:peer"}]}}`
		default:
			t.Fatalf("unexpected provider action %s", r.URL.Path)
		}
		return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	}))
	result, err := service.MarkAllRead(t.Context(), info, "request")
	if err != nil || result.Marked != 1 || reads != 1 {
		t.Fatalf("marked=%d reads=%d error=%v", result.Marked, reads, err)
	}
}

func TestMarkAllReadPagesOnlyUnreadAndAcknowledgesPartialWrites(t *testing.T) {
	const members = `"members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:peer"}]`
	var requests int
	var writes []string
	service, _, info := newServiceFixture(t, true, append(auth.DefaultScopes(), auth.OptionalChatScopes()...), roundTripFunc(func(r *http.Request) (*http.Response, error) {
		body := `{"chatDisabled":false}`
		status, headers := http.StatusOK, make(http.Header)
		switch r.URL.Path {
		case "/xrpc/chat.bsky.actor.getStatus":
		case "/xrpc/chat.bsky.convo.listConvos":
			requests++
			query := r.URL.Query()
			if query.Get("kind") != "direct" || query.Get("status") != "accepted" || query.Get("readState") != "unread" {
				t.Fatal("bulk read traversed an unfiltered inbox")
			}
			if requests <= 20 {
				body = fmt.Sprintf(`{"convos":[],"cursor":%q}`, strconv.Itoa(requests))
			} else {
				body = `{"convos":[
					{"id":"first","status":"accepted","unreadCount":1,` + members + `},
					{"id":"left","status":"accepted","unreadCount":1,` + members + `},
					{"id":"later","status":"accepted","unreadCount":1,` + members + `}
				]}`
			}
		case "/xrpc/chat.bsky.convo.updateRead":
			var input struct {
				ConvoID string `json:"convoId"`
			}
			if err := json.NewDecoder(r.Body).Decode(&input); err != nil {
				t.Fatal("could not decode mark-read request")
			}
			writes = append(writes, input.ConvoID)
			switch input.ConvoID {
			case "first":
				body = `{"convo":{"id":"first","status":"accepted",` + members + `}}`
			case "left":
				status, body = http.StatusBadRequest, `{"error":"InvalidConvo"}`
			case "later":
				status, body = http.StatusTooManyRequests, `{"error":"RateLimitExceeded"}`
				headers.Set("Retry-After", "5")
			default:
				t.Fatal("unexpected bulk read target")
			}
		default:
			t.Fatalf("unexpected provider action %s", r.URL.Path)
		}
		return &http.Response{StatusCode: status, Header: headers, Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	}))
	result, err := service.MarkAllRead(t.Context(), info, "accepted")
	var partial *PartialReadError
	var limited *auth.RateLimitError
	if result.Marked != 1 || !errors.As(err, &partial) || partial.Marked != 1 || !errors.As(err, &limited) || limited.RetrySeconds() != 5 {
		t.Fatalf("marked=%d error=%v", result.Marked, err)
	}
	if requests != 21 || strings.Join(writes, ",") != "first,left,later" {
		t.Fatalf("pages=%d writes=%v", requests, writes)
	}
}
