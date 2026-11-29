package api_test

import (
	"context"
	"errors"
	"slices"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/testdb"
)

const savedPostStorePreStateDDL = `
CREATE TABLE craftsky_profiles (
    did         TEXT NOT NULL PRIMARY KEY,
    record_cid  TEXT NOT NULL
);
CREATE TABLE craftsky_posts (
    uri         TEXT NOT NULL PRIMARY KEY,
    did         TEXT NOT NULL,
    rkey        TEXT NOT NULL,
    cid         TEXT NOT NULL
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
CREATE FUNCTION seed_active_saved_post_owner() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
	INSERT INTO owner_lifecycles(owner_did,state,generation)
	VALUES(NEW.did,'active',1)
	ON CONFLICT (owner_did) DO NOTHING;
	RETURN NEW;
END
$$;
CREATE TRIGGER seed_active_saved_post_owner
AFTER INSERT ON craftsky_profiles
FOR EACH ROW EXECUTE FUNCTION seed_active_saved_post_owner();
`

const savedPostContextDDL = `
CREATE TABLE craftsky_profiles (
    did TEXT NOT NULL PRIMARY KEY,
    record_cid TEXT NOT NULL
);
CREATE TABLE craftsky_posts (
    uri TEXT NOT NULL PRIMARY KEY,
    did TEXT NOT NULL,
    rkey TEXT NOT NULL,
    cid TEXT NOT NULL,
    reply_root_uri TEXT,
    reply_parent_uri TEXT
);
CREATE TABLE actor_mutes (
    owner_did TEXT NOT NULL,
    subject_did TEXT NOT NULL,
    PRIMARY KEY (owner_did, subject_did)
);
CREATE TABLE pds_set_aggregates (
	kind TEXT NOT NULL,
	actor_did TEXT NOT NULL,
	scope_key TEXT NOT NULL,
	subject_did TEXT NOT NULL,
	representative_source_uri TEXT NOT NULL,
	activated_at TIMESTAMPTZ NOT NULL,
	PRIMARY KEY (kind, actor_did, scope_key)
);
CREATE TABLE craftsky_post_mentions (
    post_uri TEXT NOT NULL REFERENCES craftsky_posts(uri) ON DELETE CASCADE,
    mentioned_did TEXT NOT NULL,
    PRIMARY KEY (post_uri, mentioned_did)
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
CREATE FUNCTION seed_active_saved_post_context_owner() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
	INSERT INTO owner_lifecycles(owner_did,state,generation)
	VALUES(NEW.did,'active',1)
	ON CONFLICT (owner_did) DO NOTHING;
	RETURN NEW;
END
$$;
CREATE TRIGGER seed_active_saved_post_context_owner
AFTER INSERT ON craftsky_profiles
FOR EACH ROW EXECUTE FUNCTION seed_active_saved_post_context_owner();
CREATE TABLE moderation_outputs (
    id UUID NOT NULL PRIMARY KEY,
    source_did TEXT NOT NULL,
    subject_type TEXT NOT NULL,
    subject_did TEXT NOT NULL,
    subject_uri TEXT,
    value TEXT NOT NULL,
    action TEXT NOT NULL,
    expires_at TIMESTAMPTZ,
    indexed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
`

func TestSavedPostStorePersistsTriStateOwnerScopedSave(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatalf("read migration: %v", err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatalf("apply migration: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid)
		VALUES ('did:plc:alice', 'alice-cid'), ('did:plc:bob', 'bob-cid');
		INSERT INTO craftsky_posts (uri, did, rkey, cid)
		VALUES ('at://did:plc:bob/social.craftsky.feed.post/one', 'did:plc:bob', 'one', 'post-cid');
		INSERT INTO saved_post_folders (id, owner_did, name, created_at, updated_at)
		VALUES
			('00000000-0000-4000-8000-000000000001', 'did:plc:alice', 'A', '2026-07-20T09:00:00Z', '2026-07-20T09:00:00Z'),
			('00000000-0000-4000-8000-000000000002', 'did:plc:alice', 'B', '2026-07-20T09:00:00Z', '2026-07-20T09:00:00Z'),
			('00000000-0000-4000-8000-000000000003', 'did:plc:bob', 'Bob', '2026-07-20T09:00:00Z', '2026-07-20T09:00:00Z');
	`); err != nil {
		t.Fatalf("insert fixtures: %v", err)
	}

	alice := syntax.DID("did:plc:alice")
	bob := syntax.DID("did:plc:bob")
	postURI := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/one")
	folderA := "00000000-0000-4000-8000-000000000001"
	folderB := "00000000-0000-4000-8000-000000000002"
	bobFolder := "00000000-0000-4000-8000-000000000003"
	now := time.Date(2026, 7, 20, 10, 0, 0, 0, time.UTC)
	store := api.NewSavedPostStore(pool, api.SavedPostStoreOptions{Now: func() time.Time { return now }})

	created, err := store.Save(ctx, alice, postURI, api.FolderAssignment{})
	if err != nil {
		t.Fatalf("create unfiled save: %v", err)
	}
	if !created.Created || created.Changed || !created.State.SavedAt.Equal(now) || created.State.FolderID != nil {
		t.Fatalf("created result = %+v", created)
	}

	repeated, err := store.Save(ctx, alice, postURI, api.FolderAssignment{})
	if err != nil {
		t.Fatalf("repeat omitted save: %v", err)
	}
	if repeated.Created || repeated.Changed || !repeated.State.SavedAt.Equal(now) || repeated.State.FolderID != nil {
		t.Fatalf("repeated result = %+v", repeated)
	}

	movedA, err := store.Save(ctx, alice, postURI, api.FolderAssignment{Present: true, ID: &folderA})
	if err != nil {
		t.Fatalf("move to folder A: %v", err)
	}
	if movedA.Created || !movedA.Changed || !movedA.State.SavedAt.Equal(now) || movedA.State.FolderID == nil || *movedA.State.FolderID != folderA {
		t.Fatalf("move A result = %+v", movedA)
	}

	omitted, err := store.Save(ctx, alice, postURI, api.FolderAssignment{})
	if err != nil {
		t.Fatalf("repeat foldered save with omission: %v", err)
	}
	if omitted.Changed || omitted.State.FolderID == nil || *omitted.State.FolderID != folderA {
		t.Fatalf("omitted result = %+v", omitted)
	}

	movedB, err := store.Save(ctx, alice, postURI, api.FolderAssignment{Present: true, ID: &folderB})
	if err != nil {
		t.Fatalf("move to folder B: %v", err)
	}
	if !movedB.Changed || movedB.State.FolderID == nil || *movedB.State.FolderID != folderB || !movedB.State.SavedAt.Equal(now) {
		t.Fatalf("move B result = %+v", movedB)
	}

	for name, invalidFolder := range map[string]string{
		"missing":   "00000000-0000-4000-8000-000000000099",
		"foreign":   bobFolder,
		"malformed": "not-storage-shaped",
	} {
		t.Run(name+" folder", func(t *testing.T) {
			_, err := store.Save(ctx, alice, postURI, api.FolderAssignment{Present: true, ID: &invalidFolder})
			if !errors.Is(err, api.ErrSavedPostFolderNotFound) {
				t.Fatalf("Save error = %v, want folder not found", err)
			}
			state, err := store.ReadState(ctx, alice, postURI)
			if err != nil {
				t.Fatalf("read unchanged state: %v", err)
			}
			if state.FolderID == nil || *state.FolderID != folderB || !state.SavedAt.Equal(now) {
				t.Fatalf("invalid assignment changed state: %+v", state)
			}
		})
	}

	unfiled, err := store.Save(ctx, alice, postURI, api.FolderAssignment{Present: true})
	if err != nil {
		t.Fatalf("explicitly unfile: %v", err)
	}
	if !unfiled.Changed || unfiled.State.FolderID != nil || !unfiled.State.SavedAt.Equal(now) {
		t.Fatalf("unfile result = %+v", unfiled)
	}

	bobResult, err := store.Save(ctx, bob, postURI, api.FolderAssignment{Present: true, ID: &bobFolder})
	if err != nil {
		t.Fatalf("Bob save same post: %v", err)
	}
	if !bobResult.Created || bobResult.State.FolderID == nil || *bobResult.State.FolderID != bobFolder {
		t.Fatalf("Bob result = %+v", bobResult)
	}
	var saveCount int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM saved_posts WHERE post_uri = $1`, postURI).Scan(&saveCount); err != nil {
		t.Fatalf("count owner saves: %v", err)
	}
	if saveCount != 2 {
		t.Fatalf("save count = %d, want 2 owner-isolated rows", saveCount)
	}

	if err := store.Unsave(ctx, alice, postURI); err != nil {
		t.Fatalf("unsave: %v", err)
	}
	if err := store.Unsave(ctx, alice, postURI); err != nil {
		t.Fatalf("repeat unsave: %v", err)
	}
	if _, err := store.ReadState(ctx, alice, postURI); !errors.Is(err, api.ErrSavedPostNotFound) {
		t.Fatalf("read after unsave = %v, want saved post not found", err)
	}

	now = now.Add(time.Hour)
	resaved, err := store.Save(ctx, alice, postURI, api.FolderAssignment{})
	if err != nil {
		t.Fatalf("resave: %v", err)
	}
	if !resaved.Created || !resaved.State.SavedAt.Equal(now) || !resaved.State.SavedAt.After(created.State.SavedAt) {
		t.Fatalf("resaved result = %+v, original = %+v", resaved, created)
	}
}

func TestSavedPostStoreRejectsStaleOwnerGeneration(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := context.Background()
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatal(err)
	}
	owner := syntax.DID("did:plc:alice")
	postURI := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/one")
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,'alice'),('did:plc:bob','bob')`, owner); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_posts(uri,did,rkey,cid) VALUES($1,'did:plc:bob','one','post')`, postURI); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE owner_lifecycles SET generation=2 WHERE owner_did=$1`, owner); err != nil {
		t.Fatal(err)
	}

	_, err = api.NewSavedPostStore(pool).Save(
		ownerlifecycle.WithExpectedGeneration(ctx, 1),
		owner,
		postURI,
		api.FolderAssignment{},
	)
	if !errors.Is(err, ownerlifecycle.ErrGenerationChanged) {
		t.Fatalf("Save error = %v, want ErrGenerationChanged", err)
	}
	var count int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM saved_posts WHERE owner_did=$1`, owner).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 0 {
		t.Fatalf("saved rows = %d, want 0", count)
	}
}

