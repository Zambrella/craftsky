// appview/internal/api/profile_test.go
package api_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/pdseffects"
	"social.craftsky/appview/internal/testlog"
)

// fakeStore implements the subset of ProfileStore that handlers call.
type fakeStore struct {
	row            *api.ProfileRow
	accountRows    []*api.ProfileAccountRow
	accountCursor  string
	accountTotal   int
	err            error
	lastProfileDID string
	lastViewerDID  string
	lastLimit      int
	lastCursor     string
}

func (f *fakeStore) Read(_ context.Context, profileDID string, viewerDID string) (*api.ProfileRow, error) {
	f.lastProfileDID = profileDID
	f.lastViewerDID = viewerDID
	return f.row, f.err
}

func (f *fakeStore) ListMutualFollowers(_ context.Context, viewerDID string, profileDID string, limit int, cursor string) ([]*api.ProfileAccountRow, string, int, error) {
	f.lastViewerDID = viewerDID
	f.lastProfileDID = profileDID
	f.lastLimit = limit
	f.lastCursor = cursor
	return f.accountRows, f.accountCursor, f.accountTotal, f.err
}

func (f *fakeStore) ListFollowers(_ context.Context, subjectDID string, limit int, cursor string) ([]*api.ProfileAccountRow, string, int, error) {
	f.lastProfileDID = subjectDID
	f.lastLimit = limit
	f.lastCursor = cursor
	return f.accountRows, f.accountCursor, f.accountTotal, f.err
}

func (f *fakeStore) ListFollowing(_ context.Context, did string, limit int, cursor string) ([]*api.ProfileAccountRow, string, int, error) {
	f.lastProfileDID = did
	f.lastLimit = limit
	f.lastCursor = cursor
	return f.accountRows, f.accountCursor, f.accountTotal, f.err
}

func (f *fakeStore) ListProfileFollowers(ctx context.Context, viewer, subject syntax.DID, limit int, cursor string) ([]*api.ProfileAccountRow, string, int, error) {
	f.lastViewerDID = viewer.String()
	return f.ListFollowers(ctx, subject.String(), limit, cursor)
}
func (f *fakeStore) ListProfileFollowing(ctx context.Context, viewer, subject syntax.DID, limit int, cursor string) ([]*api.ProfileAccountRow, string, int, error) {
	f.lastViewerDID = viewer.String()
	return f.ListFollowing(ctx, subject.String(), limit, cursor)
}

func TestProfileFollowListsUseTargetAndViewer(t *testing.T) {
	for _, tc := range []struct {
		kind    string
		handler func(api.ProfileFollowGraphReader, api.HandleResolver, *slog.Logger) http.Handler
	}{{"followers", api.GetProfileFollowersHandler}, {"following", api.GetProfileFollowingHandler}} {
		t.Run(tc.kind, func(t *testing.T) {
			store := &fakeStore{accountRows: []*api.ProfileAccountRow{{DID: "did:plc:bob", IsCraftskyProfile: true}}, accountTotal: 7, accountCursor: "next"}
			resolver := fakeResolver{didFor: "did:plc:target", handlesByDID: map[string]syntax.Handle{"did:plc:bob": "bob.example"}}
			handler := tc.handler(store, resolver, nilLogger())
			for _, target := range []string{"@target.example", "@did:plc:target"} {
				req := httptest.NewRequest("GET", "/?limit=3&cursor=previous", nil)
				req.SetPathValue("handleOrDid", target)
				req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:viewer"))
				rr := httptest.NewRecorder()
				handler.ServeHTTP(rr, req)
				if rr.Code != 200 {
					t.Fatalf("status %d: %s", rr.Code, rr.Body.String())
				}
				if store.lastViewerDID != "did:plc:viewer" || store.lastProfileDID != "did:plc:target" || store.lastCursor != "previous" || store.lastLimit != 3 {
					t.Fatalf("wrong list scope: %+v", store)
				}
				var body api.ProfileAccountPage
				if err := json.Unmarshal(rr.Body.Bytes(), &body); err != nil {
					t.Fatal(err)
				}
				if body.TotalCount != 7 || body.Cursor == nil || *body.Cursor != "next" || len(body.Items) != 1 {
					t.Fatalf("body: %+v", body)
				}
			}
			req := httptest.NewRequest("GET", "/", nil)
			req.SetPathValue("handleOrDid", "invalid!")
			req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:viewer"))
			rr := httptest.NewRecorder()
			handler.ServeHTTP(rr, req)
			if rr.Code != 400 {
				t.Fatalf("invalid identifier: %d", rr.Code)
			}
			store.err = envelope.ErrInvalidCursor
			req.SetPathValue("handleOrDid", "@did:plc:target")
			rr = httptest.NewRecorder()
			handler.ServeHTTP(rr, req)
			if rr.Code != 400 {
				t.Fatalf("invalid cursor: %d", rr.Code)
			}
		})
	}
}

// fakeResolver implements api.HandleResolver.
type fakeResolver struct {
	handleFor    syntax.Handle
	handlesByDID map[string]syntax.Handle
	didFor       syntax.DID
	err          error
}

func (f fakeResolver) ResolveHandle(_ context.Context, did syntax.DID) (syntax.Handle, error) {
	if f.err != nil {
		return "", f.err
	}
	if f.handlesByDID != nil {
		return f.handlesByDID[did.String()], nil
	}
	return f.handleFor, f.err
}
func (f fakeResolver) ResolveDID(_ context.Context, _ syntax.Handle) (syntax.DID, error) {
	return f.didFor, f.err
}

func nilLogger() *slog.Logger {
	return testlog.Discard()
}

