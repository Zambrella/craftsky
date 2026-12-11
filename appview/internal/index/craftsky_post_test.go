// appview/internal/index/craftsky_post_test.go
package index_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/index"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/postutil"
	"social.craftsky/appview/internal/sourcevalidation"
	"social.craftsky/appview/internal/tap"
	"social.craftsky/appview/internal/testdb"
)

// craftskyPostsDDL mirrors appview/migrations/000010_craftsky_posts.up.sql.
// craftsky_profiles is needed because craftsky_posts has a FK into it.
const craftskyPostsDDL = `
CREATE TABLE craftsky_profiles (
    did         TEXT        NOT NULL PRIMARY KEY,
    crafts      TEXT[]      NOT NULL DEFAULT '{}',
    record_cid  TEXT        NOT NULL,
    indexed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE craftsky_posts (
    uri              TEXT        NOT NULL PRIMARY KEY,
    did              TEXT        NOT NULL,
    rkey             TEXT        NOT NULL,
    cid              TEXT        NOT NULL,

	text             TEXT        NOT NULL,
	sponsored        BOOLEAN     NOT NULL DEFAULT false,
	facets           JSONB,
    images           JSONB,

    reply_root_uri   TEXT,
    reply_root_cid   TEXT,
    reply_parent_uri TEXT,
    reply_parent_cid TEXT,

    quote_uri        TEXT,
    quote_cid        TEXT,

    tags             TEXT[]      NOT NULL DEFAULT '{}',
    langs            TEXT[]      NOT NULL DEFAULT '{}',

    is_project       BOOLEAN     NOT NULL DEFAULT false,
    project_craft_type TEXT,

    record           JSONB       NOT NULL,
    created_at       TIMESTAMPTZ NOT NULL,
    indexed_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    external_import_source TEXT
        CHECK (external_import_source IS NULL OR external_import_source = 'instagram'),
    profile_sort_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    edited_at TIMESTAMPTZ,
    edit_time_source TEXT,
    record_revision TEXT,

    UNIQUE (did, rkey)
);
CREATE TABLE craftsky_project_posts (
    uri TEXT PRIMARY KEY REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    raw_project JSONB NOT NULL,
    common_craft_type TEXT NOT NULL,
    common_status TEXT,
    common_title TEXT,
    common_duration TEXT,
    pattern_url TEXT,
    pattern_name TEXT,
    pattern_name_facets JSONB,
    pattern_difficulty TEXT,
    pattern_designer TEXT,
    pattern_designer_facets JSONB,
    pattern_publisher TEXT,
    pattern_publisher_facets JSONB,
    pattern_self_drafted BOOLEAN,
    materials TEXT[] NOT NULL DEFAULT '{}',
    colors TEXT[] NOT NULL DEFAULT '{}',
    design_tags TEXT[] NOT NULL DEFAULT '{}',
    project_tags TEXT[] NOT NULL DEFAULT '{}',
    details_type TEXT,
    raw_details JSONB,
    knitting_project_type TEXT,
    knitting_project_subtype TEXT,
    knitting_yarn_weight TEXT,
    knitting_needle_size_mm TEXT,
    knitting_gauge JSONB,
    knitting_finished_size TEXT,
    crochet_project_type TEXT,
    crochet_project_subtype TEXT,
    crochet_yarn_weight TEXT,
    crochet_hook_size_mm TEXT,
    crochet_gauge JSONB,
    crochet_finished_size TEXT,
    quilting_project_type TEXT,
    quilting_project_subtype TEXT,
    quilting_piecing_technique TEXT,
    quilting_quilting_method TEXT,
    quilting_size TEXT,
    sewing_project_type TEXT,
    sewing_project_subtype TEXT,
    sewing_size_made TEXT,
    sewing_fit_notes TEXT,
    indexed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE craftsky_post_mentions (
    post_uri TEXT NOT NULL REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    mentioned_did TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    indexed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (post_uri, mentioned_did)
);
CREATE TABLE actor_mutes (
    owner_did TEXT NOT NULL,
    subject_did TEXT NOT NULL,
    PRIMARY KEY (owner_did, subject_did)
);
CREATE TABLE saved_posts (
    owner_did TEXT NOT NULL REFERENCES craftsky_profiles(did) ON DELETE CASCADE,
    post_uri  TEXT NOT NULL REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    folder_id UUID,
    saved_at  TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (owner_did, post_uri)
);
CREATE TABLE profile_pins (
    owner_did TEXT NOT NULL REFERENCES craftsky_profiles(did) ON DELETE CASCADE,
    slot TEXT NOT NULL CHECK (slot IN ('standard', 'project')),
    post_uri TEXT NOT NULL REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    state_token UUID NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (owner_did, slot)
);
CREATE TABLE pds_set_aggregates (
	kind TEXT NOT NULL,
	actor_did TEXT NOT NULL,
	subject_did TEXT
);
`

func hashtagIndexerTestPool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	return postIndexerTestPool(t, craftskyPostsDDL, "000090_hashtag_spellings.up.sql")
}

func postIndexerTestPool(t *testing.T, ddl string, migrations ...string) *pgxpool.Pool {
	t.Helper()
	pool := testdb.WithSchema(t, ddl)
	migrations = append(migrations,
		"000138_project_update_projection.up.sql",
		"000139_project_link_projection.up.sql",
		"000142_cross_stitch_projection.up.sql",
	)
	if err := testdb.ApplyMigrations(t.Context(), pool, migrations...); err != nil {
		t.Fatal(err)
	}
	return pool
}

// seedCraftskyMember inserts a craftsky_profiles row so a post for did
// can pass the membership check.
func seedCraftskyMember(t *testing.T, pool *pgxpool.Pool, did string) {
	t.Helper()
	if _, err := pool.Exec(context.Background(),
		`INSERT INTO craftsky_profiles (did, record_cid) VALUES ($1, $2)`,
		did, "seed"); err != nil {
		t.Fatalf("seed craftsky_profiles: %v", err)
	}
}

func stringPointer(value string) *string {
	return &value
}

func assertStringQuery(t *testing.T, pool *pgxpool.Pool, query string, want []string) {
	t.Helper()
	rows, err := pool.Query(context.Background(), query)
	if err != nil {
		t.Fatalf("query strings: %v", err)
	}
	defer rows.Close()

	got := make([]string, 0, len(want))
	for rows.Next() {
		var value string
		if err := rows.Scan(&value); err != nil {
			t.Fatalf("scan string: %v", err)
		}
		got = append(got, value)
	}
	if err := rows.Err(); err != nil {
		t.Fatalf("iterate strings: %v", err)
	}
	if strings.Join(got, "\n") != strings.Join(want, "\n") {
		t.Fatalf("query strings = %q, want %q", got, want)
	}
}

// fixedCreatedAt is a constant timestamp used in test events so assertions
// on `created_at` are exact. Chosen arbitrarily; not load-bearing.
const fixedCreatedAt = "2026-05-04T12:00:00Z"

// testTime parses fixedCreatedAt for comparisons that need a time.Time.
func testTime(t *testing.T) time.Time {
	t.Helper()
	tt, err := time.Parse(time.RFC3339, fixedCreatedAt)
	if err != nil {
		t.Fatalf("parse fixed time: %v", err)
	}
	return tt
}

func TestCraftskyPost_OtherCollectionIgnored(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:b/app.bsky.feed.post/k",
		CID:        "c",
		DID:        "did:plc:b",
		Rkey:       "k",
		Collection: "app.bsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Errorf("want nil for other collection; got %v", err)
	}
}

func TestCraftskyPost_UnknownAction(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:a/social.craftsky.feed.post/k",
		CID:        "c",
		DID:        "did:plc:a",
		Rkey:       "k",
		Collection: "social.craftsky.feed.post",
		Action:     "weird",
		Record:     json.RawMessage(`{"text":"hi","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(context.Background(), ev); err == nil {
		t.Error("want error for unknown action; got nil")
	}
}

func TestCraftskyPost_Create_NonMember_DroppedSilently(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:nm/social.craftsky.feed.post/k",
		CID:        "c",
		DID:        "did:plc:nm",
		Rkey:       "k",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{"text":"hi","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Errorf("Handle should drop non-members without error; got %v", err)
	}

	var count int
	_ = pool.QueryRow(context.Background(),
		`SELECT count(*) FROM craftsky_posts WHERE did = $1`, ev.DID).Scan(&count)
	if count != 0 {
		t.Errorf("count = %d, want 0 (non-member must not be indexed)", count)
	}
}

func TestCraftskyPost_Create_PlainText(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:m")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:m/social.craftsky.feed.post/r1",
		CID:        "bafy1",
		DID:        "did:plc:m",
		Rkey:       "r1",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "first post",
			"sponsored": true,
			"createdAt": "` + fixedCreatedAt + `"
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var (
		uri, did, rkey, cid, text string
		sponsored                 bool
		facets, images            *string
		replyRoot, replyParent    *string
		quoteURI, quoteCID        *string
		tags                      []string
		createdAt                 time.Time
	)
	err := pool.QueryRow(context.Background(), `
		SELECT uri, did, rkey, cid, text, sponsored,
		       facets::text, images::text,
		       reply_root_uri, reply_parent_uri,
		       quote_uri, quote_cid,
		       tags, created_at
		FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&uri, &did, &rkey, &cid, &text, &sponsored,
			&facets, &images,
			&replyRoot, &replyParent,
			&quoteURI, &quoteCID,
			&tags, &createdAt)
	if err != nil {
		t.Fatalf("select: %v", err)
	}
	if did != "did:plc:m" || rkey != "r1" || cid != "bafy1" {
		t.Errorf("ident = (%q,%q,%q)", did, rkey, cid)
	}
	if uri != string(ev.URI) {
		t.Errorf("uri = %q, want %q", uri, ev.URI)
	}
	if text != "first post" {
		t.Errorf("text = %q", text)
	}
	if !sponsored {
		t.Error("sponsored = false, want true")
	}
	if facets != nil || images != nil {
		t.Errorf("facets/images should be NULL on plain text post; got facets=%v images=%v", facets, images)
	}
	if replyRoot != nil || replyParent != nil || quoteURI != nil || quoteCID != nil {
		t.Errorf("reply/quote columns should be NULL on plain text post")
	}
	if len(tags) != 0 {
		t.Errorf("tags = %v, want empty", tags)
	}
	if !createdAt.Equal(testTime(t)) {
		t.Errorf("created_at = %v, want %v", createdAt, testTime(t))
	}
}

