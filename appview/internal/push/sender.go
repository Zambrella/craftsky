package push

import (
	"context"
	"errors"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/notifications"
)

type ResultClass string

const (
	ResultSuccess          ResultClass = "success"
	ResultRetryable        ResultClass = "retryable"
	ResultInvalidToken     ResultClass = "invalidToken"
	ResultPermanentFailure ResultClass = "permanentFailure"
)

type ProviderResult struct {
	Class      ResultClass
	RetryAfter time.Duration
}

type DeliverySemantics string

const (
	// DeliveryUniqueEvent means every logical event remains independently
	// meaningful. It must not be projected into provider collapse metadata.
	DeliveryUniqueEvent DeliverySemantics = "unique_event"
)

var ErrPushPayloadInvalid = errors.New("push provider payload is invalid")

type ContentRole string

const (
	ContentRolePost    ContentRole = "post"
	ContentRoleComment ContentRole = "comment"
	ContentRoleReply   ContentRole = "reply"
)

type RoutingFacts struct {
	ActorDID       syntax.DID
	SourceURI      syntax.ATURI
	SubjectURI     syntax.ATURI
	RootURI        syntax.ATURI
	TargetRole     ContentRole
	NotificationID string
	CaseReference  string
}
type SendRequest struct {
	Chat                  *ChatRouting
	Token                 string
	Category              notifications.Category
	AccountSubscriptionID string
	RoutingFacts          RoutingFacts
	Preview               *notifications.Preview
	ActorDisplayName      string
	Platform              string
	Semantics             DeliverySemantics
	TTL                   time.Duration
}

// Chat routing is separate from social notification categories and targets.
// The random reference is resolved by the authenticated owner inside AppView.
type ChatRouting struct {
	OpenReference        string
	AcceptedConversation bool
	Reaction             bool
}

func (ChatRouting) String() string   { return "ChatRouting([REDACTED])" }
func (ChatRouting) GoString() string { return "ChatRouting([REDACTED])" }

type Sender interface {
	Send(context.Context, SendRequest) (ProviderResult, error)
}
