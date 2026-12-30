package routes

import (
	"context"
	"net/http"
	"net/http/httptest"
	"reflect"
	"testing"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/observability"
)

func TestV1RoutePoliciesUseExplicitAccessClasses(t *testing.T) {
	t.Parallel()

	wantOverrides := map[string]AccessClass{
		"GET /v1/public/stats":                              AccessAnonymous,
		"POST /v1/public/feedback/reports":                  AccessAnonymous,
		"POST /v1/public/posts/{did}/{rkey}/reports":        AccessAnonymous,
		"POST /v1/public/collections/{did}/{rkey}/reports":  AccessAnonymous,
		"POST /v1/public/profiles/{handleOrDid}/reports":    AccessAnonymous,
		"GET /v1/public/projects":                           AccessAnonymous,
		"GET /v1/public/challenges/{slug}":                  AccessAnonymous,
		"GET /v1/public/challenges":                         AccessAnonymous,
		"GET /v1/public/search/hashtags/{tag}/posts":        AccessAnonymous,
		"GET /v1/public/profiles/{handleOrDid}/events":      AccessAnonymous,
		"GET /v1/public/events/{did}/{rkey}":                AccessAnonymous,
		"GET /v1/public/profiles/{handleOrDid}/collections": AccessAnonymous,
		"GET /v1/public/collections/{did}/{rkey}":           AccessAnonymous,
		"GET /v1/public/posts/{did}/{rkey}/likes":           AccessAnonymous,
		"GET /v1/public/posts/{did}/{rkey}/reposts":         AccessAnonymous,
		"GET /v1/public/posts/{did}/{rkey}/quotes":          AccessAnonymous,
		"GET /v1/public/search/profiles":                    AccessAnonymous,
		"GET /v1/public/search/posts":                       AccessAnonymous,
		"GET /v1/public/search/advanced":                    AccessAnonymous,
		"GET /v1/public/search/projects":                    AccessAnonymous,
		"GET /v1/public/search/hashtags":                    AccessAnonymous,
		"GET /v1/public/profiles/{handleOrDid}/comments":    AccessAnonymous,
		"GET /v1/public/profiles/{handleOrDid}/reposts":     AccessAnonymous,
		"GET /v1/public/posts/{did}/{rkey}/thread":          AccessAnonymous,

		"GET /v1/public/profiles/{handleOrDid}":                                                  AccessAnonymous,
		"GET /v1/public/profiles/{handleOrDid}/posts":                                            AccessAnonymous,
		"GET /v1/public/profiles/{handleOrDid}/projects":                                         AccessAnonymous,
		"GET /v1/public/posts/{did}/{rkey}/video-captions/{captionCid}":                          AccessAnonymous,
		"GET /v1/public/posts/{did}/{rkey}":                                                      AccessAnonymous,
		"GET /v1/public/posts/{did}/{rkey}/project-history":                                      AccessAnonymous,
		"GET /v1/admin/accounts/{did}/eligibility":                                               AccessModerator,
		"GET /v1/admin/safety/evidence/{evidenceId}/holds":                                       AccessModerator,
		"GET /v1/admin/safety/evidence/{evidenceId}/retention-events":                            AccessModerator,
		"GET /v1/admin/safety/evidence/{evidenceId}/retention-jobs":                              AccessModerator,
		"GET /v1/admin/safety/holds/{holdId}/evidence":                                           AccessModerator,
		"GET /v1/admin/safety/holds/{holdId}/releases":                                           AccessModerator,
		"GET /v1/admin/safety/evidence/capabilities":                                             AccessModerator,
		"GET /v1/admin/safety/evidence/{evidenceId}/accesses":                                    AccessModerator,
		"GET /v1/admin/operators":                                                                AccessModerator,
		"GET /v1/admin/operators/{operatorId}":                                                   AccessModerator,
		"GET /v1/admin/operators/{operatorId}/events":                                            AccessModerator,
		"GET /v1/admin/operations/{operationId}":                                                 AccessModerator,
		"GET /v1/admin/safety/incidents/{incidentReference}/assignments":                         AccessModerator,
		"POST /v1/admin/operators":                                                               AccessModerator,
		"POST /v1/admin/operators/{operatorId}/permission-set":                                   AccessModerator,
		"POST /v1/admin/operators/{operatorId}/disable":                                          AccessModerator,
		"POST /v1/admin/operators/{operatorId}/session-revocations":                              AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/assignments":                        AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/assignments/{assignmentId}/release": AccessModerator,
		"GET /v1/admin/operations":                                                               AccessModerator,
		"GET /v1/admin/moderation/cases/{caseReference}/preview":                                 AccessModerator,
		"GET /v1/admin/moderation/cases/{caseReference}/provenance":                              AccessModerator,
		"GET /v1/admin/accounts/{did}/preview":                                                   AccessModerator,
		"GET /v1/admin/accounts/{did}/moderation":                                                AccessModerator,
		"GET /v1/admin/safety/incidents/{incidentReference}/subjects":                            AccessModerator,
		"GET /v1/admin/safety/incidents/{incidentReference}/reports":                             AccessModerator,
		"GET /v1/admin/safety/incidents/{incidentReference}/information-requests":                AccessModerator,
		"GET /v1/admin/safety/incidents":                                                         AccessModerator,
		"GET /v1/admin/safety/external-intakes":                                                  AccessModerator,
		"GET /v1/admin/safety/external-intakes/{intakeId}":                                       AccessModerator,
		"GET /v1/admin/safety/evidence":                                                          AccessModerator,
		"GET /v1/admin/safety/evidence/{evidenceId}":                                             AccessModerator,
		"GET /v1/admin/safety/holds":                                                             AccessModerator,
		"GET /v1/admin/safety/holds/{holdId}":                                                    AccessModerator,
		"GET /v1/admin/safety/workflows/{workflowId}/events":                                     AccessModerator,
		"GET /v1/admin/safety/incidents/{incidentReference}/events":                              AccessModerator,
		"GET /v1/admin/safety/external-intakes/{intakeId}/correspondence":                        AccessModerator,
		"GET /v1/admin/accounts/{did}/moderation/history":                                        AccessModerator,
		"GET /v1/admin/safety/workflows/{workflowId}":                                            AccessModerator,
		"GET /v1/admin/safety/workflows":                                                         AccessModerator,
		"GET /v1/admin/safety/scans":                                                             AccessModerator,
		"GET /v1/admin/safety/scans/{scanId}":                                                    AccessModerator,
		"POST /v1/admin/moderation/cases":                                                        AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/confirmations":                      AccessModerator,
		"POST /v1/admin/safety/scans/{scanId}/retries":                                           AccessModerator,
		"POST /v1/admin/safety/holds/{holdId}/releases":                                          AccessModerator,
		"POST /v1/admin/safety/workflows/credible-threats/{workflowId}/outcome":                  AccessModerator,
		"GET /v1/admin/auth/csrf":                                                                AccessOperatorLogin,
		"POST /v1/admin/auth/login":                                                              AccessOperatorLogin,
		"POST /v1/admin/auth/logout":                                                             AccessModerator,
		"GET /v1/admin/identity":                                                                 AccessModerator,
		"POST /v1/auth/login":                                                                    AccessAnonymous,
		"POST /v1/auth/registrations":                                                            AccessAnonymous,
		"POST /v1/auth/handoffs/exchange":                                                        AccessAnonymous,
		"POST /v1/auth/handoffs/confirm":                                                         AccessAnonymous,
		"GET /v1/whoami":                                                                         AccessAuthenticatedRecovery,
		"POST /v1/auth/logout":                                                                   AccessAuthenticatedRecovery,
		"DELETE /v1/account-deletion/intents/{jobId}":                                            AccessAuthenticatedRecovery,
		"POST /v1/account-deletions/{jobId}":                                                     AccessAuthenticatedRecovery,
		"GET /v1/dev/media/{name}":                                                               AccessAnonymous,
		"GET /v1/dev/panic":                                                                      AccessAnonymous,
		"POST /v1/dev/moderation/ozone-events":                                                   AccessAnonymous,
		"GET /v1/admin/safety/status":                                                            AccessModerator,
		"GET /v1/admin/safety/incidents/{incidentReference}":                                     AccessModerator,
		"POST /v1/admin/safety/external-intakes":                                                 AccessModerator,
		"POST /v1/admin/safety/external-intakes/{intakeId}/correspondence":                       AccessModerator,
		"POST /v1/admin/safety/external-intakes/{intakeId}/appeal-link":                          AccessModerator,
		"POST /v1/admin/eligibility/reviews":                                                     AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/evidence":                           AccessModerator,
		"POST /v1/admin/moderation/cases/{caseReference}/evidence":                               AccessModerator,
		"POST /v1/admin/safety/evidence/{evidenceId}/access":                                     AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/holds":                              AccessModerator,
		"POST /v1/admin/safety/workflows/intimate-images":                                        AccessModerator,
		"POST /v1/admin/safety/workflows/intimate-images/{workflowId}/outcome":                   AccessModerator,
		"POST /v1/admin/safety/workflows/credible-threats":                                       AccessModerator,
		"POST /v1/admin/safety/workflows/authority-requests":                                     AccessModerator,
		"POST /v1/admin/safety/workflows/authority-requests/{workflowId}/verification":           AccessModerator,
		"POST /v1/admin/safety/workflows/authority-requests/{workflowId}/disclosures":            AccessModerator,
		"POST /v1/admin/safety/workflows/authority-requests/{workflowId}/closure":                AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/csea-classification":                AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/authority-reports":                  AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/information-requests":               AccessModerator,
		"POST /v1/admin/safety/information-requests/{requestId}/response":                        AccessModerator,
		"POST /v1/admin/safety/incidents/{incidentReference}/resolution":                         AccessModerator,
		"GET /v1/admin/moderation/cases":                                                         AccessModerator,
		"GET /v1/admin/moderation/cases/{caseReference}":                                         AccessModerator,
		"POST /v1/admin/moderation/cases/{caseReference}/decisions":                              AccessModerator,
		"POST /v1/admin/moderation/cases/{caseReference}/appeal-confirmations":                   AccessModerator,
		"POST /v1/admin/moderation/cases/{caseReference}/appeal-resolutions":                     AccessModerator,
		"POST /v1/admin/moderation/cases/{caseReference}/effect-changes":                         AccessModerator,
		"POST /v1/admin/moderation/cases/{caseReference}/restorations":                           AccessModerator,
	}

	policies := V1RoutePolicies(EnvDev, Config{
		Env:                    EnvDev,
		EnableDevModeration:    true,
		DevModerationToken:     "configured",
		ModerationAdminEnabled: true,
	})
	for _, policy := range policies {
		key := policy.Method + " " + policy.PathPattern
		want := AccessCurrentMember
		if override, ok := wantOverrides[key]; ok {
			want = override
			delete(wantOverrides, key)
		}
		if !policy.AccessClass.Valid() {
			t.Errorf("%s access class = %d, want one explicit non-zero class", key, policy.AccessClass)
		}
		if policy.AccessClass != want {
			t.Errorf("%s access class = %v, want %v", key, policy.AccessClass, want)
		}
	}
	if len(wantOverrides) != 0 {
		t.Fatalf("missing explicitly classified routes: %v", wantOverrides)
	}
}

