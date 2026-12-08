package index_test

import (
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/tap"
)

func TestProjectUpdateGroupsLegacyRoot(t *testing.T) {
	const owner = "did:plc:actor"
	const knitting = "social.craftsky.feed.defs#knitting"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(),
		fmt.Sprintf(`,"project":{"common":{"craftType":%q,"title":"Socks"}}`, knitting))
	update := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{"common":{"craftType":%q,"title":"Finished socks"},"update":{"makeUri":%q,"previousUri":%q}}`, knitting, root.URI, root.URI))
	permalink := "https://app.craftsky.social/posts/" + owner + "/" + update.Rkey.String()
	regular := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		fmt.Sprintf(`,"facets":[{"index":{"byteStart":0,"byteEnd":5},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}]`, permalink))

	pipeline := newNotificationPipeline(t)
	store := api.NewPostStore(pipeline.pool)
	assertProjectGrid := func(want ...string) {
		t.Helper()
		projects, _, err := store.ListProjectsByAuthor(t.Context(), owner, 20, "")
		if err != nil {
			t.Fatalf("read project grid: %v", err)
		}
		got := make([]string, 0, len(projects))
		for _, project := range projects {
			got = append(got, project.URI)
		}
		if !slices.Equal(got, want) {
			t.Fatalf("project grid representatives = %v, want %v", got, want)
		}
	}

	pipeline.ingest(root)
	pipeline.drain()
	assertProjectGrid(root.URI.String())

	pipeline.ingest(update)
	pipeline.ingest(regular)
	pipeline.drain()
	for _, event := range []tap.Event{root, update, regular} {
		if _, err := store.ReadPostByURI(t.Context(), event.URI.String()); err != nil {
			t.Fatalf("read individual post %s: %v", event.URI, err)
		}
	}
	assertProjectGrid(update.URI.String())
}

func TestProjectLinkProjectionUsesLegacyOrdinaryFacets(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	project := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(),
		`,"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting"}}`)
	linkedURL := "https://app.craftsky.social/posts/" + owner + "/" + project.Rkey.String()
	ordinary := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"facets":[{"index":{"byteStart":0,"byteEnd":5},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}]`, linkedURL))
	control := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		`,"facets":[{"index":{"byteStart":0,"byteEnd":5},"features":[{"$type":"app.bsky.richtext.facet#link","uri":"https://app.craftsky.social.example/posts/did:plc:actor/3aaaaaaaaaaa2"}]}]`)

	pipeline := newNotificationPipeline(t)
	for _, event := range []tap.Event{ordinary, control, project} {
		pipeline.ingest(event)
		pipeline.drain()
	}
	var count int
	if err := pipeline.pool.QueryRow(t.Context(),
		`SELECT count(*) FROM craftsky_project_link_edges WHERE source_uri IN ($1, $2)`, ordinary.URI, control.URI).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 1 {
		t.Fatalf("legacy and lookalike links projected %d edges, want 1", count)
	}
	var target string
	if err := pipeline.pool.QueryRow(t.Context(),
		`SELECT target_uri FROM craftsky_project_link_edges WHERE source_uri=$1`, ordinary.URI).Scan(&target); err != nil || target != project.URI.String() {
		t.Fatalf("legacy facet target = %q, want %s: %v", target, project.URI, err)
	}
}

