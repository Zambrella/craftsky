// appview/internal/api/post_store_test.go
package api_test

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
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/relationships"
	"social.craftsky/appview/internal/testdb"
)

const postStoreDDL = `
CREATE TABLE craftsky_profiles (
    did         TEXT        NOT NULL PRIMARY KEY,
    crafts      TEXT[]      NOT NULL DEFAULT '{}',
    record_cid  TEXT        NOT NULL,
    indexed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE owner_lifecycles (
	owner_did TEXT PRIMARY KEY,
	state TEXT NOT NULL,
	generation BIGINT NOT NULL,
	auth_epoch BIGINT NOT NULL DEFAULT 1,
	transition_reason TEXT NOT NULL DEFAULT 'test',
	transitioned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	terminal_at TIMESTAMPTZ,
	purge_completed_at TIMESTAMPTZ,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE FUNCTION seed_active_post_store_owner() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
	INSERT INTO owner_lifecycles(owner_did,state,generation)
	VALUES(NEW.did,'active',1)
	ON CONFLICT (owner_did) DO NOTHING;
	RETURN NEW;
END
$$;
CREATE TRIGGER seed_active_post_store_owner
AFTER INSERT ON craftsky_profiles
FOR EACH ROW EXECUTE FUNCTION seed_active_post_store_owner();
CREATE TABLE bluesky_profiles (
    did          TEXT        NOT NULL PRIMARY KEY,
    display_name TEXT,
    description  TEXT,
    avatar_cid   TEXT,
    avatar_mime  TEXT,
    banner_cid   TEXT,
    banner_mime  TEXT,
    record_cid   TEXT        NOT NULL,
    indexed_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE VIEW effective_profiles AS SELECT * FROM bluesky_profiles;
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
CREATE TABLE image_subject_states (
    subject_uri       TEXT        NOT NULL PRIMARY KEY,
    subject_kind      TEXT        NOT NULL,
    source_cid        TEXT        NOT NULL,
    visibility_state  TEXT        NOT NULL CHECK (visibility_state IN ('blocked', 'clear')),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (subject_uri, source_cid)
);
CREATE FUNCTION seed_clear_post_image_subject() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO image_subject_states(subject_uri, subject_kind, source_cid, visibility_state)
    VALUES(NEW.uri, 'post', NEW.cid, 'clear')
    ON CONFLICT (subject_uri) DO UPDATE SET
        source_cid = EXCLUDED.source_cid,
        visibility_state = 'clear',
        updated_at = now();
    RETURN NEW;
END
$$;
CREATE TRIGGER seed_clear_post_image_subject
AFTER INSERT ON craftsky_posts
FOR EACH ROW EXECUTE FUNCTION seed_clear_post_image_subject();
CREATE FUNCTION appview_image_subject_is_clear(candidate_uri TEXT, candidate_cid TEXT)
RETURNS BOOLEAN LANGUAGE plpgsql STABLE AS $$
BEGIN
    RETURN EXISTS (
        SELECT 1 FROM image_subject_states
        WHERE subject_uri = candidate_uri
          AND source_cid = candidate_cid
          AND visibility_state = 'clear'
    );
END
$$;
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
CREATE TABLE tap_source_records (
    uri        TEXT PRIMARY KEY,
    did        TEXT NOT NULL,
    collection TEXT NOT NULL,
    rkey       TEXT NOT NULL,
    cid        TEXT,
    updated_at TIMESTAMPTZ NOT NULL
);
CREATE TABLE pds_set_sources (
    source_uri  TEXT PRIMARY KEY,
    kind        TEXT NOT NULL,
    actor_did   TEXT NOT NULL,
    scope_key   TEXT NOT NULL,
    subject_uri TEXT,
    subject_cid TEXT,
    activity_at TIMESTAMPTZ NOT NULL,
    eligible    BOOLEAN NOT NULL
);
CREATE TABLE pds_set_aggregates (
    kind                      TEXT        NOT NULL,
    actor_did                 TEXT        NOT NULL,
    scope_key                 TEXT        NOT NULL,
    subject_did               TEXT,
    subject_uri               TEXT,
	eligible_source_count     INTEGER     NOT NULL DEFAULT 1,
    representative_source_uri TEXT        NOT NULL,
    activated_at              TIMESTAMPTZ NOT NULL,
    representative_metadata   JSONB       NOT NULL DEFAULT '{}'::jsonb,
    updated_at                TIMESTAMPTZ NOT NULL DEFAULT now(),
	PRIMARY KEY (kind, actor_did, scope_key)
);
CREATE INDEX pds_set_aggregates_subject_did_purge_idx
	ON pds_set_aggregates (subject_did, kind, actor_did, scope_key)
	WHERE subject_did IS NOT NULL;
CREATE TABLE saved_posts (
    owner_did TEXT NOT NULL REFERENCES craftsky_profiles(did) ON DELETE CASCADE,
    post_uri  TEXT NOT NULL REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    folder_id UUID,
    saved_at  TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (owner_did, post_uri)
);
CREATE TABLE moderation_outputs (
    id                  TEXT        NOT NULL PRIMARY KEY,
    source_did          TEXT        NOT NULL,
    subject_type        TEXT        NOT NULL CHECK (subject_type IN ('post', 'account')),
    subject_did         TEXT        NOT NULL,
    subject_collection  TEXT,
    subject_rkey        TEXT,
    subject_uri         TEXT,
    value               TEXT        NOT NULL CHECK (value IN ('hide', 'takedown', 'warn')),
    action              TEXT        NOT NULL CHECK (action IN ('apply', 'negate')),
    internal_reason     TEXT,
    expires_at          TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    indexed_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
` + profileRelationshipDDL

func seedMember(t *testing.T, pool *pgxpool.Pool, did string) {
	t.Helper()
	if _, err := pool.Exec(context.Background(),
		`INSERT INTO craftsky_profiles (did, record_cid) VALUES ($1, 'seed')`, did); err != nil {
		t.Fatalf("seed member: %v", err)
	}
}

func seedBskyProfile(t *testing.T, pool *pgxpool.Pool, did, displayName, avatarCID string) {
	t.Helper()
	if _, err := pool.Exec(context.Background(),
		`INSERT INTO bluesky_profiles (did, display_name, avatar_cid, avatar_mime, record_cid)
		 VALUES ($1, $2, $3, 'image/jpeg', 'seed')`, did, displayName, avatarCID); err != nil {
		t.Fatalf("seed bsky profile: %v", err)
	}
}

func seedBlockAggregate(t *testing.T, pool *pgxpool.Pool, actorDID, subjectDID string, activatedAt time.Time) string {
	t.Helper()
	uri := "at://" + actorDID + "/app.bsky.graph.block/" + strings.TrimPrefix(subjectDID, "did:plc:")
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO pds_set_aggregates (
			kind, actor_did, scope_key, subject_did, representative_source_uri, activated_at
		) VALUES ('block', $1, $2, $2, $3, $4)
		ON CONFLICT (kind, actor_did, scope_key) DO UPDATE SET
			subject_did = EXCLUDED.subject_did,
			representative_source_uri = EXCLUDED.representative_source_uri,
			activated_at = EXCLUDED.activated_at
	`, actorDID, subjectDID, uri, activatedAt); err != nil {
		t.Fatalf("seed logical block: %v", err)
	}
	return uri
}

func seedPost(t *testing.T, pool *pgxpool.Pool, did, rkey, text string, indexedAt time.Time) string {
	t.Helper()
	uri := "at://" + did + "/social.craftsky.feed.post/" + rkey
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO craftsky_posts (uri, did, rkey, cid, text, record, created_at, indexed_at, profile_sort_at)
		VALUES ($1, $2, $3, 'bafycid', $4, '{}'::jsonb, $5, $5, $5)`,
		uri, did, rkey, text, indexedAt); err != nil {
		t.Fatalf("seed post: %v", err)
	}
	return uri
}

func seedProjectMaterialization(t *testing.T, pool *pgxpool.Pool, uri, craftType, title string) {
	t.Helper()
	rawProject := `{"common":{"craftType":"` + craftType + `","title":"` + title + `"}}`
	if _, err := pool.Exec(context.Background(), `
		UPDATE craftsky_posts SET is_project = true, project_craft_type = $2 WHERE uri = $1
	`, uri, craftType); err != nil {
		t.Fatalf("seed project base flags: %v", err)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO craftsky_project_posts (uri, raw_project, common_craft_type, common_title)
		VALUES ($1, $3::jsonb, $2, $4)
	`, uri, craftType, rawProject, title); err != nil {
		t.Fatalf("seed project materialization: %v", err)
	}
}

func seedReplyPost(t *testing.T, pool *pgxpool.Pool, did, rkey, text, rootURI, parentURI string, createdAt time.Time) string {
	t.Helper()
	uri := "at://" + did + "/social.craftsky.feed.post/" + rkey
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO craftsky_posts (
			uri, did, rkey, cid, text, record, created_at, indexed_at, profile_sort_at,
			reply_root_uri, reply_root_cid, reply_parent_uri, reply_parent_cid
		)
		VALUES ($1, $2, $3, 'bafycid-' || $3, $4, '{}'::jsonb, $5, $5, $5, $6, 'rootcid', $7, 'parentcid')`,
		uri, did, rkey, text, createdAt, rootURI, parentURI); err != nil {
		t.Fatalf("seed reply post: %v", err)
	}
	return uri
}

func seedInteraction(t *testing.T, pool *pgxpool.Pool, table, did, rkey, subjectURI string, deleted bool) string {
	t.Helper()
	if table != "like" && table != "repost" {
		t.Fatalf("invalid interaction kind %q", table)
	}
	uri := "at://" + did + "/social.craftsky.feed." + table + "/" + rkey
	if !deleted {
		activityAt := time.Date(2026, 5, 10, 11, 0, 0, 0, time.UTC)
		if _, err := pool.Exec(context.Background(), `
			INSERT INTO tap_source_records(uri,did,collection,rkey,cid,updated_at)
			VALUES($1,$2,'social.craftsky.feed.' || $3,$4,'bafy' || $4,$5)
		`, uri, did, table, rkey, activityAt); err != nil {
			t.Fatalf("seed logical %s tap source: %v", table, err)
		}
		if _, err := pool.Exec(context.Background(), `
			INSERT INTO pds_set_sources(source_uri,kind,actor_did,scope_key,subject_uri,subject_cid,activity_at,eligible)
			VALUES($1,$2,$3,$4,$4,'subjectcid',$5,true)
		`, uri, table, did, subjectURI, activityAt); err != nil {
			t.Fatalf("seed logical %s source: %v", table, err)
		}
		if _, err := pool.Exec(context.Background(), `
			INSERT INTO pds_set_aggregates(
				kind,actor_did,scope_key,subject_uri,eligible_source_count,representative_source_uri,activated_at
			) VALUES($1,$2,$3,$3,1,$4,$5)
			ON CONFLICT(kind,actor_did,scope_key) DO UPDATE SET
				eligible_source_count=pds_set_aggregates.eligible_source_count+1
		`, table, did, subjectURI, uri, activityAt); err != nil {
			t.Fatalf("seed logical %s: %v", table, err)
		}
	}
	return uri
}

func seedSavedPost(t *testing.T, pool *pgxpool.Pool, ownerDID, postURI string, folderID *string, savedAt time.Time) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO saved_posts (owner_did, post_uri, folder_id, saved_at)
		VALUES ($1, $2, $3, $4)
	`, ownerDID, postURI, folderID, savedAt); err != nil {
		t.Fatalf("seed saved post: %v", err)
	}
}

func seedPostMention(t *testing.T, pool *pgxpool.Pool, postURI, mentionedDID string, indexedAt time.Time) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO craftsky_post_mentions (post_uri, mentioned_did, created_at, indexed_at)
		VALUES ($1, $2, $3, $3)
	`, postURI, mentionedDID, indexedAt); err != nil {
		t.Fatalf("seed post mention: %v", err)
	}
}

