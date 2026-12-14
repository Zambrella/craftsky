package chat

import (
	"errors"
	"io"
	"net/http"
	"reflect"
	"strings"
	"testing"

	"social.craftsky/appview/internal/auth"
)

func TestNotificationPreferencesOnlyWriteSuppliedProviderPreference(t *testing.T) {
	var calls []string
	scopes := append(auth.DefaultScopes(), rpcScopes("chat.bsky.actor.getStatus", getNotificationPreferences, putNotificationPreferences)...)
	service, _, info := newServiceFixture(t, true, scopes, roundTripFunc(func(request *http.Request) (*http.Response, error) {
		calls = append(calls, request.Method+" "+request.URL.Path)
		if got := request.Header.Get("Atproto-Proxy"); got != auth.ChatServiceAudience {
			t.Fatalf("unexpected proxy audience: %q", got)
		}
		var body string
		switch request.URL.Path {
		case "/xrpc/chat.bsky.actor.getStatus":
			body = `{"chatDisabled":false}`
		case "/xrpc/chat.bsky.notification.getPreferences":
			body = `{"preferences":{"chat":{"include":"all","push":true},"chatRequest":{"include":"follows","push":true},"groupChat":{"include":"all","push":true}}}`
		case "/xrpc/chat.bsky.notification.putPreferences":
			raw, err := io.ReadAll(request.Body)
			if err != nil || string(raw) != `{"chatRequest":{"include":"follows","push":false}}` {
				t.Fatalf("unexpected update: %s, %v", raw, err)
			}
			body = `{"preferences":{"chat":{"include":"all","push":true},"chatRequest":{"include":"follows","push":false}}}`
		default:
			t.Fatalf("unexpected upstream method: %s", request.URL.Path)
		}
		return &http.Response{StatusCode: http.StatusOK, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body))}, nil
	}))
	initial, err := service.GetNotificationPreferences(t.Context(), info)
	if err != nil || initial.Chat.Include != "all" || initial.ChatRequest.Include != "follows" || !*initial.Chat.Push || !*initial.ChatRequest.Push {
		t.Fatalf("initial preferences = %+v, %v", initial, err)
	}
	disabled := false
	updated, err := service.SetNotificationPreferences(t.Context(), info, NotificationPreferenceUpdate{
		ChatRequest: &NotificationPreference{Include: "follows", Push: &disabled},
	})
	if err != nil || !*updated.Chat.Push || *updated.ChatRequest.Push {
		t.Fatalf("updated preferences = %+v, %v", updated, err)
	}
	if want := []string{
		"GET /xrpc/chat.bsky.actor.getStatus", "GET /xrpc/chat.bsky.notification.getPreferences",
		"GET /xrpc/chat.bsky.actor.getStatus", "POST /xrpc/chat.bsky.notification.putPreferences",
	}; !reflect.DeepEqual(calls, want) {
		t.Fatalf("calls = %v, want %v", calls, want)
	}
}

func TestNotificationPreferencesRejectInvalidUpdateAndProviderResponse(t *testing.T) {
	var service *Service
	enabled := true
	for _, update := range []NotificationPreferenceUpdate{
		{},
		{Chat: &NotificationPreference{Include: "all"}},
		{ChatRequest: &NotificationPreference{Include: "everyone", Push: &enabled}},
	} {
		if _, err := service.SetNotificationPreferences(t.Context(), auth.AuthInfo{}, update); !errors.Is(err, ErrInvalidNotificationPreferences) {
			t.Fatalf("invalid update returned %v", err)
		}
	}
	response := notificationPreferencesResponse{Preferences: NotificationPreferences{
		Chat:        NotificationPreference{Include: "all", Push: &enabled},
		ChatRequest: NotificationPreference{Include: "follows"},
	}}
	if _, err := response.result(nil); !errors.Is(err, ErrProviderResponse) {
		t.Fatalf("invalid provider response returned %v", err)
	}
}
