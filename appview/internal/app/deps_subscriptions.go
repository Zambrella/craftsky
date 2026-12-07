package app

import (
	"fmt"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/integrations/revenuecat"
	"social.craftsky/appview/internal/integrations/stripe"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/subscriptions"
)

type subscriptionDependencies struct {
	store      *subscriptions.Store
	webhook    http.Handler
	reconciler *subscriptions.Reconciler
	launchPlus *subscriptions.LaunchPlus
}

func newSubscriptionDependencies(pool *pgxpool.Pool, owners *ownerlifecycle.Store, config RevenueCatConfig, httpClient *http.Client, observer *observability.Observer) (*subscriptionDependencies, error) {
	environment := config.environment
	if environment == "" {
		environment = "production"
	}
	dependencies := &subscriptionDependencies{store: subscriptions.NewStoreForEnvironment(pool, environment, observer)}
	if !config.Enabled() || !config.Configured() {
		return dependencies, nil
	}
	if config.stripeSecretKey.Reveal() != "" {
		stripeClient, err := stripe.NewClient(stripe.Config{SecretKey: config.stripeSecretKey.Reveal(), AccountID: config.stripeCheckout.AccountID, Environment: environment, PortalConfigurationID: config.stripePortalConfigurationID}, httpClient)
		if err != nil {
			return nil, err
		}
		if err := dependencies.store.SetWebCheckoutProvider(stripeClient, config.stripeCheckout); err != nil {
			return nil, err
		}
	}
	catalog, err := subscriptions.NewCatalog(subscriptions.CatalogConfig{
		ProjectID:   config.projectID,
		Environment: config.environment,
		AppIDs:      append([]string(nil), config.appIDs...),
		Products:    config.products,
	})
	if err != nil {
		return nil, fmt.Errorf("RevenueCat catalog: %w", err)
	}
	if httpClient == nil {
		httpClient = &http.Client{
			Timeout: config.apiTimeout,
			CheckRedirect: func(*http.Request, []*http.Request) error {
				return http.ErrUseLastResponse
			},
		}
	}
	client, err := revenuecat.NewClient(revenuecat.ClientConfig{
		BaseURL: config.apiBaseURL, APIKey: config.apiKey.Reveal(), ProjectID: config.projectID,
		PageLimit: config.pageLimit, MaxPages: config.maxPages, MaxResponseBytes: config.maxResponseBytes,
	}, httpClient)
	if err != nil {
		return nil, fmt.Errorf("RevenueCat client: %w", err)
	}
	dependencies.store.SetManagementProvider(client)
	dependencies.reconciler = subscriptions.NewReconciler(dependencies.store, client, catalog, config.leaseDuration, time.Now, observer)
	if config.launchPlusEntitlementID != "" {
		dependencies.launchPlus = subscriptions.NewLaunchPlus(dependencies.store, owners, client, catalog, config.launchPlusStartsAt, config.launchPlusEntitlementID, time.Now)
	}
	dependencies.webhook, err = revenuecat.NewWebhookHandler(revenuecat.WebhookConfig{
		Authorization: config.webhookAuthorization.Reveal(), SigningSecret: config.webhookSigningSecret.Reveal(),
		SkipSignatureVerification: !config.webhookRequireSignature,
		BodyLimit:                 config.webhookBodyLimit, IngressDeadline: config.ingressDeadline,
		SignatureTolerance: config.signatureTolerance, Observer: observer,
	}, dependencies.store, time.Now)
	if err != nil {
		return nil, fmt.Errorf("RevenueCat webhook: %w", err)
	}
	return dependencies, nil
}
