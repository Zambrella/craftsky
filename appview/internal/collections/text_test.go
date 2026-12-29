package collections

import (
	"strings"
	"testing"
)

func TestCollectionText(t *testing.T) {
	for _, tc := range []struct {
		name, desc string
		ok         bool
	}{
		{strings.Repeat("e\u0301", 50), strings.Repeat("🪡", 500), true},
		{strings.Repeat("e\u0301", 51), "", false},
		{"a", strings.Repeat("🪡", 501), false},
		{" \t", "", false}, {"\xff", "", false},
		{"ab" + strings.Repeat("\u0301", 249), "", true},
		{"abc" + strings.Repeat("\u0301", 249), "", false},
		{"a", "abc" + strings.Repeat("\u0301", 2499), false},
	} {
		if (ValidateText(tc.name, tc.desc) == nil) != tc.ok {
			t.Errorf("name bytes %d, description bytes %d want valid %v", len(tc.name), len(tc.desc), tc.ok)
		}
	}
}
