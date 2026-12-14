package app

import (
	"net/http"
	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/routes"
	"time"
)

// RouteDependencies lowers process-wide composition into the narrow boundary
// owned by the HTTP routes package.
func RouteDependencies(deps *Deps) *routes.Dependencies {
	if deps == nil {
		return nil
	}
	var operatorAuthentication func(http.Handler) http.Handler
	if deps.OperatorConsole != nil {
		operatorAuthentication = deps.OperatorConsole.Authentication()
	}
	var chatStatus api.ChatStatusReader
	var chatSender api.ChatSender
	var chatConsumer api.ChatConsumer
	if deps.Chat != nil {
		chatStatus = deps.Chat
		chatSender = deps.Chat
		chatConsumer = deps.Chat
	}
	var chatAuthorization auth.ChatAuthorizationStarter
	if deps.Chat.OperationsAvailable() {
		chatAuthorization, _ = deps.OAuthFlow.(auth.ChatAuthorizationStarter)
	}
	blueskyAuthorization, _ := deps.OAuthFlow.(auth.BlueskyAuthorizationStarter)
	return &routes.Dependencies{
		BlueskyAuthorization:   blueskyAuthorization,
		BlueskyCapability:      deps.BlueskyCapability,
		ChatAuthorization:      chatAuthorization,
		ChatStatus:             chatStatus,
		ChatSender:             chatSender,
		ChatConsumer:           chatConsumer,
		OperatorConsole:        deps.OperatorConsole,
		OperatorAuthentication: operatorAuthentication,
		Config: routes.Config{
			WebAppOrigin:              deps.Config.WebAppOrigin,
			Env:                       routes.Environment(deps.Config.Env),
			AllowedOrigins:            append([]string(nil), deps.Config.AllowedOrigins...),
			ExpectedHosts:             append([]string(nil), deps.Config.ExpectedHosts...),
			ExpectedHostAllowAnyPort:  deps.Config.ExpectedHostAllowAnyPort,
			DevRemoteAccess:           deps.Config.DevRemoteAccess,
			DevAuthSecret:             routes.Secret(deps.Config.DevAuthSecret.Reveal()),
			JSONBodyLimitBytes:        deps.Config.JSONBodyLimitBytes,
			MaxPostImages:             deps.Config.MaxPostImages,
			MaxImageUploadBytes:       deps.Config.MaxImageUploadBytes,
			LinkPreviewsEnabled:       deps.Config.LinkPreviewsEnabled,
			ImageDecodeLimits:         deps.Config.ImageDecodeLimits,
			HTTPJSONBodyReadTimeout:   deps.Config.HTTPJSONBodyReadTimeout,
			HTTPUploadBodyReadTimeout: deps.Config.HTTPUploadBodyReadTimeout,
			InstagramLimits: routes.InstagramLimits{
				ChallengeDIDPer15Minutes:    deps.Config.InstagramLimits.ChallengeDIDPer15Minutes,
				ChallengeDevicePer15Minutes: deps.Config.InstagramLimits.ChallengeDevicePer15Minutes,
				ChallengeIPPer15Minutes:     deps.Config.InstagramLimits.ChallengeIPPer15Minutes,
				ConfirmationDIDPerHour:      deps.Config.InstagramLimits.ConfirmationDIDPerHour,
				ConfirmationDevicePerHour:   deps.Config.InstagramLimits.ConfirmationDevicePerHour,
				ImportsDIDPerHour:           deps.Config.InstagramLimits.ImportsDIDPerHour,
				ImportsDevicePerHour:        deps.Config.InstagramLimits.ImportsDevicePerHour,
			},
			InstagramTrustedProxyCIDRs:    deps.Config.InstagramDeployment.TrustedProxyCIDRs(),
			InstagramIntegrationAvailable: deps.Config.InstagramMeta.Enabled() && deps.Config.InstagramMeta.Configured(),
			EnableDevOAuthScheme:          deps.Config.EnableDevOAuthScheme,
			EnableDevModeration:           deps.Config.EnableDevModeration,
			DevModerationToken:            deps.Config.DevModerationToken,
			DevLabelerDID:                 deps.Config.DevLabelerDID,
			TrustedModerationSourceDIDs:   append([]string(nil), deps.Config.TrustedModerationSourceDIDs...),
			ModerationAdminEnabled:        deps.Config.ModerationAdminEnabled,
			ModerationSourceDID:           deps.Config.ModerationSourceDID,
			ImageSafetyAlertAge:           deps.Config.ImageSafetyAlertAge,
			RequiredPolicyVersion:         deps.Config.RequiredPolicyVersion,
			VideoEnabled:                  deps.Config.VideoEnabled,
		},
		Logger:                      deps.Logger,
		DB:                          deps.DB,
		AuthService:                 deps.AuthService,
		RateLimiter:                 deps.RateLimiter,
		Observability:               deps.Observability,
		LinkPreviews:                deps.LinkPreviews,
		ImageUploadAuthorization:    deps.ImageUploadAuthorization,
		BunnyVideo:                  deps.BunnyVideo,
		VideoUploadAuthorization:    deps.VideoUploadAuthorization,
		VideoUploadLimits:           deps.VideoUploadLimits,
		VideoCompletionVerifier:     deps.VideoCompletionVerifier,
		VideoPlayback:               deps.VideoPlayback,
		VideoCaptionFetcher:         deps.VideoCaptionFetcher,
		AccountDeletion:             deps.AccountDeletion,
		AccountDeletionOAuth:        deps.AccountDeletionOAuth,
		AccountDeletionPendingLogin: deps.AccountDeletionPendingLogin,
		OAuthApp:                    deps.OAuthApp,
		OAuthArtifacts:              deps.OAuthArtifacts,
		OAuthFlow:                   deps.OAuthFlow,
		HandoffCoordinator:          deps.HandoffCoordinator,
		SessionLifecycle:            deps.SessionLifecycle,
		CraftskySessionStore:        deps.CraftskySessionStore,
		OwnerLifecycles:             deps.OwnerLifecycles,
		NewPendingPDSClient:         deps.NewPendingPDSClient,
		OnboardingProfile:           deps.OnboardingProfile,
		BlueskyProfileProjector:     deps.BlueskyProfileProjector,
		CraftskyProfileProjector:    deps.CraftskyProfileProjector,
		LoginCompleteURL:            deps.LoginCompleteURL,
		DeletionCompleteURL:         deps.DeletionCompleteURL,
		IdentityCacheUpdater:        deps.IdentityCacheUpdater,
		IdentityInvalidator:         deps.IdentityInvalidator,
		HandleResolver:              deps.HandleResolver,
		AuthoritativeHandleResolver: deps.AuthoritativeHandleResolver,
		Consumer:                    deps.Consumer,
		ImageSafetyReadiness:        api.AdvisoryReadiness{Readiness: api.StaticReadiness(deps.Config.ImageSafety.AutomatedReady())},
		ImageSafetyHealth:           deps.ImageSafetyStore,
		SafetyWork:                  []api.SafetyWorkReader{api.NewConsoleWorkReader(deps.DB, time.Now)},
		SafetyIncidents:             deps.SafetyIncidents,
		SafetyIntake:                deps.SafetyIntake,
		SafetyEvidence:              deps.SafetyEvidence,
		SafetyHolds:                 deps.SafetyHolds,
		SafetyWorkflows:             deps.SafetyWorkflows,
		SafetyCSEA:                  deps.SafetyCSEA,
		InstagramMembership:         deps.InstagramMembership,
		InstagramRateLimiter:        deps.InstagramRateLimiter,
		InstagramVerification:       deps.InstagramVerification,
		InstagramWebhook:            deps.InstagramWebhook,
		RevenueCatWebhook:           deps.RevenueCatWebhook,
		InstagramSuggestions:        deps.InstagramSuggestions,
		InstagramAccount:            deps.InstagramAccount,
		InstagramImports:            deps.InstagramImports,
		InstagramPostImports:        deps.InstagramPostImports,
		ProfileStore:                deps.ProfileStore,
		FollowerGrowth:              deps.FollowerGrowthStore,
		ProfileCustomisationStore:   deps.ProfileCustomisationStore,
		FollowStore:                 deps.FollowStore,
		RelationshipStore:           deps.RelationshipStore,
		RelationshipMutations:       deps.RelationshipMutations,
		ReportStore:                 deps.ReportStore,
		ReportForwarder:             deps.ReportForwarder,
		ModerationStore:             deps.ModerationStore,
		ModerationCases:             deps.ModerationCases,
		ModerationCommands:          deps.ModerationCommands,
		SuspensionReader:            deps.ModerationCases,
		LanguagePreferences:         deps.LanguagePreferences,
		NewBlobEffects:              deps.NewBlobEffects,
		PDSCommands:                 deps.PDSCommands,
		PDSAppendCommands:           deps.PDSAppendCommands,
		ProjectBluesky:              deps.ProjectBluesky,
		PDSAddressedCommands:        deps.PDSAddressedCommands,
		PostEditRecords:             deps.PostEditRecords,
		PDSCompoundCommands:         deps.PDSCompoundCommands,
		BusinessStore:               deps.BusinessStore,
		Subscriptions:               deps.Subscriptions,
		LaunchPlus:                  deps.LaunchPlus,
		EventCursorCodec:            deps.EventCursorCodec,
		Now:                         deps.Now,
		ScheduledPosts:              deps.ScheduledPosts,
		ScheduledMedia:              deps.ScheduledMedia,
		ScheduledManualPublisher:    deps.ScheduledManualPublisher,
	}
}
