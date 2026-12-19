// appview/internal/api/post_response.go
package api

import (
	"encoding/json"
	"net/url"
	"os"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/ipfs/go-cid"
	"golang.org/x/text/language"

	"social.craftsky/appview/internal/languages"
	craftskylex "social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/relationships"
	"social.craftsky/appview/internal/video"
)

var postImageMimeExt = map[string]string{
	"image/jpeg": "jpeg",
	"image/png":  "png",
	"image/webp": "webp",
}

func postEditTimeUTC(value *time.Time) *time.Time {
	if value == nil {
		return nil
	}
	utc := value.UTC()
	return &utc
}

// PostAuthor is the embedded author shape on every post-shaped response.
// Display name and avatar may be null when the user has no Bluesky
// profile mirror.
type PostAuthor struct {
	DID           string                `json:"did"`
	Handle        string                `json:"handle"`
	DisplayName   *string               `json:"displayName"`
	Avatar        *string               `json:"avatar,omitempty"`
	AvatarCID     *string               `json:"avatarCid"`
	Muted         bool                  `json:"muted"`
	Blocking      bool                  `json:"blocking"`
	BlockedBy     bool                  `json:"blockedBy"`
	Customisation *ProfileCustomisation `json:"customisation,omitempty"`
}

// ResponseStrongRef is the JSON wire shape of a strongRef on a response
// body. Same fields as request StrongRef but kept distinct so request
// and response shapes can evolve independently.
type ResponseStrongRef struct {
	URI string `json:"uri"`
	CID string `json:"cid"`
}

// ResponseReply mirrors the lexicon's #replyRef on response bodies.
type ResponseReply struct {
	Root   ResponseStrongRef `json:"root"`
	Parent ResponseStrongRef `json:"parent"`
}

// ExternalImportResponse is self-asserted display provenance from the
// authoritative public post record. It does not verify source-account
// ownership or grant trust.
type ExternalImportResponse struct {
	Source string `json:"source"`
}

type ExternalResponse struct {
	URI         string                 `json:"uri"`
	Title       string                 `json:"title"`
	Description string                 `json:"description"`
	Thumb       *ExternalThumbResponse `json:"thumb,omitempty"`
}

type ExternalThumbResponse struct {
	CID  string `json:"cid"`
	MIME string `json:"mime"`
	Size int64  `json:"size"`
	URL  string `json:"url"`
}

// PostResponse is the canonical wire shape returned by every
// post-shaped endpoint (POST, GET single, list items).
type PostResponse struct {
	ProfilePinSourceURI *syntax.ATURI      `json:"profilePinSourceUri,omitempty"`
	ProjectNavigation   *ProjectNavigation `json:"projectNavigation,omitempty"`
	quoteImageCID       string
	URI                 string                  `json:"uri"`
	CID                 string                  `json:"cid"`
	Rkey                string                  `json:"rkey"`
	Text                string                  `json:"text"`
	Sponsored           bool                    `json:"sponsored"`
	Images              []PostImageView         `json:"images,omitempty"`
	Facets              json.RawMessage         `json:"facets"`
	Tags                []string                `json:"tags"`
	Langs               []string                `json:"langs"`
	Crafts              json.RawMessage         `json:"crafts,omitempty"`
	LikeCount           int                     `json:"likeCount"`
	RepostCount         int                     `json:"repostCount"`
	QuoteCount          int                     `json:"quoteCount"`
	ReplyCount          int                     `json:"replyCount"`
	ViewerHasLiked      bool                    `json:"viewerHasLiked"`
	ViewerHasReposted   bool                    `json:"viewerHasReposted"`
	ViewerHasReplied    bool                    `json:"viewerHasReplied"`
	ViewerHasSaved      bool                    `json:"viewerHasSaved"`
	ViewerSavedFolderID *string                 `json:"viewerSavedFolderId"`
	Reply               *ResponseReply          `json:"reply"`
	Quote               *ResponseStrongRef      `json:"quote"`
	QuoteView           *QuoteView              `json:"quoteView,omitempty"`
	CreatedAt           time.Time               `json:"createdAt"`
	IndexedAt           time.Time               `json:"indexedAt"`
	EditedAt            *time.Time              `json:"editedAt,omitempty"`
	RecordRevision      *syntax.TID             `json:"recordRevision,omitempty"`
	ExternalImport      *ExternalImportResponse `json:"externalImport,omitempty"`
	External            *ExternalResponse       `json:"external,omitempty"`
	Video               *PostVideoView          `json:"video,omitempty"`
	Author              PostAuthor              `json:"author"`
	Moderation          *ModerationMetadata     `json:"moderation,omitempty"`
	Project             *Project                `json:"project,omitempty"`
	Availability        string                  `json:"-"`
	Relationship        *ContentRelationship    `json:"-"`
}

