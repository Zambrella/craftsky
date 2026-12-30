package routes

import "net/http"

// Anonymous lookups share the admission controls in registerPublicPageRoutes.
func registerMemberChallengeRoutes(mux Registrar, middleware v1Middleware, handler http.Handler) {
	const path = "/v1/challenges"
	mux.Handle("GET "+path, middleware.wrap(mustPolicy("GET", path), handler))
}
