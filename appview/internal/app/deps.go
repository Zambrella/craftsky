package app

import (
	"context"
	"log/slog"
	"net/http"
	"social.craftsky/appview/internal/video"
	"sync"
	"time"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/accountdeletion"
	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/business"
	"social.craftsky/appview/internal/chat"
	"social.craftsky/appview/internal/followergrowth"
	"social.craftsky/appview/internal/imagesafety"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/instagram"
	"social.craftsky/appview/internal/languages"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/moderation"
	"social.craftsky/appview/internal/notifications"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/operatorconsole"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/push"
	"social.craftsky/appview/internal/relationships"
	"social.craftsky/appview/internal/retention"
	"social.craftsky/appview/internal/safetyalerts"
	"social.craftsky/appview/internal/safetyincident"
	"social.craftsky/appview/internal/safetyintake"
	"social.craftsky/appview/internal/scheduledposts"
	"social.craftsky/appview/internal/subscriptions"
	"social.craftsky/appview/internal/tap"
)

// Deps is the fully-wired set of dependencies for one Craftsky App View
// process. NewDevDeps and NewProdDeps build it; cmd/appview and cmd/cli
// both consume it.
//
// Deps is passed into NewServer, routes.AddRoutes, and CLI subcommand
// entry points — it is never passed into an individual HTTP handler.
// Handler factories in internal/api take only the specific dependencies
// they use.
type Deps struct {
	Chat                        *chat.Service
	ChatSynchronizer            *chat.Synchronizer
	ChatDispatcher              *chat.DeliveryDispatcher
	OperatorConsole             *operatorconsole.Handlers
	Config                      Config
	Logger                      *slog.Logger
	DB                          *pgxpool.Pool
	AuthService                 auth.AuthService
	RateLimiter                 *middleware.LocalRateLimiter
	Observability               *observability.Observer
	LinkPreviews                api.LinkPreviewService
	ImageUploadAuthorization    api.ImageUploadAuthorizationIssuer
	BunnyVideo                  *video.Bunny
	BunnyVideoCleanup           *video.BunnyCleanup
	ImportBunnyVideo            func(context.Context, syntax.DID, syntax.CID) (string, error)
	VideoUploadAuthorization    api.VideoUploadAuthorizationIssuer
	VideoUploadLimits           api.VideoUploadLimitsService
	VideoCompletionVerifier     api.VideoCompletionVerifier
	VideoPlayback               api.PlaybackURLBuilder
	VideoCaptionFetcher         api.VideoCaptionBlobFetcher
	AccountDeletion             accountdeletion.Service
	AccountDeletionOAuth        auth.AccountDeletionOAuthCallbacks
	AccountDeletionPendingLogin auth.AccountDeletionPendingLoginPolicy
	AccountDeletionWorker       *accountdeletion.Worker
	AccountDeletionIntentExpiry *accountdeletion.IntentExpiryProcessor

	// OAuth subsystem.
	OAuthApp                 *oauth.ClientApp
	OAuthArtifacts           auth.ClientArtifacts
	OAuthStore               *auth.PostgresAuthStore
	OAuthFlow                auth.OAuthFlowCoordinator
	BlueskyCapability        auth.BlueskyCapabilityChecker
	HandoffCoordinator       auth.HandoffCoordinator
	SessionLifecycle         *auth.SessionLifecycleService
	OAuthRevocation          *auth.OAuthRevocationProcessor
	AuthAuxiliaryCleanup     *auth.AuxiliaryCleanupProcessor
	SessionExpiry            *auth.SessionExpiryProcessor
	TerminalPurge            *ownerlifecycle.TerminalPurgeProcessor
	IdentityCacheRefresh     *api.IdentityCacheRefreshProcessor
	CraftskySessionStore     *auth.CraftskySessionStore
	OwnerLifecycles          *ownerlifecycle.Store
	OwnerFence               *ownerlifecycle.Fencer
	NewPendingPDSClient      auth.PendingOnboardingPDSClientFactory
	OnboardingProfile        auth.OnboardingProfileWriter
	BlueskyProfileProjector  auth.BlueskyProfileProjector
	CraftskyProfileProjector auth.CraftskyProfileProjector
	LoginCompleteURL         string
	DeletionCompleteURL      string

	// Identity resolution for /v1/whoami. Typed as the interface
	// (not the concrete struct) so route tests can inject a stub
	// without constructing an identity.Directory.
	HandleResolver api.HandleResolver
	// AuthoritativeHandleResolver bypasses Indigo's process cache and is used
	// only where a mutable handle selects a durable/security-sensitive target.
	AuthoritativeHandleResolver api.HandleResolver

	Consumer              tap.Consumer
	IndexProjectionWorker *ingestion.ProjectionWorker
	IndexRepositoryWorker *ingestion.RepositoryWorker
	IndexQuarantineWorker *ingestion.QuarantineReplayWorker
	ImageSafetyWorker     *imagesafety.Worker
	ImageSafetyStore      *imagesafety.WorkerStore
	SafetyIncidents       *safetyincident.Store
	SafetyIntake          *safetyintake.Store
	SafetyEvidence        *safetyincident.EvidenceService
	SafetyHolds           *safetyincident.HoldService
	SafetyWorkflows       *safetyincident.WorkflowService
	SafetyCSEA            *safetyincident.CSEAWorkflow
	SafetyRetention       *retention.Worker
	SafetyEmail           *safetyalerts.Worker
	PushDispatcher        *push.Dispatcher
	FollowerGrowthStore   *followergrowth.Store
	FollowerGrowthWorker  *followergrowth.Worker

	// Instagram migration is private AppView data. Verification can remain
	// disabled while the membership/store dependencies continue to expose
	// retained local state and privacy controls.
	InstagramMembership     *instagram.MembershipStore
	InstagramRateLimiter    *instagram.PostgresRateLimiter
	InstagramVerification   *instagram.VerificationService
	InstagramWebhook        http.Handler
	InstagramWebhookWorker  *instagram.WebhookWorker
	InstagramPrivateData    *instagram.PrivateDataService
	InstagramReconciliation *instagram.ReconciliationWorker
	InstagramSuggestions    *instagram.SuggestionService
	InstagramRetention      *instagram.RetentionService
	InstagramAccount        *instagram.AccountStore
	InstagramImports        *instagram.ImportService
	InstagramPostImports    *instagram.PostImportStore
	InstagramRestoration    *instagram.ReconciliationTrigger

	// ProfileStore serves the /v1/profiles endpoints.
	ProfileStore *api.ProfileStore
	// ProfileCustomisationStore owns AppView-only public appearance choices.
	ProfileCustomisationStore *api.ProfileCustomisationStore
	// IdentityCacheUpdater refreshes authenticated users' current handles after profile initialization.
	IdentityCacheUpdater auth.IdentityCacheRefresher
	IdentityInvalidator  api.IdentityInvalidator
	// FollowStore serves follow graph read/write operations for /v1/profiles/*/follows.
	FollowStore *api.FollowStore
	// RelationshipStore owns private mutes and reads the Tap-owned block projection.
	RelationshipStore *relationships.Store
	// RelationshipMutations is the narrow handler-facing mutation service.
	RelationshipMutations api.RelationshipMutationService
	// ReportStore persists AppView-private moderation report intake.
	ReportStore *api.ReportStore
	// ReportForwarder prepares future report forwarding metadata without live PDS/Ozone submission.
	ReportForwarder api.ReportForwarder
	// ModerationStore persists dev/test synthetic moderation outputs for enforcement.
	ModerationStore    *api.ModerationStore
	ModerationCases    *moderation.Store
	ModerationCommands *moderation.Service
	ModerationExpiry   *moderation.ExpiryWorker
	// LanguagePreferences owns private per-account posting and content-language preferences.
	LanguagePreferences *languages.Store
	// NewBlobEffects exposes only durable blob upload to request handlers.
	NewBlobEffects       api.BlobEffectFactory
	PDSCommands          *pdscommands.SetCommandService
	PDSAppendCommands    *pdscommands.AppendCommandService
	ProjectBluesky       api.ProjectBlueskyCrossPoster
	PDSAddressedCommands *pdscommands.AddressedCommandService
	PostEditRecords      api.PostEditRecordReader
	PDSCompoundCommands  *pdscommands.CompoundCommandService
	PDSCommandCompaction *pdscommands.CompactionProcessor
	// BusinessStore owns account-type, declaration, and event read models.
	BusinessStore        *business.Store
	Subscriptions        *subscriptions.Store
	LaunchPlus           *subscriptions.LaunchPlus
	RevenueCatWebhook    http.Handler
	RevenueCatReconciler *subscriptions.Reconciler
	EventCursorCodec     *api.EventCursorCodec
	// Now is the process clock used by request-time business event policy.
	Now func() time.Time

	// Scheduled posts and their private staged media are AppView-owned data.
	ScheduledPosts           *scheduledposts.Store
	ScheduledMedia           *scheduledposts.PrivateMediaService
	ScheduledCleanup         *scheduledposts.CleanupProcessor
	ScheduledPublisher       *scheduledposts.Worker
	ScheduledManualPublisher scheduledposts.ManualPublisher
}

