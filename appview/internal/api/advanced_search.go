package api

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"social.craftsky/appview/internal/projectcatalog"
)

// Keep the complete /search/advanced?criteria= destination below the
// browser authentication continuation limit (2048 characters).
const advancedCriteriaMaxBytes = 1500

// AdvancedCriteria is the portable search definition. Never put viewer, cursor,
// or resolved relative times into the saved representation.
type AdvancedCriteria struct {
	Version                   int                 `json:"v"`
	PostType                  string              `json:"postType,omitempty"`
	Crafts                    []string            `json:"crafts,omitempty"`
	Keywords                  []string            `json:"keywords,omitempty"`
	KeywordMode               string              `json:"keywordMode,omitempty"`
	Hashtags                  []string            `json:"hashtags,omitempty"`
	HashtagMode               string              `json:"hashtagMode,omitempty"`
	ExcludedKeywords          []string            `json:"excludedKeywords,omitempty"`
	ExcludedHashtags          []string            `json:"excludedHashtags,omitempty"`
	ProjectFilters            map[string][]string `json:"projectFilters,omitempty"`
	Date                      string              `json:"date,omitempty"`
	From                      string              `json:"from,omitempty"`
	To                        string              `json:"to,omitempty"`
	Media                     string              `json:"media,omitempty"`
	Author                    string              `json:"author,omitempty"`
	Sort                      SearchSort          `json:"sort,omitempty"`
	fromInstant, untilInstant int64
}

func parseAdvancedRequest(r *http.Request) (ProjectSearchRequest, error) {
	var req ProjectSearchRequest
	q, err := url.ParseQuery(r.URL.RawQuery)
	if err != nil || len(q.Get("criteria")) > base64.RawURLEncoding.EncodedLen(advancedCriteriaMaxBytes) {
		return req, ErrSearchValidation
	}
	raw, err := base64.RawURLEncoding.Strict().DecodeString(q.Get("criteria"))
	if err != nil {
		return req, ErrSearchValidation
	}
	a, err := decodeAdvanced(raw)
	if err != nil {
		return req, err
	}
	for k, v := range q {
		if len(v) != 1 || !slices.Contains([]string{"criteria", "limit", "cursor", "fromInstant", "untilInstant"}, k) {
			return req, ErrSearchValidation
		}
	}
	if len(q.Get("cursor")) > 2048 {
		return req, ErrSearchValidation
	}
	if a.Date == "custom" {
		start, _ := time.Parse(time.DateOnly, a.From)
		end, _ := time.Parse(time.DateOnly, a.To)
		for i, key := range []string{"fromInstant", "untilInstant"} {
			value, err := time.Parse(time.RFC3339, q.Get(key))
			expected := []time.Time{start, end.AddDate(0, 0, 1)}[i]
			if err != nil || value.Sub(expected).Abs() > 14*time.Hour {
				return req, ErrSearchValidation
			}
			if i == 0 {
				a.fromInstant = value.Unix()
			} else {
				a.untilInstant = value.Unix()
			}
		}
		if a.untilInstant <= a.fromInstant {
			return req, ErrSearchValidation
		}
	} else if q.Has("fromInstant") || q.Has("untilInstant") {
		return req, ErrSearchValidation
	}
	req.Advanced = a
	req.Sort = a.Sort
	if req.Sort == "" {
		req.Sort = SearchSortChronological
	}
	req.Filters = map[string][]string{}
	for k, v := range a.ProjectFilters {
		req.Filters[k] = make([]string, len(v))
		for i, x := range v {
			req.Filters[k][i] = strings.ToLower(x)
		}
	}
	req.SelfDrafted = len(req.Filters["selfDrafted"]) != 0
	req.Filters["craftType"] = a.Crafts
	req.Limit, err = parseBoundedSearchLimit(q.Get("limit"), 20, 20)
	req.Cursor = q.Get("cursor")
	return req, err
}

