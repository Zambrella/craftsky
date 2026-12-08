package postutil

import (
	"encoding/json"
	"net/url"
	"strings"
	"unicode/utf8"

	"github.com/bluesky-social/indigo/atproto/syntax"
)

// CanonicalPostTarget recognizes the existing exact-post URL used for linking
// projects. It resolves the address syntactically and makes no network request.
func CanonicalPostTarget(raw string) syntax.ATURI {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || u.User != nil || u.Opaque != "" ||
		u.RawQuery != "" || u.ForceQuery || strings.Contains(raw, "#") ||
		(!strings.EqualFold(u.Host, "app.craftsky.social") && !strings.EqualFold(u.Host, "app.craftsky.social:443")) {
		return ""
	}
	path, ok := strings.CutPrefix(u.EscapedPath(), "/posts/")
	if !ok {
		return ""
	}
	owner, key, ok := strings.Cut(path, "/")
	if !ok {
		return ""
	}
	owner, err = url.PathUnescape(owner)
	if err != nil {
		return ""
	}
	key, err = url.PathUnescape(key)
	if err != nil {
		return ""
	}
	did, err := syntax.ParseDID(owner)
	if err != nil {
		return ""
	}
	rkey, err := syntax.ParseRecordKey(key)
	if err != nil {
		return ""
	}
	return syntax.ATURI("at://" + did.String() + "/social.craftsky.feed.post/" + rkey.String())
}

// ProjectLinkTargets returns unique exact post targets from usable top-level
// link facets. Independent facet decoding leaves unrelated extensions intact.
func ProjectLinkTargets(text string, raw json.RawMessage) []string {
	var facets []json.RawMessage
	if json.Unmarshal(raw, &facets) != nil {
		return nil
	}
	var targets []string
	seen := make(map[syntax.ATURI]bool)
	for _, rawFacet := range facets {
		var facet struct {
			Index *struct {
				ByteStart *int `json:"byteStart"`
				ByteEnd   *int `json:"byteEnd"`
			} `json:"index"`
			Features []json.RawMessage `json:"features"`
		}
		if json.Unmarshal(rawFacet, &facet) != nil || facet.Index == nil || facet.Index.ByteStart == nil || facet.Index.ByteEnd == nil {
			continue
		}
		start, end := *facet.Index.ByteStart, *facet.Index.ByteEnd
		if start < 0 || end <= start || end > len(text) || !utf8.ValidString(text[start:end]) {
			continue
		}
		for _, rawFeature := range facet.Features {
			var feature struct {
				Type string `json:"$type"`
				URI  string `json:"uri"`
			}
			if json.Unmarshal(rawFeature, &feature) != nil || feature.Type != "app.bsky.richtext.facet#link" {
				continue
			}
			if uri := CanonicalPostTarget(feature.URI); uri != "" && !seen[uri] {
				seen[uri] = true
				targets = append(targets, uri.String())
			}
		}
	}
	return targets
}
