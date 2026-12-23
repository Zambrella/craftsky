package auth

import (
	"context"
	"crypto/sha256"
	"crypto/subtle"
	"errors"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
)

var (
	ErrDeletionReauthenticationRequired = errors.New("deletion reauthentication required")
	ErrDeletionReauthReplayed           = errors.New("deletion reauthentication replayed")
	ErrDeletionConfirmationDIDMismatch  = errors.New("deletion confirmation DID mismatch")
)

type OAuthPurpose string

const (
	LoginOAuthPurpose            OAuthPurpose = "login"
	AccountDeletionOAuthPurpose  OAuthPurpose = "accountDeletion"
	RegistrationOAuthPurpose     OAuthPurpose = "registration"
	ChatOAuthPurpose             OAuthPurpose = "chat"
	BlueskyCrossPostOAuthPurpose OAuthPurpose = "blueskyCrossPost"
)

type HandoffMode string

const (
	HandoffNative       HandoffMode = "native_session"
	HandoffVerifiedLink HandoffMode = "verified_link"
	HandoffLoopback     HandoffMode = "loopback"
	HandoffDevScheme    HandoffMode = "dev_scheme"
	HandoffBrowser      HandoffMode = "browser"
)

type AuthRequestState string

const (
	AuthRequestReady             AuthRequestState = "ready"
	AuthRequestExchangeStarted   AuthRequestState = "exchange_started"
	AuthRequestExchangeFailed    AuthRequestState = "exchange_failed"
	AuthRequestExchangeAmbiguous AuthRequestState = "exchange_ambiguous"
	AuthRequestCleanupPending    AuthRequestState = "cleanup_pending"
	AuthRequestConsumed          AuthRequestState = "consumed"
	AuthRequestRevoked           AuthRequestState = "revoked"
)

type AuthRequestMetadata struct {
	MobileAttempt              string
	Purpose                    OAuthPurpose
	Owner                      syntax.DID
	OwnerGeneration            int64
	AuthEpoch                  int64
	JobID                      uuid.UUID
	HandoffMode                HandoffMode
	LoopbackURI                string
	DeviceID                   string
	RequestState               AuthRequestState
	ExchangeAttemptID          uuid.UUID
	ResourceServerOrigin       string
	AuthorizationServerIssuer  string
	RegistrationProviderOrigin string
	RegistrationIssuer         string
	ExpiresAt                  time.Time
	ChatParentSessionID        string
	ChatChildTokenHash         []byte
	ChatGeneration             int64
	ChatPushEnabled            *bool
	BlueskyParentSessionID     string
	BlueskyChildTokenHash      []byte
}

type authRequestMetadataContextKey struct{}

func WithAccountDeletionAuthRequest(
	ctx context.Context,
	owner syntax.DID,
	jobID uuid.UUID,
) context.Context {
	// Retained only as a compile-time migration aid for callers which have not
	// yet supplied lifecycle authority. SaveAuthRequestInfo rejects this
	// incomplete metadata; production wiring must call the authority-bearing
	// variant below.
	return context.WithValue(ctx, authRequestMetadataContextKey{}, AuthRequestMetadata{
		Purpose: AccountDeletionOAuthPurpose,
		Owner:   owner,
		JobID:   jobID,
	})
}

func WithLoginAuthRequest(
	ctx context.Context,
	owner syntax.DID,
	ownerGeneration int64,
	authEpoch int64,
	resourceServerOrigin string,
	authorizationServerIssuer string,
	mode HandoffMode,
	deviceID string,
	loopbackURI string,
) context.Context {
	return context.WithValue(ctx, authRequestMetadataContextKey{}, AuthRequestMetadata{
		Purpose:                   LoginOAuthPurpose,
		Owner:                     owner,
		OwnerGeneration:           ownerGeneration,
		AuthEpoch:                 authEpoch,
		ResourceServerOrigin:      resourceServerOrigin,
		AuthorizationServerIssuer: authorizationServerIssuer,
		HandoffMode:               mode,
		LoopbackURI:               loopbackURI,
		DeviceID:                  deviceID,
	})
}