func TestCraftskyPost_MaterializesLanguagesAcrossCreateAndUpdate(t *testing.T) {
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:m")
	idx := index.NewCraftskyPost(pool, testLogger())
	event := tap.Event{
		URI:        "at://did:plc:m/social.craftsky.feed.post/languages",
		CID:        "bafy-languages-1",
		DID:        "did:plc:m",
		Rkey:       "languages",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type":"social.craftsky.feed.post",
			"text":"bonjour",
			"langs":["en","fr-CA"],
			"createdAt":"` + fixedCreatedAt + `"
		}`),
	}
	if err := idx.Handle(context.Background(), event); err != nil {
		t.Fatalf("create: %v", err)
	}
	assertStoredPostLanguages(t, pool, event.URI, []string{"en", "fr-CA"})

	event.Action = "update"
	event.CID = "bafy-languages-2"
	event.Record = json.RawMessage(`{
		"$type":"social.craftsky.feed.post",
		"text":"shwmae",
		"langs":["cy"],
		"createdAt":"` + fixedCreatedAt + `"
	}`)
	if err := idx.Handle(context.Background(), event); err != nil {
		t.Fatalf("update: %v", err)
	}
	assertStoredPostLanguages(t, pool, event.URI, []string{"cy"})

	event.CID = "bafy-languages-invalid"
	event.Record = json.RawMessage(`{
		"$type":"social.craftsky.feed.post",
		"text":"invalid",
		"langs":["en","en"],
		"createdAt":"` + fixedCreatedAt + `"
	}`)
	if err := idx.Handle(context.Background(), event); err == nil {
		t.Fatal("malformed language update succeeded")
	}
	assertStoredPostLanguages(t, pool, event.URI, []string{"cy"})

	untagged := event
	untagged.URI = "at://did:plc:m/social.craftsky.feed.post/untagged"
	untagged.Rkey = "untagged"
	untagged.CID = "bafy-untagged"
	untagged.Action = "create"
	untagged.Record = json.RawMessage(`{
		"$type":"social.craftsky.feed.post",
		"text":"legacy",
		"createdAt":"` + fixedCreatedAt + `"
	}`)
	if err := idx.Handle(context.Background(), untagged); err != nil {
		t.Fatalf("create untagged: %v", err)
	}
	assertStoredPostLanguages(t, pool, untagged.URI, []string{})
}

func assertStoredPostLanguages(
	t *testing.T,
	pool *pgxpool.Pool,
	uri syntax.ATURI,
	want []string,
) {
	t.Helper()
	var got []string
	if err := pool.QueryRow(
		context.Background(),
		`SELECT langs FROM craftsky_posts WHERE uri = $1`,
		uri,
	).Scan(&got); err != nil {
		t.Fatalf("read stored languages: %v", err)
	}
	if strings.Join(got, ",") != strings.Join(want, ",") {
		t.Fatalf("stored languages = %v, want %v", got, want)
	}
}

func TestCraftskyPost_Create_WithProjectPayload_MaterializesProject(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:p")
	idx := index.NewCraftskyPost(pool, testLogger())

	const projectJSON = `{
		"$type": "social.craftsky.feed.post",
		"text": "finished the shawl!",
		"createdAt": "` + fixedCreatedAt + `",
		"project": {
			"common": {
				"craftType": "social.craftsky.feed.defs#knitting",
				"status":    "social.craftsky.feed.defs#finished",
				"title":     "Hitchhiker Shawl",
				"pattern":   {"selfDrafted":true},
				"materials": [{"text":"merino"}],
				"tags":      ["fair-isle"]
			}
		}
	}`
	ev := tap.Event{
		URI:        "at://did:plc:p/social.craftsky.feed.post/r",
		CID:        "bafyP",
		DID:        "did:plc:p",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(projectJSON),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var (
		isProject        bool
		projectCraftType *string
		tags             []string
		recRaw           string
	)
	if err := pool.QueryRow(context.Background(),
		`SELECT is_project, project_craft_type, tags, record::text FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&isProject, &projectCraftType, &tags, &recRaw); err != nil {
		t.Fatalf("select: %v", err)
	}
	if !isProject {
		t.Fatalf("is_project = false, want true")
	}
	if projectCraftType == nil || *projectCraftType != "social.craftsky.feed.defs#knitting" {
		t.Fatalf("project_craft_type = %v", projectCraftType)
	}
	if len(tags) != 1 || tags[0] != "fair-isle" {
		t.Errorf("tags = %v, want [fair-isle]", tags)
	}

	var (
		commonCraftType string
		commonStatus    *string
		commonTitle     *string
		materials       []string
		projectTags     []string
		rawProject      string
		selfDrafted     *bool
	)
	if err := pool.QueryRow(context.Background(), `
		SELECT common_craft_type, common_status, common_title, materials, project_tags, raw_project::text, pattern_self_drafted
		FROM craftsky_project_posts WHERE uri = $1`, ev.URI).
		Scan(&commonCraftType, &commonStatus, &commonTitle, &materials, &projectTags, &rawProject, &selfDrafted); err != nil {
		t.Fatalf("select project: %v", err)
	}
	if commonCraftType != "social.craftsky.feed.defs#knitting" || commonStatus == nil || *commonStatus != "social.craftsky.feed.defs#finished" || commonTitle == nil || *commonTitle != "Hitchhiker Shawl" {
		t.Fatalf("project common = craft=%q status=%v title=%v", commonCraftType, commonStatus, commonTitle)
	}
	if len(projectTags) != 1 || projectTags[0] != "fair-isle" {
		t.Fatalf("project_tags = %v, want [fair-isle]", projectTags)
	}
	if len(materials) != 1 || materials[0] != "merino" {
		t.Fatalf("materials = %v, want [merino]", materials)
	}
	if rawProject == "" {
		t.Fatalf("raw_project empty")
	}
	if selfDrafted == nil || !*selfDrafted {
		t.Fatalf("pattern_self_drafted = %v, want true", selfDrafted)
	}

	// The raw record column must round-trip the project payload byte-for-meaning.
	var got map[string]any
	if err := json.Unmarshal([]byte(recRaw), &got); err != nil {
		t.Fatalf("decode record: %v", err)
	}
	project, ok := got["project"].(map[string]any)
	if !ok {
		t.Fatalf("record.project missing or not an object; got %T", got["project"])
	}
	common, ok := project["common"].(map[string]any)
	if !ok {
		t.Fatalf("record.project.common missing")
	}
	if common["craftType"] != "social.craftsky.feed.defs#knitting" {
		t.Errorf("craftType = %v", common["craftType"])
	}
	if common["title"] != "Hitchhiker Shawl" {
		t.Errorf("title = %v", common["title"])
	}
}

func TestCraftskyPost_Create_ProjectPatternFacetsMaterializeTagsAndMentions(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:author")
	idx := index.NewCraftskyPost(pool, testLogger())

	const projectJSON = `{
		"$type": "social.craftsky.feed.post",
		"text": "caption #captiontag",
		"createdAt": "` + fixedCreatedAt + `",
		"facets": [{"index":{"byteStart":8,"byteEnd":19},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"CaptionTag"}]}],
		"project": {
			"common": {
				"craftType": "social.craftsky.feed.defs#knitting",
				"tags": ["structured-tag"],
				"materials": [{
					"text": "3m of @alice.craftsky.social #viscose fabric",
					"facets": [
						{"index":{"byteStart":6,"byteEnd":28},"features":[{"$type":"app.bsky.richtext.facet#mention","did":"did:plc:alice"}]},
						{"index":{"byteStart":29,"byteEnd":37},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"viscose"}]}
					]
				}],
				"pattern": {
					"name": "#hitchhiker",
					"nameFacets": [{"index":{"byteStart":0,"byteEnd":11},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"Hitchhiker"}]}],
					"designer": "@alice.craftsky.social",
					"designerFacets": [{"index":{"byteStart":0,"byteEnd":22},"features":[{"$type":"app.bsky.richtext.facet#mention","did":"did:plc:alice"}]}],
					"publisher": "@alice.craftsky.social",
					"publisherFacets": [{"index":{"byteStart":0,"byteEnd":22},"features":[{"$type":"app.bsky.richtext.facet#mention","did":"did:plc:alice"}]}]
				}
			}
		}
	}`
	ev := tap.Event{
		URI:        "at://did:plc:author/social.craftsky.feed.post/pattern-facets",
		CID:        "bafyPatternFacets",
		DID:        "did:plc:author",
		Rkey:       "pattern-facets",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(projectJSON),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var postTags, projectTags []string
	if err := pool.QueryRow(context.Background(), `SELECT tags FROM craftsky_posts WHERE uri = $1`, ev.URI).Scan(&postTags); err != nil {
		t.Fatalf("select post tags: %v", err)
	}
	if err := pool.QueryRow(context.Background(), `SELECT project_tags FROM craftsky_project_posts WHERE uri = $1`, ev.URI).Scan(&projectTags); err != nil {
		t.Fatalf("select project tags: %v", err)
	}
	wantTags := []string{"captiontag", "structured-tag", "hitchhiker", "viscose"}
	if strings.Join(postTags, ",") != strings.Join(wantTags, ",") {
		t.Fatalf("post tags = %v, want %v", postTags, wantTags)
	}
	if strings.Join(projectTags, ",") != strings.Join(wantTags, ",") {
		t.Fatalf("project tags = %v, want %v", projectTags, wantTags)
	}
	var nameFacetCount, designerFacetCount, publisherFacetCount int
	if err := pool.QueryRow(context.Background(), `
		SELECT
			COALESCE(jsonb_array_length(pattern_name_facets), 0),
			COALESCE(jsonb_array_length(pattern_designer_facets), 0),
			COALESCE(jsonb_array_length(pattern_publisher_facets), 0)
		FROM craftsky_project_posts WHERE uri = $1`, ev.URI).Scan(&nameFacetCount, &designerFacetCount, &publisherFacetCount); err != nil {
		t.Fatalf("select pattern facet counts: %v", err)
	}
	if nameFacetCount != 1 || designerFacetCount != 1 || publisherFacetCount != 1 {
		t.Fatalf("pattern facet counts = name:%d designer:%d publisher:%d, want 1 each", nameFacetCount, designerFacetCount, publisherFacetCount)
	}

	var mentions []string
	if err := pool.QueryRow(context.Background(), `
		SELECT array_agg(mentioned_did ORDER BY mentioned_did)
		FROM craftsky_post_mentions WHERE post_uri = $1`, ev.URI).Scan(&mentions); err != nil {
		t.Fatalf("select mentions: %v", err)
	}
	if len(mentions) != 1 || mentions[0] != "did:plc:alice" {
		t.Fatalf("mentions = %v, want [did:plc:alice]", mentions)
	}
}

func TestCraftskyPost_Create_ProjectFacetsStoreRawFutureShapes(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:futurefacet")
	idx := index.NewCraftskyPost(pool, testLogger())

	const projectJSON = `{
		"$type": "social.craftsky.feed.post",
		"text": "caption",
		"createdAt": "` + fixedCreatedAt + `",
		"project": {
			"common": {
				"craftType": "social.craftsky.feed.defs#knitting",
				"tags": ["structured"],
				"materials": [{
					"text": "future #fiber",
					"facets": [{"index":{"byteStart":7,"byteEnd":13},"features":[{"$type":"app.bsky.richtext.facet#futureTag","tag":"fiber","future":true}]}]
				}],
				"pattern": {
					"name": "#futurepattern",
					"nameFacets": [{"index":{"byteStart":0,"byteEnd":14},"features":[{"$type":"app.bsky.richtext.facet#futureTag","tag":"futurepattern","future":true}]}]
				}
			}
		}
	}`
	ev := tap.Event{
		URI:        "at://did:plc:futurefacet/social.craftsky.feed.post/future-facets",
		CID:        "bafyFutureFacets",
		DID:        "did:plc:futurefacet",
		Rkey:       "future-facets",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(projectJSON),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var rawProject, patternNameFacets string
	var projectTags []string
	if err := pool.QueryRow(context.Background(), `
		SELECT raw_project::text, pattern_name_facets::text, project_tags
		FROM craftsky_project_posts WHERE uri = $1`, ev.URI).Scan(&rawProject, &patternNameFacets, &projectTags); err != nil {
		t.Fatalf("select project: %v", err)
	}
	if !strings.Contains(rawProject, `"future": true`) && !strings.Contains(rawProject, `"future":true`) {
		t.Fatalf("raw_project lost future facet field: %s", rawProject)
	}
	if !strings.Contains(patternNameFacets, `futurepattern`) {
		t.Fatalf("pattern_name_facets not stored raw: %s", patternNameFacets)
	}
	if len(projectTags) != 1 || projectTags[0] != "structured" {
		t.Fatalf("project_tags = %v, want [structured]", projectTags)
	}
}

func TestCraftskyPost_Create_ProjectPatternFacetsIgnoreInvalidByteRanges(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:invalidfacet")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:invalidfacet/social.craftsky.feed.post/r",
		CID:        "bafyInvalidPatternFacets",
		DID:        "did:plc:invalidfacet",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "caption",
			"createdAt": "` + fixedCreatedAt + `",
			"project": {
				"common": {
					"craftType": "social.craftsky.feed.defs#knitting",
					"tags": ["structured-tag"],
					"pattern": {
						"name": "#hat",
						"nameFacets": [{"index":{"byteStart":0,"byteEnd":99},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"invalid-name-tag"}]}],
						"designerFacets": [{"index":{"byteStart":0,"byteEnd":8},"features":[{"$type":"app.bsky.richtext.facet#mention","did":"did:plc:ghost"}]}]
					}
				}
			}
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var tags []string
	if err := pool.QueryRow(context.Background(), `SELECT tags FROM craftsky_posts WHERE uri = $1`, ev.URI).Scan(&tags); err != nil {
		t.Fatalf("select tags: %v", err)
	}
	if len(tags) != 1 || tags[0] != "structured-tag" {
		t.Fatalf("tags = %v, want [structured-tag]", tags)
	}

	var mentionCount int
	if err := pool.QueryRow(context.Background(), `SELECT count(*) FROM craftsky_post_mentions WHERE post_uri = $1`, ev.URI).Scan(&mentionCount); err != nil {
		t.Fatalf("select mention count: %v", err)
	}
	if mentionCount != 0 {
		t.Fatalf("mention count = %d, want 0", mentionCount)
	}
}