func TestGetProfile_ByDIDHappyPath(t *testing.T) {
	t.Parallel()
	row := &api.ProfileRow{
		DID: "did:plc:xyz", Crafts: []string{"sewing"},
		CreatedAt: time.Now(),
	}
	h := api.GetProfileHandler(
		&fakeStore{row: row},
		nil,
		fakeResolver{handleFor: "alice.example"},
		nilLogger(),
	)
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@did:plc:xyz", nil)
	req.SetPathValue("handleOrDid", "did:plc:xyz")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)

	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body = %s", rr.Code, rr.Body.String())
	}
	var body api.ProfileResponse
	_ = json.Unmarshal(rr.Body.Bytes(), &body)
	if body.DID != "did:plc:xyz" || body.Handle != "alice.example" {
		t.Errorf("%+v", body)
	}
}

func TestGetProfile_ByHandleHappyPath(t *testing.T) {
	t.Parallel()
	row := &api.ProfileRow{DID: "did:plc:xyz", Crafts: []string{}, CreatedAt: time.Now()}
	resolver := fakeResolver{
		didFor:    syntax.DID("did:plc:xyz"),
		handleFor: syntax.Handle("alice.example"),
	}
	h := api.GetProfileHandler(&fakeStore{row: row}, nil, resolver, nilLogger())
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@alice.example", nil)
	req.SetPathValue("handleOrDid", "alice.example")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body = %s", rr.Code, rr.Body.String())
	}
}

func TestGetProfile_InvalidIdentifier(t *testing.T) {
	t.Parallel()
	h := api.GetProfileHandler(&fakeStore{}, nil, fakeResolver{}, nilLogger())
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@NOT%20VALID", nil)
	req.SetPathValue("handleOrDid", "NOT VALID")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadRequest {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "invalid_identifier" {
		t.Errorf("code = %q", env.Error)
	}
}

func TestGetProfile_NonMember(t *testing.T) {
	t.Parallel()
	h := api.GetProfileHandler(
		&fakeStore{err: api.ErrProfileNotFound},
		nil,
		fakeResolver{},
		nilLogger(),
	)
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@did:plc:gone", nil)
	req.SetPathValue("handleOrDid", "did:plc:gone")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusNotFound {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "profile_not_found" {
		t.Errorf("code = %q", env.Error)
	}
}

func TestGetProfile_ResolveDIDError(t *testing.T) {
	t.Parallel()
	h := api.GetProfileHandler(
		&fakeStore{},
		nil,
		fakeResolver{err: errors.New("plc down")},
		nilLogger(),
	)
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@alice.example", nil)
	req.SetPathValue("handleOrDid", "alice.example")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadGateway {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "identity_unavailable" {
		t.Errorf("code = %q", env.Error)
	}
}

func TestGetProfile_CountsUnavailable(t *testing.T) {
	t.Parallel()
	h := api.GetProfileHandler(
		&fakeStore{err: api.ErrProfileCountsUnavailable},
		nil,
		fakeResolver{didFor: "did:plc:xyz"},
		nilLogger(),
	)
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@alice.example", nil)
	req.SetPathValue("handleOrDid", "alice.example")
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)

	if rr.Code != http.StatusInternalServerError {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "profile_counts_unavailable" {
		t.Errorf("code = %q", env.Error)
	}
}

func TestGetProfile_ClientCancellationDoesNotBecomeServerError(t *testing.T) {
	var logs bytes.Buffer
	logger := slog.New(slog.NewJSONHandler(&logs, &slog.HandlerOptions{Level: slog.LevelDebug}))
	handler := api.GetProfileHandler(
		&fakeStore{err: context.Canceled},
		nil,
		fakeResolver{},
		logger,
	)

	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@did:plc:gone", nil)
	req.SetPathValue("handleOrDid", "did:plc:gone")
	ctx, cancel := context.WithCancel(req.Context())
	cancel()
	req = req.WithContext(ctx)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)

	if rec.Code != http.StatusOK || rec.Body.Len() != 0 {
		t.Fatalf("canceled request wrote status/body %d/%q, want no server response", rec.Code, rec.Body.String())
	}
	if strings.Contains(logs.String(), `"level":"ERROR"`) {
		t.Fatalf("canceled request emitted an error log: %s", logs.String())
	}
}

func TestGetMeProfile_HappyPath(t *testing.T) {
	t.Parallel()
	row := &api.ProfileRow{DID: "did:plc:me", Crafts: []string{}, CreatedAt: time.Now()}
	h := api.GetMeProfileHandler(
		&fakeStore{row: row},
		nil,
		fakeResolver{handleFor: "alice.example"},
		nilLogger(),
	)
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/me", nil)
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body = %s", rr.Code, rr.Body.String())
	}
}

func TestGetMeProfile_NoDIDInContext(t *testing.T) {
	t.Parallel()
	h := api.GetMeProfileHandler(&fakeStore{}, nil, fakeResolver{}, nilLogger())
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/me", nil)
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusInternalServerError {
		t.Fatalf("status = %d", rr.Code)
	}
}

func TestGetMutualFollowers_ReturnsPaginatedAccountRows(t *testing.T) {
	t.Parallel()
	displayName := "Carol"
	description := "quilts"
	store := &fakeStore{
		accountRows: []*api.ProfileAccountRow{{
			DID:               "did:plc:carol",
			DisplayName:       &displayName,
			Description:       &description,
			IsCraftskyProfile: true,
		}},
		accountCursor: "next-cursor",
		accountTotal:  12,
	}
	h := api.GetMutualFollowersHandler(
		store,
		fakeResolver{
			didFor: "did:plc:bob",
			handlesByDID: map[string]syntax.Handle{
				"did:plc:carol": "carol.example",
			},
		},
		nilLogger(),
	)
	req := httptest.NewRequest(http.MethodGet, "/v1/profiles/@bob.example/mutual-followers?limit=2&cursor=opaque", nil)
	req.SetPathValue("handleOrDid", "bob.example")
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:viewer"))
	rr := httptest.NewRecorder()

	h.ServeHTTP(rr, req)

	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d, body = %s", rr.Code, rr.Body.String())
	}
	if store.lastViewerDID != "did:plc:viewer" || store.lastProfileDID != "did:plc:bob" {
		t.Fatalf("store called with viewer/profile %q/%q", store.lastViewerDID, store.lastProfileDID)
	}
	if store.lastLimit != 2 || store.lastCursor != "opaque" {
		t.Fatalf("limit/cursor = %d/%q, want 2/opaque", store.lastLimit, store.lastCursor)
	}
	var body api.ProfileAccountPage
	if err := json.Unmarshal(rr.Body.Bytes(), &body); err != nil {
		t.Fatalf("decode body: %v", err)
	}
	if body.TotalCount != 12 || body.Cursor == nil || *body.Cursor != "next-cursor" {
		t.Fatalf("page total/cursor = %d/%v", body.TotalCount, body.Cursor)
	}
	if len(body.Items) != 1 || body.Items[0].DID != "did:plc:carol" || body.Items[0].Handle != "carol.example" {
		t.Fatalf("items = %+v", body.Items)
	}
	if body.Items[0].DisplayName == nil || *body.Items[0].DisplayName != "Carol" {
		t.Fatalf("displayName = %v", body.Items[0].DisplayName)
	}
}

