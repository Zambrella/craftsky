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

func (a *AdvancedCriteria) sql(args *[]any, viewer string, now time.Time, sort SearchSort) (string, string, string) {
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
	var catalog string
	if a.PostType != "regular" {
		catalog = bind(projectcatalog.SearchTermsJSON)
	}
	var projection string
	var conditions []string
	if len(a.ExcludedKeywords) > 0 {
		projection += `, EXISTS(SELECT 1 FROM ` + a.exactSearchValuesSQL(catalog, false) + `
			CROSS JOIN unnest(` + bind(a.ExcludedKeywords) + `::text[]) term
			WHERE to_tsvector('simple',item.value) @@ phraseto_tsquery('simple',term)) AS excluded`
		conditions = append(conditions, "NOT excluded")
	}
	if len(a.Keywords) > 0 {
		var tests, scores, reliable, computed []string
		if alternativeTag != "" {
			projection += ", (" + alternativeTag + ") AS matched_hashtag"
			tests = append(tests, "matched_hashtag")
			reliable = append(reliable, "matched_hashtag")
			scores = append(scores, "matched_hashtag::int * 0.1")
		}
		ordinary, phrases := a.splitKeywords()
		if len(phrases) > 0 {
			projection += ", " + a.phraseScoreSQL(catalog, bind(phrases)) + " AS phrase_score"
			reliable = append(reliable, "phrase_score IS NOT NULL")
			tests = append(tests, "phrase_score IS NOT NULL")
			scores = append(scores, "coalesce(phrase_score,0)")
		}
		factor := "1"
		if len(ordinary) > 0 {
			fields, weights := advancedKeywordFieldsSQL(a.PostType, catalog)
			projection += ", " + fields + " AS search_fields, " + weights + " AS search_weights, EXISTS(SELECT 1 FROM unnest(p.langs) lang WHERE lower(split_part(lang,'-',1))='en') AS search_english"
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
		} else if a.KeywordMode == "any" {
			ordinary = groupAnySynonyms(ordinary)
		}
		for i, word := range ordinary {
			concepts, corrections, explicit := buildSearchMatchingPlan(word)
			if len(concepts) == 0 {
				concepts = [][]string{{word}}
			}
			raw := marshalSearchConcepts(concepts, explicit, a.KeywordMode != "any")
			plan := bind(raw)
			score := "craftsky_search_score(search_fields,search_weights,search_english," + plan + "::jsonb)"
			reliable = append(reliable, score+" IS NOT NULL")
			if len(corrections) > 0 {
				data, _ := json.Marshal(corrections)
				dictionary, _ := json.Marshal(searchEquivalenceGroups)
				plans := correctionPlansSQL(plan, bind(data), bind(dictionary))
				score = "coalesce(" + score + ", (SELECT max(craftsky_search_score(search_fields,search_weights,search_english,alternative)) FROM unnest(ARRAY(WITH " + plans + " SELECT plan FROM correction_plans)) alternative))"
				if sort == "relevant" {
					alias := fmt.Sprintf("term_score_%d", i)
					computed = append(computed, score+" AS "+alias)
					score = alias
				}
			}
			tests = append(tests, score+" IS NOT NULL")
			scores = append(scores, "coalesce("+score+",0)")
		}
		op := " AND "
		if a.KeywordMode == "any" {
			op = " OR "
		}
		conditions = append(conditions, "("+strings.Join(tests, op)+")")
		source := "eligible"
		if len(computed) > 0 {
			// OFFSET 0 prevents PostgreSQL from inlining the correction
			// subqueries twice, once for filtering and again for ordering.
			source = "(SELECT eligible.*, " + strings.Join(computed, ", ") + " FROM eligible OFFSET 0) scored"
		}
		return scope, projection, ", (" + strings.Join(scores, " + ") + ")::double precision * " + factor + " AS relevance, (" + strings.Join(reliable, op) + ")::int AS match_tier FROM " + source + " WHERE " + strings.Join(conditions, " AND ")
	}
	return scope, projection, " FROM eligible WHERE " + strings.Join(conditions, " AND ")
}

// Regular posts only search their own caption, tags and alt text. In a
// mixed search, avoid evaluating the project JSON expressions for every row.
func advancedKeywordFieldsSQL(postType, catalog string) (string, string) {
	if postType == "regular" {
		return submittedSearchFieldSQL(false, "")
	}
	fields, weights := submittedSearchFieldSQL(true, catalog)
	if postType == "projects" {
		return fields, weights
	}
	regularFields, regularWeights := submittedSearchFieldSQL(false, "")
	return "CASE WHEN p.is_project THEN " + fields + " ELSE " + regularFields + " END",
		"CASE WHEN p.is_project THEN " + weights + " ELSE " + regularWeights + " END"
}

// Each phrase earns 1.5 times a single keyword hit (0.1), once at its best
// field weight. NULL signals no hits, or an incomplete match in All mode.
func (a *AdvancedCriteria) phraseScoreSQL(catalog, phrases string) string {
	having := ""
	if a.KeywordMode != "any" {
		having = " HAVING count(*)=cardinality(" + phrases + "::text[])"
	}
	return `(SELECT 0.15 * sum(best) FROM (
		SELECT max(fields.weight) AS best FROM ` + a.exactSearchValuesSQL(catalog, true) + `
		CROSS JOIN unnest(` + phrases + `::text[]) WITH ORDINALITY AS q(term,idx)
		WHERE to_tsvector('simple',item.value) @@ phraseto_tsquery('simple',q.term)
		GROUP BY q.idx
	) hits` + having + ")"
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