func seedModerationOutput(t *testing.T, pool *pgxpool.Pool, subjectType, subjectDID, subjectURI, value string, createdAt time.Time) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO moderation_outputs (
			id, source_did, subject_type, subject_did, subject_collection,
			subject_rkey, subject_uri, value, action, created_at, indexed_at
		)
		VALUES (
			$1, 'did:plc:labeler', $2, $3,
			CASE WHEN $2 = 'post' THEN 'social.craftsky.feed.post' ELSE NULL END,
			CASE WHEN $2 = 'post' THEN split_part($4, '/', 5) ELSE NULL END,
			NULLIF($4, ''), $5, 'apply', $6, $6
		)`, "mod-"+subjectType+"-"+subjectDID+"-"+subjectURI+"-"+value+"-"+createdAt.Format("150405.000000000"), subjectType, subjectDID, subjectURI, value, createdAt); err != nil {
		t.Fatalf("seed moderation output: %v", err)
	}
}

func postRowURIs(rows []*api.PostRow) []string {
	out := make([]string, len(rows))
	for i, row := range rows {
		out[i] = row.URI
	}
	return out
}

func assertPostRowURIs(t *testing.T, rows []*api.PostRow, want []string) {
	t.Helper()
	got := postRowURIs(rows)
	if strings.Join(got, ",") != strings.Join(want, ",") {
		t.Fatalf("rows = %v, want %v", got, want)
	}
}

func TestPostStoreAuthorizationDenialEmitsBoundedRelationshipOutcome(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedMember(t, pool, "did:plc:bob")
	seedBlockAggregate(t, pool, "did:plc:alice", "did:plc:bob", time.Now())
	recorder := observability.NewInMemoryMetricRecorder()
	store := api.NewPostStore(pool, observability.New(observability.Config{MetricRecorder: recorder}))

	err := store.AuthorizeDirectedInteraction(
		context.Background(),
		syntax.DID("did:plc:alice"),
		syntax.DID("did:plc:bob"),
		relationships.OperationLikeCreate,
	)
	if !errors.Is(err, api.ErrInteractionBlocked) {
		t.Fatalf("authorization error = %v", err)
	}
	calls := recorder.Calls()
	if len(calls) != 1 {
		t.Fatalf("relationship metric calls = %d, want 1", len(calls))
	}
	attrs := calls[0].Attributes
	if attrs["operation"] != "authorization_like" || attrs["stage"] != "policy" || attrs["result"] != "denied" || attrs["error_class"] != "policy" {
		t.Fatalf("authorization metric = %#v", calls[0])
	}
}

func TestPostStore_ReadOne_HappyPath(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedBskyProfile(t, pool, "did:plc:alice", "Alice", "bafyavatar")
	seedPost(t, pool, "did:plc:alice", "rk1", "hello", time.Now())

	store := api.NewPostStore(pool)
	row, err := store.ReadOne(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	if row.Text != "hello" || row.DID != "did:plc:alice" || row.Rkey != "rk1" {
		t.Errorf("row mismatch: %+v", row)
	}
	if row.AuthorDisplayName == nil || *row.AuthorDisplayName != "Alice" {
		t.Errorf("displayName = %v", row.AuthorDisplayName)
	}
	if row.AuthorAvatarCID == nil || *row.AuthorAvatarCID != "bafyavatar" {
		t.Errorf("avatarCID = %v", row.AuthorAvatarCID)
	}
	if row.AuthorAvatarMime == nil || *row.AuthorAvatarMime != "image/jpeg" {
		t.Errorf("avatarMime = %v", row.AuthorAvatarMime)
	}
}

func TestPostStore_ProjectsExternalEmbedAcrossCanonicalReads(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	ctx := context.Background()
	seedMember(t, pool, "did:plc:alice")
	rootURI := seedPost(t, pool, "did:plc:alice", "root", "root", time.Date(2026, 8, 25, 10, 0, 0, 0, time.UTC))
	rootRecord := `{"$type":"social.craftsky.feed.post","text":"root","embed":{"$type":"app.bsky.embed.external","external":{"uri":"https://metadata.example/pattern","title":"Metadata","description":"Description"}}}`
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET record=$2::jsonb WHERE uri=$1`, rootURI, rootRecord); err != nil {
		t.Fatalf("seed root record: %v", err)
	}
	commentURI := "at://did:plc:alice/social.craftsky.feed.post/comment"
	commentRecord := `{"$type":"social.craftsky.feed.post","text":"comment","embed":{"$type":"app.bsky.embed.external","external":{"uri":"https://thumb.example/pattern","title":"Thumbnail","description":"","thumb":{"ref":{"$link":"bafythumb"},"mimeType":"image/png","size":123}}}}`
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_posts (
			uri, did, rkey, cid, text, reply_root_uri, reply_root_cid,
			reply_parent_uri, reply_parent_cid, record, created_at, indexed_at, profile_sort_at
		) VALUES ($1, 'did:plc:alice', 'comment', 'bafycomment', 'comment', $2, 'bafyroot', $2, 'bafyroot', $3::jsonb, $4, $4, $4)
	`, commentURI, rootURI, commentRecord, time.Date(2026, 8, 25, 10, 1, 0, 0, time.UTC)); err != nil {
		t.Fatalf("seed comment: %v", err)
	}

	store := api.NewPostStore(pool)
	detail, err := store.ReadOne(ctx, "did:plc:alice", "root")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	profile, _, err := store.ListByAuthor(ctx, "did:plc:alice", 20, "")
	if err != nil {
		t.Fatalf("ListByAuthor: %v", err)
	}
	comments, _, err := store.ListCommentsByAuthor(ctx, "did:plc:alice", 20, "")
	if err != nil {
		t.Fatalf("ListCommentsByAuthor: %v", err)
	}
	replies, _, err := store.ListRootComments(ctx, rootURI, "did:plc:viewer", "oldest", 20, "")
	if err != nil {
		t.Fatalf("ListRootComments: %v", err)
	}

	for surface, row := range map[string]*api.PostRow{
		"detail":  detail,
		"profile": profile[0],
	} {
		response := api.BuildPostResponse(row, "alice.example")
		if response.External == nil || response.External.URI != "https://metadata.example/pattern" || response.External.Thumb != nil {
			t.Fatalf("%s external = %#v", surface, response.External)
		}
	}
	for surface, rows := range map[string][]*api.PostRow{"comments": comments, "replies": replies} {
		response := api.BuildPostResponse(rows[0], "alice.example")
		if response.External == nil || response.External.Thumb == nil || response.External.Thumb.CID != "bafythumb" {
			t.Fatalf("%s external = %#v", surface, response.External)
		}
	}
}

func TestPostStore_ReadOneReturnsMaterializedLanguages(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	uri := seedPost(t, pool, "did:plc:alice", "rk1", "bonjour", time.Now())
	if _, err := pool.Exec(
		context.Background(),
		`UPDATE craftsky_posts SET langs = ARRAY['en', 'fr-CA']::text[] WHERE uri = $1`,
		uri,
	); err != nil {
		t.Fatalf("seed post languages: %v", err)
	}

	row, err := api.NewPostStore(pool).ReadOne(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	if len(row.Langs) != 2 || row.Langs[0] != "en" || row.Langs[1] != "fr-CA" {
		t.Fatalf("row languages = %v", row.Langs)
	}
	response := api.BuildPostResponse(row, syntax.Handle("alice.example"))
	if len(response.Langs) != 2 ||
		response.Langs[0] != "en" ||
		response.Langs[1] != "fr-CA" {
		t.Fatalf("response languages = %v", response.Langs)
	}
}

func TestPostStore_ReadOneReturnsSponsoredAndSelfDrafted(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	uri := seedPost(t, pool, "did:plc:alice", "rk1", "project", time.Now())
	seedProjectMaterialization(t, pool, uri, "social.craftsky.feed.defs#knitting", "Original")
	if _, err := pool.Exec(context.Background(), `
		UPDATE craftsky_posts SET sponsored = true WHERE uri = $1
	`, uri); err != nil {
		t.Fatalf("seed sponsored post: %v", err)
	}
	if _, err := pool.Exec(context.Background(), `
		UPDATE craftsky_project_posts
		SET raw_project = '{"common":{"craftType":"social.craftsky.feed.defs#knitting","pattern":{"selfDrafted":true}}}'::jsonb
		WHERE uri = $1
	`, uri); err != nil {
		t.Fatalf("seed self-drafted project: %v", err)
	}

	row, err := api.NewPostStore(pool).ReadOne(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	if !row.Sponsored || row.Project == nil || row.Project.Common.Pattern == nil || row.Project.Common.Pattern.SelfDrafted == nil || !*row.Project.Common.Pattern.SelfDrafted {
		t.Fatalf("row = %#v, want sponsored self-drafted project", row)
	}
}

func TestPostStore_ReadOne_HydratesProjectFromMaterialization(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	uri := seedPost(t, pool, "did:plc:alice", "rk1", "project", time.Now())
	seedProjectMaterialization(t, pool, uri, "social.craftsky.feed.defs#knitting", "Hitchhiker Shawl")

	row, err := api.NewPostStore(pool).ReadOne(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	if !row.IsProject || row.ProjectCraftType == nil || *row.ProjectCraftType != "social.craftsky.feed.defs#knitting" {
		t.Fatalf("project flags = (%v, %v)", row.IsProject, row.ProjectCraftType)
	}
	if row.Project == nil || row.Project.Common.Title == nil || *row.Project.Common.Title != "Hitchhiker Shawl" {
		t.Fatalf("project = %+v", row.Project)
	}
}

func TestPostStore_ReadOne_GeneralPostOmitsProject(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedPost(t, pool, "did:plc:alice", "rk1", "general", time.Now())

	row, err := api.NewPostStore(pool).ReadOne(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	if row.IsProject || row.ProjectCraftType != nil || row.Project != nil {
		t.Fatalf("general project fields = isProject=%v craft=%v project=%+v", row.IsProject, row.ProjectCraftType, row.Project)
	}
}

func TestPostStore_ReadOne_NoBlueskyMirror(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedPost(t, pool, "did:plc:alice", "rk1", "hello", time.Now())

	store := api.NewPostStore(pool)
	row, err := store.ReadOne(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	if row.AuthorDisplayName != nil {
		t.Errorf("expected nil displayName, got %v", *row.AuthorDisplayName)
	}
	if row.AuthorAvatarCID != nil {
		t.Errorf("expected nil avatarCID, got %v", *row.AuthorAvatarCID)
	}
}

func TestPostStore_ReadOne_AttachesWarningMetadataWithoutRawReason(t *testing.T) {
	t.Parallel()
	ctx := context.Background()
	now := time.Date(2026, 5, 30, 12, 0, 0, 0, time.UTC)

	tests := []struct {
		name        string
		subjectType string
		subjectURI  string
		wantKind    string
	}{
		{name: "post warn", subjectType: "post", wantKind: "post"},
		{name: "author warn", subjectType: "account", wantKind: "author"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			pool := testdb.WithSchema(t, postStoreDDL)
			seedMember(t, pool, "did:plc:bob")
			uri := seedPost(t, pool, "did:plc:bob", "rk1", "warned but visible", now)
			subjectURI := ""
			if tc.subjectType == "post" {
				subjectURI = uri
			}
			if _, err := pool.Exec(ctx, `
				INSERT INTO moderation_outputs (
					id, source_did, subject_type, subject_did, subject_collection,
					subject_rkey, subject_uri, value, action, internal_reason, created_at, indexed_at
				)
				VALUES (
					$1, 'did:plc:labeler', $2, 'did:plc:bob',
					CASE WHEN $2 = 'post' THEN 'social.craftsky.feed.post' ELSE NULL END,
					CASE WHEN $2 = 'post' THEN 'rk1' ELSE NULL END,
					NULLIF($3, ''), 'warn', 'apply', 'raw unsafe reason fixture', $4, $4
				)`, "warn-"+tc.subjectType, tc.subjectType, subjectURI, now); err != nil {
				t.Fatalf("seed warn output: %v", err)
			}

			row, err := api.NewPostStore(pool).ReadOne(ctx, "did:plc:bob", "rk1")
			if err != nil {
				t.Fatalf("ReadOne: %v", err)
			}
			if row.ModerationWarningKind == nil || *row.ModerationWarningKind != tc.wantKind {
				t.Fatalf("ModerationWarningKind = %v, want %q", row.ModerationWarningKind, tc.wantKind)
			}
			resp := api.BuildPostResponse(row, syntax.Handle("bob.example"))
			data, err := json.Marshal(resp)
			if err != nil {
				t.Fatalf("marshal response: %v", err)
			}
			if !strings.Contains(string(data), `"warningKind":"`+tc.wantKind+`"`) {
				t.Fatalf("response missing warning kind %q: %s", tc.wantKind, data)
			}
			if strings.Contains(string(data), "raw unsafe reason fixture") || strings.Contains(string(data), "internalReason") {
				t.Fatalf("response leaked raw moderation reason: %s", data)
			}
		})
	}
}

func TestPostStore_ReadOne_PreservesImagesJSON(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO craftsky_posts (uri, did, rkey, cid, text, images, record, created_at, indexed_at)
		VALUES (
			'at://did:plc:alice/social.craftsky.feed.post/rk1',
			'did:plc:alice',
			'rk1',
			'bafycid',
			'hello',
			'[{
				"cid":"bafkimage",
				"mime":"image/jpeg",
				"size":253496,
				"alt":"project photo",
				"aspectRatio":{"width":919,"height":2000}
			}]'::jsonb,
			'{}'::jsonb,
			now(),
			now()
		)`); err != nil {
		t.Fatalf("seed post with images: %v", err)
	}

	store := api.NewPostStore(pool)
	row, err := store.ReadOne(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ReadOne: %v", err)
	}
	if len(row.Images) == 0 {
		t.Fatalf("images missing on row")
	}
	if got := string(row.Images); got == "" || got == "null" {
		t.Fatalf("images json = %q", got)
	}
}