type PostVideoView struct {
	CID         string                `json:"cid"`
	MIME        string                `json:"mime"`
	Size        int64                 `json:"size"`
	Alt         string                `json:"alt"`
	AspectRatio *PostImageAspectRatio `json:"aspectRatio,omitempty"`
	Playlist    string                `json:"playlist"`
	EmbedURL    string                `json:"embedUrl,omitempty"`
	Thumbnail   string                `json:"thumbnail,omitempty"`
	Captions    []PostVideoCaption    `json:"captions,omitempty"`
}

type PostVideoCaption struct {
	CID  string `json:"cid"`
	Lang string `json:"lang"`
	URI  string `json:"uri"`
}

type PlaybackURLBuilder interface {
	URLs(syntax.DID, syntax.CID) (string, string)
}

type postPlaybackProvider interface {
	PostPlaybackURLBuilder() PlaybackURLBuilder
}

type ContentRelationship struct {
	State      string `json:"state"`
	Revealable bool   `json:"revealable"`
}

func (p PostResponse) MarshalJSON() ([]byte, error) {
	if p.Relationship == nil || p.Availability == "" {
		type postAlias PostResponse
		return json.Marshal(postAlias(p))
	}
	placeholder := struct {
		URI          string               `json:"uri,omitempty"`
		Availability string               `json:"availability"`
		Relationship *ContentRelationship `json:"relationship"`
	}{
		Availability: p.Availability,
		Relationship: p.Relationship,
	}
	if p.Availability == "muted" {
		placeholder.URI = p.URI
	}
	return json.Marshal(placeholder)
}

// QuoteViewRow is the store-level quote preview hydration result. Visible
// rows include a compact PostRow; hidden and unavailable rows intentionally do
// not include post data.
type QuoteViewRow struct {
	State string
	Post  *PostRow
}

// QuoteView is the public compact one-level view of a quoted post.
type QuoteView struct {
	State      string            `json:"state"`
	Revealable bool              `json:"revealable"`
	Post       *QuotePreviewPost `json:"post,omitempty"`
}

func ApplyPostRelationshipPolicy(resp *PostResponse, state relationships.State, surface relationships.Surface) {
	if resp == nil {
		return
	}
	switch relationships.Decide(relationships.ModerationVisible, state, surface) {
	case relationships.DecisionMutedPlaceholder:
		resp.Availability = "muted"
		resp.Relationship = &ContentRelationship{State: "muted", Revealable: true}
	case relationships.DecisionBlockedPlaceholder:
		resp.Availability = "blocked"
		resp.Relationship = &ContentRelationship{State: "blocked"}
	}
}

func ApplyPostAuthorViewerState(resp *PostResponse, state relationships.State) {
	if resp == nil {
		return
	}
	resp.Author.Muted = state.Muted
	resp.Author.Blocking = state.Blocking
	resp.Author.BlockedBy = state.BlockedBy
}

func ApplyQuoteRelationshipPolicy(view *QuoteView, state relationships.State) {
	if view == nil || view.State != "visible" {
		return
	}
	switch relationships.Decide(relationships.ModerationVisible, state, relationships.SurfaceQuote) {
	case relationships.DecisionMutedPlaceholder:
		view.State = "muted"
		view.Revealable = true
		view.Post = nil
	case relationships.DecisionBlockedPlaceholder:
		view.State = "blocked"
		view.Revealable = false
		view.Post = nil
	}
}

