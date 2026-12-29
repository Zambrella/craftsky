package api

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/atclient"
	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/blueskycrosspostdb"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/testdb"
)

const (
	blueskyTestOwner = syntax.DID("did:plc:blueskyprojectowner")
	blueskyTestCover = "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"
	blueskyTestKey   = "3ljzfc7ntw22a"
)

func TestBlueskyCrossPostRequestValidation(t *testing.T) {
	project := &Project{Common: ProjectCommon{CraftType: ProjectCraftTypeKnitting}}
	tests := []struct {
		name      string
		text      string
		facets    string
		sponsored bool
		project   *Project
		wantError bool
	}{
		{name: "card only", project: project},
		{name: "regular post", wantError: true},
		{name: "300 graphemes", project: project, text: strings.Repeat("🇬🇧", 300)},
		{name: "301 graphemes", project: project, text: strings.Repeat("a", 301), wantError: true},
		{name: "over 3000 bytes", project: project, text: "a" + strings.Repeat("\u0301", 1500), wantError: true},
		{name: "sponsored", project: project, text: "Sponsored", sponsored: true},
		{name: "missing disclosure", project: project, text: "Missing", sponsored: true, wantError: true},
		{name: "facet on UTF-8 boundaries", project: project, text: "é #craft", facets: `[{"index":{"byteStart":3,"byteEnd":9},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"craft"}]}]`},
		{name: "facet splits UTF-8", project: project, text: "é #craft", facets: `[{"index":{"byteStart":1,"byteEnd":9},"features":[{"$type":"app.bsky.richtext.facet#tag","tag":"craft"}]}]`, wantError: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			fields := map[string]string{}
			validateBlueskyCrossPost(fields, PostCreateRequest{Project: tt.project, Sponsored: tt.sponsored,
				BlueskyCrossPost: &BlueskyCrossPostIntent{Text: tt.text, Facets: json.RawMessage(tt.facets)}})
			if (len(fields) != 0) != tt.wantError {
				t.Fatalf("validation fields %v, want error %t", fields, tt.wantError)
			}
		})
	}
	_, err := DecodePostCreate(strings.NewReader(`{"text":"project","sponsored":false,"blueskyCrossPost":{}}`))
	if err == nil {
		t.Fatal("omitting the caption field is distinct from intentionally empty text")
	}
}

func TestBlueskyCrossPostCardUsesAcceptedIdentity(t *testing.T) {
	for _, tt := range []struct {
		name      string
		size      int
		mime      string
		withCover bool
	}{
		{name: "max size", size: 1000000, mime: "image/webp", withCover: true},
		{name: "oversize", size: 1000001, mime: "image/webp"},
		{name: "unsupported type", size: 1, mime: "image/gif"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			accepted := blueskyAcceptedFixture(tt.size, tt.mime)
			card, err := blueskyProjectCard(blueskyTestOwner, accepted)
			if err != nil {
				t.Fatal(err)
			}
			if card.URI != "https://app.craftsky.social/posts/"+blueskyTestOwner.String()+"/"+blueskyTestKey ||
				card.Title != "Shawl" || card.Description != "Accepted project description" || (card.Cover != nil) != tt.withCover {
				t.Fatalf("incorrect card: %+v", card)
			}
			if _, err := blueskyProjectCard("did:plc:someoneelse", accepted); err == nil {
				t.Fatal("record owned by another DID was accepted")
			}
		})
	}
}

type blueskyAppendFunc func(context.Context, pdscommands.AppendCommandRequest) (pdscommands.CommandResult, error)

func (f blueskyAppendFunc) Execute(ctx context.Context, req pdscommands.AppendCommandRequest) (pdscommands.CommandResult, error) {
	return f(ctx, req)
}

