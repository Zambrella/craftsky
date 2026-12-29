package api

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/collectionsdb"
	"social.craftsky/appview/internal/lexicon/craftsky"
)

func TestCollectionPages(t *testing.T) {
	var view collectionView
	for i := range 200 {
		if i >= 18 && i < 62 {
			continue
		}
		view.Items = append(view.Items, collectionTile{MakeURI: syntax.ATURI("at://did:plc:a/social.craftsky.feed.post/" + syntax.NewTIDNow(0).String())})
	}
	var cursor string
	seen := 0
	for {
		page := view
		if !page.paginate(cursor, "a") || len(page.Items) > 20 || len(page.Items) == 0 {
			t.Fatal("invalid page")
		}
		for _, item := range page.Items {
			if item.MakeURI != view.Items[seen].MakeURI {
				t.Fatal("reordered")
			}
			seen++
		}
		if page.Cursor == "" {
			break
		}
		cursor = page.Cursor
		changed := view
		if changed.paginate(cursor, "b") {
			t.Fatal("accepted changed revision")
		}
	}
	if seen != 156 {
		t.Fatal(seen)
	}
}

func TestCollectionPagesChangedVisibility(t *testing.T) {
	var v collectionView
	for i := range 25 {
		v.Items = append(v.Items, collectionTile{MakeURI: syntax.ATURI(fmt.Sprint(i))})
	}
	page := v
	if !page.paginate("", "a") {
		t.Fatal("first")
	}
	v.Items = v.Items[1:]
	if v.paginate(page.Cursor, "a") {
		t.Fatal("cursor skipped a visible make")
	}
}
func TestCollectionPreserveExtensions(t *testing.T) {
	old := json.RawMessage(`{"future":9007199254740993,"description":"clear","items":[{"make":"a","extra":"x"},{"make":"b","extra":"y"}]}`)
	next := craftsky.ProjectCollection{Items: []*craftsky.ProjectCollection_Item{{Make: "b"}, {Make: "a"}}}
	data, err := mergeCollectionRecord(old, &next)
	if err != nil || !strings.Contains(string(data), `"future":9007199254740993`) || !strings.Contains(string(data), `"items":[{"extra":"y","make":"b"},{"extra":"x","make":"a"}]`) || strings.Contains(string(data), "clear") {
		t.Fatal(string(data), err)
	}
}

func TestCollectionCoverFollowsFirstVisibleProject(t *testing.T) {
	const owner = "did:plc:alice"
	a, b := "3kabcde234567", "3kabcde23456a"
	photo := func(key, cid string) CollectionImage {
		return CollectionImage{Source: postURI(owner, key), Image: PostImageView{CID: cid}}
	}
	media := map[string]*CollectionMake{
		postURI(owner, a).String(): {Choices: []CollectionImage{photo(a, "default"), photo(a, "chosen")}},
		postURI(owner, b).String(): {Choices: []CollectionImage{photo(b, "other")}},
	}
	rec := &craftsky.ProjectCollection{Items: []*craftsky.ProjectCollection_Item{{Make: a, Photo: &craftsky.ProjectCollection_Photo{Source: a, Image: "chosen"}}, {Make: b}}, Cover: &craftsky.ProjectCollection_Cover{Make: b, Photo: &craftsky.ProjectCollection_Photo{Source: b, Image: "other"}}}
	check := func(want string) {
		t.Helper()
		view := collectionPresentation(owner, collectionsdb.ReadCollectionRecordsRow{}, rec, media, true, true)
		if view.Cover == nil || view.Cover.Image.CID != want || view.X != 5000 || view.Y != 5000 || view.Record.Cover == nil {
			t.Fatalf("expected %s with preserved manual settings, got %+v", want, view)
		}
	}
	check("chosen")
	rec.Items[0], rec.Items[1] = rec.Items[1], rec.Items[0]
	check("other")
	delete(media, postURI(owner, b).String())
	check("chosen")
}
