package challengecontent

import (
	"strings"
	"testing"
)

func TestIcon(t *testing.T) {
	wrap := func(body string) string { return `<svg viewBox="0 0 24 24">` + body + "</svg>" }
	check := func(raw string, want bool) {
		t.Helper()
		if (Icon(raw) != nil) != want {
			t.Errorf("wanted %v for %.100s", want, raw)
		}
	}
	circle := `<circle r="2"/>`
	check(wrap(circle), true)
	for i := -1; i <= 1; i++ {
		check(wrap(strings.Repeat(circle, 64+i)), i <= 0)
		check(wrap(strings.Repeat("<g>", 4+i)+circle+strings.Repeat("</g>", 4+i)), i <= 0)
		check(wrap(`<path d="M0 0`+strings.Repeat(" 1 1", 510+i)+`z"/>`), i <= 0)
		check(wrap(circle)+strings.Repeat(" ", 16384+i-len(wrap(circle))), i <= 0)
	}
	for _, s := range []string{`<g onclick="evil"/>`, `<path d="M0 0L1"/>`, `<circle r="NaN"/>`, `<image href="https://x"/>`, `<foreignObject/>`, `<script/>`, `<g xmlns="other"/>`, `<path d="M0 0" fill="url(#ref)"/>`} {
		check(wrap(s), false)
	}
	check(wrap(`<path fill="#123" d="M1 2h3v4Z"/><line x2="2"/><rect width="1" height="2"/><ellipse rx="3" ry="4"/><polygon points="1,2 3,4 5,6"/><polyline points="1 1 2 2"/>`), true)
}
