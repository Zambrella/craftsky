package chat

import (
	"context"
	"errors"
	"strconv"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/atclient"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/chatdb"
)

var errMessageLookupIncomplete = errors.New("private message lookup has more pages")

func invalidConversation(err error) bool {
	var provider *atclient.APIError
	return errors.As(err, &provider) && provider.StatusCode == 400 && provider.Name == "InvalidConvo"
}

func conversationUnavailable(err error) bool {
	var provider *atclient.APIError
	return invalidConversation(err) || errors.As(err, &provider) &&
		(provider.StatusCode == 403 || provider.StatusCode == 404 || provider.StatusCode == 410)
}

func currentConversation(ctx context.Context, transport *Transport, owner syntax.DID, id ConversationID) (*upstream.ConvoDefs_ConvoView, error) {
	if !validOpaqueID(string(id)) {
		return nil, ErrInaccessibleConversation
	}
	var response upstream.ConvoGetConvo_Output
	if err := transport.Query(ctx, "chat.bsky.convo.getConvo", map[string]any{"convoId": string(id)}, &response); err != nil {
		if conversationUnavailable(err) {
			return nil, errors.Join(ErrInaccessibleConversation, err)
		}
		return nil, err
	}
	if _, err := directPeer(owner, response.Convo); err != nil {
		return nil, err
	}
	if response.Convo.Id != string(id) {
		return nil, ErrInaccessibleConversation
	}
	return response.Convo, nil
}

func (service *Service) supportedConversation(ctx context.Context, transport *Transport, owner syntax.DID, id ConversationID) (*upstream.ConvoDefs_ConvoView, error) {
	view, err := currentConversation(ctx, transport, owner, id)
	if err != nil {
		return nil, err
	}
	peer, _ := directPeer(owner, view)
	if err := service.requireProfiles(ctx, owner, peer); err != nil {
		return nil, err
	}
	return view, nil
}

func currentMessage(ctx context.Context, transport *Transport, conversation ConversationID, messageID MessageID, pageHint string) (*upstream.ConvoDefs_MessageView, error) {
	maxPages := 5
	if pageHint != "" {
		maxPages = 1
	}
	message, err := findCurrentMessage(ctx, transport, conversation, messageID, pageHint, maxPages)
	if errors.Is(err, errMessageLookupIncomplete) {
		return nil, ErrInaccessibleConversation
	}
	return message, err
}

// A zero page limit lets background delivery use its existing deadline.
func findCurrentMessage(ctx context.Context, transport *Transport, conversation ConversationID, messageID MessageID, cursor string, maxPages int) (*upstream.ConvoDefs_MessageView, error) {
	if !validOpaqueID(string(messageID)) {
		return nil, ErrInaccessibleConversation
	}
	seen := make(map[string]struct{})
	for pageIndex := 0; maxPages == 0 || pageIndex < maxPages; pageIndex++ {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		params := map[string]any{"convoId": string(conversation), "limit": int64(100)}
		if cursor != "" {
			seen[cursor] = struct{}{}
			params["cursor"] = cursor
		}
		var page upstream.ConvoGetMessages_Output
		if err := transport.Query(ctx, "chat.bsky.convo.getMessages", params, &page); err != nil {
			if conversationUnavailable(err) {
				return nil, errors.Join(ErrInaccessibleConversation, err)
			}
			return nil, err
		}
		if page.Messages == nil || len(page.Messages) > 100 {
			return nil, ErrProviderResponse
		}
		for _, item := range page.Messages {
			if item == nil {
				continue
			}
			if item.ConvoDefs_MessageView != nil && item.ConvoDefs_MessageView.Id == string(messageID) {
				return item.ConvoDefs_MessageView, nil
			}
			if item.ConvoDefs_DeletedMessageView != nil && item.ConvoDefs_DeletedMessageView.Id == string(messageID) {
				return nil, ErrInaccessibleConversation
			}
		}
		if page.Cursor == nil || *page.Cursor == "" {
			return nil, ErrInaccessibleConversation
		}
		cursor = *page.Cursor
		if _, repeated := seen[cursor]; repeated || len(cursor) > 8192 {
			return nil, ErrProviderResponse
		}
	}
	return nil, errMessageLookupIncomplete
}

