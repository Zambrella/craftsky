package auth

import (
	"context"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/url"
	"slices"
	"strings"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/ownerlifecycle"
)

const (
	blueskyConsentDenied      = "bluesky_consent_denied"
	blueskyConsentUnavailable = "bluesky_consent_unavailable"
)

type blueskyConsentFailure struct {
	metadata  AuthRequestMetadata
	code      string
	cause     error
	attemptID string
}

func (failure *blueskyConsentFailure) Error() string { return failure.code }
func (failure *blueskyConsentFailure) Unwrap() error { return failure.cause }

func validBlueskyFailureCode(code string) bool {
	return code == blueskyConsentDenied || code == blueskyConsentUnavailable
}

func newBlueskyConsentFailure(metadata AuthRequestMetadata, state, providerError string, cause error) *blueskyConsentFailure {
	code := blueskyConsentUnavailable
	if providerError == "access_denied" {
		code = blueskyConsentDenied
	}
	return &blueskyConsentFailure{metadata: metadata, code: code, cause: cause, attemptID: blueskyConsentAttemptID(state)}
}

// The app correlates consent with its local draft checkpoint without carrying
// the OAuth callback state in application data or in a native callback URL.
func blueskyConsentAttemptID(state string) string {
	digest := sha256.Sum256([]byte(state))
	return base64.RawURLEncoding.EncodeToString(digest[:])
}

func validBlueskyCallbackParameters(params url.Values, storedIssuer string) bool {
	for _, field := range []string{"iss", "code", "error"} {
		if len(params[field]) > 1 || (len(params[field]) == 1 && params.Get(field) == "") {
			return false
		}
	}
	issuer := params.Get("iss")
	if params.Get("error") != "" {
		return params.Get("code") == "" && (issuer == "" || issuer == storedIssuer)
	}
	return issuer == storedIssuer && params.Get("code") != ""
}

func optionalConsentRequiredScopes(purpose OAuthPurpose, base, requested []string) []string {
	if purpose == ChatOAuthPurpose {
		scopes := consumerSignInScopes(base)
		if HasEffectiveScopes(requested, []string{BlueskyPostCreateScope}) {
			scopes = appendMissingScope(scopes, BlueskyPostCreateScope)
		}
		return scopes
	}
	scopes := appendMissingScope(slices.Clone(base), BlueskyPostCreateScope)
	for _, scope := range requested {
		scopes = appendMissingScope(scopes, scope)
	}
	return scopes
}

func blueskyConsentScopes(base, granted []string) []string {
	scopes := appendMissingScope(slices.Clone(base), BlueskyPostCreateScope)
	for _, scope := range OptionalChatScopes() {
		if HasEffectiveScopes(granted, []string{scope}) {
			scopes = appendMissingScope(scopes, scope)
		}
	}
	return scopes
}

// StartBlueskyAuthorization binds optional create consent to an authenticated
// child lease and preserves the initiating session's effective chat permissions.
func (service *OAuthFlowService) StartBlueskyAuthorization(ctx context.Context, info AuthInfo, mode HandoffMode, target, device string) (BlueskyAuthorization, error) {
	ctx, cancel := oauthOperationContext(ctx, service.startOperationTimeout)
	defer cancel()
	if info.DID == "" || info.SessionID == "" || device == "" || !validHandoffDestination(mode, target) {
		return BlueskyAuthorization{}, ErrOAuthFlowInvalid
	}
	var authorization BlueskyAuthorization
	err := service.owners.WithExistingAuth(ctx, info.DID, func(authCtx context.Context, authority ownerlifecycle.Lifecycle) error {
		if authority.State != ownerlifecycle.StateActive {
			return ErrOAuthFlowInvalid
		}
		metadata := AuthRequestMetadata{
			Purpose: BlueskyCrossPostOAuthPurpose, Owner: info.DID, OwnerGeneration: authority.Generation,
			AuthEpoch: authority.AuthEpoch, HandoffMode: mode, LoopbackURI: target, DeviceID: device,
			BlueskyParentSessionID: info.SessionID, BlueskyChildTokenHash: info.ChildTokenHash[:],
		}
		var granted []string
		if err := service.owners.WithAuthTransaction(authCtx, func(tx pgx.Tx) error {
			var err error
			granted, err = consentSourceScopesTx(authCtx, tx, metadata, metadata.BlueskyParentSessionID, metadata.BlueskyChildTokenHash)
			return err
		}); err != nil {
			return err
		}
		redirect, state, err := service.startOptionalConsent(authCtx, metadata, blueskyConsentScopes(service.app.Config.Scopes, granted))
		if err != nil {
			return err
		}
		authorization = BlueskyAuthorization{AuthURL: redirect, AttemptID: blueskyConsentAttemptID(state)}
		return nil
	})
	return authorization, err
}

func validateBlueskyConsentTx(ctx context.Context, tx pgx.Tx, metadata AuthRequestMetadata) error {
	_, err := consentSourceScopesTx(ctx, tx, metadata, metadata.BlueskyParentSessionID, metadata.BlueskyChildTokenHash)
	return err
}

func validateOptionalConsentTx(ctx context.Context, tx pgx.Tx, metadata AuthRequestMetadata) error {
	switch metadata.Purpose {
	case ChatOAuthPurpose:
		return validateChatConsentTx(ctx, tx, metadata)
	case BlueskyCrossPostOAuthPurpose:
		return validateBlueskyConsentTx(ctx, tx, metadata)
	default:
		return ErrOAuthFlowInvalid
	}
}

func confirmBlueskyConsentTx(ctx context.Context, tx pgx.Tx, owner syntax.DID, state string) error {
	var metadata AuthRequestMetadata
	metadata.Owner = owner
	var requested []byte
	var granted []string
	err := tx.QueryRow(ctx, `SELECT req.owner_generation,req.auth_epoch,req.device_id,
		req.bluesky_parent_session_id,req.bluesky_child_token_hash,req.data,
		ARRAY(SELECT jsonb_array_elements_text(COALESCE(NULLIF(parent.data->'scopes','null'::jsonb),'[]'::jsonb)))
		FROM oauth_auth_requests req
		JOIN oauth_sessions parent ON parent.account_did=req.owner_did AND parent.session_id=req.state
		WHERE req.state=$1 AND req.owner_did=$2 AND req.purpose='blueskyCrossPost' AND req.request_state='consumed'`, state, owner).Scan(
		&metadata.OwnerGeneration, &metadata.AuthEpoch, &metadata.DeviceID,
		&metadata.BlueskyParentSessionID, &metadata.BlueskyChildTokenHash, &requested, &granted)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrHandoffInvalid
	}
	if err != nil {
		return err
	}
	var request oauth.AuthRequestData
	if err := json.Unmarshal(requested, &request); err != nil {
		return err
	}
	if !HasEffectiveScopes(request.Scopes, []string{BlueskyPostCreateScope}) ||
		!validRegistrationTokenScopes(strings.Join(granted, " "), request.Scopes) {
		return ErrHandoffInvalid
	}
	return validateBlueskyConsentTx(ctx, tx, metadata)
}