func TestGetMeFollowersAndFollowing_ReturnPaginatedAccountRows(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		name       string
		path       string
		newHandler func(api.ProfileGraphReader, api.HandleResolver, *slog.Logger) http.Handler
	}{
		{"followers", "/v1/profiles/me/followers?limit=3", api.GetMeFollowersHandler},
		{"following", "/v1/profiles/me/following?limit=3", api.GetMeFollowingHandler},
	} {
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			displayName := "Bob"
			store := &fakeStore{
				accountRows: []*api.ProfileAccountRow{{
					DID:               "did:plc:bob",
					DisplayName:       &displayName,
					IsCraftskyProfile: true,
				}},
				accountTotal: 7,
			}
			h := tc.newHandler(store, fakeResolver{handlesByDID: map[string]syntax.Handle{"did:plc:bob": "bob.example"}}, nilLogger())
			req := httptest.NewRequest(http.MethodGet, tc.path, nil)
			req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:alice"))
			rr := httptest.NewRecorder()

			h.ServeHTTP(rr, req)

			if rr.Code != http.StatusOK {
				t.Fatalf("status = %d, body = %s", rr.Code, rr.Body.String())
			}
			if store.lastProfileDID != "did:plc:alice" || store.lastLimit != 3 {
				t.Fatalf("store profile/limit = %q/%d", store.lastProfileDID, store.lastLimit)
			}
			var body api.ProfileAccountPage
			if err := json.Unmarshal(rr.Body.Bytes(), &body); err != nil {
				t.Fatalf("decode body: %v", err)
			}
			if body.TotalCount != 7 || len(body.Items) != 1 || body.Items[0].Handle != "bob.example" {
				t.Fatalf("body = %+v", body)
			}
		})
	}
}

// fakePDSForPut is a lightweight mock scoped to PUT tests.
type fakePDSForPut struct {
	getBsky      func() (map[string]any, error)
	putBsky      func(body map[string]any) error
	putCraftsky  func(body map[string]any) error
	putBskyCalls []map[string]any
}

func (f *fakePDSForPut) ResolveExpectedOwners(
	_ context.Context,
	ownerGeneration int64,
	_ []syntax.DID,
) ([]ownerlifecycle.ExpectedOwner, error) {
	return []ownerlifecycle.ExpectedOwner{{Owner: "did:plc:me", Generation: ownerGeneration}}, nil
}

func (f *fakePDSForPut) ReadRecord(
	_ context.Context,
	request pdseffects.ReadRecordRequest,
	out any,
) (syntax.CID, error) {
	if request.Collection == "app.bsky.actor.profile" {
		rec, err := f.getBsky()
		if err != nil {
			return "", err
		}
		*(out.(*map[string]any)) = rec
		return "bafy-current-bsky", nil
	}
	if request.Collection == "social.craftsky.actor.profile" {
		return "", auth.ErrRecordNotFound
	}
	return "", errors.New("unexpected get collection: " + request.Collection.String())
}
func (f *fakePDSForPut) PutRecord(
	_ context.Context,
	request pdseffects.PutRecordRequest,
) (pdseffects.RecordResult, error) {
	m, _ := request.Record.(map[string]any)
	var err error
	switch request.Collection {
	case "app.bsky.actor.profile":
		f.putBskyCalls = append(f.putBskyCalls, m)
		err = f.putBsky(m)
	case "social.craftsky.actor.profile":
		err = f.putCraftsky(m)
	default:
		return pdseffects.RecordResult{}, errors.New("unexpected put collection: " + request.Collection.String())
	}
	if err != nil {
		return pdseffects.RecordResult{}, err
	}
	return pdseffects.RecordResult{CID: "bafy-updated"}, nil
}
func (f *fakePDSForPut) DeleteRecord(
	context.Context,
	pdseffects.DeleteRecordRequest,
) (pdseffects.RecordResult, error) {
	return pdseffects.RecordResult{}, errors.New("DeleteRecord: not implemented in fakePDSForPut")
}
func (f *fakePDSForPut) UploadBlob(
	context.Context,
	pdseffects.UploadBlobRequest,
) (*auth.UploadedBlob, error) {
	return nil, errors.New("UploadBlob: not implemented in fakePDSForPut")
}