func TestProjectProjectionBackfillsServingRecordsInBatches(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"common":{"craftType":"social.craftsky.feed.defs#knitting"}`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(), `,"project":{`+common+`}`)
	update := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, root.URI))
	linked := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		fmt.Sprintf(`,"facets":[{"index":{"byteStart":0,"byteEnd":5},"features":[{"$type":"app.bsky.richtext.facet#link","uri":"https://app.craftsky.social/posts/%s/%s"}]}]`, owner, update.Rkey))
	pipeline := newNotificationPipeline(t)
	for _, event := range []tap.Event{root, update, linked} {
		pipeline.ingest(event)
		pipeline.drain()
	}
	pipeline.exec(`UPDATE craftsky_posts SET project_projection_ready=false, publication_order=NULL`)
	pipeline.exec(`UPDATE craftsky_project_posts SET declared_make_uri=NULL,declared_previous_uri=NULL`)
	pipeline.exec(`DELETE FROM craftsky_project_link_edges`)
	for _, want := range []int{2, 1, 0} {
		n, err := index.BackfillProjectProjectionBatch(t.Context(), pipeline.pool, 2)
		if err != nil || n != want {
			t.Fatalf("backfill processed %d, want %d: %v", n, want, err)
		}
	}
	entries, _, err := api.NewPostStore(pipeline.pool).ReadProjectHistory(t.Context(), root.URI, owner, 20, "")
	if err != nil || len(entries) != 2 || entries[0].Post.URI != linked.URI.String() || entries[1].Post.URI != update.URI.String() {
		t.Fatalf("expected replayed history for the same make: %v: %v", entries, err)
	}
}

func TestProjectDiscoveryUsesCurrentDetailsAndCountsMakes(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"craftType":"social.craftsky.feed.defs#knitting"`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(),
		`,"project":{"common":{`+common+`,"title":"Historical swatch","status":"social.craftsky.feed.defs#wip"}}`)
	finished := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{"common":{%s,"title":"Current blanket","status":"social.craftsky.feed.defs#finished"},"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, root.URI))
	standalone := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		`,"project":{"common":{`+common+`,"title":"Separate hat","status":"social.craftsky.feed.defs#wip"}}`)
	pipeline := newNotificationPipeline(t)
	for _, event := range []tap.Event{root, finished, standalone} {
		pipeline.ingest(event)
		pipeline.drain()
	}
	search := api.NewSearchStore(pipeline.pool, nil)
	for _, test := range []struct {
		request api.ProjectSearchRequest
		want    []string
	}{
		{api.ProjectSearchRequest{Query: "Historical swatch", Limit: 20}, nil},
		{api.ProjectSearchRequest{Query: "Current blanket", Limit: 20}, []string{finished.URI.String()}},
		{api.ProjectSearchRequest{Sort: api.SearchSortChronological, Limit: 20}, []string{standalone.URI.String(), finished.URI.String()}},
		{api.ProjectSearchRequest{Sort: api.SearchSortPopular, Limit: 20}, []string{standalone.URI.String(), finished.URI.String()}},
	} {
		results, _, err := search.SearchProjects(t.Context(), test.request, publication)
		if err != nil {
			t.Fatalf("project search %+v: %v", test.request, err)
		}
		var got []string
		for _, result := range results {
			got = append(got, result.Post.URI)
		}
		if !slices.Equal(got, test.want) {
			t.Errorf("project search %+v = %v, want %v", test.request, got, test.want)
		}
	}
	profile, err := api.NewProfileStore(pipeline.pool).Read(t.Context(), owner, owner)
	if err != nil {
		t.Fatal(err)
	}
	if profile.ProjectCount == nil || *profile.ProjectCount != 2 {
		t.Errorf("profile = %+v, want 2 distinct makes", profile)
	}
}

