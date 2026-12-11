package chat

import (
	"context"
	"encoding/json"
	"errors"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/chatdb"
	"social.craftsky/appview/internal/ownerlifecycle"
)

var ErrRequestNotAccepted = errors.New("accept this conversation before sending")
var ErrBlocked = errors.New("messaging is unavailable for this relationship")

type EffectSessionRunner interface {
	WithCapabilityEffect(context.Context, []ownerlifecycle.ExpectedOwner, syntax.DID, string, []string, auth.OAuthSessionOperation) error
}

type Message struct {
	ID        MessageID     `json:"id"`
	Revision  string        `json:"revision"`
	Kind      string        `json:"kind"`
	SenderDID syntax.DID    `json:"senderDid,omitempty"`
	Text      string        `json:"text,omitempty"`
	SentAt    string        `json:"sentAt,omitempty"`
	EmbedURL  string        `json:"embedUrl,omitempty"`
	Links     []MessageLink `json:"links,omitempty"`
	ReplyTo   *ReplyPreview `json:"replyTo,omitempty"`
	Reactions []Reaction    `json:"reactions,omitempty"`
}

type ReplyRef struct {
	MessageID MessageID `json:"messageId"`
}

type ReplyPreview struct {
	ID        MessageID  `json:"id"`
	Kind      string     `json:"kind"`
	SenderDID syntax.DID `json:"senderDid,omitempty"`
	Text      string     `json:"text,omitempty"`
	EmbedURL  string     `json:"embedUrl,omitempty"`
}

type Reaction struct {
	Value     string     `json:"value"`
	SenderDID syntax.DID `json:"senderDid"`
	CreatedAt string     `json:"createdAt"`
}

// Indigo's pinned message input predates reply references.
type sendMessageInput struct {
	upstream.ConvoDefs_MessageInput
	ReplyTo *ReplyRef `json:"replyTo,omitempty"`
}
type SendOutcome struct {
	OperationReceipt
	Message *Message `json:"message,omitempty"`
}

func (service *Service) expectedParticipants(ctx context.Context, owner, peer syntax.DID) ([]ownerlifecycle.ExpectedOwner, error) {
	result := make([]ownerlifecycle.ExpectedOwner, 0, 2)
	for _, did := range []syntax.DID{owner, peer} {
		authority, err := service.store.owners.Get(ctx, did)
		if errors.Is(err, pgx.ErrNoRows) && did != owner {
			result = append(result, ownerlifecycle.ExpectedOwner{Owner: did, AllowMissing: true})
			continue
		}
		if err != nil {
			return nil, err
		}
		if authority.State != ownerlifecycle.StateActive {
			return nil, ownerlifecycle.ErrOwnerNotActive
		}
		result = append(result, ownerlifecycle.ExpectedOwner{Owner: did, Generation: authority.Generation})
	}
	return result, nil
}

func (service *Service) Send(ctx context.Context, info auth.AuthInfo, id uuid.UUID, conversationID ConversationID, text string, replyTo *ReplyRef) (SendOutcome, error) {
	if err := ValidateMessageText(text); err != nil {
		return SendOutcome{}, err
	}
	if id == uuid.Nil || !validOpaqueID(string(conversationID)) {
		return SendOutcome{}, ErrInaccessibleConversation
	}
	if replyTo != nil && !validOpaqueID(string(replyTo.MessageID)) {
		return SendOutcome{}, ErrInvalidIdentifier
	}
	if service.operations == nil {
		return SendOutcome{}, ErrOperationUnavailable
	}
	var outcome SendOutcome
	err := service.withMessageWrite(ctx, info, conversationID, "chat.bsky.convo.sendMessage", func(ctx context.Context, transport *Transport, peer syntax.DID) error {
		body := struct {
			ConvoID ConversationID   `json:"convoId"`
			Message sendMessageInput `json:"message"`
		}{conversationID, sendMessageInput{ConvoDefs_MessageInput: upstream.ConvoDefs_MessageInput{Text: text}, ReplyTo: replyTo}}
		var err error
		outcome.OperationReceipt, err = service.operations.Execute(ctx, info.DID, id, "send", body, func(ctx context.Context) (OperationResult, error) {
			body.Message.Facets, body.Message.Embed = service.enricher.Enrich(ctx, text)
			var raw json.RawMessage
			if err := transport.Procedure(ctx, "chat.bsky.convo.sendMessage", body, &raw); err != nil {
				return OperationResult{}, err
			}
			message, err := decodeMessageView(raw, info.DID, peer)
			if err != nil {
				return OperationResult{}, err
			}
			if message.SenderDID != info.DID || message.Text != text ||
				(replyTo != nil && (message.ReplyTo == nil || message.ReplyTo.ID != replyTo.MessageID)) {
				return OperationResult{}, ErrProviderResponse
			}
			outcome.Message = &message
			return OperationResult{ID: string(message.ID), Revision: message.Revision}, nil
		})
		if outcome.State != "confirmed" {
			outcome.Message = nil
		}
		return err
	})
	return outcome, err
}

