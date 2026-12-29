package collections

import (
	"testing"

	"github.com/bluesky-social/indigo/atproto/syntax"
)

const owner syntax.DID = "did:plc:alice"
const root syntax.ATURI = "at://did:plc:alice/social.craftsky.feed.post/3kabcde234567"
const update syntax.ATURI = "at://did:plc:alice/social.craftsky.feed.post/3kabcde23456a"

func TestValidateEditRejectsDuplicateMake(t *testing.T) {
	a := Project{root, root, true}
	b := Project{update, root, true}
	for _, p := range []Project{a, b} {
		if err := ValidateEdit(owner, nil, []Project{p}); err != nil {
			t.Fatal(err)
		}
	}
	if ValidateEdit(owner, nil, []Project{a, b}) == nil {
		t.Fatal("accepted two snapshots of the same make")
	}
	for _, p := range []Project{
		{root, "", true},
		{update, update, false},
		{"at://did:plc:bob/social.craftsky.feed.post/3kabcde23456a", update, true},
		{update, "at://did:plc:bob/social.craftsky.feed.post/3kabcde23456a", true},
	} {
		if ValidateEdit(owner, nil, []Project{p}) == nil {
			t.Errorf("accepted invalid candidate %+v", p)
		}
	}
}

func TestRetainedEntry(t *testing.T) {
	lost := Project{root, root, false}
	added := Project{update, update, true}
	if err := ValidateEdit(owner, []syntax.ATURI{root}, []Project{added, lost}); err != nil {
		t.Fatalf("cannot edit around unavailable make: %v", err)
	}
	if err := ValidateEdit(owner, []syntax.ATURI{root}, nil); err != nil {
		t.Fatal("removing last entry must be allowed")
	}
	if err := ValidateEdit(owner, []syntax.ATURI{}, []Project{lost}); err == nil {
		t.Fatal("removed entry reused its exception")
	}
}

func TestSelectionBounds(t *testing.T) {
	var items []Project
	for i := range 201 {
		uri := syntax.ATURI("at://did:plc:alice/social.craftsky.feed.post/" + syntax.NewTID(int64(i+1), 0).String())
		items = append(items, Project{uri, uri, true})
	}
	for _, n := range []int{0, 1, 199, 200, 201} {
		if (ValidateCreate(owner, items[:n]) == nil) != (n > 0 && n <= 200) {
			t.Errorf("create size %d", n)
		}
		if (ValidateEdit(owner, []syntax.ATURI{root}, items[:n]) == nil) != (n <= 200) {
			t.Errorf("edit size %d", n)
		}
	}
}
