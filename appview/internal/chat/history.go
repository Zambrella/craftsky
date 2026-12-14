package chat

import (
	"context"
	"encoding/json"
	"errors"
	"sort"
	"time"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/chatdb"
)

type MessagePage struct {
	Items  []Message    `json:"items"`
	Cursor Continuation `json:"cursor,omitempty"`
}

func decodeMessage(raw json.RawMessage, owner, peer syntax.DID) (Message, error) {
	var envelope struct {
		Type   string    `json:"$type"`
		ID     MessageID `json:"id"`
		Rev    string    `json:"rev"`
		SentAt string    `json:"sentAt"`
	}
	if err := json.Unmarshal(raw, &envelope); err != nil {
		return Message{}, errorsProviderCause(err)
	}
	if envelope.ID == "" || len(envelope.Rev) > 512 {
		return Message{}, ErrProviderResponse
	}
	sentAt, err := time.Parse(time.RFC3339Nano, envelope.SentAt)
	if err != nil {
		return Message{}, ErrProviderResponse
	}
	message := Message{ID: envelope.ID, Revision: envelope.Rev, Kind: "unsupported", SentAt: sentAt.UTC().Format(time.RFC3339Nano)}
	switch envelope.Type {
	case "chat.bsky.convo.defs#messageView":
		return decodeMessageView(raw, owner, peer)
	case "chat.bsky.convo.defs#deletedMessageView":
		message.Kind = "deleted"
	}
	return message, nil
}

func decodeMessageView(raw json.RawMessage, owner, peer syntax.DID) (Message, error) {
	// The pinned Indigo view handles reactions but predates reply previews.
	var view struct {
		upstream.ConvoDefs_MessageView
		ReplyTo *upstream.ConvoDefs_MessageView `json:"replyTo"`
	}
	if err := unmarshalChatRecordViews(raw, &view); err != nil {
		return Message{}, errorsProviderCause(err)
	}
	if (view.LexiconTypeID != "" && view.LexiconTypeID != "chat.bsky.convo.defs#messageView") ||
		!validOpaqueID(view.Id) || len(view.Rev) > 512 {
		return Message{}, ErrProviderResponse
	}
	sentAt, err := time.Parse(time.RFC3339Nano, view.SentAt)
	if err != nil {
		return Message{}, ErrProviderResponse
	}
	message := messageFromView(&view.ConvoDefs_MessageView, nil, nil)
	message.SentAt = sentAt.UTC().Format(time.RFC3339Nano)
	if message.SenderDID == "" || (message.SenderDID != owner && message.SenderDID != peer) {
		return Message{ID: message.ID, Revision: message.Revision, Kind: "unsupported", SentAt: message.SentAt}, nil
	}
	if reply := view.ReplyTo; reply != nil && validOpaqueID(reply.Id) && MessageID(reply.Id) != message.ID {
		preview := &ReplyPreview{ID: MessageID(reply.Id), Kind: "unsupported"}
		switch reply.LexiconTypeID {
		case "chat.bsky.convo.defs#deletedMessageView":
			preview.Kind = "deleted"
		case "chat.bsky.convo.defs#messageView":
			target := messageFromView(reply, nil, nil)
			if target.Kind == "text" && (target.SenderDID == owner || target.SenderDID == peer) {
				preview.Kind, preview.SenderDID, preview.Text, preview.EmbedURL = target.Kind, target.SenderDID, target.Text, target.EmbedURL
			}
		}
		message.ReplyTo = preview
	}
	if message.Kind == "text" {
		message.Links = messageLinks(message.Text, view.Facets)
	}
	for _, reaction := range view.Reactions {
		if reaction == nil || reaction.Sender == nil || ValidateReactionValue(reaction.Value) != nil {
			continue
		}
		did, err := syntax.ParseDID(reaction.Sender.Did)
		if err != nil || (did != owner && did != peer) {
			continue
		}
		at, err := time.Parse(time.RFC3339Nano, reaction.CreatedAt)
		if err != nil {
			continue
		}
		message.Reactions = append(message.Reactions, Reaction{Value: reaction.Value, SenderDID: did, CreatedAt: at.UTC().Format(time.RFC3339Nano)})
	}
	return *message, nil
}