func TestCraftskyPost_Create_KnittingDetailsPopulatesOnlyKnittingColumns(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:knit")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:knit/social.craftsky.feed.post/r",
		CID:        "bafyKnit",
		DID:        "did:plc:knit",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "knitting details",
			"createdAt": "` + fixedCreatedAt + `",
			"project": {
				"common": {"craftType": "social.craftsky.feed.defs#knitting"},
				"details": {
					"$type": "social.craftsky.project.knitting#details",
					"projectType": "sweater",
					"projectSubtype": "cardigan",
					"yarnWeight": "dk",
					"needleSizeMm": "4.5",
					"gauge": {"stitches": 22, "measurement": 10, "unit": "cm"},
					"finishedSize": "M",
					"hookSizeMm": "5.0",
					"piecingTechnique": "strip",
					"quiltingMethod": "hand",
					"size": "throw",
					"sizeMade": "12",
					"fitNotes": "snug"
				}
			}
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var (
		detailsType                                      *string
		rawDetails                                       *string
		knittingProjectType, knittingProjectSubtype      *string
		knittingYarnWeight, knittingNeedleSizeMM         *string
		knittingGauge, knittingFinishedSize              *string
		crochetProjectType, crochetProjectSubtype        *string
		crochetYarnWeight, crochetHookSizeMM             *string
		crochetGauge, crochetFinishedSize                *string
		quiltingProjectType, quiltingProjectSubtype      *string
		quiltingPiecingTechnique, quiltingQuiltingMethod *string
		quiltingSize                                     *string
		sewingProjectType, sewingProjectSubtype          *string
		sewingSizeMade, sewingFitNotes                   *string
	)
	if err := pool.QueryRow(context.Background(), `
		SELECT details_type, raw_details::text,
		       knitting_project_type, knitting_project_subtype, knitting_yarn_weight, knitting_needle_size_mm, knitting_gauge::text, knitting_finished_size,
		       crochet_project_type, crochet_project_subtype, crochet_yarn_weight, crochet_hook_size_mm, crochet_gauge::text, crochet_finished_size,
		       quilting_project_type, quilting_project_subtype, quilting_piecing_technique, quilting_quilting_method, quilting_size,
		       sewing_project_type, sewing_project_subtype, sewing_size_made, sewing_fit_notes
		FROM craftsky_project_posts WHERE uri = $1`, ev.URI).Scan(
		&detailsType, &rawDetails,
		&knittingProjectType, &knittingProjectSubtype, &knittingYarnWeight, &knittingNeedleSizeMM, &knittingGauge, &knittingFinishedSize,
		&crochetProjectType, &crochetProjectSubtype, &crochetYarnWeight, &crochetHookSizeMM, &crochetGauge, &crochetFinishedSize,
		&quiltingProjectType, &quiltingProjectSubtype, &quiltingPiecingTechnique, &quiltingQuiltingMethod, &quiltingSize,
		&sewingProjectType, &sewingProjectSubtype, &sewingSizeMade, &sewingFitNotes,
	); err != nil {
		t.Fatalf("select project details: %v", err)
	}
	if detailsType == nil || *detailsType != "social.craftsky.project.knitting#details" || rawDetails == nil || *rawDetails == "" {
		t.Fatalf("details type/raw = %v/%v", detailsType, rawDetails)
	}
	if knittingProjectType == nil || *knittingProjectType != "sweater" || knittingProjectSubtype == nil || *knittingProjectSubtype != "cardigan" || knittingYarnWeight == nil || *knittingYarnWeight != "dk" || knittingNeedleSizeMM == nil || *knittingNeedleSizeMM != "4.5" || knittingGauge == nil || knittingFinishedSize == nil || *knittingFinishedSize != "M" {
		t.Fatalf("knitting columns not populated as expected")
	}
	for name, got := range map[string]*string{
		"crochet_project_type": crochetProjectType, "crochet_project_subtype": crochetProjectSubtype, "crochet_yarn_weight": crochetYarnWeight, "crochet_hook_size_mm": crochetHookSizeMM, "crochet_gauge": crochetGauge, "crochet_finished_size": crochetFinishedSize,
		"quilting_project_type": quiltingProjectType, "quilting_project_subtype": quiltingProjectSubtype, "quilting_piecing_technique": quiltingPiecingTechnique, "quilting_quilting_method": quiltingQuiltingMethod, "quilting_size": quiltingSize,
		"sewing_project_type": sewingProjectType, "sewing_project_subtype": sewingProjectSubtype, "sewing_size_made": sewingSizeMade, "sewing_fit_notes": sewingFitNotes,
	} {
		if got != nil {
			t.Fatalf("%s = %q, want NULL for knitting details", name, *got)
		}
	}
}

func TestCraftskyPost_Create_ProjectReplyOrQuoteIsOrdinaryPost(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:standalone")
	idx := index.NewCraftskyPost(pool, testLogger())

	cases := []tap.Event{
		{
			URI:        "at://did:plc:standalone/social.craftsky.feed.post/reply-project",
			CID:        "bafyReplyProject",
			DID:        "did:plc:standalone",
			Rkey:       "reply-project",
			Collection: "social.craftsky.feed.post",
			Action:     "create",
			Record: json.RawMessage(`{
				"$type":"social.craftsky.feed.post",
				"text":"reply project",
				"createdAt":"` + fixedCreatedAt + `",
				"reply": {
					"root": {"uri":"at://did:plc:other/social.craftsky.feed.post/root", "cid":"bafyRoot"},
					"parent": {"uri":"at://did:plc:other/social.craftsky.feed.post/root", "cid":"bafyRoot"}
				},
				"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting","tags":["project-tag"]}}
			}`),
		},
		{
			URI:        "at://did:plc:standalone/social.craftsky.feed.post/quote-project",
			CID:        "bafyQuoteProject",
			DID:        "did:plc:standalone",
			Rkey:       "quote-project",
			Collection: "social.craftsky.feed.post",
			Action:     "create",
			Record: json.RawMessage(`{
				"$type":"social.craftsky.feed.post",
				"text":"quote project",
				"createdAt":"` + fixedCreatedAt + `",
				"embed": {
					"$type":"social.craftsky.feed.post#quoteEmbed",
					"record": {"uri":"at://did:plc:other/social.craftsky.feed.post/orig", "cid":"bafyOrig"}
				},
				"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting","tags":["project-tag"]}}
			}`),
		},
	}

	for _, ev := range cases {
		if err := idx.Handle(context.Background(), ev); err != nil {
			t.Fatalf("Handle %s: %v", ev.Rkey, err)
		}
		var isProject bool
		var projectCraftType *string
		var tags []string
		if err := pool.QueryRow(context.Background(), `SELECT is_project, project_craft_type, tags FROM craftsky_posts WHERE uri = $1`, ev.URI).Scan(&isProject, &projectCraftType, &tags); err != nil {
			t.Fatalf("select base %s: %v", ev.Rkey, err)
		}
		if isProject || projectCraftType != nil || len(tags) != 0 {
			t.Fatalf("%s project state = isProject=%v craft=%v tags=%v, want ordinary post", ev.Rkey, isProject, projectCraftType, tags)
		}
		assertProjectChildCount(t, pool, ev.URI.String(), 0)
	}
}

func TestCraftskyPost_UpdateClearsStructurallyInvalidPinsOnly(t *testing.T) {
	pool := hashtagIndexerTestPool(t)
	ctx := context.Background()
	const owner = "did:plc:pinned"
	seedCraftskyMember(t, pool, owner)
	idx := index.NewCraftskyPost(pool, testLogger())
	standard := tap.Event{
		URI:        "at://did:plc:pinned/social.craftsky.feed.post/standard",
		CID:        "cid-standard-1",
		DID:        owner,
		Rkey:       "standard",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type":"social.craftsky.feed.post",
			"text":"standard",
			"createdAt":"` + fixedCreatedAt + `"
		}`),
	}
	project := tap.Event{
		URI:        "at://did:plc:pinned/social.craftsky.feed.post/project",
		CID:        "cid-project-1",
		DID:        owner,
		Rkey:       "project",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type":"social.craftsky.feed.post",
			"text":"project",
			"createdAt":"` + fixedCreatedAt + `",
			"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting"}}
		}`),
	}
	if err := idx.Handle(ctx, standard); err != nil {
		t.Fatalf("create standard: %v", err)
	}
	if err := idx.Handle(ctx, project); err != nil {
		t.Fatalf("create project: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO profile_pins (
			owner_did, slot, post_uri, state_token, created_at, updated_at
		) VALUES
			($1, 'standard', $2, '00000000-0000-4000-8000-000000000001', now(), now()),
			($1, 'project', $3, '00000000-0000-4000-8000-000000000002', now(), now())
	`, owner, standard.URI, project.URI); err != nil {
		t.Fatalf("seed pins: %v", err)
	}

	standard.Action = "update"
	standard.CID = "cid-standard-2"
	standard.Record = json.RawMessage(`{
		"$type":"social.craftsky.feed.post",
		"text":"now a reply",
		"createdAt":"` + fixedCreatedAt + `",
		"reply":{
			"root":{"uri":"at://did:plc:other/social.craftsky.feed.post/root","cid":"root-cid"},
			"parent":{"uri":"at://did:plc:other/social.craftsky.feed.post/root","cid":"root-cid"}
		}
	}`)
	if err := idx.Handle(ctx, standard); err != nil {
		t.Fatalf("update standard into reply: %v", err)
	}
	assertStringQuery(t, pool, `SELECT slot FROM profile_pins ORDER BY slot`, []string{"project"})

	project.Action = "update"
	project.CID = "cid-project-2"
	project.Record = json.RawMessage(`{
		"$type":"social.craftsky.feed.post",
		"text":"no longer a project",
		"createdAt":"` + fixedCreatedAt + `"
	}`)
	if err := idx.Handle(ctx, project); err != nil {
		t.Fatalf("update project into standard: %v", err)
	}
	assertStringQuery(t, pool, `SELECT slot FROM profile_pins ORDER BY slot`, nil)
}

func TestCraftskyPost_Create_GeneralPostHasNoProjectRow(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:g")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:g/social.craftsky.feed.post/r",
		CID:        "bafyG",
		DID:        "did:plc:g",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{"$type":"social.craftsky.feed.post","text":"general","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var isProject bool
	var projectCraftType *string
	if err := pool.QueryRow(context.Background(), `SELECT is_project, project_craft_type FROM craftsky_posts WHERE uri = $1`, ev.URI).Scan(&isProject, &projectCraftType); err != nil {
		t.Fatalf("select base flags: %v", err)
	}
	if isProject || projectCraftType != nil {
		t.Fatalf("general post flags = (%v, %v), want false nil", isProject, projectCraftType)
	}
	var childCount int
	if err := pool.QueryRow(context.Background(), `SELECT COUNT(*) FROM craftsky_project_posts WHERE uri = $1`, ev.URI).Scan(&childCount); err != nil {
		t.Fatalf("count child rows: %v", err)
	}
	if childCount != 0 {
		t.Fatalf("project child rows = %d, want 0", childCount)
	}
}

func TestCraftskyPost_Create_WithTagsFromFacets(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:t")
	idx := index.NewCraftskyPost(pool, testLogger())

	// Two #tag features (one duplicate after lowercasing/trimming) and
	// one #link feature that must NOT contribute a tag.
	ev := tap.Event{
		URI:        "at://did:plc:t/social.craftsky.feed.post/r",
		CID:        "bafyT",
		DID:        "did:plc:t",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "with tags #FairIsle #fairisle and a link",
			"createdAt": "` + fixedCreatedAt + `",
			"facets": [
				{
					"index": {"byteStart": 11, "byteEnd": 20},
					"features": [{"$type": "app.bsky.richtext.facet#tag", "tag": "FairIsle"}]
				},
				{
					"index": {"byteStart": 21, "byteEnd": 30},
					"features": [{"$type": "app.bsky.richtext.facet#tag", "tag": "  fairisle "}]
				},
				{
					"index": {"byteStart": 35, "byteEnd": 39},
					"features": [{"$type": "app.bsky.richtext.facet#link", "uri": "https://example.com"}]
				}
			]
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var (
		tags   []string
		facets *string
	)
	if err := pool.QueryRow(context.Background(),
		`SELECT tags, facets::text FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&tags, &facets); err != nil {
		t.Fatalf("select: %v", err)
	}
	if len(tags) != 1 || tags[0] != "fairisle" {
		t.Errorf("tags = %v, want [fairisle]", tags)
	}
	if facets == nil {
		t.Errorf("facets column should be populated; got NULL")
	}

	// Forward-compat: the stored facets must carry $type discriminators on
	// each feature so a future read endpoint can route renders. The generated
	// MarshalJSON adds these — this test guards against silently dropping them.
	var facetsParsed []map[string]any
	if err := json.Unmarshal([]byte(*facets), &facetsParsed); err != nil {
		t.Fatalf("parse facets JSON: %v", err)
	}
	if len(facetsParsed) != 3 {
		t.Fatalf("facets count = %d, want 3", len(facetsParsed))
	}
	features, _ := facetsParsed[0]["features"].([]any)
	if len(features) == 0 {
		t.Fatalf("facets[0].features missing")
	}
	feat0, _ := features[0].(map[string]any)
	if feat0["$type"] != "app.bsky.richtext.facet#tag" {
		t.Errorf("facets[0].features[0].$type = %v, want app.bsky.richtext.facet#tag", feat0["$type"])
	}
}

