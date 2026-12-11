package chat

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"strconv"
	"strings"
	"time"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/chatdb"
)

// Retention recognizes the sha256 prefix and keeps only the opaque dedupe key.
const reactionKeyPrefix = "sha256:reaction-hmac-v1:"

func reactionFingerprint(key []byte, owner syntax.DID, conversation ConversationID, message MessageID, sender syntax.DID, createdAt, value string) []byte {
	// Reactions have a small value space. A keyed hash prevents the stored
	// dedupe key from being used to recover a reaction's value by guessing.
	encoded, _ := json.Marshal([]string{"craftsky-chat-reaction-notification-v1", owner.String(), string(conversation), string(message), sender.String(), createdAt, value})
	mac := hmac.New(sha256.New, key)
	_, _ = mac.Write(encoded)
	return mac.Sum(nil)
}

func (ledger *OperationLedger) reactionNotificationKey(owner syntax.DID, event logEvent) string {
	digest := reactionFingerprint(ledger.keys[ledger.current], owner, event.ConversationID, event.MessageID, event.SenderDID, event.ReactionAt, event.reactionValue)
	return reactionKeyPrefix + strconv.Itoa(ledger.current) + ":" + hex.EncodeToString(digest)
}

func (service *Service) recheckReaction(ctx context.Context, transport *Transport, owner, peer syntax.DID, conversation ConversationID, metadata chatdb.ChatDeliveryMetadataRow) error {
	encoded, ok := strings.CutPrefix(metadata.LogicalKey, reactionKeyPrefix)
	if !ok || service.operations == nil {
		return errDeliverySuppressed
	}
	versionText, digestText, _ := strings.Cut(encoded, ":")
	version, _ := strconv.Atoi(versionText)
	key := service.operations.keys[version]
	digest, err := hex.DecodeString(digestText)
	if len(key) == 0 || err != nil || len(digest) != sha256.Size {
		return errDeliverySuppressed
	}
	messageID, err := ParseMessageID(metadata.MessageID)
	if err != nil {
		return errDeliverySuppressed
	}
	var hint string
	if err := service.store.owners.WithAuthTransaction(ctx, func(tx pgx.Tx) error {
		var err error
		hint, err = chatdb.New(tx).FindChatMessagePage(ctx, chatdb.FindChatMessagePageParams{
			OwnerDid: owner.String(), Scope: "history:" + string(conversation), Generation: metadata.MessagingGeneration, Column4: string(messageID),
		})
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		return err
	}); err != nil {
		return err
	}
	var message *upstream.ConvoDefs_MessageView
	if hint != "" {
		message, err = findCurrentMessage(ctx, transport, conversation, messageID, hint, 1)
		if err != nil && err != ErrInaccessibleConversation && !errors.Is(err, errMessageLookupIncomplete) && !invalidProviderCursor(err) {
			return err
		}
	}
	if message == nil {
		message, err = findCurrentMessage(ctx, transport, conversation, messageID, "", 0)
	}
	if err != nil {
		return err
	}
	if message.Sender == nil || message.Sender.Did != owner.String() {
		return errDeliverySuppressed
	}
	for _, reaction := range message.Reactions {
		if reaction == nil || reaction.Sender == nil || reaction.Sender.Did != peer.String() || ValidateReactionValue(reaction.Value) != nil {
			continue
		}
		at, err := time.Parse(time.RFC3339Nano, reaction.CreatedAt)
		if err != nil {
			continue
		}
		if hmac.Equal(digest, reactionFingerprint(key, owner, conversation, messageID, peer, at.UTC().Format(time.RFC3339Nano), reaction.Value)) {
			return nil
		}
	}
	return errDeliverySuppressed
}