func (service *Service) withMessageWrite(ctx context.Context, info auth.AuthInfo, conversationID ConversationID, method syntax.NSID, write func(context.Context, *Transport, syntax.DID) error) error {
	effects, ok := service.sessions.(EffectSessionRunner)
	if !ok {
		return ErrOperationUnavailable
	}
	initial, err := service.store.ConnectionForChild(ctx, info)
	if err != nil {
		return err
	}
	if !initial.Enabled {
		return ErrDisabled
	}
	var peer syntax.DID
	err = service.withRPC(ctx, info, []syntax.NSID{"chat.bsky.convo.getConvo"}, func(ctx context.Context, transport *Transport) error {
		conversation, err := service.supportedConversation(ctx, transport, info.DID, conversationID)
		if err != nil {
			return err
		}
		if *conversation.Status != "accepted" {
			return ErrRequestNotAccepted
		}
		peer, err = directPeer(info.DID, conversation)
		return err
	})
	if err != nil {
		return err
	}
	expected, err := service.expectedParticipants(ctx, info.DID, peer)
	if err != nil {
		return err
	}
	return effects.WithCapabilityEffect(ctx, expected, info.DID, info.SessionID, rpcScopes("chat.bsky.actor.getStatus", "chat.bsky.convo.getConvo", method), func(ctx context.Context, session *oauth.ClientSession) error {
		connection, err := service.accountInSession(ctx, info)
		if err != nil {
			return err
		}
		if !connection.Enabled || connection.Generation != initial.Generation {
			return ErrConnectionChanged
		}
		transport, err := service.transport(session)
		if err != nil {
			return err
		}
		var status struct {
			ChatDisabled *bool `json:"chatDisabled"`
		}
		if err := transport.Query(ctx, "chat.bsky.actor.getStatus", nil, &status); err != nil {
			return err
		}
		if status.ChatDisabled == nil {
			return ErrProviderResponse
		}
		if *status.ChatDisabled {
			return ErrRestricted
		}
		conversation, err := service.supportedConversation(ctx, transport, info.DID, conversationID)
		if err != nil {
			return err
		}
		currentPeer, err := directPeer(info.DID, conversation)
		if err != nil {
			return err
		}
		if currentPeer != peer {
			return ErrInaccessibleConversation
		}
		if *conversation.Status != "accepted" {
			return ErrRequestNotAccepted
		}
		if conversationHasBlock(conversation) {
			return ErrBlocked
		}
		if err := service.store.owners.WithAuthTransaction(ctx, func(tx pgx.Tx) error {
			blocked, err := chatdb.New(tx).ChatBlocked(ctx, chatdb.ChatBlockedParams{Viewer: info.DID.String(), Peer: peer.String()})
			if err != nil {
				return err
			}
			if !blocked.Valid || blocked.Bool {
				return ErrBlocked
			}
			return nil
		}); err != nil {
			return err
		}
		return write(ctx, transport, peer)
	})
}
