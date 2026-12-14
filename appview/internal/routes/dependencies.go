package routes

import (
	"log/slog"
	"net/http"
	"net/netip"
	"social.craftsky/appview/internal/video"
	"time"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/accountdeletion"
	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/business"
	"social.craftsky/appview/internal/instagram"
	"social.craftsky/appview/internal/languages"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/moderation"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/operatorconsole"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/relationships"
	"social.craftsky/appview/internal/safetyincident"
	"social.craftsky/appview/internal/safetyintake"
	"social.craftsky/appview/internal/scheduledposts"
	"social.craftsky/appview/internal/subscriptions"
	"social.craftsky/appview/internal/tap"
)

// Environment is the deployment mode relevant to HTTP route composition.
// The app package adapts its validated process configuration into this narrow
// route-owned representation.
type Environment string

const (
	EnvDev  Environment = "dev"
	EnvProd Environment = "prod"
)

// Secret keeps route configuration diagnostics from exposing credentials.
type Secret string

func (Secret) String() string   { return "[REDACTED]" }
func (Secret) GoString() string { return "routes.Secret([REDACTED])" }

func (secret Secret) reveal() string { return string(secret) }

// InstagramLimits contains only the request-plane limits consumed by routes.
type InstagramLimits struct {
	ChallengeDIDPer15Minutes    int
	ChallengeDevicePer15Minutes int
	ChallengeIPPer15Minutes     int
	ConfirmationDIDPerHour      int
	ConfirmationDevicePerHour   int
	ImportsDIDPerHour           int
	ImportsDevicePerHour        int
}

// Config is the route and server policy subset of the process configuration.
// It deliberately excludes storage, worker, and external-client settings.
type Config struct {
	WebAppOrigin                  string
	Env                           Environment
	AllowedOrigins                []string
	ExpectedHosts                 []string
	ExpectedHostAllowAnyPort      bool
	DevRemoteAccess               bool
	DevAuthSecret                 Secret
	JSONBodyLimitBytes            int64
	MaxPostImages                 int
	MaxImageUploadBytes           int64
	LinkPreviewsEnabled           bool
	ImageDecodeLimits             api.ImageDecodeLimits
	HTTPJSONBodyReadTimeout       time.Duration
	HTTPUploadBodyReadTimeout     time.Duration
	InstagramLimits               InstagramLimits
	InstagramTrustedProxyCIDRs    []netip.Prefix
	InstagramIntegrationAvailable bool
	EnableDevOAuthScheme          bool
	EnableDevModeration           bool
	DevModerationToken            string
	DevLabelerDID                 string
	TrustedModerationSourceDIDs   []string
	ModerationAdminEnabled        bool
	ModerationSourceDID           string
	ImageSafetyAlertAge           time.Duration
	RequiredPolicyVersion         string
	VideoEnabled                  bool
}

