package chat

import (
	"context"
	"time"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/auth"
)

type UnreadCounts struct {
	Accepted int64 `json:"accepted"`
	Requests int64 `json:"requests"`
}

func (service *Service) UnreadCounts(ctx context.Context, info auth.AuthInfo) (UnreadCounts, error) {
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	var result UnreadCounts
	err := service.withRPC(ctx, info, []syntax.NSID{"chat.bsky.convo.listConvos", "chat.bsky.convo.listConvoRequests"}, func(ctx context.Context, transport *Transport) error {
		var err error
		result.Accepted, err = service.countConversations(ctx, transport, info.DID, "accepted")
		if err != nil {
			return err
		}
		result.Requests, err = service.countConversations(ctx, transport, info.DID, "request")
		return err
	})
	if err != nil {
		return UnreadCounts{}, err
	}
	return result, err
}

// Counts belong to the filtered CraftSky inbox, not the shared global inbox.
// Never return a partial traversal as a complete total. Both work and totals
// are bounded; the existing client retains previous counts on failure.
func (service *Service) countConversations(ctx context.Context, transport *Transport, owner syntax.DID, bucket string) (int64, error) {
	var count int64
	cursor := ""
	seenCursors, seenIDs := map[string]bool{}, map[string]bool{}
	for range 20 {
		seenCursors[cursor] = true
		var views []*upstream.ConvoDefs_ConvoView
		var next string
		var err error
		if bucket == "accepted" {
			views, next, err = unreadDirectPage(ctx, transport, bucket, cursor)
		} else {
			// The request badge counts pending requests even after they are read.
			views, next, err = syncListPage(ctx, transport, bucket, cursor)
		}
		if err != nil {
			return 0, err
		}
		views, err = service.profileConversations(ctx, owner, views)
		if err != nil {
			return 0, err
		}
		for _, view := range views {
			if *view.Status != bucket || seenIDs[view.Id] {
				continue
			}
			seenIDs[view.Id] = true
			if view.UnreadCount < 0 {
				return 0, ErrProviderResponse
			}
			if bucket == "accepted" {
				if view.UnreadCount == 0 || view.Muted || inactiveUnreadMember(view) {
					continue
				}
				peer, _ := directPeer(owner, view)
				blocked, err := service.blocked(ctx, owner, peer)
				if err != nil {
					return 0, err
				}
				if blocked {
					continue
				}
			}
			count++
			if count == 100 {
				return count, nil
			}
		}
		if next == "" {
			return count, nil
		}
		if seenCursors[next] {
			return 0, ErrProviderResponse
		}
		cursor = next
	}
	return 0, ErrOperationUnavailable
}

func inactiveUnreadMember(view *upstream.ConvoDefs_ConvoView) bool {
	for _, member := range view.Members {
		if member.ChatDisabled != nil && *member.ChatDisabled {
			return true
		}
		if viewer := member.Viewer; viewer != nil && ((viewer.BlockedBy != nil && *viewer.BlockedBy) || viewer.Blocking != nil || viewer.BlockingByList != nil) {
			return true
		}
	}
	return false
}

func (service *Service) UpdateRead(ctx context.Context, info auth.AuthInfo, id ConversationID, message MessageID) (Conversation, error) {
	var result Conversation
	if !validOpaqueID(string(id)) || (message != "" && !validOpaqueID(string(message))) {
		return result, ErrInvalidIdentifier
	}
	err := service.withRPC(ctx, info, []syntax.NSID{"chat.bsky.convo.getConvo", "chat.bsky.convo.updateRead"}, func(ctx context.Context, transport *Transport) error {
		if _, err := service.supportedConversation(ctx, transport, info.DID, id); err != nil {
			return err
		}
		var err error
		result, err = updateRead(ctx, transport, info.DID, id, message)
		return err
	})
	return result, err
}