type instagramRelationshipSafetyProvider struct {
	store *relationships.Store
}

func (p instagramRelationshipSafetyProvider) RelationshipSafety(
	ctx context.Context,
	importerDID syntax.DID,
	targetDID syntax.DID,
) (instagram.RelationshipSafetyFacts, error) {
	state, err := p.store.State(ctx, importerDID, targetDID)
	if err != nil {
		return instagram.RelationshipSafetyFacts{}, err
	}
	return instagram.RelationshipSafetyFacts{
		Available:            true,
		ImporterBlocksTarget: state.Blocking,
		TargetBlocksImporter: state.BlockedBy,
		ImporterMutesTarget:  state.Muted,
	}, nil
}

// NewDevDeps wires the dev variant: debug-level logger and StackedAuthService.
// Real OAuth tokens take precedence; the route middleware applies the explicit
// local/remote dev-authorization policy before making X-Dev-DID available as a
// fallback.
func NewDevDeps(ctx context.Context, cfg Config) (*Deps, func(), error) {
	deps, cleanup, err := newDeps(ctx, cfg, slog.LevelDebug)
	if err != nil {
		return nil, nil, err
	}
	deps.AuthService = &auth.StackedAuthService{
		Real: &auth.CraftskyAuthService{Store: deps.CraftskySessionStore},
	}
	return deps, cleanup, nil
}

