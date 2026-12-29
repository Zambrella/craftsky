package api

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strconv"
	"strings"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/collections"
	"social.craftsky/appview/internal/collectionsdb"
	"social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/middleware"
)

type CollectionImage struct {
	Source syntax.ATURI  `json:"source"`
	Image  PostImageView `json:"image"`
	Video  bool          `json:"video,omitempty"`
}

type CollectionMake struct {
	MakeURI syntax.ATURI      `json:"makeUri"`
	PostURI syntax.ATURI      `json:"postUri"`
	Title   string            `json:"title"`
	Choices []CollectionImage `json:"choices"`
}

func (m *CollectionMake) selectImage(choice *collections.Photo) (CollectionImage, bool) {
	if m == nil {
		return CollectionImage{}, false
	}
	var media collections.Media
	images := make(map[collections.Photo]CollectionImage)
	for _, img := range m.Choices {
		p := collections.Photo{Source: img.Source, Image: syntax.CID(img.Image.CID)}
		images[p] = img
		if img.Video {
			media.Posters = append(media.Posters, p)
		} else {
			media.Photos = append(media.Photos, p)
		}
	}
	photo, _ := media.Select(choice)
	img, ok := images[photo]
	return img, ok
}

// CollectionMedia checks both the current destination and each historical
// source. Omitting the viewer always selects the more restrictive guest policy.
func (s *PostStore) CollectionMedia(ctx context.Context, owner, viewer syntax.DID, makes []string) (map[string]*CollectionMake, error) {
	return s.collectionMedia(ctx, owner, viewer, makes, nil)
}

// With a non-nil selection, only fetch the leading eligible photo source,
// deliberately selected historical sources and fallback video candidates.
// An editor needs the complete history to offer alternate photos.
func (s *PostStore) collectionMedia(ctx context.Context, owner, viewer syntax.DID, makes, selected []string) (map[string]*CollectionMake, error) {
	if len(makes) == 0 {
		return map[string]*CollectionMake{}, nil
	}
	if viewer == "" {
		ctx = withReadAudience(ctx, GuestAudience)
	}
	policy := projectHistoryPolicy(ctx) + postUnwarnedPredicate
	query := `
 WITH visible AS MATERIALIZED (
 SELECT cp.make_uri,p.uri AS destination,` + projectTargetLabel("$4") + ` AS title
 FROM craftsky_current_projects cp
 JOIN craftsky_posts p ON p.uri=cp.uri AND p.did=cp.did
 JOIN craftsky_project_posts pp ON pp.uri=p.uri
 WHERE cp.did=$1 AND cp.make_uri=ANY($3::text[])` + policy + `
 ), candidates AS (
 SELECT v.make_uri,v.destination,v.title,p.uri,p.images,p.record->'embed' AS embed,
 row_number() OVER (PARTITION BY v.make_uri ORDER BY
 (p.images->0 IS NOT NULL) DESC,(p.uri=v.destination) DESC, ` + projectTargetOrder + ` DESC,p.uri COLLATE "C" DESC) AS rank
 FROM visible v
 JOIN craftsky_project_memberships m ON m.make_uri=v.make_uri AND m.did=$1 AND m.top_level
 JOIN craftsky_posts p ON p.uri=m.uri AND p.did=m.did
 WHERE true ` + policy + `
 AND (p.images->0 IS NOT NULL OR p.record->'embed'->>'$type'='app.bsky.embed.video')
 )
 SELECT make_uri,destination,title,uri,images,embed FROM candidates
 WHERE $5::text[] IS NULL OR rank=1 OR uri=ANY($5::text[]) OR embed->>'$type'='app.bsky.embed.video'
 ORDER BY make_uri,rank`
	rows, err := s.pool.Query(ctx, query, owner, viewer, makes, projectCraftLabels, selected)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	result := make(map[string]*CollectionMake)
	for rows.Next() {
		var makeURI, dest, title string
		post := PostRow{DID: owner.String()}
		if err := rows.Scan(&makeURI, &dest, &title, &post.URI, &post.Images, &post.RawEmbed); err != nil {
			return nil, err
		}
		m := result[makeURI]
		if m == nil {
			m = &CollectionMake{MakeURI: syntax.ATURI(makeURI), PostURI: syntax.ATURI(dest), Title: title}
			result[makeURI] = m
		}
		for _, img := range buildPostImageViews(&post) {
			m.Choices = append(m.Choices, CollectionImage{Source: syntax.ATURI(post.URI), Image: img})
		}
		if video := buildPostVideoView(&post, s.videoPlayback); video != nil && video.Thumbnail != "" {
			m.Choices = append(m.Choices, CollectionImage{Source: syntax.ATURI(post.URI), Video: true, Image: PostImageView{CID: video.CID, Thumb: video.Thumbnail, Fullsize: video.Thumbnail, Alt: video.Alt, AspectRatio: video.AspectRatio}})
		}
	}
	return result, rows.Err()
}

