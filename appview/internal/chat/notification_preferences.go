package chat

import (
	"context"
	"errors"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/auth"
)

const (
	getNotificationPreferences syntax.NSID = "chat.bsky.notification.getPreferences"
	putNotificationPreferences syntax.NSID = "chat.bsky.notification.putPreferences"
)

var ErrInvalidNotificationPreferences = errors.New("invalid messaging notification preferences")

type NotificationPreference struct {
	Include string `json:"include"`
	Push    *bool  `json:"push"`
}

func (preference NotificationPreference) valid() bool {
	return preference.Push != nil && (preference.Include == "all" || preference.Include == "follows")
}

type NotificationPreferences struct {
	Chat        NotificationPreference `json:"chat"`
	ChatRequest NotificationPreference `json:"chatRequest"`
}

type NotificationPreferenceUpdate struct {
	Chat        *NotificationPreference `json:"chat,omitempty"`
	ChatRequest *NotificationPreference `json:"chatRequest,omitempty"`
}

type notificationPreferencesResponse struct {
	Preferences NotificationPreferences `json:"preferences"`
}

func (service *Service) GetNotificationPreferences(ctx context.Context, info auth.AuthInfo) (NotificationPreferences, error) {
	var response notificationPreferencesResponse
	err := service.withRPC(ctx, info, []syntax.NSID{getNotificationPreferences}, func(ctx context.Context, transport *Transport) error {
		return transport.Query(ctx, getNotificationPreferences, nil, &response)
	})
	return response.result(err)
}

func (service *Service) SetNotificationPreferences(ctx context.Context, info auth.AuthInfo, update NotificationPreferenceUpdate) (NotificationPreferences, error) {
	if (update.Chat == nil && update.ChatRequest == nil) ||
		(update.Chat != nil && !update.Chat.valid()) ||
		(update.ChatRequest != nil && !update.ChatRequest.valid()) {
		return NotificationPreferences{}, ErrInvalidNotificationPreferences
	}
	var response notificationPreferencesResponse
	err := service.withRPC(ctx, info, []syntax.NSID{putNotificationPreferences}, func(ctx context.Context, transport *Transport) error {
		return transport.Procedure(ctx, putNotificationPreferences, update, &response)
	})
	return response.result(err)
}

func (response notificationPreferencesResponse) result(err error) (NotificationPreferences, error) {
	if err != nil {
		return NotificationPreferences{}, err
	}
	preferences := response.Preferences
	if !preferences.Chat.valid() || !preferences.ChatRequest.valid() {
		return NotificationPreferences{}, ErrProviderResponse
	}
	return preferences, nil
}