func TestBlueskyCrossPostDurableAttempt(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := t.Context()
	testdb.InsertActiveOwners(t, pool, blueskyTestOwner)
	if _, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,record_cid) VALUES($1,'synthetic-profile')`, blueskyTestOwner); err != nil {
		t.Fatal(err)
	}
	fence, err := ownerlifecycle.NewFencer(pool, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	owners, err := ownerlifecycle.NewStore(pool, fence, time.Now)
	if err != nil {
		t.Fatal(err)
	}
	sessions := &blueskyTestSessions{owners: owners, granted: true}
	var upstream http.RoundTripper
	service := ProjectBlueskyService{receipts: blueskycrosspostdb.New(pool), owners: owners, sessions: sessions, timeout: 5 * time.Second,
		newClient: func(*oauth.ClientSession) (*atclient.APIClient, error) {
			return &atclient.APIClient{Host: "https://pds.example", Client: &http.Client{Transport: upstream}}, nil
		}}
	accepted := blueskyAcceptedFixture(1000000, "image/webp")
	var calls atomic.Int32
	respond := func(status int, body string, wantCover bool) http.RoundTripper {
		return chatServiceTransport(func(r *http.Request) (*http.Response, error) {
			calls.Add(1)
			var request struct {
				Repo       syntax.DID
				Collection string
				Record     struct {
					Text      string
					CreatedAt string
					Embed     struct {
						Type     string `json:"$type"`
						External ExternalEmbedRequest
					}
				}
			}
			if r.Method != http.MethodPost || r.URL.Path != "/xrpc/com.atproto.repo.createRecord" {
				return nil, errors.New("unexpected PDS operation")
			}
			if err := json.NewDecoder(r.Body).Decode(&request); err != nil {
				return nil, err
			}
			if request.Repo != blueskyTestOwner || request.Collection != BlueskyPostCollection || request.Record.Text != "caption-canary" ||
				request.Record.Embed.Type != "app.bsky.embed.external" || request.Record.Embed.External.Title != "Shawl" ||
				request.Record.Embed.External.URI != "https://app.craftsky.social/posts/"+blueskyTestOwner.String()+"/"+blueskyTestKey ||
				(request.Record.Embed.External.Thumb != nil) != wantCover {
				t.Errorf("unexpected cross-post record: %+v", request)
			}
			if _, err := time.Parse(time.RFC3339Nano, request.Record.CreatedAt); err != nil {
				t.Errorf("invalid createdAt: %v", err)
			}
			return &http.Response{StatusCode: status, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(body)), Request: r}, nil
		})
	}
	success := fmt.Sprintf(`{"uri":"at://%s/app.bsky.feed.post/%s","cid":"%s"}`, blueskyTestOwner, blueskyTestKey, blueskyTestCover)
	t.Run("fresh project before projection and routine review", func(t *testing.T) {
		started, release := make(chan struct{}), make(chan struct{})
		defer close(release)
		upstream = chatServiceTransport(func(r *http.Request) (*http.Response, error) {
			close(started)
			select {
			case <-release:
			case <-r.Context().Done():
				return nil, r.Context().Err()
			}
			return respond(http.StatusOK, success, true).RoundTrip(r)
		})
		attempt := reserveBlueskyFixture(t, pool, &service, accepted)
		replay := attempt
		replay.Reservation = BlueskyCrossPostReservation{}
		if got := service.Publish(ctx, replay); got.Status != blueskyInFlight || calls.Load() != 0 {
			t.Fatalf("duplicate gained dispatch authority: %+v, calls=%d", got, calls.Load())
		}
		finished := make(chan BlueskyCrossPostResult, 1)
		go func() { finished <- service.Publish(ctx, attempt) }()
		select {
		case <-started:
		case got := <-finished:
			t.Fatalf("finished before sending: %+v", got)
		}
		otherProcess := service
		if got := otherProcess.Publish(ctx, replay); got.Status != blueskyInFlight || calls.Load() != 0 {
			t.Fatalf("concurrent replay gained dispatch authority: %+v, calls=%d", got, calls.Load())
		}
		release <- struct{}{}
		if got := <-finished; got.Status != blueskyPosted || calls.Load() != 1 {
			t.Fatalf("initial attempt was not acknowledged: %+v, calls=%d", got, calls.Load())
		}
		if got := otherProcess.Publish(ctx, replay); got.Status != blueskyPosted || calls.Load() != 1 {
			t.Fatalf("replay lost the receipt or wrote again: %+v, calls=%d", got, calls.Load())
		}
	})
	t.Run("unknown PDS outcome cannot dispatch", func(t *testing.T) {
		upstream = respond(http.StatusOK, success, true)
		before := calls.Load()
		attempt := reserveBlueskyFixture(t, pool, &service, accepted)
		pending := pdscommands.CommandResult{
			TerminalResult:    pdscommands.TerminalResult{State: pdscommands.CommandAmbiguous},
			RetryAfterSeconds: 1,
		}
		projectBlueskyCommandResult(ctx, pending, &service, attempt)
		if calls.Load() != before {
			t.Fatal("unknown PDS outcome allowed a share")
		}
	})
	t.Run("handler shares once while indexing and returns saved outcome on replay", func(t *testing.T) {
		upstream = respond(http.StatusOK, success, false)
		before := calls.Load()
		key, id := uuid.New(), uuid.New()
		var ready pdscommands.TerminalResult
		commands := blueskyAppendFunc(func(ctx context.Context, req pdscommands.AppendCommandRequest) (pdscommands.CommandResult, error) {
			if req.OperationKey != key {
				t.Fatalf("unexpected operation key %s", req.OperationKey)
			}
			if ready.State == pdscommands.CommandAccepted {
				return pdscommands.CommandResult{TerminalResult: ready}, nil
			}
			// Run the handler's acceptance hooks once, then simulate a lagging index.
			record := accepted
			var err error
			record.Record, err = req.BuildRecord(time.Now().UTC())
			if err != nil {
				t.Fatal(err)
			}
			ready, err = req.Accepted(record)
			if err != nil {
				t.Fatal(err)
			}
			err = pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
				if err := insertBlueskyAcceptedCommand(ctx, tx, id, key); err != nil {
					return err
				}
				return req.FinalizeAccepted(ctx, tx, pdscommands.PreparedCommand{ID: id}, record)
			})
			if err != nil {
				t.Fatal(err)
			}
			return pdscommands.CommandResult{
				TerminalResult:       pdscommands.TerminalResult{State: pdscommands.CommandAmbiguous},
				AcceptedPendingIndex: true, RetryAfterSeconds: 1,
			}, nil
		})
		handler := CreatePostHandler(NewPostStore(pool), nil, fixedHandleResolver{blueskyTestOwner.String(): "alice.example"},
			DefaultMediaLimits(), slog.Default(), CreatePostHandlerOptions{Commands: commands, Bluesky: &service})
		requestCtx := middleware.WithDID(ctx, blueskyTestOwner)
		requestCtx = middleware.WithOwnerGeneration(requestCtx, 1)
		requestCtx = middleware.WithOAuthSessionID(requestCtx, "synthetic-parent")
		submit := func() *httptest.ResponseRecorder {
			const body = `{"text":"Finished shawl","sponsored":false,
				"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting","title":"Shawl"}},
				"blueskyCrossPost":{"text":"caption-canary"}}`
			req := httptest.NewRequestWithContext(requestCtx, http.MethodPost, "/v1/posts", strings.NewReader(body))
			req.Header.Set("Idempotency-Key", key.String())
			resp := httptest.NewRecorder()
			handler.ServeHTTP(resp, req)
			return resp
		}
		first := submit()
		if first.Code != http.StatusAccepted || first.Header().Get("Retry-After") != "1" || calls.Load() != before+1 {
			t.Fatalf("pending: HTTP %d %s, writes=%d", first.Code, first.Body, calls.Load()-before)
		}
		replay := submit()
		var result struct {
			URI   syntax.ATURI           `json:"uri"`
			Share BlueskyCrossPostResult `json:"blueskyCrossPost"`
		}
		if err := json.Unmarshal(replay.Body.Bytes(), &result); err != nil {
			t.Fatal(err)
		}
		if replay.Code != http.StatusCreated || result.URI != accepted.URI || result.Share.Status != blueskyPosted || calls.Load() != before+1 {
			t.Fatalf("replay: HTTP %d %s, writes=%d", replay.Code, replay.Body, calls.Load()-before)
		}
	})
	t.Run("guest opt-out allows an explicit share and still requires sign-in", func(t *testing.T) {
		upstream = respond(http.StatusOK, success, true)
		attempt := reserveBlueskyFixture(t, pool, &service, accepted)
		if _, err := pool.Exec(ctx, `INSERT INTO bluesky_profiles(did,record_cid,guest_visibility_hidden,
			guest_visibility_revision,guest_visibility_record_cid,guest_visibility_evidence)
			VALUES($1,'synthetic-profile',true,$2,'synthetic-profile','source')`, blueskyTestOwner, blueskyTestKey); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() {
			if _, err := pool.Exec(ctx, `DELETE FROM bluesky_profiles WHERE did=$1`, blueskyTestOwner); err != nil {
				t.Error(err)
			}
		})
		before := calls.Load()
		if got := service.Publish(ctx, attempt); got.Status != blueskyPosted || calls.Load() != before+1 {
			t.Fatalf("guest opt-out prevented confirmed share: %+v, calls=%d", got, calls.Load()-before)
		}
		public := NewPublicPageStore(pool, nil, nil, nil)
		if _, err := public.PublicPost(ctx, blueskyTestOwner, blueskyTestKey); !errors.Is(err, ErrPublicAuthenticationRequired) {
			t.Fatalf("guest read after cross-post = %v, want sign-in required", err)
		}
	})
	t.Run("oversized cover", func(t *testing.T) {
		media := &testBlueskyMedia{t: t}
		svc := service
		svc.covers = media
		svc.blobs = func(_ context.Context, did syntax.DID, session string) (BlobEffectExecutor, error) {
			if did != blueskyTestOwner || session != "synthetic-parent" {
				t.Fatal("wrong upload session")
			}
			return media, nil
		}
		large := blueskyAcceptedFixture(1772247, "image/jpeg")
		publish := func(wantCover bool) {
			t.Helper()
			upstream = chatServiceTransport(func(r *http.Request) (*http.Response, error) {
				raw, err := io.ReadAll(r.Body)
				if err != nil {
					return nil, err
				}
				if wantCover && (media.cid == "" || !bytes.Contains(raw, []byte(media.cid)) || bytes.Contains(raw, []byte(blueskyTestCover))) {
					t.Fatal("record missing derivative CID or retained original")
				}
				r.Body = io.NopCloser(bytes.NewReader(raw))
				return respond(http.StatusOK, success, wantCover).RoundTrip(r)
			})
			before := calls.Load()
			attempt := reserveBlueskyFixture(t, pool, &svc, large)
			if got := svc.Publish(ctx, attempt); got.Status != blueskyPosted || calls.Load() != before+1 {
				t.Fatalf("cross-post: %+v", got)
			}
		}
		publish(false) // unavailable source
		media.payload = testOversizedJPEG(t)
		media.failUpload = true
		publish(false)
		media.failUpload = false
		publish(true)
		if _, err := pool.Exec(ctx, `INSERT INTO image_scan_results(id,blob_cid,scanner_id,policy_version,corpus_version,state,completed_at)
 VALUES($1,$2,'fixture','1','1','match',now())`, uuid.New(), media.cid); err != nil {
			t.Fatal(err)
		}
		publish(false)
		if media.fetches != 4 || media.uploads != 2 {
			t.Fatalf("unexpected fetch/upload counts %d/%d", media.fetches, media.uploads)
		}
	})
	t.Run("known restricted cover falls back to text-only card", func(t *testing.T) {
		if _, err := pool.Exec(ctx, `INSERT INTO image_scan_results(id,blob_cid,scanner_id,policy_version,corpus_version,state,completed_at)
			VALUES($1,$2,'fixture','1','1','match',now())`, uuid.New(), blueskyTestCover); err != nil {
			t.Fatal(err)
		}
		upstream = respond(http.StatusOK, success, false)
		before := calls.Load()
		if got := service.Publish(ctx, reserveBlueskyFixture(t, pool, &service, accepted)); got.Status != blueskyPosted || calls.Load() != before+1 {
			t.Fatalf("restricted cover blocked eligible project: %+v, calls=%d", got, calls.Load()-before)
		}
	})
	t.Run("lost grant and moderation after acceptance", func(t *testing.T) {
		var logs bytes.Buffer
		observer := observability.New(observability.Config{Logger: slog.New(slog.NewJSONHandler(&logs, nil))})
		diagnosticCtx := observability.WithPrivateDiagnosticContext(observability.WithRequestObserver(ctx, observer), blueskyTestOwner, "")
		assertDiagnostic := func(stage, reason string) {
			t.Helper()
			output := logs.String()
			for _, field := range []string{`"operation":"project.bluesky_cross_post"`, `"failure_stage":"` + stage + `"`, `"failure_reason":"` + reason + `"`, `"result":"expected"`} {
				if !strings.Contains(output, field) {
					t.Errorf("missing %s from serialized diagnostic: %s", field, output)
				}
			}
			for _, canary := range []string{"caption-canary", "credential-canary", "Accepted project description", accepted.URI.String()} {
				if strings.Contains(output, canary) {
					t.Errorf("protected value %q leaked in serialized diagnostic", canary)
				}
			}
			logs.Reset()
		}
		attempt := reserveBlueskyFixture(t, pool, &service, accepted)
		sessions.granted = false
		before := calls.Load()
		if got := service.Publish(diagnosticCtx, attempt); got.Status != blueskyFailed || got.Reason != "permission_required" || calls.Load() != before {
			t.Fatalf("lost grant: %+v, calls=%d", got, calls.Load()-before)
		}
		assertDiagnostic("permission", "permission_required")
		sessions.granted = true
		attempt = reserveBlueskyFixture(t, pool, &service, accepted)
		originalClient := service.newClient
		service.newClient = func(session *oauth.ClientSession) (*atclient.APIClient, error) {
			if _, err := pool.Exec(ctx, `INSERT INTO moderation_outputs(id,source_did,subject_type,subject_did,subject_uri,subject_collection,subject_rkey,value,action)
				VALUES('bluesky-project-hidden','did:plc:fixture-labeler','post',$1,$2,'social.craftsky.feed.post',$3,'hide','apply')`, blueskyTestOwner, accepted.URI, blueskyTestKey); err != nil {
				return nil, err
			}
			return originalClient(session)
		}
		defer func() { service.newClient = originalClient }()
		if got := service.Publish(diagnosticCtx, attempt); got.Status != blueskyFailed || got.Reason != "project_restricted" || calls.Load() != before {
			t.Fatalf("post restriction confirmed during client setup: %+v, calls=%d", got, calls.Load()-before)
		}
		assertDiagnostic("visibility_policy", "project_restricted")
		if _, err := pool.Exec(ctx, `DELETE FROM moderation_outputs WHERE id='bluesky-project-hidden'`); err != nil {
			t.Fatal(err)
		}
	})
	t.Run("definite rejection and unknown receipt remain terminal", func(t *testing.T) {
		for _, tt := range []struct {
			code   int
			body   string
			status string
		}{
			{400, `{"error":"InvalidRequest","message":"provider-prose-canary"}`, blueskyFailed},
			{200, `{"uri":"at://did:plc:wrong/app.bsky.feed.post/3ljzfc7ntw22a","cid":"` + blueskyTestCover + `"}`, blueskyUnconfirmed},
			{503, `{}`, blueskyUnconfirmed},
		} {
			upstream = respond(tt.code, tt.body, false)
			attempt := reserveBlueskyFixture(t, pool, &service, accepted)
			before := calls.Load()
			var logs bytes.Buffer
			observer := observability.New(observability.Config{Logger: slog.New(slog.NewJSONHandler(&logs, nil))})
			primary := pdscommands.CommandResult{TerminalResult: pdscommands.TerminalResult{State: pdscommands.CommandAccepted,
				HTTPStatus: http.StatusCreated, ResponseBody: json.RawMessage(`{"uri":"confirmed"}`)}}
			result := projectBlueskyCommandResult(observability.WithRequestObserver(ctx, observer), primary, &service, attempt)
			if result.HTTPStatus != http.StatusCreated || !strings.Contains(string(result.ResponseBody), `"status":"`+tt.status+`"`) {
				t.Fatalf("unexpected combined result: %s", result.ResponseBody)
			}
			if !strings.Contains(logs.String(), "project.bluesky_cross_post") || strings.Contains(logs.String(), "provider-prose-canary") ||
				strings.Contains(logs.String(), "caption-canary") || strings.Contains(logs.String(), "Accepted project description") {
				t.Fatalf("unexpected diagnostic fields: %s", logs.String())
			}
			attempt.Reservation = BlueskyCrossPostReservation{}
			if got := service.Publish(ctx, attempt); got.Status != tt.status || calls.Load() != before+1 {
				t.Fatalf("definite or unknown result changed: %+v, calls=%d", got, calls.Load()-before)
			}
		}
	})
	t.Run("abandoned reservation never claims a second attempt", func(t *testing.T) {
		attempt := reserveBlueskyFixture(t, pool, &service, accepted)
		if _, err := pool.Exec(ctx, `UPDATE bluesky_cross_post_receipts SET attempt_deadline=now()-interval '1 second' WHERE command_id=$1`, attempt.Reservation.CommandID); err != nil {
			t.Fatal(err)
		}
		attempt.Reservation = BlueskyCrossPostReservation{}
		before := calls.Load()
		if got := service.Publish(ctx, attempt); got.Status != blueskyUnconfirmed || calls.Load() != before {
			t.Fatalf("abandoned write was retried: %+v, calls=%d", got, calls.Load()-before)
		}
	})
	t.Run("lost acknowledgement settles unconfirmed across requests", func(t *testing.T) {
		upstream = chatServiceTransport(func(r *http.Request) (*http.Response, error) {
			if _, err := io.Copy(io.Discard, r.Body); err != nil {
				return nil, err
			}
			calls.Add(1)
			return nil, context.DeadlineExceeded
		})
		before := calls.Load()
		attempt := reserveBlueskyFixture(t, pool, &service, accepted)
		if result := service.Publish(ctx, attempt); result.Status != blueskyUnconfirmed || calls.Load() != before+1 {
			t.Fatalf("lost acknowledgement: %+v, calls=%d", result, calls.Load()-before)
		}
		otherProcess := service
		attempt.Reservation = BlueskyCrossPostReservation{}
		if result := otherProcess.Publish(ctx, attempt); result.Status != blueskyUnconfirmed || calls.Load() != before+1 {
			t.Fatalf("replay of lost acknowledgement: %+v, calls=%d", result, calls.Load()-before)
		}
	})
	t.Run("optional receipt failure preserves primary acceptance", func(t *testing.T) {
		if _, err := pool.Exec(ctx, `ALTER TABLE bluesky_cross_post_receipts ADD CHECK (false) NOT VALID`); err != nil {
			t.Fatal(err)
		}
		id, key := uuid.New(), uuid.New()
		var reservation BlueskyCrossPostReservation
		err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
			if err := insertBlueskyAcceptedCommand(ctx, tx, id, key); err != nil {
				return err
			}
			reservation = reserveProjectBluesky(ctx, tx, &service, pdscommands.PreparedCommand{ID: id}, accepted)
			return nil
		})
		if err != nil || !reservation.unavailable || reservation.Token != uuid.Nil {
			t.Fatalf("receipt error prevented acceptance: reservation=%+v error=%v", reservation, err)
		}
		var state string
		if err := pool.QueryRow(ctx, `SELECT state FROM pds_commands WHERE id=$1`, id).Scan(&state); err != nil || state != "accepted" {
			t.Fatalf("primary acceptance was lost: %s %v", state, err)
		}
		before := calls.Load()
		observation := service.Publish(ctx, BlueskyCrossPostAttempt{Owner: blueskyTestOwner, OwnerGeneration: 1, OperationKey: key})
		if observation.Status != blueskyUnconfirmed || calls.Load() != before {
			t.Fatalf("missing receipt allowed a write: %+v, calls=%d", observation, calls.Load()-before)
		}
	})
}

type blueskyTestSessions struct {
	owners  *ownerlifecycle.Store
	granted bool
}

func (s *blueskyTestSessions) WithCapabilityEffect(ctx context.Context, expected []ownerlifecycle.ExpectedOwner, owner syntax.DID, sessionID string, required []string, operation auth.OAuthSessionOperation) error {
	if !s.granted {
		return fmt.Errorf("credential-canary: %w", auth.ErrPDSPermissionsRequired)
	}
	if owner != blueskyTestOwner || sessionID != "synthetic-parent" || len(required) != 1 || required[0] != "repo:app.bsky.feed.post?action=create" {
		return auth.ErrPDSPermissionsRequired
	}
	return s.owners.WithActiveEffectSessionAuth(ctx, expected, owner, sessionID, func(ctx context.Context, _ ownerlifecycle.Lifecycle) error {
		return operation(ctx, nil)
	})
}

func blueskyAcceptedFixture(size int, mime string) pdscommands.AuthoritativeRecord {
	return pdscommands.AuthoritativeRecord{
		URI: syntax.ATURI("at://" + blueskyTestOwner.String() + "/social.craftsky.feed.post/" + blueskyTestKey),
		CID: blueskyTestCover,
		Record: json.RawMessage(fmt.Sprintf(`{"text":"Accepted project description","project":{"common":{"title":"Shawl"}},
			"images":[{"image":{"$type":"blob","ref":{"$link":%q},"mimeType":%q,"size":%d}}]}`, blueskyTestCover, mime, size)),
	}
}

func reserveBlueskyFixture(t *testing.T, pool *pgxpool.Pool, service *ProjectBlueskyService, accepted pdscommands.AuthoritativeRecord) BlueskyCrossPostAttempt {
	t.Helper()
	ctx := t.Context()
	id, key := uuid.New(), uuid.New()
	var reservation BlueskyCrossPostReservation
	err := pgx.BeginFunc(ctx, pool, func(tx pgx.Tx) error {
		if err := insertBlueskyAcceptedCommand(ctx, tx, id, key); err != nil {
			return err
		}
		var err error
		reservation, err = service.Reserve(ctx, tx, id, accepted)
		return err
	})
	if err != nil || reservation.Token == uuid.Nil {
		t.Fatalf("reserve accepted write: %v", err)
	}
	return BlueskyCrossPostAttempt{Owner: blueskyTestOwner, OwnerGeneration: 1, OperationKey: key, SessionID: "synthetic-parent", Reservation: reservation,
		Intent: BlueskyCrossPostIntent{Text: "caption-canary"}}
}

func insertBlueskyAcceptedCommand(ctx context.Context, tx pgx.Tx, id, key uuid.UUID) error {
	_, err := tx.Exec(ctx, `INSERT INTO pds_commands(id,owner_did,owner_generation,operation_kind,operation_key,request_fingerprint_version,
		request_fingerprint,immutable_request,state,terminal_http_status,terminal_at,replay_expires_at)
		VALUES($1,$2,1,'post.create',$3,1,$4,'{}','accepted',201,now(),now()+interval '1 day')`, id, blueskyTestOwner, key, make([]byte, 32))
	return err
}