// NewProdDeps wires the prod variant: info-level logger, CraftskyAuthService
// backed by craftsky_sessions, full OAuth subsystem.
func NewProdDeps(ctx context.Context, cfg Config) (*Deps, func(), error) {
	deps, cleanup, err := newDeps(ctx, cfg, slog.LevelInfo)
	if err != nil {
		return nil, nil, err
	}
	deps.AuthService = &auth.CraftskyAuthService{Store: deps.CraftskySessionStore}
	return deps, cleanup, nil
}

// newDeps is the shared core of NewDevDeps and NewProdDeps. AuthService is
// left nil — the caller assigns it based on env.
func newDeps(ctx context.Context, cfg Config, level slog.Level) (
	result *Deps,
	resultCleanup func(),
	resultErr error,
) {
	resources := &dependencyCleanup{}
	defer func() {
		if resultErr != nil {
			resources.close()
		}
	}()
	foundation, err := newFoundationDependencies(ctx, cfg, level, resources)
	if err != nil {
		return nil, nil, err
	}
	oauthArtifacts := foundation.oauthArtifacts
	handoffReceiptKey := foundation.handoffReceiptKey
	logger := foundation.logger
	pool := foundation.pool
	federated := foundation.federated
	owners, err := newOwnerDependencies(pool, cfg)
	if err != nil {
		return nil, nil, err
	}
	ownerFence := owners.fence
	ownerLifecycles := owners.lifecycles
	scheduledStorage, err := newScheduledStorageDependencies(ctx, pool, cfg)
	if err != nil {
		return nil, nil, err
	}
	scheduledStore := scheduledStorage.store
	ingestionStore, err := newTapIngestionStore(pool)
	if err != nil {
		return nil, nil, err
	}
	observer, err := newObservabilityDependencies(cfg, logger, resources)
	if err != nil {
		return nil, nil, err
	}

	authCapability, err := newAuthDependencies(
		pool, federated, owners, oauthArtifacts, handoffReceiptKey, cfg, logger, ingestionStore, observer,
	)
	if err != nil {
		return nil, nil, err
	}
	chatService, err := newChatDependencies(pool, ownerLifecycles, authCapability.sessionCoordinator, federated, cfg)
	if err != nil {
		return nil, nil, err
	}
	chatSynchronizer, err := newChatSynchronizer(pool, chatService, observer)
	if err != nil {
		return nil, nil, err
	}
	oauthStore := authCapability.store
	operatorConsole, err := newOperatorConsole(pool, federated, cfg, logger)
	if err != nil {
		return nil, nil, err
	}
	oauthApp := authCapability.app
	craftskyStore := authCapability.craftskySessions
	oauthFlow := authCapability.flow
	handoffs := authCapability.handoffs
	sessionLifecycle := authCapability.sessionLifecycle
	admission := newAdmissionDependencies(cfg, logger)

	// Identity and every metadata/PDS request share one hardened outbound
	// boundary. There is no process-default HTTP client fallback.
	identities := newIdentityResolutionDependencies(
		federated.directory, federated.authoritativeDirectory, pool, cfg.Env, observer,
	)
	content := newContentDependencies(pool, observer)
	notificationStore := content.posts
	authorityWorkers, err := newAuthorityWorkers(
		pool, authCapability, owners, notificationStore, observer, cfg,
	)
	if err != nil {
		return nil, nil, err
	}
	oauthRevocation := authorityWorkers.oauthRevocation
	authAuxiliaryCleanup := authorityWorkers.auxiliaryCleanup
	sessionExpiry := authorityWorkers.sessionExpiry
	terminalPurge := authorityWorkers.terminalPurge
	scheduledLifecycle, err := newScheduledLifecycleDependencies(
		pool, scheduledStorage, owners, observer, cfg,
	)
	if err != nil {
		return nil, nil, err
	}
	relationshipStore := content.relationships
	languagePreferences := content.languages
	instagramStorage, err := newInstagramStorageDependencies(pool, owners, content, cfg)
	if err != nil {
		return nil, nil, err
	}
	instagramMembership := instagramStorage.membership
	instagramRateLimiter := instagramStorage.rateLimiter
	instagramPrivateData := instagramStorage.privateData
	scheduledAccountDeletion := scheduledLifecycle.accountDeletion
	scheduledDepartureParticipant := scheduledLifecycle.departureParticipant
	imageSafetyCapability, err := newImageSafetyDependencies(pool, federated, cfg, observer)
	if err != nil {
		return nil, nil, err
	}
	tapCapability, err := newTapDependencies(
		pool,
		federated,
		authCapability,
		owners,
		content,
		instagramStorage,
		scheduledAccountDeletion,
		observer,
		identities.invalidator,
		cfg,
		logger,
		ingestionStore,
	)
	if err != nil {
		return nil, nil, err
	}
	instagramRestoration := instagramStorage.restoration
	moderationStore := instagramStorage.moderationStore
	moderationCapability := newModerationDependencies(pool, moderationStore, observer, cfg.ModerationExpiryBatchSize)
	loginCompleteURL := resolveOriginPath(cfg.VerifiedLinkOrigin, "/auth/complete")
	deletionCompleteURL := resolveOriginPath(cfg.VerifiedLinkOrigin, "/account-deletion/reauth-complete")
	pdsEffects, err := newPDSEffectDependencies(tapCapability.writeIndex,
		authCapability, federated, owners, pool, observer, cfg,
	)
	if err != nil {
		return nil, nil, err
	}
	onboardingReconciler, err := newOnboardingReconciliationDependencies(owners, authCapability, pdsEffects, scheduledDepartureParticipant, tapCapability)
	if err != nil {
		return nil, nil, err
	}
	oauthFlow = oauthFlow.WithOnboardingReconciler(onboardingReconciler)

	eventCursorCodec, err := newBusinessEventCursorCodec(handoffReceiptKey)
	if err != nil {
		return nil, nil, err
	}
	linkPreviews := newLinkPreviewDependencies()
	imageUploadAuthorization, err := newImageUploadDependencies(authCapability, federated)
	if err != nil {
		return nil, nil, err
	}
	videoCapability, err := newVideoDependencies(authCapability, federated, cfg, observer, bunnyDependencies{pool: pool, effects: pdsEffects.blobs})
	if err != nil {
		return nil, nil, err
	}
	subscriptionCapability, err := newSubscriptionDependencies(pool, ownerLifecycles, cfg.RevenueCat, nil, observer)
	if err != nil {
		return nil, nil, err
	}
	setBusinessAccessEnvironment(content, pool, subscriptionCapability.store.AccessEnvironment())
	deps := &Deps{
		Chat:                        chatService,
		ChatSynchronizer:            chatSynchronizer,
		Config:                      cfg,
		Logger:                      logger,
		DB:                          pool,
		RateLimiter:                 admission.rateLimiter,
		Observability:               observer,
		LinkPreviews:                linkPreviews,
		ImageUploadAuthorization:    imageUploadAuthorization,
		BunnyVideo:                  videoCapability.bunny,
		BunnyVideoCleanup:           videoCapability.cleanup,
		ImportBunnyVideo:            videoCapability.importExisting,
		VideoUploadAuthorization:    videoCapability.uploadAuthorization,
		VideoUploadLimits:           videoCapability.uploadLimits,
		VideoCompletionVerifier:     videoCapability.completionVerifier,
		VideoPlayback:               videoCapability.playback,
		VideoCaptionFetcher:         videoCapability.captionFetcher,
		OAuthApp:                    oauthApp,
		OAuthArtifacts:              oauthArtifacts,
		OperatorConsole:             operatorConsole,
		OAuthStore:                  oauthStore,
		OAuthFlow:                   oauthFlow,
		BlueskyCapability:           authCapability.sessionCoordinator,
		HandoffCoordinator:          handoffs,
		SessionLifecycle:            sessionLifecycle,
		OAuthRevocation:             oauthRevocation,
		AuthAuxiliaryCleanup:        authAuxiliaryCleanup,
		SessionExpiry:               sessionExpiry,
		TerminalPurge:               terminalPurge,
		CraftskySessionStore:        craftskyStore,
		OwnerLifecycles:             ownerLifecycles,
		OwnerFence:                  ownerFence,
		OnboardingProfile:           onboardingProfileEffectAdapter{executor: pdsEffects.onboarding},
		BlueskyProfileProjector:     tapCapability.profileProjector,
		CraftskyProfileProjector:    tapCapability.craftskyProfileProjector,
		NewPendingPDSClient:         pdsEffects.pending,
		NewBlobEffects:              pdsEffects.blobs,
		PDSCommands:                 pdsEffects.commands,
		PDSAppendCommands:           pdsEffects.append,
		ProjectBluesky:              pdsEffects.bluesky,
		PDSAddressedCommands:        pdsEffects.addressed,
		PostEditRecords:             pdsEffects.postEdits,
		PDSCompoundCommands:         pdsEffects.compound,
		PDSCommandCompaction:        pdsEffects.compaction,
		LoginCompleteURL:            loginCompleteURL.String(),
		DeletionCompleteURL:         deletionCompleteURL.String(),
		HandleResolver:              identities.cached,
		AuthoritativeHandleResolver: identities.authoritative,
		IndexProjectionWorker:       tapCapability.projectionWorker,
		IndexRepositoryWorker:       tapCapability.repositoryWorker,
		IndexQuarantineWorker:       tapCapability.quarantineWorker,
		ImageSafetyWorker:           imageSafetyCapability.worker,
		ImageSafetyStore:            imageSafetyCapability.store,
		SafetyIncidents:             imageSafetyCapability.incidents,
		SafetyIntake:                imageSafetyCapability.intake,
		Consumer:                    tapCapability.consumer,
		RelationshipStore:           relationshipStore,
		LanguagePreferences:         languagePreferences,
		BusinessStore:               content.business,
		Subscriptions:               subscriptionCapability.store,
		LaunchPlus:                  subscriptionCapability.launchPlus,
		RevenueCatWebhook:           subscriptionCapability.webhook,
		RevenueCatReconciler:        subscriptionCapability.reconciler,
		EventCursorCodec:            eventCursorCodec,
		Now:                         time.Now,
		ProfileStore:                content.profiles,
		ProfileCustomisationStore:   content.profileCustomisation,
		FollowStore:                 content.follows,
		FollowerGrowthStore:         content.followerGrowth,
		FollowerGrowthWorker:        content.followerGrowthWorker,
		ReportStore:                 content.reports,
		ReportForwarder:             content.reportForwarder,
		InstagramMembership:         instagramMembership,
		InstagramRateLimiter:        instagramRateLimiter,
		InstagramPrivateData:        instagramPrivateData,
		InstagramRestoration:        instagramRestoration,
		ModerationStore:             moderationStore,
		ModerationCases:             moderationCapability.store,
		ModerationCommands:          moderationCapability.service,
		ModerationExpiry:            moderationCapability.expiry,
		ScheduledPosts:              scheduledStore,
		ScheduledMedia:              scheduledLifecycle.media,
		ScheduledCleanup:            scheduledLifecycle.cleanup,
	}
	pushCapability, err := newPushDependencies(ctx, pool, owners, observer, cfg)
	if err != nil {
		return nil, nil, err
	}
	if pushCapability != nil {
		deps.PushDispatcher = pushCapability.dispatcher
		deps.ChatDispatcher, err = newChatDeliveryDispatcher(pool, chatService, pushCapability.sender, observer)
		if err != nil {
			return nil, nil, err
		}
	}

	instagramRuntime, err := newInstagramRuntimeDependencies(
		ctx, pool, instagramStorage, owners, pdsEffects, cfg, logger, observer,
	)
	if err != nil {
		return nil, nil, err
	}
	deps.InstagramVerification = instagramRuntime.verification
	deps.InstagramWebhook = instagramRuntime.webhook
	deps.InstagramWebhookWorker = instagramRuntime.webhookWorker
	deps.InstagramImports = instagramRuntime.imports
	deps.InstagramAccount = instagramRuntime.account
	deps.InstagramPostImports = instagramStorage.postImports
	deps.InstagramReconciliation = instagramRuntime.reconciliation
	deps.InstagramSuggestions = instagramRuntime.suggestions
	deps.InstagramRetention = instagramRuntime.retention
	contentRuntime, err := newContentRuntimeDependencies(
		pool, deps.AuthoritativeHandleResolver, content, instagramStorage,
		observer, identities.invalidator, cfg,
	)
	if err != nil {
		return nil, nil, err
	}
	deps.IdentityCacheUpdater = contentRuntime.identityCache
	deps.IdentityInvalidator = identities.invalidator
	deps.IdentityCacheRefresh = contentRuntime.identityRefresh
	deps.RelationshipMutations = contentRuntime.relationshipMutations
	safety, err := newSafetyDependencies(ctx, pool, cfg, observer)
	if err != nil {
		return nil, nil, err
	}
	deps.SafetyEvidence = safety.evidence
	deps.SafetyHolds = safety.holds
	deps.SafetyWorkflows = safety.workflows
	deps.SafetyCSEA = safety.csea
	deps.SafetyRetention = safety.retention
	deps.SafetyEmail, err = newSafetyEmailDependencies(pool, cfg, observer)
	if err != nil {
		return nil, nil, err
	}
	var evidenceStore safetyincident.EvidenceStore
	if safety.objects != nil {
		evidenceStore = safety.objects
	}
	deletion, err := newAccountDeletionDependencies(
		pool,
		authCapability,
		owners,
		federated,
		instagramPrivateData,
		scheduledAccountDeletion,
		scheduledDepartureParticipant,
		evidenceStore,
		cfg,
		logger,
		observer,
	)
	if err != nil {
		return nil, nil, err
	}
	deps.AccountDeletion = deletion.service
	deps.AccountDeletionOAuth = deletion.service
	deps.AccountDeletionPendingLogin = deletion.service
	deps.AccountDeletionWorker = deletion.worker
	deps.AccountDeletionIntentExpiry = deletion.intentExpiry
	scheduledPublication, err := newScheduledPublicationDependencies(
		pool, scheduledStorage, content, pdsEffects, observer, cfg, subscriptionCapability.store, videoCapability.bunny,
	)
	if err != nil {
		return nil, nil, err
	}
	deps.ScheduledManualPublisher = scheduledPublication.manual
	deps.ScheduledPublisher = scheduledPublication.worker
	var once sync.Once
	cleanup := func() {
		once.Do(func() {
			resources.close()
			deps.Logger.Info("shutdown: db pool closed")
		})
	}

	// Startup log lines per spec. AC #1/#2 check for presence/absence.
	if cfg.Env == EnvDev {
		logger.Debug("log level", slog.String("level", "debug"))
	}
	logger.Info("deps initialised", slog.String("env", string(cfg.Env)))

	return deps, cleanup, nil
}

