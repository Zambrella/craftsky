package chat

import (
	"bytes"
	"encoding/json"
	"net/url"

	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/syntax"
)

// Indigo decodes open record values against its fixed Lexicon registry. Chat
// only needs the public record view discriminator and URI, so project those
// before decoding message and conversation views.
func unmarshalChatRecordViews(raw []byte, out any) error {
	if (!bytes.Contains(raw, []byte(`app.bsky.embed.record#view`)) && !bytes.Contains(raw, []byte(`\u`))) || !json.Valid(raw) {
		return json.Unmarshal(raw, out)
	}
	var data any
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.UseNumber()
	if err := decoder.Decode(&data); err != nil {
		return err
	}
	if projectChatRecordViews(data) {
		var err error
		raw, err = json.Marshal(data)
		if err != nil {
			return err
		}
	}
	return json.Unmarshal(raw, out)
}

func projectChatRecordViews(value any) bool {
	var changed bool
	switch node := value.(type) {
	case []any:
		for _, child := range node {
			changed = projectChatRecordViews(child) || changed
		}
	case map[string]any:
		if kind, _ := node["$type"].(string); kind == "app.bsky.embed.record#view" {
			data := node["record"]
			record, _ := data.(map[string]any)
			kind, _ := record["$type"].(string)
			uri, _ := record["uri"].(string)
			if kind == "" {
				node["record"] = nil
				return data != nil
			}
			if len(record) == 2 && uri != "" {
				return false
			}
			node["record"] = map[string]any{"$type": kind, "uri": uri}
			return true
		}
		for _, field := range []string{"convo", "convos", "requests", "messages", "message", "lastMessage", "lastReaction", "replyTo", "embed"} {
			changed = projectChatRecordViews(node[field]) || changed
		}
	}
	return changed
}

// Only expose canonical links derived from recognized public record views.
// Provider previews can contain arbitrary external URLs and nested data.
func messageEmbedURL(view *upstream.ConvoDefs_MessageView) string {
	if view == nil || view.Embed == nil || view.Embed.EmbedRecord_View == nil {
		return ""
	}
	record := view.Embed.EmbedRecord_View.Record
	if record == nil {
		return ""
	}
	var rawURI string
	switch {
	case record.EmbedRecord_ViewRecord != nil:
		rawURI = record.EmbedRecord_ViewRecord.Uri
	case record.FeedDefs_GeneratorView != nil:
		rawURI = record.FeedDefs_GeneratorView.Uri
	case record.GraphDefs_ListView != nil:
		rawURI = record.GraphDefs_ListView.Uri
	case record.GraphDefs_StarterPackViewBasic != nil:
		rawURI = record.GraphDefs_StarterPackViewBasic.Uri
	case record.LabelerDefs_LabelerView != nil:
		rawURI = record.LabelerDefs_LabelerView.Uri
	default:
		return ""
	}

	uri, err := syntax.ParseATURI(rawURI)
	if err != nil {
		return ""
	}
	did, err := syntax.ParseDID(uri.Authority().String())
	key := uri.RecordKey()
	if err != nil || key == "" {
		return ""
	}
	link := url.URL{Scheme: "https", Host: "bsky.app"}
	profile := "/profile/" + did.String()
	switch uri.Collection() {
	case "app.bsky.feed.post":
		link.Path = profile + "/post/" + key.String()
	case "app.bsky.feed.generator":
		link.Path = profile + "/feed/" + key.String()
	case "app.bsky.graph.list":
		link.Path = profile + "/lists/" + key.String()
	case "app.bsky.graph.starterpack":
		link.Path = "/starter-pack/" + did.String() + "/" + key.String()
	case "app.bsky.labeler.service":
		link.Path = profile
	case "social.craftsky.feed.post":
		link.Host = "app.craftsky.social"
		link.Path = "/posts/" + did.String() + "/" + key.String()
	case "social.craftsky.business.event":
		link.Host = "app.craftsky.social"
		link.Path = "/events/" + did.String() + "/" + key.String()
	default:
		return ""
	}
	return link.String()
}