func updateRead(ctx context.Context, transport *Transport, owner syntax.DID, id ConversationID, message MessageID) (Conversation, error) {
	input := upstream.ConvoUpdateRead_Input{ConvoId: string(id)}
	if message != "" {
		watermark := string(message)
		input.MessageId = &watermark
	}
	var response upstream.ConvoUpdateRead_Output
	if err := transport.Procedure(ctx, "chat.bsky.convo.updateRead", input, &response); err != nil {
		return Conversation{}, err
	}
	if response.Convo == nil || response.Convo.Id != string(id) {
		return Conversation{}, ErrProviderResponse
	}
	return conversationFromView(owner, response.Convo)
}

type ReadResult struct {
	Marked int `json:"marked"`
}

type PartialReadError struct {
	Marked int
	Cause  error
}

func (*PartialReadError) Error() string     { return "only some conversations were marked as read" }
func (err *PartialReadError) Unwrap() error { return err.Cause }

// MarkAllRead uses only direct conversations visible in CraftSky. The
// provider's bulk procedure also marks groups and cannot be scoped to direct.
func (service *Service) MarkAllRead(ctx context.Context, info auth.AuthInfo, bucket string) (ReadResult, error) {
	if bucket != "accepted" && bucket != "request" {
		return ReadResult{}, ErrInvalidIdentifier
	}
	ctx, cancel := context.WithTimeout(ctx, 25*time.Second)
	defer cancel()
	var result ReadResult
	err := service.withRPC(ctx, info, []syntax.NSID{"chat.bsky.convo.listConvos", "chat.bsky.convo.updateRead"}, func(ctx context.Context, transport *Transport) error {
		// Finish listing before changing read state, which can move conversations
		// out of the provider's unread pagination.
		ids, err := service.unreadConversationIDs(ctx, transport, info.DID, bucket)
		if err != nil {
			return err
		}
		for _, id := range ids {
			if _, err := updateRead(ctx, transport, info.DID, id, ""); err != nil {
				if invalidConversation(err) {
					continue
				}
				return err
			}
			result.Marked++
		}
		return nil
	})
	if err != nil && result.Marked > 0 {
		err = &PartialReadError{Marked: result.Marked, Cause: err}
	}
	return result, err
}

func (service *Service) unreadConversationIDs(ctx context.Context, transport *Transport, owner syntax.DID, bucket string) ([]ConversationID, error) {
	var ids []ConversationID
	cursor := ""
	seenIDs, seenCursors := map[string]bool{}, map[string]bool{}
	for ctx.Err() == nil {
		seenCursors[cursor] = true
		views, next, err := unreadDirectPage(ctx, transport, bucket, cursor)
		if err != nil {
			return nil, err
		}
		views, err = service.profileConversations(ctx, owner, views)
		if err != nil {
			return nil, err
		}
		for _, view := range views {
			if *view.Status == bucket && view.UnreadCount > 0 && !seenIDs[view.Id] {
				seenIDs[view.Id] = true
				ids = append(ids, ConversationID(view.Id))
			}
		}
		if next == "" {
			return ids, nil
		}
		if seenCursors[next] {
			return nil, ErrProviderResponse
		}
		cursor = next
	}
	return nil, ctx.Err()
}

func unreadDirectPage(ctx context.Context, transport *Transport, bucket, cursor string) ([]*upstream.ConvoDefs_ConvoView, string, error) {
	params := map[string]any{"limit": int64(100), "kind": "direct", "status": bucket, "readState": "unread"}
	if cursor != "" {
		params["cursor"] = cursor
	}
	var page upstream.ConvoListConvos_Output
	if err := transport.Query(ctx, "chat.bsky.convo.listConvos", params, &page); err != nil {
		return nil, "", err
	}
	if page.Convos == nil || len(page.Convos) > 100 {
		return nil, "", ErrProviderResponse
	}
	if page.Cursor == nil {
		return page.Convos, "", nil
	}
	if len(*page.Cursor) > 8192 {
		return nil, "", ErrProviderResponse
	}
	return page.Convos, *page.Cursor, nil
}