func TestPostStore_ReadOne_NotFound(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")

	store := api.NewPostStore(pool)
	_, err := store.ReadOne(context.Background(), "did:plc:alice", "missing")
	if !errors.Is(err, api.ErrPostNotFound) {
		t.Fatalf("want ErrPostNotFound, got %v", err)
	}
}

func TestPostStore_ReadOne_HiddenPostOrHiddenAuthorReturnsNotFound(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		name       string
		moderation func(t *testing.T, pool *pgxpool.Pool, uri string)
	}{
		{name: "post hide", moderation: func(t *testing.T, pool *pgxpool.Pool, uri string) {
			seedModerationOutput(t, pool, "post", "did:plc:bob", uri, "hide", time.Now())
		}},
		{name: "author takedown", moderation: func(t *testing.T, pool *pgxpool.Pool, uri string) {
			seedModerationOutput(t, pool, "account", "did:plc:bob", "", "takedown", time.Now())
		}},
	} {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			pool := testdb.WithSchema(t, postStoreDDL)
			seedMember(t, pool, "did:plc:bob")
			uri := seedPost(t, pool, "did:plc:bob", "rk1", "hidden", time.Now())
			tc.moderation(t, pool, uri)

			store := api.NewPostStore(pool)
			_, err := store.ReadOne(context.Background(), "did:plc:bob", "rk1")
			if !errors.Is(err, api.ErrPostNotFound) {
				t.Fatalf("want ErrPostNotFound, got %v", err)
			}
		})
	}
}

func TestPostStore_ReadOneForViewer_HiddenPostIsVisibleOnlyToItsAuthor(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	now := time.Date(2026, 9, 11, 12, 0, 0, 0, time.UTC)
	uri := seedPost(t, pool, "did:plc:alice", "hidden-post", "hidden", now)
	seedModerationOutput(t, pool, "post", "did:plc:alice", uri, "hide", now.Add(time.Minute))
	store := api.NewPostStore(pool)

	row, err := store.ReadOneForViewer(
		context.Background(),
		"did:plc:alice",
		"hidden-post",
		"did:plc:alice",
	)
	if err != nil {
		t.Fatalf("author read: %v", err)
	}
	if row.URI != uri || row.Text != "hidden" {
		t.Fatalf("author row = %+v", row)
	}

	_, err = store.ReadOneForViewer(
		context.Background(),
		"did:plc:alice",
		"hidden-post",
		"did:plc:bob",
	)
	if !errors.Is(err, api.ErrPostNotFound) {
		t.Fatalf("other viewer error = %v, want ErrPostNotFound", err)
	}
}

func TestPostStore_ReadPostByURI_HiddenPostReturnsNotFound(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	store := api.NewPostStore(pool)
	now := time.Date(2026, 5, 30, 12, 0, 0, 0, time.UTC)
	uri := seedPost(t, pool, "did:plc:alice", "hidden-uri", "hidden", now)
	seedModerationOutput(t, pool, "post", "did:plc:alice", uri, "hide", now.Add(time.Minute))

	_, err := store.ReadPostByURI(context.Background(), uri)
	if !errors.Is(err, api.ErrPostNotFound) {
		t.Fatalf("ReadPostByURI err = %v, want ErrPostNotFound", err)
	}
}

func TestPostStore_ReadPostByURI_NonClearImagePostReturnsNotFound(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	uri := seedPost(t, pool, "did:plc:alice", "image-pending", "pending", time.Now().UTC())
	store := api.NewPostStore(pool)

	if _, err := store.ReadPostByURI(context.Background(), uri); err != nil {
		t.Fatalf("ReadPostByURI clear post: %v", err)
	}
	if _, err := pool.Exec(context.Background(), `
		UPDATE image_subject_states
		SET visibility_state='error'
		WHERE subject_uri=$1
	`, uri); err == nil {
		t.Fatal("invalid image visibility state unexpectedly accepted")
	}
	if _, err := pool.Exec(context.Background(), `
		UPDATE image_subject_states
		SET visibility_state='blocked'
		WHERE subject_uri=$1
	`, uri); err != nil {
		t.Fatalf("block image subject: %v", err)
	}

	_, err := store.ReadPostByURI(context.Background(), uri)
	if !errors.Is(err, api.ErrPostNotFound) {
		t.Fatalf("ReadPostByURI non-clear error = %v, want ErrPostNotFound", err)
	}
}

func TestPostStore_ListByAuthor_OrdersByIndexedAtDesc(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	t1 := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	t2 := time.Date(2026, 5, 2, 12, 0, 0, 0, time.UTC)
	t3 := time.Date(2026, 5, 3, 12, 0, 0, 0, time.UTC)
	seedPost(t, pool, "did:plc:alice", "rk1", "first", t1)
	seedPost(t, pool, "did:plc:alice", "rk2", "second", t2)
	seedPost(t, pool, "did:plc:alice", "rk3", "third", t3)

	store := api.NewPostStore(pool)
	rows, cursor, err := store.ListByAuthor(context.Background(), "did:plc:alice", 50, "")
	if err != nil {
		t.Fatalf("ListByAuthor: %v", err)
	}
	if cursor != "" {
		t.Errorf("want empty cursor on final page, got %q", cursor)
	}
	if len(rows) != 3 {
		t.Fatalf("want 3 rows, got %d", len(rows))
	}
	if rows[0].Rkey != "rk3" || rows[1].Rkey != "rk2" || rows[2].Rkey != "rk1" {
		t.Errorf("ordering wrong: %s,%s,%s", rows[0].Rkey, rows[1].Rkey, rows[2].Rkey)
	}
}

func TestPostStore_ListByAuthorAppliesLanguageVisibilityBeforePagination(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	ctx := context.Background()
	base := time.Date(2026, 7, 29, 17, 0, 0, 0, time.UTC)
	english := seedPost(t, pool, "did:plc:alice", "profile-english", "English", base.Add(4*time.Minute))
	french := seedPost(t, pool, "did:plc:alice", "profile-french", "French", base.Add(3*time.Minute))
	multilingual := seedPost(t, pool, "did:plc:alice", "profile-multi", "Multi", base.Add(2*time.Minute))
	untagged := seedPost(t, pool, "did:plc:alice", "profile-untagged", "Legacy", base.Add(time.Minute))
	if _, err := pool.Exec(ctx, `
		UPDATE craftsky_posts
		SET langs = CASE uri
			WHEN $1 THEN ARRAY['en']::text[]
			WHEN $2 THEN ARRAY['fr']::text[]
			WHEN $3 THEN ARRAY['en', 'fr']::text[]
			ELSE langs
		END
		WHERE uri IN ($1, $2, $3)
	`, english, french, multilingual); err != nil {
		t.Fatalf("seed languages: %v", err)
	}

	store := api.NewPostStore(pool)
	rows, cursor, err := store.ListByAuthorWithLanguages(
		ctx,
		"did:plc:viewer",
		"did:plc:alice",
		[]string{"en"},
		2,
		"",
	)
	if err != nil {
		t.Fatalf("ListByAuthorWithLanguages: %v", err)
	}
	if got, want := postRowURIs(rows), []string{english, multilingual}; !slices.Equal(got, want) || cursor == "" {
		t.Fatalf("rows = %v cursor=%q, want %v and cursor", got, cursor, want)
	}
	if slices.Contains(postRowURIs(rows), french) || slices.Contains(postRowURIs(rows), untagged) {
		t.Fatal("profile posts leaked mismatched or untagged content")
	}

	ownRows, _, err := store.ListByAuthorWithLanguages(
		ctx,
		"did:plc:alice",
		"did:plc:alice",
		[]string{"cy"},
		10,
		"",
	)
	if err != nil {
		t.Fatalf("own ListByAuthorWithLanguages: %v", err)
	}
	if got, want := postRowURIs(ownRows), []string{english, french, multilingual, untagged}; !slices.Equal(got, want) {
		t.Fatalf("own rows = %v, want %v", got, want)
	}
}

func projectPostStoreTestPool(t *testing.T, ddl string) *pgxpool.Pool {
	t.Helper()
	pool := testdb.WithSchema(t, ddl)
	if err := testdb.ApplyMigrations(t.Context(), pool, "000138_project_update_projection.up.sql"); err != nil {
		t.Fatal(err)
	}
	return pool
}

