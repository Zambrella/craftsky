package app

import (
	"context"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/notifications"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/scheduledposts"
	"social.craftsky/appview/internal/tap"
)

// tapDependencies is the complete durable ingestion pipeline.
type tapDependencies struct {
	writeIndex               *ingestion.WriteIndex
	profileProjector         auth.BlueskyProfileProjector
	craftskyProfileProjector auth.CraftskyProfileProjector
	projectionWorker         *ingestion.ProjectionWorker
	repositoryWorker         *ingestion.RepositoryWorker
	quarantineWorker         *ingestion.QuarantineReplayWorker
	consumer                 tap.Consumer
	removeMissingProfile     ownerlifecycle.TransitionParticipant
}

func newTapIngestionStore(pool *pgxpool.Pool) (*ingestion.Store, error) {
	store, err := ingestion.NewStore(pool, time.Now)
	if err != nil {
		return nil, fmt.Errorf("tap ingestion store: %w", err)
	}
	return store, nil
}

func newTapDependencies(
	pool *pgxpool.Pool,
	federated *federatedClients,
	authCapability *authDependencies,
	owners *ownerDependencies,
	content *contentDependencies,
	instagramStorage *instagramStorageDependencies,
	scheduledAccountDeletion *scheduledposts.AccountDeletion,
	observer *observability.Observer,
	identityInvalidator ingestion.IdentityInvalidator,
	cfg Config,
	logger *slog.Logger,
	store *ingestion.Store,
) (*tapDependencies, error) {
	store.SetWriteObserver(observer)
	snapshotFetcher, err := ingestion.NewDiskRepositorySnapshotFetcher(
		federated.authoritativeDirectory,
		federated.pdsRepositoryRepair,
	)
	if err != nil {
		return nil, fmt.Errorf("repository snapshot fetcher: %w", err)
	}
	repositoryTracker, err := tap.NewAdminClient(
		cfg.TapWSURL,
		&http.Client{Timeout: 5 * time.Second},
	)
	if err != nil {
		return nil, fmt.Errorf("build Tap admin client: %w", err)
	}
	notificationActorDeletion := notifications.NewActorDeletionService(pool)
	profileDeletion := &profileMembershipDeletion{
		notifications: notificationActorDeletion,
		scheduled:     scheduledAccountDeletion,
		instagram:     instagramStorage.privateData,
		now:           time.Now,
	}
	dispatcher := newImageSafetyTransactionalIndexerDispatcher(
		pool,
		logger,
		observer,
		content.notificationLifecycle,
		profileDeletion,
		imageSafetyProjectionKey(cfg.ImageSafety),
		cfg.VideoEnabled,
	)
	departureParticipant := scheduledAccountDeletion.DepartureParticipant()
	profileDepartureParticipant := authCapability.sessionLifecycle.OwnerTransitionParticipant(
		nil,
		composeTransitionParticipants(
			owners.deletionStore.ProfileDepartureParticipant(),
			departureParticipant,
		),
	)
	profileParticipant := func(
		ctx context.Context,
		tx pgx.Tx,
		before ownerlifecycle.Lifecycle,
		after ownerlifecycle.Lifecycle,
	) error {
		if after.State == ownerlifecycle.StateActive {
			return authCapability.sessionLifecycle.ProfileActivationParticipant()(ctx, tx, before, after)
		}
		return profileDepartureParticipant(ctx, tx, before, after)
	}
	service, err := ingestion.NewService(ingestion.ServiceConfig{
		Store: store, Lifecycles: owners.lifecycles,
		ProfileParticipant:  profileParticipant,
		IdentityInvalidator: identityInvalidator,
	})
	if err != nil {
		return nil, fmt.Errorf("tap ingestion service: %w", err)
	}
	projectionWorker, err := ingestion.NewProjectionWorker(ingestion.ProjectionWorkerConfig{
		Store: store, Projector: dispatcher.Project, Observer: observer,
		WorkerID: "appview-tap-projection", PollInterval: cfg.IndexProjectionPollInterval,
		LeaseDuration: cfg.IndexProjectionLeaseDuration, BatchSize: cfg.IndexProjectionBatchSize,
		BackoffMin: cfg.IndexProjectionBackoffMin, BackoffMax: cfg.IndexProjectionBackoffMax,
		Logger: logger,
	})
	if err != nil {
		return nil, fmt.Errorf("tap projection worker: %w", err)
	}
	repair, err := ingestion.NewRepositoryRepair(ingestion.RepositoryRepairConfig{
		Store: store, Ingestor: service, Projector: dispatcher.Project,
	})
	if err != nil {
		return nil, fmt.Errorf("repository repair: %w", err)
	}
	verifier, err := ingestion.NewRepositorySnapshotFetcher(federated.authoritativeDirectory, federated.pdsJSON)
	if err != nil {
		return nil, err
	}
	handler := newIndexRepositoryJobHandler(repositoryTracker, snapshotFetcher, dispatcher, repair, observer)
	if path := os.Getenv("DEV_TAP_REPOS"); cfg.Env == EnvDev && path != "" {
		handler, err = devRepositoryHandler(path, handler)
		if err != nil {
			return nil, fmt.Errorf("dev Tap allowlist: %w", err)
		}
	}
	repositoryWorker, err := ingestion.NewRepositoryWorker(ingestion.RepositoryWorkerConfig{
		Verify:   verifier.VerifyRecord,
		Store:    store,
		Handler:  handler,
		WorkerID: "appview-tap-repository", PollInterval: cfg.IndexRepositoryPollInterval,
		LeaseDuration: cfg.IndexRepositoryLeaseDuration, BatchSize: cfg.IndexRepositoryBatchSize,
		ReconcileLeaseDuration: max(cfg.IndexRepositoryLeaseDuration, ingestion.RepositorySnapshotTimeout+time.Minute),
		BackoffMin:             cfg.IndexRepositoryBackoffMin, BackoffMax: cfg.IndexRepositoryBackoffMax,
		AlertAge: cfg.IndexRepositoryAlertAge, AlertAttempts: cfg.IndexRepositoryAlertAttempts,
		Logger: logger, Observer: observer,
	})
	if err != nil {
		return nil, fmt.Errorf("tap repository worker: %w", err)
	}
	quarantineWorker, err := ingestion.NewQuarantineReplayWorker(ingestion.QuarantineReplayWorkerConfig{
		Store: store,
		Handler: func(ctx context.Context, envelope []byte) (tap.Outcome, error) {
			return store.ReplayEnvelope(ctx, envelope, service)
		},
		WorkerID: "appview-tap-quarantine", PollInterval: cfg.IndexQuarantinePollInterval,
		LeaseDuration:    cfg.IndexQuarantineLeaseDuration,
		OperationTimeout: cfg.IndexQuarantineOperationTimeout,
		BatchSize:        cfg.IndexQuarantineBatchSize, Logger: logger, Observer: observer,
	})
	if err != nil {
		return nil, fmt.Errorf("tap quarantine replay worker: %w", err)
	}
	consumer := tap.NewWSConsumer(tap.WSConsumerConfig{
		URL: cfg.TapWSURL, Ingestor: service,
		AckTimeout: cfg.tapIngestionTimeout(), ReconnectMax: cfg.TapReconnectMax,
		Logger: logger, Observer: observer,
	})
	profileHandler := index.NewImageSafetyBlueskyProfile(pool, imageSafetyProjectionKey(cfg.ImageSafety))
	return &tapDependencies{
		writeIndex: ingestion.NewWriteIndex(store, dispatcher.Project),
		profileProjector: oauthBlueskyProfileProjection{
			handler: profileHandler,
		},
		craftskyProfileProjector: oauthCraftskyProfileProjection{
			handler: index.NewTransactionalCraftskyProfile(pool, logger, profileDeletion),
		},
		projectionWorker: projectionWorker,
		repositoryWorker: repositoryWorker,
		quarantineWorker: quarantineWorker,
		consumer:         tap.WithTelemetry(consumer, repositoryTracker, cfg.Env == EnvProd, observer.ObserveTapRelayLag),
		removeMissingProfile: func(ctx context.Context, tx pgx.Tx, before, after ownerlifecycle.Lifecycle) error {
			if err := profileDeletion.HardDeleteByActor(ctx, tx, after.Owner); err != nil {
				return err
			}
			if _, err := tx.Exec(ctx, `DELETE FROM craftsky_profiles WHERE did=$1`, after.Owner); err != nil {
				return err
			}
			_, err := tx.Exec(ctx, `DELETE FROM bluesky_profiles WHERE did=$1`, after.Owner)
			return err
		},
	}, nil
}
