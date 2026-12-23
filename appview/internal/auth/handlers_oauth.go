package auth

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/ctxkeys"
)

// HTTPHandlers bundles the OAuth-related HTTP handlers. Construct via
// NewHTTPHandlers; wire the resulting methods into routes.AddRoutes.
type HTTPHandlers struct {
	ObserveCompletion         func(context.Context, string)
	OAuth                     *oauth.ClientApp
	OAuthFlow                 OAuthFlowCoordinator
	ClientMetadata            oauth.ClientMetadata
	PublicJWKS                oauth.JWKS
	CraftskySessions          *CraftskySessionStore
	Handoffs                  HandoffCoordinator
	SessionLifecycle          *SessionLifecycleService
	NewPendingPDSClient       PendingOnboardingPDSClientFactory
	OnboardingProfile         OnboardingProfileWriter
	BlueskyProfileProjector   BlueskyProfileProjector
	CraftskyProfileProjector  CraftskyProfileProjector
	LoginCompleteURL          string
	WebAppOrigin              string
	DeletionCompleteURL       string
	AllowDevScheme            bool
	Pool                      *pgxpool.Pool // for handoff read/write
	Logger                    *slog.Logger
	IdentityCacheUpdater      IdentityCacheRefresher
	NotificationSubscriptions NotificationSubscriptionCleaner
	DeletionOAuthCallbacks    AccountDeletionOAuthCallbacks
	DeletionPendingLogin      AccountDeletionPendingLoginPolicy
}

type NotificationSubscriptionCleaner interface {
	DeactivateForInstallation(context.Context, string, string) error
	DeactivateForAccount(context.Context, string) error
}

func NewHTTPHandlers(
	oauthApp *oauth.ClientApp,
	artifacts ClientArtifacts,
	craftskyStore *CraftskySessionStore,
	pool *pgxpool.Pool,
	logger *slog.Logger,
	identityCacheUpdater ...IdentityCacheRefresher,
) *HTTPHandlers {
	var updater IdentityCacheRefresher
	if len(identityCacheUpdater) > 0 {
		updater = identityCacheUpdater[0]
	}
	handlers := &HTTPHandlers{
		OAuth:                oauthApp,
		ClientMetadata:       artifacts.Metadata,
		PublicJWKS:           artifacts.JWKS,
		CraftskySessions:     craftskyStore,
		Pool:                 pool,
		Logger:               logger,
		IdentityCacheUpdater: updater,
	}
	return handlers
}

// ClientMetadataHandler serves /oauth-client-metadata.json — the
// discovery document Authorization Servers fetch to learn about our
// client.
func (h *HTTPHandlers) ClientMetadataHandler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var validationErr error
		if h.OAuth == nil || h.OAuth.Config == nil || h.ClientMetadata.ClientID == "" {
			validationErr = errors.New("client metadata unavailable")
		} else {
			validationErr = h.ClientMetadata.Validate(h.OAuth.Config.ClientID)
		}
		if validationErr != nil {
			h.Logger.Error("client metadata validation failed",
				authLogErrorAttrs(r.Context(), ctxkeys.GetRunID(r.Context()), "oauth.client_metadata", "validation", validationErr)...)
			http.Error(w, "internal error", http.StatusInternalServerError)
			return
		}
		setOAuthDiscoveryHeaders(w)
		metadata := h.ClientMetadata
		if r.URL.Path == "/oauth/client-metadata.json" && strings.HasPrefix(metadata.ClientID, "https://") {
			// Keep the former client's discovery identity valid for revocation.
			metadata.ClientID = strings.TrimSuffix(metadata.ClientID, "/oauth-client-metadata.json") + "/oauth/client-metadata.json"
		}
		_ = json.NewEncoder(w).Encode(metadata)
	})
}

// JWKSHandler serves /oauth/jwks.json — the public keys for confidential
// client auth. In dev (public client) this is an empty keys array.
func (h *HTTPHandlers) JWKSHandler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		setOAuthDiscoveryHeaders(w)
		_ = json.NewEncoder(w).Encode(h.PublicJWKS)
	})
}

func setOAuthDiscoveryHeaders(w http.ResponseWriter) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
}

type PendingOnboardingPDSClientFactory func(context.Context, CallbackAttempt) (PDSClient, error)