func TestProjectGridPinTracksCurrentRepresentative(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"common":{"craftType":"social.craftsky.feed.defs#knitting"}`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(), `,"project":{`+common+`}`)
	update := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, root.URI))
	pipeline := newNotificationPipeline(t)
	pipeline.ingest(root)
	pipeline.drain()
	pipeline.exec(`INSERT INTO profile_pins(owner_did,slot,post_uri,state_token,created_at,updated_at)
		VALUES($1,'project',$2,'f20a272a-54d0-4a70-9944-ad6ea0ac73aa',now(),now())`, owner, root.URI)
	pins := api.NewProfilePinStore(pipeline.pool)
	before, err := pins.ReadProfileListPin(t.Context(), owner, owner, api.ProfilePinSlotProject, nil, true)
	if err != nil || before == nil || before.Row.URI != root.URI.String() {
		t.Fatalf("read pinned original project: %v, %v", before, err)
	}
	pipeline.ingest(update)
	pipeline.drain()
	after, err := pins.ReadProfileListPin(t.Context(), owner, owner, api.ProfilePinSlotProject, nil, true)
	if err != nil || after == nil || after.Row.URI != update.URI.String() {
		t.Fatalf("grid pin should resolve to %s: %v, %v", update.URI, after, err)
	}
	if after.StateToken == before.StateToken {
		t.Fatal("pin cursor state should change when the pinned representative moves")
	}
	state, err := pins.Read(t.Context(), owner)
	if err != nil || state.ProjectPostURI == nil || *state.ProjectPostURI != root.URI {
		t.Fatalf("saved pin should retain the exact original post: %v, %v", state, err)
	}
}

func TestProjectHistoryPagesDeduplicateExactLinkTargets(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"common":{"craftType":"social.craftsky.feed.defs#knitting"}`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(), `,"project":{`+common+`}`)
	update := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, root.URI))
	urlPrefix := "https://app.craftsky.social/posts/" + owner + "/"
	linked := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		fmt.Sprintf(`,"facets":[{"index":{"byteStart":0,"byteEnd":5},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]},{"index":{"byteStart":6,"byteEnd":15},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}]`, urlPrefix+root.Rkey.String(), urlPrefix+update.Rkey.String()))
	pipeline := newNotificationPipeline(t)
	for _, event := range []tap.Event{linked, update, root} {
		pipeline.ingest(event)
		pipeline.drain()
	}
	store := api.NewPostStore(pipeline.pool)
	fromRoot, err := store.ReadProjectNavigation(t.Context(), root.URI, owner)
	if err != nil || fromRoot.LatestPost == nil || fromRoot.LatestPost.URI != update.URI || fromRoot.PreviousPost != nil || !fromRoot.HasHistory {
		t.Fatalf("navigation from root = %+v, error = %v", fromRoot, err)
	}
	fromUpdate, err := store.ReadProjectNavigation(t.Context(), update.URI, owner)
	if err != nil || fromUpdate.PreviousPost == nil || fromUpdate.PreviousPost.URI != root.URI || fromUpdate.LatestPost != nil {
		t.Fatalf("navigation from update = %+v, error = %v", fromUpdate, err)
	}
	page, cursor, err := store.ReadProjectHistory(t.Context(), root.URI, owner, 2, "")
	if err != nil {
		t.Fatal(err)
	}
	if len(page) != 2 || page[0].Post.URI != linked.URI.String() || page[0].Kind != "linkedPost" || page[1].Post.URI != update.URI.String() || page[1].Kind != "projectUpdate" || cursor != "" {
		t.Fatalf("history from root = %+v with cursor %q, want linked post and newer update on one page", page, cursor)
	}
	page, cursor, err = store.ReadProjectHistory(t.Context(), update.URI, owner, 1, "")
	if err != nil || len(page) != 1 || page[0].Post.URI != linked.URI.String() || page[0].Kind != "linkedPost" || cursor == "" {
		t.Fatalf("first page from newer update = %+v with cursor %q and error %v, want linked post", page, cursor, err)
	}
	page, cursor, err = store.ReadProjectHistory(t.Context(), update.URI, owner, 1, cursor)
	if err != nil || len(page) != 1 || page[0].Post.URI != root.URI.String() || page[0].Kind != "projectUpdate" || cursor != "" {
		t.Fatalf("second page from newer update = %+v with cursor %q and error %v, want original project", page, cursor, err)
	}
	pipeline.exec(`UPDATE craftsky_posts SET langs=ARRAY['fr'] WHERE uri IN ($1, $2)`, root.URI, update.URI)
	page, _, err = store.ReadProjectHistory(t.Context(), root.URI, "did:plc:recipient", 20, "")
	if err != nil || len(page) != 2 {
		t.Fatalf("an accessible project should retain its updates across feed language preferences: %v: %v", page, err)
	}
}

