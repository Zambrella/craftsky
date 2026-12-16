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
