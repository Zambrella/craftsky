package sourcevalidation_test

import (
	"social.craftsky/appview/internal/sourcevalidation"
	"social.craftsky/appview/internal/tap"
	"testing"
)

func TestCollectionBeforePosts(t *testing.T) {
	e := tap.Event{Collection: "social.craftsky.project.collection", Action: "create", Rkey: "3kabcde234567", Record: []byte(`{"$type":"social.craftsky.project.collection","createdAt":"2026-12-24T00:00:00Z","position":12,"name":"Wardrobe","items":[{"make":"3kabcde23456a"}]}`)}
	if r := sourcevalidation.Validate(e); r.StructuralStatus != sourcevalidation.Valid || r.SemanticStatus != sourcevalidation.Valid {
		t.Fatalf("%+v", r)
	}
}

func TestCollectionExternalReferences(t *testing.T) {
	for _, item := range []string{
		`{"make":"at://did:plc:bob/social.craftsky.feed.post/3kabcde23456a"}`,
		`{"make":"3kabcde23456a"},{"make":"3kabcde23456a"}`,
		`{"make":"3kabcde23456a","photo":{"source":"at://did:plc:bob/social.craftsky.feed.post/3kabcde23456a","image":"bafkreia7kykscvecx5ee2w6uduz4yaphmtgda4cm32rypblshwjgzxj6na"}}`,
	} {
		e := tap.Event{Collection: "social.craftsky.project.collection", Action: "create", Rkey: "3kabcde234567", Record: []byte(`{"$type":"social.craftsky.project.collection","createdAt":"2026-12-24T00:00:00Z","position":12,"name":"Wardrobe","items":[` + item + `]}`)}
		if r := sourcevalidation.Validate(e); r.StructuralStatus == sourcevalidation.Valid && r.SemanticStatus == sourcevalidation.Valid {
			t.Fatal("invalid reference accepted")
		}
	}
}