func WithAccountDeletionAuthRequestAuthority(
	ctx context.Context,
	owner syntax.DID,
	ownerGeneration int64,
	authEpoch int64,
	resourceServerOrigin string,
	authorizationServerIssuer string,
	jobID uuid.UUID,
	deviceID string,
) context.Context {
	return context.WithValue(ctx, authRequestMetadataContextKey{}, AuthRequestMetadata{
		Purpose:                   AccountDeletionOAuthPurpose,
		Owner:                     owner,
		OwnerGeneration:           ownerGeneration,
		AuthEpoch:                 authEpoch,
		ResourceServerOrigin:      resourceServerOrigin,
		AuthorizationServerIssuer: authorizationServerIssuer,
		JobID:                     jobID,
		HandoffMode:               HandoffVerifiedLink,
		DeviceID:                  deviceID,
	})
}

func WithRegistrationAuthRequest(
	ctx context.Context,
	providerOrigin string,
	issuer string,
	mode HandoffMode,
	deviceID string,
	loopbackURI string,
) context.Context {
	return context.WithValue(ctx, authRequestMetadataContextKey{}, AuthRequestMetadata{
		Purpose:                    RegistrationOAuthPurpose,
		RegistrationProviderOrigin: providerOrigin,
		RegistrationIssuer:         issuer,
		HandoffMode:                mode,
		LoopbackURI:                loopbackURI,
		DeviceID:                   deviceID,
	})
}

func AuthRequestMetadataFromContext(ctx context.Context) (AuthRequestMetadata, bool) {
	metadata, ok := ctx.Value(authRequestMetadataContextKey{}).(AuthRequestMetadata)
	return metadata, ok
}

func (metadata AuthRequestMetadata) valid() bool {
	if strings.TrimSpace(metadata.DeviceID) == "" {
		return false
	}
	if metadata.HandoffMode != HandoffNative && metadata.HandoffMode != HandoffVerifiedLink && metadata.HandoffMode != HandoffLoopback && metadata.HandoffMode != HandoffDevScheme && metadata.HandoffMode != HandoffBrowser {
		return false
	}
	if metadata.Purpose != AccountDeletionOAuthPurpose && !validHandoffDestination(metadata.HandoffMode, metadata.LoopbackURI) {
		return false
	}
	switch metadata.Purpose {
	case LoginOAuthPurpose, ChatOAuthPurpose, BlueskyCrossPostOAuthPurpose:
		if metadata.Purpose == ChatOAuthPurpose && (metadata.ChatParentSessionID == "" || len(metadata.ChatChildTokenHash) != 32 || metadata.ChatGeneration <= 0) {
			return false
		}
		if metadata.Purpose == BlueskyCrossPostOAuthPurpose && (metadata.BlueskyParentSessionID == "" || len(metadata.BlueskyChildTokenHash) != 32) {
			return false
		}
		return metadata.JobID == uuid.Nil && metadata.hasOwnerAuthority() &&
			strings.TrimSpace(metadata.ResourceServerOrigin) != "" &&
			strings.TrimSpace(metadata.AuthorizationServerIssuer) != "" &&
			metadata.RegistrationProviderOrigin == "" && metadata.RegistrationIssuer == ""
	case AccountDeletionOAuthPurpose:
		return metadata.JobID != uuid.Nil && (((metadata.HandoffMode == HandoffVerifiedLink || metadata.HandoffMode == HandoffNative) && metadata.LoopbackURI == "") || (metadata.HandoffMode == HandoffBrowser && validStoredBrowserCompletion(metadata.LoopbackURI, BrowserDeletionCompletionPath))) &&
			metadata.hasOwnerAuthority() &&
			strings.TrimSpace(metadata.ResourceServerOrigin) != "" &&
			strings.TrimSpace(metadata.AuthorizationServerIssuer) != "" &&
			metadata.RegistrationProviderOrigin == "" &&
			metadata.RegistrationIssuer == ""
	case RegistrationOAuthPurpose:
		return metadata.JobID == uuid.Nil && metadata.Owner == "" &&
			metadata.OwnerGeneration == 0 && metadata.AuthEpoch == 0 &&
			strings.TrimSpace(metadata.RegistrationProviderOrigin) != "" &&
			strings.TrimSpace(metadata.RegistrationIssuer) != ""
	default:
		return false
	}
}