func TestCraftskyPost_MalformedCreatedAt_Errors(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:bad")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:bad/social.craftsky.feed.post/r",
		CID:        "bafyBAD",
		DID:        "did:plc:bad",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{"text":"x","createdAt":"not-a-timestamp"}`),
	}
	if err := idx.Handle(context.Background(), ev); err == nil {
		t.Error("want error for unparseable createdAt; got nil")
	}

	var count int
	_ = pool.QueryRow(context.Background(),
		`SELECT count(*) FROM craftsky_posts WHERE uri = $1`, ev.URI).Scan(&count)
	if count != 0 {
		t.Errorf("count = %d, want 0 (malformed event must not insert a row)", count)
	}
}

func TestCraftskyPost_Create_WithImages(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:i")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:i/social.craftsky.feed.post/r",
		CID:        "bafyI",
		DID:        "did:plc:i",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "post with images",
			"createdAt": "` + fixedCreatedAt + `",
			"images": [
				{
					"image": {"$type":"blob","ref":{"$link":"bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe"},"mimeType":"image/jpeg","size":12345},
					"alt": "first photo"
				},
				{
					"image": {"$type":"blob","ref":{"$link":"bafkreidjq52a7nre4puzipwf3gwfkgnxftvbwnp3jppfogo7her2g3ai64"},"mimeType":"image/png","size":54321},
					"alt": "second photo"
				}
			]
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var imagesJSON string
	if err := pool.QueryRow(context.Background(),
		`SELECT images::text FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&imagesJSON); err != nil {
		t.Fatalf("select: %v", err)
	}
	var images []map[string]any
	if err := json.Unmarshal([]byte(imagesJSON), &images); err != nil {
		t.Fatalf("decode images: %v (raw=%s)", err, imagesJSON)
	}
	if len(images) != 2 {
		t.Fatalf("len(images) = %d, want 2", len(images))
	}
	if images[0]["cid"] != "bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe" || images[0]["mime"] != "image/jpeg" || images[0]["alt"] != "first photo" {
		t.Errorf("images[0] = %v", images[0])
	}
	if images[1]["cid"] != "bafkreidjq52a7nre4puzipwf3gwfkgnxftvbwnp3jppfogo7her2g3ai64" || images[1]["mime"] != "image/png" || images[1]["alt"] != "second photo" {
		t.Errorf("images[1] = %v", images[1])
	}
}

func TestCraftskyPost_Create_WithImages_StoresSizeAndAspectRatio(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:is")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:is/social.craftsky.feed.post/r",
		CID:        "bafyIS",
		DID:        "did:plc:is",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "post with image metadata",
			"createdAt": "` + fixedCreatedAt + `",
			"images": [
				{
					"image": {"$type":"blob","ref":{"$link":"bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe"},"mimeType":"image/jpeg","size":253496},
					"alt": "project photo",
					"aspectRatio": {"width":919,"height":2000}
				}
			]
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var imagesJSON string
	if err := pool.QueryRow(context.Background(),
		`SELECT images::text FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&imagesJSON); err != nil {
		t.Fatalf("select: %v", err)
	}
	var images []map[string]any
	if err := json.Unmarshal([]byte(imagesJSON), &images); err != nil {
		t.Fatalf("decode images: %v (raw=%s)", err, imagesJSON)
	}
	if len(images) != 1 {
		t.Fatalf("len(images) = %d, want 1", len(images))
	}
	if images[0]["cid"] != "bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe" || images[0]["mime"] != "image/jpeg" || images[0]["alt"] != "project photo" {
		t.Fatalf("images[0] core fields = %v", images[0])
	}
	if images[0]["size"] != float64(253496) {
		t.Fatalf("images[0].size = %v, want 253496", images[0]["size"])
	}
	aspect, ok := images[0]["aspectRatio"].(map[string]any)
	if !ok {
		t.Fatalf("images[0].aspectRatio = %T %v", images[0]["aspectRatio"], images[0]["aspectRatio"])
	}
	if aspect["width"] != float64(919) || aspect["height"] != float64(2000) {
		t.Fatalf("aspectRatio = %v", aspect)
	}
}

func TestCraftskyPost_Create_WithReply(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:r")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:r/social.craftsky.feed.post/reply",
		CID:        "bafyR",
		DID:        "did:plc:r",
		Rkey:       "reply",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "reply text",
			"createdAt": "` + fixedCreatedAt + `",
			"reply": {
				"root":   {"uri": "at://did:plc:author/social.craftsky.feed.post/root",   "cid": "bafyRoot"},
				"parent": {"uri": "at://did:plc:author/social.craftsky.feed.post/parent", "cid": "bafyParent"}
			}
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var rootURI, rootCID, parentURI, parentCID string
	if err := pool.QueryRow(context.Background(), `
		SELECT reply_root_uri, reply_root_cid, reply_parent_uri, reply_parent_cid
		FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&rootURI, &rootCID, &parentURI, &parentCID); err != nil {
		t.Fatalf("select: %v", err)
	}
	if rootURI != "at://did:plc:author/social.craftsky.feed.post/root" || rootCID != "bafyRoot" {
		t.Errorf("root = (%q, %q)", rootURI, rootCID)
	}
	if parentURI != "at://did:plc:author/social.craftsky.feed.post/parent" || parentCID != "bafyParent" {
		t.Errorf("parent = (%q, %q)", parentURI, parentCID)
	}
}

