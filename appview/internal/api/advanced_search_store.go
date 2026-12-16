package api

import (
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"social.craftsky/appview/internal/projectcatalog"
)

func bindAdvanced(args *[]any, v any) string {
	*args = append(*args, v)
	return fmt.Sprintf("$%d", len(*args))
}

func (a *AdvancedCriteria) sql(args *[]any, viewer string, now time.Time) (string, string, string) {
	bind := func(v any) string { return bindAdvanced(args, v) }
	scope := ` AND p.reply_root_uri IS NULL AND p.reply_parent_uri IS NULL
 AND (NOT p.is_project OR EXISTS(SELECT 1 FROM craftsky_current_projects cp WHERE cp.uri=p.uri))`
	switch a.PostType {
	case "projects":
		scope += " AND p.is_project"
	case "regular":
		scope += " AND NOT p.is_project"
	}
	switch a.Author {
	case "me":
		scope += " AND p.did=" + viewer
	case "following":
		scope += " AND (p.did=" + viewer + " OR EXISTS(SELECT 1 FROM pds_set_aggregates f WHERE f.kind='follow' AND f.actor_did=" + viewer + " AND f.subject_did=p.did))"
	}
	images := "jsonb_array_length(" + guardedArraySQL("p.images") + ")>0"
	video := "coalesce(p.record#>>'{embed,$type}'='app.bsky.embed.video',false)"
	switch a.Media {
	case "images":
		scope += " AND " + images
	case "video":
		scope += " AND " + video
	case "either":
		scope += " AND (" + images + " OR " + video + ")"
	case "text":
		scope += " AND NOT (" + images + " OR " + video + ")"
	}
	if a.Date != "" {
		from, until := a.window(now)
		scope += " AND p.created_at>=" + bind(from) + " AND p.created_at<" + bind(until)
	}
	var alternativeTag string
	if len(a.Hashtags)+len(a.ExcludedHashtags) > 0 {
		tags := "ARRAY(SELECT lower(trim(t)) FROM unnest(p.tags) t)"
		if len(a.Hashtags) > 0 {
			op := " && "
			if a.HashtagMode == "all" {
				op = " @> "
			}
			match := tags + op + bind(a.Hashtags) + "::text[]"
			// Both explicit Any flags opt into a union. Older links with independent
			// category modes retain their original intersection.
			if len(a.Keywords) > 0 && a.KeywordMode == "any" && a.HashtagMode == "any" {
				alternativeTag = match
			} else {
				scope += " AND " + match
			}
		}
		if len(a.ExcludedHashtags) > 0 {
			scope += " AND NOT (" + tags + " && " + bind(a.ExcludedHashtags) + "::text[])"
		}
	}
	if len(a.Keywords)+len(a.ExcludedKeywords) == 0 {
		return scope, "", " FROM eligible"
	}
	fields, weights := submittedSearchFieldSQL(true)
	fields = strings.ReplaceAll(fields, "$18", bind(projectcatalog.SearchTermsJSON))
	projection := ", " + fields + " AS search_fields, " + weights + " AS search_weights, EXISTS(SELECT 1 FROM unnest(p.langs) lang WHERE lower(split_part(lang,'-',1))='en') AS search_english"
	var conditions []string
	if len(a.ExcludedKeywords) > 0 {
		// Negative terms use original authored values, never alt text or expanded aliases.
		var originals []string
		for _, f := range submittedSearchFields {
			originals = append(originals, f.SQL)
		}
		raw := "ARRAY[" + strings.Join(originals, ",") + "]::text[]"
		for _, f := range patternSearchFields {
			raw += " || ARRAY(SELECT " + f.SQL + " FROM jsonb_array_elements(" + effectivePatternsSQL + ") pattern)"
		}
		projection += ", " + raw + " AS authored"
		conditions = append(conditions, `NOT EXISTS (SELECT 1 FROM unnest(authored) field CROSS JOIN unnest(`+bind(a.ExcludedKeywords)+`::text[]) term WHERE to_tsvector('simple',field) @@ phraseto_tsquery('simple',term))`)
	}
	if len(a.Keywords) > 0 {
		var tests, scores, reliable []string
		if alternativeTag != "" {
			projection += ", (" + alternativeTag + ") AS matched_hashtag"
			tests = append(tests, "matched_hashtag")
			reliable = append(reliable, "matched_hashtag")
			scores = append(scores, "matched_hashtag::int * 0.1")
		}
		var ordinary []string
		for _, word := range a.Keywords {
			if !strings.HasPrefix(word, "\"") {
				ordinary = append(ordinary, word)
				continue
			}
			exact := `EXISTS(SELECT 1 FROM unnest(search_fields) field WHERE to_tsvector('simple',field) @@ phraseto_tsquery('simple',` + bind(word) + `))`
			reliable = append(reliable, exact)
			tests = append(tests, exact)
			scores = append(scores, "CASE WHEN "+exact+" THEN 1.0 ELSE 0 END")
		}
		factor := "1"
		if len(ordinary) > 0 {
			exact := make([]string, 0, len(ordinary))
			for _, word := range ordinary {
				exact = append(exact, strings.ToLower(word))
			}
			factor = exactTagFactorSQL(bind(exact))
		}
		// All terms share one plan so at most one spelling correction is
		// permitted. Any terms are independent alternatives.
		if len(ordinary) > 1 && a.KeywordMode != "any" {
			ordinary = []string{strings.Join(ordinary, " ")}
		}
		for _, word := range ordinary {
			concepts, corrections := buildSearchMatchingPlan(word)
			if len(concepts) == 0 {
				concepts = [][]string{{word}}
			}
			raw, _ := json.Marshal(concepts)
			plan := bind(raw)
			score := "craftsky_search_score(search_fields,search_weights,search_english," + plan + "::jsonb)"
			reliable = append(reliable, score+" IS NOT NULL")
			if len(corrections) > 0 {
				data, _ := json.Marshal(corrections)
				dictionary, _ := json.Marshal(searchEquivalenceGroups)
				plans := correctionPlansSQL(plan, bind(data), bind(dictionary))
				score = "coalesce(" + score + ", (SELECT max(craftsky_search_score(search_fields,search_weights,search_english,alternative)) FROM unnest(ARRAY(WITH " + plans + " SELECT plan FROM correction_plans)) alternative))"
			}
			tests = append(tests, score+" IS NOT NULL")
			scores = append(scores, "coalesce("+score+",0)")
		}
		op := " AND "
		if a.KeywordMode == "any" {
			op = " OR "
		}
		conditions = append(conditions, "("+strings.Join(tests, op)+")")
		return scope, projection, ", (" + strings.Join(scores, " + ") + ")::double precision * " + factor + " AS relevance, (" + strings.Join(reliable, op) + ")::int AS match_tier FROM eligible WHERE " + strings.Join(conditions, " AND ")
	}
	return scope, projection, " FROM eligible WHERE " + strings.Join(conditions, " AND ")
}

func (a *AdvancedCriteria) window(now time.Time) (time.Time, time.Time) {
	now = now.UTC()
	until := now.Add(time.Microsecond)
	switch a.Date {
	case "custom":
		return time.Unix(a.fromInstant, 0), time.Unix(a.untilInstant, 0)
	case "last24Hours":
		return now.Add(-24 * time.Hour), until
	case "last7Days":
		return now.AddDate(0, 0, -7), until
	case "last30Days":
		return now.AddDate(0, 0, -30), until
	}
	months := -3
	if a.Date == "lastYear" {
		months = -12
	}
	first := now.AddDate(0, 0, 1-now.Day()).AddDate(0, months, 0)
	lastDay := first.AddDate(0, 1, -1).Day()
	return first.AddDate(0, 0, min(now.Day(), lastDay)-1), until
}
