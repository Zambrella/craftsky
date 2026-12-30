package challengecontent

import (
	"encoding/json"
	"net/netip"
	"net/url"
	"regexp"
	"strconv"
	"strings"

	"github.com/yuin/goldmark"
	"github.com/yuin/goldmark/ast"
	"github.com/yuin/goldmark/text"
)

type Run struct {
	Text     string `json:"text"`
	Strong   bool   `json:"strong,omitempty"`
	Emphasis bool   `json:"emphasis,omitempty"`
	Href     string `json:"href,omitempty"`
}

var domain = regexp.MustCompile(`(?i)^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*$`)

func PublicURL(raw string) string {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || u.User != nil || len(raw) > 2048 || strings.ContainsAny(raw, " \t\r\n\\") {
		return ""
	}
	if port := u.Port(); port != "" {
		if value, err := strconv.ParseUint(port, 10, 16); err != nil || value == 0 {
			return ""
		}
	}
	h := strings.ToLower(strings.TrimSuffix(u.Hostname(), "."))
	if ip, err := netip.ParseAddr(h); err == nil {
		ip = ip.Unmap()
		if ip.Zone() != "" || !ip.IsGlobalUnicast() || ip.IsPrivate() {
			return ""
		}
	} else if !domain.MatchString(h) || strings.HasSuffix(h, ".localhost") {
		return ""
	}
	return raw
}

func Markdown(source string) ([]Run, string) {
	b := []byte(source)
	doc := goldmark.DefaultParser().Parse(text.NewReader(b))
	// Reference-style links may reuse a long destination many times.
	hrefBudget := 64 * 1024
	var runs []Run
	var plain strings.Builder
	var walk func(ast.Node, Run, int)
	walk = func(n ast.Node, r Run, depth int) {
		if depth > 32 {
			return
		}
		add := func(v string) {
			if v == "" {
				return
			}
			plain.WriteString(v)
			r.Text = v
			runs = append(runs, r)
		}
		switch v := n.(type) {
		case *ast.Text:
			add(string(v.Segment.Value(b)))
			if v.SoftLineBreak() || v.HardLineBreak() {
				add("\n")
			}
			return
		case *ast.String:
			add(string(v.Value))
			return
		case *ast.Heading:
			r.Strong = true
		case *ast.Emphasis:
			if v.Level == 2 {
				r.Strong = true
			} else {
				r.Emphasis = true
			}
		case *ast.Link:
			// Emit one clickable label even when it contains nested emphasis.
			start, offset := len(runs), plain.Len()
			for child := n.FirstChild(); child != nil; child = child.NextSibling() {
				walk(child, r, depth+1)
			}
			r.Text = plain.String()[offset:]
			if r.Text != "" {
				if href := PublicURL(string(v.Destination)); href != "" && hrefBudget > 0 {
					encoded, _ := json.Marshal(href)
					if len(encoded) <= hrefBudget {
						r.Href = href
						hrefBudget -= len(encoded)
					}
				}
				runs = append(runs[:start], r)
			}
			return
		case *ast.ListItem:
			add("• ")
		case *ast.Document, *ast.List, *ast.Paragraph, *ast.TextBlock:
		default:
			return
		}
		for child := n.FirstChild(); child != nil; child = child.NextSibling() {
			walk(child, r, depth+1)
		}
		if n.Type() == ast.TypeBlock && !strings.HasSuffix(plain.String(), "\n") {
			add("\n")
		}
	}
	walk(doc, Run{}, 0)
	// Preserve readable content if excessive fragmentation would exceed
	// the proxy response budget or overwhelm native layout.
	if len(runs) > 4096 {
		runs = []Run{{Text: plain.String()}}
	}
	preview := []rune(strings.Join(strings.Fields(plain.String()), " "))
	if len(preview) > 200 {
		preview = preview[:200]
	}
	return runs, string(preview)
}