func TestCraftskyPost_Create_WithQuote(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:q")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:q/social.craftsky.feed.post/quote",
		CID:        "bafyQ",
		DID:        "did:plc:q",
		Rkey:       "quote",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "quoting another post",
			"createdAt": "` + fixedCreatedAt + `",
			"embed": {
				"$type": "social.craftsky.feed.post#quoteEmbed",
				"record": {"uri": "at://did:plc:other/social.craftsky.feed.post/orig", "cid": "bafyOrig"}
			}
		}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var quoteURI, quoteCID string
	if err := pool.QueryRow(context.Background(), `
		SELECT quote_uri, quote_cid FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&quoteURI, &quoteCID); err != nil {
		t.Fatalf("select: %v", err)
	}
	if quoteURI != "at://did:plc:other/social.craftsky.feed.post/orig" || quoteCID != "bafyOrig" {
		t.Errorf("quote = (%q, %q)", quoteURI, quoteCID)
	}
}

func TestCraftskyPost_FederatedImagesAndExternalLifecycleUsesImagesWin(t *testing.T) {
	pool := hashtagIndexerTestPool(t)
	ctx := context.Background()
	seedCraftskyMember(t, pool, "did:plc:external")
	idx := index.NewCraftskyPost(pool, testLogger())

	event := tap.Event{
		URI:        "at://did:plc:external/social.craftsky.feed.post/mixed",
		CID:        "bafyMixed1",
		DID:        "did:plc:external",
		Rkey:       "mixed",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type":"social.craftsky.feed.post",
			"text":"mixed federated record",
			"createdAt":"` + fixedCreatedAt + `",
			"images":[{"image":{"$type":"blob","ref":{"$link":"bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe"},"mimeType":"image/jpeg","size":253496},"alt":"photo"}],
			"embed":{"$type":"app.bsky.embed.external","external":{"uri":"https://external.example/one","title":"External one","description":"Description"}}
		}`),
	}
	if err := idx.Handle(ctx, event); err != nil {
		t.Fatalf("create: %v", err)
	}

	var firstIndexedAt time.Time
	if err := pool.QueryRow(ctx, `SELECT indexed_at FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&firstIndexedAt); err != nil {
		t.Fatalf("read first indexed_at: %v", err)
	}
	if err := idx.Handle(ctx, event); err != nil {
		t.Fatalf("replay: %v", err)
	}
	var replayIndexedAt time.Time
	if err := pool.QueryRow(ctx, `SELECT indexed_at FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&replayIndexedAt); err != nil {
		t.Fatalf("read replay indexed_at: %v", err)
	}
	if !firstIndexedAt.Equal(replayIndexedAt) {
		t.Fatalf("indexed_at changed on replay: %s -> %s", firstIndexedAt, replayIndexedAt)
	}
	disabled := index.NewCraftskyPostWithVideoPolicy(pool, testLogger(), false)
	if err := disabled.Handle(ctx, event); err != nil {
		t.Fatalf("disable launch video projection: %v", err)
	}
	var disabledCount int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&disabledCount); err != nil || disabledCount != 1 {
		t.Fatalf("disabled video projection count=%d err=%v", disabledCount, err)
	}

	event.Action = "update"
	event.CID = "bafyMixed2"
	event.Record = json.RawMessage(`{
		"$type":"social.craftsky.feed.post",
		"text":"updated mixed federated record",
		"createdAt":"` + fixedCreatedAt + `",
		"images":[{"image":{"$type":"blob","ref":{"$link":"bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe"},"mimeType":"image/jpeg","size":253496},"alt":"updated photo"}],
		"embed":{"$type":"app.bsky.embed.external","external":{"uri":"https://external.example/two","title":"External two","description":"Updated"}}
	}`)
	if err := idx.Handle(ctx, event); err != nil {
		t.Fatalf("update: %v", err)
	}

	var rawRecord, rawEmbed, images json.RawMessage
	if err := pool.QueryRow(ctx, `SELECT record, record -> 'embed', images FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&rawRecord, &rawEmbed, &images); err != nil {
		t.Fatalf("read updated record: %v", err)
	}
	var stored map[string]any
	if err := json.Unmarshal(rawRecord, &stored); err != nil {
		t.Fatalf("decode stored record: %v", err)
	}
	if stored["embed"] == nil || stored["images"] == nil {
		t.Fatalf("stored record lost mixed union fields: %#v", stored)
	}
	response := api.BuildPostResponse(&api.PostRow{DID: event.DID.String(), Images: images, RawEmbed: rawEmbed}, "external.example")
	if len(response.Images) != 1 || response.External != nil {
		t.Fatalf("images-win response = images:%d external:%#v", len(response.Images), response.External)
	}

	event.Action = "delete"
	event.Record = nil
	if err := idx.Handle(ctx, event); err != nil {
		t.Fatalf("delete: %v", err)
	}
	var count int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&count); err != nil {
		t.Fatalf("count after delete: %v", err)
	}
	if count != 0 {
		t.Fatalf("rows after delete = %d, want 0", count)
	}
}

func TestCraftskyPost_Replay_PreservesIndexedAt(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:rp")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:rp/social.craftsky.feed.post/r",
		CID:        "bafyRP",
		DID:        "did:plc:rp",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{"text":"once","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatal(err)
	}

	var firstIndexedAt string
	if err := pool.QueryRow(context.Background(),
		`SELECT indexed_at::text FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&firstIndexedAt); err != nil {
		t.Fatalf("select first indexed_at: %v", err)
	}

	// Replay identical event.
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatal(err)
	}

	var secondIndexedAt string
	if err := pool.QueryRow(context.Background(),
		`SELECT indexed_at::text FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&secondIndexedAt); err != nil {
		t.Fatalf("select second indexed_at: %v", err)
	}

	if firstIndexedAt != secondIndexedAt {
		t.Errorf("indexed_at changed on replay: %q -> %q", firstIndexedAt, secondIndexedAt)
	}
}

func TestCraftskyPostVideoIndexingValidationAndIdempotence(t *testing.T) {
	pool := hashtagIndexerTestPool(t)
	ctx := context.Background()
	seedCraftskyMember(t, pool, "did:plc:video")
	idx := index.NewCraftskyPost(pool, testLogger())
	event := tap.Event{
		URI: "at://did:plc:video/social.craftsky.feed.post/video", CID: "bafyVideo1",
		DID: "did:plc:video", Rkey: "video", Collection: "social.craftsky.feed.post", Action: "create",
		Record: json.RawMessage(`{"$type":"social.craftsky.feed.post","text":"video","createdAt":"` + fixedCreatedAt + `","embed":{"$type":"app.bsky.embed.video","video":{"$type":"blob","ref":{"$link":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},"mimeType":"video/mp4","size":123},"alt":"description","aspectRatio":{"width":16,"height":9},"captions":[{"lang":"en","file":{"$type":"blob","ref":{"$link":"bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe"},"mimeType":"text/vtt","size":20}}]}}`),
	}
	if err := idx.Handle(ctx, event); err != nil {
		t.Fatalf("create: %v", err)
	}
	var firstIndexedAt time.Time
	var rawEmbed json.RawMessage
	if err := pool.QueryRow(ctx, `SELECT indexed_at, record -> 'embed' FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&firstIndexedAt, &rawEmbed); err != nil {
		t.Fatal(err)
	}
	response := api.BuildPostResponse(&api.PostRow{DID: event.DID.String(), Rkey: event.Rkey.String(), RawEmbed: rawEmbed}, "video.example")
	if response.Video == nil || response.Video.CID == "" || len(response.Video.Captions) != 1 {
		t.Fatalf("video projection = %+v", response.Video)
	}
	if err := idx.Handle(ctx, event); err != nil {
		t.Fatalf("replay: %v", err)
	}
	var replayIndexedAt time.Time
	if err := pool.QueryRow(ctx, `SELECT indexed_at FROM craftsky_posts WHERE uri=$1`, event.URI).Scan(&replayIndexedAt); err != nil {
		t.Fatal(err)
	}
	if !firstIndexedAt.Equal(replayIndexedAt) {
		t.Fatalf("replay changed indexed_at: %s -> %s", firstIndexedAt, replayIndexedAt)
	}

	malformed := event
	malformed.URI = "at://did:plc:video/social.craftsky.feed.post/bad-video"
	malformed.Rkey = "bad-video"
	malformed.CID = "bafyVideoBad"
	malformed.Record = json.RawMessage(`{"$type":"social.craftsky.feed.post","text":"bad","createdAt":"` + fixedCreatedAt + `","embed":{"$type":"app.bsky.embed.video","video":{"ref":{"$link":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},"mimeType":"video/mp4","size":123},"captions":[{"lang":"en","file":{"ref":{"$link":"bafkreigxxxkul4e5rjz4fomqgn6ieeoxbcqeztmxjbrhnbpe7r44ya4ahe"},"mimeType":"text/plain","size":20}}]}}`)
	if err := idx.Handle(ctx, malformed); err == nil {
		t.Fatal("malformed video indexed without error")
	}
	var count int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_posts WHERE uri=$1`, malformed.URI).Scan(&count); err != nil || count != 0 {
		t.Fatalf("malformed row count=%d err=%v", count, err)
	}
}

func TestCraftskyPost_Replay_PreservesMentionIndexedAt(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:mentionreplay")
	idx := index.NewCraftskyPost(pool, testLogger())
	ctx := context.Background()

	ev := tap.Event{
		URI:        "at://did:plc:mentionreplay/social.craftsky.feed.post/r",
		CID:        "bafyMentionReplay",
		DID:        "did:plc:mentionreplay",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "hi @alice",
			"createdAt": "` + fixedCreatedAt + `",
			"facets": [{"index":{"byteStart":3,"byteEnd":9},"features":[{"$type":"app.bsky.richtext.facet#mention","did":"did:plc:alice"}]}]
		}`),
	}
	if err := idx.Handle(ctx, ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	sentinel := time.Date(2020, 1, 2, 3, 4, 5, 0, time.UTC)
	if _, err := pool.Exec(ctx, `UPDATE craftsky_post_mentions SET indexed_at = $1 WHERE post_uri = $2 AND mentioned_did = $3`, sentinel, ev.URI, "did:plc:alice"); err != nil {
		t.Fatalf("set sentinel indexed_at: %v", err)
	}
	if err := idx.Handle(ctx, ev); err != nil {
		t.Fatalf("replay Handle: %v", err)
	}

	var indexedAt time.Time
	if err := pool.QueryRow(ctx, `SELECT indexed_at FROM craftsky_post_mentions WHERE post_uri = $1 AND mentioned_did = $2`, ev.URI, "did:plc:alice").Scan(&indexedAt); err != nil {
		t.Fatalf("select mention indexed_at: %v", err)
	}
	if !indexedAt.Equal(sentinel) {
		t.Fatalf("mention indexed_at = %s, want %s", indexedAt, sentinel)
	}
}

func TestCraftskyPost_Update_NewCID_ReplacesRow(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:u")
	idx := index.NewCraftskyPost(pool, testLogger())
	ctx := context.Background()

	create := tap.Event{
		URI:        "at://did:plc:u/social.craftsky.feed.post/r",
		CID:        "bafy1",
		DID:        "did:plc:u",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{"text":"original","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(ctx, create); err != nil {
		t.Fatal(err)
	}

	var firstIndexedAt string
	if err := pool.QueryRow(ctx,
		`SELECT indexed_at::text FROM craftsky_posts WHERE uri = $1`, create.URI).
		Scan(&firstIndexedAt); err != nil {
		t.Fatalf("select first indexed_at: %v", err)
	}

	update := create
	update.CID = "bafy2"
	update.Action = "update"
	update.Record = json.RawMessage(`{"text":"edited","createdAt":"` + fixedCreatedAt + `"}`)
	if err := idx.Handle(ctx, update); err != nil {
		t.Fatal(err)
	}

	var (
		text, cid       string
		secondIndexedAt string
	)
	if err := pool.QueryRow(ctx,
		`SELECT text, cid, indexed_at::text FROM craftsky_posts WHERE uri = $1`, create.URI).
		Scan(&text, &cid, &secondIndexedAt); err != nil {
		t.Fatalf("select after update: %v", err)
	}
	if text != "edited" {
		t.Errorf("text = %q, want edited", text)
	}
	if cid != "bafy2" {
		t.Errorf("cid = %q, want bafy2", cid)
	}
	if secondIndexedAt == firstIndexedAt {
		t.Errorf("indexed_at did not advance: %q stayed", firstIndexedAt)
	}
}

func TestCraftskyPost_Update_ProjectTagsRefreshWhenOnlyCaptionFacetsChange(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:projecttags")
	idx := index.NewCraftskyPost(pool, testLogger())
	ctx := context.Background()

	create := tap.Event{
		URI:        "at://did:plc:projecttags/social.craftsky.feed.post/r",
		CID:        "bafyProjectTags1",
		DID:        "did:plc:projecttags",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type": "social.craftsky.feed.post",
			"text": "caption #one",
			"createdAt": "` + fixedCreatedAt + `",
			"facets": [{"index":{"byteStart":8,"byteEnd":12},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"one"}]}],
			"project": {"common":{"craftType":"social.craftsky.feed.defs#knitting"}}
		}`),
	}
	if err := idx.Handle(ctx, create); err != nil {
		t.Fatalf("create Handle: %v", err)
	}

	update := create
	update.Action = "update"
	update.CID = "bafyProjectTags2"
	update.Record = json.RawMessage(`{
		"$type": "social.craftsky.feed.post",
		"text": "caption #two",
		"createdAt": "` + fixedCreatedAt + `",
		"facets": [{"index":{"byteStart":8,"byteEnd":12},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"two"}]}],
		"project": {"common":{"craftType":"social.craftsky.feed.defs#knitting"}}
	}`)
	if err := idx.Handle(ctx, update); err != nil {
		t.Fatalf("update Handle: %v", err)
	}

	var projectTags []string
	if err := pool.QueryRow(ctx, `SELECT project_tags FROM craftsky_project_posts WHERE uri = $1`, create.URI).Scan(&projectTags); err != nil {
		t.Fatalf("select project tags: %v", err)
	}
	if len(projectTags) != 1 || projectTags[0] != "two" {
		t.Fatalf("project_tags = %v, want [two]", projectTags)
	}
}

func TestCraftskyPost_ProjectUpdateRemovalUnknownDetailsAndDeleteConverge(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:conv")
	idx := index.NewCraftskyPost(pool, testLogger())
	ctx := context.Background()

	create := tap.Event{
		URI:        "at://did:plc:conv/social.craftsky.feed.post/r",
		CID:        "bafyCreate",
		DID:        "did:plc:conv",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record: json.RawMessage(`{
			"$type":"social.craftsky.feed.post",
			"text":"project",
			"createdAt":"` + fixedCreatedAt + `",
			"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting"}}
		}`),
	}
	if err := idx.Handle(ctx, create); err != nil {
		t.Fatalf("create Handle: %v", err)
	}
	assertProjectChildCount(t, pool, create.URI.String(), 1)

	removeProject := create
	removeProject.Action = "update"
	removeProject.CID = "bafyGeneral"
	removeProject.Record = json.RawMessage(`{"$type":"social.craftsky.feed.post","text":"now general","createdAt":"` + fixedCreatedAt + `"}`)
	if err := idx.Handle(ctx, removeProject); err != nil {
		t.Fatalf("remove project Handle: %v", err)
	}
	var isProject bool
	var projectCraftType *string
	if err := pool.QueryRow(ctx, `SELECT is_project, project_craft_type FROM craftsky_posts WHERE uri = $1`, create.URI).Scan(&isProject, &projectCraftType); err != nil {
		t.Fatalf("select base after removal: %v", err)
	}
	if isProject || projectCraftType != nil {
		t.Fatalf("after project removal flags = (%v, %v), want false nil", isProject, projectCraftType)
	}
	assertProjectChildCount(t, pool, create.URI.String(), 0)

	unknownProject := create
	unknownProject.Action = "update"
	unknownProject.CID = "bafyUnknown"
	unknownProject.Record = json.RawMessage(`{
		"$type":"social.craftsky.feed.post",
		"text":"future project",
		"createdAt":"` + fixedCreatedAt + `",
		"project":{
			"common":{"craftType":"social.craftsky.feed.defs#future"},
			"details":{"$type":"social.craftsky.project.future#details","newField":"kept","projectType":"future-type"}
		}
	}`)
	if err := idx.Handle(ctx, unknownProject); err != nil {
		t.Fatalf("unknown project Handle: %v", err)
	}
	var detailsType, rawDetails, knittingProjectType, crochetProjectType, quiltingProjectType, sewingProjectType *string
	if err := pool.QueryRow(ctx, `
		SELECT details_type, raw_details::text, knitting_project_type, crochet_project_type, quilting_project_type, sewing_project_type
		FROM craftsky_project_posts WHERE uri = $1`, create.URI).
		Scan(&detailsType, &rawDetails, &knittingProjectType, &crochetProjectType, &quiltingProjectType, &sewingProjectType); err != nil {
		t.Fatalf("select unknown details: %v", err)
	}
	if detailsType == nil || *detailsType != "social.craftsky.project.future#details" || rawDetails == nil || !strings.Contains(*rawDetails, "newField") {
		t.Fatalf("unknown details not preserved: type=%v raw=%v", detailsType, rawDetails)
	}
	if knittingProjectType != nil || crochetProjectType != nil || quiltingProjectType != nil || sewingProjectType != nil {
		t.Fatalf("known craft columns populated for unknown details: knitting=%v crochet=%v quilting=%v sewing=%v", knittingProjectType, crochetProjectType, quiltingProjectType, sewingProjectType)
	}

	del := tap.Event{URI: create.URI, DID: create.DID, Rkey: create.Rkey, Collection: "social.craftsky.feed.post", Action: "delete"}
	if err := idx.Handle(ctx, del); err != nil {
		t.Fatalf("delete Handle: %v", err)
	}
	var baseCount int
	if err := pool.QueryRow(ctx, `SELECT COUNT(*) FROM craftsky_posts WHERE uri = $1`, create.URI).Scan(&baseCount); err != nil {
		t.Fatalf("count base after delete: %v", err)
	}
	if baseCount != 0 {
		t.Fatalf("base rows after delete = %d, want 0", baseCount)
	}
	assertProjectChildCount(t, pool, create.URI.String(), 0)
}

func assertProjectChildCount(t *testing.T, pool *pgxpool.Pool, uri string, want int) {
	t.Helper()
	var got int
	if err := pool.QueryRow(context.Background(), `SELECT COUNT(*) FROM craftsky_project_posts WHERE uri = $1`, uri).Scan(&got); err != nil {
		t.Fatalf("count project rows: %v", err)
	}
	if got != want {
		t.Fatalf("project child rows for %s = %d, want %d", uri, got, want)
	}
}

func TestCraftskyPost_Update_BeforeCreate_TreatedAsCreate(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:ub")
	idx := index.NewCraftskyPost(pool, testLogger())

	ev := tap.Event{
		URI:        "at://did:plc:ub/social.craftsky.feed.post/r",
		CID:        "bafyUB",
		DID:        "did:plc:ub",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "update",
		Record:     json.RawMessage(`{"text":"hi","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(context.Background(), ev); err != nil {
		t.Fatalf("Handle: %v", err)
	}

	var count int
	if err := pool.QueryRow(context.Background(),
		`SELECT count(*) FROM craftsky_posts WHERE uri = $1`, ev.URI).
		Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 1 {
		t.Errorf("count = %d, want 1 (update-before-create must insert)", count)
	}
}