func (service *Service) Report(ctx context.Context, info auth.AuthInfo, id uuid.UUID, conversationID ConversationID, messageID MessageID, reasonType string, reason *string) (OperationReceipt, error) {
	if err := ValidateReportInput(reasonType, reason); err != nil {
		return OperationReceipt{}, err
	}
	if id == uuid.Nil || !validOpaqueID(string(conversationID)) || !validOpaqueID(string(messageID)) {
		return OperationReceipt{}, ErrInaccessibleConversation
	}
	if service.operations == nil {
		return OperationReceipt{}, ErrOperationUnavailable
	}
	var receipt OperationReceipt
	err := service.withRPC(ctx, info, []syntax.NSID{"chat.bsky.convo.getConvo", "chat.bsky.convo.getMessages", "com.atproto.moderation.createReport"}, func(ctx context.Context, transport *Transport) error {
		connection, err := service.accountInSession(ctx, info)
		if err != nil {
			return err
		}
		conversation, err := service.supportedConversation(ctx, transport, info.DID, conversationID)
		if err != nil {
			return err
		}
		var hint string
		if err := service.store.owners.WithAuthTransaction(ctx, func(tx pgx.Tx) error {
			var err error
			hint, err = chatdb.New(tx).FindChatMessagePage(ctx, chatdb.FindChatMessagePageParams{OwnerDid: info.DID.String(), Scope: "history:" + string(conversationID), Generation: connection.Generation, Column4: string(messageID)})
			if errors.Is(err, pgx.ErrNoRows) {
				return nil
			}
			return err
		}); err != nil {
			return err
		}
		message, err := currentMessage(ctx, transport, conversationID, messageID, hint)
		if err != nil {
			return err
		}
		evidence, err := BuildReportEvidence(info.DID, conversation, message)
		if err != nil {
			return err
		}
		body := struct {
			ReasonType string                         `json:"reasonType"`
			Reason     *string                        `json:"reason,omitempty"`
			Subject    *upstream.ConvoDefs_MessageRef `json:"subject"`
		}{reasonType, reason, evidence}
		receipt, err = service.operations.Execute(ctx, info.DID, id, "report", body, func(ctx context.Context) (OperationResult, error) {
			var response struct {
				ID int64 `json:"id"`
			}
			if err := transport.Procedure(ctx, "com.atproto.moderation.createReport", body, &response); err != nil {
				return OperationResult{}, err
			}
			if response.ID <= 0 {
				return OperationResult{}, ErrProviderResponse
			}
			return OperationResult{ID: strconv.FormatInt(response.ID, 10)}, nil
		})
		return err
	})
	return receipt, err
}

func (service *Service) ReportConversation(ctx context.Context, info auth.AuthInfo, id uuid.UUID, conversationID ConversationID, reasonType string, reason *string) (OperationReceipt, error) {
	if err := ValidateReportInput(reasonType, reason); err != nil {
		return OperationReceipt{}, err
	}
	if id == uuid.Nil || !validOpaqueID(string(conversationID)) {
		return OperationReceipt{}, ErrInaccessibleConversation
	}
	if service.operations == nil {
		return OperationReceipt{}, ErrOperationUnavailable
	}
	var receipt OperationReceipt
	err := service.withRPC(ctx, info, []syntax.NSID{"chat.bsky.convo.getConvo", "com.atproto.moderation.createReport"}, func(ctx context.Context, transport *Transport) error {
		if _, err := service.accountInSession(ctx, info); err != nil {
			return err
		}
		conversation, err := service.supportedConversation(ctx, transport, info.DID, conversationID)
		if err != nil {
			return err
		}
		peer, _ := directPeer(info.DID, conversation)
		body := struct {
			ReasonType string                       `json:"reasonType"`
			Reason     *string                      `json:"reason,omitempty"`
			Subject    *upstream.ConvoDefs_ConvoRef `json:"subject"`
		}{reasonType, reason, &upstream.ConvoDefs_ConvoRef{
			LexiconTypeID: "chat.bsky.convo.defs#convoRef",
			ConvoId:       conversation.Id, Did: peer.String(),
		}}
		receipt, err = service.operations.Execute(ctx, info.DID, id, "report", body, func(ctx context.Context) (OperationResult, error) {
			var response struct {
				ID int64 `json:"id"`
			}
			if err := transport.Procedure(ctx, "com.atproto.moderation.createReport", body, &response); err != nil {
				return OperationResult{}, err
			}
			if response.ID <= 0 {
				return OperationResult{}, ErrProviderResponse
			}
			return OperationResult{ID: strconv.FormatInt(response.ID, 10)}, nil
		})
		return err
	})
	return receipt, err
}