// QuotePreviewPost is intentionally smaller than PostResponse and never
// includes nested quote previews.
type QuotePreviewPost struct {
	URI            string                  `json:"uri"`
	CID            string                  `json:"cid"`
	Text           string                  `json:"text"`
	Sponsored      bool                    `json:"sponsored"`
	Crafts         json.RawMessage         `json:"crafts,omitempty"`
	Author         PostAuthor              `json:"author"`
	Images         []PostImageView         `json:"images,omitempty"`
	Video          *PostVideoView          `json:"video,omitempty"`
	Project        *Project                `json:"project,omitempty"`
	CreatedAt      time.Time               `json:"createdAt"`
	EditedAt       *time.Time              `json:"editedAt,omitempty"`
	RecordRevision *syntax.TID             `json:"recordRevision,omitempty"`
	ExternalImport *ExternalImportResponse `json:"externalImport,omitempty"`
	External       *ExternalResponse       `json:"external,omitempty"`
}

// ModerationMetadata is the safe, generic moderation response shape shared by
// post and profile responses. It intentionally carries only a warning intent
// for Flutter localization, never raw report details, internal reasons, source
// DIDs, output IDs, or counts.
type ModerationMetadata struct {
	WarningKind string `json:"warningKind"`
}

type PostImageView struct {
	CID         string                `json:"cid,omitempty"`
	MIME        string                `json:"mime,omitempty"`
	Size        int64                 `json:"size,omitempty"`
	Alt         string                `json:"alt"`
	AspectRatio *PostImageAspectRatio `json:"aspectRatio,omitempty"`
	Thumb       string                `json:"thumb,omitempty"`
	Fullsize    string                `json:"fullsize,omitempty"`
}

type storedPostImage struct {
	CID         string                `json:"cid"`
	MIME        string                `json:"mime"`
	Size        int64                 `json:"size,omitempty"`
	Alt         string                `json:"alt"`
	AspectRatio *PostImageAspectRatio `json:"aspectRatio,omitempty"`
}

// CommentSectionResponse is the root-post comment-section read surface.
type CommentSectionResponse struct {
	Post     *PostResponse `json:"post"`
	Comments CommentPage   `json:"comments"`
	Sort     string        `json:"sort"`
	Focus    *FocusContext `json:"focus,omitempty"`
}

// FocusContext reports backend focus resolution for a requested focus AT-URI.
type FocusContext struct {
	URI        string `json:"uri"`
	Status     string `json:"status"`
	Kind       string `json:"kind,omitempty"`
	CommentURI string `json:"commentUri,omitempty"`
}

// CommentPage carries the ordered top-level comment render list.
type CommentPage struct {
	Items  []CommentItem `json:"items"`
	Cursor string        `json:"cursor,omitempty"`
}

// CommentItem is a direct reply to the root post plus its action-loaded reply state.
type CommentItem struct {
	Post      *PostResponse `json:"post"`
	Placement string        `json:"placement"`
	Replies   ReplyPage     `json:"replies"`
}

// ReplyPage carries the per-comment reply list state.
type ReplyPage struct {
	Loaded bool        `json:"loaded"`
	Items  []ReplyItem `json:"items"`
	Cursor string      `json:"cursor,omitempty"`
}

// ReplyItem is a visual second-level reply under a comment branch.
type ReplyItem struct {
	Post       *PostResponse     `json:"post"`
	Flattened  bool              `json:"flattened"`
	ReplyingTo *ReplyingToAuthor `json:"replyingTo,omitempty"`
}

// ReplyingToAuthor describes the true backend parent for flattened replies.
type ReplyingToAuthor struct {
	URI         string  `json:"uri"`
	DID         string  `json:"did"`
	Handle      string  `json:"handle"`
	DisplayName *string `json:"displayName,omitempty"`
}