func TestSavedPostStoreRejectsTerminalPostOwner(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := context.Background()
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatal(err)
	}
	owner := syntax.DID("did:plc:alice")
	target := syntax.DID("did:plc:bob")
	postURI := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/one")
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,'alice'),($2,'bob')`, owner, target); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_posts(uri,did,rkey,cid) VALUES($1,$2,'one','post')`, postURI, target); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE owner_lifecycles SET state='terminal',generation=2,terminal_at=now() WHERE owner_did=$1`, target); err != nil {
		t.Fatal(err)
	}

	_, err = api.NewSavedPostStore(pool).Save(
		ownerlifecycle.WithExpectedGeneration(ctx, 1),
		owner,
		postURI,
		api.FolderAssignment{},
	)
	if !errors.Is(err, ownerlifecycle.ErrTerminalOwner) {
		t.Fatalf("Save error = %v, want ErrTerminalOwner", err)
	}
	var count int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM saved_posts WHERE owner_did=$1`, owner).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 0 {
		t.Fatalf("saved rows = %d, want 0", count)
	}
}

func TestSavedPostStoreDestructiveMutationsRejectStaleOwnerGeneration(t *testing.T) {
	for _, test := range []struct {
		name   string
		mutate func(context.Context, *api.SavedPostStore, syntax.DID, syntax.ATURI, string) error
	}{
		{
			name: "unsave",
			mutate: func(ctx context.Context, store *api.SavedPostStore, owner syntax.DID, postURI syntax.ATURI, _ string) error {
				return store.Unsave(ctx, owner, postURI)
			},
		},
		{
			name: "delete folder",
			mutate: func(ctx context.Context, store *api.SavedPostStore, owner syntax.DID, _ syntax.ATURI, folderID string) error {
				return store.DeleteFolder(ctx, owner, folderID, api.SavedPostFolderPreserveSaves)
			},
		},
	} {
		t.Run(test.name, func(t *testing.T) {
			pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
			ctx := context.Background()
			up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
			if err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(ctx, string(up)); err != nil {
				t.Fatal(err)
			}
			owner := syntax.DID("did:plc:alice")
			postURI := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/one")
			folderID := "00000000-0000-4000-8000-000000000001"
			if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,'alice'),('did:plc:bob','bob')`, owner); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(ctx, `INSERT INTO craftsky_posts(uri,did,rkey,cid) VALUES($1,'did:plc:bob','one','post')`, postURI); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(ctx, `
				INSERT INTO saved_post_folders(id,owner_did,name,created_at,updated_at)
				VALUES($1,$2,'Folder',now(),now())
			`, folderID, owner); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(ctx, `
				INSERT INTO saved_posts(owner_did,post_uri,folder_id,saved_at)
				VALUES($1,$2,$3,now())
			`, owner, postURI, folderID); err != nil {
				t.Fatal(err)
			}
			if _, err := pool.Exec(ctx, `UPDATE owner_lifecycles SET generation=2 WHERE owner_did=$1`, owner); err != nil {
				t.Fatal(err)
			}

			err = test.mutate(
				ownerlifecycle.WithExpectedGeneration(ctx, 1),
				api.NewSavedPostStore(pool),
				owner,
				postURI,
				folderID,
			)
			if !errors.Is(err, ownerlifecycle.ErrGenerationChanged) {
				t.Fatalf("mutation error = %v, want ErrGenerationChanged", err)
			}
			var saves, folders int
			if err := pool.QueryRow(ctx, `SELECT count(*) FROM saved_posts WHERE owner_did=$1`, owner).Scan(&saves); err != nil {
				t.Fatal(err)
			}
			if err := pool.QueryRow(ctx, `SELECT count(*) FROM saved_post_folders WHERE owner_did=$1`, owner).Scan(&folders); err != nil {
				t.Fatal(err)
			}
			if saves != 1 || folders != 1 {
				t.Fatalf("rows after rejected mutation = saves %d folders %d, want 1/1", saves, folders)
			}
		})
	}
}

func TestSavedPostStoreCreatesRenamesAndListsDuplicateFolders(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatalf("read migration: %v", err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatalf("apply migration: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid)
		VALUES ('did:plc:alice', 'alice-cid'), ('did:plc:bob', 'bob-cid');
		INSERT INTO craftsky_posts (uri, did, rkey, cid)
		VALUES ('at://did:plc:bob/social.craftsky.feed.post/one', 'did:plc:bob', 'one', 'post-cid');
	`); err != nil {
		t.Fatalf("insert fixtures: %v", err)
	}

	alice := syntax.DID("did:plc:alice")
	bob := syntax.DID("did:plc:bob")
	now := time.Date(2026, 7, 20, 10, 0, 0, 0, time.UTC)
	store := api.NewSavedPostStore(pool, api.SavedPostStoreOptions{Now: func() time.Time { return now }})

	ideasOne, err := store.CreateFolder(ctx, alice, "Ideas")
	if err != nil {
		t.Fatalf("create Ideas: %v", err)
	}
	ideasTwo, err := store.CreateFolder(ctx, alice, "Ideas")
	if err != nil {
		t.Fatalf("create duplicate Ideas: %v", err)
	}
	upper, err := store.CreateFolder(ctx, alice, "IDEAS")
	if err != nil {
		t.Fatalf("create IDEAS: %v", err)
	}
	bobFolder, err := store.CreateFolder(ctx, bob, "Ideas")
	if err != nil {
		t.Fatalf("create Bob folder: %v", err)
	}
	if ideasOne.ID == "" || ideasTwo.ID == "" || upper.ID == "" || ideasOne.ID == ideasTwo.ID || ideasOne.ID == upper.ID || ideasTwo.ID == upper.ID {
		t.Fatalf("folder IDs are not distinct opaque values: %q %q %q", ideasOne.ID, ideasTwo.ID, upper.ID)
	}
	for _, folder := range []api.SavedPostFolder{ideasOne, ideasTwo, upper, bobFolder} {
		if !folder.CreatedAt.Equal(now) || !folder.UpdatedAt.Equal(now) {
			t.Fatalf("folder timestamps = %+v, want %s", folder, now)
		}
	}

	pageOne, cursor, err := store.ListFolders(ctx, alice, 2, "")
	if err != nil {
		t.Fatalf("list first page: %v", err)
	}
	if len(pageOne) != 2 || cursor == "" {
		t.Fatalf("first page len/cursor = %d/%q", len(pageOne), cursor)
	}
	pageTwo, terminalCursor, err := store.ListFolders(ctx, alice, 2, cursor)
	if err != nil {
		t.Fatalf("list second page: %v", err)
	}
	if len(pageTwo) != 1 || terminalCursor != "" {
		t.Fatalf("second page len/cursor = %d/%q", len(pageTwo), terminalCursor)
	}
	listed := append(append([]api.SavedPostFolder{}, pageOne...), pageTwo...)
	if slices.ContainsFunc(listed, func(folder api.SavedPostFolder) bool { return folder.ID == bobFolder.ID }) {
		t.Fatalf("Alice list exposed Bob folder: %+v", listed)
	}
	if !slices.IsSortedFunc(listed, func(a, b api.SavedPostFolder) int {
		if byName := strings.Compare(strings.ToLower(a.Name), strings.ToLower(b.Name)); byName != 0 {
			return byName
		}
		return strings.Compare(a.ID, b.ID)
	}) {
		t.Fatalf("folders not in lower(name)/ID order: %+v", listed)
	}

	now = now.Add(time.Hour)
	renamed, err := store.RenameFolder(ctx, alice, ideasOne.ID, "IDEAS")
	if err != nil {
		t.Fatalf("rename to duplicate name: %v", err)
	}
	if renamed.ID != ideasOne.ID || renamed.Name != "IDEAS" || !renamed.CreatedAt.Equal(ideasOne.CreatedAt) || !renamed.UpdatedAt.Equal(now) {
		t.Fatalf("renamed folder = %+v, original = %+v", renamed, ideasOne)
	}

	for name, id := range map[string]string{
		"missing":   "00000000-0000-4000-8000-000000000099",
		"foreign":   bobFolder.ID,
		"malformed": "not-storage-shaped",
	} {
		t.Run(name+" rename", func(t *testing.T) {
			_, err := store.RenameFolder(ctx, alice, id, "Still valid")
			if !errors.Is(err, api.ErrSavedPostFolderNotFound) {
				t.Fatalf("RenameFolder error = %v, want folder not found", err)
			}
		})
	}

	postURI := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/one")
	if _, err := store.Save(ctx, alice, postURI, api.FolderAssignment{Present: true, ID: &renamed.ID}); err != nil {
		t.Fatalf("save into renamed folder: %v", err)
	}
	page, _, err := store.ListFolders(ctx, alice, 100, "")
	if err != nil {
		t.Fatalf("list after save: %v", err)
	}
	for _, folder := range page {
		if folder.ID == renamed.ID && !folder.UpdatedAt.Equal(renamed.UpdatedAt) {
			t.Fatalf("save changed folder updatedAt: got %s want %s", folder.UpdatedAt, renamed.UpdatedAt)
		}
	}
}

func TestSavedPostStoreListsMoreThanOneHundredDuplicateFoldersExactlyOnce(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatalf("read migration: %v", err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatalf("apply migration: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid)
		VALUES ('did:plc:alice', 'alice-cid'), ('did:plc:bob', 'bob-cid')
	`); err != nil {
		t.Fatalf("insert profiles: %v", err)
	}

	store := api.NewSavedPostStore(pool, api.SavedPostStoreOptions{Now: func() time.Time {
		return time.Date(2026, 7, 20, 10, 0, 0, 0, time.UTC)
	}})
	alice := syntax.DID("did:plc:alice")
	bob := syntax.DID("did:plc:bob")
	want := make([]api.SavedPostFolder, 0, 103)
	for i := 0; i < 103; i++ {
		name := []string{"Ideas", "IDEAS", "ideas", "Projects", "projects"}[i%5]
		folder, err := store.CreateFolder(ctx, alice, name)
		if err != nil {
			t.Fatalf("create Alice folder %d: %v", i, err)
		}
		want = append(want, folder)
	}
	if _, err := store.CreateFolder(ctx, bob, "Ideas"); err != nil {
		t.Fatalf("create Bob folder: %v", err)
	}
	slices.SortFunc(want, func(a, b api.SavedPostFolder) int {
		if byName := strings.Compare(strings.ToLower(a.Name), strings.ToLower(b.Name)); byName != 0 {
			return byName
		}
		return strings.Compare(a.ID, b.ID)
	})

	got := make([]api.SavedPostFolder, 0, len(want))
	cursor := ""
	for {
		page, next, err := store.ListFolders(ctx, alice, 17, cursor)
		if err != nil {
			t.Fatalf("list dense folders after %q: %v", cursor, err)
		}
		got = append(got, page...)
		if next == "" {
			break
		}
		if next == cursor {
			t.Fatalf("dense folder cursor did not advance: %q", next)
		}
		cursor = next
	}
	if len(got) != len(want) {
		t.Fatalf("listed %d dense folders, want %d", len(got), len(want))
	}
	seen := make(map[string]struct{}, len(got))
	for i := range want {
		if got[i].ID != want[i].ID || got[i].Name != want[i].Name {
			t.Fatalf("folder[%d] = %+v, want %+v", i, got[i], want[i])
		}
		if _, duplicate := seen[got[i].ID]; duplicate {
			t.Fatalf("folder %q appeared more than once", got[i].ID)
		}
		seen[got[i].ID] = struct{}{}
	}
}

func TestSavedPostStoreFolderCursorUsesDatabaseCaseMapping(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(t.Context(), 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `
		ALTER TABLE saved_post_folders ALTER COLUMN name TYPE text COLLATE "C";
		INSERT INTO craftsky_profiles (did, record_cid) VALUES ('did:plc:alice', 'alice-cid');
	`); err != nil {
		t.Fatal(err)
	}
	store := api.NewSavedPostStore(pool)
	owner := syntax.DID("did:plc:alice")
	for _, name := range []string{"Ä", "Ö", "Z"} {
		if _, err := store.CreateFolder(ctx, owner, name); err != nil {
			t.Fatal(err)
		}
	}
	var cursor string
	for _, want := range []string{"Z", "Ä", "Ö"} {
		folders, next, err := store.ListFolders(ctx, owner, 1, cursor)
		if err != nil || len(folders) != 1 || folders[0].Name != want {
			t.Fatalf("page = %v, %v; want one folder named %q", folders, err, want)
		}
		cursor = next
	}
	if cursor != "" {
		t.Fatal("last page returned a cursor")
	}
}

func TestSavedPostStoreDeleteFolderUnfilesSavesIdempotently(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatalf("read migration: %v", err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatalf("apply migration: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid)
		VALUES ('did:plc:alice', 'alice-cid'), ('did:plc:bob', 'bob-cid');
		INSERT INTO craftsky_posts (uri, did, rkey, cid)
		VALUES
			('at://did:plc:bob/social.craftsky.feed.post/one', 'did:plc:bob', 'one', 'post-one'),
			('at://did:plc:bob/social.craftsky.feed.post/two', 'did:plc:bob', 'two', 'post-two'),
			('at://did:plc:bob/social.craftsky.feed.post/three', 'did:plc:bob', 'three', 'post-three');
	`); err != nil {
		t.Fatalf("insert fixtures: %v", err)
	}

	now := time.Date(2026, 7, 20, 10, 0, 0, 0, time.UTC)
	store := api.NewSavedPostStore(pool, api.SavedPostStoreOptions{Now: func() time.Time { return now }})
	alice := syntax.DID("did:plc:alice")
	bob := syntax.DID("did:plc:bob")
	aliceFolder, err := store.CreateFolder(ctx, alice, "Alice")
	if err != nil {
		t.Fatalf("create Alice folder: %v", err)
	}
	bobFolder, err := store.CreateFolder(ctx, bob, "Bob")
	if err != nil {
		t.Fatalf("create Bob folder: %v", err)
	}
	postOne := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/one")
	postTwo := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/two")
	postThree := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/three")
	first, err := store.Save(ctx, alice, postOne, api.FolderAssignment{Present: true, ID: &aliceFolder.ID})
	if err != nil {
		t.Fatalf("save first Alice post: %v", err)
	}
	now = now.Add(time.Minute)
	second, err := store.Save(ctx, alice, postTwo, api.FolderAssignment{Present: true, ID: &aliceFolder.ID})
	if err != nil {
		t.Fatalf("save second Alice post: %v", err)
	}
	if _, err := store.Save(ctx, bob, postThree, api.FolderAssignment{Present: true, ID: &bobFolder.ID}); err != nil {
		t.Fatalf("save Bob post: %v", err)
	}

	if err := store.DeleteFolder(ctx, alice, aliceFolder.ID, api.SavedPostFolderPreserveSaves); err != nil {
		t.Fatalf("delete non-empty Alice folder: %v", err)
	}
	for postURI, wantSavedAt := range map[syntax.ATURI]time.Time{postOne: first.State.SavedAt, postTwo: second.State.SavedAt} {
		state, err := store.ReadState(ctx, alice, postURI)
		if err != nil {
			t.Fatalf("read unfiled save: %v", err)
		}
		if state.FolderID != nil || !state.SavedAt.Equal(wantSavedAt) {
			t.Fatalf("state after folder delete = %+v, want unfiled at %s", state, wantSavedAt)
		}
	}
	aliceFolders, _, err := store.ListFolders(ctx, alice, 100, "")
	if err != nil {
		t.Fatalf("list Alice folders: %v", err)
	}
	if len(aliceFolders) != 0 {
		t.Fatalf("Alice folder remained: %+v", aliceFolders)
	}

	for name, id := range map[string]string{
		"repeat":    aliceFolder.ID,
		"missing":   "00000000-0000-4000-8000-000000000099",
		"foreign":   bobFolder.ID,
		"malformed": "not-storage-shaped",
	} {
		t.Run(name+" delete", func(t *testing.T) {
			if err := store.DeleteFolder(ctx, alice, id, api.SavedPostFolderPreserveSaves); err != nil {
				t.Fatalf("DeleteFolder: %v", err)
			}
		})
	}
	bobState, err := store.ReadState(ctx, bob, postThree)
	if err != nil {
		t.Fatalf("read Bob save: %v", err)
	}
	if bobState.FolderID == nil || *bobState.FolderID != bobFolder.ID {
		t.Fatalf("Alice delete changed Bob save: %+v", bobState)
	}
	bobFolders, _, err := store.ListFolders(ctx, bob, 100, "")
	if err != nil {
		t.Fatalf("list Bob folders: %v", err)
	}
	if len(bobFolders) != 1 || bobFolders[0].ID != bobFolder.ID {
		t.Fatalf("Alice delete changed Bob folder: %+v", bobFolders)
	}

	removeFolder, err := store.CreateFolder(ctx, alice, "Remove saves")
	if err != nil {
		t.Fatalf("create remove folder: %v", err)
	}
	if _, err := store.Save(ctx, alice, postOne, api.FolderAssignment{Present: true, ID: &removeFolder.ID}); err != nil {
		t.Fatalf("move save into remove folder: %v", err)
	}
	if err := store.DeleteFolder(ctx, alice, removeFolder.ID, api.SavedPostFolderRemoveSaves); err != nil {
		t.Fatalf("delete folder with saves: %v", err)
	}
	if _, err := store.ReadState(ctx, alice, postOne); !errors.Is(err, api.ErrSavedPostNotFound) {
		t.Fatalf("removed save ReadState error = %v, want ErrSavedPostNotFound", err)
	}

	rollbackFolder, err := store.CreateFolder(ctx, alice, "Rollback")
	if err != nil {
		t.Fatalf("create rollback folder: %v", err)
	}
	if _, err := store.Save(ctx, alice, postTwo, api.FolderAssignment{Present: true, ID: &rollbackFolder.ID}); err != nil {
		t.Fatalf("seed rollback save: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		CREATE FUNCTION fail_saved_post_folder_delete() RETURNS trigger AS $$
		BEGIN
			RAISE EXCEPTION 'controlled folder delete failure';
		END;
		$$ LANGUAGE plpgsql;
		CREATE TRIGGER fail_saved_post_folder_delete
		BEFORE DELETE ON saved_post_folders
		FOR EACH ROW EXECUTE FUNCTION fail_saved_post_folder_delete();
	`); err != nil {
		t.Fatalf("install folder delete failure trigger: %v", err)
	}
	if err := store.DeleteFolder(ctx, alice, rollbackFolder.ID, api.SavedPostFolderRemoveSaves); err == nil {
		t.Fatal("delete with controlled folder failure succeeded")
	}
	rolledBack, err := store.ReadState(ctx, alice, postTwo)
	if err != nil || rolledBack.FolderID == nil || *rolledBack.FolderID != rollbackFolder.ID {
		t.Fatalf("save after rollback = %+v, err %v", rolledBack, err)
	}
	var rollbackFolderCount int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM saved_post_folders WHERE owner_did = $1 AND id = $2`, alice, rollbackFolder.ID).Scan(&rollbackFolderCount); err != nil {
		t.Fatalf("count rollback folder: %v", err)
	}
	if rollbackFolderCount != 1 {
		t.Fatalf("rollback folder count = %d, want 1", rollbackFolderCount)
	}
}

func TestSavedPostStoreListsAllFolderAndUnfiledInBothDirections(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatalf("read migration: %v", err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatalf("apply migration: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid)
		VALUES ('did:plc:alice', 'alice-cid'), ('did:plc:bob', 'bob-cid');
	`); err != nil {
		t.Fatalf("insert profiles: %v", err)
	}

	alice := syntax.DID("did:plc:alice")
	bob := syntax.DID("did:plc:bob")
	now := time.Date(2026, 7, 20, 10, 0, 0, 0, time.UTC)
	store := api.NewSavedPostStore(pool, api.SavedPostStoreOptions{Now: func() time.Time { return now }})
	aliceFolder, err := store.CreateFolder(ctx, alice, "Alice")
	if err != nil {
		t.Fatalf("create Alice folder: %v", err)
	}
	bobFolder, err := store.CreateFolder(ctx, bob, "Bob")
	if err != nil {
		t.Fatalf("create Bob folder: %v", err)
	}

	all := make([]api.SavedPostRef, 0, 103)
	foldered := make([]api.SavedPostRef, 0, 52)
	unfiled := make([]api.SavedPostRef, 0, 51)
	for i := 0; i < 103; i++ {
		rkey := "post-" + strconv.Itoa(i)
		uri := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/" + rkey)
		if _, err := pool.Exec(ctx, `
			INSERT INTO craftsky_posts (uri, did, rkey, cid)
			VALUES ($1, 'did:plc:bob', $2, $3)
		`, uri, rkey, "cid-"+strconv.Itoa(i)); err != nil {
			t.Fatalf("insert post %d: %v", i, err)
		}
		now = time.Date(2026, 7, 20, 11, i/2, 0, 0, time.UTC)
		assignment := api.FolderAssignment{}
		if i%2 == 0 {
			assignment = api.FolderAssignment{Present: true, ID: &aliceFolder.ID}
		}
		result, err := store.Save(ctx, alice, uri, assignment)
		if err != nil {
			t.Fatalf("save post %d: %v", i, err)
		}
		ref := api.SavedPostRef{PostURI: uri, SavedAt: result.State.SavedAt, FolderID: result.State.FolderID}
		all = append(all, ref)
		if ref.FolderID == nil {
			unfiled = append(unfiled, ref)
		} else {
			foldered = append(foldered, ref)
		}
	}
	firstURI := all[0].PostURI
	if _, err := store.Save(ctx, bob, firstURI, api.FolderAssignment{Present: true, ID: &bobFolder.ID}); err != nil {
		t.Fatalf("save Bob row: %v", err)
	}

	for _, test := range []struct {
		name     string
		filter   api.SavedPostListFilter
		expected []api.SavedPostRef
	}{
		{name: "all newest", filter: api.SavedPostListFilter{Scope: api.SavedPostScopeAll, Sort: api.SavedPostSortNewest, Limit: 17}, expected: all},
		{name: "all oldest", filter: api.SavedPostListFilter{Scope: api.SavedPostScopeAll, Sort: api.SavedPostSortOldest, Limit: 19}, expected: all},
		{name: "folder newest", filter: api.SavedPostListFilter{Scope: api.SavedPostScopeFolder, FolderID: aliceFolder.ID, Sort: api.SavedPostSortNewest, Limit: 11}, expected: foldered},
		{name: "unfiled oldest", filter: api.SavedPostListFilter{Scope: api.SavedPostScopeUnfiled, Sort: api.SavedPostSortOldest, Limit: 13}, expected: unfiled},
	} {
		t.Run(test.name, func(t *testing.T) {
			want := append([]api.SavedPostRef{}, test.expected...)
			slices.SortFunc(want, func(a, b api.SavedPostRef) int {
				byTime := a.SavedAt.Compare(b.SavedAt)
				if byTime == 0 {
					byTime = strings.Compare(a.PostURI.String(), b.PostURI.String())
				}
				if test.filter.Sort == api.SavedPostSortNewest {
					return -byTime
				}
				return byTime
			})

			got := make([]api.SavedPostRef, 0, len(want))
			cursor := ""
			for {
				filter := test.filter
				filter.Cursor = cursor
				page, next, err := store.ListSavedRefs(ctx, alice, filter)
				if err != nil {
					t.Fatalf("ListSavedRefs: %v", err)
				}
				got = append(got, page...)
				if next == "" {
					break
				}
				if next == cursor {
					t.Fatalf("cursor did not advance: %q", next)
				}
				cursor = next
			}
			if len(got) != len(want) {
				t.Fatalf("listed %d refs, want %d", len(got), len(want))
			}
			for i := range want {
				if got[i].PostURI != want[i].PostURI || !got[i].SavedAt.Equal(want[i].SavedAt) || !sameTestStringPointer(got[i].FolderID, want[i].FolderID) {
					t.Fatalf("ref[%d] = %+v, want %+v", i, got[i], want[i])
				}
			}
		})
	}

	firstPage, cursor, err := store.ListSavedRefs(ctx, alice, api.SavedPostListFilter{Scope: api.SavedPostScopeAll, Sort: api.SavedPostSortNewest, Limit: 2})
	if err != nil || len(firstPage) != 2 || cursor == "" {
		t.Fatalf("first cursor page = %d/%q/%v", len(firstPage), cursor, err)
	}
	for name, filter := range map[string]api.SavedPostListFilter{
		"malformed cursor": {Scope: api.SavedPostScopeAll, Sort: api.SavedPostSortNewest, Limit: 2, Cursor: "not-base64"},
		"cross sort":       {Scope: api.SavedPostScopeAll, Sort: api.SavedPostSortOldest, Limit: 2, Cursor: cursor},
		"cross scope":      {Scope: api.SavedPostScopeUnfiled, Sort: api.SavedPostSortNewest, Limit: 2, Cursor: cursor},
	} {
		t.Run(name, func(t *testing.T) {
			if _, _, err := store.ListSavedRefs(ctx, alice, filter); !errors.Is(err, api.ErrInvalidSavedPostCursor) {
				t.Fatalf("ListSavedRefs error = %v, want invalid cursor", err)
			}
		})
	}
	for name, folderID := range map[string]string{
		"missing":   "00000000-0000-4000-8000-000000000099",
		"foreign":   bobFolder.ID,
		"malformed": "not-storage-shaped",
	} {
		t.Run(name+" folder scope", func(t *testing.T) {
			_, _, err := store.ListSavedRefs(ctx, alice, api.SavedPostListFilter{Scope: api.SavedPostScopeFolder, FolderID: folderID, Sort: api.SavedPostSortNewest, Limit: 10})
			if !errors.Is(err, api.ErrSavedPostFolderNotFound) {
				t.Fatalf("ListSavedRefs error = %v, want folder not found", err)
			}
		})
	}

	t.Run("newer save between newest pages stays before the cursor", func(t *testing.T) {
		want := append([]api.SavedPostRef{}, all...)
		slices.SortFunc(want, func(a, b api.SavedPostRef) int {
			byTime := a.SavedAt.Compare(b.SavedAt)
			if byTime == 0 {
				byTime = strings.Compare(a.PostURI.String(), b.PostURI.String())
			}
			return -byTime
		})
		first, next, err := store.ListSavedRefs(ctx, alice, api.SavedPostListFilter{
			Scope: api.SavedPostScopeAll,
			Sort:  api.SavedPostSortNewest,
			Limit: 17,
		})
		if err != nil || len(first) != 17 || next == "" {
			t.Fatalf("newest first page = %d/%q/%v", len(first), next, err)
		}
		newURI := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/arrived-newest")
		if _, err := pool.Exec(ctx, `
			INSERT INTO craftsky_posts (uri, did, rkey, cid)
			VALUES ($1, 'did:plc:bob', 'arrived-newest', 'arrived-newest-cid')
		`, newURI); err != nil {
			t.Fatalf("insert newer post: %v", err)
		}
		now = time.Date(2026, 7, 20, 14, 0, 0, 0, time.UTC)
		if _, err := store.Save(ctx, alice, newURI, api.FolderAssignment{}); err != nil {
			t.Fatalf("insert newer save between pages: %v", err)
		}

		got := append([]api.SavedPostRef{}, first...)
		for next != "" {
			page, following, err := store.ListSavedRefs(ctx, alice, api.SavedPostListFilter{
				Scope:  api.SavedPostScopeAll,
				Sort:   api.SavedPostSortNewest,
				Limit:  17,
				Cursor: next,
			})
			if err != nil {
				t.Fatalf("continue newest traversal: %v", err)
			}
			got = append(got, page...)
			next = following
		}
		if len(got) != len(want) {
			t.Fatalf("newest traversal returned %d original refs, want %d", len(got), len(want))
		}
		for i := range want {
			if got[i].PostURI != want[i].PostURI {
				t.Fatalf("newest ref[%d] = %s, want %s", i, got[i].PostURI, want[i].PostURI)
			}
			if got[i].PostURI == newURI {
				t.Fatalf("new save before the newest cursor leaked into the active traversal: %+v", got[i])
			}
		}
	})

	t.Run("newer save between oldest pages is appended once", func(t *testing.T) {
		first, next, err := store.ListSavedRefs(ctx, alice, api.SavedPostListFilter{
			Scope: api.SavedPostScopeAll,
			Sort:  api.SavedPostSortOldest,
			Limit: 19,
		})
		if err != nil || len(first) != 19 || next == "" {
			t.Fatalf("oldest first page = %d/%q/%v", len(first), next, err)
		}
		newURI := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/arrived-oldest")
		if _, err := pool.Exec(ctx, `
			INSERT INTO craftsky_posts (uri, did, rkey, cid)
			VALUES ($1, 'did:plc:bob', 'arrived-oldest', 'arrived-oldest-cid')
		`, newURI); err != nil {
			t.Fatalf("insert second newer post: %v", err)
		}
		now = time.Date(2026, 7, 20, 15, 0, 0, 0, time.UTC)
		if _, err := store.Save(ctx, alice, newURI, api.FolderAssignment{}); err != nil {
			t.Fatalf("insert newer save during oldest traversal: %v", err)
		}

		got := append([]api.SavedPostRef{}, first...)
		for next != "" {
			page, following, err := store.ListSavedRefs(ctx, alice, api.SavedPostListFilter{
				Scope:  api.SavedPostScopeAll,
				Sort:   api.SavedPostSortOldest,
				Limit:  19,
				Cursor: next,
			})
			if err != nil {
				t.Fatalf("continue oldest traversal: %v", err)
			}
			got = append(got, page...)
			next = following
		}
		seen := make(map[syntax.ATURI]int, len(got))
		for _, ref := range got {
			seen[ref.PostURI]++
		}
		if len(got) != 105 || seen[newURI] != 1 {
			t.Fatalf("oldest traversal count/new row = %d/%d, want 105/1", len(got), seen[newURI])
		}
		for uri, count := range seen {
			if count != 1 {
				t.Fatalf("oldest traversal returned %s %d times", uri, count)
			}
		}
	})
}

func sameTestStringPointer(first, second *string) bool {
	if first == nil || second == nil {
		return first == nil && second == nil
	}
	return *first == *second
}

func TestSavedPostStoreConcurrentMutationsRemainSerialValid(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	operationCtx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	ctx := ownerlifecycle.WithExpectedGeneration(operationCtx, 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatalf("read migration: %v", err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatalf("apply migration: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid)
		VALUES ('did:plc:alice', 'alice-cid'), ('did:plc:bob', 'bob-cid');
		INSERT INTO craftsky_posts (uri, did, rkey, cid)
		VALUES
			('at://did:plc:bob/social.craftsky.feed.post/one', 'did:plc:bob', 'one', 'post-one'),
			('at://did:plc:bob/social.craftsky.feed.post/two', 'did:plc:bob', 'two', 'post-two');
	`); err != nil {
		t.Fatalf("insert fixtures: %v", err)
	}

	now := time.Date(2026, 7, 20, 10, 0, 0, 0, time.UTC)
	store := api.NewSavedPostStore(pool, api.SavedPostStoreOptions{Now: func() time.Time { return now }})
	owner := syntax.DID("did:plc:alice")
	postOne := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/one")
	postTwo := syntax.ATURI("at://did:plc:bob/social.craftsky.feed.post/two")
	folderA, err := store.CreateFolder(ctx, owner, "A")
	if err != nil {
		t.Fatalf("create folder A: %v", err)
	}
	folderB, err := store.CreateFolder(ctx, owner, "B")
	if err != nil {
		t.Fatalf("create folder B: %v", err)
	}

	start := make(chan struct{})
	results := make(chan api.SaveMutationResult, 12)
	errorsCh := make(chan error, 12)
	var group sync.WaitGroup
	for range 12 {
		group.Add(1)
		go func() {
			defer group.Done()
			<-start
			result, err := store.Save(ctx, owner, postOne, api.FolderAssignment{})
			results <- result
			errorsCh <- err
		}()
	}
	close(start)
	group.Wait()
	close(results)
	close(errorsCh)
	created := 0
	for err := range errorsCh {
		if err != nil {
			t.Fatalf("concurrent duplicate save: %v", err)
		}
	}
	for result := range results {
		if result.Created {
			created++
		}
		if !result.State.SavedAt.Equal(now) {
			t.Fatalf("duplicate save timestamp = %s, want %s", result.State.SavedAt, now)
		}
	}
	if created != 1 {
		t.Fatalf("created outcomes = %d, want exactly 1", created)
	}

	moveErrors := make(chan error, 2)
	for _, folderID := range []string{folderA.ID, folderB.ID} {
		folderID := folderID
		go func() {
			_, err := store.Save(ctx, owner, postOne, api.FolderAssignment{Present: true, ID: &folderID})
			moveErrors <- err
		}()
	}
	for range 2 {
		if err := waitForSavedPostResult(t, moveErrors, "concurrent folder move"); err != nil {
			t.Fatalf("concurrent folder move: %v", err)
		}
	}
	moved, err := store.ReadState(ctx, owner, postOne)
	if err != nil || moved.FolderID == nil || (*moved.FolderID != folderA.ID && *moved.FolderID != folderB.ID) || !moved.SavedAt.Equal(now) {
		t.Fatalf("state after concurrent moves = %+v, err %v", moved, err)
	}

	if _, err := store.Save(ctx, owner, postTwo, api.FolderAssignment{Present: true, ID: &folderA.ID}); err != nil {
		t.Fatalf("seed post two save: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		CREATE FUNCTION slow_saved_post_delete() RETURNS trigger AS $$
		BEGIN
			PERFORM pg_sleep(0.25);
			RETURN OLD;
		END;
		$$ LANGUAGE plpgsql;
		CREATE TRIGGER slow_saved_post_delete
		BEFORE DELETE ON saved_posts
		FOR EACH ROW EXECUTE FUNCTION slow_saved_post_delete();
	`); err != nil {
		t.Fatalf("install controlled delete trigger: %v", err)
	}
	unsaveDone := make(chan error, 1)
	go func() { unsaveDone <- store.Unsave(ctx, owner, postTwo) }()
	waitForSavedPostDeleteTrigger(t, pool)
	resaveDone := make(chan error, 1)
	go func() {
		_, err := store.Save(ctx, owner, postTwo, api.FolderAssignment{Present: true, ID: &folderB.ID})
		resaveDone <- err
	}()
	if err := waitForSavedPostResult(t, unsaveDone, "controlled concurrent unsave"); err != nil {
		t.Fatalf("controlled concurrent unsave: %v", err)
	}
	if err := waitForSavedPostResult(t, resaveDone, "controlled concurrent resave"); err != nil {
		t.Fatalf("controlled concurrent resave: %v", err)
	}
	resaved, err := store.ReadState(ctx, owner, postTwo)
	if err != nil || resaved.FolderID == nil || *resaved.FolderID != folderB.ID {
		t.Fatalf("state after unsave/resave = %+v, err %v", resaved, err)
	}

	folderC, err := store.CreateFolder(ctx, owner, "C")
	if err != nil {
		t.Fatalf("create folder C: %v", err)
	}
	if _, err := store.Save(ctx, owner, postTwo, api.FolderAssignment{Present: true, ID: &folderC.ID}); err != nil {
		t.Fatalf("move post two to C: %v", err)
	}
	folderDeleteDone := make(chan error, 1)
	unfileDone := make(chan error, 1)
	go func() {
		folderDeleteDone <- store.DeleteFolder(ctx, owner, folderC.ID, api.SavedPostFolderPreserveSaves)
	}()
	go func() {
		_, err := store.Save(ctx, owner, postTwo, api.FolderAssignment{Present: true})
		unfileDone <- err
	}()
	if err := waitForSavedPostResult(t, folderDeleteDone, "concurrent folder delete"); err != nil {
		t.Fatalf("concurrent folder delete: %v", err)
	}
	if err := waitForSavedPostResult(t, unfileDone, "concurrent explicit unfile"); err != nil {
		t.Fatalf("concurrent explicit unfile: %v", err)
	}
	unfiled, err := store.ReadState(ctx, owner, postTwo)
	if err != nil || unfiled.FolderID != nil || !unfiled.SavedAt.Equal(now) {
		t.Fatalf("state after delete/unfile = %+v, err %v", unfiled, err)
	}

	folderD, err := store.CreateFolder(ctx, owner, "D")
	if err != nil {
		t.Fatalf("create folder D: %v", err)
	}
	moveDeleteDone := make(chan error, 2)
	go func() { moveDeleteDone <- store.DeleteFolder(ctx, owner, folderD.ID, api.SavedPostFolderPreserveSaves) }()
	go func() {
		_, err := store.Save(ctx, owner, postOne, api.FolderAssignment{Present: true, ID: &folderD.ID})
		moveDeleteDone <- err
	}()
	for range 2 {
		err := waitForSavedPostResult(t, moveDeleteDone, "concurrent move/delete outcome")
		if err != nil && !errors.Is(err, api.ErrSavedPostFolderNotFound) {
			t.Fatalf("concurrent move/delete outcome: %v", err)
		}
	}
	if folders, _, err := store.ListFolders(ctx, owner, 100, ""); err != nil {
		t.Fatalf("list folders after move/delete: %v", err)
	} else if slices.ContainsFunc(folders, func(folder api.SavedPostFolder) bool { return folder.ID == folderD.ID }) {
		t.Fatalf("folder D survived delete: %+v", folders)
	}
}

func TestSavedPostStoreDeletesSavesAssignedBeforeFolderLock(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostStorePreStateDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(t.Context(), 1)
	up, err := testdb.ReadMigration("000024_saved_posts.up.sql")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, string(up)); err != nil {
		t.Fatal(err)
	}
	owner := syntax.DID("did:plc:alice")
	postURI := syntax.ATURI("at://did:plc:alice/social.craftsky.feed.post/one")
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid) VALUES ('did:plc:alice', 'alice-cid');
		INSERT INTO craftsky_posts (uri, did, rkey, cid)
		VALUES ('at://did:plc:alice/social.craftsky.feed.post/one', 'did:plc:alice', 'one', 'post-one');
	`); err != nil {
		t.Fatal(err)
	}
	store := api.NewSavedPostStore(pool)
	folder, err := store.CreateFolder(ctx, owner, "Ideas")
	if err != nil {
		t.Fatal(err)
	}
	assign, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = assign.Rollback(ctx) }()
	if _, err := assign.Exec(ctx, `
		SELECT id FROM saved_post_folders WHERE owner_did = $1 AND id = $2 FOR KEY SHARE
	`, owner, folder.ID); err != nil {
		t.Fatal(err)
	}
	deleted := make(chan error, 1)
	go func() { deleted <- store.DeleteFolder(ctx, owner, folder.ID, api.SavedPostFolderRemoveSaves) }()
	waitForSavedPostStoreActivity(t, pool, `wait_event_type='Lock' AND query LIKE '%saved_post_folders%'`)
	if _, err := assign.Exec(ctx, `
		INSERT INTO saved_posts (owner_did, post_uri, folder_id, saved_at) VALUES ($1, $2, $3, now())
	`, owner, postURI, folder.ID); err != nil {
		t.Fatal(err)
	}
	if err := assign.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := waitForSavedPostResult(t, deleted, "remove-saves folder deletion"); err != nil {
		t.Fatal(err)
	}
	if _, err := store.ReadState(ctx, owner, postURI); !errors.Is(err, api.ErrSavedPostNotFound) {
		t.Fatalf("save remained after remove-saves deletion: %v", err)
	}
}

func waitForSavedPostResult[T any](t *testing.T, result <-chan T, description string) T {
	t.Helper()
	select {
	case value := <-result:
		return value
	case <-time.After(5 * time.Second):
		t.Fatalf("timed out waiting for %s", description)
		var zero T
		return zero
	}
}

func waitForSavedPostDeleteTrigger(t *testing.T, pool *pgxpool.Pool) {
	t.Helper()
	waitForSavedPostStoreActivity(t, pool, `wait_event='PgSleep' AND query LIKE '%DELETE FROM saved_posts%'`)
}

func waitForSavedPostStoreActivity(t *testing.T, pool *pgxpool.Pool, predicate string) {
	t.Helper()
	ctx, cancel := context.WithTimeout(t.Context(), 2*time.Second)
	defer cancel()
	for {
		var active bool
		if err := pool.QueryRow(ctx, `
			SELECT EXISTS (
				SELECT 1 FROM pg_stat_activity
				WHERE datname=current_database()
				  AND application_name=current_setting('application_name')
				  AND `+predicate+`
			)
		`).Scan(&active); err != nil {
			t.Fatal(err)
		}
		if active {
			return
		}
		select {
		case <-ctx.Done():
			t.Fatal("timed out waiting for saved-post store activity")
		case <-time.After(5 * time.Millisecond):
		}
	}
}

func TestSavedPostStoreRequiredContextStates(t *testing.T) {
	pool := testdb.WithSchema(t, savedPostContextDDL)
	ctx := ownerlifecycle.WithExpectedGeneration(context.Background(), 1)
	rootURI := syntax.ATURI("at://did:plc:root/social.craftsky.feed.post/root")
	parentURI := syntax.ATURI("at://did:plc:parent/social.craftsky.feed.post/parent")
	targetURI := syntax.ATURI("at://did:plc:target/social.craftsky.feed.post/target")
	missingURI := syntax.ATURI("at://did:plc:target/social.craftsky.feed.post/missing")
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_profiles (did, record_cid)
		VALUES
			('did:plc:viewer', 'viewer-cid'),
			('did:plc:root', 'root-cid'),
			('did:plc:parent', 'parent-cid'),
			('did:plc:target', 'target-cid')
	`); err != nil {
		t.Fatalf("insert context profiles: %v", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO craftsky_posts (uri, did, rkey, cid, reply_root_uri, reply_parent_uri)
		VALUES
			($1, 'did:plc:root', 'root', 'root-cid', NULL, NULL),
			($2, 'did:plc:parent', 'parent', 'parent-cid', $1, $1),
			($3, 'did:plc:target', 'target', 'target-cid', $1, $2),
			($4, 'did:plc:target', 'missing', 'missing-cid', $1, 'at://did:plc:gone/social.craftsky.feed.post/gone');
	`, rootURI, parentURI, targetURI, missingURI); err != nil {
		t.Fatalf("insert context posts: %v", err)
	}
	store := api.NewPostStore(pool)
	viewer := syntax.DID("did:plc:viewer")
	assertContext := func(uri syntax.ATURI, want bool) {
		t.Helper()
		states, err := store.RequiredContextStates(ctx, viewer, []syntax.ATURI{uri})
		if err != nil {
			t.Fatalf("RequiredContextStates: %v", err)
		}
		if got := states[uri]; got != want {
			t.Fatalf("context state for %s = %v, want %v", uri, got, want)
		}
	}
	assertContext(targetURI, true)
	assertContext(missingURI, false)

	if _, err := pool.Exec(ctx, `INSERT INTO actor_mutes (owner_did, subject_did) VALUES ($1, 'did:plc:parent')`, viewer); err != nil {
		t.Fatalf("insert mute: %v", err)
	}
	assertContext(targetURI, true)

	seedBlockAggregate(t, pool, viewer.String(), "did:plc:parent", time.Now())
	assertContext(targetURI, false)
	if _, err := pool.Exec(ctx, `DELETE FROM pds_set_aggregates WHERE kind = 'block'`); err != nil {
		t.Fatalf("delete block: %v", err)
	}

	if _, err := pool.Exec(ctx, `
		INSERT INTO moderation_outputs (id, source_did, subject_type, subject_did, subject_uri, value, action)
		VALUES ('00000000-0000-4000-8000-000000000001', 'did:plc:mod', 'post', 'did:plc:parent', $1, 'hide', 'apply')
	`, parentURI); err != nil {
		t.Fatalf("insert moderation hide: %v", err)
	}
	assertContext(targetURI, false)
	if _, err := pool.Exec(ctx, `DELETE FROM moderation_outputs`); err != nil {
		t.Fatalf("delete moderation hide: %v", err)
	}

	if _, err := pool.Exec(ctx, `DELETE FROM craftsky_profiles WHERE did = 'did:plc:root'`); err != nil {
		t.Fatalf("remove root membership: %v", err)
	}
	assertContext(targetURI, false)
}
