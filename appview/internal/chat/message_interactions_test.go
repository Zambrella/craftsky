package chat

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/push"
)

func TestReplyAndReactionsDecodeOnlyInConversationData(t *testing.T) {
	const raw = `{
		"$type":"chat.bsky.convo.defs#messageView","id":"reply","rev":"2","sentAt":"2026-12-10T12:00:00Z",
		"sender":{"did":"did:plc:peer"},"text":"🧶 link",
		"replyTo":{"$type":"chat.bsky.convo.defs#messageView","id":"target","sender":{"did":"did:plc:owner"},
			"text":"original message","replyTo":{"text":"nested quote canary"}},
		"facets":[
			{"index":{"byteStart":5,"byteEnd":9},"features":[{"$type":"app.bsky.richtext.facet#link","uri":"https://example.com"}]},
			{"index":{"byteStart":1,"byteEnd":4},"features":[{"$type":"app.bsky.richtext.facet#link","uri":"https://invalid-offset.example"}]}
		],
		"reactions":[
			{"value":"👍🏽","sender":{"did":"did:plc:owner"},"createdAt":"2026-12-10T12:01:00Z"},
			{"value":"🧶","sender":{"did":"did:plc:foreign"},"createdAt":"2026-12-10T12:01:00Z"}
		]
	}`
	message, err := decodeMessage(json.RawMessage(raw), "did:plc:owner", "did:plc:peer")
	if err != nil {
		t.Fatal(err)
	}
	if message.ReplyTo == nil || message.ReplyTo.ID != "target" || message.ReplyTo.Text != "original message" || message.ReplyTo.SenderDID != "did:plc:owner" {
		t.Fatal("reply was not mapped")
	}
	if len(message.Reactions) != 1 || message.Reactions[0].Value != "👍🏽" || message.Reactions[0].SenderDID != "did:plc:owner" {
		t.Fatal("direct participant reactions were not mapped")
	}
	if len(message.Links) != 1 || message.Links[0] != (MessageLink{Start: 3, End: 7, URL: "https://example.com"}) {
		t.Fatal("rich text offsets did not account for the emoji")
	}
	for _, test := range []struct {
		wire       string
		expectKind string
	}{
		{strings.Replace(raw, `"id":"target","sender":{"did":"did:plc:owner"}`, `"id":"target","sender":{"did":"did:plc:foreign"}`, 1), "unsupported"},
		{strings.Replace(raw, `#messageView","id":"target"`, `#deletedMessageView","id":"target"`, 1), "deleted"},
	} {
		updated, err := decodeMessage(json.RawMessage(test.wire), "did:plc:owner", "did:plc:peer")
		if err != nil || updated.ReplyTo == nil || updated.ReplyTo.Kind != test.expectKind || updated.ReplyTo.Text != "" || updated.ReplyTo.SenderDID != "" {
			t.Fatalf("protected reply target was not masked, error=%v", err)
		}
	}
	serialized, err := json.Marshal(message)
	if err != nil || strings.Contains(string(serialized), "nested quote canary") || strings.Contains(string(serialized), "did:plc:foreign") {
		t.Fatal("private provider fields escaped normalization")
	}
}