// BuildPostResponse converts a PostRow + resolved handle into the wire
// response. Reply and quote pointers are flattened from the row's
// pointer columns into the lexicon-shaped nested objects.
func BuildPostResponse(row *PostRow, handle syntax.Handle, playbackBuilders ...PlaybackURLBuilder) *PostResponse {
	tags := row.Tags
	if tags == nil {
		tags = []string{}
	}
	langs := languages.PostTagsOrEnglish(row.Langs)
	resp := &PostResponse{
		URI:            row.URI,
		CID:            row.CID,
		Rkey:           row.Rkey,
		Text:           row.Text,
		Sponsored:      row.Sponsored,
		Images:         buildPostImageViews(row),
		Facets:         row.Facets,
		Tags:           tags,
		Langs:          langs,
		Crafts:         row.Crafts,
		CreatedAt:      row.CreatedAt.UTC(),
		IndexedAt:      row.IndexedAt.UTC(),
		EditedAt:       postEditTimeUTC(row.EditedAt),
		RecordRevision: row.RecordRevision,
		ExternalImport: buildExternalImportResponse(row.ExternalImportSource),
		Author: PostAuthor{
			DID:           row.DID,
			Handle:        handle.String(),
			DisplayName:   row.AuthorDisplayName,
			AvatarCID:     row.AuthorAvatarCID,
			Customisation: defaultProfileCustomisationPointer(),
		},
		Project: projectForResponse(row.Project),
	}
	var playback PlaybackURLBuilder
	if len(playbackBuilders) > 0 {
		playback = playbackBuilders[0]
	} else {
		playback, _ = video.NewPlaybackURLBuilder(video.PlaybackConfig{})
	}
	resp.Video = buildPostVideoView(row, playback)
	if len(resp.Images) == 0 {
		resp.External = buildExternalResponse(row)
	}
	if avatar := synthBlobURL("avatar", row.DID, row.AuthorAvatarCID, row.AuthorAvatarMime); avatar != "" {
		resp.Author.Avatar = &avatar
	}
	if row.ReplyRootURI != nil && row.ReplyParentURI != nil {
		resp.Reply = &ResponseReply{
			Root: ResponseStrongRef{
				URI: *row.ReplyRootURI,
				CID: derefOrEmpty(row.ReplyRootCID),
			},
			Parent: ResponseStrongRef{
				URI: *row.ReplyParentURI,
				CID: derefOrEmpty(row.ReplyParentCID),
			},
		}
	}
	if row.QuoteURI != nil {
		var embed craftskylex.FeedPost_QuoteEmbed
		if json.Unmarshal(row.RawEmbed, &embed) == nil && embed.LexiconTypeID == "social.craftsky.feed.post#quoteEmbed" && embed.ImageCid != nil {
			resp.quoteImageCID = *embed.ImageCid
		}
		resp.Quote = &ResponseStrongRef{
			URI: *row.QuoteURI,
			CID: derefOrEmpty(row.QuoteCID),
		}
	}
	if row.ModerationWarningKind != nil && *row.ModerationWarningKind != "" {
		resp.Moderation = &ModerationMetadata{WarningKind: *row.ModerationWarningKind}
	}
	return resp
}

func buildPostResponse(row *PostRow, handle syntax.Handle, source any) *PostResponse {
	if provider, ok := source.(postPlaybackProvider); ok {
		if playback := provider.PostPlaybackURLBuilder(); playback != nil {
			return BuildPostResponse(row, handle, playback)
		}
	}
	return BuildPostResponse(row, handle)
}

