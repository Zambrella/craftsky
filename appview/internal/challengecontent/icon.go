package challengecontent

import (
	"encoding/xml"
	"io"
	"math"
	"regexp"
	"strconv"
	"strings"
)

var attrs = map[string]string{"svg": "viewBox width height", "g": "", "path": "d", "circle": "cx cy r", "ellipse": "cx cy rx ry", "rect": "x y width height rx ry", "line": "x1 y1 x2 y2", "polygon": "points", "polyline": "points"}
var paint = regexp.MustCompile(`^(none|currentColor|#([a-fA-F0-9]{3}|[a-fA-F0-9]{6}))$`)
var numeric = regexp.MustCompile(`^[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?`)
var arity = map[byte]int{'M': 2, 'L': 2, 'H': 1, 'V': 1, 'C': 6, 'S': 4, 'Q': 4, 'T': 2, 'A': 7, 'Z': 0}

func number(s string) (float64, bool) {
	n, err := strconv.ParseFloat(s, 64)
	return n, err == nil && !math.IsInf(n, 0) && !math.IsNaN(n) && numeric.FindString(s) == s
}

func coordinates(s string) []float64 {
	var out []float64
	for s = strings.TrimSpace(s); s != ""; {
		token := numeric.FindString(s)
		n, ok := number(token)
		if !ok {
			return nil
		}
		out = append(out, n)
		s = strings.TrimSpace(s[len(token):])
		if strings.HasPrefix(s, ",") {
			s = strings.TrimSpace(s[1:])
			if s == "" {
				return nil
			}
		}
	}
	return out
}

func segments(s string) int {
	count := 0
	for s = strings.TrimSpace(s); s != ""; {
		cmd := s[0] &^ 32
		size, ok := arity[cmd]
		if !ok || count == 0 && cmd != 'M' {
			return 0
		}
		s = strings.TrimSpace(s[1:])
		if size == 0 {
			count++
			continue
		}
		end := strings.IndexAny(s, "MmLlHhVvCcSsQqTtAaZz")
		if end < 0 {
			end = len(s)
		}
		values := coordinates(s[:end])
		if len(values) == 0 || len(values)%size != 0 {
			return 0
		}
		if cmd == 'A' {
			for i := 0; i < len(values); i += 7 {
				if values[i] < 0 || values[i+1] < 0 {
					return 0
				}
				for _, v := range values[i+3 : i+5] {
					if v != 0 && v != 1 {
						return 0
					}
				}
			}
		}
		count += len(values) / size
		s = s[end:]
	}
	return count
}

func geometry(e xml.StartElement) (int, bool) {
	tag := e.Name.Local
	allowed, ok := attrs[tag]
	if !ok || e.Name.Space != "" {
		return 0, false
	}
	seen := map[string]bool{}
	ops := 1
	if tag == "g" || tag == "svg" {
		ops = 0
	}
	for _, a := range e.Attr {
		k, v := a.Name.Local, a.Value
		if a.Name.Space != "" || seen[k] {
			return 0, false
		}
		seen[k] = true
		switch k {
		case "xmlns":
			ok = tag == "svg" && v == "http://www.w3.org/2000/svg"
		case "fill", "stroke":
			ok = paint.MatchString(v)
		case "fill-rule":
			ok = v == "evenodd" || v == "nonzero"
		case "stroke-linecap":
			ok = v == "butt" || v == "round" || v == "square"
		case "stroke-linejoin":
			ok = v == "miter" || v == "round" || v == "bevel"
		default:
			if k != "stroke-width" && !strings.Contains(" "+allowed+" ", " "+k+" ") {
				return 0, false
			}
			switch k {
			case "viewBox":
				c := coordinates(v)
				ok = len(c) == 4 && c[2] > 0 && c[3] > 0
			case "points":
				c := coordinates(v)
				ops = len(c) / 2
				ok = len(c)%2 == 0 && ops >= 2 && (tag != "polygon" || ops >= 3)
			case "d":
				ops = segments(v)
				ok = ops > 0
			default:
				n, valid := number(v)
				ok = valid && (!strings.Contains(" r rx ry width height stroke-width ", " "+k+" ") || n >= 0)
			}
		}
		if !ok {
			return 0, false
		}
	}
	for _, k := range strings.Fields(map[string]string{"svg": "viewBox", "circle": "r", "ellipse": "rx ry", "rect": "width height", "polygon": "points", "polyline": "points", "path": "d"}[tag]) {
		if !seen[k] {
			return 0, false
		}
	}
	return ops, true
}

// RawToken retains namespace prefixes. Check nesting explicitly and accept only
// the default SVG namespace. No entity references or embedded documents.
func Icon(raw string) *string {
	if len(raw) > 16384 || strings.Contains(raw, "&") {
		return nil
	}
	d := xml.NewDecoder(strings.NewReader(raw))
	var stack []string
	nodes, ops := 0, 0
	for {
		tok, err := d.RawToken()
		if err == io.EOF {
			break
		}
		if err != nil {
			return nil
		}
		switch e := tok.(type) {
		case xml.StartElement:
			tag := e.Name.Local
			if (nodes == 0) != (tag == "svg") || nodes > 0 && len(stack) == 0 || len(stack) > 1 && stack[len(stack)-1] != "g" || tag == "g" && len(stack) > 4 {
				return nil
			}
			n, ok := geometry(e)
			if !ok {
				return nil
			}
			nodes++
			ops += n
			if nodes > 65 || ops > 512 {
				return nil
			}
			stack = append(stack, tag)
		case xml.EndElement:
			if len(stack) == 0 || e.Name.Space != "" || stack[len(stack)-1] != e.Name.Local {
				return nil
			}
			stack = stack[:len(stack)-1]
		case xml.CharData:
			if strings.TrimSpace(string(e)) != "" {
				return nil
			}
		default:
			return nil
		}
	}
	if len(stack) != 0 || ops == 0 {
		return nil
	}
	return &raw
}
