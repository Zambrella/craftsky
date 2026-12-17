package api_test

import (
	"context"
	"math"
	"slices"
	"testing"
	"time"

	"social.craftsky/appview/internal/api"
)

func TestAdvancedPhraseBoundaries(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	tags := searchFixturePost(t, pool, false, "split-tags", "#scarf and #blue", nil, now)
	seedPostTags(t, pool, tags, []string{"scarf", "blue"})
	parts := searchFixturePost(t, pool, true, "split-project", "", nil, now.Add(-time.Minute))
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET
		materials=ARRAY['blue','scarf'], project_tags=ARRAY['scarf','blue'], colors=ARRAY['blue','scarf'],
		common_status='social.craftsky.feed.defs#wip',
		raw_project='{"common":{"patterns":[{"name":"blue"},{"name":"scarf"}]}}'
		WHERE uri=$1`, parts); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET images='[{"alt":"blue"},{"alt":"scarf"}]' WHERE uri=$1`, parts); err != nil {
		t.Fatal(err)
	}
	whole := searchFixturePost(t, pool, true, "whole", "", nil, now.Add(-2*time.Minute))
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET materials=ARRAY['blue scarf yarn'] WHERE uri=$1`, whole); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name     string
		criteria api.AdvancedCriteria
		want     []string
	}{
		{"positive", api.AdvancedCriteria{Keywords: []string{`"blue scarf"`}}, []string{whole}},
		{"negative", api.AdvancedCriteria{ExcludedKeywords: []string{`"blue scarf"`}}, []string{tags, parts}},
		{"regular post exclusions", api.AdvancedCriteria{PostType: "regular", ExcludedKeywords: []string{`"blue scarf"`}}, []string{tags}},
		{"catalogue label", api.AdvancedCriteria{Keywords: []string{`"work in progress"`}}, []string{parts}},
		{"label and alias", api.AdvancedCriteria{Keywords: []string{`"progress wip"`}}, nil},
		{"all phrases", api.AdvancedCriteria{Keywords: []string{`"blue scarf"`, `"work in progress"`}}, nil},
		{"any phrases", api.AdvancedCriteria{Keywords: []string{`"blue scarf"`, `"work in progress"`}, KeywordMode: "any"}, []string{parts, whole}},
		{"words across fields", api.AdvancedCriteria{Keywords: []string{"blue", "scarf"}}, []string{tags, parts, whole}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			req := api.ProjectSearchRequest{Advanced: &tc.criteria, Limit: 10, Sort: api.SearchSortChronological}
			rows, _, err := store.SearchProjects(ctx, req, now)
			if err != nil || !slices.Equal(searchURIs(rows), tc.want) {
				t.Fatalf("got %v, want %v, err %v", searchURIs(rows), tc.want, err)
			}
		})
	}
}

func TestAdvancedPhraseRanking(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	alt := searchFixturePost(t, pool, false, "image", "", nil, now)
	designer := searchFixturePost(t, pool, true, "designer", "", nil, now.Add(-time.Minute))
	caption := searchFixturePost(t, pool, false, "caption", "Blue scarf", nil, now.Add(-2*time.Minute))
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET images='[{"alt":"blue scarf"}]' WHERE uri IN ($1,$2)`, alt, caption); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET raw_project='{"common":{"patterns":[{"designer":"Blue Scarf"}]}}' WHERE uri=$1`, designer); err != nil {
		t.Fatal(err)
	}
	criteria := &api.AdvancedCriteria{Keywords: []string{`"blue scarf"`}, Sort: "relevant"}
	req := api.ProjectSearchRequest{Advanced: criteria, Limit: 10, Sort: "relevant"}
	rows, _, err := store.SearchProjects(ctx, req, now)
	if err != nil || !slices.Equal(searchURIs(rows), []string{caption, designer, alt}) {
		t.Fatalf("expected caption, designer, image in order, got %v, err %v", searchURIs(rows), err)
	}
	// Each phrase counts once, at the weight of the strongest matching field.
	for i, weight := range []float64{1, 0.7, 0.1} {
		if math.Abs(rows[i].Score-0.15*weight) > 1e-6 {
			t.Errorf("result %d scored %v, want %v", i, rows[i].Score, 0.15*weight)
		}
	}
	req.Limit = 1
	assertAdvancedPages(t, store, now, req, []string{caption, designer, alt})
	criteria.PostType = "regular"
	assertAdvancedPages(t, store, now, req, []string{caption, alt})
}

func TestAdvancedDisplayedLabelExclusion(t *testing.T) {
	pool, store, now := searchFixture(t)
	ctx := context.Background()
	uri := searchFixturePost(t, pool, true, "status", "", nil, now)
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET common_status='social.craftsky.feed.defs#wip' WHERE uri=$1`, uri); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		term string
		want int
	}{{`"work in progress"`, 0}, {"progress", 0}, {"wip", 1}} {
		a := &api.AdvancedCriteria{Keywords: []string{`"work in progress"`}, ExcludedKeywords: []string{tc.term}}
		rows, _, err := store.SearchProjects(ctx, api.ProjectSearchRequest{Advanced: a, Sort: "relevant", Limit: 10}, now)
		if err != nil || len(rows) != tc.want {
			t.Errorf("exclude %s: got %v err %v", tc.term, searchURIs(rows), err)
		}
	}
}

func TestAdvancedIndependentWords(t *testing.T) {
	pool, store, now := searchFixture(t)
	add := func(id, text string) string { return searchFixturePost(t, pool, false, id, text, []string{"en"}, now) }
	literal := add("literal", "work in progress")
	spaced := add("spaced", "work still in slow progress")
	short := add("short", "WIP")
	wrong := add("wrong", "work on progress")
	for _, tc := range []struct {
		words []string
		mode  string
		want  []string
	}{
		{[]string{"work", "in", "progress"}, "all", []string{literal, spaced}},
		{[]string{"wip"}, "all", []string{short}},
		{[]string{`"work in progress"`}, "all", []string{literal}},
		{[]string{"work", "in", "progress"}, "any", []string{literal, spaced, wrong}},
	} {
		req := api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Keywords: tc.words, KeywordMode: tc.mode}, Sort: "relevant", Limit: 1}
		var got []string
		for i := 0; i < 5; i++ {
			rows, next, err := store.SearchProjects(context.Background(), req, now)
			if err != nil {
				t.Fatal(err)
			}
			got = append(got, searchURIs(rows)...)
			if next == "" {
				break
			}
			req.Cursor = next
		}
		slices.Sort(got)
		slices.Sort(tc.want)
		if !slices.Equal(got, tc.want) {
			t.Errorf("%s %v got %v want %v", tc.mode, tc.words, got, tc.want)
		}
	}
}