func TestV1MiddlewareDispatchesAccessClass(t *testing.T) {
	t.Parallel()

	for _, test := range []struct {
		name        string
		accessClass AccessClass
		rateClass   RateClass
		wantCalls   []string
	}{
		{name: "anonymous auth route", accessClass: AccessAnonymous, rateClass: RateClassAuth, wantCalls: []string{"device", "handler"}},
		{name: "operator login has no consumer device", accessClass: AccessOperatorLogin, rateClass: RateClassAuth, wantCalls: []string{"handler"}},
		{name: "anonymous dev route", accessClass: AccessAnonymous, rateClass: RateClassDevOnly, wantCalls: []string{"handler"}},
		{name: "authenticated recovery", accessClass: AccessAuthenticatedRecovery, rateClass: RateClassRead, wantCalls: []string{"recovery", "device", "handler"}},
		{name: "current member", accessClass: AccessCurrentMember, rateClass: RateClassRead, wantCalls: []string{"ordinary", "device", "member", "handler"}},
		{name: "moderator", accessClass: AccessModerator, rateClass: RateClassRead, wantCalls: []string{"moderator", "handler"}},
		{name: "unspecified fails closed", accessClass: 0, rateClass: RateClassRead, wantCalls: []string{"ordinary", "device", "member", "handler"}},
	} {
		test := test
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()

			var calls []string
			probe := func(name string) func(http.Handler) http.Handler {
				return func(next http.Handler) http.Handler {
					return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
						calls = append(calls, name)
						next.ServeHTTP(w, r)
					})
				}
			}
			mw := v1Middleware{
				authCurrentMember: probe("ordinary"),
				authRecovery:      probe("recovery"),
				deviceID:          probe("device"),
				member:            probe("member"),
				moderator:         probe("moderator"),
				rateLimit:         map[RateClass]func(http.Handler) http.Handler{},
				observer:          observability.New(observability.Config{}),
			}
			handler := mw.wrap(RoutePolicy{
				Method:          http.MethodGet,
				PathPattern:     "/v1/probe",
				RateClass:       test.rateClass,
				BodyKind:        BodyExempt,
				AccessClass:     test.accessClass,
				SuspensionClass: SuspensionAllowed,
			}, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
				calls = append(calls, "handler")
				w.WriteHeader(http.StatusNoContent)
			}))

			response := httptest.NewRecorder()
			handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, "/v1/probe", nil))
			if response.Code != http.StatusNoContent {
				t.Fatalf("status = %d, want 204", response.Code)
			}
			if !reflect.DeepEqual(calls, test.wantCalls) {
				t.Fatalf("middleware calls = %v, want %v", calls, test.wantCalls)
			}
		})
	}
}

func TestAddRoutesRequiresRecoveryAuthenticationContract(t *testing.T) {
	t.Parallel()

	deps := testDeps()
	deps.AuthService = ordinaryOnlyAuthService{}
	defer func() {
		if recovered := recover(); recovered == nil {
			t.Fatal("AddRoutes did not panic for auth service without recovery authentication")
		}
	}()
	AddRoutes(context.Background(), http.NewServeMux(), deps)
}

type ordinaryOnlyAuthService struct{}

func (ordinaryOnlyAuthService) Authenticate(context.Context, string) (auth.AuthInfo, error) {
	return auth.AuthInfo{}, auth.ErrAuthTokenInvalid
}

var _ auth.AuthService = ordinaryOnlyAuthService{}
