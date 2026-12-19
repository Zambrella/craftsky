package main

import (
	"context"
	"encoding/json"
	"strings"
	"testing"
	"time"

	"social.craftsky/appview/internal/testdb"
)

const demoSeedDDL = `
CREATE TABLE craftsky_profiles (
    did TEXT NOT NULL PRIMARY KEY,
    crafts TEXT[] NOT NULL DEFAULT '{}',
    record_cid TEXT NOT NULL,
    indexed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE bluesky_profiles (
    did TEXT NOT NULL PRIMARY KEY,
    display_name TEXT,
    description TEXT,
    avatar_cid TEXT,
    avatar_mime TEXT,
    banner_cid TEXT,
    banner_mime TEXT,
    record_cid TEXT NOT NULL,
    indexed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE atproto_identity_cache (
    did TEXT NOT NULL PRIMARY KEY,
    handle TEXT NOT NULL,
    handle_lower TEXT NOT NULL,
    resolved_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX atproto_identity_cache_valid_handle_lower_unique
    ON atproto_identity_cache (handle_lower)
    WHERE handle_lower <> 'handle.invalid';
CREATE TABLE index_source_records (
    uri TEXT PRIMARY KEY, did TEXT NOT NULL, collection TEXT NOT NULL, rkey TEXT NOT NULL,
    source_event_id BIGINT NOT NULL, source_fingerprint BYTEA NOT NULL, revision TEXT NOT NULL,
    cid TEXT, action TEXT NOT NULL, record JSON, record_bytes INTEGER NOT NULL,
    live BOOLEAN NOT NULL, ordering_status TEXT NOT NULL, projection_disposition TEXT NOT NULL,
    observed_at TIMESTAMPTZ NOT NULL DEFAULT now(), updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE pds_set_sources (
    source_uri TEXT PRIMARY KEY REFERENCES index_source_records(uri) ON DELETE CASCADE,
    kind TEXT NOT NULL, actor_did TEXT NOT NULL, scope_key TEXT NOT NULL,
    subject_did TEXT, subject_uri TEXT, subject_cid TEXT,
    activity_at TIMESTAMPTZ NOT NULL, eligible BOOLEAN NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE pds_set_aggregates (
    kind TEXT NOT NULL, actor_did TEXT NOT NULL, scope_key TEXT NOT NULL,
    subject_did TEXT, subject_uri TEXT, eligible_source_count INTEGER NOT NULL,
    representative_source_uri TEXT NOT NULL, activated_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY(kind,actor_did,scope_key)
);
CREATE TABLE craftsky_posts (
    uri TEXT NOT NULL PRIMARY KEY,
    did TEXT NOT NULL REFERENCES craftsky_profiles(did) ON DELETE CASCADE,
    rkey TEXT NOT NULL,
    cid TEXT NOT NULL,
    text TEXT NOT NULL,
    facets JSONB,
    images JSONB,
    reply_root_uri TEXT,
    reply_root_cid TEXT,
    reply_parent_uri TEXT,
    reply_parent_cid TEXT,
    quote_uri TEXT,
    quote_cid TEXT,
    tags TEXT[] NOT NULL DEFAULT '{}',
    is_project BOOLEAN NOT NULL DEFAULT false,
    project_craft_type TEXT,
    record JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    indexed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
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
CREATE TABLE craftsky_sessions (
    account_did TEXT NOT NULL,
    revoked_at TIMESTAMPTZ
);
`

