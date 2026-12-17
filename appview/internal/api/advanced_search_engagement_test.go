package api_test

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/testdb"
)

func TestAdvancedSearchEngagementOnlyRanksPopular(t *testing.T) {
	pool, store, now := searchFixture(t)
	const viewer = "did:plc:viewer"
	seedMember(t, pool, viewer)
	testdb.InsertActiveOwners(t, pool, viewer)
	post := searchFixturePost(t, pool, false, "new", "linen", nil, now)
	searchFixturePost(t, pool, false, "old", "linen", nil, now.Add(-time.Hour))
	seedSearchSet(t, pool, "like", viewer, post, false)
	seedSearchSet(t, pool, "repost", viewer, post, false)
	seedReplyPost(t, pool, viewer, "reply", "lovely linen", post, post, now.Add(time.Minute))

	for _, sort := range []api.SearchSort{api.SearchSortChronological, "oldest", api.SearchSortPopular} {
		req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{PostType: "regular", Sort: sort}, Sort: sort, Limit: 2}
		rows, _, err := store.SearchProjectsWithLanguages(context.Background(), viewer, nil, req, now)
		if err != nil || len(rows) != 2 {
			t.Fatalf("%s results %v, err %v", sort, searchURIs(rows), err)
		}
		for _, row := range rows {
			want := 0.0
			if sort == api.SearchSortPopular && row.Post.URI == post {
				want = api.PopularityScore(1, 1, 1, now, now)
			}
			if row.Score != want {
				t.Errorf("%s score for %s = %v, want %v", sort, row.Post.URI, row.Score, want)
			}
		}
	}

	// The response still contains viewer-specific counts even when the
	// ranking query skips engagement. The extra row is only for pagination.
	handler := api.AdvancedSearchHandler(store, nil, nilLogger())
	for _, sort := range []string{"chronological", "relevant", "popular"} {
		raw := `{"v":1,"keywords":["linen"],"sort":"` + sort + `"}`
		req := authedReq(http.MethodGet, "/v1/search/advanced?limit=1&criteria="+base64.RawURLEncoding.EncodeToString([]byte(raw)), "", viewer)
		response := httptest.NewRecorder()
		handler.ServeHTTP(response, req)
		var page api.SearchPostPageResponse
		if err := json.Unmarshal(response.Body.Bytes(), &page); err != nil || response.Code != http.StatusOK || len(page.Items) != 1 || page.Cursor == "" {
			t.Fatalf("%s page %s, err %v", sort, response.Body, err)
		}
		item := page.Items[0]
		if item.URI != post || item.LikeCount != 1 || item.RepostCount != 1 || item.ReplyCount != 1 ||
			!item.ViewerHasLiked || !item.ViewerHasReposted || !item.ViewerHasReplied {
			t.Errorf("%s engagement %+v", sort, item)
		}
	}
}