func buildPostVideoView(row *PostRow, playback PlaybackURLBuilder) *PostVideoView {
	if row == nil || len(row.RawEmbed) == 0 || playback == nil {
		return nil
	}
	var embed struct {
		Type  string `json:"$type"`
		Video struct {
			Ref struct {
				Link string `json:"$link"`
			} `json:"ref"`
			MIMEType string `json:"mimeType"`
			Size     int64  `json:"size"`
		} `json:"video"`
		Alt         string                `json:"alt"`
		AspectRatio *PostImageAspectRatio `json:"aspectRatio"`
		Captions    []struct {
			Lang string `json:"lang"`
			File struct {
				Ref struct {
					Link string `json:"$link"`
				} `json:"ref"`
				MIMEType string `json:"mimeType"`
				Size     int64  `json:"size"`
			} `json:"file"`
		} `json:"captions"`
	}
	if err := json.Unmarshal(row.RawEmbed, &embed); err != nil || embed.Type != "app.bsky.embed.video" ||
		embed.Video.MIMEType != "video/mp4" || embed.Video.Size <= 0 || embed.Video.Size > 300_000_000 ||
		embed.AspectRatio != nil && (embed.AspectRatio.Width <= 0 || embed.AspectRatio.Height <= 0) {
		return nil
	}
	parsedCID, err := cid.Parse(embed.Video.Ref.Link)
	if err != nil || parsedCID.String() != embed.Video.Ref.Link {
		return nil
	}
	var playlist, thumbnail, embedURL string
	if hosted, ok := playback.(interface {
		URLsWithEmbed(syntax.DID, syntax.CID) (string, string, string)
	}); ok {
		playlist, thumbnail, embedURL = hosted.URLsWithEmbed(syntax.DID(row.DID), syntax.CID(embed.Video.Ref.Link))
	} else {
		playlist, thumbnail = playback.URLs(syntax.DID(row.DID), syntax.CID(embed.Video.Ref.Link))
	}
	if playlist == "" {
		return nil
	}
	view := &PostVideoView{CID: embed.Video.Ref.Link, MIME: embed.Video.MIMEType, Size: embed.Video.Size, Alt: embed.Alt,
		AspectRatio: embed.AspectRatio, Playlist: playlist, Thumbnail: thumbnail, EmbedURL: embedURL}
	for _, caption := range embed.Captions {
		captionCID, err := cid.Parse(caption.File.Ref.Link)
		if err != nil || captionCID.String() != caption.File.Ref.Link || caption.File.MIMEType != "text/vtt" ||
			caption.File.Size <= 0 || caption.File.Size > 20_000 {
			continue
		}
		if _, err := language.Parse(caption.Lang); err != nil || strings.TrimSpace(caption.Lang) == "" {
			continue
		}
		view.Captions = append(view.Captions, PostVideoCaption{
			CID: caption.File.Ref.Link, Lang: caption.Lang,
			URI: "/v1/posts/" + url.PathEscape(row.DID) + "/" + url.PathEscape(row.Rkey) + "/video-captions/" + url.PathEscape(caption.File.Ref.Link),
		})
	}
	return view
}

func BuildQuoteView(row *QuoteViewRow, handle syntax.Handle, playbackBuilders ...PlaybackURLBuilder) *QuoteView {
	if row == nil {
		return nil
	}
	view := &QuoteView{State: row.State}
	if row.Post == nil || row.State != "visible" {
		return view
	}
	author := PostAuthor{
		DID:           row.Post.DID,
		Handle:        handle.String(),
		DisplayName:   row.Post.AuthorDisplayName,
		AvatarCID:     row.Post.AuthorAvatarCID,
		Customisation: defaultProfileCustomisationPointer(),
	}
	if avatar := synthBlobURL("avatar", row.Post.DID, row.Post.AuthorAvatarCID, row.Post.AuthorAvatarMime); avatar != "" {
		author.Avatar = &avatar
	}
	view.Post = &QuotePreviewPost{
		URI:            row.Post.URI,
		CID:            row.Post.CID,
		Text:           row.Post.Text,
		Sponsored:      row.Post.Sponsored,
		Crafts:         row.Post.Crafts,
		Author:         author,
		Images:         buildPostImageViews(row.Post),
		Project:        projectForResponse(row.Post.Project),
		CreatedAt:      row.Post.CreatedAt.UTC(),
		EditedAt:       postEditTimeUTC(row.Post.EditedAt),
		RecordRevision: row.Post.RecordRevision,
		ExternalImport: buildExternalImportResponse(row.Post.ExternalImportSource),
	}
	var playback PlaybackURLBuilder
	if len(playbackBuilders) > 0 {
		playback = playbackBuilders[0]
	}
	if playback == nil {
		playback, _ = video.NewPlaybackURLBuilder(video.PlaybackConfig{})
	}
	view.Post.Video = buildPostVideoView(row.Post, playback)
	if len(view.Post.Images) == 0 {
		view.Post.External = buildExternalResponse(row.Post)
	}
	return view
}

