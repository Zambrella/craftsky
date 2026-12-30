package challengecontent

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestMarkdown(t *testing.T) {
	nodes, preview := Markdown("# Hello **there** & friends\n\n- [Sponsor](https://example.org)\n- [bad](javascript:evil)\n\n<script>secret</script>")
	b, _ := json.Marshal(nodes)
	if !strings.Contains(preview, "Hello there & friends") || !strings.Contains(string(b), "https://example.org") || strings.Contains(string(b), "javascript") || strings.Contains(string(b), "secret") {
		t.Fatal(preview, string(b))
	}
}

func TestPublicURL(t *testing.T) {
	const cover = "https://images.craftsky.social/event.png"
	if PublicURL(cover) != cover {
		t.Fatal("missing public artwork")
	}
	for _, raw := range []string{"", "://bad", "/event", "http://example.org", "data:text/plain,hi", "https://x:y@example.org", "https://localhost", "https://sub.localhost", "https://127.0.0.1", "https://192.168.1.10", "https://[::1]", "https://[fd00::1]", "https://[::ffff:127.0.0.1]", "https://example.org:99999/image", "https://example.org:0/image"} {
		if PublicURL(raw) != "" {
			t.Errorf("unexpected public URL %q", raw)
		}
	}
}

func TestChallengeLongLink(t *testing.T) {
	href := "https://example.org/" + strings.Repeat("a", 1900)
	label := strings.Repeat("a **b** ", 1200)
	runs, _ := Markdown("[" + label + "](" + href + ")")
	data, err := json.Marshal(runs)
	if err != nil || len(data) > 512*1024 || len(runs) == 0 || runs[0].Href != href || !strings.Contains(string(data), "b") {
		t.Fatalf("link expansion: %d bytes", len(data))
	}
}

func TestChallengeRepeatedEscapedLink(t *testing.T) {
	href := "https://example.org/?" + strings.Repeat("&", 1900)
	runs, _ := Markdown(strings.Repeat("[x][target] ", 100) + "\n\n[target]: " + href)
	data, err := json.Marshal(runs)
	if err != nil || len(data) > 80*1024 || len(runs) == 0 || runs[0].Href != href || strings.Count(string(data), `"text":"x"`) != 100 {
		t.Fatalf("escaped reference expansion: %d bytes", len(data))
	}
}
