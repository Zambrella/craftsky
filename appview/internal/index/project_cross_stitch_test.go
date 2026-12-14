package index_test

import (
	"slices"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/projectcatalog"
	"social.craftsky/appview/internal/testdb"
)

func TestLegacyCrossStitchProjectionAndBackfill(t *testing.T) {
	const owner = "did:plc:actor"
	const embroidery = "social.craftsky.feed.defs#embroidery"
	const sampler = "social.craftsky.project.embroidery.defs#sampler"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	event := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(),
		`,"project":{"common":{"craftType":"`+embroidery+`"},"details":{"$type":"social.craftsky.project.embroidery#details","style":"cross stitch","projectType":"social.craftsky.project.defs#decorativePiece","projectSubtype":"`+sampler+`","method":"hand"}}`)
	similar := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		`,"project":{"common":{"craftType":"`+embroidery+`"},"details":{"$type":"social.craftsky.project.embroidery#details","style":"needlepoint","methods":[{"method":"hand","styles":[{"style":"crossStitch"}]}]}}`)
	pipeline := newNotificationPipeline(t)
	pipeline.ingest(event)
	pipeline.ingest(similar)
	pipeline.drain()
	assertSourceAndPresentation := func() {
		t.Helper()
		var unchanged bool
		err := pipeline.pool.QueryRow(t.Context(), `
			SELECT post.cid=$2 AND post.record=$3::jsonb AND post.project_craft_type=$4
			       AND project.common_craft_type=$4 AND project.raw_project=post.record->'project'
			       AND project.raw_details=post.record#>'{project,details}'
			       AND project.cross_stitch_projected_at=project.indexed_at
			FROM craftsky_posts post JOIN craftsky_project_posts project USING (uri) WHERE post.uri=$1`,
			event.URI, event.CID, event.Record, projectcatalog.CrossStitchCraft).Scan(&unchanged)
		if err != nil || !unchanged {
			t.Fatalf("project projection changed source or missed Cross-stitch: unchanged=%t, err=%v", unchanged, err)
		}
		post, err := api.NewPostStore(pipeline.pool).ReadPostByURI(t.Context(), event.URI.String())
		if err != nil {
			t.Fatal(err)
		}
		view := api.BuildPostResponse(post, "maker.test")
		if view.CID != event.CID.String() || view.Project == nil || view.Project.Common.CraftType != projectcatalog.CrossStitchCraft {
			t.Fatalf("unexpected post view: %+v", view)
		}
	}
	assertSourceAndPresentation()

	// Simulate an old binary editing one row and inserting the other. Both
	// rows already satisfy the old link worker's readiness condition.
	pipeline.exec(`UPDATE craftsky_posts SET project_craft_type=$2, project_projection_ready=true WHERE uri=$1`, event.URI, embroidery)
	pipeline.exec(`UPDATE craftsky_project_posts SET common_craft_type=$2, indexed_at=indexed_at+interval '1 second' WHERE uri=$1`, event.URI, embroidery)
	pipeline.exec(`UPDATE craftsky_project_posts SET cross_stitch_projected_at=NULL WHERE uri=$1`, similar.URI)
	for _, want := range []int{1, 1, 0} {
		got, err := index.BackfillProjectProjectionBatch(t.Context(), pipeline.pool, 1)
		if err != nil || got != want {
			t.Fatalf("backfill processed %d, want %d: %v", got, want, err)
		}
	}
	assertSourceAndPresentation()

	search := api.NewSearchStore(pipeline.pool, nil)
	for _, test := range []struct {
		filters map[string][]string
		want    string
	}{
		{map[string][]string{"craftType": {"cross-stitch"}, "projectSubtype": {sampler}}, event.URI.String()},
		{map[string][]string{"craftType": {"embroidery"}}, similar.URI.String()},
	} {
		result, _, err := search.SearchProjects(t.Context(), api.ProjectSearchRequest{Limit: 10, Filters: test.filters}, publication)
		if err != nil || len(result) != 1 || result[0].Post.URI != test.want {
			t.Fatalf("browse for %v returned %+v, want %s: %v", test.filters, result, test.want, err)
		}
	}
	stats, err := api.NewPublicStatsStore(pipeline.pool).PublicStats(t.Context())
	if err != nil || !slices.Contains(stats.ProjectsByCraft, api.PublicCraftCount{Craft: projectcatalog.CrossStitchCraft, Count: 1}) {
		t.Fatalf("stats did not count projected Cross-stitch: %+v, %v", stats, err)
	}
	if err := testdb.ApplyMigrations(t.Context(), pipeline.pool, "000144_cross_stitch_projection.down.sql"); err != nil {
		t.Fatal(err)
	}
	var restored bool
	err = pipeline.pool.QueryRow(t.Context(), `
		SELECT post.cid=$2 AND post.record=$3::jsonb AND post.project_craft_type=$4
		       AND project.common_craft_type=$4 AND project.raw_project=post.record->'project'
		FROM craftsky_posts post JOIN craftsky_project_posts project USING (uri) WHERE post.uri=$1`,
		event.URI, event.CID, event.Record, embroidery).Scan(&restored)
	if err != nil || !restored {
		t.Fatalf("down migration failed to restore the legacy projection: restored=%t, err=%v", restored, err)
	}
}
