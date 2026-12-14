package routes

import (
	"log/slog"

	"social.craftsky/appview/internal/auth"
)

type blueskyConsentRouteBundle struct {
	mux            Registrar
	middleware     v1Middleware
	capability     auth.BlueskyCapabilityChecker
	authorization  auth.BlueskyAuthorizationStarter
	webAppOrigin   string
	allowDevScheme bool
	logger         *slog.Logger
}

func registerBlueskyConsentRoutes(routes blueskyConsentRouteBundle) {
	routes.mux.Handle("GET /v1/projects/bluesky/status", routes.middleware.wrap(
		mustPolicy("GET", "/v1/projects/bluesky/status"), auth.BlueskyStatusHandler(routes.capability)))
	routes.mux.Handle("POST /v1/projects/bluesky/authorization", routes.middleware.wrap(
		mustPolicy("POST", "/v1/projects/bluesky/authorization"),
		auth.BlueskyAuthorizationHandler(routes.authorization, routes.allowDevScheme, routes.webAppOrigin, routes.logger)))
}