// newPutHandler wires a fake store, resolver, and PDS client.
func newPutHandler(
	t *testing.T,
	store *fakeStore,
	pds *fakePDSForPut,
	resolver fakeResolver,
	compoundCommands ...api.CompoundPutCommandExecutor,
) http.Handler {
	t.Helper()
	handler := api.PutMeProfileHandler(
		store,
		resolver,
		func(_ context.Context, _ syntax.DID, _ string) (pdseffects.EffectExecutor, error) {
			return pds, nil
		},
		api.DefaultMediaLimits(),
		nilLogger(),
		compoundCommands...,
	)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := middleware.WithOwnerGeneration(r.Context(), 1)
		ctx = middleware.WithOAuthSessionID(ctx, "profile-test-session")
		handler.ServeHTTP(w, r.WithContext(ctx))
	})
}

type fakeCompoundProfileCommands struct {
	request pdscommands.CompoundPutCommandRequest
	result  pdscommands.CommandResult
	err     error
	put     func(pdscommands.CompoundPutCommandRequest) (pdscommands.CommandResult, error)
}

func TestPutProfileLinksDeletesOnlyExplicitCurrentOwnerReferences(t *testing.T) {
	const ownURI = "at://did:plc:me/app.bsky.actor.link/3m5abc2345672"
	for _, tc := range []struct {
		name, removedURI, recordCID, refCID string
		referenced, missing                 bool
		status                              int
	}{
		{name: "explicit owner removal", removedURI: ownURI, recordCID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", refCID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", referenced: true, status: 200},
		{name: "lost response already removed", removedURI: ownURI, missing: true, status: 200},
		{name: "foreign repository", removedURI: "at://did:plc:other/app.bsky.actor.link/3m5abc2345672", recordCID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", refCID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", referenced: true, status: 400},
		{name: "unreferenced record", removedURI: ownURI, recordCID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", refCID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", status: 409},
		{name: "newer external edit", removedURI: ownURI, recordCID: "bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq", refCID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", referenced: true, status: 409},
	} {
		t.Run(tc.name, func(t *testing.T) {
			commands := &fakeCompoundProfileCommands{}
			commands.put = func(request pdscommands.CompoundPutCommandRequest) (pdscommands.CommandResult, error) {
				if len(request.Records) != 3 || !request.Records[2].Delete {
					t.Fatal("removal wasn't an explicit bounded delete")
				}
				refs := `[]`
				if tc.referenced {
					refs = `[{"uri":"` + tc.removedURI + `","cid":"` + tc.refCID + `"}]`
				}
				current := []pdscommands.AuthoritativeRecord{
					{URI: request.Records[0].URI, CID: "profile-old", Record: json.RawMessage(`{"$type":"app.bsky.actor.profile","links":` + refs + `}`)},
					{URI: request.Records[1].URI, CID: "craft-old", Record: json.RawMessage(`{"$type":"social.craftsky.actor.profile","crafts":[]}`)},
					{URI: request.Records[2].URI, CID: syntax.CID(tc.recordCID), Record: json.RawMessage(`{"$type":"app.bsky.actor.link","url":"https://example.com/","createdAt":"2026-10-27T12:00:00Z"}`)},
				}
				if tc.missing {
					current[2].CID = ""
					current[2].Record = nil
				}
				desired, err := request.BuildRecords(current)
				if err != nil {
					return pdscommands.CommandResult{TerminalResult: request.Rejected(err)}, nil
				}
				if len(desired[2]) != 0 || !strings.Contains(string(desired[0]), `"links":[]`) {
					t.Fatal("deleted record or reference survived")
				}
				for i := range current {
					current[i].Record = desired[i]
					if desired[i] == nil {
						current[i].CID = ""
					}
				}
				terminal, err := request.Accepted(current)
				return pdscommands.CommandResult{TerminalResult: terminal}, err
			}
			handler := newPutHandler(t, &fakeStore{}, &fakePDSForPut{}, fakeResolver{handleFor: "me.example"}, commands)
			body := `{"links":[],"removedLinks":[{"uri":"` + tc.removedURI + `","cid":"` + tc.refCID + `"}]}`
			if tc.missing {
				body = `{"links":[],"removedLinks":[{"uri":"` + tc.removedURI + `","cid":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"}]}`
			}
			request := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(body))
			request.Header.Set("Idempotency-Key", "018f4d5c-7a61-7d40-a1a2-aaaaaaaaaaaf")
			request = request.WithContext(middleware.WithDID(request.Context(), "did:plc:me"))
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if response.Code != tc.status {
				t.Fatalf("status=%d body=%s", response.Code, response.Body.String())
			}
		})
	}
}

func (fake *fakeCompoundProfileCommands) Put(_ context.Context, request pdscommands.CompoundPutCommandRequest) (pdscommands.CommandResult, error) {
	fake.request = request
	if fake.put != nil {
		return fake.put(request)
	}
	return fake.result, fake.err
}

