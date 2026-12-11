package chat

import (
	"bytes"
	"encoding/json"
	"io"
	"net/http"
	"strings"
	"testing"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/atclient"
)

func TestMessageEmbedURLOnlyProjectsRecognizedPublicRecords(t *testing.T) {
	for _, tc := range []struct {
		name  string
		embed string
		want  string
	}{
		{
			name:  "Bluesky post",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://did:plc:maker/app.bsky.feed.post/abc","embeds":[{"$type":"app.bsky.embed.external#view","external":{"uri":"https://tracker.invalid/private"}}]}}`,
			want:  "https://bsky.app/profile/did:plc:maker/post/abc",
		},
		{
			name:  "CraftSky post with an escaped DID",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://did:web:example.org%3A443/social.craftsky.feed.post/abc"}}`,
			want:  "https://app.craftsky.social/posts/did:web:example.org%253A443/abc",
		},
		{
			name:  "CraftSky event",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://did:plc:maker/social.craftsky.business.event/abc"}}`,
			want:  "https://app.craftsky.social/events/did:plc:maker/abc",
		},
		{
			name:  "public feed",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.feed.defs#generatorView","uri":"at://did:plc:maker/app.bsky.feed.generator/abc"}}`,
			want:  "https://bsky.app/profile/did:plc:maker/feed/abc",
		},
		{
			name:  "blocked public post",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewBlocked","uri":"at://did:plc:maker/app.bsky.feed.post/abc","blocked":true}}`,
		},
		{
			name:  "group invite",
			embed: `{"$type":"chat.bsky.embed.joinLink#view"}`,
		},
		{
			name:  "unrecognized collection",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://did:plc:maker/chat.bsky.actor.declaration/self"}}`,
		},
		{
			name:  "noncanonical authority",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://maker.test/app.bsky.feed.post/abc"}}`,
		},
		{
			name:  "invalid record key",
			embed: `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://did:plc:maker/app.bsky.feed.post/.."}}`,
		},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var view upstream.ConvoDefs_MessageView
			if err := json.Unmarshal([]byte(`{"embed":`+tc.embed+`}`), &view); err != nil {
				t.Fatal(err)
			}
			if got := messageEmbedURL(&view); got != tc.want {
				t.Fatalf("link = %q, want %q", got, tc.want)
			}
		})
	}
}

func TestReplyWithUnknownRecordValueKeepsMessageAndMasksDeletedQuote(t *testing.T) {
	const record = `{"$type":"app.bsky.embed.record#vie\u0077","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://did:plc:peer/com.example.feed.entry/one","value":{"$type":"com.example.feed.entry","text":"private-record-value"}}}`
	for _, tc := range []struct {
		viewType string
		wantKind string
		wantText string
	}{
		{"messageView", "text", "Quoted sender's text"},
		{"deletedMessageView", "deleted", ""},
	} {
		t.Run(tc.viewType, func(t *testing.T) {
			raw := []byte(`{"$type":"chat.bsky.convo.defs#messageView","id":"answer","rev":"2","text":"Reply body","sentAt":"2026-11-28T12:00:00Z","sender":{"did":"did:plc:viewer"},"replyTo":{"$type":"chat.bsky.convo.defs#` + tc.viewType + `","id":"question","sender":{"did":"did:plc:peer"},"text":"Quoted sender's text","embed":` + record + `}}`)
			message, err := decodeMessage(raw, "did:plc:viewer", "did:plc:peer")
			if err != nil || message.Text != "Reply body" || message.ReplyTo == nil || message.ReplyTo.Kind != tc.wantKind || message.ReplyTo.Text != tc.wantText || message.ReplyTo.EmbedURL != "" {
				t.Fatalf("message or quote unavailable: %v", err)
			}
			encoded, err := json.Marshal(message)
			if err != nil || bytes.Contains(encoded, []byte("private-record-value")) ||
				(tc.wantKind == "deleted" && (message.ReplyTo.SenderDID != "" || bytes.Contains(encoded, []byte("Quoted sender's text")))) {
				t.Fatalf("protected quote data was serialized: %v", err)
			}
		})
	}
}

func TestConversationTransportProjectsOptionalRecordMetadata(t *testing.T) {
	const embed = `{"$type":"app.bsky.embed.record#view","record":{"$type":"app.bsky.embed.record#viewRecord","uri":"at://did:plc:peer/social.craftsky.feed.post/one","value":{"$type":"com.example.unknownRecord","hidden":"private-record-value"}}}`
	const message = `{"$type":"chat.bsky.convo.defs#messageView","id":"latest","rev":"1","text":"","sender":{"did":"did:plc:peer"},"sentAt":"2026-11-28T12:00:00Z","embed":` + embed + `}`
	const convo = `{"$type":"chat.bsky.convo.defs#convoView","id":"direct-convo","status":"accepted","members":[{"did":"did:plc:viewer"},{"did":"did:plc:peer"}],"lastMessage":` + message + `}`
	transport := NewTransport(&atclient.APIClient{Host: "https://pds.example", Client: &http.Client{Transport: roundTripFunc(func(request *http.Request) (*http.Response, error) {
		body := `{"convo":` + convo + `}`
		if strings.HasSuffix(request.URL.Path, "/chat.bsky.convo.listConvos") {
			body = `{"convos":[` + convo + `]}`
		}
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(body))}, nil
	})}})
	var single upstream.ConvoGetConvo_Output
	if err := transport.Query(t.Context(), "chat.bsky.convo.getConvo", nil, &single); err != nil {
		t.Fatal(err)
	}
	var list upstream.ConvoListConvos_Output
	if err := transport.Query(t.Context(), "chat.bsky.convo.listConvos", nil, &list); err != nil {
		t.Fatal(err)
	}
	if single.Convo == nil || len(list.Convos) != 1 {
		t.Fatal("missing conversation view")
	}
	for _, view := range []*upstream.ConvoDefs_ConvoView{single.Convo, list.Convos[0]} {
		parsed, err := conversationFromView("did:plc:viewer", view)
		if err != nil || parsed.LastMessage == nil || parsed.LastMessage.Kind != "text" || parsed.LastMessage.EmbedURL != "https://app.craftsky.social/posts/did:plc:peer/one" {
			t.Fatalf("missing recognized public record: %v", err)
		}
	}
}