type collectionTile struct {
	Choices []CollectionImage `json:"choices,omitempty"`
	MakeURI syntax.ATURI      `json:"makeUri"`
	PostURI syntax.ATURI      `json:"postUri,omitempty"`
	Title   string            `json:"title,omitempty"`
	Media   *CollectionImage  `json:"media,omitempty"`
}
type collectionView struct {
	Cursor      string                      `json:"cursor,omitempty"`
	Contains    bool                        `json:"contains,omitempty"`
	DID         syntax.DID                  `json:"did"`
	Rkey        string                      `json:"rkey"`
	Name        string                      `json:"name"`
	Description *string                     `json:"description,omitempty"`
	Count       int                         `json:"count"`
	Cover       *CollectionImage            `json:"cover,omitempty"`
	X           int64                       `json:"x"`
	Y           int64                       `json:"y"`
	Items       []collectionTile            `json:"items,omitempty"`
	CID         string                      `json:"cid,omitempty"`
	Record      *craftsky.ProjectCollection `json:"record,omitempty"`
}

// Preserve explicit cover settings in the owner record while the picker
// uses the first visible project for all collection surfaces.
const manualCollectionCovers = false

func collectionPresentation(owner syntax.DID, row collectionsdb.ReadCollectionRecordsRow, rec *craftsky.ProjectCollection, media map[string]*CollectionMake, detail, editing bool) collectionView {
	view := collectionView{DID: owner, Rkey: row.Rkey, Name: rec.Name, X: 5000, Y: 5000}
	if detail {
		view.Description = rec.Description
	}
	if editing {
		view.CID = row.Cid.String
		if detail {
			view.Record = rec
		}
	}
	for _, entry := range rec.Items {
		uri := postURI(owner, entry.Make)
		makeView := media[uri.String()]
		image, ok := makeView.selectImage(photoChoice(owner, entry.Photo))
		tile := collectionTile{MakeURI: uri}
		if ok {
			view.Count++
			tile.Media = &image
			if editing && detail {
				tile.Choices = makeView.Choices
			}
			tile.Title = makeView.Title
			tile.PostURI = makeView.PostURI
			if view.Cover == nil {
				view.Cover = &image
			}
			if c := rec.Cover; manualCollectionCovers && c != nil && c.Make == entry.Make && c.Photo != nil {
				choice := photoChoice(owner, c.Photo)
				if validChoice(makeView, choice) {
					selected, _ := makeView.selectImage(choice)
					view.Cover = &selected
					view.X, view.Y = c.X, c.Y
				}
			}
		}
		if detail && (ok || editing) {
			view.Items = append(view.Items, tile)
		}
	}
	return view
}