func TestCraftskyPost_Delete(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:d")
	idx := index.NewCraftskyPost(pool, testLogger())
	ctx := context.Background()

	create := tap.Event{
		URI:        "at://did:plc:d/social.craftsky.feed.post/r",
		CID:        "bafyD",
		DID:        "did:plc:d",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{"text":"to delete","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(ctx, create); err != nil {
		t.Fatal(err)
	}

	del := tap.Event{
		URI: create.URI, DID: create.DID, Rkey: create.Rkey,
		Collection: "social.craftsky.feed.post",
		Action:     "delete",
	}
	if err := idx.Handle(ctx, del); err != nil {
		t.Fatalf("delete Handle: %v", err)
	}

	var count int
	_ = pool.QueryRow(ctx,
		`SELECT count(*) FROM craftsky_posts WHERE uri = $1`, create.URI).Scan(&count)
	if count != 0 {
		t.Errorf("count = %d, want 0 after delete", count)
	}
}

func TestCraftskyPost_Delete_Nonexistent_NoOp(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	idx := index.NewCraftskyPost(pool, testLogger())

	del := tap.Event{
		URI:        "at://did:plc:none/social.craftsky.feed.post/r",
		DID:        "did:plc:none",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "delete",
	}
	if err := idx.Handle(context.Background(), del); err != nil {
		t.Errorf("delete-of-nonexistent should be no-op; got %v", err)
	}
}

func TestCraftskyPost_DeleteCleanupErrorRedactsSavedURI(t *testing.T) {
	const privateURISentinel = "at://did:plc:private-owner/social.craftsky.feed.post/private-saved-uri"
	ddlWithoutSavedPosts := strings.Replace(craftskyPostsDDL, `
CREATE TABLE saved_posts (
    owner_did TEXT NOT NULL REFERENCES craftsky_profiles(did) ON DELETE CASCADE,
    post_uri  TEXT NOT NULL REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    folder_id UUID,
    saved_at  TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (owner_did, post_uri)
);
`, "", 1)
	pool := postIndexerTestPool(t, ddlWithoutSavedPosts)
	idx := index.NewCraftskyPost(pool, testLogger())

	err := idx.Handle(context.Background(), tap.Event{
		URI:        syntax.ATURI(privateURISentinel),
		DID:        "did:plc:private-owner",
		Rkey:       "private-saved-uri",
		Collection: "social.craftsky.feed.post",
		Action:     "delete",
	})
	if err == nil {
		t.Fatal("delete without saved_posts table succeeded, want cleanup error")
	}
	if strings.Contains(err.Error(), privateURISentinel) {
		t.Fatalf("cleanup error leaked private saved URI: %v", err)
	}
}

func TestCraftskyPost_Delete_CleansExactAndDescendantSavesOnly(t *testing.T) {
	t.Parallel()

	const (
		rootURI       = "at://did:plc:author/social.craftsky.feed.post/root"
		commentURI    = "at://did:plc:author/social.craftsky.feed.post/comment"
		parentURI     = "at://did:plc:author/social.craftsky.feed.post/parent"
		targetURI     = "at://did:plc:author/social.craftsky.feed.post/target"
		safetyURI     = "at://did:plc:author/social.craftsky.feed.post/safety"
		unrelatedURI  = "at://did:plc:author/social.craftsky.feed.post/unrelated"
		missingParent = "at://did:plc:author/social.craftsky.feed.post/missing"
	)

	tests := []struct {
		name              string
		deleteURI         string
		wantSaved         []string
		wantRetainedPosts []string
	}{
		{
			name:              "exact target",
			deleteURI:         targetURI,
			wantSaved:         []string{commentURI, parentURI, rootURI, safetyURI, unrelatedURI},
			wantRetainedPosts: []string{commentURI, parentURI, rootURI, safetyURI, unrelatedURI},
		},
		{
			name:              "intermediate ancestor",
			deleteURI:         parentURI,
			wantSaved:         []string{commentURI, rootURI, safetyURI, unrelatedURI},
			wantRetainedPosts: []string{commentURI, rootURI, safetyURI, targetURI, unrelatedURI},
		},
		{
			name:              "root including missing-parent safety-net descendant",
			deleteURI:         rootURI,
			wantSaved:         []string{unrelatedURI},
			wantRetainedPosts: []string{commentURI, parentURI, safetyURI, targetURI, unrelatedURI},
		},
	}

	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()
			pool := hashtagIndexerTestPool(t)
			ctx := context.Background()
			seedCraftskyMember(t, pool, "did:plc:alice")
			seedCraftskyMember(t, pool, "did:plc:author")

			posts := []struct {
				uri    string
				root   *string
				parent *string
			}{
				{uri: rootURI},
				{uri: commentURI, root: stringPointer(rootURI), parent: stringPointer(rootURI)},
				{uri: parentURI, root: stringPointer(rootURI), parent: stringPointer(commentURI)},
				{uri: targetURI, root: stringPointer(rootURI), parent: stringPointer(parentURI)},
				{uri: safetyURI, root: stringPointer(rootURI), parent: stringPointer(missingParent)},
				{uri: unrelatedURI},
			}
			for i, post := range posts {
				if _, err := pool.Exec(ctx, `
					INSERT INTO craftsky_posts (
						uri, did, rkey, cid, text, record, created_at,
						reply_root_uri, reply_parent_uri
					) VALUES ($1, 'did:plc:author', $2, $3, '', '{}', $4, $5, $6)
				`, post.uri, fmt.Sprintf("r%d", i), fmt.Sprintf("cid%d", i), testTime(t), post.root, post.parent); err != nil {
					t.Fatalf("seed post %s: %v", post.uri, err)
				}
				if _, err := pool.Exec(ctx, `
					INSERT INTO saved_posts (owner_did, post_uri, saved_at)
					VALUES ('did:plc:alice', $1, $2)
				`, post.uri, testTime(t)); err != nil {
					t.Fatalf("seed save %s: %v", post.uri, err)
				}
			}

			idx := index.NewCraftskyPost(pool, testLogger())
			if err := idx.Handle(ctx, tap.Event{
				URI:        syntax.ATURI(test.deleteURI),
				DID:        "did:plc:author",
				Collection: "social.craftsky.feed.post",
				Action:     "delete",
			}); err != nil {
				t.Fatalf("delete Handle: %v", err)
			}

			assertStringQuery(t, pool, `SELECT post_uri FROM saved_posts ORDER BY post_uri`, test.wantSaved)
			assertStringQuery(t, pool, `SELECT uri FROM craftsky_posts ORDER BY uri`, test.wantRetainedPosts)
		})
	}
}

func TestCraftskyPost_PreservesPublicRecordOnMembershipDelete(t *testing.T) {
	t.Parallel()
	pool := hashtagIndexerTestPool(t)
	seedCraftskyMember(t, pool, "did:plc:cc")
	idx := index.NewCraftskyPost(pool, testLogger())
	ctx := context.Background()

	create := tap.Event{
		URI:        "at://did:plc:cc/social.craftsky.feed.post/r",
		CID:        "bafyCC",
		DID:        "did:plc:cc",
		Rkey:       "r",
		Collection: "social.craftsky.feed.post",
		Action:     "create",
		Record:     json.RawMessage(`{"text":"must survive membership loss","createdAt":"` + fixedCreatedAt + `"}`),
	}
	if err := idx.Handle(ctx, create); err != nil {
		t.Fatal(err)
	}

	// Membership loss hides public records at read time; it must not delete the
	// indexed source record that can become eligible again on rejoin.
	if _, err := pool.Exec(ctx,
		`DELETE FROM craftsky_profiles WHERE did = $1`, create.DID); err != nil {
		t.Fatalf("delete profile: %v", err)
	}

	var count int
	_ = pool.QueryRow(ctx,
		`SELECT count(*) FROM craftsky_posts WHERE did = $1`, create.DID).Scan(&count)
	if count != 1 {
		t.Errorf("post count = %d after profile delete, want 1 retained public record", count)
	}
}

