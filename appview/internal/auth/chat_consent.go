package auth

import (
	"context"
	"crypto/sha256"
	"net/url"
	"strings"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/chatdb"
	"social.craftsky/appview/internal/ownerlifecycle"
)

// StartChatAuthorization is authenticated, same-owner permission recovery. The bearer
// is hashed immediately and never persisted in an authorization request.
func (service *OAuthFlowService) StartChatAuthorization(ctx context.Context, info AuthInfo, bearer string, mode HandoffMode, loopback, device string, push *bool) (string, error) {
	ctx, cancel := oauthOperationContext(ctx, service.startOperationTimeout)
	defer cancel()
	if info.DID == "" || info.SessionID == "" || bearer == "" || device == "" ||
		!validHandoffDestination(mode, loopback) {
		return "", ErrOAuthFlowInvalid
	}
	hash := sha256.Sum256([]byte(bearer))
	var redirect string
	err := service.owners.WithExistingAuth(ctx, info.DID, func(ctx context.Context, authority ownerlifecycle.Lifecycle) error {
		if authority.State != ownerlifecycle.StateActive {
			return ErrOAuthFlowInvalid
		}
		metadata := AuthRequestMetadata{Purpose: ChatOAuthPurpose, Owner: info.DID, OwnerGeneration: authority.Generation,
			AuthEpoch: authority.AuthEpoch, HandoffMode: mode, LoopbackURI: loopback, DeviceID: device,
			ChatParentSessionID: info.SessionID, ChatChildTokenHash: hash[:], ChatPushEnabled: push}
		scopes := consumerSignInScopes(service.app.Config.Scopes)
		if err := service.owners.WithAuthTransaction(ctx, func(tx pgx.Tx) error {
			if _, err := tx.Exec(ctx, `INSERT INTO chat_accounts(owner_did) VALUES($1) ON CONFLICT DO NOTHING`, info.DID); err != nil {
				return err
			}
			if err := tx.QueryRow(ctx, `SELECT generation FROM chat_accounts WHERE owner_did=$1`, info.DID).Scan(&metadata.ChatGeneration); err != nil {
				return err
			}
			if err := validateChatConsentTx(ctx, tx, metadata); err != nil {
				return err
			}
			granted, err := consentSourceScopesTx(ctx, tx, metadata, metadata.ChatParentSessionID, metadata.ChatChildTokenHash)
			if err == nil && HasEffectiveScopes(granted, []string{BlueskyPostCreateScope}) {
				scopes = appendMissingScope(scopes, BlueskyPostCreateScope)
			}
			return err
		}); err != nil {
			return err
		}
		var err error
		redirect, _, err = service.startOptionalConsent(ctx, metadata, scopes)
		return err
	})
	return redirect, err
}

func (service *OAuthFlowService) startOptionalConsent(ctx context.Context, metadata AuthRequestMetadata, scopes []string) (redirect, state string, err error) {
	identity, err := service.app.Dir.LookupDID(ctx, metadata.Owner)
	if err != nil {
		return "", "", err
	}
	if identity == nil || identity.DID != metadata.Owner || identity.PDSEndpoint() == "" {
		return "", "", ErrOAuthFlowInvalid
	}
	issuer, err := service.app.Resolver.ResolveAuthServerURL(ctx, identity.PDSEndpoint())
	if err != nil {
		return "", "", err
	}
	server, err := service.app.Resolver.ResolveAuthServerMetadata(ctx, issuer)
	if err != nil {
		return "", "", err
	}
	request, err := service.app.SendAuthRequest(ctx, server, scopes, metadata.Owner.String())
	if err != nil {
		return "", "", err
	}
	request.AccountDID = &metadata.Owner
	metadata.ResourceServerOrigin = identity.PDSEndpoint()
	metadata.AuthorizationServerIssuer = server.Issuer
	if err := service.store.SaveAuthRequestInfo(context.WithValue(ctx, authRequestMetadataContextKey{}, metadata), *request); err != nil {
		return "", "", err
	}
	return strings.TrimSuffix(server.AuthorizationEndpoint, "?") + "?" + url.Values{"client_id": {service.app.Config.ClientID}, "request_uri": {request.RequestURI}}.Encode(), request.State, nil
}

