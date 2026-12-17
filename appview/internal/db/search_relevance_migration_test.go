package db_test

import (
	"math"
	"testing"

	"social.craftsky/appview/internal/testdb"
)

func TestSearchRelevanceMigrationUpDownUp(t *testing.T) {
	pool := testdb.WithSchema(t, "")
	ctx := t.Context()
	if err := testdb.ApplyMigrations(ctx, pool, "000089_search_matching_helpers.up.sql"); err != nil {
		t.Fatal(err)
	}
	// The same four-argument call works on both sides of the migration.
	const query = `SELECT craftsky_search_score(ARRAY['jumper jumper'], ARRAY[1.0]::real[], false, '[["sweater","jumper"]]')`
	for _, step := range []struct {
		file string
		want float64
	}{
		{"000148_search_relevance.up.sql", 0.11 * 0.8},
		{"000148_search_relevance.down.sql", 0.2},
		{"000148_search_relevance.up.sql", 0.11 * 0.8},
	} {
		if err := testdb.ApplyMigrations(ctx, pool, step.file); err != nil {
			t.Fatal(err)
		}
		var score float64
		if err := pool.QueryRow(ctx, query).Scan(&score); err != nil {
			t.Fatal(err)
		}
		if math.Abs(score-step.want) > 1e-6 {
			t.Fatalf("%s score = %v, want %v", step.file, score, step.want)
		}
	}
}

func TestSearchConceptsMigrationUpDownUp(t *testing.T) {
	pool := testdb.WithSchema(t, "")
	ctx := t.Context()
	if err := testdb.ApplyMigrations(ctx, pool, "000148_search_relevance.up.sql"); err != nil {
		t.Fatal(err)
	}
	for _, step := range []struct {
		direction string
		match     bool
	}{{"up", false}, {"down", true}, {"up", false}} {
		if err := testdb.ApplyMigrations(ctx, pool, "000149_search_concepts."+step.direction+".sql"); err != nil {
			t.Fatal(err)
		}
		var matched bool
		if err := pool.QueryRow(ctx, `SELECT craftsky_search_score(ARRAY['work on progress'],ARRAY[1.0]::real[],true,'[["wip","work in progress"]]') IS NOT NULL`).Scan(&matched); err != nil {
			t.Fatal(err)
		}
		if matched != step.match {
			t.Fatalf("%s: matched %v", step.direction, matched)
		}
	}
}

func TestSearchEnglishPhrasesMigrationUpDownUp(t *testing.T) {
	pool := testdb.WithSchema(t, "")
	ctx := t.Context()
	if err := testdb.ApplyMigrations(ctx, pool, "000149_search_concepts.up.sql"); err != nil {
		t.Fatal(err)
	}
	for _, direction := range []string{"up", "down", "up"} {
		if err := testdb.ApplyMigrations(ctx, pool, "000150_search_english_phrases."+direction+".sql"); err != nil {
			t.Fatal(err)
		}
		for _, caption := range []string{"works in progress", "works on progress"} {
			var matched bool
			if err := pool.QueryRow(ctx, `SELECT craftsky_search_score(ARRAY[$1::text],ARRAY[1.0]::real[],true,'[["wip","work in progress"]]') IS NOT NULL`, caption).Scan(&matched); err != nil {
				t.Fatal(err)
			}
			if matched != (direction == "up" && caption == "works in progress") {
				t.Fatalf("%s: %s matched %v", direction, caption, matched)
			}
		}
	}
}

func TestSearchWordsMigrationUpDownUp(t *testing.T) {
	pool := testdb.WithSchema(t, "")
	ctx := t.Context()
	for _, direction := range []string{"up", "down", "up"} {
		if err := testdb.ApplyMigrations(ctx, pool, "000151_search_words."+direction+".sql"); err != nil {
			t.Fatal(err)
		}
		if direction == "down" {
			continue
		}
		for _, tc := range []struct {
			term  string
			match bool
		}{{"socks", true}, {"sock", true}, {"sockx", false}, {"jumper", false}} {
			var matched bool
			if err := pool.QueryRow(ctx, `SELECT craftsky_search_words(ARRAY['socks sweater'],ARRAY[1.0]::real[],true,ARRAY[$1::text],false) IS NOT NULL`, tc.term).Scan(&matched); err != nil {
				t.Fatal(err)
			}
			if matched != tc.match {
				t.Errorf("%s matched %v", tc.term, matched)
			}
		}
	}
}
