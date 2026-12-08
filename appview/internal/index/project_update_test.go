package index

import (
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/tap"
)

func TestProjectPublicationOrderUsesTIDTimeAndURITieBreak(t *testing.T) {
	const prefix = "at://did:plc:owner/social.craftsky.feed.post/"
	publication := time.Date(2026, 5, 4, 12, 0, 0, 123000, time.UTC)
	key := syntax.NewTIDFromTime(publication, 5)
	event := tap.Event{
		DID: "did:plc:owner", Collection: "social.craftsky.feed.post",
		URI: syntax.ATURI(prefix + key.String()), Rkey: syntax.RecordKey(key),
	}
	order := postPublicationOrder(event.Rkey)
	if order == nil || *order != publication.UnixMicro() {
		t.Fatalf("TID %s should decode to the exact publication microsecond", key)
	}
	for _, tc := range []struct {
		name  string
		time  time.Time
		clock uint
		prior bool
	}{
		{"earlier", publication.Add(-time.Microsecond), 1023, true},
		{"same time smaller URI", publication, 4, true},
		{"same URI", publication, 5, false},
		{"same time larger URI", publication, 6, false},
		{"later", publication.Add(time.Microsecond), 0, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			uri := prefix + syntax.NewTIDFromTime(tc.time, tc.clock).String()
			if _, _, prior := earlierOwnedProjectPost(event, uri, *order); prior != tc.prior {
				t.Fatalf("prior = %v, want %v", prior, tc.prior)
			}
		})
	}
}