func TestPostStore_ListProjectsByAuthorAppliesLanguageVisibility(t *testing.T) {
	pool := projectPostStoreTestPool(t, postStoreDDL)
	ctx := context.Background()
	base := time.Date(2026, 7, 29, 18, 0, 0, 0, time.UTC)
	english := seedPost(t, pool, "did:plc:alice", "project-profile-en", "English", base.Add(3*time.Minute))
	french := seedPost(t, pool, "did:plc:alice", "project-profile-fr", "French", base.Add(2*time.Minute))
	ownFrench := seedPost(t, pool, "did:plc:viewer", "project-profile-own", "Mine", base.Add(time.Minute))
	for _, uri := range []string{english, french, ownFrench} {
		seedProjectMaterialization(t, pool, uri, "social.craftsky.feed.defs#knitting", "Project")
	}
	if _, err := pool.Exec(ctx, `
		UPDATE craftsky_posts
		SET langs = CASE uri
			WHEN $1 THEN ARRAY['en']::text[]
			WHEN $2 THEN ARRAY['fr']::text[]
			WHEN $3 THEN ARRAY['fr']::text[]
			ELSE langs
		END
		WHERE uri IN ($1, $2, $3)
	`, english, french, ownFrench); err != nil {
		t.Fatalf("seed languages: %v", err)
	}

	store := api.NewPostStore(pool)
	rows, _, err := store.ListProjectsByAuthorWithLanguages(ctx, "did:plc:viewer", "did:plc:alice", []string{"en"}, 10, "")
	if err != nil {
		t.Fatalf("ListProjectsByAuthorWithLanguages: %v", err)
	}
	if got, want := postRowURIs(rows), []string{english}; !slices.Equal(got, want) {
		t.Fatalf("rows = %v, want %v", got, want)
	}
	ownRows, _, err := store.ListProjectsByAuthorWithLanguages(ctx, "did:plc:viewer", "did:plc:viewer", []string{"en"}, 10, "")
	if err != nil {
		t.Fatalf("own ListProjectsByAuthorWithLanguages: %v", err)
	}
	if got, want := postRowURIs(ownRows), []string{ownFrench}; !slices.Equal(got, want) {
		t.Fatalf("own rows = %v, want %v", got, want)
	}
}