func TestPutProfile_CompoundCommandBuildsBothRecords(t *testing.T) {
	commands := &fakeCompoundProfileCommands{}
	commands.put = func(request pdscommands.CompoundPutCommandRequest) (pdscommands.CommandResult, error) {
		if len(request.Records) != 2 {
			t.Fatalf("records = %d, want 2", len(request.Records))
		}
		bsky, err := request.Records[0].BuildRecord(pdscommands.AuthoritativeRecord{
			URI: request.Records[0].URI, CID: "bafy-old-bsky",
			Record: json.RawMessage(`{"$type":"app.bsky.actor.profile","displayName":"Before","labels":{"values":[]},"futureCount":9007199254740993}`),
		})
		if err != nil {
			t.Fatal(err)
		}
		craftsky, err := request.Records[1].BuildRecord(pdscommands.AuthoritativeRecord{
			URI: request.Records[1].URI, CID: "bafy-old-craftsky",
			Record: json.RawMessage(`{"$type":"social.craftsky.actor.profile","crafts":["sewing"],"futureExtension":{"counter":9007199254740993}}`),
		})
		if err != nil {
			t.Fatal(err)
		}
		if !strings.Contains(string(bsky), "9007199254740993") || !strings.Contains(string(craftsky), `"futureExtension":{"counter":9007199254740993}`) {
			t.Fatal("profile edit lost unknown data or integer precision")
		}
		var bskyBody map[string]any
		if err := json.Unmarshal(bsky, &bskyBody); err != nil {
			t.Fatal(err)
		}
		if bskyBody["displayName"] != "After" || bskyBody["labels"] == nil {
			t.Fatalf("Bluesky record = %#v", bskyBody)
		}
		var craftskyBody map[string]any
		if err := json.Unmarshal(craftsky, &craftskyBody); err != nil {
			t.Fatal(err)
		}
		crafts, _ := craftskyBody["crafts"].([]any)
		if len(crafts) != 1 || crafts[0] != "quilting" {
			t.Fatalf("CraftSky record = %#v", craftskyBody)
		}
		terminal, err := request.Accepted([]pdscommands.AuthoritativeRecord{
			{URI: request.Records[0].URI, CID: "bafy-new-bsky", Record: bsky},
			{URI: request.Records[1].URI, CID: "bafy-new-craftsky", Record: craftsky},
		})
		return pdscommands.CommandResult{TerminalResult: terminal}, err
	}
	pds := &fakePDSForPut{
		getBsky: func() (map[string]any, error) {
			t.Fatal("legacy profile reader was called")
			return nil, nil
		},
		putBsky: func(map[string]any) error {
			t.Fatal("legacy Bluesky writer was called")
			return nil
		},
		putCraftsky: func(map[string]any) error {
			t.Fatal("legacy CraftSky writer was called")
			return nil
		},
	}
	handler := newPutHandler(t, &fakeStore{}, pds, fakeResolver{handleFor: "alice.example"}, commands)
	request := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(`{"displayName":"After","crafts":["quilting"]}`))
	request.Header.Set("Idempotency-Key", "018f4d5c-7a61-7d40-a1a2-aaaaaaaaaaad")
	request = request.WithContext(middleware.WithDID(request.Context(), "did:plc:me"))
	response := httptest.NewRecorder()

	handler.ServeHTTP(response, request)

	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, body = %s", response.Code, response.Body.String())
	}
	var body api.ProfileResponse
	if err := json.Unmarshal(response.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if body.DisplayName == nil || *body.DisplayName != "After" || body.Handle != "alice.example" {
		t.Fatalf("response = %+v", body)
	}
	if !body.IsCraftskyProfile {
		t.Fatal("accepted profile response must identify the written CraftSky record")
	}
	if commands.request.Records[0].URI != "at://did:plc:me/app.bsky.actor.profile/self" ||
		commands.request.Records[1].URI != "at://did:plc:me/social.craftsky.actor.profile/self" {
		t.Fatalf("ordered URIs = %s, %s", commands.request.Records[0].URI, commands.request.Records[1].URI)
	}
}

func TestPutProfile_HappyPathMergesBlueskyExtras(t *testing.T) {
	t.Parallel()
	captured := map[string]any{}
	var capturedCraftsky map[string]any
	pds := &fakePDSForPut{
		getBsky: func() (map[string]any, error) {
			return map[string]any{
				"displayName": "old",
				"pronouns":    "he/him",
				"labels":      map[string]any{"values": []any{}},
				"avatar": map[string]any{
					"$type":    "blob",
					"ref":      map[string]any{"$link": "bafav"},
					"mimeType": "image/jpeg",
					"size":     1,
				},
			}, nil
		},
		putBsky: func(body map[string]any) error {
			for k, v := range body {
				captured[k] = v
			}
			return nil
		},
		putCraftsky: func(body map[string]any) error {
			capturedCraftsky = body
			return nil
		},
	}
	row := &api.ProfileRow{DID: "did:plc:me", Crafts: []string{"sewing"}, CreatedAt: time.Now()}
	h := newPutHandler(t,
		&fakeStore{row: row},
		pds,
		fakeResolver{handleFor: "alice.example"},
	)
	body := `{"displayName":"new","pronouns":"they/them","crafts":["sewing","quilting"]}`
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(body))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)

	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d body = %s", rr.Code, rr.Body.String())
	}
	if captured["displayName"] != "new" {
		t.Errorf("bluesky displayName = %v", captured["displayName"])
	}
	if _, ok := captured["avatar"]; !ok {
		t.Error("avatar must be preserved from existing record")
	}
	if captured["pronouns"] != "they/them" {
		t.Errorf("bluesky pronouns = %v", captured["pronouns"])
	}
	if _, ok := captured["labels"]; !ok {
		t.Error("unrelated Bluesky field must be preserved")
	}
	if len(capturedCraftsky) != 2 || capturedCraftsky["$type"] != "social.craftsky.actor.profile" {
		t.Fatalf("Craftsky profile body changed: %#v", capturedCraftsky)
	}
	if _, ok := capturedCraftsky["pronouns"]; ok {
		t.Fatalf("Craftsky profile contains pronouns: %#v", capturedCraftsky)
	}
	var resp api.ProfileResponse
	if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
		t.Fatal(err)
	}
	if resp.Pronouns == nil || *resp.Pronouns != "they/them" {
		t.Fatalf("response pronouns = %v", resp.Pronouns)
	}
	if !resp.IsCraftskyProfile {
		t.Fatal("successful profile update must identify the written CraftSky record")
	}
}