func TestSendReplyUsesNativeReferenceAndBindsReceiptToTarget(t *testing.T) {
	sends := 0
	service, _, info := newServiceFixture(t, true, append([]string{"atproto"}, auth.OptionalChatScopes()...), roundTripFunc(func(r *http.Request) (*http.Response, error) {
		body := `{"chatDisabled":false}`
		switch r.URL.Path {
		case "/xrpc/chat.bsky.actor.getStatus":
		case "/xrpc/chat.bsky.convo.getConvo":
			body = `{"convo":{"id":"direct-1","status":"accepted","members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:peer"}]}}`
		case "/xrpc/chat.bsky.convo.sendMessage":
			sends++
			raw, err := io.ReadAll(r.Body)
			if err != nil || string(raw) != `{"convoId":"direct-1","message":{"text":"reply text","replyTo":{"messageId":"target"}}}` {
				t.Fatal("wrong reply payload")
			}
			body = `{"id":"reply","rev":"2","sentAt":"2026-12-10T12:00:00Z","sender":{"did":"did:plc:chat-service-owner"},"text":"reply text",
				"replyTo":{"$type":"chat.bsky.convo.defs#messageView","id":"target","sender":{"did":"did:plc:peer"},"text":"original"}}`
		default:
			t.Fatalf("unexpected provider method %s", r.URL.Path)
		}
		return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	}))
	operation := uuid.New()
	input := &ReplyRef{MessageID: "target"}
	first, err := service.Send(t.Context(), info, operation, "direct-1", "reply text", input)
	if err != nil || first.State != "confirmed" || first.Message == nil || first.Message.ReplyTo == nil || first.Message.ReplyTo.ID != "target" {
		t.Fatalf("reply not confirmed, state=%s error=%v", first.State, err)
	}
	repeated, err := service.Send(t.Context(), info, operation, "direct-1", "reply text", input)
	if err != nil || repeated.State != "confirmed" || sends != 1 {
		t.Fatalf("reply retry did not recover receipt, state=%s sends=%d error=%v", repeated.State, sends, err)
	}
	_, err = service.Send(t.Context(), info, operation, "direct-1", "reply text", &ReplyRef{MessageID: "elsewhere"})
	if !errors.Is(err, ErrOperationConflict) || sends != 1 {
		t.Fatalf("different reply target reused the operation, sends=%d error=%v", sends, err)
	}
}

func TestReactionUsesScopedProviderStateAndRejectsGroups(t *testing.T) {
	group, calls := false, 0
	service, _, info := newServiceFixture(t, true, append([]string{"atproto"}, auth.OptionalChatScopes()...), roundTripFunc(func(r *http.Request) (*http.Response, error) {
		body := `{"chatDisabled":false}`
		switch r.URL.Path {
		case "/xrpc/chat.bsky.actor.getStatus":
		case "/xrpc/chat.bsky.convo.getConvo":
			body = `{"convo":{"id":"direct-1","status":"accepted","members":[{"did":"did:plc:chat-service-owner"},{"did":"did:plc:peer"}]}}`
			if group {
				body = strings.Replace(body, `"status":`, `"kind":{"$type":"chat.bsky.convo.defs#groupConvo"},"status":`, 1)
			}
		case "/xrpc/chat.bsky.convo.addReaction", "/xrpc/chat.bsky.convo.removeReaction":
			calls++
			raw, err := io.ReadAll(r.Body)
			if err != nil || string(raw) != `{"convoId":"direct-1","messageId":"target","value":"👍🏽"}` || r.Header.Get("Atproto-Proxy") != auth.ChatServiceAudience {
				t.Fatal("wrong reaction payload or audience")
			}
			reactions := `[]`
			if strings.HasSuffix(r.URL.Path, "addReaction") {
				reactions = `[{"sender":{"did":"did:plc:chat-service-owner"},"value":"👍🏽","createdAt":"2026-12-10T12:01:00Z"}]`
			}
			body = `{"message":{"id":"target","rev":"2","sentAt":"2026-12-10T12:00:00Z","sender":{"did":"did:plc:peer"},"text":"original","reactions":` + reactions + `}}`
		default:
			t.Fatalf("unexpected provider method %s", r.URL.Path)
		}
		return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	}))
	for _, active := range []bool{true, true, false, false} {
		message, err := service.SetReaction(t.Context(), info, "direct-1", "target", "👍🏽", active)
		if err != nil || (len(message.Reactions) == 1) != active {
			t.Fatalf("set active=%v did not return authoritative state, error=%v", active, err)
		}
	}
	group = true
	if _, err := service.SetReaction(t.Context(), info, "direct-1", "target", "👍🏽", true); !errors.Is(err, ErrInaccessibleConversation) || calls != 4 {
		t.Fatalf("group reaction was not blocked, calls=%d error=%v", calls, err)
	}
}

func TestReactionEventsCarryOnlyViewInvalidation(t *testing.T) {
	page, err := decodeLogPage([]byte(`{"logs":[
		{"$type":"chat.bsky.convo.defs#logAddReaction","rev":"1","convoId":"direct-1","message":{"id":"target","text":"private"}},
		{"$type":"chat.bsky.convo.defs#logRemoveReaction","rev":"2","convoId":"direct-1","reaction":{"value":"👍🏽"}}
	]}`))
	if err != nil || len(page.Events) != 2 {
		t.Fatalf("reaction log decoding failed: %v", err)
	}
	for index, event := range page.Events {
		if event.Kind != []string{"reactionAdd", "reaction"}[index] || event.ConversationID != "direct-1" || event.MessageID != "" || event.SenderDID != "" {
			t.Fatal("reaction event did not reduce to a view invalidation")
		}
	}
}