func TestRunDemoSeedCreatesScreenshotDatasetAndIsIdempotent(t *testing.T) {
	pool := testdb.WithSchema(t, demoSeedDDL)
	ctx := context.Background()
	args := demoSeedArgs{UserDID: "did:plc:viewer", Seed: "shot", Now: time.Date(2026, 6, 1, 12, 0, 0, 0, time.UTC)}

	stats, err := runDemoSeed(ctx, pool, args)
	if err != nil {
		t.Fatalf("runDemoSeed: %v", err)
	}
	if stats.Profiles < 30 || stats.Posts < 80 || stats.Projects < 12 || stats.Comments < 30 || stats.Likes < 100 || stats.Reposts < 20 || stats.Follows < 60 {
		t.Fatalf("stats = %+v", stats)
	}
	stats2, err := runDemoSeed(ctx, pool, args)
	if err != nil {
		t.Fatalf("runDemoSeed second pass: %v", err)
	}
	if stats2.Deleted != 0 {
		t.Fatalf("second pass deleted = %d, want 0", stats2.Deleted)
	}

	var posts, projects, mediaPosts, follows int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_posts`).Scan(&posts); err != nil {
		t.Fatalf("count posts: %v", err)
	}
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_project_posts`).Scan(&projects); err != nil {
		t.Fatalf("count projects: %v", err)
	}
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM craftsky_posts WHERE images::text LIKE '%devmedia:%'`).Scan(&mediaPosts); err != nil {
		t.Fatalf("count media posts: %v", err)
	}
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM pds_set_aggregates WHERE kind='follow' AND actor_did = 'did:plc:viewer'`).Scan(&follows); err != nil {
		t.Fatalf("count viewer follows: %v", err)
	}
	if posts < 80 || projects < 12 || mediaPosts < 10 || follows < 30 {
		t.Fatalf("posts=%d projects=%d mediaPosts=%d follows=%d", posts, projects, mediaPosts, follows)
	}

	var realProfiles int
	if err := pool.QueryRow(ctx, `
		SELECT count(*)
		FROM bluesky_profiles bp
		JOIN atproto_identity_cache id USING (did)
		JOIN craftsky_profiles cp USING (did)
		WHERE (bp.display_name, id.handle) IN (
			('Alma', 'almitamade-shot.craftsky.test'),
			('Yvette Todd', 'blossomsandwich-shot.craftsky.test')
		)
		AND cp.crafts && ARRAY['social.craftsky.feed.defs#knitting', 'social.craftsky.feed.defs#sewing']
		AND bp.avatar_cid IN ('devmedia:alma-profile', 'devmedia:yvette-profile')
	`).Scan(&realProfiles); err != nil {
		t.Fatalf("count real profiles: %v", err)
	}
	if realProfiles != 2 {
		t.Fatalf("real profiles = %d, want 2", realProfiles)
	}

	var realProjects int
	if err := pool.QueryRow(ctx, `
		SELECT count(*)
		FROM craftsky_project_posts pp
		JOIN craftsky_posts p USING (uri)
		WHERE (pp.common_title, pp.pattern_name, pp.pattern_designer) IN (
			('Clawsome Lobster Socks', 'Clawsome Lobster Socks', 'Stone Knits'),
			('Sew Fruity Canyon Top', 'Canyon Dress & Top', 'Friday Pattern Company'),
			('Banana Painters Tote Hack', 'Painters Tote hack', 'sewlukeivo'),
			('South American Print Andi Set', 'Andi Set', 'Swim Style')
		)
		AND p.facets IS NOT NULL
		AND p.record ? 'facets'
		AND p.facets::text LIKE '%app.bsky.richtext.facet#tag%'
		AND COALESCE(pp.knitting_project_type, pp.sewing_project_type) IS NOT NULL
		AND COALESCE(pp.knitting_project_subtype, pp.sewing_project_subtype) IS NOT NULL
		AND (
			p.images::text LIKE '%lobster-socks-alma%' OR
			p.images::text LIKE '%fruity-top-yvette%' OR
			p.images::text LIKE '%banana-bag-alma%' OR
			p.images::text LIKE '%south-american-set-yvette%'
		)
	`).Scan(&realProjects); err != nil {
		t.Fatalf("count real projects: %v", err)
	}
	if realProjects != 4 {
		t.Fatalf("real projects = %d, want 4", realProjects)
	}

	var selfDraftedProjects int
	if err := pool.QueryRow(ctx, `
		SELECT count(*)
		FROM craftsky_project_posts
		WHERE pattern_self_drafted IS TRUE
	`).Scan(&selfDraftedProjects); err != nil {
		t.Fatalf("count self-drafted projects: %v", err)
	}
	if selfDraftedProjects != 1 {
		t.Fatalf("self-drafted projects = %d, want 1", selfDraftedProjects)
	}
}

