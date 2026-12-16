package api_test

import (
	"context"
	"math"
	"slices"
	"strings"
	"testing"
	"time"

	"social.craftsky/appview/internal/api"
)

func TestAdvancedCorrectionOnlyDiscountsTheMisspelledTerm(t *testing.T) {
	pool, store, now := searchFixture(t)
	exact := searchFixturePost(t, pool, false, "exact", "blue scarf", nil, now.Add(-time.Hour))
	corrected := searchFixturePost(t, pool, false, "corrected", "blue scarp", nil, now)
	one := searchFixturePost(t, pool, false, "one", "blue", nil, now)
	for _, mode := range []string{"all", "any"} {
		req := api.ProjectSearchRequest{
			Advanced: &api.AdvancedCriteria{Keywords: []string{"blue", "scarf"}, KeywordMode: mode},
			Sort:     "relevant", Limit: 10,
		}
		rows, _, err := store.SearchProjects(context.Background(), req, now)
		want := []string{exact, corrected}
		if mode == "any" {
			want = append(want, one)
		}
		if err != nil || !slices.Equal(searchURIs(rows), want) {
			t.Fatalf("%s: got %v, %v", mode, searchURIs(rows), err)
		}
		// Keep full credit for blue and half credit for the corrected scarf.
		if math.Abs(rows[1].Score-0.75*rows[0].Score) > 1e-6 {
			t.Errorf("%s: exact %f, corrected %f", mode, rows[0].Score, rows[1].Score)
		}
	}
	rows, _ := submittedSearch(t, store, false, "blue scarf", 10, "", now)
	if len(rows) != 2 || math.Abs(rows[1].Score-0.75*rows[0].Score) > 1e-6 {
		t.Errorf("submitted search correction scores: %v", rows)
	}
}

func TestSearchLiteralBeatsRepeatedSynonym(t *testing.T) {
	pool, store, now := searchFixture(t)
	for _, word := range []string{"sweater", "jumper"} {
		searchFixturePost(t, pool, false, word, word, nil, now)
		searchFixturePost(t, pool, false, word+"-repeated", strings.Repeat(word+" ", 5), nil, now)
	}
	for _, word := range []string{"sweater", "jumper"} {
		rows, _ := submittedSearch(t, store, false, word, 10, "", now)
		if len(rows) != 4 || rows[1].Post.Text != word || rows[1].Score <= rows[2].Score ||
			rows[0].Score <= rows[1].Score || rows[0].Score >= 1.2*rows[1].Score {
			t.Errorf("literal %s should outrank even a repeated synonym: %v", word, rows)
		}
	}
}

func TestSearchBothSynonymsExplicit(t *testing.T) {
	pool, store, now := searchFixture(t)
	for _, word := range []string{"jumper", "sweater"} {
		searchFixturePost(t, pool, false, word, word, nil, now)
	}
	for _, words := range [][]string{{"sweater", "jumper"}, {"jumper", "sweater"}} {
		check := func(rows []api.SearchPostRow) {
			if len(rows) != 2 || math.Abs(rows[0].Score-0.1) > 1e-6 || rows[0].Score != rows[1].Score {
				t.Errorf("%v: expected two full-credit matches, got %v", words, searchURIs(rows))
			}
		}
		rows, _ := submittedSearch(t, store, false, strings.Join(words, " "), 10, "", now)
		check(rows)
		for _, mode := range []string{"all", "any"} {
			rows, _, err := store.SearchProjects(context.Background(), api.ProjectSearchRequest{Advanced: &api.AdvancedCriteria{Keywords: words, KeywordMode: mode}, Sort: "relevant", Limit: 10}, now)
			if err != nil {
				t.Fatal(err)
			}
			check(rows)
		}
	}
}
