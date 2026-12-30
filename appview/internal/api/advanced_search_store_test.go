package api_test

import (
	"context"
	"slices"
	"testing"
	"time"

	"social.craftsky/appview/internal/api"
)

func TestAdvancedSearchCraftMembership(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	e := searchFixturePost(t, pool, true, "embroidery-primary", "", nil, now)
	j := searchFixturePost(t, pool, true, "embroidered-jumper", "", nil, now.Add(-time.Minute))
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET common_craft_type='social.craftsky.feed.defs#embroidery', raw_details='{"$type":"social.craftsky.project.embroidery#details","methods":[{"method":"hand"}]}' WHERE uri=$1`, e); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET knitting_project_type='social.craftsky.project.defs#garment',raw_project='{"common":{"additionalCrafts":[{"craftType":"social.craftsky.feed.defs#embroidery"}]}}' WHERE uri=$1`, j); err != nil {
		t.Fatal(err)
	}
	req := api.ProjectSearchRequest{Filters: map[string][]string{"craftType": {"embroidery"}}, Limit: 10, Sort: api.SearchSortChronological}
	rows, _, err := store.SearchProjects(ctx, req, now)
	if err != nil || !slices.Equal(searchURIs(rows), []string{e}) {
		t.Fatalf("Home %v %v", searchURIs(rows), err)
	}
	req.Advanced = &api.AdvancedCriteria{PostType: "projects"}
	for _, detail := range []bool{false, true} {
		want := []string{e, j}
		if detail {
			req.Filters["embroideryMethod"] = []string{"hand"}
			want = []string{e}
		}
		results, _, err := store.SearchProjects(ctx, req, now)
		if err != nil || !slices.Equal(searchURIs(results), want) {
			t.Errorf("advanced detail=%v got %v want %v err=%v", detail, searchURIs(results), want, err)
		}
	}
	delete(req.Filters, "embroideryMethod")
	req.Filters["projectItem"] = []string{"social.craftsky.project.defs#garment"}
	rows, _, err = store.SearchProjects(ctx, req, now)
	if err != nil || len(rows) != 0 {
		t.Errorf("knitted garment must not supply an embroidery detail: %v %v", searchURIs(rows), err)
	}
}

func TestAdvancedWords(t *testing.T) {
	pool, store, now := searchFixture(t)
	a := searchFixturePost(t, pool, false, "linen-dress", "linen dress", nil, now)
	b := searchFixturePost(t, pool, true, "linen-baby", "linen dress baby", nil, now)
	seedPostTags(t, pool, a, []string{"summer"})
	seedPostTags(t, pool, b, []string{"summer", "gift"})
	for _, criteria := range []*api.AdvancedCriteria{
		{Keywords: []string{"linen", "dress"}, Hashtags: []string{"summer"}, ExcludedKeywords: []string{"BABY"}},
		{Keywords: []string{"\"linen dress\""}, ExcludedHashtags: []string{"gift"}},
	} {
		rows, _, err := store.SearchProjects(context.Background(), api.ProjectSearchRequest{Advanced: criteria, Limit: 10}, now)
		if err != nil || !slices.Equal(searchURIs(rows), []string{a}) {
			t.Errorf("got %v want %s: %v", searchURIs(rows), a, err)
		}
	}
}

func TestAdvancedRollingWindow(t *testing.T) {
	pool, store, now := searchFixture(t)
	old := searchFixturePost(t, pool, true, "old", "", nil, now.Add(-8*24*time.Hour))
	first := searchFixturePost(t, pool, true, "first", "", nil, now.Add(-7*24*time.Hour+time.Minute))
	second := searchFixturePost(t, pool, true, "second", "", nil, now.Add(-7*24*time.Hour+2*time.Minute))
	req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Date: "last7Days", Sort: "oldest"}, Sort: "oldest", Limit: 1}
	rows, c, err := store.SearchProjects(context.Background(), req, now)
	if err != nil || c == "" || !slices.Equal(searchURIs(rows), []string{first}) {
		t.Fatalf("first %v %v (old %s)", searchURIs(rows), err, old)
	}
	req.Cursor = c
	rows, c, err = store.SearchProjects(context.Background(), req, now.Add(5*time.Minute))
	if err != nil || c != "" || !slices.Equal(searchURIs(rows), []string{second}) {
		t.Fatalf("second %v %v", searchURIs(rows), err)
	}
	req.Advanced.Date = "last30Days"
	if _, _, err = store.SearchProjects(context.Background(), req, now); err == nil {
		t.Fatal("cursor accepted for a different search")
	}
	req.Cursor = ""
	req.Advanced.Date = "last7Days"
	if rows, _, err = store.SearchProjects(context.Background(), req, now.Add(5*time.Minute)); err != nil || len(rows) != 0 {
		t.Fatalf("fresh %v %v", searchURIs(rows), err)
	}
}

