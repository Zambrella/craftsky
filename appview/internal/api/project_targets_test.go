package api_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/middleware"
)

func TestProjectComposerTargetsUseCurrentDetailsAndExactDestinations(t *testing.T) {
	pool, _ := publicReadFixture(t)
	ctx := t.Context()
	const owner syntax.DID = "did:plc:public"
	const other syntax.DID = "did:plc:unknown"
	const craft = "social.craftsky.feed.defs#knitting"
	publication := time.Date(2026, 12, 4, 12, 0, 0, 0, time.UTC)
	rootKey := syntax.NewTIDFromTime(publication, 0).String()
	updateKey := syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String()
	root := syntax.ATURI(seedPost(t, pool, owner.String(), rootKey, "early note", publication))
	update := syntax.ATURI(seedPost(t, pool, owner.String(), updateKey, "recent note", publication.Add(time.Hour)))
	separate := seedPost(t, pool, other.String(), updateKey, "another author's post", publication.Add(time.Hour))
	for _, uri := range []string{root.String(), update.String(), separate} {
		seedProjectMaterialization(t, pool, uri, craft, "")
	}
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state)
		SELECT uri,'post',cid,'clear' FROM craftsky_posts`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts
		SET declared_make_uri=$1,declared_previous_uri=$1,common_title=E' \t\n ',
		    raw_project=jsonb_set(raw_project,'{common,patterns}', '[{"name":"River Socks"}]')
		WHERE uri=$2`, root, update); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET images='[{"cid":"bafkimage","mime":"image/jpeg","size":42,"alt":"River socks"}]' WHERE uri=$1`, update); err != nil {
		t.Fatal(err)
	}
	store := api.NewPostStore(pool)
	exact, err := store.ReadProjectLinkTarget(ctx, root, other)
	if err != nil || exact.PostRef.URI != root || exact.DisplayName != "Knitting project · 4 Dec" || exact.Post != nil {
		t.Fatalf("exact project link target = %+v, error = %v", exact, err)
	}
	matches, cursor, err := store.ListProjectSuggestions(ctx, owner, "river", 20, "", false)
	if err != nil || len(matches) != 1 || matches[0].PostRef.URI != update || matches[0].DisplayName != "River Socks" || cursor != "" {
		t.Fatalf("project suggestions = %+v, cursor = %q, error = %v", matches, cursor, err)
	}
	t.Run("optional post preview", func(t *testing.T) {
		for _, query := range []string{"q=river", "q=river&includePost=false", "q=river&includePost=true"} {
			response := readProjectSuggestions(store, owner, query)
			var page struct {
				Items  []api.ProjectTarget `json:"items"`
				Cursor string              `json:"cursor"`
			}
			if err := json.Unmarshal(response.Body.Bytes(), &page); response.Code != http.StatusOK || err != nil || len(page.Items) != 1 || page.Cursor != "" {
				t.Fatalf("project suggestion response for %q: status=%d body=%s error=%v", query, response.Code, response.Body, err)
			}
			item := page.Items[0]
			if item.PostRef == nil || item.PostRef.URI != update || item.Thumbnail == nil || item.Thumbnail.Alt != "River socks" {
				t.Fatalf("unexpected current project or thumbnail: %+v", item)
			}
			if !strings.HasSuffix(query, "=true") {
				if item.Post != nil || strings.Contains(response.Body.String(), `"post":`) {
					t.Fatalf("preview should omit the post key for %q: %s", query, response.Body)
				}
				continue
			}
			post := item.Post
			if post == nil || post.URI != update.String() || post.CID != "bafycid" || post.Text != "recent note" ||
				post.Author.DID != owner.String() || post.Author.Handle != "public.test" || post.Project == nil ||
				len(post.Images) != 1 || post.Images[0].Thumb != item.Thumbnail.Thumb {
				t.Fatalf("expected the current saved-card fields: %s", response.Body)
			}
		}
	})
	if err := api.ValidateProjectUpdateSource(ctx, pool, other, api.ProjectUpdateSource{MakeURI: root, PreviousURI: update}, false); !errors.Is(err, api.ErrProjectUpdateSourceUnavailable) {
		t.Fatalf("foreign source validation = %v", err)
	}

	var reads int
	read := func(_ context.Context, actor syntax.DID, key syntax.RecordKey, generation int64, session string) (json.RawMessage, syntax.CID, error) {
		reads++
		if actor != owner || key.String() != updateKey || generation != 1 || session != "owner-session" {
			t.Fatalf("unexpected authoritative read for %s/%s, generation %d", actor, key, generation)
		}
		return json.RawMessage(`{"text":"old text","images":[{"private":"old attachment"}],"project":{"common":{"craftType":"` + craft + `"},"future":{"extension":true},"update":{"makeUri":"` + root.String() + `"}}}`), "cid-update", nil
	}
	request := func(actor syntax.DID) *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodGet, "/v1/posts/"+owner.String()+"/"+rootKey+"/project-update-source", nil)
		r.SetPathValue("did", owner.String())
		r.SetPathValue("rkey", rootKey)
		requestContext := middleware.WithDID(r.Context(), actor)
		requestContext = middleware.WithOwnerGeneration(requestContext, 1)
		requestContext = middleware.WithOAuthSessionID(requestContext, "owner-session")
		w := httptest.NewRecorder()
		api.ProjectUpdateSourceHandler(store, read).ServeHTTP(w, r.WithContext(requestContext))
		return w
	}
	if denied := request(other); denied.Code != http.StatusNotFound || reads != 0 {
		t.Fatalf("foreign source response = %d, authoritative reads = %d", denied.Code, reads)
	}
	accepted := request(owner)
	var seed api.ProjectUpdateSeed
	if err := json.Unmarshal(accepted.Body.Bytes(), &seed); accepted.Code != http.StatusOK || err != nil || reads != 1 || seed.Update.PreviousURI != update || seed.Update.MakeURI != root {
		t.Fatalf("project update source status %d: %s, reads = %d, error = %v", accepted.Code, accepted.Body, reads, err)
	}
	if body := accepted.Body.String(); strings.Contains(body, "old attachment") || strings.Contains(body, "old text") || !strings.Contains(string(seed.Project), `"extension":true`) || strings.Contains(string(seed.Project), `"update"`) {
		t.Fatalf("unexpected structured seed: %s", body)
	}
	if strings.Contains(accepted.Body.String(), `"post":`) {
		t.Fatalf("update source should omit the post preview: %s", accepted.Body)
	}
	if _, err := pool.Exec(ctx, `UPDATE image_subject_states SET visibility_state='blocked' WHERE subject_uri=$1`, update); err != nil {
		t.Fatal(err)
	}
	profile, err := api.NewProfileStore(pool).Read(ctx, owner.String(), other.String())
	if err != nil || profile.ProjectCount == nil || *profile.ProjectCount != 0 {
		t.Fatalf("make with a blocked current update should contribute zero to profile count: %+v: %v", profile, err)
	}
}

func readProjectSuggestions(store *api.PostStore, owner syntax.DID, query string) *httptest.ResponseRecorder {
	request := httptest.NewRequest(http.MethodGet, "/v1/profiles/me/project-suggestions?"+query, nil)
	response := httptest.NewRecorder()
	api.ProjectSuggestionsHandler(store).ServeHTTP(response, request.WithContext(middleware.WithDID(request.Context(), owner)))
	return response
}

func TestProjectSuggestionsRejectInvalidPostProjection(t *testing.T) {
	for _, query := range []string{"includePost=", "includePost=yes", "includePost=true&includePost=false"} {
		response := readProjectSuggestions(nil, "did:plc:public", query)
		if response.Code != http.StatusBadRequest || !strings.Contains(response.Body.String(), `"error":"invalid_request"`) {
			t.Fatalf("invalid project suggestion option %q: status=%d body=%s", query, response.Code, response.Body)
		}
	}
}

func TestProjectComposerOmitsWarnedTargetsAndHistoryLinks(t *testing.T) {
	pool, public := publicReadFixture(t)
	ctx := t.Context()
	const owner = "did:plc:public"
	const author = "did:plc:unknown"
	const protectedTitle = "WARNED_PROJECT_TITLE"
	const protectedImageAlt = "WARNED_PROJECT_IMAGE"
	const authoredLabel = "My own link label"
	const authoredLink = "https://app.craftsky.social/posts/" + owner + "/warned-now"
	now := time.Now().UTC().Add(-time.Hour)
	root := seedSearchProject(t, pool, owner, "warned-earlier", "Older snapshot", api.ProjectCraftTypeKnitting, "Previous title", now)
	clear := seedSearchProject(t, pool, owner, "clear", "Separate project", api.ProjectCraftTypeKnitting, "Visible title", now.Add(time.Minute))
	warned := seedSearchProject(t, pool, owner, "warned-now", "Newest snapshot", api.ProjectCraftTypeKnitting, protectedTitle, now.Add(2*time.Minute))
	regular := seedPost(t, pool, author, "ordinary-link", authoredLabel, now.Add(3*time.Minute))
	exec := func(statement string, args ...any) {
		t.Helper()
		if _, err := pool.Exec(ctx, statement, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec(`UPDATE craftsky_posts SET publication_order=(EXTRACT(EPOCH FROM created_at)*1000000)::bigint`)
	exec(`UPDATE craftsky_project_posts SET declared_make_uri=$2,declared_previous_uri=$2 WHERE uri=$1`, warned, root)
	exec(`UPDATE craftsky_posts SET images=$2::jsonb WHERE uri=$1`, warned,
		`[{"cid":"bafkimage","mime":"image/jpeg","size":42,"alt":"`+protectedImageAlt+`"}]`)
	exec(`INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state)
		SELECT uri,'post',cid,'clear' FROM craftsky_posts`)
	seedModerationOutput(t, pool, "post", owner, warned, "warn", now)
	linkFacet := fmt.Sprintf(`[{"index":{"byteStart":0,"byteEnd":%d},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}]`, len(authoredLabel), authoredLink)
	exec(`UPDATE craftsky_posts SET facets=$2::jsonb WHERE uri=$1`, regular, linkFacet)
	exec(`INSERT INTO craftsky_project_link_edges(source_uri,target_uri) VALUES ($1,$2)`, regular, warned)
	store := api.NewPostStore(pool)

	t.Run("exact target", func(t *testing.T) {
		request := httptest.NewRequest(http.MethodGet, "/project-link-target", nil)
		request.SetPathValue("did", owner)
		request.SetPathValue("rkey", "warned-now")
		response := httptest.NewRecorder()
		api.ProjectLinkTargetHandler(store).ServeHTTP(response, request.WithContext(middleware.WithDID(request.Context(), author)))
		body := response.Body.String()
		if response.Code != http.StatusNotFound || strings.Contains(body, protectedTitle) || strings.Contains(body, protectedImageAlt) {
			t.Fatalf("warned lookup should omit the title and thumbnail: status=%d, body=%s", response.Code, body)
		}
	})
	t.Run("picker", func(t *testing.T) {
		matches, cursor, err := store.ListProjectSuggestions(ctx, owner, "", 1, "", false)
		if err != nil || len(matches) != 1 || matches[0].PostRef.URI.String() != clear || cursor != "" {
			t.Fatalf("picker should omit the warned current snapshot before paging and preserve the separate make: matches=%+v cursor=%q err=%v", matches, cursor, err)
		}
		response := readProjectSuggestions(store, owner, "includePost=true&limit=1")
		var page struct {
			Items  []api.ProjectTarget `json:"items"`
			Cursor string              `json:"cursor"`
		}
		body := response.Body.String()
		if err := json.Unmarshal(response.Body.Bytes(), &page); response.Code != http.StatusOK || err != nil ||
			len(page.Items) != 1 || page.Items[0].Post == nil || page.Items[0].Post.URI != clear || page.Cursor != "" ||
			strings.Contains(body, protectedTitle) || strings.Contains(body, protectedImageAlt) {
			t.Fatalf("picker preview should omit the warned current snapshot before paging: status=%d body=%s error=%v", response.Code, body, err)
		}
	})
	t.Run("history and authored link", func(t *testing.T) {
		items, _, err := store.ReadProjectHistory(ctx, syntax.ATURI(root), author, 5, "")
		if err != nil || len(items) != 1 || items[0].Kind != "projectUpdate" || items[0].Post.URI != warned ||
			items[0].Post.ModerationWarningKind == nil {
			t.Fatalf("member history should retain the warned update with its warning and omit the link association: items=%+v err=%v", items, err)
		}
		post, err := public.PublicPost(ctx, author, "ordinary-link")
		if err != nil || post.Text != authoredLabel || !containsJSON(post.Facets, authoredLink) {
			t.Fatalf("standalone authored label and destination should remain: post=%+v err=%v", post, err)
		}
	})
	seedModerationOutput(t, pool, "account", owner, "", "warn", now)
	if matches, _, err := store.ListProjectSuggestions(ctx, owner, "", 1, "", false); err != nil || len(matches) != 0 {
		t.Fatalf("account warning should also suppress project suggestions: matches=%+v err=%v", matches, err)
	}
}

func TestProjectDiscoveryPaginationGroupsBeforeApplyingTheLimit(t *testing.T) {
	pool, public := publicReadFixture(t)
	ctx := t.Context()
	const owner syntax.DID = "did:plc:public"
	const craft = "social.craftsky.feed.defs#knitting"
	now := time.Now().UTC().Add(-time.Hour)
	current := make(map[string]bool)
	for i := range 12 {
		at := now.Add(time.Duration(i) * time.Minute)
		root := seedPost(t, pool, owner.String(), syntax.NewTIDFromTime(at, 0).String(), "Root socks", at)
		updateAt := at.Add(30 * time.Second)
		update := seedPost(t, pool, owner.String(), syntax.NewTIDFromTime(updateAt, 0).String(), "Current socks", updateAt)
		seedProjectMaterialization(t, pool, root, craft, fmt.Sprintf("Socks %d", i))
		seedProjectMaterialization(t, pool, update, craft, fmt.Sprintf("Socks %d", i))
		if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET declared_make_uri=$1,declared_previous_uri=$1 WHERE uri=$2`, root, update); err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET publication_order=$2 WHERE uri=$1`, update, updateAt.UnixMicro()); err != nil {
			t.Fatal(err)
		}
		current[update] = true
	}
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state)
		SELECT uri,'post',cid,'clear' FROM craftsky_posts`); err != nil {
		t.Fatal(err)
	}
	t.Run("picker projection preserves pagination", func(t *testing.T) {
		store := api.NewPostStore(pool)
		first, cursor, err := store.ListProjectSuggestions(ctx, owner, "socks", 1, "", false)
		if err != nil || len(first) != 1 || cursor == "" || first[0].Post != nil {
			t.Fatalf("default project suggestions: items=%+v cursor=%q error=%v", first, cursor, err)
		}
		preview, previewCursor, err := store.ListProjectSuggestions(ctx, owner, "socks", 1, "", true)
		if err != nil || len(preview) != 1 || preview[0].Post == nil || preview[0].Post.URI != first[0].PostRef.URI.String() || previewCursor != cursor {
			t.Fatalf("same page with post previews: items=%+v cursor=%q error=%v", preview, previewCursor, err)
		}
		next, nextCursor, err := store.ListProjectSuggestions(ctx, owner, "socks", 1, cursor, true)
		if err != nil || len(next) != 1 || next[0].Post == nil || next[0].Post.URI == preview[0].Post.URI || nextCursor == "" {
			t.Fatalf("next page with a cursor from the default projection: items=%+v cursor=%q error=%v", next, nextCursor, err)
		}
	})
	search := api.NewSearchStore(pool, nil)
	for _, mode := range []string{"chronological", "popular", "submitted", "public"} {
		t.Run(mode, func(t *testing.T) {
			seen := make(map[string]bool)
			cursor := ""
			for page := 0; ; page++ {
				if page > 6 {
					t.Fatal("project cursor did not terminate")
				}
				var keys []string
				if mode == "public" {
					result, err := public.PublicProjects(ctx, api.ProjectListRequest{Limit: 2, Cursor: cursor, Sort: api.SearchSortChronological})
					if err != nil {
						t.Fatal(err)
					}
					cursor = result.Cursor
					for _, post := range result.Items {
						keys = append(keys, post.URI.String())
					}
				} else {
					request := api.ProjectSearchRequest{Limit: 2, Cursor: cursor, Sort: api.SearchSort(mode)}
					if mode == "submitted" {
						request.Query, request.Sort = "socks", ""
					}
					posts, next, err := search.SearchProjects(ctx, request, now)
					if err != nil {
						t.Fatal(err)
					}
					cursor = next
					for _, result := range posts {
						keys = append(keys, result.Post.URI)
					}
				}
				for _, key := range keys {
					if seen[key] || !current[key] {
						t.Fatalf("duplicate or older update %s on page %d", key, page)
					}
					seen[key] = true
				}
				if cursor == "" {
					break
				}
			}
			if len(seen) != len(current) {
				t.Fatalf("paged %d distinct projects, want %d", len(seen), len(current))
			}
		})
	}
}