// CallbackHandler receives the browser after PDS authorization. The callback
// owns the fenced attempt and emits only a short-lived handoff code; no bearer
// or PDS credential crosses the browser boundary.
func (h *HTTPHandlers) CallbackHandler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		runID := ctxkeys.GetRunID(r.Context())
		var (
			result         OAuthCallbackResult
			handoffCode    string
			deletionResult AccountDeletionOAuthResult
			deletionFlow   bool
			failureStage   = "oauth_exchange"
		)
		if h.OAuthFlow == nil {
			renderErrorHTML(w, http.StatusInternalServerError, "Internal error. Please try again.")
			return
		}
		err := h.OAuthFlow.CompleteCallback(r.Context(), r.URL.Query(), func(callbackCtx context.Context, callbackResult OAuthCallbackResult) error {
			result = callbackResult
			switch callbackResult.Metadata.Purpose {
			case AccountDeletionOAuthPurpose:
				failureStage = "account_deletion"
				callbacks, ok := h.DeletionOAuthCallbacks.(AccountDeletionOAuthAttemptCallbacks)
				if !ok {
					return errors.New("account deletion callback lacks attempt-aware finalization")
				}
				request := AccountDeletionAuthRequest{
					Purpose: AccountDeletionOAuthPurpose,
					JobID:   callbackResult.Metadata.JobID.String(),
					Owner:   callbackResult.Metadata.Owner,
				}
				var err error
				deletionResult, err = callbacks.CompleteAttempt(callbackCtx, request, callbackResult.Attempt)
				deletionFlow = err == nil
				return err
			case ChatOAuthPurpose, BlueskyCrossPostOAuthPurpose:
				if h.Handoffs == nil {
					return ErrOAuthFlowInvalid
				}
				var err error
				handoffCode, err = h.Handoffs.CreateExchange(callbackCtx, callbackResult.Attempt, callbackResult.Handle, callbackResult.Metadata.DeviceID)
				return err
			case LoginOAuthPurpose, RegistrationOAuthPurpose:
				failureStage = "onboarding_client"
				if h.NewPendingPDSClient == nil || h.OnboardingProfile == nil || h.Handoffs == nil {
					return errors.New("onboarding callback finalization unavailable")
				}
				pdsClient, err := h.NewPendingPDSClient(callbackCtx, callbackResult.Attempt)
				if err != nil {
					return fmt.Errorf("build pending onboarding PDS client: %w", err)
				}
				failureStage = "profile_initialization"
				if err := InitializeProfileAndIdentityCache(
					callbackCtx, pdsClient, callbackResult.Attempt, h.OnboardingProfile,
					h.BlueskyProfileProjector, h.CraftskyProfileProjector,
					h.IdentityCacheUpdater, h.Logger,
				); err != nil {
					failureStage = profileInitializationFailureStage(err)
					return err
				}
				failureStage = "handoff"
				handoffCode, err = h.Handoffs.CreateExchange(
					callbackCtx, callbackResult.Attempt, callbackResult.Handle,
					callbackResult.Metadata.DeviceID,
				)
				return err
			default:
				return ErrOAuthFlowInvalid
			}
		})
		if err != nil {
			var staged *profileInitStageError
			if errors.As(err, &staged) {
				failureStage = staged.stage
			}
			var blueskyFailure *blueskyConsentFailure
			if errors.As(err, &blueskyFailure) && h.renderBlueskyConsentFailure(w, blueskyFailure) {
				if h.Logger != nil && blueskyFailure.code != blueskyConsentDenied {
					h.Logger.Warn("Bluesky OAuth callback failed",
						append(authLogErrorAttrs(r.Context(), runID, "oauth.callback", blueskyFailure.code, err),
							slog.String("failure_stage", failureStage), slog.String("failure_reason", callbackFailureReason(err)))...)
				}
				return
			}
			var trustedFailure *TrustedRegistrationFailure
			if errors.As(err, &trustedFailure) && trustedFailure.Metadata.HandoffMode == HandoffBrowser {
				if trustedFailure.Code.valid() && trustedFailure.Metadata.valid() && time.Now().Before(trustedFailure.Metadata.ExpiresAt) {
					if location, redirectErr := browserCompletionURL(trustedFailure.Metadata.LoopbackURI, h.WebAppOrigin, BrowserLoginCompletionPath, url.Values{"error": {string(trustedFailure.Code)}}); redirectErr == nil {
						renderBrowserCompletion(w, location)
						return
					}
				}
			}
			if errors.As(err, &trustedFailure) {
				data, renderErr := trustedRegistrationFailurePageData(
					trustedFailure.Metadata,
					trustedFailure.Code,
					h.LoginCompleteURL,
					h.AllowDevScheme,
					r.URL.Query(),
					time.Now(),
				)
				if renderErr == nil {
					renderErr = renderCallbackHTML(w, data)
				}
				if renderErr == nil {
					if h.Logger != nil {
						h.Logger.Warn("registration callback failed",
							append(authLogErrorAttrs(r.Context(), runID, "registration.callback", string(trustedFailure.Code), err),
								slog.String("failure_stage", failureStage), slog.String("failure_reason", callbackFailureReason(err)))...)
					}
					return
				}
			}
			if h.Logger != nil {
				h.Logger.Warn("OAuth callback finalization failed",
					append(authLogErrorAttrs(r.Context(), runID, "oauth.callback", "finalization", err),
						slog.String("failure_stage", failureStage), slog.String("failure_reason", callbackFailureReason(err)))...)
			}
			message := "Sign-in could not be completed. Please try again."
			var denied *authorizationDenied
			if errors.As(err, &denied) {
				switch denied.purpose {
				case ChatOAuthPurpose:
					message = "Messaging permission was declined. Close this window to return to CraftSky. You can enable messages later."
				case AccountDeletionOAuthPurpose:
					message = "Account verification was declined. Your account has not been deleted. Close this window to return to CraftSky."
				case LoginOAuthPurpose:
					message = "Sign-in was declined. Close this window to return to CraftSky."
				}
			}
			renderErrorHTML(w, http.StatusBadRequest, message)
			return
		}
		if result.Metadata.HandoffMode == HandoffBrowser {
			path := BrowserLoginCompletionPath
			values := url.Values{"code": {handoffCode}}
			if deletionFlow {
				path = BrowserDeletionCompletionPath
				values = url.Values{"job-id": {deletionResult.JobID}, "proof": {deletionResult.Proof}}
			}
			location, err := browserCompletionURL(result.Metadata.LoopbackURI, h.WebAppOrigin, path, values)
			if err != nil {
				renderErrorHTML(w, http.StatusBadRequest, "Sign-in could not be completed. Please try again.")
				return
			}
			renderBrowserCompletion(w, location)
			return
		}
		data := callbackPageData{Code: handoffCode, Native: result.Metadata.HandoffMode == HandoffNative}
		if deletionFlow {
			query := url.Values{"job-id": {deletionResult.JobID}, "proof": {deletionResult.Proof}}
			if h.AllowDevScheme && !data.Native {
				data.DeepLinkURL, err = devSchemeCompletionURL("/account-deletion/reauth-complete", query)
			} else {
				data.DeepLinkURL, err = verifiedCompletionURL(h.DeletionCompleteURL, query)
			}
		} else {
			switch result.Metadata.HandoffMode {
			case HandoffLoopback:
				if !loopbackRedirectPattern.MatchString(result.Metadata.LoopbackURI) {
					err = ErrOAuthFlowInvalid
				} else {
					data.LoopbackURI = result.Metadata.LoopbackURI
				}
			case HandoffVerifiedLink, HandoffNative:
				data.DeepLinkURL, err = verifiedCompletionURL(h.LoginCompleteURL, url.Values{"code": {handoffCode}})
			case HandoffDevScheme:
				if !h.AllowDevScheme {
					err = ErrOAuthFlowInvalid
				} else {
					data.DeepLinkURL, err = devSchemeCompletionURL("/auth/complete", url.Values{"code": {handoffCode}})
				}
			default:
				err = ErrOAuthFlowInvalid
			}
		}
		if err != nil {
			renderErrorHTML(w, http.StatusInternalServerError, "Sign-in could not be completed. Please try again.")
			return
		}
		if h.ObserveCompletion != nil {
			if data.Native {
				h.ObserveCompletion(r.Context(), "native_callback")
			} else if result.Metadata.HandoffMode == HandoffVerifiedLink {
				h.ObserveCompletion(r.Context(), "link_callback")
			}
		}
		if err := renderCallbackHTML(w, data); err != nil && h.Logger != nil {
			h.Logger.Error("callback template", authLogErrorAttrs(r.Context(), runID, "oauth.callback", "template", err)...)
		}
	})
}