// The offset is in the already filtered sequence. Bind the cursor to this
// record revision to avoid stitching two different curation orders together.
func (v *collectionView) paginate(cursor, revision string) bool {
	// Visibility can change independently of the collection revision.
	digest := sha256.New()
	digest.Write([]byte(revision))
	for _, tile := range v.Items {
		digest.Write([]byte{0})
		digest.Write([]byte(tile.MakeURI))
	}
	revision = hex.EncodeToString(digest.Sum(nil))
	start := 0
	if cursor != "" {
		fields, err := envelope.DecodeCursor(cursor)
		if err != nil || fields["revision"] != revision {
			return false
		}
		raw, _ := fields["offset"].(string)
		start, err = strconv.Atoi(raw)
		if err != nil || start < 1 || start >= len(v.Items) {
			return false
		}
		v.Record = nil
	}
	end := min(start+20, len(v.Items))
	if end < len(v.Items) {
		v.Cursor, _ = envelope.EncodeCursor(map[string]any{"offset": strconv.Itoa(end), "revision": revision})
	}
	v.Items = v.Items[start:end]
	return true
}

func parseCollection(owner syntax.DID, row collectionsdb.ReadCollectionRecordsRow) (*craftsky.ProjectCollection, []string, error) {
	var rec craftsky.ProjectCollection
	if err := json.Unmarshal(row.RawRecord, &rec); err != nil {
		return nil, nil, err
	}
	if err := collections.ValidateRecord(&rec); err != nil {
		return nil, nil, err
	}
	keys := make([]string, len(rec.Items))
	for i, item := range rec.Items {
		keys[i] = postURI(owner, item.Make).String()
	}
	return &rec, keys, nil
}

