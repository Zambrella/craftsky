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