func (h *HTTPHandlers) renderBlueskyConsentFailure(w http.ResponseWriter, failure *blueskyConsentFailure) bool {
	metadata := failure.metadata
	if !validBlueskyFailureCode(failure.code) || metadata.Purpose != BlueskyCrossPostOAuthPurpose ||
		!metadata.valid() || metadata.RequestState != AuthRequestReady || !time.Now().Before(metadata.ExpiresAt) {
		return false
	}
	if metadata.HandoffMode == HandoffBrowser {
		location, err := browserCompletionURL(metadata.LoopbackURI, h.WebAppOrigin, BrowserLoginCompletionPath, url.Values{"error": {failure.code}})
		if err != nil {
			return false
		}
		renderBrowserCompletion(w, location)
		return true
	}
	data, err := callbackFailureDestination(callbackPageData{BlueskyFailure: failure.code, BlueskyAttemptID: failure.attemptID}, metadata, h.LoginCompleteURL, h.AllowDevScheme)
	return err == nil && renderCallbackHTML(w, data) == nil
}

func verifiedCompletionURL(raw string, query url.Values) (string, error) {
	parsed, err := url.Parse(raw)
	if err != nil || parsed.Scheme != "https" || parsed.Host == "" || parsed.User != nil ||
		parsed.RawQuery != "" || parsed.Fragment != "" || parsed.Path == "" {
		return "", errors.New("verified completion URL is not configured")
	}
	parsed.RawQuery = query.Encode()
	return parsed.String(), nil
}

func devSchemeCompletionURL(path string, query url.Values) (string, error) {
	if path != "/auth/complete" && path != "/account-deletion/reauth-complete" {
		return "", errors.New("development completion path is not allowed")
	}
	parsed, err := url.Parse("craftsky-dev://" + path)
	if err != nil {
		return "", errors.New("development completion URL is invalid")
	}
	parsed.RawQuery = query.Encode()
	return parsed.String(), nil
}
