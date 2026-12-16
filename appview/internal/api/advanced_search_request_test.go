package api

import (
	"encoding/base64"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"
)

func advancedRequest(t *testing.T, raw string) ProjectSearchRequest {
	t.Helper()
	r := httptest.NewRequest("GET", "/v1/search/advanced?criteria="+base64.RawURLEncoding.EncodeToString([]byte(raw)), nil)
	req, err := parseAdvancedRequest(r)
	if err != nil {
		t.Fatal(err)
	}
	return req
}
func TestAdvancedCodec(t *testing.T) {
	req := advancedRequest(t, `{"v":1,"keywords":["café","café","\"Sophie Scarf\""],"hashtags":["#Summer"],"author":"following","sort":"oldest"}`)
	if req.Advanced == nil || len(req.Advanced.Keywords) != 2 || req.Advanced.Hashtags[0] != "summer" || !strings.Contains(string(req.Sort), "oldest") {
		t.Fatalf("lost search: %+v", req)
	}
}

func TestAdvancedOrderedKeywords(t *testing.T) {
	req := advancedRequest(t, `{"v":1,"keywords":["work","in","progress","work","stocking","stitch"],"excludedKeywords":["wool","cotton","wool"]}`)
	a := req.Advanced
	if !slices.Equal(a.Keywords, []string{"work", "in", "progress", "stocking", "stitch"}) ||
		!slices.Equal(a.ExcludedKeywords, []string{"cotton", "wool"}) {
		t.Fatalf("unexpected keyword order: %v, exclusions: %v", a.Keywords, a.ExcludedKeywords)
	}
	plan, _, _ := buildSearchMatchingPlan(strings.Join(a.Keywords, " "))
	if len(plan) != 2 || !slices.Contains(plan[0], "wip") || !slices.Contains(plan[1], "stockinette") {
		t.Fatalf("lost multi-word synonyms: %v", plan)
	}
}

func TestAdvancedBounds(t *testing.T) {
	for _, raw := range []string{`{"v":1}`, `{"v":1,"author":"everyone","author":"me"}`, `{"v":1,"keywords":[""]}`, `{"v":1,"hashtags":["#bad tag"]}`, `{"v":1,"media":"malformed"}`, `{"v":1,"sort":"relevant","date":"last7Days"}`, `{"v":1,"keywords":["` + strings.Repeat("x", 257) + `"]}`, `{"v":1,"projectFilters":{"status":["finished"]}}`, `{"v":1,"date":"custom","from":"2026-12-31","to":"2026-12-01"}`} {
		if _, err := decodeAdvanced([]byte(raw)); err == nil {
			t.Errorf("accepted %s", raw)
		}
	}
}

func TestAdvancedMalformedRequest(t *testing.T) {
	for _, suffix := range []string{"&debug=privateCanary", "&criteria=dropped", "&limit=21", "&fromInstant=unexpected"} {
		r := httptest.NewRequest("GET", "/v1/search/advanced?criteria="+base64.RawURLEncoding.EncodeToString([]byte(`{"v":1,"keywords":["privateCanary"]}`))+suffix, nil)
		if _, err := parseAdvancedRequest(r); err == nil || strings.Contains(err.Error(), "privateCanary") {
			t.Errorf("unsafe validation %v", err)
		}
	}
}

func TestAdvancedRejectsIncompatibleMethod(t *testing.T) {
	if _, err := decodeAdvanced([]byte(`{"v":1,"postType":"projects","crafts":["knitting"],"projectFilters":{"knittingMethod":["social.craftsky.project.embroidery.defs#hand"]}}`)); err == nil {
		t.Fatal("accepted embroidery method for knitting")
	}
}

func TestAdvancedTransportBudget(t *testing.T) {
	prefix := `{"v":1,"keywords":["linen"]}`
	padded := prefix + strings.Repeat(" ", advancedCriteriaMaxBytes-len(prefix))
	if _, err := decodeAdvanced([]byte(padded)); err != nil {
		t.Fatal(err)
	}
	if _, err := decodeAdvanced([]byte(padded + " ")); err == nil {
		t.Error("accepted oversized input")
	}
	if n := len("/search/advanced?criteria=") + base64.RawURLEncoding.EncodedLen(len(padded)); n > 2048 {
		t.Errorf("auth path %d", n)
	}
}

func TestAdvancedLocalAndRollingDates(t *testing.T) {
	now := time.Date(2024, 5, 31, 12, 0, 0, 0, time.UTC)
	for preset, want := range map[string]string{"last24Hours": "2024-05-30", "last7Days": "2024-05-24", "last30Days": "2024-05-01", "last3Months": "2024-02-29", "lastYear": "2023-05-31"} {
		a := AdvancedCriteria{Date: preset}
		from, until := a.window(now)
		if from.Format(time.DateOnly) != want || !until.After(now) {
			t.Fatalf("%s %v %v", preset, from, until)
		}
	}
	raw := []byte(`{"v":1,"date":"custom","from":"2026-03-29","to":"2026-03-29"}`)
	r := httptest.NewRequest("GET", "/v1/search/advanced?criteria="+base64.RawURLEncoding.EncodeToString(raw)+"&fromInstant=2026-03-29T00:00:00Z&untilInstant=2026-03-29T23:00:00Z", nil)
	req, err := parseAdvancedRequest(r)
	if err != nil {
		t.Fatal(err)
	}
	from, until := req.Advanced.window(now)
	if until.Sub(from) != 23*time.Hour {
		t.Fatal("lost spring clock change")
	}
}

func TestAdvancedAmbiguousAuthor(t *testing.T) {
	raw := []byte(`{"v":1,"author":"me","aUthor":"","media":"images"}`)
	r := httptest.NewRequest("GET", "/v1/search/advanced?criteria="+base64.RawURLEncoding.EncodeToString(raw), nil)
	if req, err := parseAdvancedRequest(r); err == nil {
		t.Fatalf("accepted ambiguous author as %q", req.Advanced.Author)
	}
}

func TestAdvancedInvalidPersonalLinks(t *testing.T) {
	for _, raw := range []string{
		`{"v":1,"author":"me","sort":"relevant"}`,
		`{"v":1,"author":"me","date":"custom"}`,
		`{"v":1,"author":"me","postType":"projects","projectFilters":{"bogus":["x"]}}`,
		`{"v":1,"author":"me","date":"custom","from":"2025-02-29","to":"2025-03-02"}`,
		`{"v":1,"author":"me","postType":"projects","crafts":["social.craftsky.feed.defs#knitting"],"projectFilters":{"crochetMethod":["hand"]}}`,
		`{"v":1,"author":"me","excludedHashtags":["#bad tag"]}`,
	} {
		if _, err := decodeAdvanced([]byte(raw)); err == nil {
			t.Error("accepted", raw)
		}
	}
}