func TestPutProfile_NullPronounsClearsBlueskyField(t *testing.T) {
	t.Parallel()
	var captured map[string]any
	pds := &fakePDSForPut{
		getBsky: func() (map[string]any, error) {
			return map[string]any{"pronouns": "she/her", "labels": "preserve-me"}, nil
		},
		putBsky: func(body map[string]any) error {
			captured = body
			return nil
		},
		putCraftsky: func(_ map[string]any) error { return nil },
	}
	h := newPutHandler(t, &fakeStore{}, pds, fakeResolver{handleFor: "alice.example"})
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(`{"pronouns":null}`))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d body = %s", rr.Code, rr.Body.String())
	}
	if _, ok := captured["pronouns"]; ok {
		t.Fatalf("pronouns should be cleared: %#v", captured)
	}
	if captured["labels"] != "preserve-me" {
		t.Fatalf("unrelated field not preserved: %#v", captured)
	}
	var body map[string]any
	if err := json.Unmarshal(rr.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if _, ok := body["pronouns"]; ok {
		t.Fatalf("cleared pronouns present in response: %s", rr.Body.String())
	}
}

func TestPutProfile_ReplacesAvatarAndBanner(t *testing.T) {
	t.Parallel()
	captured := map[string]any{}
	pds := &fakePDSForPut{
		getBsky: func() (map[string]any, error) {
			return map[string]any{
				"avatar": map[string]any{"ref": map[string]any{"$link": "old-avatar"}, "mimeType": "image/jpeg", "size": 1},
				"banner": map[string]any{"ref": map[string]any{"$link": "old-banner"}, "mimeType": "image/jpeg", "size": 1},
			}, nil
		},
		putBsky: func(body map[string]any) error {
			for k, v := range body {
				captured[k] = v
			}
			return nil
		},
		putCraftsky: func(_ map[string]any) error { return nil },
	}
	oldAvatarCID, oldAvatarMIME := "old-avatar", "image/jpeg"
	oldBannerCID, oldBannerMIME := "old-banner", "image/jpeg"
	h := newPutHandler(t, &fakeStore{row: &api.ProfileRow{
		DID: "did:plc:me", CreatedAt: time.Now(),
		AvatarCID: &oldAvatarCID, AvatarMime: &oldAvatarMIME,
		BannerCID: &oldBannerCID, BannerMime: &oldBannerMIME,
	}}, pds, fakeResolver{handleFor: "alice.example"})
	body := `{
		"avatar":{"$type":"blob","ref":{"$link":"new-avatar"},"mimeType":"image/jpeg","size":10},
		"banner":{"$type":"blob","ref":{"$link":"new-banner"},"mimeType":"image/png","size":20}
	}`
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(body))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d body = %s", rr.Code, rr.Body.String())
	}
	avatar := captured["avatar"].(map[string]any)
	if testBlobCID(avatar) != "new-avatar" {
		t.Fatalf("avatar = %+v", avatar)
	}
	banner := captured["banner"].(map[string]any)
	if testBlobCID(banner) != "new-banner" {
		t.Fatalf("banner = %+v", banner)
	}
	var resp api.ProfileResponse
	if err := json.Unmarshal(rr.Body.Bytes(), &resp); err != nil {
		t.Fatal(err)
	}
	if resp.Avatar == nil || !strings.Contains(*resp.Avatar, "old-avatar@jpeg") {
		t.Fatalf("response avatar = %v", resp.Avatar)
	}
	if resp.Banner == nil || !strings.Contains(*resp.Banner, "old-banner@jpeg") {
		t.Fatalf("response banner = %v", resp.Banner)
	}

}

func testBlobCID(blob map[string]any) string {
	ref, _ := blob["ref"].(map[string]any)
	link, _ := ref["$link"].(string)
	return link
}

func TestPutProfile_ClearsAvatarWithNull(t *testing.T) {
	t.Parallel()
	captured := map[string]any{}
	pds := &fakePDSForPut{
		getBsky: func() (map[string]any, error) {
			return map[string]any{
				"avatar": map[string]any{"ref": map[string]any{"$link": "old-avatar"}, "mimeType": "image/jpeg", "size": 1},
				"banner": map[string]any{"ref": map[string]any{"$link": "old-banner"}, "mimeType": "image/jpeg", "size": 1},
			}, nil
		},
		putBsky: func(body map[string]any) error {
			for k, v := range body {
				captured[k] = v
			}
			return nil
		},
		putCraftsky: func(_ map[string]any) error { return nil },
	}
	h := newPutHandler(t, &fakeStore{row: &api.ProfileRow{DID: "did:plc:me", CreatedAt: time.Now()}}, pds, fakeResolver{handleFor: "alice.example"})
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(`{"avatar":null}`))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("status = %d body = %s", rr.Code, rr.Body.String())
	}
	if _, ok := captured["avatar"]; ok {
		t.Fatalf("avatar should be cleared: %+v", captured)
	}
	if _, ok := captured["banner"]; !ok {
		t.Fatalf("banner should be preserved: %+v", captured)
	}
}

func TestPutProfile_RejectsOversizeAvatarBeforePDSCommand(t *testing.T) {
	t.Parallel()
	commands := &fakeCompoundProfileCommands{}
	h := newPutHandler(t, &fakeStore{}, &fakePDSForPut{}, fakeResolver{}, commands)
	body := `{"avatar":{"$type":"blob","ref":{"$link":"bafavatar"},"mimeType":"image/jpeg","size":1371384}}`
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(body))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnprocessableEntity {
		t.Fatalf("status = %d, body = %s", rr.Code, rr.Body.String())
	}
	var env envelope.Error
	if err := json.Unmarshal(rr.Body.Bytes(), &env); err != nil {
		t.Fatal(err)
	}
	if env.Error != "validation_failed" || env.Fields["avatar.size"] != "must be <= 1000000 bytes" || env.Message != "Profile images must be JPEG or PNG and no larger than 1 MB." {
		t.Fatalf("unexpected error: %+v", env)
	}
	if commands.request.Owner != "" {
		t.Fatal("invalid avatar reached PDS command executor")
	}
}