func TestPostStore_ListCommentsByAuthorAppliesLanguageVisibility(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	ctx := context.Background()
	base := time.Date(2026, 7, 29, 19, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:bob", "comment-root", "Root", base)
	english := seedReplyPost(t, pool, "did:plc:alice", "comment-profile-en", "English", root, root, base.Add(3*time.Minute))
	french := seedReplyPost(t, pool, "did:plc:alice", "comment-profile-fr", "French", root, root, base.Add(2*time.Minute))
	ownFrench := seedReplyPost(t, pool, "did:plc:viewer", "comment-profile-own", "Mine", root, root, base.Add(time.Minute))
	if _, err := pool.Exec(ctx, `
		UPDATE craftsky_posts
		SET langs = CASE uri
			WHEN $1 THEN ARRAY['en']::text[]
			WHEN $2 THEN ARRAY['fr']::text[]
			WHEN $3 THEN ARRAY['fr']::text[]
			ELSE langs
		END
		WHERE uri IN ($1, $2, $3)
	`, english, french, ownFrench); err != nil {
		t.Fatalf("seed languages: %v", err)
	}

	store := api.NewPostStore(pool)
	rows, _, err := store.ListCommentsByAuthorWithLanguages(ctx, "did:plc:viewer", "did:plc:alice", []string{"en"}, 10, "")
	if err != nil {
		t.Fatalf("ListCommentsByAuthorWithLanguages: %v", err)
	}
	if got, want := postRowURIs(rows), []string{english}; !slices.Equal(got, want) {
		t.Fatalf("rows = %v, want %v", got, want)
	}
	ownRows, _, err := store.ListCommentsByAuthorWithLanguages(ctx, "did:plc:viewer", "did:plc:viewer", []string{"en"}, 10, "")
	if err != nil {
		t.Fatalf("own ListCommentsByAuthorWithLanguages: %v", err)
	}
	if got, want := postRowURIs(ownRows), []string{ownFrench}; !slices.Equal(got, want) {
		t.Fatalf("own rows = %v, want %v", got, want)
	}
}

func TestPostStore_ListByAuthor_FiltersModeratedRowsBeforeLimit(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	store := api.NewPostStore(pool)
	now := time.Date(2026, 5, 30, 12, 0, 0, 0, time.UTC)
	hiddenURI := seedPost(t, pool, "did:plc:alice", "hidden", "hidden", now.Add(3*time.Minute))
	visible1 := seedPost(t, pool, "did:plc:alice", "visible1", "visible 1", now.Add(2*time.Minute))
	visible2 := seedPost(t, pool, "did:plc:alice", "visible2", "visible 2", now.Add(time.Minute))
	seedModerationOutput(t, pool, "post", "did:plc:alice", hiddenURI, "hide", now.Add(4*time.Minute))

	rows, cursor, err := store.ListByAuthor(context.Background(), "did:plc:alice", 2, "")
	if err != nil {
		t.Fatalf("ListByAuthor: %v", err)
	}
	assertPostRowURIs(t, rows, []string{visible1, visible2})
	if cursor == "" {
		t.Fatal("cursor is empty, want deterministic full page after filtering")
	}
}

func TestPostStore_IT017LanguageEligibilityDoesNotOverrideModeration(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:viewer")
	seedMember(t, pool, "did:plc:alice")
	store := api.NewPostStore(pool)
	now := time.Date(2026, 7, 29, 20, 0, 0, 0, time.UTC)
	hiddenURI := seedPost(t, pool, "did:plc:alice", "hidden", "hidden", now.Add(3*time.Minute))
	visibleURI := seedPost(t, pool, "did:plc:alice", "visible", "visible", now.Add(2*time.Minute))
	if _, err := pool.Exec(
		context.Background(),
		`UPDATE craftsky_posts SET langs = ARRAY['en']::text[] WHERE uri IN ($1, $2)`,
		hiddenURI,
		visibleURI,
	); err != nil {
		t.Fatalf("seed matching languages: %v", err)
	}
	seedModerationOutput(t, pool, "post", "did:plc:alice", hiddenURI, "hide", now.Add(4*time.Minute))

	rows, _, err := store.ListByAuthorWithLanguages(
		context.Background(),
		"did:plc:viewer",
		"did:plc:alice",
		[]string{"en"},
		10,
		"",
	)
	if err != nil {
		t.Fatalf("ListByAuthorWithLanguages: %v", err)
	}
	assertPostRowURIs(t, rows, []string{visibleURI})
}

func TestPostStore_ListCommentsByAuthor_FiltersModeratedRowsBeforeLimit(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedMember(t, pool, "did:plc:bob")
	store := api.NewPostStore(pool)
	now := time.Date(2026, 5, 30, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:bob", "root", "root", now)
	hiddenURI := seedReplyPost(t, pool, "did:plc:alice", "hidden-comment", "hidden", root, root, now.Add(3*time.Minute))
	visible1 := seedReplyPost(t, pool, "did:plc:alice", "visible-comment-1", "visible 1", root, root, now.Add(2*time.Minute))
	visible2 := seedReplyPost(t, pool, "did:plc:alice", "visible-comment-2", "visible 2", root, root, now.Add(time.Minute))
	seedModerationOutput(t, pool, "post", "did:plc:alice", hiddenURI, "takedown", now.Add(4*time.Minute))

	rows, cursor, err := store.ListCommentsByAuthor(context.Background(), "did:plc:alice", 2, "")
	if err != nil {
		t.Fatalf("ListCommentsByAuthor: %v", err)
	}
	assertPostRowURIs(t, rows, []string{visible1, visible2})
	if cursor == "" {
		t.Fatal("cursor is empty, want deterministic full page after filtering")
	}
}

func TestPostStore_ListByAuthor_ExcludesCommentsRepliesAndProjects(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	projectRoot := seedPost(t, pool, "did:plc:alice", "project-root", "project", base.Add(3*time.Minute))
	seedProjectMaterialization(t, pool, projectRoot, "social.craftsky.feed.defs#knitting", "Project Root")
	comment := seedReplyPost(t, pool, "did:plc:alice", "comment", "comment", root, root, base.Add(time.Minute))
	seedReplyPost(t, pool, "did:plc:alice", "nested", "nested", root, comment, base.Add(2*time.Minute))

	store := api.NewPostStore(pool)
	rows, _, err := store.ListByAuthor(context.Background(), "did:plc:alice", 50, "")
	if err != nil {
		t.Fatalf("ListByAuthor: %v", err)
	}
	if len(rows) != 1 || rows[0].Rkey != "root" {
		t.Fatalf("rows = %v, want only non-project root", replyRkeys(rows))
	}
}

func TestPostStore_ListByAuthor_IncludesAuthoredQuotePostsAndExcludesReposts(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedMember(t, pool, "did:plc:bob")
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	target := seedPost(t, pool, "did:plc:bob", "target", "target", base)
	quote := seedQuotePost(t, pool, "did:plc:alice", "quote", "quote commentary", target, "bafytarget", base.Add(time.Minute))
	seedInteraction(t, pool, "repost", "did:plc:alice", "repost-target", target, false)

	rows, cursor, err := api.NewPostStore(pool).ListByAuthor(context.Background(), "did:plc:alice", 50, "")
	if err != nil {
		t.Fatalf("ListByAuthor: %v", err)
	}
	if cursor != "" {
		t.Fatalf("cursor = %q, want empty", cursor)
	}
	assertPostRowURIs(t, rows, []string{quote})
}

func TestPostStore_ListRepostsByAuthor_PaginatesLogicalRepostsByActivationAndSubjectURI(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol", "did:plc:dave"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 9, 27, 12, 0, 0, 0, time.UTC)
	bob := seedPost(t, pool, "did:plc:bob", "post", "Bob", base)
	carol := seedPost(t, pool, "did:plc:carol", "post", "Carol", base)
	dave := seedPost(t, pool, "did:plc:dave", "post", "Dave", base)
	seedInteraction(t, pool, "repost", "did:plc:alice", "bob-1", bob, false)
	seedInteraction(t, pool, "repost", "did:plc:alice", "bob-2", bob, false)
	seedInteraction(t, pool, "repost", "did:plc:alice", "carol", carol, false)
	seedInteraction(t, pool, "repost", "did:plc:alice", "dave", dave, false)
	if _, err := pool.Exec(context.Background(), `
		UPDATE pds_set_aggregates
		SET activated_at = CASE subject_uri
			WHEN $1 THEN $2::timestamptz
			ELSE $3::timestamptz
		END
		WHERE kind = 'repost' AND actor_did = 'did:plc:alice'
	`, bob, base.Add(2*time.Hour), base.Add(time.Hour)); err != nil {
		t.Fatalf("set repost activation times: %v", err)
	}

	store := api.NewPostStore(pool)
	page1, cursor, err := store.ListRepostsByAuthor(context.Background(), "did:plc:alice", 2, "")
	if err != nil {
		t.Fatalf("ListRepostsByAuthor page 1: %v", err)
	}
	if got, want := postRowURIs(page1), []string{bob, dave}; !slices.Equal(got, want) || cursor == "" {
		t.Fatalf("page 1 = %v cursor=%q, want %v and cursor", got, cursor, want)
	}
	page2, next, err := store.ListRepostsByAuthor(context.Background(), "did:plc:alice", 2, cursor)
	if err != nil {
		t.Fatalf("ListRepostsByAuthor page 2: %v", err)
	}
	if got, want := postRowURIs(page2), []string{carol}; !slices.Equal(got, want) || next != "" {
		t.Fatalf("page 2 = %v cursor=%q, want %v and final page", got, next, want)
	}
}

func TestPostStore_ListRepostsByAuthor_FiltersVisibilityBeforePagination(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:viewer", "did:plc:bob", "did:plc:carol", "did:plc:dave", "did:plc:eve"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 9, 27, 12, 0, 0, 0, time.UTC)
	english := seedPost(t, pool, "did:plc:bob", "english", "English", base)
	french := seedPost(t, pool, "did:plc:carol", "french", "French", base)
	hidden := seedPost(t, pool, "did:plc:dave", "hidden", "Hidden", base)
	blocked := seedPost(t, pool, "did:plc:eve", "blocked", "Blocked", base)
	for index, uri := range []string{english, french, hidden, blocked} {
		seedInteraction(t, pool, "repost", "did:plc:alice", fmt.Sprintf("visibility-%d", index), uri, false)
	}
	if _, err := pool.Exec(context.Background(), `
		UPDATE craftsky_posts
		SET langs = CASE uri WHEN $1 THEN ARRAY['fr']::text[] ELSE ARRAY['en']::text[] END
		WHERE uri IN ($1, $2, $3, $4)
	`, french, english, hidden, blocked); err != nil {
		t.Fatalf("seed repost subject languages: %v", err)
	}
	seedModerationOutput(t, pool, "post", "did:plc:dave", hidden, "hide", base.Add(time.Hour))
	seedBlockAggregate(t, pool, "did:plc:eve", "did:plc:viewer", base.Add(time.Hour))

	rows, _, err := api.NewPostStore(pool).ListRepostsByAuthorWithLanguages(
		context.Background(),
		"did:plc:viewer",
		"did:plc:alice",
		[]string{"en"},
		10,
		"",
	)
	if err != nil {
		t.Fatalf("ListRepostsByAuthorWithLanguages: %v", err)
	}
	if got, want := postRowURIs(rows), []string{english}; !slices.Equal(got, want) {
		t.Fatalf("visible reposts = %v, want %v", got, want)
	}
}

func TestPostStore_ListProjectsByAuthor_ReturnsOnlyTopLevelProjects(t *testing.T) {
	t.Parallel()
	pool := projectPostStoreTestPool(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	now := time.Date(2026, 6, 7, 12, 0, 0, 0, time.UTC)
	projectRoot := seedPost(t, pool, "did:plc:alice", "project-root", "project", now)
	seedProjectMaterialization(t, pool, projectRoot, "social.craftsky.feed.defs#knitting", "Root Project")
	generalRoot := seedPost(t, pool, "did:plc:alice", "general-root", "general", now.Add(-time.Minute))
	projectReply := seedReplyPost(t, pool, "did:plc:alice", "project-reply", "reply project", generalRoot, generalRoot, now.Add(-2*time.Minute))
	seedProjectMaterialization(t, pool, projectReply, "social.craftsky.feed.defs#knitting", "Reply Project")
	projectQuote := seedPost(t, pool, "did:plc:alice", "project-quote", "quote project", now.Add(-3*time.Minute))
	seedProjectMaterialization(t, pool, projectQuote, "social.craftsky.feed.defs#knitting", "Quote Project")
	if _, err := pool.Exec(context.Background(), `UPDATE craftsky_posts SET quote_uri = $2, quote_cid = 'bafyQuote' WHERE uri = $1`, projectQuote, generalRoot); err != nil {
		t.Fatalf("mark project quote: %v", err)
	}

	rows, cursor, err := api.NewPostStore(pool).ListProjectsByAuthor(context.Background(), "did:plc:alice", 50, "")
	if err != nil {
		t.Fatalf("ListProjectsByAuthor: %v", err)
	}
	if cursor != "" {
		t.Fatalf("cursor = %q, want empty", cursor)
	}
	if len(rows) != 1 || rows[0].URI != projectRoot || rows[0].Project == nil {
		t.Fatalf("rows = %+v, want only root project", rows)
	}
}

func TestPostStore_ListCommentsByAuthor_ReturnsCommentsAndRepliesOnly(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	comment := seedReplyPost(t, pool, "did:plc:alice", "comment", "comment", root, root, base.Add(time.Minute))
	seedReplyPost(t, pool, "did:plc:alice", "nested", "nested", root, comment, base.Add(2*time.Minute))
	seedReplyPost(t, pool, "did:plc:bob", "bob-comment", "bob", root, root, base.Add(3*time.Minute))

	store := api.NewPostStore(pool)
	rows, cursor, err := store.ListCommentsByAuthor(context.Background(), "did:plc:alice", 50, "")
	if err != nil {
		t.Fatalf("ListCommentsByAuthor: %v", err)
	}
	if cursor != "" {
		t.Fatalf("cursor = %q, want empty", cursor)
	}
	if len(rows) != 2 || rows[0].Rkey != "nested" || rows[1].Rkey != "comment" {
		t.Fatalf("rows = %v", replyRkeys(rows))
	}
}

func TestPostStore_ListCommentsByAuthor_Paginates(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	for i := 0; i < 3; i++ {
		seedReplyPost(t, pool, "did:plc:alice", "comment"+string(rune('0'+i)), "comment", root, root, base.Add(time.Duration(i+1)*time.Hour))
	}

	store := api.NewPostStore(pool)
	page1, cursor, err := store.ListCommentsByAuthor(context.Background(), "did:plc:alice", 2, "")
	if err != nil || len(page1) != 2 {
		t.Fatalf("page1 err=%v len=%d", err, len(page1))
	}
	if cursor == "" {
		t.Fatal("want non-empty cursor")
	}
	page2, cursor2, err := store.ListCommentsByAuthor(context.Background(), "did:plc:alice", 2, cursor)
	if err != nil || len(page2) != 1 {
		t.Fatalf("page2 err=%v len=%d", err, len(page2))
	}
	if cursor2 != "" {
		t.Fatalf("cursor2 = %q, want empty", cursor2)
	}
}

func TestPostStore_ListByAuthor_RespectsLimitAndPaginates(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	for i := 0; i < 5; i++ {
		seedPost(t, pool, "did:plc:alice",
			"rk"+string(rune('0'+i)),
			"p", time.Date(2026, 5, 1+i, 12, 0, 0, 0, time.UTC))
	}

	store := api.NewPostStore(pool)
	page1, cursor, err := store.ListByAuthor(context.Background(), "did:plc:alice", 2, "")
	if err != nil || len(page1) != 2 {
		t.Fatalf("page1 err=%v len=%d", err, len(page1))
	}
	if cursor == "" {
		t.Fatal("want non-empty cursor on partial page")
	}
	page2, cursor2, err := store.ListByAuthor(context.Background(), "did:plc:alice", 2, cursor)
	if err != nil || len(page2) != 2 {
		t.Fatalf("page2 err=%v len=%d", err, len(page2))
	}
	if cursor2 == "" {
		t.Fatal("want non-empty cursor after page2")
	}
	page3, cursor3, err := store.ListByAuthor(context.Background(), "did:plc:alice", 2, cursor2)
	if err != nil || len(page3) != 1 {
		t.Fatalf("page3 err=%v len=%d", err, len(page3))
	}
	if cursor3 != "" {
		t.Errorf("want empty cursor on final page, got %q", cursor3)
	}
}

func TestPostStore_ReadAuthor_HydratesFromBlueskyProfile(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedBskyProfile(t, pool, "did:plc:alice", "Alice", "bafyAvatar")

	store := api.NewPostStore(pool)
	got, err := store.ReadAuthor(context.Background(), "did:plc:alice")
	if err != nil {
		t.Fatalf("ReadAuthor: %v", err)
	}
	if got.DisplayName == nil || *got.DisplayName != "Alice" {
		t.Errorf("displayName = %v", got.DisplayName)
	}
	if got.AvatarCID == nil || *got.AvatarCID != "bafyAvatar" {
		t.Errorf("avatarCID = %v", got.AvatarCID)
	}
}

func TestPostStore_ReadAuthor_NoBlueskyMirror_ReturnsNils(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")

	store := api.NewPostStore(pool)
	got, err := store.ReadAuthor(context.Background(), "did:plc:alice")
	if err != nil {
		t.Fatalf("ReadAuthor: %v", err)
	}
	if got.DisplayName != nil || got.AvatarCID != nil || got.AvatarMime != nil {
		t.Errorf("expected nils, got %+v", got)
	}
}

func TestPostStore_ListByAuthor_InvalidCursor(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	store := api.NewPostStore(pool)
	_, _, err := store.ListByAuthor(context.Background(), "did:plc:alice", 50, "!!!not-base64!!!")
	if !errors.Is(err, envelope.ErrInvalidCursor) {
		t.Fatalf("want ErrInvalidCursor, got %v", err)
	}
}

func TestPostStore_ListByAuthor_EmptyForUnknownAuthor(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	store := api.NewPostStore(pool)
	rows, cursor, err := store.ListByAuthor(context.Background(), "did:plc:nobody", 50, "")
	if err != nil {
		t.Fatalf("want nil err for unknown author, got %v", err)
	}
	if len(rows) != 0 {
		t.Errorf("want 0 rows, got %d", len(rows))
	}
	if cursor != "" {
		t.Errorf("want empty cursor, got %q", cursor)
	}
}

func TestPostStore_ListByAuthor_TiedIndexedAt_TieBreakByURI(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	// Three posts with the same indexed_at; pagination must split cleanly.
	tied := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	seedPost(t, pool, "did:plc:alice", "rkA", "first", tied)
	seedPost(t, pool, "did:plc:alice", "rkB", "second", tied)
	seedPost(t, pool, "did:plc:alice", "rkC", "third", tied)

	store := api.NewPostStore(pool)
	page1, cursor, err := store.ListByAuthor(context.Background(), "did:plc:alice", 2, "")
	if err != nil {
		t.Fatalf("page1: %v", err)
	}
	if len(page1) != 2 {
		t.Fatalf("page1 len = %d", len(page1))
	}
	if cursor == "" {
		t.Fatal("want non-empty cursor after page1")
	}

	page2, cursor2, err := store.ListByAuthor(context.Background(), "did:plc:alice", 2, cursor)
	if err != nil {
		t.Fatalf("page2: %v", err)
	}
	if len(page2) != 1 {
		t.Fatalf("page2 len = %d", len(page2))
	}
	if cursor2 != "" {
		t.Errorf("want empty cursor on final page, got %q", cursor2)
	}

	// Together the pages should yield exactly the three rkeys, no dupes,
	// no skips.
	seen := map[string]int{}
	for _, r := range page1 {
		seen[r.Rkey]++
	}
	for _, r := range page2 {
		seen[r.Rkey]++
	}
	for _, rkey := range []string{"rkA", "rkB", "rkC"} {
		if seen[rkey] != 1 {
			t.Errorf("rkey %s seen %d times, want 1", rkey, seen[rkey])
		}
	}
}

func TestPostStore_ListByAuthor_CursorContinues_TiedIndexedAt(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	// Three posts, two share the same indexed_at — tie-break by uri DESC
	// must produce a stable, no-duplicate, no-skip ordering across pages.
	tied := time.Date(2026, 5, 2, 12, 0, 0, 0, time.UTC)
	earlier := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	seedPost(t, pool, "did:plc:alice", "rkA", "tied-A", tied) // uri ends "rkA"
	seedPost(t, pool, "did:plc:alice", "rkB", "tied-B", tied) // uri ends "rkB"
	seedPost(t, pool, "did:plc:alice", "rkC", "earlier", earlier)

	store := api.NewPostStore(pool)
	// Page size 1 forces the cursor to land between the two tied rows.
	page1, cursor1, err := store.ListByAuthor(context.Background(), "did:plc:alice", 1, "")
	if err != nil || len(page1) != 1 {
		t.Fatalf("page1 err=%v len=%d", err, len(page1))
	}
	// uri DESC means rkB sorts before rkA at the same indexed_at.
	if page1[0].Rkey != "rkB" {
		t.Fatalf("page1 rkey = %q, want rkB", page1[0].Rkey)
	}
	if cursor1 == "" {
		t.Fatal("want non-empty cursor after page1")
	}

	page2, cursor2, err := store.ListByAuthor(context.Background(), "did:plc:alice", 1, cursor1)
	if err != nil || len(page2) != 1 {
		t.Fatalf("page2 err=%v len=%d", err, len(page2))
	}
	if page2[0].Rkey != "rkA" {
		t.Errorf("page2 rkey = %q, want rkA (tied-uri-DESC continuation)", page2[0].Rkey)
	}
	if cursor2 == "" {
		t.Fatal("want non-empty cursor after page2")
	}

	page3, cursor3, err := store.ListByAuthor(context.Background(), "did:plc:alice", 1, cursor2)
	if err != nil || len(page3) != 1 {
		t.Fatalf("page3 err=%v len=%d", err, len(page3))
	}
	if page3[0].Rkey != "rkC" {
		t.Errorf("page3 rkey = %q, want rkC", page3[0].Rkey)
	}
	// cursor3 may be non-empty; we need to fetch once more to confirm exhaustion.
	page4, cursor4, err := store.ListByAuthor(context.Background(), "did:plc:alice", 1, cursor3)
	if err != nil {
		t.Fatalf("page4: %v", err)
	}
	if len(page4) != 0 {
		t.Errorf("page4 should be empty, got %d rows", len(page4))
	}
	if cursor4 != "" {
		t.Errorf("want empty cursor on exhausted page, got %q", cursor4)
	}
}

func TestPostStore_ResolveTargetAndFindActiveInteractions(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedMember(t, pool, "did:plc:bob")
	postURI := seedPost(t, pool, "did:plc:alice", "rk1", "hello", time.Now())
	likeURI := seedInteraction(t, pool, "like", "did:plc:bob", "like1", postURI, false)
	repostURI := seedInteraction(t, pool, "repost", "did:plc:bob", "repost1", postURI, false)
	deletedSubject := seedPost(t, pool, "did:plc:alice", "rk2", "deleted repost subject", time.Now())
	seedInteraction(t, pool, "repost", "did:plc:bob", "repost-deleted", deletedSubject, true)

	store := api.NewPostStore(pool)
	target, err := store.ResolvePostTarget(context.Background(), "did:plc:alice", "rk1")
	if err != nil {
		t.Fatalf("ResolvePostTarget: %v", err)
	}
	if target.URI != postURI || target.CID != "bafycid" {
		t.Fatalf("target = %+v", target)
	}

	like, err := store.FindActiveLike(context.Background(), "did:plc:bob", postURI)
	if err != nil {
		t.Fatalf("FindActiveLike: %v", err)
	}
	if like.URI != likeURI || like.SubjectURI != postURI || like.Rkey != "like1" {
		t.Fatalf("like = %+v", like)
	}
	repost, err := store.FindActiveRepost(context.Background(), "did:plc:bob", postURI)
	if err != nil {
		t.Fatalf("FindActiveRepost: %v", err)
	}
	if repost.URI != repostURI || repost.SubjectURI != postURI || repost.Rkey != "repost1" {
		t.Fatalf("repost = %+v", repost)
	}
	_, err = store.FindActiveRepost(context.Background(), "did:plc:bob", deletedSubject)
	if !errors.Is(err, api.ErrInteractionNotFound) {
		t.Fatalf("want ErrInteractionNotFound for deleted repost, got %v", err)
	}
}

func TestPostStore_ResolveShareTarget_ReturnsEligibilityAndFiltersHidden(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	project := seedPost(t, pool, "did:plc:alice", "project", "project", base.Add(time.Minute))
	seedProjectMaterialization(t, pool, project, "social.craftsky.feed.defs#knitting", "Project")
	reply := seedReplyPost(t, pool, "did:plc:alice", "reply", "reply", root, root, base.Add(2*time.Minute))
	hidden := seedPost(t, pool, "did:plc:alice", "hidden", "hidden", base.Add(3*time.Minute))
	seedModerationOutput(t, pool, "post", "did:plc:alice", hidden, "hide", base.Add(4*time.Minute))

	store := api.NewPostStore(pool)
	rootTarget, err := store.ResolveShareTarget(context.Background(), "did:plc:alice", "root")
	if err != nil {
		t.Fatalf("ResolveShareTarget root: %v", err)
	}
	if rootTarget.URI != root || rootTarget.IsReply || rootTarget.IsProject {
		t.Fatalf("root target = %+v", rootTarget)
	}
	projectTarget, err := store.ResolveShareTarget(context.Background(), "did:plc:alice", "project")
	if err != nil {
		t.Fatalf("ResolveShareTarget project: %v", err)
	}
	if projectTarget.URI != project || projectTarget.IsReply || !projectTarget.IsProject {
		t.Fatalf("project target = %+v", projectTarget)
	}
	replyTarget, err := store.ResolveShareTarget(context.Background(), "did:plc:alice", "reply")
	if err != nil {
		t.Fatalf("ResolveShareTarget reply: %v", err)
	}
	if replyTarget.URI != reply || !replyTarget.IsReply {
		t.Fatalf("reply target = %+v", replyTarget)
	}
	if _, err := store.ResolveShareTarget(context.Background(), "did:plc:alice", "hidden"); !errors.Is(err, api.ErrPostNotFound) {
		t.Fatalf("hidden target err = %v, want ErrPostNotFound", err)
	}
}

func TestPostStore_EngagementSummaries_ActiveOnlyAndViewerStates(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol", "did:plc:dave"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	post1 := seedPost(t, pool, "did:plc:alice", "p1", "one", base)
	post2 := seedPost(t, pool, "did:plc:alice", "p2", "two", base.Add(time.Hour))
	seedInteraction(t, pool, "like", "did:plc:bob", "like-p1", post1, false)
	seedInteraction(t, pool, "like", "did:plc:carol", "like-p1", post1, false)
	seedInteraction(t, pool, "like", "did:plc:dave", "like-p1-deleted", post1, true)
	seedInteraction(t, pool, "like", "did:plc:bob", "like-p2", post2, false)
	seedInteraction(t, pool, "repost", "did:plc:bob", "repost-p1", post1, false)
	seedInteraction(t, pool, "repost", "did:plc:bob", "repost-p2-deleted", post2, true)
	seedInteraction(t, pool, "repost", "did:plc:carol", "repost-p2", post2, false)
	seedQuotePost(t, pool, "did:plc:carol", "quote-p1-a", "quote p1 a", post1, "bafyp1", base.Add(90*time.Minute))
	seedQuotePost(t, pool, "did:plc:dave", "quote-p1-b", "quote p1 b", post1, "bafyp1", base.Add(95*time.Minute))
	hiddenQuote := seedQuotePost(t, pool, "did:plc:dave", "quote-p1-hidden", "hidden quote", post1, "bafyp1", base.Add(100*time.Minute))
	seedModerationOutput(t, pool, "post", "did:plc:dave", hiddenQuote, "hide", base.Add(101*time.Minute))
	reply1 := seedReplyPost(t, pool, "did:plc:bob", "reply1", "reply", post1, post1, base.Add(2*time.Hour))
	seedReplyPost(t, pool, "did:plc:carol", "reply2", "reply", post1, post1, base.Add(3*time.Hour))
	seedReplyPost(t, pool, "did:plc:dave", "grandchild", "nested", post1, reply1, base.Add(4*time.Hour))
	bobFolderID := "11111111-1111-1111-1111-111111111111"
	seedSavedPost(t, pool, "did:plc:bob", post1, &bobFolderID, base.Add(5*time.Hour))
	seedSavedPost(t, pool, "did:plc:alice", post2, nil, base.Add(6*time.Hour))

	// Timeline pages may contain both an authored post and a repost of the same
	// subject. Duplicate hydration inputs must not multiply engagement counts.
	queries := &countingQueryTracer{}
	store := api.NewPostStore(newCountedPool(t, pool, queries))
	summaries, err := store.EngagementSummaries(context.Background(), "did:plc:bob", []string{}, []string{post1, post2, post1})
	if err != nil {
		t.Fatalf("EngagementSummaries: %v", err)
	}
	// Engagement hydration is a fixed batch of queries, including both account
	// interaction kinds together. Keep the round-trip budget bounded as feeds grow.
	if got := queries.count(); got > 6 {
		t.Fatalf("EngagementSummaries used %d queries, want at most 6", got)
	}
	if got := summaries[post1]; got.LikeCount != 2 || got.RepostCount != 1 || got.QuoteCount != 2 || got.ReplyCount != 3 || !got.ViewerHasLiked || !got.ViewerHasReposted || !got.ViewerHasReplied || !got.ViewerHasSaved || got.ViewerSavedFolderID == nil || *got.ViewerSavedFolderID != bobFolderID {
		t.Fatalf("post1 summary = %+v", got)
	}
	if got := summaries[post2]; got.LikeCount != 1 || got.RepostCount != 1 || got.QuoteCount != 0 || got.ReplyCount != 0 || !got.ViewerHasLiked || got.ViewerHasReposted || got.ViewerHasReplied || got.ViewerHasSaved || got.ViewerSavedFolderID != nil {
		t.Fatalf("post2 summary = %+v", got)
	}

	aliceSummaries, err := store.EngagementSummaries(context.Background(), "did:plc:alice", []string{}, []string{post1, post2})
	if err != nil {
		t.Fatalf("Alice EngagementSummaries: %v", err)
	}
	if got := aliceSummaries[post1]; got.ViewerHasSaved || got.ViewerSavedFolderID != nil {
		t.Fatalf("Alice post1 summary = %+v, want unsaved", got)
	}
	if got := aliceSummaries[post2]; !got.ViewerHasSaved || got.ViewerSavedFolderID != nil {
		t.Fatalf("Alice post2 summary = %+v, want unfiled saved", got)
	}
}

func TestPostStore_EngagementSummaries_ViewerHasRepliedIsDirectChildOnly(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	comment := seedReplyPost(t, pool, "did:plc:carol", "comment", "comment", root, root, base.Add(time.Minute))
	reply := seedReplyPost(t, pool, "did:plc:alice", "reply", "reply", root, comment, base.Add(2*time.Minute))
	seedReplyPost(t, pool, "did:plc:bob", "nested", "nested", root, reply, base.Add(3*time.Minute))

	store := api.NewPostStore(pool)
	summaries, err := store.EngagementSummaries(context.Background(), "did:plc:bob", []string{}, []string{root, comment, reply})
	if err != nil {
		t.Fatalf("EngagementSummaries: %v", err)
	}
	if got := summaries[root]; got.ViewerHasReplied {
		t.Fatalf("root summary = %+v, want viewer reply false for nested-only participation", got)
	}
	if got := summaries[comment]; !got.ViewerHasReplied {
		t.Fatalf("comment summary = %+v, want direct viewer reply true", got)
	}
	if got := summaries[reply]; !got.ViewerHasReplied {
		t.Fatalf("reply summary = %+v, want direct viewer reply true", got)
	}
}

func TestPostStore_EngagementSummaries_QuoteOnlyViewerDoesNotSetReposted(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedMember(t, pool, "did:plc:bob")
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	subject := seedPost(t, pool, "did:plc:alice", "subject", "subject", base)
	seedQuotePost(t, pool, "did:plc:bob", "quote-subject", "quote commentary", subject, "bafysubject", base.Add(time.Minute))

	summaries, err := api.NewPostStore(pool).EngagementSummaries(context.Background(), "did:plc:bob", []string{}, []string{subject})
	if err != nil {
		t.Fatalf("EngagementSummaries: %v", err)
	}
	got := summaries[subject]
	if got.QuoteCount != 1 {
		t.Fatalf("QuoteCount = %d, want 1", got.QuoteCount)
	}
	if got.ViewerHasReposted {
		t.Fatalf("ViewerHasReposted = true for quote-only viewer")
	}
}

func TestPostStore_QuoteViewRows_ReturnsVisibleHiddenAndUnavailableStates(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:carol"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	visible := seedPost(t, pool, "did:plc:carol", "visible", "visible quote target", base)
	nestedTarget := seedPost(t, pool, "did:plc:carol", "nested-target", "nested target", base.Add(time.Minute))
	nestedQuote := seedQuotePost(t, pool, "did:plc:carol", "nested-quote", "quote of quote", nestedTarget, "bafynested", base.Add(2*time.Minute))
	hidden := seedPost(t, pool, "did:plc:carol", "hidden", "hidden target", base.Add(3*time.Minute))
	seedModerationOutput(t, pool, "post", "did:plc:carol", hidden, "hide", base.Add(4*time.Minute))
	missing := "at://did:plc:carol/social.craftsky.feed.post/missing"

	views, err := api.NewPostStore(pool).QuoteViewRows(context.Background(), []api.ResponseStrongRef{
		{URI: visible, CID: "bafycid"},
		{URI: nestedQuote, CID: "bafycid-nested-quote"},
		{URI: hidden, CID: "bafycid-hidden"},
		{URI: missing, CID: "bafymissing"},
	})
	if err != nil {
		t.Fatalf("QuoteViewRows: %v", err)
	}
	if got := views[visible]; got == nil || got.State != "visible" || got.Post == nil || got.Post.URI != visible {
		t.Fatalf("visible quote view = %+v", got)
	}
	if got := views[nestedQuote]; got == nil || got.State != "visible" || got.Post == nil || got.Post.QuoteURI == nil || *got.Post.QuoteURI != nestedTarget {
		t.Fatalf("nested quote view = %+v", got)
	}
	if got := views[hidden]; got == nil || got.State != "hidden" || got.Post != nil {
		t.Fatalf("hidden quote view = %+v", got)
	}
	if got := views[missing]; got == nil || got.State != "unavailable" || got.Post != nil {
		t.Fatalf("missing quote view = %+v", got)
	}
}

func TestPostStore_QuoteViewRows_ProjectsExternalWithoutChangingVisibility(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	ctx := context.Background()
	seedMember(t, pool, "did:plc:carol")
	base := time.Date(2026, 8, 25, 12, 0, 0, 0, time.UTC)
	visible := seedPost(t, pool, "did:plc:carol", "external-visible", "visible", base)
	hidden := seedPost(t, pool, "did:plc:carol", "external-hidden", "hidden", base.Add(time.Minute))
	externalRecord := `{"$type":"social.craftsky.feed.post","text":"external","embed":{"$type":"app.bsky.embed.external","external":{"uri":"https://quote.example/pattern","title":"Quote card","description":"Description","thumb":{"ref":{"$link":"bafyquote"},"mimeType":"image/webp","size":456}}}}`
	if _, err := pool.Exec(ctx, `UPDATE craftsky_posts SET record=$2::jsonb WHERE uri = ANY($1::text[])`, []string{visible, hidden}, externalRecord); err != nil {
		t.Fatalf("seed quote external records: %v", err)
	}
	seedModerationOutput(t, pool, "post", "did:plc:carol", hidden, "hide", base.Add(2*time.Minute))
	missing := "at://did:plc:carol/social.craftsky.feed.post/external-missing"

	views, err := api.NewPostStore(pool).QuoteViewRows(ctx, []api.ResponseStrongRef{
		{URI: visible, CID: "bafycid"},
		{URI: hidden, CID: "bafycid"},
		{URI: missing, CID: "bafymissing"},
	})
	if err != nil {
		t.Fatalf("QuoteViewRows: %v", err)
	}
	quote := api.BuildQuoteView(views[visible], "carol.example")
	if quote.Post == nil || quote.Post.External == nil || quote.Post.External.Thumb == nil || quote.Post.External.Thumb.CID != "bafyquote" {
		t.Fatalf("visible quote external = %#v", quote)
	}
	if got := views[hidden]; got == nil || got.State != "hidden" || got.Post != nil {
		t.Fatalf("hidden quote = %#v", got)
	}
	if got := views[missing]; got == nil || got.State != "unavailable" || got.Post != nil {
		t.Fatalf("unavailable quote = %#v", got)
	}
}

func TestPostStoreResolveSavedPostTargetRequiresEligibleReplyContext(t *testing.T) {
	pool := testdb.WithSchema(t, postStoreDDL)
	ctx := context.Background()
	for _, did := range []string{"did:plc:viewer", "did:plc:root", "did:plc:parent", "did:plc:target"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 7, 20, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:root", "root", "root", base)
	parent := seedReplyPost(t, pool, "did:plc:parent", "parent", "parent", root, root, base.Add(time.Minute))
	seedReplyPost(t, pool, "did:plc:target", "target", "target", root, parent, base.Add(2*time.Minute))

	store := api.NewPostStore(pool)
	uri, err := store.ResolveSavedPostTarget(ctx, "did:plc:viewer", "did:plc:target", "target")
	if err != nil || uri.String() != "at://did:plc:target/social.craftsky.feed.post/target" {
		t.Fatalf("eligible reply target = %s, err %v", uri, err)
	}
	if _, err := pool.Exec(ctx, `DELETE FROM craftsky_posts WHERE uri = $1`, parent); err != nil {
		t.Fatalf("remove required parent: %v", err)
	}
	if _, err := store.ResolveSavedPostTarget(ctx, "did:plc:viewer", "did:plc:target", "target"); !errors.Is(err, api.ErrPostNotFound) {
		t.Fatalf("missing-context target err = %v, want ErrPostNotFound", err)
	}
}

func TestPostStore_ListCommentBranchReplies_PaginatesBranchOldestFirst(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol", "did:plc:dave"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	comment := seedReplyPost(t, pool, "did:plc:bob", "comment", "comment", root, root, base.Add(time.Minute))
	reply1 := seedReplyPost(t, pool, "did:plc:bob", "reply1", "first", root, comment, base.Add(2*time.Minute))
	seedReplyPost(t, pool, "did:plc:carol", "reply2", "second", root, comment, base.Add(3*time.Minute))
	seedReplyPost(t, pool, "did:plc:dave", "reply3", "third", root, comment, base.Add(4*time.Minute))
	seedReplyPost(t, pool, "did:plc:bob", "grandchild", "nested", root, reply1, base.Add(5*time.Minute))
	otherComment := seedReplyPost(t, pool, "did:plc:bob", "other-comment", "other", root, root, base.Add(6*time.Minute))
	seedReplyPost(t, pool, "did:plc:carol", "other-reply", "other reply", root, otherComment, base.Add(7*time.Minute))

	store := api.NewPostStore(pool)
	page1, cursor, err := store.ListCommentBranchReplies(context.Background(), comment, root, 3, "")
	if err != nil {
		t.Fatalf("page1: %v", err)
	}
	if len(page1) != 3 || page1[0].Rkey != "reply1" || page1[1].Rkey != "reply2" || page1[2].Rkey != "reply3" {
		t.Fatalf("page1 = %v", replyRkeys(page1))
	}
	if cursor == "" {
		t.Fatal("want non-empty cursor")
	}
	if _, err := envelope.DecodeCursor(cursor); err != nil {
		t.Fatalf("cursor is not decodable by envelope helper: %v", err)
	}
	page2, cursor2, err := store.ListCommentBranchReplies(context.Background(), comment, root, 3, cursor)
	if err != nil {
		t.Fatalf("page2: %v", err)
	}
	if len(page2) != 1 || page2[0].Rkey != "grandchild" {
		t.Fatalf("page2 = %v", replyRkeys(page2))
	}
	if cursor2 != "" {
		t.Fatalf("want empty final cursor, got %q", cursor2)
	}
}

func TestPostStore_ListCommentBranchReplies_MutedAncestorDoesNotLeakAcrossPages(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{
		"did:plc:viewer",
		"did:plc:alice",
		"did:plc:bob",
		"did:plc:carol",
		"did:plc:dave",
	} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 7, 20, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root-muted-page", "root", base)
	comment := seedReplyPost(t, pool, "did:plc:alice", "comment-muted-page", "comment", root, root, base.Add(time.Minute))
	mutedParent := seedReplyPost(t, pool, "did:plc:bob", "muted-parent", "muted parent", root, comment, base.Add(2*time.Minute))
	seedReplyPost(t, pool, "did:plc:carol", "hidden-descendant", "must stay collapsed", root, mutedParent, base.Add(3*time.Minute))
	visibleSibling := seedReplyPost(t, pool, "did:plc:dave", "visible-sibling", "visible", root, comment, base.Add(4*time.Minute))
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO actor_mutes (owner_did, subject_did)
		VALUES ('did:plc:viewer', 'did:plc:bob')
	`); err != nil {
		t.Fatalf("seed viewer mute: %v", err)
	}

	store := api.NewPostStore(pool)
	ctx := middleware.WithDID(context.Background(), syntax.DID("did:plc:viewer"))
	page1, cursor, err := store.ListCommentBranchReplies(ctx, comment, root, 1, "")
	if err != nil {
		t.Fatalf("page 1: %v", err)
	}
	if got := replyRkeys(page1); len(got) != 1 || got[0] != "muted-parent" || cursor == "" {
		t.Fatalf("page 1 = %v cursor=%q, want muted placeholder source and cursor", got, cursor)
	}

	page2, _, err := store.ListCommentBranchReplies(ctx, comment, root, 1, cursor)
	if err != nil {
		t.Fatalf("page 2: %v", err)
	}
	if got := replyRkeys(page2); len(got) != 1 || got[0] != "visible-sibling" {
		t.Fatalf("page 2 = %v, want eligible sibling %s without muted descendant", got, visibleSibling)
	}
}

func TestPostStore_ListCommentBranchReplies_HidesThirdPartyBlockedParentChildEdge(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol", "did:plc:dave"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 7, 19, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:carol", "root", "root", base)
	comment := seedReplyPost(t, pool, "did:plc:bob", "comment", "comment", root, root, base.Add(time.Minute))
	blockedReply := seedReplyPost(t, pool, "did:plc:alice", "blocked-reply", "must stay hidden", root, comment, base.Add(2*time.Minute))
	seedReplyPost(t, pool, "did:plc:dave", "descendant", "must stay hidden too", root, blockedReply, base.Add(3*time.Minute))
	seedBlockAggregate(t, pool, "did:plc:alice", "did:plc:bob", base)

	store := api.NewPostStore(pool)
	ctx := middleware.WithDID(context.Background(), syntax.DID("did:plc:carol"))
	rows, cursor, err := store.ListCommentBranchReplies(ctx, comment, root, 10, "")
	if err != nil {
		t.Fatalf("ListCommentBranchReplies: %v", err)
	}
	if len(rows) != 0 {
		t.Fatalf("third-party blocked edge returned rows = %v", replyRkeys(rows))
	}
	if cursor != "" {
		t.Fatalf("cursor = %q, want empty", cursor)
	}
}

func TestPostStore_ListRootComments_HidesThirdPartyBlockedMentionEdge(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol", "did:plc:dave"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 7, 19, 13, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:dave", "root", "root", base)
	mention := seedReplyPost(t, pool, "did:plc:alice", "mention", "@bob", root, root, base.Add(time.Minute))
	seedPostMention(t, pool, mention, "did:plc:bob", base.Add(time.Minute))
	seedBlockAggregate(t, pool, "did:plc:alice", "did:plc:bob", base)

	store := api.NewPostStore(pool)
	rows, cursor, err := store.ListRootComments(context.Background(), root, "did:plc:carol", "oldest", 10, "")
	if err != nil {
		t.Fatalf("ListRootComments: %v", err)
	}
	if len(rows) != 0 {
		t.Fatalf("third-party blocked mention returned rows = %v", replyRkeys(rows))
	}
	if cursor != "" {
		t.Fatalf("cursor = %q, want empty", cursor)
	}
}

func TestPostStore_ListCommentBranchRepliesAround_IncludesFocusedReplyAfterFirstPage(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	comment := seedReplyPost(t, pool, "did:plc:bob", "comment", "comment", root, root, base.Add(time.Minute))
	var focused string
	for i := 0; i < 12; i++ {
		uri := seedReplyPost(t, pool, "did:plc:carol", "reply"+string(rune('a'+i)), "reply", root, comment, base.Add(time.Duration(i+2)*time.Minute))
		if i == 10 {
			focused = uri
		}
	}

	store := api.NewPostStore(pool)
	page, cursor, err := store.ListCommentBranchRepliesAround(context.Background(), comment, root, focused, 10)
	if err != nil {
		t.Fatalf("ListCommentBranchRepliesAround: %v", err)
	}
	if got := replyRkeys(page); len(got) != 10 || got[0] != "replyb" || got[9] != "replyk" {
		t.Fatalf("page = %v", got)
	}
	if !postRowsContainURI(page, focused) {
		t.Fatalf("focused reply missing from page = %v", replyRkeys(page))
	}
	if cursor == "" {
		t.Fatal("want cursor for predictable load-more after focused slice")
	}
	nextPage, nextCursor, err := store.ListCommentBranchReplies(context.Background(), comment, root, 10, cursor)
	if err != nil {
		t.Fatalf("next page: %v", err)
	}
	if got := replyRkeys(nextPage); len(got) != 1 || got[0] != "replyl" {
		t.Fatalf("next page = %v", got)
	}
	if nextCursor != "" {
		t.Fatalf("next cursor = %q, want empty", nextCursor)
	}
}

func TestPostStore_ListCommentBranchRepliesAround_FocusCollapsesToMutedAncestor(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{
		"did:plc:viewer",
		"did:plc:alice",
		"did:plc:bob",
		"did:plc:carol",
	} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 7, 20, 13, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root-muted-focus", "root", base)
	comment := seedReplyPost(t, pool, "did:plc:alice", "comment-muted-focus", "comment", root, root, base.Add(time.Minute))
	mutedParent := seedReplyPost(t, pool, "did:plc:bob", "muted-focus-parent", "muted parent", root, comment, base.Add(2*time.Minute))
	parent := mutedParent
	for i := 0; i < 12; i++ {
		parent = seedReplyPost(
			t,
			pool,
			"did:plc:carol",
			fmt.Sprintf("muted-focus-child-%02d", i),
			"must stay collapsed",
			root,
			parent,
			base.Add(time.Duration(i+3)*time.Minute),
		)
	}
	if _, err := pool.Exec(context.Background(), `
		INSERT INTO actor_mutes (owner_did, subject_did)
		VALUES ('did:plc:viewer', 'did:plc:bob')
	`); err != nil {
		t.Fatalf("seed viewer mute: %v", err)
	}

	store := api.NewPostStore(pool)
	ctx := middleware.WithDID(context.Background(), syntax.DID("did:plc:viewer"))
	page, cursor, err := store.ListCommentBranchRepliesAround(ctx, comment, root, parent, 10)
	if err != nil {
		t.Fatalf("ListCommentBranchRepliesAround: %v", err)
	}
	if got := replyRkeys(page); len(got) != 1 || got[0] != "muted-focus-parent" {
		t.Fatalf("focused page = %v, want only muted ancestor placeholder source", got)
	}
	if cursor != "" {
		t.Fatalf("cursor = %q, want no ordinary continuation into collapsed descendants", cursor)
	}
}

func TestPostStore_ListRootComments_PaginatesOpaqueCursorOldestFirst(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:bob", "did:plc:carol"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	for i := 0; i < 12; i++ {
		did := "did:plc:bob"
		if i%2 == 1 {
			did = "did:plc:carol"
		}
		seedReplyPost(t, pool, did, "comment"+string(rune('a'+i)), "comment", root, root, base.Add(time.Duration(i+1)*time.Minute))
	}
	firstComment := seedReplyPost(t, pool, "did:plc:bob", "nested", "nested", root, root, base.Add(20*time.Minute))
	seedReplyPost(t, pool, "did:plc:carol", "nested-child", "child", root, firstComment, base.Add(21*time.Minute))

	store := api.NewPostStore(pool)
	page1, cursor, err := store.ListRootComments(context.Background(), root, "did:plc:viewer", "oldest", 10, "")
	if err != nil {
		t.Fatalf("page1: %v", err)
	}
	if len(page1) != 10 {
		t.Fatalf("page1 len = %d, want 10", len(page1))
	}
	if page1[0].Rkey != "commenta" || page1[9].Rkey != "commentj" {
		t.Fatalf("page1 rkeys = %v", replyRkeys(page1))
	}
	if cursor == "" {
		t.Fatal("want non-empty cursor after page 1")
	}
	if _, err := envelope.DecodeCursor(cursor); err != nil {
		t.Fatalf("cursor is not opaque envelope cursor: %v", err)
	}
	page2, cursor2, err := store.ListRootComments(context.Background(), root, "did:plc:viewer", "oldest", 10, cursor)
	if err != nil {
		t.Fatalf("page2: %v", err)
	}
	if len(page2) != 3 || page2[0].Rkey != "commentk" || page2[1].Rkey != "commentl" || page2[2].Rkey != "nested" {
		t.Fatalf("page2 rkeys = %v", replyRkeys(page2))
	}
	if cursor2 != "" {
		t.Fatalf("want final cursor empty, got %q", cursor2)
	}
}

func TestPostStore_ListRootComments_FiltersModeratedRowsBeforeLimit(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedMember(t, pool, "did:plc:bob")
	store := api.NewPostStore(pool)
	now := time.Date(2026, 5, 30, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:bob", "root", "root", now)
	hidden := seedReplyPost(t, pool, "did:plc:alice", "hidden-root-comment", "hidden", root, root, now.Add(time.Minute))
	visible1 := seedReplyPost(t, pool, "did:plc:alice", "visible-root-comment-1", "visible 1", root, root, now.Add(2*time.Minute))
	visible2 := seedReplyPost(t, pool, "did:plc:alice", "visible-root-comment-2", "visible 2", root, root, now.Add(3*time.Minute))
	seedModerationOutput(t, pool, "post", "did:plc:alice", hidden, "hide", now.Add(4*time.Minute))

	rows, cursor, err := store.ListRootComments(context.Background(), root, "did:plc:viewer", "oldest", 2, "")
	if err != nil {
		t.Fatalf("ListRootComments: %v", err)
	}
	assertPostRowURIs(t, rows, []string{visible1, visible2})
	if cursor == "" {
		t.Fatal("cursor is empty, want deterministic full page after filtering")
	}
}

func TestPostStore_ListCommentBranchReplies_FiltersModeratedRowsBeforeLimit(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	seedMember(t, pool, "did:plc:alice")
	seedMember(t, pool, "did:plc:bob")
	store := api.NewPostStore(pool)
	now := time.Date(2026, 5, 30, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:bob", "root", "root", now)
	comment := seedReplyPost(t, pool, "did:plc:alice", "comment", "comment", root, root, now.Add(time.Minute))
	hidden := seedReplyPost(t, pool, "did:plc:alice", "hidden-branch", "hidden", root, comment, now.Add(2*time.Minute))
	visible1 := seedReplyPost(t, pool, "did:plc:alice", "visible-branch-1", "visible 1", root, comment, now.Add(3*time.Minute))
	visible2 := seedReplyPost(t, pool, "did:plc:alice", "visible-branch-2", "visible 2", root, comment, now.Add(4*time.Minute))
	seedModerationOutput(t, pool, "post", "did:plc:alice", hidden, "hide", now.Add(5*time.Minute))

	rows, cursor, err := store.ListCommentBranchReplies(context.Background(), comment, root, 2, "")
	if err != nil {
		t.Fatalf("ListCommentBranchReplies: %v", err)
	}
	assertPostRowURIs(t, rows, []string{visible1, visible2})
	if cursor == "" {
		t.Fatal("cursor is empty, want deterministic full page after filtering")
	}
}

func TestPostStore_ListRootComments_GroupsViewerAndSortsWithinGroups(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	for _, did := range []string{"did:plc:alice", "did:plc:viewer", "did:plc:bob"} {
		seedMember(t, pool, did)
	}
	base := time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC)
	root := seedPost(t, pool, "did:plc:alice", "root", "root", base)
	seedReplyPost(t, pool, "did:plc:bob", "other-early", "other early", root, root, base.Add(1*time.Minute))
	seedReplyPost(t, pool, "did:plc:viewer", "viewer-mid", "viewer mid", root, root, base.Add(2*time.Minute))
	seedReplyPost(t, pool, "did:plc:bob", "other-late", "other late", root, root, base.Add(3*time.Minute))
	seedReplyPost(t, pool, "did:plc:viewer", "viewer-late", "viewer late", root, root, base.Add(4*time.Minute))

	store := api.NewPostStore(pool)
	for _, tc := range []struct {
		name string
		sort string
		want []string
	}{
		{name: "oldest", sort: "oldest", want: []string{"viewer-mid", "viewer-late", "other-early", "other-late"}},
		{name: "follows", sort: "follows", want: []string{"viewer-mid", "viewer-late", "other-early", "other-late"}},
		{name: "newest", sort: "newest", want: []string{"viewer-late", "viewer-mid", "other-late", "other-early"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rows, cursor, err := store.ListRootComments(context.Background(), root, "did:plc:viewer", tc.sort, 10, "")
			if err != nil {
				t.Fatalf("ListRootComments: %v", err)
			}
			if cursor != "" {
				t.Fatalf("cursor = %q, want empty final cursor", cursor)
			}
			if got := replyRkeys(rows); !equalStrings(got, tc.want) {
				t.Fatalf("rkeys = %v, want %v", got, tc.want)
			}
		})
	}
}

func TestPostStore_ListCommentBranchReplies_RejectsIncompleteCursor(t *testing.T) {
	t.Parallel()
	pool := testdb.WithSchema(t, postStoreDDL)
	store := api.NewPostStore(pool)
	cursor, err := envelope.EncodeCursor(map[string]any{
		"createdAt": time.Date(2026, 5, 1, 12, 0, 0, 0, time.UTC).Format(time.RFC3339Nano),
	})
	if err != nil {
		t.Fatalf("encode cursor: %v", err)
	}
	_, _, err = store.ListCommentBranchReplies(context.Background(), "at://did:plc:alice/social.craftsky.feed.post/comment", "at://did:plc:alice/social.craftsky.feed.post/root", 2, cursor)
	if !errors.Is(err, envelope.ErrInvalidCursor) {
		t.Fatalf("want ErrInvalidCursor, got %v", err)
	}
}

func replyRkeys(rows []*api.PostRow) []string {
	out := make([]string, 0, len(rows))
	for _, row := range rows {
		out = append(out, row.Rkey)
	}
	return out
}

func postRowsContainURI(rows []*api.PostRow, uri string) bool {
	for _, row := range rows {
		if row.URI == uri {
			return true
		}
	}
	return false
}

func equalStrings(left, right []string) bool {
	if len(left) != len(right) {
		return false
	}
	for i := range left {
		if left[i] != right[i] {
			return false
		}
	}
	return true
}