func decodeAdvanced(raw []byte) (*AdvancedCriteria, error) {
	a := new(AdvancedCriteria)
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if !utf8.Valid(raw) || !uniqueAdvancedJSON(json.NewDecoder(bytes.NewReader(raw)), 0) || !json.Valid(raw) || len(raw) > advancedCriteriaMaxBytes || dec.Decode(a) != nil || a.Version != 1 {
		return nil, ErrSearchValidation
	}
	var err error
	a.Crafts, err = CanonicalCraftTypes(a.Crafts, false)
	if err != nil {
		return nil, err
	}
	slices.Sort(a.Crafts)
	size := 0
	for i, list := range []*[]string{&a.Keywords, &a.ExcludedKeywords, &a.Hashtags, &a.ExcludedHashtags} {
		if len(*list) > 10 {
			return nil, ErrSearchValidation
		}
		unique := (*list)[:0]
		for _, v := range *list {
			v = strings.TrimSpace(v)
			if v == "" || strings.ContainsAny(v, "\r\n") {
				return nil, ErrSearchValidation
			}
			if i >= 2 {
				v, err = NormalizeHashtagPathValue(v)
				if err != nil {
					return nil, err
				}
			} else {
				if strings.Contains(v, "\"") && !(strings.Count(v, "\"") == 2 && strings.HasPrefix(v, "\"") && strings.HasSuffix(v, "\"") && strings.TrimSpace(strings.Trim(v, "\"")) != "") {
					return nil, ErrSearchValidation
				}
				size += utf8.RuneCountInString(v)
			}
			if !slices.Contains(unique, v) {
				unique = append(unique, v)
			}
		}
		// Preserve adjacent terms such as "work in progress" for the matcher.
		if list != &a.Keywords {
			slices.Sort(unique)
		}
		*list = unique
	}
	if size > SearchMaxQueryLength || !a.valid() {
		return nil, ErrSearchValidation
	}
	canonical, err := json.Marshal(a)
	if err != nil || len(canonical) > advancedCriteriaMaxBytes {
		return nil, ErrSearchValidation
	}
	return a, nil
}

func (a *AdvancedCriteria) splitKeywords() (ordinary, phrases []string) {
	for _, word := range a.Keywords {
		if strings.HasPrefix(word, `"`) {
			phrases = append(phrases, word)
		} else {
			ordinary = append(ordinary, word)
		}
	}
	return ordinary, phrases
}

// Recent searches retain the submitted keywords for replay. Hash interchangeable
// orders together, except where changing the order changes a recognised alias
// (for example "work in progress" versus "in progress work").
func (a AdvancedCriteria) recentIdentity() ([]byte, error) {
	var concepts []string
	if a.KeywordMode != "any" {
		ordinary, _ := a.splitKeywords()
		plan, _, explicit := buildSearchMatchingPlan(strings.Join(ordinary, " "))
		if slices.ContainsFunc(plan, func(group []string) bool { return len(group) > 1 }) {
			// Keep every concept, including independent words left after
			// the matcher collapses multiple aliases for the same concept.
			for i, alternatives := range plan {
				if len(explicit[i]) > 1 {
					concepts = append(concepts, strings.Join(explicit[i], "|"))
					continue
				}
				concepts = append(concepts, alternatives[0])
			}
			slices.Sort(concepts)
		}
	}
	a.Keywords = slices.Clone(a.Keywords)
	slices.Sort(a.Keywords)
	return json.Marshal(struct {
		AdvancedCriteria
		Concepts []string `json:"concepts,omitempty"`
	}{a, concepts})
}

// encoding/json also matches case-insensitively. Links must use the same
// exact keys as the clients, even when both spellings occur together.
var advancedKeys = map[string]bool{
	"v": true, "postType": true, "crafts": true, "keywords": true, "keywordMode": true,
	"hashtags": true, "hashtagMode": true, "excludedKeywords": true, "excludedHashtags": true,
	"projectFilters": true, "date": true, "from": true, "to": true, "media": true, "author": true, "sort": true,
}

