package routes

import (
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/api"
)

func registerHomeFeedPreferenceRoutes(mux Registrar, middleware v1Middleware, pool *pgxpool.Pool) {
	handler := api.HomeFeedPreferencesHandler(pool)
	mux.Handle("GET /v1/home/feed-preferences", middleware.wrap(mustPolicy("GET", "/v1/home/feed-preferences"), handler))
	mux.Handle("PUT /v1/home/feed-preferences", middleware.wrap(mustPolicy("PUT", "/v1/home/feed-preferences"), handler))
}
