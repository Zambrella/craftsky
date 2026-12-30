package routes

import (
	"context"
	"net/http"
	"reflect"
	"strings"
	"testing"
)

type inventoryRegistrar struct {
	patterns []string
}

func (r *inventoryRegistrar) Handle(pattern string, _ http.Handler) {
	r.patterns = append(r.patterns, pattern)
}

func TestRouteInventoryAndV1PoliciesStayExact(t *testing.T) {
	deps := testDeps()
	deps.Config.EnableDevModeration = true
	deps.Config.DevModerationToken = "inventory-token"
	deps.Config.ModerationAdminEnabled = true
	registrar := &inventoryRegistrar{}

	AddRoutes(context.Background(), registrar, deps)

	want := []string{
		"GET /health",
		"GET /healthz",
		"GET /v1/dev/media/{name}",
		"GET /v1/dev/panic",
		"GET /oauth-client-metadata.json",
		"GET /oauth/client-metadata.json",
		"GET /oauth/jwks.json",
		"GET /oauth/callback",
		"POST /v1/auth/login",
		"POST /v1/auth/registrations",
		"POST /v1/auth/handoffs/exchange",
		"POST /v1/auth/handoffs/confirm",
		"GET /v1/chat/status",
		"POST /v1/chat/authorization",
		"POST /v1/chat/conversations/{id}/messages",
		"PUT /v1/chat/connection",
		"GET /v1/chat/conversations",
		"GET /v1/chat/availability",
		"POST /v1/chat/conversations",
		"GET /v1/chat/conversations/{id}",
		"GET /v1/chat/conversations/{id}/details",
		"GET /v1/chat/conversations/{id}/messages",
		"DELETE /v1/chat/conversations/{id}/messages/{messageId}",
		"PUT /v1/chat/conversations/{id}/messages/{messageId}/reaction",
		"GET /v1/chat/operations/{operationId}",
		"PUT /v1/chat/conversations/{id}/read",
		"PUT /v1/chat/read",
		"POST /v1/chat/conversations/{id}/accept",
		"PUT /v1/chat/conversations/{id}/mute",
		"DELETE /v1/chat/conversations/{id}/mute",
		"POST /v1/chat/conversations/{id}/leave",
		"POST /v1/chat/reports",
		"GET /v1/chat/unread-counts",
		"PUT /v1/chat/incoming-policy",
		"GET /v1/chat/incoming-policy",
		"GET /v1/chat/push-preferences",
		"PUT /v1/chat/push-preferences",
		"GET /v1/chat/notification-preferences",
		"PUT /v1/chat/notification-preferences",
		"POST /v1/chat/sync",
		"GET /v1/chat/notification-opens/{reference}",
		"GET /v1/projects/bluesky/status",
		"POST /v1/projects/bluesky/authorization",
		"GET /v1/admin/auth/csrf",
		"POST /v1/admin/auth/login",
		"POST /v1/admin/auth/logout",
		"GET /oauth/admin/callback",
		"GET /oauth/admin/client-metadata.json",
		"GET /oauth/admin/jwks.json",
		"GET /admin",
		"GET /admin/",
		"GET /v1/moderation/standing",
		"GET /v1/moderation/history",
		"GET /v1/moderation/history/{caseReference}",
		"GET /v1/admin/identity",
		"GET /v1/admin/safety/status",
		"GET /v1/admin/safety/incidents/{incidentReference}",
		"POST /v1/admin/safety/external-intakes",
		"POST /v1/admin/safety/external-intakes/{intakeId}/correspondence",
		"POST /v1/admin/safety/external-intakes/{intakeId}/appeal-link",
		"POST /v1/admin/eligibility/reviews",
		"POST /v1/admin/safety/incidents/{incidentReference}/evidence",
		"POST /v1/admin/moderation/cases/{caseReference}/evidence",
		"POST /v1/admin/safety/evidence/{evidenceId}/access",
		"POST /v1/admin/safety/incidents/{incidentReference}/holds",
		"POST /v1/admin/safety/workflows/intimate-images",
		"POST /v1/admin/safety/workflows/intimate-images/{workflowId}/outcome",
		"POST /v1/admin/safety/workflows/credible-threats",
		"POST /v1/admin/safety/workflows/credible-threats/{workflowId}/outcome",
		"POST /v1/admin/safety/workflows/authority-requests",
		"POST /v1/admin/safety/workflows/authority-requests/{workflowId}/verification",
		"POST /v1/admin/safety/workflows/authority-requests/{workflowId}/disclosures",
		"POST /v1/admin/safety/workflows/authority-requests/{workflowId}/closure",
		"POST /v1/admin/safety/incidents/{incidentReference}/csea-classification",
		"POST /v1/admin/safety/incidents/{incidentReference}/authority-reports",
		"POST /v1/admin/safety/incidents/{incidentReference}/information-requests",
		"POST /v1/admin/safety/information-requests/{requestId}/response",
		"POST /v1/admin/safety/incidents/{incidentReference}/resolution",
		"GET /v1/admin/moderation/cases",
		"GET /v1/admin/moderation/cases/{caseReference}",
		"POST /v1/admin/moderation/cases/{caseReference}/decisions",
		"POST /v1/admin/moderation/cases/{caseReference}/appeal-confirmations",
		"POST /v1/admin/moderation/cases/{caseReference}/appeal-resolutions",
		"POST /v1/admin/moderation/cases/{caseReference}/effect-changes",
		"POST /v1/admin/moderation/cases/{caseReference}/restorations",
		"GET /v1/admin/safety/evidence/{evidenceId}/holds",
		"GET /v1/admin/safety/evidence/{evidenceId}/retention-events",
		"GET /v1/admin/safety/evidence/{evidenceId}/retention-jobs",
		"GET /v1/admin/safety/holds/{holdId}/evidence",
		"GET /v1/admin/safety/holds/{holdId}/releases",
		"GET /v1/admin/safety/evidence/capabilities",
		"GET /v1/admin/safety/evidence/{evidenceId}/accesses",
		"GET /v1/admin/operators",
		"GET /v1/admin/operators/{operatorId}",
		"GET /v1/admin/operators/{operatorId}/events",
		"GET /v1/admin/safety/incidents/{incidentReference}/assignments",
		"GET /v1/admin/accounts/{did}/eligibility",
		"GET /v1/admin/operations",
		"GET /v1/admin/operations/{operationId}",
		"GET /v1/admin/moderation/cases/{caseReference}/preview",
		"GET /v1/admin/moderation/cases/{caseReference}/provenance",
		"GET /v1/admin/accounts/{did}/preview",
		"GET /v1/admin/accounts/{did}/moderation",
		"GET /v1/admin/safety/incidents/{incidentReference}/subjects",
		"GET /v1/admin/safety/incidents/{incidentReference}/reports",
		"GET /v1/admin/safety/incidents/{incidentReference}/information-requests",
		"GET /v1/admin/safety/incidents",
		"GET /v1/admin/safety/external-intakes",
		"GET /v1/admin/safety/external-intakes/{intakeId}",
		"GET /v1/admin/safety/evidence",
		"GET /v1/admin/safety/evidence/{evidenceId}",
		"GET /v1/admin/safety/holds",
		"GET /v1/admin/safety/holds/{holdId}",
		"GET /v1/admin/safety/workflows/{workflowId}/events",
		"GET /v1/admin/safety/incidents/{incidentReference}/events",
		"GET /v1/admin/safety/external-intakes/{intakeId}/correspondence",
		"GET /v1/admin/accounts/{did}/moderation/history",
		"GET /v1/admin/safety/workflows/{workflowId}",
		"GET /v1/admin/safety/workflows",
		"GET /v1/admin/safety/scans",
		"GET /v1/admin/safety/scans/{scanId}",
		"POST /v1/admin/operators",
		"POST /v1/admin/operators/{operatorId}/permission-set",
		"POST /v1/admin/operators/{operatorId}/disable",
		"POST /v1/admin/operators/{operatorId}/session-revocations",
		"POST /v1/admin/safety/incidents/{incidentReference}/assignments",
		"POST /v1/admin/safety/incidents/{incidentReference}/assignments/{assignmentId}/release",
		"POST /v1/admin/moderation/cases",
		"POST /v1/admin/safety/incidents/{incidentReference}/confirmations",
		"POST /v1/admin/safety/scans/{scanId}/retries",
		"POST /v1/admin/safety/holds/{holdId}/releases",

		"POST /v1/blobs/images/authorization",
		"POST /v1/blobs/videos/{jobId}/cancel",
		"POST /v1/blobs/videos/{jobId}/status",
		"POST /v1/blobs/videos/authorization",
		"GET /v1/blobs/videos/limits",
		"GET /v1/whoami",
		"GET /v1/facets/mentions",
		"GET /v1/facets/mentions/resolve",
		"GET /v1/facets/hashtags",
		"GET /v1/projects",
		"GET /v1/search/hashtags/{tag}/posts",
		"GET /v1/search/suggestions",
		"GET /v1/search/hashtags",
		"GET /v1/search/profiles",
		"GET /v1/search/posts",
		"GET /v1/search/advanced",
		"GET /v1/search/projects",
		"GET /v1/search/hashtags/top",
		"GET /v1/search/recent",
		"POST /v1/search/recent",
		"DELETE /v1/search/recent/{id}",
		"POST /v1/auth/logout",
		"POST /v1/account-deletion/intents",
		"DELETE /v1/account-deletion/intents/{jobId}",
		"POST /v1/account-deletions/{jobId}",
		"GET /v1/subscriptions/access",
		"PUT /v1/billing/account",
		"GET /v1/billing/account",
		"GET /v1/billing/web-prices",
		"POST /v1/billing/reconciliation",
		"POST /v1/billing/web-checkout",
		"POST /v1/billing/web-paywall",
		"POST /v1/billing/web-checkout/cancel",
		"POST /v1/billing/web-management",
		"POST /v1/migrations/instagram/verifications",
		"GET /v1/migrations/instagram/verifications/current",
		"GET /v1/migrations/instagram/verifications/{verificationId}",
		"DELETE /v1/migrations/instagram/verifications/{verificationId}",
		"POST /v1/migrations/instagram/verifications/{verificationId}/confirm",
		"POST /v1/migrations/instagram/post-imports/lookup",
		"GET /v1/migrations/instagram/account",
		"DELETE /v1/migrations/instagram/account",
		"PATCH /v1/migrations/instagram/settings",
		"POST /v1/migrations/instagram/imports",
		"GET /v1/migrations/instagram/imports",
		"GET /v1/migrations/instagram/imports/{importId}",
		"PATCH /v1/migrations/instagram/imports/{importId}",
		"DELETE /v1/migrations/instagram/imports/{importId}",
		"GET /v1/migrations/instagram/suggestions",
		"POST /v1/migrations/instagram/suggestions/{suggestionId}/accept",
		"DELETE /v1/migrations/instagram/suggestions/{suggestionId}",
		"GET /v1/onboarding/status",
		"POST /v1/onboarding/completion",
		"GET /v1/account/eligibility",
		"GET /v1/profiles/recent",
		"GET /v1/profiles/{handleOrDid}",
		"GET /v1/profiles/me",
		"GET /v1/profiles/me/follower-growth",
		"GET /v1/profiles/me/followers",
		"GET /v1/profiles/me/following",
		"GET /v1/profiles/{handleOrDid}/followers",
		"GET /v1/profiles/{handleOrDid}/following",
		"PUT /v1/profiles/me",
		"PUT /v1/profiles/me/customisation",
		"GET /v1/profiles/{handleOrDid}/mutual-followers",
		"POST /v1/profiles/{handleOrDid}/follows",
		"DELETE /v1/profiles/{handleOrDid}/follows",
		"POST /v1/profiles/{handleOrDid}/mutes",
		"DELETE /v1/profiles/{handleOrDid}/mutes",
		"POST /v1/profiles/{handleOrDid}/blocks",
		"DELETE /v1/profiles/{handleOrDid}/blocks",
		"GET /v1/profiles/me/mutes",
		"GET /v1/profiles/me/blocks",
		"POST /v1/profile-links/{did}/{rkey}/reports",
		"POST /v1/profiles/{handleOrDid}/reports",
		"PUT /v1/profiles/me/business",
		"DELETE /v1/profiles/me/business",
		"GET /v1/profiles/{handleOrDid}/events",
		"POST /v1/events",
		"GET /v1/events",
		"GET /v1/events/{did}/{rkey}",
		"PUT /v1/events/{did}/{rkey}",
		"DELETE /v1/events/{did}/{rkey}",
		"POST /v1/events/{did}/{rkey}/reports",
		"GET /v1/public/stats",
		"GET /v1/public/challenges",
		"GET /v1/public/challenges/{slug}",
		"GET /v1/public/profiles/{handleOrDid}",
		"GET /v1/public/profiles/{handleOrDid}/posts",
		"GET /v1/public/profiles/{handleOrDid}/projects",
		"GET /v1/public/posts/{did}/{rkey}",
		"GET /v1/public/projects",
		"GET /v1/public/search/hashtags/{tag}/posts",
		"GET /v1/public/profiles/{handleOrDid}/events",
		"GET /v1/public/events/{did}/{rkey}",
		"GET /v1/public/posts/{did}/{rkey}/likes",
		"GET /v1/public/posts/{did}/{rkey}/reposts",
		"GET /v1/public/posts/{did}/{rkey}/quotes",
		"GET /v1/public/search/profiles",
		"GET /v1/public/search/posts",
		"GET /v1/public/search/advanced",
		"GET /v1/public/search/projects",
		"GET /v1/public/search/hashtags",
		"GET /v1/public/profiles/{handleOrDid}/comments",
		"GET /v1/public/profiles/{handleOrDid}/reposts",
		"GET /v1/public/posts/{did}/{rkey}/thread",
		"GET /v1/public/profiles/{handleOrDid}/collections",
		"GET /v1/public/collections/{did}/{rkey}",

		"GET /v1/public/posts/{did}/{rkey}/video-captions/{captionCid}",
		"GET /v1/public/posts/{did}/{rkey}/project-history",
		"POST /v1/public/feedback/reports",
		"POST /v1/public/posts/{did}/{rkey}/reports",
		"POST /v1/public/collections/{did}/{rkey}/reports",
		"POST /v1/public/profiles/{handleOrDid}/reports",
		"GET /v1/preferences/logged-out-visibility",
		"PUT /v1/preferences/logged-out-visibility",
		"GET /v1/feed/timeline",
		"GET /v1/feed/extended-network",
		"GET /v1/notifications",
		"GET /v1/notifications/new-count",
		"POST /v1/notifications/seen",
		"GET /v1/notifications/preferences",
		"PATCH /v1/notifications/preferences",
		"GET /v1/languages/preferences",
		"PUT /v1/languages/preferences",
		"POST /v1/languages/preferences/initialize",
		"POST /v1/notifications/devices",
		"DELETE /v1/notifications/devices/{accountSubscriptionId}",
		"GET /v1/challenges",
		"GET /v1/home/feed-preferences",
		"PUT /v1/home/feed-preferences",
		"POST /v1/blobs/images",
		"PUT /v1/scheduled-post-media/{mediaId}",
		"GET /v1/scheduled-post-media/{mediaId}",
		"DELETE /v1/scheduled-post-media/{mediaId}",
		"POST /v1/scheduled-posts",
		"GET /v1/scheduled-posts",
		"GET /v1/scheduled-posts/{id}",
		"PUT /v1/scheduled-posts/{id}",
		"DELETE /v1/scheduled-posts/{id}",
		"POST /v1/scheduled-posts/{id}/publication",
		"POST /v1/posts",
		"GET /v1/posts/{did}/{rkey}",
		"GET /v1/posts/{did}/{rkey}/project-history",
		"GET /v1/posts/{did}/{rkey}/project-link-target",
		"GET /v1/posts/{did}/{rkey}/project-update-source",
		"GET /v1/profiles/me/project-suggestions",
		"GET /v1/posts/{did}/{rkey}/edit",
		"PATCH /v1/posts/{did}/{rkey}",
		"GET /v1/posts/{did}/{rkey}/video-captions/{captionCid}",
		"POST /v1/posts/{did}/{rkey}/saves",
		"DELETE /v1/posts/{did}/{rkey}/saves",
		"GET /v1/profiles/me/pins",
		"PUT /v1/posts/{did}/{rkey}/pin",
		"DELETE /v1/posts/{did}/{rkey}/pin",
		"GET /v1/saved-posts",
		"GET /v1/saved-post-folders",
		"POST /v1/saved-post-folders",
		"PATCH /v1/saved-post-folders/{folderId}",
		"DELETE /v1/saved-post-folders/{folderId}",
		"GET /v1/posts/{did}/{rkey}/replies",
		"GET /v1/posts/{did}/{rkey}/comments",
		"GET /v1/posts/{did}/{rkey}/likes",
		"POST /v1/posts/{did}/{rkey}/likes",
		"DELETE /v1/posts/{did}/{rkey}/likes",
		"GET /v1/posts/{did}/{rkey}/reposts",
		"POST /v1/posts/{did}/{rkey}/reposts",
		"DELETE /v1/posts/{did}/{rkey}/reposts",
		"GET /v1/posts/{did}/{rkey}/quotes",
		"DELETE /v1/posts/{did}/{rkey}",
		"GET /v1/profiles/{handleOrDid}/collections",
		"GET /v1/collections/{did}/{rkey}",
		"POST /v1/collections",
		"POST /v1/collections/{did}/{rkey}/publication",
		"PUT /v1/collections/{did}/{rkey}",

		"DELETE /v1/collections/{did}/{rkey}",
		"POST /v1/posts/{did}/{rkey}/reports",
		"POST /v1/collections/{did}/{rkey}/reports",
		"POST /v1/dev/moderation/ozone-events",
		"GET /v1/profiles/{handleOrDid}/posts",
		"GET /v1/profiles/{handleOrDid}/projects",
		"GET /v1/profiles/{handleOrDid}/comments",
		"GET /v1/profiles/{handleOrDid}/reposts",
		"POST /v1/profile-link-previews",
		"POST /v1/link-previews",
		"/",
	}
	if !reflect.DeepEqual(registrar.patterns, want) {
		t.Fatalf("route inventory changed\n got: %#v\nwant: %#v", registrar.patterns, want)
	}

	registeredV1 := make(map[string]int)
	for _, pattern := range registrar.patterns {
		parts := strings.SplitN(pattern, " ", 2)
		if len(parts) == 2 && strings.HasPrefix(parts[1], "/v1/") {
			registeredV1[pattern]++
		}
	}
	policyV1 := make(map[string]int)
	for _, policy := range V1RoutePolicies(deps.Config.Env, deps.Config) {
		policyV1[policy.Method+" "+policy.PathPattern]++
	}
	if !reflect.DeepEqual(registeredV1, policyV1) {
		t.Fatalf("registered v1 inventory and central policies differ\nregistered: %#v\npolicies: %#v", registeredV1, policyV1)
	}
	for pattern, count := range registeredV1 {
		if count != 1 {
			t.Errorf("v1 route %s registered %d times", pattern, count)
		}
	}
	for pattern, count := range policyV1 {
		if count != 1 {
			t.Errorf("v1 route %s has %d policies", pattern, count)
		}
	}

	mux := http.NewServeMux()
	AddRoutes(context.Background(), mux, deps)
	for _, policy := range V1RoutePolicies(deps.Config.Env, deps.Config) {
		policy := policy
		t.Run(policy.Method+" "+policy.PathPattern, func(t *testing.T) {
			if !policy.RateClass.Valid() || !policy.BodyKind.Valid() || !policy.AccessClass.Valid() || !policy.SuspensionClass.Valid() {
				t.Fatalf("invalid route policy metadata: %+v", policy)
			}
			request, err := http.NewRequest(policy.Method, concretePolicyPath(policy.PathPattern), nil)
			if err != nil {
				t.Fatal(err)
			}
			_, pattern := mux.Handler(request)
			wantPattern := policy.Method + " " + policy.PathPattern
			if pattern != wantPattern {
				t.Fatalf("concrete route matched %q, want %q", pattern, wantPattern)
			}
		})
	}
}