func TestAdvancedPositiveMatching(t *testing.T) {
	pool, store, now := searchFixture(t)
	want := searchFixturePost(t, pool, false, "literal", "crochet blanket", nil, now)
	searchFixturePost(t, pool, true, "other", "crochet socks", nil, now)
	for _, tc := range []struct {
		terms []string
		want  []string
	}{
		{[]string{"crochet", "blanket"}, []string{want}},
		{[]string{"crochett", "blanket"}, nil},
		{[]string{"crochett", "blankett"}, nil},
		{[]string{"\"crochett blanket\""}, nil},
	} {
		rows, _, err := store.SearchProjects(context.Background(), api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Keywords: tc.terms}, Limit: 10, Sort: "relevant"}, now)
		if err != nil || !slices.Equal(searchURIs(rows), tc.want) {
			t.Errorf("%v got %v %v", tc.terms, searchURIs(rows), err)
		}
	}
}

func TestAdvancedViewerMediaAndPagination(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	own := searchFixturePost(t, pool, false, "own", "linen dress", nil, now)
	project := searchFixturePost(t, pool, true, "project", "linen dress", nil, now.Add(-time.Hour))
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET record='{"crafts":[{"craftType":"social.craftsky.feed.defs#sewing"}]}' WHERE uri=$1`, own); err != nil {
		t.Fatal(err)
	}
	for _, scope := range []string{"me", "following", ""} {
		req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Author: scope, Media: "text"}, Limit: 10, Filters: map[string][]string{"craftType": {"sewing"}}}
		rows, _, err := store.SearchProjectsWithLanguages(ctx, "did:plc:author", nil, req, now)
		if err != nil || !slices.Equal(searchURIs(rows), []string{own}) {
			t.Errorf("%s got %v %v", scope, searchURIs(rows), err)
		}
		if scope != "" {
			if _, _, err := store.SearchProjects(ctx, req, now); err == nil {
				t.Error("guest personal search accepted")
			}
		}
	}
	for _, sort := range []api.SearchSort{"popular", "relevant", "chronological", "oldest"} {
		req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Keywords: []string{"linen"}, Sort: sort}, Limit: 1, Sort: sort}
		first, next, err := store.SearchProjects(ctx, req, now)
		if err != nil || next == "" || len(first) != 1 {
			t.Fatalf("%s first %v %v", sort, searchURIs(first), err)
		}
		req.Cursor = next
		second, end, err := store.SearchProjects(ctx, req, now)
		got := append(searchURIs(first), searchURIs(second)...)
		if err != nil || end != "" || len(got) != 2 || !slices.Contains(got, own) || !slices.Contains(got, project) {
			t.Errorf("%s got %v %v", sort, got, err)
		}
	}
}

func TestAdvancedItemDoesNotMatchMissingItem(t *testing.T) {
	pool, store, now := searchFixture(t)
	searchFixturePost(t, pool, true, "other", "plain", nil, now)
	req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{PostType: "projects"}, Filters: map[string][]string{"projectItem": {"social.craftsky.project.defs#garment"}}, Limit: 10}
	rows, _, err := store.SearchProjects(context.Background(), req, now)
	if err != nil || len(rows) != 0 {
		t.Errorf("unexpected item %v %v", searchURIs(rows), err)
	}
}

func TestAdvancedRecipientAndExactExclusions(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	const alex = "did:plc:author"
	const bea = "did:plc:bea"
	const cam = "did:plc:cam"
	const craft = "social.craftsky.feed.defs#knitting"
	const status = "social.craftsky.feed.defs#finished"
	seedMember(t, pool, bea)
	seedMember(t, pool, cam)
	seedSearchSet(t, pool, "follow", alex, bea, true)
	seedSearchSet(t, pool, "follow", cam, alex, true)
	add := func(did, key, title string, age int, tags ...string) string {
		uri := seedSearchProject(t, pool, did, key, "", craft, title, now.Add(-time.Duration(age)*time.Hour))
		seedPostTags(t, pool, uri, tags)
		for _, query := range []string{
			`UPDATE craftsky_project_posts SET common_status='social.craftsky.feed.defs#finished' WHERE uri=$1`,
			`UPDATE craftsky_posts SET images='[{"alt":"baby"}]' WHERE uri=$1`,
			`INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) VALUES($1,'post','bafycid','clear')`,
		} {
			if _, err := pool.Exec(ctx, query, uri); err != nil {
				t.Fatal(err)
			}
		}
		return uri
	}
	a := add(alex, "own", "Sophie Scarf", 1, "handmade", "summer")
	b := add(bea, "friend", "café", 2, "summer", "handmade")
	c := add(cam, "other", "café", 3, "summer", "handmade")
	add(alex, "negative", "Sophie Scarf BABY", 4, "handmade", "summer")
	add(alex, "tag", "Sophie Scarf", 5, "handmade", "summer", "gift")
	add(alex, "phrase", "Sophie green Scarf", 6, "handmade", "summer")
	add(alex, "missing", "café", 7, "summer")
	add(alex, "old", "café", 745, "handmade", "summer")
	filters := map[string][]string{"status": {status}}
	criteria := &api.AdvancedCriteria{Version: 1, PostType: "projects", Crafts: []string{craft}, Keywords: []string{"\"Sophie Scarf\"", "café"}, KeywordMode: "any", Hashtags: []string{"summer", "handmade"}, HashtagMode: "all", ExcludedKeywords: []string{"baby"}, ExcludedHashtags: []string{"gift"}, Media: "images", Author: "following", Date: "last30Days", ProjectFilters: filters, Sort: "oldest"}
	req := api.ProjectSearchRequest{Advanced: criteria, Filters: map[string][]string{"craftType": {craft}, "status": {status}}, Limit: 10, Sort: "oldest"}
	for viewer, want := range map[string][]string{alex: {b, a}, cam: {c, a}, bea: {b}} {
		rows, _, err := store.SearchProjectsWithLanguages(ctx, viewer, nil, req, now)
		if err != nil || !slices.Equal(searchURIs(rows), want) {
			t.Errorf("%s got %v want %v err %v", viewer, searchURIs(rows), want, err)
		}
	}
}

func TestAdvancedExclusionOnlyAndMedia(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	image := searchFixturePost(t, pool, false, "alt", "woolly", nil, now)
	video := searchFixturePost(t, pool, false, "movie", "woll", nil, now.Add(-time.Minute))
	text := searchFixturePost(t, pool, false, "plain", "WOOL", nil, now.Add(-2*time.Minute))
	project := searchFixturePost(t, pool, true, "material", "scarf", nil, now.Add(-3*time.Minute))
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET images='[{"alt":"wool"}]' WHERE uri=$1`, image); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET record='{"embed":{"$type":"app.bsky.embed.video"}}' WHERE uri=$1`, video); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET materials=ARRAY['Wool'] WHERE uri=$1`, project); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		media   string
		exclude []string
		want    []string
	}{
		{"", []string{"wool"}, []string{image, video}},
		{"either", nil, []string{image, video}},
		{"images", nil, []string{image}},
		{"video", nil, []string{video}},
		{"text", nil, []string{text, project}},
	} {
		rows, _, err := store.SearchProjects(ctx, api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Media: tc.media, ExcludedKeywords: tc.exclude}, Limit: 10}, now)
		if err != nil || !slices.Equal(searchURIs(rows), tc.want) {
			t.Errorf("%s got %v want %v err %v", tc.media, searchURIs(rows), tc.want, err)
		}
	}
}