func buildOAuthArtifacts(deployment OAuthDeployment) (auth.ClientArtifacts, error) {
	mode := auth.ClientMode(deployment.Mode)
	return auth.BuildClientArtifacts(auth.ClientConfigInput{
		Mode:            mode,
		ClientID:        deployment.ClientID,
		CallbackURL:     deployment.CallbackURL,
		JWKSURL:         deployment.JWKSURL,
		ClientSecretKey: deployment.ClientSecretKey.Reveal(),
		ClientKeyID:     deployment.ClientKeyID,
		Scopes:          append([]string(nil), deployment.Scopes...),
	})
}

func newTransactionalIndexerDispatcherWithActorDeletion(
	pool *pgxpool.Pool,
	logger *slog.Logger,
	observer index.RelationshipObserver,
	lifecycle notifications.Lifecycle,
	actorDeletion notifications.ActorDeletion,
) *index.TransactionalDispatcher {
	return newTransactionalIndexerDispatcher(pool, logger, observer, lifecycle, actorDeletion, imagesafety.ScanKey{}, true)
}

func newImageSafetyTransactionalIndexerDispatcher(
	pool *pgxpool.Pool,
	logger *slog.Logger,
	observer index.RelationshipObserver,
	lifecycle notifications.Lifecycle,
	actorDeletion notifications.ActorDeletion,
	key imagesafety.ScanKey,
	videoEnabled bool,
) *index.TransactionalDispatcher {
	return newTransactionalIndexerDispatcher(pool, logger, observer, lifecycle, actorDeletion, key, videoEnabled)
}