func (metadata AuthRequestMetadata) hasOwnerAuthority() bool {
	return metadata.Owner != "" && metadata.OwnerGeneration > 0 && metadata.AuthEpoch > 0
}

type AccountDeletionAuthRequest struct {
	Purpose OAuthPurpose
	JobID   string
	Owner   syntax.DID
}

type AccountDeletionOAuthResult struct {
	JobID string
	Proof string
}

type AccountDeletionPendingLogin struct {
}

type AccountDeletionPendingLoginPolicy interface {
	PendingLogin(context.Context, syntax.DID, string, string) (AccountDeletionPendingLogin, bool, error)
	Reject(context.Context, syntax.DID, string) error
}

// AccountDeletionOAuthCallbacks is consulted before ProcessCallback consumes
// the single-use auth request. Implementations persist purpose/owner/job
// metadata atomically with that request and complete only deletion-purpose
// callbacks here.
type AccountDeletionOAuthCallbacks interface {
	RequestForState(ctx context.Context, state string) (AccountDeletionAuthRequest, bool, error)
	Complete(ctx context.Context, request AccountDeletionAuthRequest, did syntax.DID, sessionID string) (AccountDeletionOAuthResult, error)
	Reject(ctx context.Context, did syntax.DID, sessionID string) error
}

// AccountDeletionOAuthAttemptCallbacks is the fenced callback contract. The
// implementation must bind the exact pending parent through
// PostgresAuthStore.BindDeletionCredential before returning proof material.
type AccountDeletionOAuthAttemptCallbacks interface {
	CompleteAttempt(
		context.Context,
		AccountDeletionAuthRequest,
		CallbackAttempt,
	) (AccountDeletionOAuthResult, error)
}

type AccountDeletionReauthIntent struct {
	JobID       string
	Owner       syntax.DID
	ExpectedDID syntax.DID
	IssuedAt    time.Time
	ExpiresAt   time.Time
	Canceled    bool
}

type AccountDeletionReauthCompletion struct {
	JobID          string
	Owner          syntax.DID
	OAuthSessionID string
	ProofHash      [sha256.Size]byte
	CompletedAt    time.Time
	ExpiresAt      time.Time
	Consumed       bool
}

func CompleteAccountDeletionReauth(
	intent AccountDeletionReauthIntent,
	callbackDID syntax.DID,
	oauthSessionID string,
	proof string,
	now time.Time,
) (AccountDeletionReauthCompletion, error) {
	if intent.Canceled || intent.JobID == "" || intent.Owner == "" || callbackDID != intent.Owner ||
		oauthSessionID == "" || proof == "" || now.Before(intent.IssuedAt) || !now.Before(intent.ExpiresAt) {
		return AccountDeletionReauthCompletion{}, ErrDeletionReauthenticationRequired
	}
	return AccountDeletionReauthCompletion{
		JobID:          intent.JobID,
		Owner:          intent.Owner,
		OAuthSessionID: oauthSessionID,
		ProofHash:      sha256.Sum256([]byte(proof)),
		CompletedAt:    now,
		ExpiresAt:      intent.ExpiresAt,
	}, nil
}

func ConsumeAccountDeletionReauth(
	intent AccountDeletionReauthIntent,
	completion *AccountDeletionReauthCompletion,
	proof string,
	confirmationDID string,
	now time.Time,
) (string, error) {
	if completion == nil || intent.Canceled || completion.JobID != intent.JobID || completion.Owner != intent.Owner ||
		completion.OAuthSessionID == "" || now.Before(completion.CompletedAt) || !now.Before(intent.ExpiresAt) || !now.Before(completion.ExpiresAt) {
		return "", ErrDeletionReauthenticationRequired
	}
	if completion.Consumed {
		return "", ErrDeletionReauthReplayed
	}
	if confirmationDID != intent.ExpectedDID.String() {
		return "", ErrDeletionConfirmationDIDMismatch
	}
	want := sha256.Sum256([]byte(proof))
	if subtle.ConstantTimeCompare(completion.ProofHash[:], want[:]) != 1 {
		return "", ErrDeletionReauthenticationRequired
	}
	completion.Consumed = true
	return completion.OAuthSessionID, nil
}