func TestRunDemoSeedPreservesRealIdentitiesAcrossNamespaces(t *testing.T) {
	pool := testdb.WithSchema(t, demoSeedDDL)
	ctx := context.Background()
	if _, err := pool.Exec(ctx, `
		INSERT INTO atproto_identity_cache (did, handle, handle_lower, resolved_at)
		VALUES ('did:plc:realalma', 'almitamade.bsky.social', 'almitamade.bsky.social', now()),
		       ('did:plc:realyvette', 'blossomsandwich.bsky.social', 'blossomsandwich.bsky.social', now())
	`); err != nil {
		t.Fatal(err)
	}
	for _, seed := range []string{"demo", "shot", "demo"} {
		if _, err := runDemoSeed(ctx, pool, demoSeedArgs{UserDID: "did:plc:viewer", Seed: seed}); err != nil {
			t.Fatalf("runDemoSeed(%q): %v", seed, err)
		}
	}
	var preserved int
	if err := pool.QueryRow(ctx, `
		SELECT count(*) FROM atproto_identity_cache
		WHERE (did, handle, handle_lower) IN (
			('did:plc:realalma', 'almitamade.bsky.social', 'almitamade.bsky.social'),
			('did:plc:realyvette', 'blossomsandwich.bsky.social', 'blossomsandwich.bsky.social')
		)
	`).Scan(&preserved); err != nil {
		t.Fatal(err)
	}
	if preserved != 2 {
		t.Fatalf("preserved real identities = %d, want 2", preserved)
	}
}

func TestDemoHashtagFacetsJSONUsesUTF8ByteRanges(t *testing.T) {
	text := "🧶 café #Mending and #SockKAL."
	raw, err := demoHashtagFacetsJSON(text)
	if err != nil {
		t.Fatalf("demoHashtagFacetsJSON: %v", err)
	}

	var facets []struct {
		Index struct {
			ByteStart int `json:"byteStart"`
			ByteEnd   int `json:"byteEnd"`
		} `json:"index"`
		Features []map[string]string `json:"features"`
	}
	if err := json.Unmarshal(raw, &facets); err != nil {
		t.Fatalf("unmarshal facets: %v", err)
	}
	if len(facets) != 2 {
		t.Fatalf("facets = %d, want 2: %s", len(facets), raw)
	}

	for i, tag := range []string{"Mending", "SockKAL"} {
		token := "#" + tag
		start := strings.Index(text, token)
		if start < 0 {
			t.Fatalf("missing token %q", token)
		}
		if facets[i].Index.ByteStart != start || facets[i].Index.ByteEnd != start+len(token) {
			t.Fatalf("facet %d index = %+v, want %d..%d", i, facets[i].Index, start, start+len(token))
		}
		if got := facets[i].Features[0]["tag"]; got != tag {
			t.Fatalf("facet %d tag = %q, want %q", i, got, tag)
		}
	}
}

func TestRunDemoSeedResetDeletesPreviousSeedRows(t *testing.T) {
	pool := testdb.WithSchema(t, demoSeedDDL)
	ctx := context.Background()
	args := demoSeedArgs{UserDID: "did:plc:viewer", Seed: "reset", Now: time.Date(2026, 6, 1, 12, 0, 0, 0, time.UTC)}
	if _, err := runDemoSeed(ctx, pool, args); err != nil {
		t.Fatalf("runDemoSeed: %v", err)
	}
	args.Reset = true
	stats, err := runDemoSeed(ctx, pool, args)
	if err != nil {
		t.Fatalf("runDemoSeed reset: %v", err)
	}
	if stats.Deleted == 0 {
		t.Fatalf("reset deleted = 0, want previous seed rows removed")
	}
}

func TestCollectDemoViewerDIDsIncludesConfigDevDIDAndActiveSessions(t *testing.T) {
	pool := testdb.WithSchema(t, demoSeedDDL)
	ctx := context.Background()
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_sessions (account_did, revoked_at)
		VALUES
			('did:plc:viewer-session', NULL),
			('did:plc:viewer-session', NULL),
			('did:plc:revoked-session', now())
	`); err != nil {
		t.Fatalf("seed sessions: %v", err)
	}

	got, err := collectDemoViewerDIDs(ctx, pool, "did:plc:configured-dev")
	if err != nil {
		t.Fatalf("collectDemoViewerDIDs: %v", err)
	}
	want := []string{"did:plc:configured-dev", "did:plc:viewer-session"}
	if len(got) != len(want) || got[0] != want[0] || got[1] != want[1] {
		t.Fatalf("viewer DIDs = %v, want %v", got, want)
	}
}