// Reuse the existing owner fence and validate the exact initiating device lease.
func consentSourceScopesTx(ctx context.Context, tx pgx.Tx, metadata AuthRequestMetadata, parentID string, childHash []byte) ([]string, error) {
	var scopes []string
	err := tx.QueryRow(ctx, `SELECT ARRAY(SELECT jsonb_array_elements_text(COALESCE(NULLIF(parent.data->'scopes','null'::jsonb),'[]'::jsonb)))
		FROM craftsky_sessions child
		JOIN oauth_sessions parent ON parent.account_did=child.account_did AND parent.session_id=child.oauth_session_id
		JOIN owner_lifecycles owner ON owner.owner_did=child.account_did
		WHERE child.account_did=$1 AND child.oauth_session_id=$2 AND child.token_hash=$3 AND child.last_device_id=$4
		AND child.lifecycle_state='active' AND child.idle_expires_at>now() AND child.auth_epoch=$5
		AND parent.lifecycle_state='active' AND parent.absolute_expires_at>now()
		AND parent.owner_generation=$6 AND parent.auth_epoch=$5
		AND owner.state='active' AND owner.generation=$6 AND owner.auth_epoch=$5
		FOR UPDATE OF child`,
		metadata.Owner, parentID, childHash, metadata.DeviceID, metadata.AuthEpoch, metadata.OwnerGeneration).Scan(&scopes)
	if err == pgx.ErrNoRows {
		return nil, ErrOAuthFlowInvalid
	}
	return scopes, err
}

// Reuses the caller's exclusive owner fence and its transaction. There is no
// nested advisory lock or pool checkout on callback/confirmation paths.
func validateChatConsentTx(ctx context.Context, tx pgx.Tx, metadata AuthRequestMetadata) error {
	var valid bool
	err := tx.QueryRow(ctx, `SELECT EXISTS(
		SELECT 1 FROM chat_accounts chat
		JOIN craftsky_sessions child ON child.account_did=chat.owner_did
		JOIN oauth_sessions parent ON parent.account_did=child.account_did AND parent.session_id=child.oauth_session_id
		JOIN owner_lifecycles owner ON owner.owner_did=chat.owner_did
		WHERE chat.owner_did=$1 AND chat.generation=$2
		AND child.token_hash=$3 AND child.oauth_session_id=$4 AND child.last_device_id=$5
		AND child.lifecycle_state='active' AND child.idle_expires_at>now() AND child.auth_epoch=$6
		AND parent.lifecycle_state='active' AND parent.absolute_expires_at>now()
		AND parent.owner_generation=$7 AND parent.auth_epoch=$6
		AND owner.state='active' AND owner.generation=$7 AND owner.auth_epoch=$6
	)`, metadata.Owner, metadata.ChatGeneration, metadata.ChatChildTokenHash,
		metadata.ChatParentSessionID, metadata.DeviceID, metadata.AuthEpoch, metadata.OwnerGeneration).Scan(&valid)
	if err != nil {
		return err
	}
	if !valid {
		return ErrOAuthFlowInvalid
	}
	return nil
}

func confirmOptionalConsentTx(ctx context.Context, tx pgx.Tx, owner syntax.DID, state string) (bool, error) {
	var purpose OAuthPurpose
	if err := tx.QueryRow(ctx, `SELECT purpose FROM oauth_auth_requests WHERE state=$1 FOR UPDATE`, state).Scan(&purpose); err != nil {
		if err == pgx.ErrNoRows {
			return false, ErrHandoffInvalid
		}
		return false, err
	}
	if purpose == BlueskyCrossPostOAuthPurpose {
		return true, confirmBlueskyConsentTx(ctx, tx, owner, state)
	}
	if purpose != ChatOAuthPurpose {
		if purpose != LoginOAuthPurpose && purpose != RegistrationOAuthPurpose {
			return false, ErrHandoffInvalid
		}
		return false, nil
	}
	var metadata AuthRequestMetadata
	err := tx.QueryRow(ctx, `SELECT purpose,owner_generation,auth_epoch,device_id,
		chat_parent_session_id,chat_child_token_hash,chat_generation,chat_push_enabled
		FROM oauth_auth_requests WHERE state=$1 AND purpose='chat'`, state).Scan(
		&metadata.Purpose, &metadata.OwnerGeneration, &metadata.AuthEpoch, &metadata.DeviceID,
		&metadata.ChatParentSessionID, &metadata.ChatChildTokenHash, &metadata.ChatGeneration, &metadata.ChatPushEnabled)
	if err == pgx.ErrNoRows {
		return false, ErrHandoffInvalid
	}
	if err != nil {
		return false, err
	}
	metadata.Owner = owner
	if err := validateChatConsentTx(ctx, tx, metadata); err != nil {
		return true, err
	}
	// Permission recovery never changes the owner's enablement or push choice.
	// Only an already-enabled connection resumes from its retained sync progress.
	var enabled bool
	if err := tx.QueryRow(ctx, `SELECT enabled FROM chat_accounts WHERE owner_did=$1`, owner).Scan(&enabled); err != nil {
		return true, err
	}
	if enabled {
		return true, chatdb.New(tx).ResumeChatSync(ctx, owner.String())
	}
	return true, nil
}