func TestPutProfile_RejectsMalformedAvatarBlob(t *testing.T) {
	t.Parallel()
	pds := &fakePDSForPut{}
	h := newPutHandler(t, &fakeStore{}, pds, fakeResolver{})
	body := `{"avatar":{"ref":{"$link":"x"}}}`
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(body))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusUnprocessableEntity {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "validation_failed" {
		t.Errorf("code = %q", env.Error)
	}
	if env.Fields["avatar.mimeType"] == "" || env.Fields["avatar.size"] == "" {
		t.Errorf("fields = %v", env.Fields)
	}
}

func TestPutProfile_WriteFailureCannotLeavePartialChange(t *testing.T) {
	t.Parallel()
	bskyWrites := 0
	pds := &fakePDSForPut{
		getBsky: func() (map[string]any, error) { return map[string]any{}, nil },
		putBsky: func(_ map[string]any) error {
			bskyWrites++
			return nil
		},
		putCraftsky: func(_ map[string]any) error { return errors.New("pds down") },
	}
	row := &api.ProfileRow{DID: "did:plc:me", Crafts: []string{}, CreatedAt: time.Now()}
	commands := &fakeCompoundProfileCommands{result: pdscommands.CommandResult{
		TerminalResult: pdscommands.TerminalResult{
			State: pdscommands.CommandRejected, HTTPStatus: http.StatusBadGateway,
			ResponseBody: json.RawMessage(`{"error":"pds_write_failed","message":"profile write failed"}`),
		},
	}}
	h := newPutHandler(t,
		&fakeStore{row: row},
		pds,
		fakeResolver{handleFor: "alice.example"},
		commands,
	)
	body := `{"displayName":"x"}`
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(body))
	req.Header.Set("Idempotency-Key", "018f4d5c-7a61-7d40-a1a2-aaaaaaaaaaab")
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadGateway {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "pds_write_failed" {
		t.Errorf("code = %q", env.Error)
	}
	if bskyWrites != 0 {
		t.Fatalf("bluesky writes = %d, want no partial profile mutation", bskyWrites)
	}
	if commands.request.OperationKey != uuid.MustParse("018f4d5c-7a61-7d40-a1a2-aaaaaaaaaaab") || len(commands.request.Records) != 2 {
		t.Fatalf("compound request = %+v", commands.request)
	}
}

func TestPutProfile_PDSSessionExpiredReturns401InsteadOfPartial(t *testing.T) {
	t.Parallel()
	pds := &fakePDSForPut{
		getBsky:     func() (map[string]any, error) { return map[string]any{}, nil },
		putBsky:     func(_ map[string]any) error { return nil },
		putCraftsky: func(_ map[string]any) error { return auth.ErrPDSSessionExpired },
	}
	row := &api.ProfileRow{DID: "did:plc:me", Crafts: []string{}, CreatedAt: time.Now()}
	h := newPutHandler(t, &fakeStore{row: row}, pds, fakeResolver{handleFor: "alice.example"})
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(`{"displayName":"x"}`))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)

	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, body = %s", rr.Code, rr.Body.String())
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "pds_session_expired" {
		t.Errorf("code = %q", env.Error)
	}
	if env.Fields != nil {
		t.Errorf("fields = %v, want omitted", env.Fields)
	}
}

func TestPutProfile_BothFailsReturns502(t *testing.T) {
	t.Parallel()
	boom := errors.New("boom")
	pds := &fakePDSForPut{
		getBsky:     func() (map[string]any, error) { return map[string]any{}, nil },
		putBsky:     func(_ map[string]any) error { return boom },
		putCraftsky: func(_ map[string]any) error { return boom },
	}
	row := &api.ProfileRow{DID: "did:plc:me", Crafts: []string{}, CreatedAt: time.Now()}
	h := newPutHandler(t, &fakeStore{row: row}, pds, fakeResolver{handleFor: "alice.example"})
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(`{"displayName":"x"}`))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadGateway {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "pds_write_failed" {
		t.Errorf("code = %q", env.Error)
	}
}

func TestPutProfile_ReadBeforeWriteFailure(t *testing.T) {
	t.Parallel()
	pds := &fakePDSForPut{
		getBsky: func() (map[string]any, error) { return nil, errors.New("pds down") },
	}
	row := &api.ProfileRow{DID: "did:plc:me", Crafts: []string{}, CreatedAt: time.Now()}
	h := newPutHandler(t, &fakeStore{row: row}, pds, fakeResolver{handleFor: "alice.example"})
	req := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(`{"displayName":"x"}`))
	req = req.WithContext(middleware.WithDID(req.Context(), "did:plc:me"))
	rr := httptest.NewRecorder()
	h.ServeHTTP(rr, req)
	if rr.Code != http.StatusBadGateway {
		t.Fatalf("status = %d", rr.Code)
	}
	var env envelope.Error
	_ = json.Unmarshal(rr.Body.Bytes(), &env)
	if env.Error != "pds_read_failed" {
		t.Errorf("code = %q", env.Error)
	}
}

