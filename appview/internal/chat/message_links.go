package chat

import (
	"net/url"
	"sort"
	"strings"
	"unicode"
	"unicode/utf16"

	"github.com/bluesky-social/indigo/api/bsky"
	"github.com/bluesky-social/indigo/atproto/syntax"
)

// Offsets are UTF-16 code units, used for String indexing in both clients.
type MessageLink struct {
	Start int    `json:"start"`
	End   int    `json:"end"`
	URL   string `json:"url"`
}

func messageLinks(text string, facets []*bsky.RichtextFacet) []MessageLink {
	if text == "" || len(facets) == 0 {
		return nil
	}
	offsets := make(map[int64]int)
	position := 0
	for index, r := range text {
		offsets[int64(index)] = position
		position += utf16.RuneLen(r)
	}
	offsets[int64(len(text))] = position
	var links []MessageLink
	for _, facet := range facets {
		if facet == nil || facet.Index == nil {
			continue
		}
		start, startOK := offsets[facet.Index.ByteStart]
		end, endOK := offsets[facet.Index.ByteEnd]
		if !startOK || !endOK || start >= end {
			continue
		}
		for _, feature := range facet.Features {
			if link := messageFacetURL(feature); link != "" {
				links = append(links, MessageLink{Start: start, End: end, URL: link})
				break
			}
		}
	}
	sort.SliceStable(links, func(i, j int) bool { return links[i].Start < links[j].Start })
	result := links[:0]
	end := 0
	for _, link := range links {
		if link.Start >= end {
			result = append(result, link)
			end = link.End
		}
	}
	return result
}

func messageFacetURL(feature *bsky.RichtextFacet_Features_Elem) string {
	if feature == nil {
		return ""
	}
	switch {
	case feature.RichtextFacet_Link != nil:
		raw := feature.RichtextFacet_Link.Uri
		parsed, err := url.Parse(raw)
		if len(raw) <= 2048 && err == nil && parsed.Hostname() != "" && parsed.User == nil &&
			(parsed.Scheme == "https" || parsed.Scheme == "http") {
			return parsed.String()
		}
	case feature.RichtextFacet_Mention != nil:
		did, err := syntax.ParseDID(feature.RichtextFacet_Mention.Did)
		if err == nil {
			return (&url.URL{Scheme: "https", Host: "bsky.app", Path: "/profile/" + did.String()}).String()
		}
	case feature.RichtextFacet_Tag != nil:
		tag := feature.RichtextFacet_Tag.Tag
		if tag != "" && len(tag) <= 640 && tag != "." && tag != ".." &&
			!strings.ContainsAny(tag, "/\\") && strings.IndexFunc(tag, func(r rune) bool {
			return unicode.IsSpace(r) || unicode.IsControl(r)
		}) == -1 {
			return (&url.URL{Scheme: "https", Host: "bsky.app", Path: "/hashtag/" + tag}).String()
		}
	}
	return ""
}