func TestAdvancedNoTypoOnNextPage(t *testing.T) {
	pool, store, now := searchFixture(t)
	literal := searchFixturePost(t, pool, false, "literal", "crochet", nil, now.Add(-time.Hour))
	searchFixturePost(t, pool, false, "correction", "crochett", nil, now)
	req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Keywords: []string{"crochet"}, Sort: "relevant"}, Sort: "relevant", Limit: 1}
	assertAdvancedPages(t, store, now, req, []string{literal})
}

func assertAdvancedPages(t *testing.T, store *api.SearchStore, now time.Time, req api.ProjectSearchRequest, want []string) {
	t.Helper()
	var got []string
	for {
		rows, next, err := store.SearchProjects(context.Background(), req, now)
		if err != nil {
			t.Fatal(err)
		}
		got = append(got, searchURIs(rows)...)
		if next == "" {
			break
		}
		if len(rows) != req.Limit || len(got) >= len(want) {
			t.Fatalf("%s unexpected continuation after %v", req.Sort, got)
		}
		req.Cursor = next
	}
	if !slices.Equal(got, want) {
		t.Errorf("%s got %v want %v", req.Sort, got, want)
	}
}

func TestAdvancedOrderPublication(t *testing.T) {
	pool, store, now := searchFixture(t)
	latest := searchFixturePost(t, pool, false, "import", "linen", nil, now)
	older := searchFixturePost(t, pool, false, "older", "linen", nil, now.Add(-time.Hour))
	if _, err := pool.Exec(context.Background(), "UPDATE craftsky_posts SET profile_sort_at=$1 WHERE uri=$2", now.Add(-24*time.Hour), latest); err != nil {
		t.Fatal(err)
	}
	for _, sort := range []api.SearchSort{"chronological", "oldest", "popular", "relevant"} {
		want := []string{latest, older}
		if sort == "oldest" {
			slices.Reverse(want)
		}
		req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Keywords: []string{"linen"}, Sort: sort}, Sort: sort, Limit: 1}
		assertAdvancedPages(t, store, now, req, want)
	}
}