func TestPutIndependentProfileOnlyTargetsCraftSky(t *testing.T) {
	commands := &fakeCompoundProfileCommands{}
	commands.put = func(request pdscommands.CompoundPutCommandRequest) (pdscommands.CommandResult, error) {
		if len(request.Records) != 2 || !request.Records[0].ReadOnly || request.Records[1].ReadOnly || request.Records[1].URI.Collection() != "social.craftsky.actor.profile" {
			t.Fatalf("unexpected write targets: %+v", request.Records)
		}
		current := []pdscommands.AuthoritativeRecord{
			{URI: request.Records[0].URI, CID: "source", Record: json.RawMessage(`{"$type":"app.bsky.actor.profile","displayName":"Blue","links":[]}`)},
			{URI: request.Records[1].URI, CID: "old", Record: json.RawMessage(`{"$type":"social.craftsky.actor.profile","crafts":[]}`)},
		}
		desired, err := request.BuildRecords(current)
		if err != nil {
			t.Fatal(err)
		}
		if !bytes.Equal(desired[0], current[0].Record) {
			t.Fatal("Bluesky source changed")
		}
		current[1].Record = desired[1]
		current[1].CID = "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"
		terminal, err := request.Accepted(current)
		return pdscommands.CommandResult{TerminalResult: terminal}, err
	}
	handler := newPutHandler(t, &fakeStore{}, &fakePDSForPut{}, fakeResolver{handleFor: "alice.example"}, commands)
	request := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(`{"syncBluesky":false,"blueskyCid":"source","displayName":"Maker","links":[{"url":"https://example.com/","rkey":"3m5abc2345672","createdAt":"2026-10-27T12:00:00Z"}]}`))
	request.Header.Set("Idempotency-Key", "018f4d5c-7a61-7d40-a1a2-aaaaaaaaaaad")
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, request.WithContext(middleware.WithDID(request.Context(), "did:plc:me")))
	var saved api.ProfileResponse
	if response.Code != http.StatusOK || json.Unmarshal(response.Body.Bytes(), &saved) != nil || saved.SyncBluesky == nil || *saved.SyncBluesky || len(saved.Links) != 1 || saved.DisplayName == nil || *saved.DisplayName != "Maker" {
		t.Fatalf("unexpected save response: %d %s", response.Code, response.Body)
	}
}

func TestLegacyProfileSaveRespectsStoredMode(t *testing.T) {
	for _, tc := range []struct{ name, mode, body, want string }{
		{"onboarding", "false", `{"displayName":"Maker","crafts":[]}`, "Maker"},
		{"independent links", "false", `{"displayName":"Maker","links":[{"url":"https://example.com/","rkey":"3m5abc2345672","createdAt":"2026-10-27T12:00:00Z"}],"removedLinks":[{"uri":"at://did:plc:me/app.bsky.actor.link/3m5abc2345673","cid":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"}]}`, "Maker"},
		{"remove inline link", "false", `{"displayName":"Maker","links":[],"removedLinks":[{"uri":"at://did:plc:me/social.craftsky.actor.profile/3m5abc2345672","cid":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"}]}`, "Maker"},
		{"one-way sync", "true", `{"displayName":"Stale","links":[],"crafts":["quilting"]}`, "Blue"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			commands := &fakeCompoundProfileCommands{}
			commands.put = func(req pdscommands.CompoundPutCommandRequest) (pdscommands.CommandResult, error) {
				if req.BuildRecords == nil {
					t.Fatal("legacy save must check the stable snapshot")
				}
				current := make([]pdscommands.AuthoritativeRecord, len(req.Records))
				for i, record := range req.Records {
					current[i].URI = record.URI
				}
				if tc.name == "remove inline link" && len(current) != 2 {
					t.Fatal("inline removal became a PDS target")
				}
				if tc.name != "onboarding" {
					current[0].CID = "blue"
					current[0].Record = json.RawMessage(`{"$type":"app.bsky.actor.profile","displayName":"Blue"}`)
				}
				current[1].CID = "old"
				current[1].Record = json.RawMessage(`{"$type":"social.craftsky.actor.profile","crafts":[],"syncBluesky":` + tc.mode + `,"extra":"keep"}`)
				if len(current) > 3 {
					current[3].CID = "existing"
					current[3].Record = json.RawMessage(`{"$type":"app.bsky.actor.link","url":"https://example.com/"}`)
				}
				desired, err := req.BuildRecords(current)
				if err != nil {
					t.Fatal(err)
				}
				for i, record := range current {
					if i != 1 && !bytes.Equal(desired[i], record.Record) {
						t.Fatalf("changed %s", record.URI)
					}
				}
				if tc.name == "one-way sync" && !bytes.Contains(desired[1], []byte(`"crafts":["quilting"]`)) {
					t.Fatal("lost crafts")
				}
				if !bytes.Contains(desired[1], []byte(`"extra":"keep"`)) {
					t.Fatal("lost unknown field")
				}
				current[1].Record = desired[1]
				current[1].CID = "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"
				terminal, err := req.Accepted(current)
				return pdscommands.CommandResult{TerminalResult: terminal}, err
			}
			handler := newPutHandler(t, &fakeStore{}, &fakePDSForPut{}, fakeResolver{handleFor: "alice.example"}, commands)
			r := httptest.NewRequest(http.MethodPut, "/v1/profiles/me", strings.NewReader(tc.body))
			r.Header.Set("Idempotency-Key", "018f4d5c-7a61-7d40-a1a2-aaaaaaaaaaad")
			w := httptest.NewRecorder()
			handler.ServeHTTP(w, r.WithContext(middleware.WithDID(r.Context(), "did:plc:me")))
			var saved api.ProfileResponse
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &saved) != nil || saved.SyncBluesky == nil || *saved.SyncBluesky != (tc.mode == "true") || saved.DisplayName == nil || *saved.DisplayName != tc.want || (tc.name == "independent links" && len(saved.Links) != 1) {
				t.Fatalf("save: %d %s", w.Code, w.Body)
			}
			if tc.name == "independent links" && (len(saved.EditableLinks) != 1 || saved.EditableLinks[0].URI.RecordKey() != "3m5abc2345672" || saved.Links[0].URI.RecordKey() != "self") {
				t.Fatal("legacy editor key or public URI lost")
			}
		})
	}
}