// IR-001 / UT-006, IT-001, IT-002: Go-normalized identities retain Unicode spelling votes.
func TestCraftskyPost_HashtagUnicodeSpelling(t *testing.T) {
	for _, spellings := range [][]string{{"꟎"}, {"꟎", "꟏", "꟎"}} {
		t.Run(fmt.Sprint(len(spellings)), func(t *testing.T) {
			pool := testdb.WithMigratedSchema(t)
			ctx := context.Background()
			seedCraftskyMember(t, pool, "did:plc:spelling")
			idx := index.NewCraftskyPost(pool, testLogger())
			now := time.Date(2026, 10, 9, 12, 0, 0, 0, time.UTC)
			for i, spelling := range spellings {
				body := "#" + spelling
				record, err := json.Marshal(map[string]any{
					"$type": "social.craftsky.feed.post", "text": body, "sponsored": false,
					"createdAt": now.Add(-time.Hour).Format(time.RFC3339),
					"project":   map[string]any{"common": map[string]string{"craftType": "social.craftsky.feed.defs#knitting"}},
					"facets":    []any{map[string]any{"index": map[string]int{"byteStart": 0, "byteEnd": len(body)}, "features": []any{map[string]string{"$type": "app.bsky.richtext.facet#tag", "tag": spelling}}}},
				})
				if err != nil {
					t.Fatal(err)
				}
				uri := syntax.ATURI(fmt.Sprintf("at://did:plc:spelling/social.craftsky.feed.post/unicode%d", i))
				if err := idx.Handle(ctx, tap.Event{URI: uri, DID: "did:plc:spelling", Rkey: syntax.RecordKey(fmt.Sprintf("unicode%d", i)), Collection: "social.craftsky.feed.post", CID: "cid", Action: "create", Record: record}); err != nil {
					t.Fatal(err)
				}
				if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) VALUES($1,'post','cid','clear')`, uri); err != nil {
					t.Fatal(err)
				}
				var tags, candidates []string
				if err := pool.QueryRow(ctx, `SELECT tags,tag_spellings FROM craftsky_posts WHERE uri=$1`, uri).Scan(&tags, &candidates); err != nil {
					t.Fatal(err)
				}
				if !slices.Equal(tags, []string{"꟏"}) || !slices.Equal(candidates, []string{spelling}) {
					t.Fatalf("identity=%v candidates=%v", tags, candidates)
				}
			}
			for _, query := range []string{"꟎", "꟏"} {
				facet, err := api.NewFacetStore(pool).SearchHashtagSuggestions(ctx, query, 10, now)
				if err != nil {
					t.Fatal(err)
				}
				search, _, err := api.NewSearchStore(pool, nil).SearchHashtags(ctx, api.HashtagSearchRequest{Query: query, Limit: 10}, now)
				if err != nil {
					t.Fatal(err)
				}
				top, err := api.NewSearchStore(pool, nil).TopHashtags(ctx, api.TopHashtagsRequest{CraftTypes: []string{"knitting"}, Limit: 10}, now)
				if err != nil {
					t.Fatal(err)
				}
				if len(facet) != 1 || facet[0].Tag != "꟎" || facet[0].PostCount != len(spellings) {
					t.Fatalf("query=%q facet=%v; want uppercase winner/%d", query, facet, len(spellings))
				}
				if len(search) != 1 || search[0].Tag != "꟎" || search[0].PostCount != len(spellings) {
					t.Fatalf("query=%q search=%v", query, search)
				}
				if len(top) != 1 || len(top[0].Items) != 1 || top[0].Items[0].Tag != "꟎" || top[0].Items[0].Count != len(spellings) {
					t.Fatalf("top=%v", top)
				}
			}
		})
	}
}

// IR-002 / UT-003, IT-005: preserve field casing accepted by the existing decoder.
func TestCraftskyPost_HashtagFieldCasing(t *testing.T) {
	const facet = `[{"Index":{"BYTESTART":0,"ByteEnd":10},"Features":[{"$type":"app.bsky.richtext.facet#tag","Tag":"MeMadeMay"}]}]`
	const craft = `"craftType":"social.craftsky.feed.defs#knitting"`
	for _, tc := range []struct{ name, source string }{
		{"facet fields", `"facets":` + facet + `,"project":{"common":{` + craft + `}}`},
		{"top facets", `"Facets":` + facet + `,"project":{"common":{` + craft + `}}`},
		{"structured tags", `"Project":{"Common":{` + craft + `,"Tags":["MeMadeMay"]}}`},
		{"pattern fields", `"Project":{"Common":{` + craft + `,"Pattern":{"Name":"#MeMadeMay","NameFacets":` + facet + `}}}`},
		{"material fields", `"Project":{"Common":{` + craft + `,"Materials":[{"Text":"#MeMadeMay","Facets":` + facet + `}]}}`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			pool := testdb.WithMigratedSchema(t)
			ctx := context.Background()
			seedCraftskyMember(t, pool, "did:plc:spelling")
			now := time.Date(2026, 10, 9, 12, 0, 0, 0, time.UTC)
			raw := json.RawMessage(`{"$type":"social.craftsky.feed.post","text":"#MeMadeMay","sponsored":false,"createdAt":"2026-10-09T11:00:00Z",` + tc.source + `}`)
			ev := tap.Event{URI: "at://did:plc:spelling/social.craftsky.feed.post/3m3m3m3m3m3m3", DID: "did:plc:spelling", Rkey: "3m3m3m3m3m3m3", Collection: "social.craftsky.feed.post", CID: "cid", Action: "create", Record: raw}

			result := sourcevalidation.Validate(ev)
			if tc.name == "facet fields" {
				if result.StructuralStatus != sourcevalidation.Invalid || result.Reason != "invalid_lexicon" {
					t.Fatalf("malformed known facet accepted: %+v", result)
				}
				return
			}
			if result.StructuralStatus != sourcevalidation.Valid || result.SemanticStatus != sourcevalidation.Valid {
				t.Fatalf("unknown optional fields rejected: %+v", result)
			}

			if err := index.NewCraftskyPost(pool, testLogger()).Handle(ctx, ev); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) VALUES($1,'post','cid','clear')`, ev.URI); err != nil {
				t.Fatal(err)
			}
			var tags []string
			if err := pool.QueryRow(ctx, `SELECT tags FROM craftsky_posts WHERE uri=$1`, ev.URI).Scan(&tags); err != nil {
				t.Fatal(err)
			}
			if !slices.Equal(tags, []string{"memademay"}) {
				t.Fatalf("existing indexed identity=%v", tags)
			}
			facetRows, err := api.NewFacetStore(pool).SearchHashtagSuggestions(ctx, "mema", 10, now)
			if err != nil {
				t.Fatal(err)
			}
			search, _, err := api.NewSearchStore(pool, nil).SearchHashtags(ctx, api.HashtagSearchRequest{Query: "MeMa", Limit: 10}, now)
			if err != nil {
				t.Fatal(err)
			}
			top, err := api.NewSearchStore(pool, nil).TopHashtags(ctx, api.TopHashtagsRequest{CraftTypes: []string{"knitting"}, Limit: 10}, now)
			if err != nil {
				t.Fatal(err)
			}
			if len(facetRows) != 1 || facetRows[0].Tag != "MeMadeMay" || facetRows[0].PostCount != 1 {
				t.Fatalf("facet=%v; want MeMadeMay/1", facetRows)
			}
			if len(search) != 1 || search[0].Tag != "MeMadeMay" || search[0].PostCount != 1 {
				t.Fatalf("search=%v", search)
			}
			if len(top) != 1 || len(top[0].Items) != 1 || top[0].Items[0].Tag != "MeMadeMay" || top[0].Items[0].Count != 1 {
				t.Fatalf("top=%v", top)
			}
		})
	}
}

// IT-005 / FR-004, NFR-001 / AC-006: exact TD-009 lifecycle oracle.
func TestCraftskyPost_HashtagSpellingLifecycle(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := context.Background()
	seedCraftskyMember(t, pool, "did:plc:spelling")
	idx := index.NewCraftskyPost(pool, testLogger())
	now := time.Date(2026, 10, 9, 12, 0, 0, 0, time.UTC)
	makeEvent := func(i int, spelling, cid string) tap.Event {
		text := "#" + spelling
		facets := []any{}
		if spelling == "" {
			text = "untagged"
		} else {
			facets = append(facets, map[string]any{"index": map[string]int{"byteStart": 0, "byteEnd": len(text)}, "features": []any{map[string]string{"$type": "app.bsky.richtext.facet#tag", "tag": spelling}}})
		}
		raw, err := json.Marshal(map[string]any{"text": text, "createdAt": now.Add(-time.Hour).Format(time.RFC3339), "facets": facets})
		if err != nil {
			t.Fatal(err)
		}
		return tap.Event{URI: syntax.ATURI(fmt.Sprintf("at://did:plc:spelling/social.craftsky.feed.post/p%d", i)), DID: "did:plc:spelling", Rkey: syntax.RecordKey(fmt.Sprintf("p%d", i)), Collection: "social.craftsky.feed.post", CID: syntax.CID(cid), Action: "create", Record: raw}
	}
	events := []tap.Event{}
	apply := func(ev tap.Event) {
		t.Helper()
		if err := idx.Handle(ctx, ev); err != nil {
			t.Fatal(err)
		}
		if ev.Action != "delete" {
			if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) VALUES($1,'post',$2,'clear') ON CONFLICT(subject_uri) DO UPDATE SET source_cid=EXCLUDED.source_cid,visibility_state='clear'`, ev.URI, ev.CID); err != nil {
				t.Fatal(err)
			}
		}
	}
	assertState := func(lower, mixed, count int, winner string) {
		t.Helper()
		var l, m int
		if err := pool.QueryRow(ctx, `SELECT count(*) FILTER (WHERE 'memademay'=ANY(tag_spellings)),count(*) FILTER(WHERE 'MeMadeMay'=ANY(tag_spellings)) FROM craftsky_posts`).Scan(&l, &m); err != nil {
			t.Fatal(err)
		}
		if l != lower || m != mixed {
			t.Fatalf("frequencies=%d/%d want %d/%d", l, m, lower, mixed)
		}
		rows, err := api.NewFacetStore(pool).SearchHashtagSuggestions(ctx, "mema", 10, now)
		if err != nil {
			t.Fatal(err)
		}
		if len(rows) != 1 || rows[0].Tag != winner || rows[0].PostCount != count {
			t.Fatalf("suggestion=%v want %s/%d", rows, winner, count)
		}
	}
	for i := range 9 {
		spelling := "memademay"
		if i >= 4 {
			spelling = "MeMadeMay"
		}
		ev := makeEvent(i, spelling, fmt.Sprintf("cid%d", i))
		events = append(events, ev)
		apply(ev)
	}
	assertState(4, 5, 9, "MeMadeMay")
	for _, ev := range events {
		apply(ev)
	}
	assertState(4, 5, 9, "MeMadeMay")
	update := makeEvent(4, "memademay", "updated")
	update.Action = "update"
	apply(update)
	assertState(5, 4, 9, "memademay")
	apply(update)
	assertState(5, 4, 9, "memademay")
	untagged := makeEvent(4, "", "untagged")
	untagged.Action = "update"
	apply(untagged)
	assertState(4, 4, 8, "MeMadeMay")
	untagged.Action = "delete"
	apply(untagged)
	assertState(4, 4, 8, "MeMadeMay")
	deleted := events[5]
	deleted.Action = "delete"
	apply(deleted)
	assertState(4, 3, 7, "memademay")
	apply(deleted)
	assertState(4, 3, 7, "memademay")
	early := makeEvent(99, "MeMadeMay", "early-update")
	early.Action = "update"
	apply(early)
	apply(early)
	assertState(4, 4, 8, "MeMadeMay")
}

// IT-010 / FR-006, FR-004 / AC-006, AC-012: guard direct callers before JSONB.
func TestCraftskyPost_RejectsAmbiguousTagSources(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := context.Background()
	seedCraftskyMember(t, pool, "did:plc:ambiguous")
	idx := index.NewCraftskyPost(pool, testLogger())
	const prefix = `{"$type":"social.craftsky.feed.post","text":"#MeMadeMay","sponsored":false,"createdAt":"2026-10-09T11:00:00Z","facets":[{"index":{"byteStart":0,"byteEnd":10},"features":[{"$type":"app.bsky.richtext.facet#tag",`
	const suffix = `}]}]}`
	ev := tap.Event{URI: "at://did:plc:ambiguous/social.craftsky.feed.post/3aaaaaaaaaaa2", DID: "did:plc:ambiguous", Rkey: "3aaaaaaaaaaa2", Collection: "social.craftsky.feed.post", CID: "valid", Action: "create", Record: json.RawMessage(prefix + `"Tag":"MeMadeMay"` + suffix)}
	if err := idx.Handle(ctx, ev); err != nil {
		t.Fatal(err)
	}
	var before string
	if err := pool.QueryRow(ctx, `SELECT to_jsonb(p)::text FROM craftsky_posts p`).Scan(&before); err != nil {
		t.Fatal(err)
	}
	for _, fields := range []string{
		`"tag":"OtherTag","tag":"MeMadeMay"`,
		`"tag":"OtherTag","Tag":"MeMadeMay"`,
		`"Tag":"MeMadeMay","tag":"OtherTag"`,
		`"tag":"memademay","Tag":"MeMadeMay"`,
		`"tag":"MeMadeMay","Tag":"MeMadeMay"`,
	} {
		for _, action := range []string{"create", "update"} {
			ambiguous := ev
			ambiguous.Action, ambiguous.CID = action, "ambiguous"
			ambiguous.Record = json.RawMessage(prefix + fields + suffix)
			if action == "create" {
				ambiguous.URI, ambiguous.Rkey = "at://did:plc:ambiguous/social.craftsky.feed.post/3aaaaaaaaaaa3", "3aaaaaaaaaaa3"
			}
			if err := idx.Handle(ctx, ambiguous); !errors.Is(err, postutil.ErrAmbiguousTagFields) {
				t.Fatalf("%s %s: error=%v; want ambiguity rejection", action, fields, err)
			}
			var after string
			var count int
			if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_posts`).Scan(&count); err != nil {
				t.Fatal(err)
			}
			if err := pool.QueryRow(ctx, `SELECT to_jsonb(p)::text FROM craftsky_posts p`).Scan(&after); err != nil {
				t.Fatal(err)
			}
			if count != 1 || before != after {
				t.Fatalf("rejected direct write changed serving state: count=%d before=%s after=%s", count, before, after)
			}
		}
	}
	// Older binaries/direct SQL cannot install an ambiguous spelling projection.
	_, err := pool.Exec(ctx, `UPDATE craftsky_posts SET record=$1::jsonb WHERE uri=$2`, prefix+`"tag":"OtherTag","Tag":"MeMadeMay"`+suffix, ev.URI)
	var constraintErr *pgconn.PgError
	if !errors.As(err, &constraintErr) || constraintErr.Code != "23514" || constraintErr.ConstraintName != "craftsky_posts_unambiguous_tag_source" {
		t.Fatalf("database safeguard error=%v", err)
	}
	var after string
	if err := pool.QueryRow(ctx, `SELECT to_jsonb(p)::text FROM craftsky_posts p`).Scan(&after); err != nil {
		t.Fatal(err)
	}
	if before != after {
		t.Fatal("constraint failure changed serving state")
	}
}

