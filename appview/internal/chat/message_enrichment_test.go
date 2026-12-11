package chat

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"slices"
	"strings"
	"testing"

	"github.com/bluesky-social/indigo/atproto/identity"
	"github.com/bluesky-social/indigo/atproto/syntax"
)

type messageHandleLookup func(context.Context, syntax.Handle) (*identity.Identity, error)

func (lookup messageHandleLookup) LookupHandle(ctx context.Context, handle syntax.Handle) (*identity.Identity, error) {
	return lookup(ctx, handle)
}

func TestMessageEnrichmentPreservesByteOffsetsAndFetchesOnlyPublicRecord(t *testing.T) {
	const post = "at://did:plc:maker/app.bsky.feed.post/abc"
	const id = "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"
	const link = "https://bsky.app/profile/maker.example/post/abc?private=link-context"
	const message = "🧵 Private message @Maker.Example, #sewing! #👨‍👩‍👧‍👦 (" + link + ")"
	var lookups []syntax.Handle
	directory := messageHandleLookup(func(_ context.Context, handle syntax.Handle) (*identity.Identity, error) {
		lookups = append(lookups, handle)
		return &identity.Identity{DID: "did:plc:maker"}, nil
	})
	client := &http.Client{Transport: roundTripFunc(func(request *http.Request) (*http.Response, error) {
		if request.Method != http.MethodGet || request.URL.Scheme != "https" || request.URL.Host != "public.api.bsky.app" || request.URL.Path != "/xrpc/app.bsky.feed.getPosts" {
			t.Fatalf("unexpected lookup: %s %s", request.Method, request.URL)
		}
		if query := request.URL.Query(); len(query) != 1 || !slices.Equal(query["uris"], []string{post}) || request.Body != nil || request.Header.Get("Authorization") != "" || request.Header.Get("Cookie") != "" {
			t.Fatalf("lookup included extra data: %s", request.URL)
		}
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(`{"posts":[{"uri":"` + post + `","cid":"` + id + `"}]}`))}, nil
	})}
	got, embed := NewMessageEnricher(client, directory).Enrich(t.Context(), message)
	if !slices.Equal(lookups, []syntax.Handle{"maker.example"}) {
		t.Fatalf("handle lookups = %v", lookups)
	}
	want := []string{"@Maker.Example", "#sewing", "#👨‍👩‍👧‍👦", link}
	if len(got) != len(want) {
		t.Fatalf("found %d facets, want %d", len(got), len(want))
	}
	for index, facet := range got {
		if annotated := message[facet.Index.ByteStart:facet.Index.ByteEnd]; annotated != want[index] {
			t.Fatalf("facet %d annotates %q, want %q", index, annotated, want[index])
		}
	}
	if got[0].Features[0].RichtextFacet_Mention.Did != "did:plc:maker" || got[1].Features[0].RichtextFacet_Tag.Tag != "sewing" || got[3].Features[0].RichtextFacet_Link.Uri != link {
		t.Fatal("incorrect provider facet values")
	}
	encoded, err := json.Marshal(embed)
	if err != nil || string(encoded) != `{"$type":"app.bsky.embed.record","record":{"cid":"`+id+`","uri":"`+post+`"}}` {
		t.Fatalf("embed = %s, %v", encoded, err)
	}
}

func TestMessageEnrichmentPreservesLinksWhenEmbedIsUnavailable(t *testing.T) {
	const post = "https://bsky.app/profile/did:plc:maker/post/abc"
	for _, tc := range []struct {
		name   string
		link   string
		status int
		body   string
		calls  int
	}{
		{name: "other origin", link: "https://bsky.app.example/profile/did:plc:maker/post/abc"},
		{name: "join link", link: "https://bsky.app/messages/join/link-code"},
		{name: "redirect", link: post, status: http.StatusFound, calls: 1},
		{name: "missing post", link: post, status: http.StatusOK, body: `{"posts":[]}`, calls: 1},
		{name: "invalid CID", link: post, status: http.StatusOK, body: `{"posts":[{"uri":"at://did:plc:maker/app.bsky.feed.post/abc","cid":"broken"}]}`, calls: 1},
		{name: "wrong post", link: post, status: http.StatusOK, body: `{"posts":[{"uri":"at://did:plc:other/app.bsky.feed.post/abc","cid":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"}]}`, calls: 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			calls := 0
			client := &http.Client{Transport: roundTripFunc(func(request *http.Request) (*http.Response, error) {
				calls++
				if calls > 1 || request.URL.Host != "public.api.bsky.app" {
					t.Fatalf("unexpected outbound lookup to %s", request.URL)
				}
				return &http.Response{
					StatusCode: tc.status,
					Header:     http.Header{"Location": {"https://redirect.invalid/"}},
					Body:       io.NopCloser(strings.NewReader(tc.body)),
				}, nil
			})}
			got, embed := NewMessageEnricher(client, nil).Enrich(t.Context(), "A private message with "+tc.link)
			if embed != nil || calls != tc.calls || len(got) != 1 || got[0].Features[0].RichtextFacet_Link.Uri != tc.link {
				t.Fatalf("embed = %v, calls = %d, facets = %v", embed, calls, got)
			}
		})
	}
}

func TestMessageEnrichmentBoundsLookupAndLeavesUnresolvedMentionsAsText(t *testing.T) {
	var lookups []syntax.Handle
	directory := messageHandleLookup(func(_ context.Context, handle syntax.Handle) (*identity.Identity, error) {
		lookups = append(lookups, handle)
		return nil, errors.New("unavailable")
	})
	const message = "user@mail.example @one.example @one.example @two.example @three.example @four.example @five.example @six.example #finished"
	got, embed := NewMessageEnricher(nil, directory).Enrich(t.Context(), message)
	if want := []syntax.Handle{"one.example", "two.example", "three.example", "four.example", "five.example"}; !slices.Equal(lookups, want) {
		t.Fatalf("lookups = %v, want %v", lookups, want)
	}
	if embed != nil || len(got) != 1 || got[0].Features[0].RichtextFacet_Tag.Tag != "finished" {
		t.Fatalf("embed = %v, facets = %v", embed, got)
	}
}