func newTransactionalIndexerDispatcher(
	pool *pgxpool.Pool,
	logger *slog.Logger,
	observer index.RelationshipObserver,
	lifecycle notifications.Lifecycle,
	actorDeletion notifications.ActorDeletion,
	imageScanKey imagesafety.ScanKey,
	videoEnabled bool,
) *index.TransactionalDispatcher {
	if lifecycle == nil {
		lifecycle = notifications.NoopLifecycle{}
	}
	if actorDeletion == nil {
		actorDeletion = notifications.NoopActorDeletion{}
	}
	transactional := index.NewTransactionalDispatcher()
	blueskyIdx := index.NewBlueskyProfile(pool)
	var profileLink index.TransactionalIndexer = index.NewBlueskyProfileLink()
	var profile index.TransactionalIndexer = index.NewTransactionalCraftskyProfile(pool, logger, actorDeletion)
	var post index.TransactionalIndexer = index.NewCraftskyPostWithVideoPolicy(pool, logger, videoEnabled, lifecycle)
	like := index.NewCraftskyLike(pool, logger, lifecycle)
	repost := index.NewCraftskyRepost(pool, logger, lifecycle)
	follow := index.NewBlueskyFollow(pool, lifecycle)
	block := index.NewBlueskyBlock(pool, observer)
	var businessProfile index.TransactionalIndexer = index.NewCraftskyBusinessProfile()
	var businessEvent index.TransactionalIndexer = index.NewCraftskyBusinessEvent()
	if imageScanKey.ScannerID != "" && imageScanKey.PolicyVersion != "" && imageScanKey.CorpusVersion != "" {
		profile = index.NewImageSafetyCraftskyProfile(profile, imageScanKey)
		blueskyIdx = index.NewImageSafetyBlueskyProfile(pool, imageScanKey)
		profileLink = index.NewImageSafetyBlueskyProfileLink(profileLink, imageScanKey)
		post = index.NewImageSafetyCraftskyPost(post, imageScanKey)
		businessProfile = index.NewImageSafetyCraftskyBusinessProfile(businessProfile, imageScanKey)
		businessEvent = index.NewImageSafetyCraftskyBusinessEvent(businessEvent, imageScanKey)
	}
	registrations := []struct {
		collection syntax.NSID
		indexer    index.TransactionalIndexer
	}{
		{collection: "social.craftsky.actor.profile", indexer: profile},
		{collection: "social.craftsky.feed.post", indexer: post},
		{collection: "social.craftsky.feed.like", indexer: like},
		{collection: "social.craftsky.feed.repost", indexer: repost},
		{collection: "social.craftsky.business.profile", indexer: businessProfile},
		{collection: "social.craftsky.business.event", indexer: businessEvent},
		{collection: "social.craftsky.project.collection", indexer: index.Collection{}},
		{collection: "app.bsky.actor.profile", indexer: blueskyIdx},
		{collection: "app.bsky.actor.link", indexer: profileLink},
		{collection: "app.bsky.graph.follow", indexer: follow},
		{collection: "app.bsky.graph.block", indexer: block},
	}
	for _, registration := range registrations {
		transactional.Register(registration.collection, registration.indexer)
	}
	return transactional
}