// TD-007 distinguishes every sort and crosses page boundaries within a tie.
func TestAdvancedOrderTD007(t *testing.T) {
	pool, store, now := searchFixture(t)
	x := searchFixturePost(t, pool, true, "x", "", nil, now)
	if _, err := pool.Exec(context.Background(), "UPDATE craftsky_project_posts SET materials=ARRAY['linen'] WHERE uri=$1", x); err != nil {
		t.Fatal(err)
	}
	y := searchFixturePost(t, pool, false, "y", "", nil, now.Add(-time.Hour))
	seedPostTags(t, pool, y, []string{"linen"})
	z := searchFixturePost(t, pool, false, "z", "linen", nil, now.Add(-2*time.Hour))
	seedSearchSet(t, pool, "like", "did:plc:one", y, false)
	seedSearchSet(t, pool, "like", "did:plc:two", y, false)
	seedSearchSet(t, pool, "like", "did:plc:three", z, false)
	var ties []string
	for _, key := range []string{"e", "d", "c", "b", "a"} {
		ties = append(ties, searchFixturePost(t, pool, false, key, "linen", nil, now.Add(-3*time.Hour)))
	}
	latest := append([]string{x, y, z}, ties...)
	oldest := slices.Clone(latest)
	slices.Reverse(oldest)
	for sort, want := range map[api.SearchSort][]string{
		"chronological": latest, "oldest": oldest, "popular": append([]string{y, z, x}, ties...),
		"relevant": append(append([]string{z}, ties...), x, y),
	} {
		req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Keywords: []string{"linen"}, Sort: sort}, Limit: 2, Sort: sort}
		assertAdvancedPages(t, store, now, req, want)
	}
}

func TestAdvancedCombinedTerms(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	word := searchFixturePost(t, pool, false, "word", "linen", nil, now)
	tag := searchFixturePost(t, pool, false, "tag", "cotton", nil, now.Add(-time.Minute))
	both := searchFixturePost(t, pool, false, "both", "linen", nil, now.Add(-2*time.Minute))
	seedPostTags(t, pool, tag, []string{"Summer"})
	seedPostTags(t, pool, both, []string{"summer", "linen"})
	a := &api.AdvancedCriteria{Keywords: []string{"linen"}, Hashtags: []string{"summer"}, HashtagMode: "all"}
	check := func(sort api.SearchSort, want ...string) {
		t.Helper()
		rows, _, err := store.SearchProjects(ctx, api.ProjectSearchRequest{Advanced: a, Limit: 10, Sort: sort}, now)
		if err != nil || !slices.Equal(searchURIs(rows), want) {
			t.Errorf("got %v want %v: %v", searchURIs(rows), want, err)
		}
	}
	check("", both)
	a.KeywordMode = "any"
	a.HashtagMode = "any"
	check("", word, tag, both)
	check("relevant", both, word, tag)
	a.ExcludedHashtags = []string{"linen"}
	check("", word, tag)
	a.ExcludedKeywords = []string{"cotton"}
	check("", word)
	a = &api.AdvancedCriteria{Keywords: []string{"linen"}}
	check("relevant", both, word)
	rows, _, err := store.SearchPosts(ctx, api.PostSearchRequest{Query: "linen", Limit: 10, Sort: "relevant"}, now)
	if err != nil || !slices.Equal(searchURIs(rows), []string{both, word}) {
		t.Fatalf("ordinary keyword ranking %v: %v", searchURIs(rows), err)
	}
	if rows[0].Score != rows[1].Score*1.25 {
		t.Errorf("exact tag should boost once: got %v, base %v", rows[0].Score, rows[1].Score)
	}
}

