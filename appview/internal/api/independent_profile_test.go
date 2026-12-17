package api

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/testdb"
)

func TestIndependentProfileCopyAndReconnect(t *testing.T) {
	req, err := DecodeProfilePut(strings.NewReader(`{"syncBluesky":false,"blueskyCid":"source","displayName":"Maker","links":[{"rkey":"3m5abc2345672","url":"https://example.com/","title":"Shop","createdAt":"2026-10-27T12:00:00Z"}]}`))
	if err != nil {
		t.Fatal(err)
	}
	source := json.RawMessage(`{"$type":"app.bsky.actor.profile","displayName":"Original","description":"original bio"}`)
	current := []pdscommands.AuthoritativeRecord{{Record: source, CID: "source"}, {Record: json.RawMessage(`{"$type":"social.craftsky.actor.profile","future":42}`)}}
	records, err := buildSeparateProfile(current, req)
	if err != nil {
		t.Fatal(err)
	}
	if string(records[0]) != string(source) || strings.Contains(string(records[1]), "original bio") || !strings.Contains(string(records[1]), "Maker") {
		t.Fatal(string(records[1]))
	}
	public, editable, err := inlineProfileLinks("did:plc:alice", "local", records[1], true, false)
	if err != nil || len(public) != 1 || len(editable) != 1 || editable[0].Title != "Shop" {
		t.Fatalf("%v %v", editable, err)
	}
	req.BlueskyCID = "stale"
	if _, err := buildSeparateProfile(current, req); !errors.Is(err, pdscommands.ErrRepositoryConflict) {
		t.Fatal(err)
	}
	current[1].Record = records[1]
	*req.SyncBluesky = true
	synced, err := buildSeparateProfile(current, req)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(synced[1]), "Shop") || strings.Contains(string(synced[1]), "Maker") || !strings.Contains(string(synced[1]), "future") {
		t.Fatal(string(synced[1]))
	}
}

func TestIndependentProfileProjection(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := context.Background()
	_, err := pool.Exec(ctx, `INSERT INTO craftsky_profiles(did,crafts,record_cid) VALUES('did:plc:owner','{}','c');
 INSERT INTO bluesky_profiles(did,record_cid,display_name,description) VALUES('did:plc:owner','b','Blue','Bio')`)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ raw, name, bio string }{
		{`{}`, "Blue", "Bio"},
		{`{"syncBluesky":false}`, "", ""},
		{`{"syncBluesky":false,"displayName":"Maker"}`, "Maker", ""},
		{`{"syncBluesky":true,"displayName":"Maker"}`, "Blue", "Bio"},
	} {
		if _, err := pool.Exec(ctx, `UPDATE craftsky_profiles SET identity_record=$1`, tc.raw); err != nil {
			t.Fatal(err)
		}
		var name, bio string
		if err := pool.QueryRow(ctx, `SELECT coalesce(display_name,''),coalesce(description,'') FROM effective_profiles WHERE did='did:plc:owner'`).Scan(&name, &bio); err != nil || name != tc.name || bio != tc.bio {
			t.Fatalf("%s: %q %q %v", tc.raw, name, bio, err)
		}
	}
}