func CollectionReadHandler(s *PostStore, resolver HandleResolver, guest bool) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "private, no-store")
		ctx := r.Context()
		run := middleware.GetRunID(ctx)
		var viewer syntax.DID
		if guest {
			ctx = withReadAudience(ctx, GuestAudience)
		} else {
			var ok bool
			viewer, ok = middleware.GetDID(ctx)
			if !ok {
				envelope.WriteError(w, 401, "unauthorized", "Sign in to continue.", run, nil)
				return
			}
		}
		missing := func() { envelope.WriteError(w, 404, "not_found", "Collection unavailable.", run, nil) }
		target := r.PathValue("rkey")
		mode := r.URL.Query().Get("view")
		if mode != "" && (target == "" || (mode != "gallery" && mode != "edit") || r.URL.Query().Get("cursor") != "") {
			envelope.WriteError(w, 400, "invalid_request", "Check the collection view.", run, nil)
			return
		}
		raw := r.PathValue("did")
		if target == "" {
			raw = strings.TrimPrefix(r.PathValue("handleOrDid"), "@")
		}
		owner, err := resolveToDID(ctx, raw, resolver)
		if err != nil {
			missing()
			return
		}
		args := collectionsdb.ReadCollectionRecordsParams{OwnerDid: owner.String(), Target: target}
		if cursor := r.URL.Query().Get("cursor"); cursor != "" && target == "" {
			decoded, e := envelope.DecodeCursor(cursor)
			args.AfterUri, _ = decoded["uri"].(string)
			pos, _ := decoded["position"].(string)
			args.AfterPosition, err = strconv.ParseInt(pos, 10, 64)
			if e != nil || err != nil || !strings.HasPrefix(args.AfterUri, "at://"+owner.String()+"/"+collectionNSID+"/") {
				envelope.WriteError(w, 400, "invalid_cursor", "Refresh the collections.", run, nil)
				return
			}
		}
		page := struct {
			Pending []collectionPending `json:"pending,omitempty"`
			Project *CollectionMake     `json:"project,omitempty"`
			Items   []collectionView    `json:"items"`
			Cursor  string              `json:"cursor,omitempty"`
		}{Items: []collectionView{}}
		var member string
		if post := r.URL.Query().Get("post"); post != "" && target == "" {
			if _, err := syntax.ParseTID(post); err != nil {
				missing()
				return
			}
			source, err := s.ReadProjectLinkTarget(ctx, postURI(owner, post), viewer)
			if err != nil {
				missing()
				return
			}
			member = source.MakeURI.String()
			// Owners also need unselected destinations in the membership picker.
			if viewer != owner {
				args.Member = member
			}
		}
		// Scan bounded batches until one more visible summary proves continuation.
		// A base64 cursor must never identify an excluded record.
		var lastVisible collectionsdb.ReadCollectionRecordsRow
		firstBatch := true
		for {
			records, err := collectionsdb.New(s.pool).ReadCollectionRecords(ctx, args)
			if err != nil {
				WriteCommandError(w, run, err, ctx)
				return
			}
			parsed := make([]craftsky.ProjectCollection, len(records))
			keys := []string{}
			for i, row := range records {
				rec, makes, err := parseCollection(owner, row)
				if err != nil {
					missing()
					return
				}
				parsed[i] = *rec
				keys = append(keys, makes...)
			}
			if member != "" {
				keys = append(keys, member)
			}
			var selected []string
			if (target == "" && (member == "" || owner != viewer)) || mode == "gallery" || viewer != owner {
				selected = []string{}
				for _, rec := range parsed {
					for _, item := range rec.Items {
						if item.Photo != nil {
							selected = append(selected, postURI(owner, item.Photo.Source).String())
						}
					}
					if rec.Cover != nil && rec.Cover.Photo != nil {
						selected = append(selected, postURI(owner, rec.Cover.Photo.Source).String())
					}
				}
			}
			media, err := s.collectionMedia(ctx, owner, viewer, keys, selected)
			if err != nil {
				WriteCommandError(w, run, err, ctx)
				return
			}
			if member != "" && firstBatch {
				if viewer == owner {
					page.Pending, err = s.pendingCollections(ctx, owner, syntax.ATURI(member))
					if err != nil {
						WriteCommandError(w, run, err, ctx)
						return
					}
				}
				m := media[member]
				if _, ok := m.selectImage(nil); !ok {
					envelope.WriteJSON(w, 200, page)
					return
				}
				if viewer == owner {
					page.Project = m
				}
			}
			for i, row := range records {
				view := collectionPresentation(owner, row, &parsed[i], media, target != "", viewer == owner)
				if view.Count == 0 && viewer != owner {
					continue
				}
				if target != "" {
					// Compact galleries are bounded by the 200-entry record limit.
					// Legacy readers can still page through the revision-bound view.
					if mode == "gallery" {
						for i := range view.Items {
							view.Items[i].Choices = nil
						}
					}
					if mode == "" && !view.paginate(r.URL.Query().Get("cursor"), row.Uri+"|"+row.Cid.String+"|"+viewer.String()) {
						envelope.WriteError(w, 400, "invalid_cursor", "Refresh the collection.", run, nil)
						return
					}
					envelope.WriteJSON(w, 200, view)
					return
				}
				if member != "" {
					for _, entry := range parsed[i].Items {
						if postURI(owner, entry.Make).String() == member {
							view.Contains = true
							break
						}
					}
					if viewer != owner && !view.Contains {
						continue
					}
				}
				if len(page.Items) == 20 {
					page.Cursor, _ = envelope.EncodeCursor(map[string]any{"uri": lastVisible.Uri, "position": strconv.FormatInt(lastVisible.Position.Int64, 10)})
					envelope.WriteJSON(w, 200, page)
					return
				}
				lastVisible = row
				page.Items = append(page.Items, view)
			}
			if len(records) < 21 {
				break
			}
			last := records[len(records)-1]
			args.AfterUri, args.AfterPosition = last.Uri, last.Position.Int64
			firstBatch = false
		}
		if target != "" {
			missing()
			return
		}
		envelope.WriteJSON(w, 200, page)
	})
}
func PublicCollectionsHandler(store *PublicPageStore, resolver HandleResolver) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		CollectionReadHandler(store.posts, resolver, true).ServeHTTP(w, r)
	})
}
