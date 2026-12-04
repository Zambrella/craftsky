package api_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/middleware"
)

func TestProjectHistoryRequiresAnEligibleExactTarget(t *testing.T) {
	pool, public := publicReadFixture(t)
	ctx := t.Context()
	const maker = "did:plc:public"
	const author = "did:plc:unknown"
	const viewer = "did:plc:hidden"
	const protectedTitle = "PROTECTED_UPDATE_TITLE"
	const hiddenLabel = "Authored hidden link"
	const visibleLabel = "Visible original link"
	const hiddenLink = "https://app.craftsky.social/posts/" + maker + "/project-update"
	const visibleLink = "https://app.craftsky.social/posts/" + maker + "/project-original"
	now := time.Now().UTC().Add(-time.Hour)
	original := seedSearchProject(t, pool, maker, "project-original", "Original project", api.ProjectCraftTypeKnitting, "Visible project title", now)
	update := seedSearchProject(t, pool, maker, "project-update", "Hidden update", api.ProjectCraftTypeKnitting, protectedTitle, now.Add(time.Minute))
	regular := seedPost(t, pool, author, "regular-link", hiddenLabel+" "+visibleLabel, now.Add(2*time.Minute))
	exec := func(statement string, args ...any) {
		t.Helper()
		if _, err := pool.Exec(ctx, statement, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec(`UPDATE craftsky_posts SET publication_order=(EXTRACT(EPOCH FROM created_at)*1000000)::bigint`)
	exec(`UPDATE craftsky_project_posts SET declared_make_uri=$2, declared_previous_uri=$2 WHERE uri=$1`, update, original)
	exec(`INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) SELECT uri,'post',cid,'clear' FROM craftsky_posts`)
	seedModerationOutput(t, pool, "post", maker, update, "hide", now)

	linkFacet := func(start, end int, href string) string {
		return fmt.Sprintf(`{"index":{"byteStart":%d,"byteEnd":%d},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}`, start, end, href)
	}
	hiddenFacet := linkFacet(0, len(hiddenLabel), hiddenLink)
	exec(`UPDATE craftsky_posts SET facets=$2::jsonb WHERE uri=$1`, regular, "["+hiddenFacet+"]")
	exec(`INSERT INTO craftsky_project_link_edges(source_uri,target_uri) VALUES ($1,$2)`, regular, update)

	resolver := fakeResolver{handlesByDID: map[string]syntax.Handle{maker: "public.test", author: "unknown.test"}}
	audiences := []struct {
		name    string
		prefix  string
		viewer  syntax.DID
		handler http.Handler
	}{
		{"member", "/v1/posts/", viewer, api.ProjectHistoryHandler(api.NewPostStore(pool), resolver)},
		{"guest", "/v1/public/posts/", "", api.PublicProjectHistoryHandler(public)},
	}
	checkHistory := func(wantURIs []string, regularVisible bool) {
		t.Helper()
		for _, audience := range audiences {
			request := httptest.NewRequest(http.MethodGet, audience.prefix+maker+"/project-original/project-history", nil)
			request.SetPathValue("did", maker)
			request.SetPathValue("rkey", "project-original")
			if audience.viewer != "" {
				request = request.WithContext(middleware.WithDID(request.Context(), audience.viewer))
			}
			response := httptest.NewRecorder()
			audience.handler.ServeHTTP(response, request)
			body := response.Body.String()
			if response.Code != http.StatusOK || strings.Contains(body, protectedTitle) {
				t.Fatalf("%s history status=%d body=%s", audience.name, response.Code, body)
			}
			var page struct {
				Items []struct {
					Kind string `json:"kind"`
					Post struct {
						URI    string          `json:"uri"`
						Text   string          `json:"text"`
						Facets json.RawMessage `json:"facets"`
					} `json:"post"`
				} `json:"items"`
			}
			if err := json.Unmarshal(response.Body.Bytes(), &page); err != nil {
				t.Fatal(err)
			}
			var gotURIs []string
			for _, item := range page.Items {
				gotURIs = append(gotURIs, item.Post.URI)
				if item.Post.URI == regular && (item.Kind != "linkedPost" || item.Post.Text != hiddenLabel+" "+visibleLabel || !containsJSON(item.Post.Facets, hiddenLink) || !containsJSON(item.Post.Facets, visibleLink)) {
					t.Fatalf("%s linked post lost its authored labels or destinations: %s", audience.name, body)
				}
			}
			if !slices.Equal(gotURIs, wantURIs) {
				t.Fatalf("%s history URIs=%v, want %v", audience.name, gotURIs, wantURIs)
			}
			if !regularVisible && strings.Contains(body, hiddenLink) {
				t.Fatalf("%s history disclosed an ineligible link: %s", audience.name, body)
			}
		}
	}
	checkHistory([]string{original}, false)
	direct, err := public.PublicPost(ctx, author, "regular-link")
	if err != nil || direct.Text != hiddenLabel+" "+visibleLabel || !containsJSON(direct.Facets, hiddenLink) {
		t.Fatalf("regular post should retain its authored label and link even while absent from history: post=%+v, err=%v", direct, err)
	}

	visibleStart := len(hiddenLabel) + 1
	visibleFacet := linkFacet(visibleStart, visibleStart+len(visibleLabel), visibleLink)
	exec(`UPDATE craftsky_posts SET facets=$2::jsonb WHERE uri=$1`, regular, "["+hiddenFacet+","+visibleFacet+"]")
	exec(`INSERT INTO craftsky_project_link_edges(source_uri,target_uri) VALUES ($1,$2)`, regular, original)
	checkHistory([]string{regular, original}, true)
}

func TestProjectHistoryOmitsRepliesBeforePagination(t *testing.T) {
	pool, public := publicReadFixture(t)
	const maker = "did:plc:public"
	const author = "did:plc:unknown"
	const viewer = "did:plc:hidden"
	const protectedText = "PRIVATE_CONVERSATION_REPLY"
	const authoredLabel = "Linked top-level post"
	const authoredLink = "https://app.craftsky.social/posts/" + maker + "/project"
	now := time.Now().UTC().Add(-time.Hour)
	project := seedSearchProject(t, pool, maker, "project", "Project note", api.ProjectCraftTypeKnitting, "Visible project", now)
	parent := seedPost(t, pool, maker, "discussion", "Conversation parent", now.Add(time.Minute))
	regular := seedPost(t, pool, author, "regular-link", authoredLabel, now.Add(2*time.Minute))
	reply := seedReplyPost(t, pool, author, "reply-link", protectedText, parent, parent, now.Add(3*time.Minute))
	seedSearchBlock(t, pool, maker, author)
	if _, err := pool.Exec(t.Context(), `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state)
		SELECT uri,'post',cid,'clear' FROM craftsky_posts`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(t.Context(), `INSERT INTO craftsky_project_link_edges(source_uri,target_uri) VALUES ($1,$3),($2,$3)`, regular, reply, project); err != nil {
		t.Fatal(err)
	}
	facet := fmt.Sprintf(`[{"index":{"byteStart":0,"byteEnd":%d},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}]`, len(authoredLabel), authoredLink)
	if _, err := pool.Exec(t.Context(), `UPDATE craftsky_posts SET facets=$2::jsonb WHERE uri=$1`, regular, facet); err != nil {
		t.Fatal(err)
	}

	resolver := fakeResolver{handlesByDID: map[string]syntax.Handle{maker: "public.test", author: "unknown.test"}}
	for _, audience := range []struct {
		name    string
		viewer  syntax.DID
		handler http.Handler
	}{
		{"member", viewer, api.ProjectHistoryHandler(api.NewPostStore(pool), resolver)},
		{"guest", "", api.PublicProjectHistoryHandler(public)},
	} {
		t.Run(audience.name, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodGet, "/project-history?limit=1", nil)
			request.SetPathValue("did", maker)
			request.SetPathValue("rkey", "project")
			if audience.viewer != "" {
				request = request.WithContext(middleware.WithDID(request.Context(), audience.viewer))
			}
			response := httptest.NewRecorder()
			audience.handler.ServeHTTP(response, request)
			body := response.Body.String()
			if response.Code != http.StatusOK || strings.Contains(body, protectedText) || strings.Contains(body, reply) ||
				!strings.Contains(body, regular) || !strings.Contains(body, authoredLink) {
				t.Fatalf("first history page should show the standalone post and its authored link: status=%d, body=%s", response.Code, body)
			}
		})
	}
}