func TestProjectHistoryStopsUsingDeletedExactLinkTarget(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"common":{"craftType":"social.craftsky.feed.defs#knitting"}`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(), `,"project":{`+common+`}`)
	update := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, root.URI))
	permalink := "https://app.craftsky.social/posts/" + owner + "/" + update.Rkey.String()
	linked := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		fmt.Sprintf(`,"facets":[{"index":{"byteStart":0,"byteEnd":5},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}]`, permalink))
	pipeline := newNotificationPipeline(t)
	for _, event := range []tap.Event{root, update, linked} {
		pipeline.ingest(event)
		pipeline.drain()
	}
	store := api.NewPostStore(pipeline.pool)
	entries, _, err := store.ReadProjectHistory(t.Context(), root.URI, owner, 20, "")
	if err != nil || len(entries) != 2 || entries[0].Post.URI != linked.URI.String() || entries[1].Post.URI != update.URI.String() {
		t.Fatalf("expected the newer update and linked post before deletion, got %v: %v", entries, err)
	}
	deleted := update
	deleted.ID = 4
	deleted.Rev = syntax.NewTIDFromTime(publication.Add(3*time.Hour), 0)
	deleted.Action, deleted.Record, deleted.CID = "delete", nil, ""
	pipeline.ingest(deleted)
	pipeline.drain()
	entries, _, err = store.ReadProjectHistory(t.Context(), root.URI, owner, 20, "")
	if err != nil || len(entries) != 0 {
		t.Fatalf("expected no other posts after deleting the exact target, got %v: %v", entries, err)
	}
	row, err := store.ReadPostByURI(t.Context(), linked.URI.String())
	if err != nil || !strings.Contains(string(row.Facets), permalink) {
		t.Fatalf("linked post lost its authored destination after deletion: %v: %v", row, err)
	}
}

func TestProjectUpdatesRetainMakeAfterRootAndIntermediateDeletion(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"common":{"craftType":"social.craftsky.feed.defs#knitting"}`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(), `,"project":{`+common+`}`)
	intermediate := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, root.URI))
	latest := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, intermediate.URI))
	pipeline := newNotificationPipeline(t)
	for _, event := range []tap.Event{root, intermediate, latest} {
		pipeline.ingest(event)
		pipeline.drain()
	}
	store := api.NewPostStore(pipeline.pool)
	for i, event := range []tap.Event{root, intermediate, latest} {
		deleted := event
		deleted.ID = uint64(i + 4)
		deleted.Rev = syntax.NewTIDFromTime(publication.Add(time.Duration(i+3)*time.Hour), 0)
		deleted.Action, deleted.Record, deleted.CID = "delete", nil, ""
		pipeline.ingest(deleted)
		pipeline.drain()
		grid, _, err := store.ListProjectsByAuthor(t.Context(), owner, 20, "")
		if err != nil {
			t.Fatal(err)
		}
		if i == 2 {
			if len(grid) != 0 {
				t.Fatalf("last update removed, grid still has %v", grid)
			}
			continue
		}
		if len(grid) != 1 || grid[0].URI != latest.URI.String() {
			t.Fatalf("grid after removing %s = %v, want %s", event.URI, grid, latest.URI)
		}
		target, err := store.ReadProjectLinkTarget(t.Context(), latest.URI, owner)
		if err != nil || target.MakeURI != root.URI {
			t.Fatalf("surviving update lost its original make identity: %+v: %v", target, err)
		}
		navigation, err := store.ReadProjectNavigation(t.Context(), latest.URI, owner)
		if err != nil || (i == 1 && navigation.PreviousPost != nil) {
			t.Fatalf("deleted predecessor reported as available: %+v: %v", navigation, err)
		}
	}
}

