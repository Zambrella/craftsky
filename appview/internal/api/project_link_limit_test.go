package api_test

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api"
)

type linkLimitRejectingPostStore struct{ fakePostStore }

func (*linkLimitRejectingPostStore) ValidateProjectLinks(context.Context, syntax.DID, string, json.RawMessage) error {
	return api.ErrProjectLinkLimit
}

func TestProjectLinkLimitLeavesReplyFacetsInOrdinaryReplyFlow(t *testing.T) {
	effects := &fakePostEffectState{}
	handler := api.CreatePostHandler(&linkLimitRejectingPostStore{}, newPDSEffectsFactory(effects), fakeResolver{handleFor: "alice.example"}, api.DefaultMediaLimits(), nilLogger())
	var text strings.Builder
	facets := make([]string, 0, 11)
	for i := range 11 {
		start := text.Len()
		text.WriteString("Project ")
		facets = append(facets, fmt.Sprintf(`{"index":{"byteStart":%d,"byteEnd":%d},"features":[{"$type":"app.bsky.richtext.facet#link","uri":"https://app.craftsky.social/posts/did:plc:bob/project-%d"}]}`, start, text.Len()-1, i))
	}
	body := fmt.Sprintf(`{"text":%q,"sponsored":false,"facets":[%s]`, strings.TrimSpace(text.String()), strings.Join(facets, ","))
	regular := httptest.NewRecorder()
	handler.ServeHTTP(regular, authedReq(http.MethodPost, "/v1/posts", body+`}`, "did:plc:alice"))
	if regular.Code != http.StatusUnprocessableEntity || effects.createCalls != 0 {
		t.Fatalf("regular response=%d %s, writes=%d", regular.Code, regular.Body, effects.createCalls)
	}
	const reply = `,"reply":{"root":{"uri":"at://did:plc:bob/social.craftsky.feed.post/root","cid":"bafyRoot"},"parent":{"uri":"at://did:plc:bob/social.craftsky.feed.post/root","cid":"bafyRoot"}}}`
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, authedReq(http.MethodPost, "/v1/posts", body+reply, "did:plc:alice"))
	if response.Code != http.StatusCreated || effects.createCalls != 1 {
		t.Fatalf("reply response=%d %s, writes=%d", response.Code, response.Body, effects.createCalls)
	}
}

func TestProjectLinkLimitCountsDistinctEligibleMakes(t *testing.T) {
	pool, _ := publicReadFixture(t)
	ctx := t.Context()
	const author = "did:plc:public"
	const viewer syntax.DID = "did:plc:unknown"
	const craft = "social.craftsky.feed.defs#knitting"
	now := time.Now().UTC().Add(-time.Hour)
	var keys []string
	for i := range 12 {
		key := syntax.NewTIDFromTime(now.Add(time.Duration(i)*time.Second), 0).String()
		uri := seedPost(t, pool, author, key, "project", now)
		seedProjectMaterialization(t, pool, uri, craft, "Name")
		keys = append(keys, key)
	}
	prefix := "at://" + author + "/social.craftsky.feed.post/"
	if _, err := pool.Exec(ctx, `INSERT INTO image_subject_states(subject_uri,subject_kind,source_cid,visibility_state)
		SELECT uri,'post',cid,'clear' FROM craftsky_posts WHERE did=$1`, author); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE craftsky_project_posts SET declared_make_uri=$1,declared_previous_uri=$1 WHERE uri=$2`, prefix+keys[0], prefix+keys[1]); err != nil {
		t.Fatal(err)
	}
	validate := func(targets []string) error {
		t.Helper()
		var text strings.Builder
		facets := make([]string, 0, len(targets)+1)
		for _, key := range targets {
			start := text.Len()
			text.WriteString("My project ")
			facets = append(facets, fmt.Sprintf(`{"index":{"byteStart":%d,"byteEnd":%d},"features":[{"$type":"app.bsky.richtext.facet#link","uri":%q}]}`,
				start, text.Len()-1, "https://app.craftsky.social/posts/"+author+"/"+key))
		}
		return api.ValidateProjectLinks(ctx, pool, viewer, text.String(), json.RawMessage("["+strings.Join(facets, ",")+"]"))
	}
	if err := validate(append(append([]string{}, keys[:11]...), "unresolved")); err != nil {
		t.Fatalf("10 makes plus a repeat and an unresolved destination should pass: %v", err)
	}
	if err := validate(keys); !errors.Is(err, api.ErrProjectLinkLimit) {
		t.Fatalf("eleven makes across twelve exact project posts should fail: %v", err)
	}
	seedModerationOutput(t, pool, "post", author, prefix+keys[11], "warn", now)
	if err := validate(keys); err != nil {
		t.Fatalf("a warned project no longer consumes one of ten eligible makes: %v", err)
	}
}