// IT-010: durable JSON retains raw tokens and the existing invalid-source policy.
func TestCraftskyPost_DurableAmbiguityRejection(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := context.Background()
	seedCraftskyMember(t, pool, "did:plc:ambiguous")
	if _, err := pool.Exec(ctx, `INSERT INTO owner_lifecycles(owner_did,state,generation,auth_epoch,transition_reason,transitioned_at,created_at,updated_at) VALUES('did:plc:ambiguous','active',1,1,'test',now(),now(),now())`); err != nil {
		t.Fatal(err)
	}
	idx := index.NewCraftskyPost(pool, testLogger())
	const prefix = `{"$type":"social.craftsky.feed.post","text":"#MeMadeMay","sponsored":false,"createdAt":"2026-10-09T11:00:00Z","facets":[{"index":{"byteStart":0,"byteEnd":10},"features":[{"$type":"app.bsky.richtext.facet#tag",`
	const suffix = `}]}]}`
	ev := tap.Event{ID: 991, URI: "at://did:plc:ambiguous/social.craftsky.feed.post/3aaaaaaaaaaa2", DID: "did:plc:ambiguous", Rkey: "3aaaaaaaaaaa2", Collection: "social.craftsky.feed.post", CID: "valid", Rev: "3aaaaaaaaaaa2", Action: "create", Record: json.RawMessage(prefix + `"tag":"MeMadeMay"` + suffix)}
	if err := idx.Handle(ctx, ev); err != nil {
		t.Fatal(err)
	}
	ev.Action, ev.CID = "update", "ambiguous"
	ev.Record = json.RawMessage(prefix + `"tag":"OtherTag","tag":"MeMadeMay"` + suffix)
	store, err := ingestion.NewStore(pool, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.IngestRecord(ctx, ev); err != nil {
		t.Fatal(err)
	}
	source, err := store.Source(ctx, ev.URI)
	if err != nil {
		t.Fatal(err)
	}
	if source.StructuralValidationStatus != sourcevalidation.Invalid || source.ValidationReason != "ambiguous_tag_fields" {
		t.Fatalf("durable rejection was not retained: %+v", source)
	}
	if !postutil.HasAmbiguousTagFields(source.Record) {
		t.Fatal("durable JSON must retain duplicate exact keys for worker validation")
	}
	// Bind the source to this fixture's active owner generation, as the
	// production ingest lifecycle authority does.
	generation := int64(1)
	source.ProjectionGeneration = &generation
	dispatcher := index.NewTransactionalDispatcher()
	dispatcher.Register("social.craftsky.feed.post", idx)
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	outcome, err := dispatcher.Project(ctx, tx, source)
	if err != nil || outcome.Kind != tap.OutcomePermanentInvalid || outcome.Reason != tap.ReasonMalformedRecord {
		t.Fatalf("projection failed ambiguity rejection: outcome=%+v err=%v", outcome, err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	var count int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_posts WHERE uri=$1`, ev.URI).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 0 {
		t.Fatal("invalid authoritative update should clear prior serving state under existing pipeline policy")
	}
	retained, err := store.Source(ctx, ev.URI)
	if err != nil || retained.CID != "ambiguous" || retained.ValidationReason != "ambiguous_tag_fields" {
		t.Fatalf("source must remain retained: source=%+v err=%v", retained, err)
	}
}

func TestCraftskyPost_SharedHashtagBudget(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := context.Background()
	seedCraftskyMember(t, pool, "did:plc:budget")
	idx := index.NewCraftskyPost(pool, testLogger())
	facet := func(tag string) map[string]any {
		return map[string]any{"index": map[string]int{"byteStart": 0, "byteEnd": 2}, "features": []any{map[string]string{"$type": "app.bsky.richtext.facet#tag", "tag": tag}}}
	}
	structured := []string{"BODY"}
	for i := range 8 {
		structured = append(structured, fmt.Sprintf("structured%d", i))
	}
	record := map[string]any{
		"$type": "social.craftsky.feed.post", "text": "#body", "facets": []any{facet("body")}, "sponsored": false, "createdAt": fixedCreatedAt,
		"project": map[string]any{"common": map[string]any{
			"craftType": "social.craftsky.feed.defs#sewing", "tags": structured,
			"pattern":   map[string]any{"name": "#pattern", "nameFacets": []any{facet("pattern")}},
			"materials": []any{map[string]any{"text": "#overflow", "facets": []any{facet("overflow")}}},
		}},
	}
	uri := syntax.ATURI("at://did:plc:budget/social.craftsky.feed.post/budget")
	for _, action := range []string{"create", "update"} {
		if action == "update" {
			record["project"].(map[string]any)["common"].(map[string]any)["tags"] = structured[1:]
		}
		body, err := json.Marshal(record)
		if err != nil {
			t.Fatal(err)
		}
		event := tap.Event{URI: uri, DID: "did:plc:budget", Rkey: "budget", Collection: "social.craftsky.feed.post", CID: syntax.CID(action), Action: action, Record: body}
		for range 2 {
			if err := idx.Handle(ctx, event); err != nil {
				t.Fatal(err)
			}
		}
		var tags, projectTags []string
		var retained bool
		if err := pool.QueryRow(ctx, `SELECT p.tags, pp.project_tags, p.record->'project'->'common'->'materials'->0->>'text' = '#overflow' FROM craftsky_posts p JOIN craftsky_project_posts pp USING(uri) WHERE uri=$1`, uri).Scan(&tags, &projectTags, &retained); err != nil {
			t.Fatal(err)
		}
		if len(tags) != 10 || !slices.Equal(tags, projectTags) || !retained {
			t.Fatalf("tags=%v project=%v source retained=%v", tags, projectTags, retained)
		}
		if slices.Contains(tags, "overflow") {
			t.Fatalf("duplicate source unexpectedly freed a slot: %v", tags)
		}
	}
}

// IT-005: only actual caption tag facets spend slots, and retained pattern
// annotations can remain in the record even when they exceed the search budget.
func TestCraftskyPost_LaterPatternTagUsesAvailableCaptionBudget(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := t.Context()
	const owner = "did:plc:patternbudget"
	const uri = syntax.ATURI("at://" + owner + "/social.craftsky.feed.post/budget")
	seedCraftskyMember(t, pool, owner)
	facet := func(start, end int, feature map[string]string) map[string]any {
		return map[string]any{
			"index": map[string]int{"byteStart": start, "byteEnd": end}, "features": []any{feature},
		}
	}
	tagFacet := func(start int, tag string) map[string]any {
		return facet(start, start+len(tag)+1, map[string]string{"$type": "app.bsky.richtext.facet#tag", "tag": tag})
	}
	var caption strings.Builder
	captionFacets := make([]any, 0, 10)
	for i := 1; i <= 9; i++ {
		tag := fmt.Sprintf("thread%d", i)
		captionFacets = append(captionFacets, tagFacet(caption.Len(), tag))
		fmt.Fprintf(&caption, "#%s ", tag)
	}
	captionFacets = append(captionFacets, facet(caption.Len(), caption.Len()+len("#credit"), map[string]string{
		"$type": "app.bsky.richtext.facet#link", "uri": "https://example.com/credit",
	}))
	caption.WriteString("#credit")
	record, err := json.Marshal(map[string]any{
		"$type": "social.craftsky.feed.post", "text": caption.String(), "facets": captionFacets,
		"sponsored": false, "createdAt": fixedCreatedAt,
		"project": map[string]any{"common": map[string]any{
			"craftType": "social.craftsky.feed.defs#knitting",
			"patterns": []any{
				map[string]any{"name": "Base pattern"},
				map[string]any{"name": "Other #lace", "nameFacets": []any{tagFacet(6, "lace")}},
				map[string]any{"name": "#overflow", "nameFacets": []any{tagFacet(0, "overflow")}},
			},
		}},
	})
	if err != nil {
		t.Fatal(err)
	}
	idx := index.NewCraftskyPost(pool, testLogger())
	event := tap.Event{URI: uri, DID: owner, Rkey: "budget", Collection: "social.craftsky.feed.post", CID: "cid", Action: "create", Record: record}
	if err := idx.Handle(ctx, event); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state) VALUES($1,'post',$2,'clear')`, uri, event.CID); err != nil {
		t.Fatal(err)
	}
	store := api.NewSearchStore(pool, nil)
	for _, tc := range []struct {
		tag  string
		want int
	}{{"lace", 1}, {"credit", 0}, {"overflow", 0}} {
		rows, _, err := store.SearchHashtagPosts(ctx, tc.tag, api.SearchSortChronological, 10, "", testTime(t).Add(time.Hour))
		if err != nil || len(rows) != tc.want {
			t.Fatalf("hashtag %q results=%v err=%v, want %d matches", tc.tag, rows, err, tc.want)
		}
		if tc.want == 1 && rows[0].Post.URI != uri.String() {
			t.Fatalf("matched URI=%s, want %s", rows[0].Post.URI, uri)
		}
	}
	var retainedTag string
	if err := pool.QueryRow(ctx, `SELECT record#>>'{project,common,patterns,2,nameFacets,0,features,0,tag}' FROM craftsky_posts WHERE uri=$1`, uri).Scan(&retainedTag); err != nil || retainedTag != "overflow" {
		t.Fatalf("retained out-of-budget source tag=%q err=%v", retainedTag, err)
	}
}