func buildExternalResponse(row *PostRow) *ExternalResponse {
	if row == nil || len(row.RawEmbed) == 0 {
		return nil
	}
	var embed struct {
		Type     string `json:"$type"`
		External struct {
			URI         string `json:"uri"`
			Title       string `json:"title"`
			Description string `json:"description"`
			Thumb       *struct {
				Ref struct {
					Link string `json:"$link"`
				} `json:"ref"`
				MIMEType string `json:"mimeType"`
				Size     int64  `json:"size"`
			} `json:"thumb"`
		} `json:"external"`
	}
	if err := json.Unmarshal(row.RawEmbed, &embed); err != nil || embed.Type != "app.bsky.embed.external" || embed.External.URI == "" || embed.External.Title == "" {
		return nil
	}
	response := &ExternalResponse{
		URI: embed.External.URI, Title: embed.External.Title, Description: embed.External.Description,
	}
	if thumb := embed.External.Thumb; thumb != nil && thumb.Ref.Link != "" && thumb.MIMEType != "" && thumb.Size > 0 {
		response.Thumb = &ExternalThumbResponse{
			CID: thumb.Ref.Link, MIME: thumb.MIMEType, Size: thumb.Size,
			URL: synthPostImageURL("feed_thumbnail", row.DID, thumb.Ref.Link, thumb.MIMEType),
		}
	}
	return response
}

func buildExternalImportResponse(source *string) *ExternalImportResponse {
	if source == nil || *source != "instagram" {
		return nil
	}
	return &ExternalImportResponse{Source: "instagram"}
}

func buildPostImageViews(row *PostRow) []PostImageView {
	if row == nil || len(row.Images) == 0 {
		return nil
	}
	var stored []storedPostImage
	if err := json.Unmarshal(row.Images, &stored); err != nil {
		return nil
	}
	out := make([]PostImageView, 0, len(stored))
	for _, img := range stored {
		view := PostImageView{
			CID:         img.CID,
			MIME:        img.MIME,
			Size:        img.Size,
			Alt:         img.Alt,
			AspectRatio: img.AspectRatio,
		}
		view.Thumb = synthPostImageURL("feed_thumbnail", row.DID, img.CID, img.MIME)
		view.Fullsize = synthPostImageURL("feed_fullsize", row.DID, img.CID, img.MIME)
		out = append(out, view)
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

func synthPostImageURL(kind, did, cid, mime string) string {
	if cid == "" || mime == "" {
		return ""
	}
	if name, ok := strings.CutPrefix(cid, "devmedia:"); ok {
		return devMediaURL(name)
	}
	ext, ok := postImageMimeExt[mime]
	if !ok {
		return ""
	}
	return "https://cdn.bsky.app/img/" + kind + "/plain/" + did + "/" + cid + "@" + ext
}

func devMediaURL(name string) string {
	base := strings.TrimRight(os.Getenv("CRAFTSKY_DEV_MEDIA_BASE_URL"), "/")
	if base == "" {
		base = "http://localhost:18080/v1/dev/media"
	}
	return base + "/" + name
}

func applyEngagementSummary(resp *PostResponse, summary EngagementSummary) {
	resp.LikeCount = summary.LikeCount
	resp.RepostCount = summary.RepostCount
	resp.QuoteCount = summary.QuoteCount
	resp.ReplyCount = summary.ReplyCount
	resp.ViewerHasLiked = summary.ViewerHasLiked
	resp.ViewerHasReposted = summary.ViewerHasReposted
	resp.ViewerHasReplied = summary.ViewerHasReplied
	resp.ViewerHasSaved = summary.ViewerHasSaved
	resp.ViewerSavedFolderID = summary.ViewerSavedFolderID
}

func derefOrEmpty(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}