func TestReactionPushQueuesAndRechecksAnAcceptedDirectMessage(t *testing.T) {
	const owner = "did:plc:chat-service-owner"
	const peer = "did:plc:peer"
	const message = `{"$type":"chat.bsky.convo.defs#messageView","id":"target","rev":"1","sentAt":"2026-12-10T12:00:00Z","sender":{"did":"` + owner + `"},"text":"private-reaction-target-canary"}`
	now := time.Now().UTC()
	reactionAt := now.Format(time.RFC3339Nano)
	nextReactionAt := now.Add(time.Minute).Format(time.RFC3339Nano)
	reaction := func(value, at string) string {
		return fmt.Sprintf(`{"value":%q,"sender":{"did":%q},"createdAt":%q}`, value, peer, at)
	}
	add := func(revision, conversation, value, at string) string {
		return fmt.Sprintf(`{"$type":"chat.bsky.convo.defs#logAddReaction","rev":%q,"convoId":%q,"message":%s,"reaction":%s}`,
			revision, conversation, message, reaction(value, at))
	}
	secondBatch := false
	getMessagesCalls := 0
	service, store, info := newServiceFixture(t, true, append([]string{"atproto"}, auth.OptionalChatScopes()...), roundTripFunc(func(r *http.Request) (*http.Response, error) {
		body := `{"chatDisabled":false}`
		status := http.StatusOK
		switch r.URL.Path {
		case "/xrpc/chat.bsky.actor.getStatus":
		case "/xrpc/chat.bsky.convo.listConvos":
			body = `{"convos":[]}`
		case "/xrpc/chat.bsky.convo.listConvoRequests":
			body = `{"requests":[]}`
		case "/xrpc/chat.bsky.convo.getLog":
			switch r.URL.Query().Get("cursor") {
			case "":
				body = `{"cursor":"0001","logs":[]}`
			case "0001":
				body = fmt.Sprintf(`{"cursor":"0005","logs":[%s,%s,%s,%s]}`,
					add("0002", "unavailable", "🤍", reactionAt), add("0003", "group-1", "🤍", reactionAt),
					add("0004", "direct-1", "🧶", reactionAt), add("0005", "direct-1", "👍🏽", reactionAt))
			case "0005":
				body = `{"cursor":"0005","logs":[]}`
				if secondBatch {
					body = fmt.Sprintf(`{"cursor":"0008","logs":[%s,%s,{"$type":"chat.bsky.convo.defs#logRemoveReaction","rev":"0008","convoId":"direct-1","message":%s,"reaction":%s}]}`,
						add("0006", "direct-1", "❤️", nextReactionAt), add("0007", "direct-1", "✨", nextReactionAt), message, reaction("❤️", nextReactionAt))
				}
			case "0008":
				body = `{"cursor":"0008","logs":[]}`
			default:
				t.Fatal("unexpected sync cursor")
			}
		case "/xrpc/chat.bsky.convo.getConvo":
			conversation := r.URL.Query().Get("convoId")
			if conversation == "unavailable" {
				status, body = http.StatusBadRequest, `{"error":"InvalidConvo"}`
				break
			}
			kind := `{"$type":"chat.bsky.convo.defs#directConvo"}`
			if conversation == "group-1" {
				kind = `{"$type":"chat.bsky.convo.defs#groupConvo"}`
			}
			latest := reaction("👍🏽", reactionAt)
			if secondBatch {
				latest = reaction("❤️", nextReactionAt)
			}
			body = fmt.Sprintf(`{"convo":{"id":%q,"status":"accepted","unreadCount":0,"members":[{"did":%q},{"did":%q}],"kind":%s,"lastReaction":{"$type":"chat.bsky.convo.defs#messageAndReactionView","message":%s,"reaction":%s}}}`,
				conversation, owner, peer, kind, message, latest)
		case "/xrpc/chat.bsky.convo.getMessages":
			getMessagesCalls++
			if r.URL.Query().Get("convoId") != "direct-1" {
				t.Fatal("a non-direct conversation entered reaction delivery")
			}
			cursor := r.URL.Query().Get("cursor")
			if len(cursor) < 6 {
				body = fmt.Sprintf(`{"messages":[],"cursor":%q}`, cursor+"x")
				break
			}
			values := []string{reaction("🧶", reactionAt), reaction("👍🏽", reactionAt)}
			if secondBatch {
				values = append(values, reaction("✨", nextReactionAt))
			}
			currentMessage := strings.TrimSuffix(message, "}") + `,"reactions":[` + strings.Join(values, ",") + `]}`
			body = `{"messages":[` + currentMessage + `]}`
		default:
			t.Fatalf("unexpected provider operation %s", r.URL.Path)
		}
		return &http.Response{StatusCode: status, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
	}))
	if _, err := store.pool.Exec(t.Context(), `WITH installation AS (
		INSERT INTO push_installations(id,device_id,platform,fcm_token,active)
		VALUES(gen_random_uuid(),'reaction-fixture','ios','synthetic-push-token',true) RETURNING id
	) INSERT INTO push_account_subscriptions(id,installation_id,account_did,routing_id,active)
	SELECT gen_random_uuid(),id,$1,gen_random_uuid(),true FROM installation`, info.DID); err != nil {
		t.Fatal(err)
	}
	selector := backgroundSessionFunc(func(context.Context, syntax.DID, []string) (string, error) { return info.SessionID, nil })
	worker, err := NewSynchronizer(service, selector, SyncOptions{Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	poll := func() {
		t.Helper()
		now = now.Add(31 * time.Second)
		if err := worker.Poll(t.Context(), info.DID); err != nil {
			t.Fatal(err)
		}
	}
	for range 5 {
		poll()
	}
	var notifications int
	var stored string
	if err := store.pool.QueryRow(t.Context(), `SELECT count(*),coalesce(string_agg(row_to_json(n)::text,''),'') FROM chat_notifications n WHERE kind='reaction'`).Scan(&notifications, &stored); err != nil || notifications != 2 {
		t.Fatalf("reaction notifications=%d error=%v", notifications, err)
	}
	for _, private := range []string{"private-reaction-target-canary", "🧶", "👍🏽", reactionAt, `"0004"`, `"0005"`} {
		if strings.Contains(stored, private) {
			t.Fatal("private reaction or provider event data was persisted")
		}
	}
	sends := 0
	dispatcher, err := NewDeliveryDispatcher(service, selector, chatPushFunc(func(_ context.Context, request push.SendRequest) (push.ProviderResult, error) {
		sends++
		if request.Chat == nil || !request.Chat.Reaction || !request.Chat.AcceptedConversation {
			t.Fatal("reaction push did not use private accepted-conversation routing")
		}
		return push.ProviderResult{Class: push.ResultSuccess}, nil
	}), DeliveryOptions{Now: func() time.Time { return now }})
	if err != nil {
		t.Fatal(err)
	}
	for want := 1; want <= 2; want++ {
		if processed, err := dispatcher.ProcessOne(t.Context()); !processed || err != nil || sends != want {
			t.Fatalf("reaction push did not send, processed=%v sends=%d want=%d error=%v", processed, sends, want, err)
		}
	}
	if getMessagesCalls != 14 {
		t.Fatalf("deep reaction lookups used %d message pages, want 14", getMessagesCalls)
	}
	secondBatch = true
	poll()
	for range 2 {
		if processed, err := dispatcher.ProcessOne(t.Context()); !processed || err != nil {
			t.Fatalf("reaction push was not processed, processed=%v error=%v", processed, err)
		}
	}
	if sends != 3 {
		t.Fatalf("removed reaction changed expected deliveries, sends=%d want=3", sends)
	}
	var sent, cancelled int
	if err := store.pool.QueryRow(t.Context(), `SELECT count(*) FILTER (WHERE status='succeeded'),count(*) FILTER (WHERE status='cancelled') FROM chat_push_deliveries`).Scan(&sent, &cancelled); err != nil || sent != 3 || cancelled != 1 {
		t.Fatalf("reaction deliveries succeeded=%d cancelled=%d error=%v", sent, cancelled, err)
	}
}