// Reject ambiguous inputs before decoding them into typed fields.
func uniqueAdvancedJSON(d *json.Decoder, depth int) bool {
	if depth > 3 {
		return false
	}
	tok, err := d.Token()
	if err != nil || tok == nil {
		return false
	}
	delimiter, ok := tok.(json.Delim)
	if !ok {
		return true
	}
	seen := map[string]bool{}
	for d.More() {
		if delimiter == '{' {
			key, err := d.Token()
			k, ok := key.(string)
			if err != nil || !ok || seen[k] || k == "" || (depth == 0 && !advancedKeys[k]) {
				return false
			}
			seen[k] = true
		}
		if !uniqueAdvancedJSON(d, depth+1) {
			return false
		}
	}
	_, err = d.Token()
	return err == nil
}

func (a *AdvancedCriteria) valid() bool {
	one := func(v string, opts ...string) bool { return v == "" || slices.Contains(opts, v) }
	if !one(a.PostType, "regular", "projects") || !one(a.Author, "me", "following") || !one(a.Media, "images", "video", "either", "text") || !one(string(a.Sort), "oldest", "popular", "relevant", "chronological") || a.Sort == "relevant" && len(a.Keywords) == 0 || !one(a.KeywordMode, "any", "all") || !one(a.HashtagMode, "any", "all") || !one(a.Date, "last24Hours", "last7Days", "last30Days", "last3Months", "lastYear", "custom") {
		return false
	}
	if a.Date == "custom" {
		from, e := time.Parse(time.DateOnly, a.From)
		to, f := time.Parse(time.DateOnly, a.To)
		if e != nil || f != nil || to.Before(from) {
			return false
		}
	} else if a.From != "" || a.To != "" {
		return false
	}
	if len(a.ProjectFilters) > 0 && a.PostType != "projects" {
		return false
	}
	total := 0
	for key, values := range a.ProjectFilters {
		if len(values) == 0 || len(values) > ProjectFilterMaxPerFamily {
			return false
		}
		total += len(values)
		if key == "selfDrafted" {
			if len(values) != 1 || values[0] != "true" {
				return false
			}
			continue
		}
		family := key
		switch key {
		case "status":
		case "patternDifficulty":
			family = "difficulty"
		default:
			if len(a.Crafts) != 1 {
				return false
			}
			craft := strings.TrimPrefix(a.Crafts[0], craftTypePrefix)
			switch key {
			case "projectItem":
				if craft == "spinning" {
					return false
				}
			case "embroideryStyle":
				if craft != "embroidery" {
					return false
				}
				family = "style"
			case "loomType":
				if craft != "weaving" {
					return false
				}
			case "knittingMethod", "crochetMethod", "embroideryMethod", "feltingMethod":
				if key != craft+"Method" {
					return false
				}
				family = "method"
			default:
				return false
			}
		}
		for _, v := range values {
			found := false
			for _, e := range projectcatalog.Current.Entries {
				if e.PreviewOnly || !strings.EqualFold(e.ID, v) {
					continue
				}
				if len(a.Crafts) == 1 && (e.Craft != "" && e.Craft != a.Crafts[0] || len(e.Crafts) > 0 && !slices.Contains(e.Crafts, a.Crafts[0])) {
					continue
				}
				if family == "projectItem" && (e.Family == "projectType" || e.Family == "projectSubtype") || e.Family == family {
					found = true
					break
				}
			}
			if !found {
				return false
			}
		}
		slices.Sort(values)
		a.ProjectFilters[key] = slices.Compact(values)
	}
	return total <= ProjectFilterMaxTotal && (a.PostType != "" || a.Date != "" || a.Author != "" || a.Media != "" || len(a.Crafts)+len(a.Keywords)+len(a.ExcludedKeywords)+len(a.Hashtags)+len(a.ExcludedHashtags) > 0)
}
