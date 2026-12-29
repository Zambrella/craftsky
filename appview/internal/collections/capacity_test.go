package collections

import (
	"bytes"
	"encoding/json"
	"reflect"
	"social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/lexicon/schema"
	"strings"
	"testing"

	"github.com/bluesky-social/indigo/atproto/atdata"
	"github.com/bluesky-social/indigo/atproto/syntax"
)

// Compare proposed layouts before schema generation. The image field reserves
// the Indigo string budget, not a valid CID. This is a codec-only measurement.
func TestCollectionCapacity(t *testing.T) {
	for _, n := range []int{32, 2048, 0} {
		prefix := ""
		if n > 0 {
			did, err := syntax.ParseDID("did:web:" + strings.Repeat("a", n-8))
			if err != nil {
				t.Fatal(err)
			}
			prefix = "at://" + did.String() + "/social.craftsky.feed.post/"
		}
		items := make([]any, 200)
		for i := range items {
			items[i] = map[string]any{
				"make": prefix + syntax.NewTID(int64(i+1), 0).String(),
				"photo": map[string]any{
					"source": prefix + syntax.NewTID(int64(i+201), 0).String(),
					"image":  strings.Repeat("b", atdata.MAX_CID_STRING_LEN),
				},
			}
		}
		first := items[0].(map[string]any)
		record := map[string]any{
			"$type":       "social.craftsky.project.collection",
			"name":        strings.Repeat("👩‍🚀", 45) + "abcde",
			"description": strings.Repeat("👩‍🚀", 454) + "abcdef",
			"createdAt":   "2026-12-24T00:00:00.000Z",
			"position":    int64(9007199254740991),
			"items":       items,
			"cover":       map[string]any{"make": first["make"], "photo": first["photo"], "x": int64(10000), "y": int64(10000)},
		}
		data, err := atdata.MarshalCBOR(record)
		if err != nil {
			t.Fatal(err)
		}
		t.Logf("DID bytes %d (0 = relative), CBOR bytes %d", n, len(data))
		if n == 0 && len(data) > 100_000 {
			t.Errorf("relative keys exceeded local size regression budget: %d", len(data))
		}
		decoded, err := atdata.UnmarshalCBOR(data)
		if err != nil {
			t.Fatal(err)
		}
		encoded, err := atdata.MarshalCBOR(decoded)
		if err != nil || !bytes.Equal(encoded, data) {
			t.Fatalf("record changed after round trip: %v", err)
		}
	}
}

func TestGeneratedCollectionRoundTrip(t *testing.T) {
	desc := strings.Repeat("👩‍🚀", 454) + "abcdef"
	r := craftsky.ProjectCollection{LexiconTypeID: "social.craftsky.project.collection", CreatedAt: "2026-12-24T00:00:00.000Z", Name: strings.Repeat("👩‍🚀", 45) + "abcde", Description: &desc, Position: 9007199254740991}
	for i := range MaxProjects {
		r.Items = append(r.Items, &craftsky.ProjectCollection_Item{
			Make:  syntax.NewTID(int64(i+1), 0).String(),
			Photo: &craftsky.ProjectCollection_Photo{Source: syntax.NewTID(int64(i+201), 0).String(), Image: "bafkreia7kykscvecx5ee2w6uduz4yaphmtgda4cm32rypblshwjgzxj6na"},
		})
	}
	r.Cover = &craftsky.ProjectCollection_Cover{Make: r.Items[0].Make, Photo: r.Items[0].Photo, X: 10000, Y: 10000}
	raw, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	if err := schema.ValidateCraftskyRecord(raw, r.LexiconTypeID); err != nil {
		t.Fatal(err)
	}
	var buf bytes.Buffer
	if err := r.MarshalCBOR(&buf); err != nil {
		t.Fatal(err)
	}
	t.Logf("generated record: %d bytes CBOR, %d JSON", buf.Len(), len(raw))
	var out craftsky.ProjectCollection
	if err := out.UnmarshalCBOR(&buf); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(out, r) {
		t.Fatal("generated record round trip changed data")
	}
}