func TestInvalidProjectRelationshipsDoNotChangeValidGrouping(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"common":{"craftType":"social.craftsky.feed.defs#knitting"}`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(),
		`,"project":{`+common+`}`)
	malformed := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":123}}`, common, root.URI))
	foreignURI := "at://did:plc:recipient/social.craftsky.feed.post/" + root.Rkey.String()
	foreign := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(2*time.Hour), 0).String(),
		fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, foreignURI, foreignURI))

	pipeline := newNotificationPipeline(t)
	pipeline.ingest(root)
	pipeline.ingest(malformed)
	pipeline.ingest(foreign)
	pipeline.drain()
	rows, _, err := api.NewPostStore(pipeline.pool).ListProjectsByAuthor(t.Context(), owner, 20, "")
	if err != nil {
		t.Fatal(err)
	}
	got := make([]string, 0, len(rows))
	for _, row := range rows {
		got = append(got, row.URI)
	}
	want := []string{foreign.URI.String(), root.URI.String()}
	if !slices.Equal(got, want) {
		t.Fatalf("grid has %v, want independent projects %v", got, want)
	}
	var makeURI string
	if err := pipeline.pool.QueryRow(t.Context(), `SELECT make_uri FROM craftsky_project_memberships WHERE uri=$1`, foreign.URI).Scan(&makeURI); err != nil {
		t.Fatal(err)
	}
	if makeURI != foreign.URI.String() {
		t.Fatalf("cross-owner claim assigned project to %s, want standalone %s", makeURI, foreign.URI)
	}
}

func TestProjectUpdateWinnerSurvivesReorderedDeliveryAndEdits(t *testing.T) {
	const owner = "did:plc:actor"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 0, time.UTC)
	const common = `"common":{"craftType":"social.craftsky.feed.defs#knitting"}`
	root := notificationEvent(1, owner, syntax.NewTIDFromTime(publication, 0).String(),
		`,"project":{`+common+`}`)
	updateFields := fmt.Sprintf(`,"project":{%s,"update":{"makeUri":%q,"previousUri":%q}}`, common, root.URI, root.URI)
	olderUpdate := notificationEvent(2, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 4).String(), updateFields)
	latest := notificationEvent(3, owner, syntax.NewTIDFromTime(publication.Add(time.Hour), 5).String(), updateFields)
	for _, permutation := range [][]tap.Event{{root, olderUpdate, latest}, {latest, olderUpdate, root}} {
		t.Run(permutation[0].Rkey.String(), func(t *testing.T) {
			pipeline := newNotificationPipeline(t)
			for _, event := range permutation {
				pipeline.ingest(event)
				pipeline.drain()
			}
			pipeline.ingest(latest)
			edited := notificationEvent(4, owner, olderUpdate.Rkey.String(), updateFields+`,"editedAt":"2026-06-01T12:00:00Z"`)
			edited.Rev = syntax.NewTIDFromTime(publication.Add(48*time.Hour), 0)
			edited.Action = "update"
			pipeline.ingest(edited)
			pipeline.drain()

			store := api.NewPostStore(pipeline.pool)
			rows, _, err := store.ListProjectsByAuthor(t.Context(), owner, 20, "")
			if err != nil {
				t.Fatal(err)
			}
			if len(rows) != 1 || rows[0].URI != latest.URI.String() {
				t.Fatalf("expected only %s as current after replay and edit, got %v", latest.URI, rows)
			}
			for _, event := range []tap.Event{edited, latest} {
				post, err := store.ReadPostByURI(t.Context(), event.URI.String())
				if err != nil || post.CID != event.CID.String() {
					t.Fatalf("read preserved post %s at %s: %v, %v", event.URI, event.CID, post, err)
				}
				var previous string
				if err := pipeline.pool.QueryRow(t.Context(),
					`SELECT declared_previous_uri FROM craftsky_project_memberships WHERE uri=$1`, event.URI).Scan(&previous); err != nil || previous != root.URI.String() {
					t.Fatalf("previous for %s = %s, want %s: %v", event.URI, previous, root.URI, err)
				}
			}
		})
	}
}
