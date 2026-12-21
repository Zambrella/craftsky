package api

import (
	"encoding/json"
	"errors"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/rivo/uniseg"

	"social.craftsky/appview/internal/imagesafety"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/postrecord"
	"social.craftsky/appview/internal/postutil"
)

const BlueskyPostCollection = "app.bsky.feed.post"

type BlueskyCrossPostIntent struct {
	Text   string          `json:"text"`
	Facets json.RawMessage `json:"facets,omitempty"`
}

func validateBlueskyCrossPost(fields map[string]string, req PostCreateRequest) {
	share := req.BlueskyCrossPost
	if share == nil {
		return
	}
	if req.Project == nil || req.InstagramImport != nil || req.Reply != nil {
		fields["blueskyCrossPost"] = "available only for new immediate CraftSky projects and updates"
	}
	if !utf8.ValidString(share.Text) || len(share.Text) > 3000 || uniseg.GraphemeClusterCount(share.Text) > 300 {
		fields["blueskyCrossPost.text"] = "exceeds 300 graphemes or 3000 bytes"
	}
	if req.Sponsored && share.Text != "Sponsored" && !strings.HasPrefix(share.Text, "Sponsored\n\n") {
		fields["blueskyCrossPost.text"] = "must begin with the sponsorship disclosure"
	}
	if !validBlueskyFacets(*share) {
		fields["blueskyCrossPost.facets"] = "must describe valid UTF-8 ranges in the final Bluesky text"
	}
}

func validBlueskyFacets(share BlueskyCrossPostIntent) bool {
	if len(share.Facets) == 0 {
		return true
	}
	var facets []struct {
		Type  string `json:"$type,omitempty"`
		Index struct {
			Start *int `json:"byteStart"`
			End   *int `json:"byteEnd"`
		} `json:"index"`
		Features []struct {
			Type string `json:"$type"`
			URI  string `json:"uri,omitempty"`
			DID  string `json:"did,omitempty"`
			Tag  string `json:"tag,omitempty"`
		} `json:"features"`
	}
	if json.Unmarshal(share.Facets, &facets) != nil || facets == nil {
		return false
	}
	for _, facet := range facets {
		if facet.Index.Start == nil || facet.Index.End == nil || len(facet.Features) == 0 ||
			(facet.Type != "" && facet.Type != "app.bsky.richtext.facet") {
			return false
		}
		start, end := *facet.Index.Start, *facet.Index.End
		if start < 0 || end <= start || end > len(share.Text) || !utf8.ValidString(share.Text[start:end]) {
			return false
		}
		for _, feature := range facet.Features {
			switch feature.Type {
			case "app.bsky.richtext.facet#link":
				target, err := url.Parse(feature.URI)
				if err != nil || !target.IsAbs() {
					return false
				}
			case "app.bsky.richtext.facet#mention":
				if _, err := syntax.ParseDID(feature.DID); err != nil {
					return false
				}
			case "app.bsky.richtext.facet#tag":
				if feature.Tag == "" || len(feature.Tag) > 640 || uniseg.GraphemeClusterCount(feature.Tag) > 64 {
					return false
				}
			default:
				return false
			}
		}
	}
	return true
}

type acceptedBlueskyProject struct {
	URI          string
	Title        string
	Description  string
	Cover        map[string]any
	CoverCID     string
	ThumbnailCID string
	Source       *imagesafety.BlobSource
}

func blueskyProjectCard(owner syntax.DID, accepted pdscommands.AuthoritativeRecord) (acceptedBlueskyProject, error) {
	target := &url.URL{Scheme: "https", Host: "app.craftsky.social", Path: "/posts/" + owner.String() + "/" + accepted.URI.RecordKey().String()}
	if postutil.CanonicalPostTarget(target.String()) != accepted.URI || accepted.URI == "" {
		return acceptedBlueskyProject{}, errors.New("invalid accepted project identity")
	}
	var source struct {
		Text    string      `json:"text"`
		Project *Project    `json:"project"`
		Images  []PostImage `json:"images"`
	}
	if err := json.Unmarshal(accepted.Record, &source); err != nil {
		return acceptedBlueskyProject{}, err
	}
	if source.Project == nil {
		return acceptedBlueskyProject{}, errors.New("accepted post has no project")
	}
	card := acceptedBlueskyProject{URI: target.String(), Title: "CraftSky project", Description: blueskyCardText(source.Text, 300, 3000)}
	if title := source.Project.Common.Title; title != nil && strings.TrimSpace(*title) != "" {
		if bounded := blueskyCardText(*title, 200, 2000); bounded != "" {
			card.Title = bounded
		}
	}
	if len(source.Images) > 0 {
		cover := source.Images[0].Image
		fields := map[string]string{}
		validateExternalEmbedWithLimit(fields, ExternalEmbedRequest{URI: card.URI, Title: card.Title, Description: card.Description, Thumb: cover}, DefaultMaxImageUploadBytes)
		if len(fields) == 0 && cover != nil {
			card.CoverCID = cover["ref"].(map[string]any)["$link"].(string)
			size, _ := positiveIntegerValue(cover["size"])
			if size <= maxExternalThumbBytes {
				card.Cover = cover
			} else {
				card.Source = &imagesafety.BlobSource{
					DID: owner, URI: accepted.URI, SourceCID: accepted.CID,
					BlobCID: syntax.CID(card.CoverCID), DeclaredSize: int64(size),
					DeclaredMIME: cover["mimeType"].(string),
				}
			}
		}
	}
	return card, nil
}

func blueskyCardText(text string, maxGraphemes, maxBytes int) string {
	text = strings.TrimSpace(text)
	clusters := uniseg.NewGraphemes(text)
	var limit int
	for n := 0; n < maxGraphemes && clusters.Next(); n++ {
		_, end := clusters.Positions()
		if end > maxBytes {
			break
		}
		limit = end
	}
	return text[:limit]
}

func (card acceptedBlueskyProject) record(intent BlueskyCrossPostIntent, createdAt time.Time) (map[string]any, error) {
	embed, err := postrecord.ExternalEmbed(card.URI, card.Title, card.Description, card.Cover)
	if err != nil {
		return nil, err
	}
	record := map[string]any{
		"$type": BlueskyPostCollection, "text": intent.Text, "embed": embed,
		"createdAt": createdAt.UTC().Format(time.RFC3339Nano),
	}
	if len(intent.Facets) > 0 {
		record["facets"] = intent.Facets
	}
	return record, nil
}