func TestAdvancedChallengeCurrentProject(t *testing.T) {
	pool, store, now := searchFixture(t)
	old := searchFixturePost(t, pool, true, "old", "", nil, now.AddDate(-1, 0, 0))
	update := searchFixturePost(t, pool, true, "latest", "", nil, now)
	regular := searchFixturePost(t, pool, false, "regular", "", nil, now)
	extra := searchFixturePost(t, pool, true, "extra", "", nil, now)
	seedPostTags(t, pool, regular, []string{"stitch2027"})
	seedPostTags(t, pool, extra, []string{"stitch2027extra"})
	req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{PostType: "projects", Hashtags: []string{"stitch2027"}}, Sort: api.SearchSortChronological, Limit: 2}
	check := func(want ...string) {
		t.Helper()
		rows, _, err := store.SearchProjects(t.Context(), req, now)
		if err != nil || !slices.Equal(searchURIs(rows), want) {
			t.Fatalf("got %v want %v err %v", searchURIs(rows), want, err)
		}
	}
	check()
	seedPostTags(t, pool, old, []string{"Stitch2027"})
	check(old)
	if _, err := pool.Exec(t.Context(), "UPDATE craftsky_project_posts SET declared_make_uri=$1, declared_previous_uri=$1 WHERE uri=$2", old, update); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(t.Context(), "UPDATE craftsky_posts SET publication_order=2 WHERE uri=$1", update); err != nil {
		t.Fatal(err)
	}
	check()
	seedPostTags(t, pool, update, []string{"stitch2027"})
	check(update)
	seedPostTags(t, pool, update, []string{})
	check()
}

// IT-005. Check explicit ordered URIs independently for each viewer, including
// rows excluded before pagination and a project published before the event.
func TestAdvancedChallengeViewerPages(t *testing.T) {
	pool, guest := publicReadFixture(t)
	members := api.NewSearchStore(pool, nil)
	ctx := t.Context()
	now := time.Now().UTC()
	const a, b = "did:plc:alice", "did:plc:bob"
	seedMember(t, pool, a)
	seedMember(t, pool, b)
	seedSearchBlock(t, pool, a, "did:plc:hidden")
	add := func(author, key string, age time.Duration) string {
		uri := seedSearchProject(t, pool, author, key, "", api.ProjectCraftTypeKnitting, "Stitch", now.Add(-age))
		seedPostTags(t, pool, uri, []string{"stitch2027"})
		if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) SELECT uri,'post',cid,'clear' FROM craftsky_posts WHERE uri=$1`, uri); err != nil {
			t.Fatal(err)
		}
		return uri
	}
	const public = "did:plc:public"
	hidden := add("did:plc:hidden", "restricted", time.Minute)
	moderated := add(public, "moderated", 2*time.Minute)
	seedModerationOutput(t, pool, "post", public, moderated, "hide", now)
	newest := add(public, "newest", 3*time.Minute)
	middle := add(public, "middle", 4*time.Minute)
	oldest := add(public, "old", 365*24*time.Hour)
	for _, viewer := range []string{a, b, "", a} {
		req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Version: 1, PostType: "projects", Hashtags: []string{"stitch2027"}}, Sort: api.SearchSortChronological, Limit: 2}
		want := []string{newest, middle, oldest}
		if viewer == b {
			want = append([]string{hidden}, want...)
		}
		var got []string
		for page := 0; page < 2; page++ {
			if viewer == "" {
				result, err := guest.PublicAdvanced(ctx, req)
				if err != nil {
					t.Fatal(err)
				}
				for _, item := range result.Items {
					got = append(got, item.URI.String())
				}
				req.Cursor = result.Cursor
			} else {
				rows, cursor, err := members.SearchProjectsWithLanguages(ctx, viewer, nil, req, now)
				if err != nil {
					t.Fatal(err)
				}
				got = append(got, searchURIs(rows)...)
				req.Cursor = cursor
			}
			if (req.Cursor == "") != (page == 1) || len(got) != min(len(want), (page+1)*2) {
				t.Fatalf("viewer %q page %d got %v", viewer, page, got)
			}
		}
		if !slices.Equal(got, want) {
			t.Fatalf("viewer %q got %v want %v", viewer, got, want)
		}
	}
}
