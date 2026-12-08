package postutil

import "testing"

func TestCanonicalProjectPostLinksRequireLiteralPathSeparators(t *testing.T) {
	const valid = "at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaaaaa2"
	for _, test := range []struct {
		link string
		want string
	}{
		{"https://app.craftsky.social/posts/did:plc:alice/3aaaaaaaaaaa2", valid},
		{"https://app.craftsky.social/posts/did%3Aplc%3Aalice/3aaaaaaaaaaa2", valid},
		{"https://app.craftsky.social/posts/did:plc:alice%2F3aaaaaaaaaaa2", ""},
		{"https://app.craftsky.social/posts/did:plc:alice/3aaaaaaaaaaa2?focus=reply", ""},
		{"https://app.craftsky.social.example/posts/did:plc:alice/3aaaaaaaaaaa2", ""},
	} {
		if got := CanonicalPostTarget(test.link); got.String() != test.want {
			t.Errorf("target for %q = %q, want %q", test.link, got, test.want)
		}
	}
}