func (service *Service) History(ctx context.Context, info auth.AuthInfo, id ConversationID, cursor Continuation, limit int) (MessagePage, error) {
	result := MessagePage{Items: make([]Message, 0)}
	if !validOpaqueID(string(id)) {
		return result, ErrInvalidIdentifier
	}
	if limit == 0 {
		limit = 50
	}
	if limit < 1 || limit > 100 {
		return result, ErrInvalidIdentifier
	}
	if _, err := ParseContinuation(string(cursor)); err != nil {
		return result, err
	}
	err := service.withRPC(ctx, info, []syntax.NSID{"chat.bsky.convo.getConvo", "chat.bsky.convo.getMessages"}, func(ctx context.Context, transport *Transport) error {
		connection, err := service.accountInSession(ctx, info)
		if err != nil {
			return err
		}
		conversation, err := service.supportedConversation(ctx, transport, info.DID, id)
		if err != nil {
			return err
		}
		peer, err := directPeer(info.DID, conversation)
		if err != nil {
			return err
		}
		result, err = service.historyPage(ctx, transport, info.DID, connection.Generation, id, peer, cursor, limit)
		if err != nil {
			return err
		}
		blocked, err := service.blocked(ctx, info.DID, peer)
		if err != nil {
			return err
		}
		if blocked || conversationHasBlock(conversation) {
			result.hidePeerReactions(info.DID)
		}
		return nil
	})
	return result, err
}

// historyPage consumes the caller's already-authorized conversation and session.
// Public entry points must establish membership/profile and capability checks.
func (service *Service) historyPage(ctx context.Context, transport *Transport, owner syntax.DID, generation int64, id ConversationID, peer syntax.DID, cursor Continuation, limit int) (MessagePage, error) {
	result := MessagePage{Items: make([]Message, 0)}
	rawCursor, err := service.resolveCursor(ctx, owner, generation, "history:"+string(id), cursor)
	if err != nil {
		return result, err
	}
	params := map[string]any{"convoId": string(id), "limit": int64(limit)}
	if rawCursor != "" {
		params["cursor"] = rawCursor
	}
	var page struct {
		Messages []json.RawMessage `json:"messages"`
		Cursor   *string           `json:"cursor"`
	}
	if err := transport.Query(ctx, "chat.bsky.convo.getMessages", params, &page); err != nil {
		return result, err
	}
	if page.Messages == nil || len(page.Messages) > limit {
		return result, ErrProviderResponse
	}
	for _, raw := range page.Messages {
		message, err := decodeMessage(raw, owner, peer)
		if err != nil {
			return result, err
		}
		result.Items = append(result.Items, message)
	}
	if cursor != "" {
		ids := make([]string, 0, len(result.Items))
		for _, message := range result.Items {
			ids = append(ids, string(message.ID))
		}
		if err := service.store.owners.WithAuthTransaction(ctx, func(tx pgx.Tx) error {
			return chatdb.New(tx).RecordChatPageMessages(ctx, chatdb.RecordChatPageMessagesParams{OwnerDid: owner.String(), ID: pgtype.UUID{Bytes: uuid.MustParse(string(cursor)), Valid: true}, Scope: "history:" + string(id), Generation: generation, MessageIds: ids})
		}); err != nil {
			return result, err
		}
	}
	sort.SliceStable(result.Items, func(i, j int) bool {
		a, _ := time.Parse(time.RFC3339Nano, result.Items[i].SentAt)
		b, _ := time.Parse(time.RFC3339Nano, result.Items[j].SentAt)
		if a.Equal(b) {
			return result.Items[i].ID < result.Items[j].ID
		}
		return a.Before(b)
	})
	if page.Cursor != nil && *page.Cursor != "" {
		if *page.Cursor == rawCursor {
			return result, ErrProviderResponse
		}
		result.Cursor, err = service.retainCursor(ctx, owner, generation, "history:"+string(id), *page.Cursor)
	}
	return result, err
}

func errorsProviderCause(cause error) error { return errors.Join(ErrProviderResponse, cause) }
