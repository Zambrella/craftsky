package chat

import (
	"context"
	"encoding/json"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/auth"
)

// SetReaction expresses the desired state. Both provider procedures are
// idempotent, so they need no send-operation receipt.
func (service *Service) SetReaction(ctx context.Context, info auth.AuthInfo, id ConversationID, messageID MessageID, value string, active bool) (Message, error) {
	if !validOpaqueID(string(id)) || !validOpaqueID(string(messageID)) {
		return Message{}, ErrInvalidIdentifier
	}
	if err := ValidateReactionValue(value); err != nil {
		return Message{}, err
	}
	method := syntax.NSID("chat.bsky.convo.removeReaction")
	if active {
		method = "chat.bsky.convo.addReaction"
	}
	var message Message
	err := service.withMessageWrite(ctx, info, id, method, func(ctx context.Context, transport *Transport, peer syntax.DID) error {
		body := upstream.ConvoAddReaction_Input{ConvoId: string(id), MessageId: string(messageID), Value: value}
		var response struct {
			Message json.RawMessage `json:"message"`
		}
		if err := transport.Procedure(ctx, method, body, &response); err != nil {
			return err
		}
		var err error
		message, err = decodeMessageView(response.Message, info.DID, peer)
		if err != nil {
			return err
		}
		if message.ID != messageID || message.SenderDID == "" {
			return ErrProviderResponse
		}
		present := false
		for _, reaction := range message.Reactions {
			if reaction.SenderDID == info.DID && reaction.Value == value {
				present = true
				break
			}
		}
		if present != active {
			return ErrProviderResponse
		}
		return nil
	})
	return message, err
}