// Dependencies is the route-composition boundary. AddRoutes is the only
// consumer of the complete set; capability registrars receive smaller bundles.
type Dependencies struct {
	BlueskyAuthorization     auth.BlueskyAuthorizationStarter
	BlueskyCapability        auth.BlueskyCapabilityChecker
	ChatStatus               api.ChatStatusReader
	ChatSender               api.ChatSender
	ChatConsumer             api.ChatConsumer
	ChatAuthorization        auth.ChatAuthorizationStarter
	OperatorConsole          *operatorconsole.Handlers
	OperatorAuthentication   func(http.Handler) http.Handler
	Config                   Config
	Logger                   *slog.Logger
	DB                       *pgxpool.Pool
	AuthService              auth.AuthService
	RateLimiter              *middleware.LocalRateLimiter
	Observability            *observability.Observer
	LinkPreviews             api.LinkPreviewService
	ImageUploadAuthorization api.ImageUploadAuthorizationIssuer
	BunnyVideo               *video.Bunny
	VideoUploadAuthorization api.VideoUploadAuthorizationIssuer
	VideoUploadLimits        api.VideoUploadLimitsService
	VideoCompletionVerifier  api.VideoCompletionVerifier
	VideoPlayback            api.PlaybackURLBuilder
	VideoCaptionFetcher      api.VideoCaptionBlobFetcher

	AccountDeletion             accountdeletion.Service
	AccountDeletionOAuth        auth.AccountDeletionOAuthCallbacks
	AccountDeletionPendingLogin auth.AccountDeletionPendingLoginPolicy

	OAuthApp                 *oauth.ClientApp
	OAuthArtifacts           auth.ClientArtifacts
	OAuthFlow                auth.OAuthFlowCoordinator
	HandoffCoordinator       auth.HandoffCoordinator
	SessionLifecycle         *auth.SessionLifecycleService
	CraftskySessionStore     *auth.CraftskySessionStore
	OwnerLifecycles          *ownerlifecycle.Store
	NewPendingPDSClient      auth.PendingOnboardingPDSClientFactory
	OnboardingProfile        auth.OnboardingProfileWriter
	BlueskyProfileProjector  auth.BlueskyProfileProjector
	CraftskyProfileProjector auth.CraftskyProfileProjector
	LoginCompleteURL         string
	DeletionCompleteURL      string
	IdentityCacheUpdater     auth.IdentityCacheRefresher
	IdentityInvalidator      api.IdentityInvalidator

	HandleResolver              api.HandleResolver
	AuthoritativeHandleResolver api.HandleResolver
	Consumer                    tap.Consumer
	ImageSafetyReadiness        api.Readiness
	ImageSafetyHealth           api.ImageSafetyHealthReader
	SafetyWork                  []api.SafetyWorkReader
	SafetyIncidents             *safetyincident.Store
	SafetyIntake                *safetyintake.Store
	SafetyEvidence              *safetyincident.EvidenceService
	SafetyHolds                 *safetyincident.HoldService
	SafetyWorkflows             *safetyincident.WorkflowService
	SafetyCSEA                  *safetyincident.CSEAWorkflow

	InstagramMembership   *instagram.MembershipStore
	InstagramRateLimiter  *instagram.PostgresRateLimiter
	InstagramVerification *instagram.VerificationService
	InstagramWebhook      http.Handler
	RevenueCatWebhook     http.Handler
	InstagramSuggestions  *instagram.SuggestionService
	InstagramAccount      *instagram.AccountStore
	InstagramImports      *instagram.ImportService
	InstagramPostImports  *instagram.PostImportStore

	ProfileStore              *api.ProfileStore
	FollowerGrowth            api.FollowerGrowthReader
	ProfileCustomisationStore *api.ProfileCustomisationStore
	FollowStore               *api.FollowStore
	RelationshipStore         *relationships.Store
	RelationshipMutations     api.RelationshipMutationService
	ReportStore               *api.ReportStore
	ReportForwarder           api.ReportForwarder
	ModerationStore           *api.ModerationStore
	ModerationCases           *moderation.Store
	ModerationCommands        api.ModerationCommander
	SuspensionReader          middleware.SuspensionReader
	EligibilityReader         middleware.AgeEligibilityReader
	LanguagePreferences       *languages.Store
	NewBlobEffects            api.BlobEffectFactory
	PDSCommands               api.SetCommandExecutor
	PDSAppendCommands         api.AppendCommandExecutor
	ProjectBluesky            api.ProjectBlueskyCrossPoster
	PDSAddressedCommands      api.AddressedCommandExecutor
	PostEditRecords           api.PostEditRecordReader
	PDSCompoundCommands       api.CompoundPutCommandExecutor
	BusinessStore             *business.Store
	Subscriptions             *subscriptions.Store
	LaunchPlus                *subscriptions.LaunchPlus
	EventCursorCodec          *api.EventCursorCodec
	Now                       func() time.Time

	ScheduledPosts           *scheduledposts.Store
	ScheduledMedia           *scheduledposts.PrivateMediaService
	ScheduledManualPublisher scheduledposts.ManualPublisher

	routeHandlerDecorator func(RoutePolicy, http.Handler) http.Handler
}
