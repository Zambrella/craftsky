package api

import (
	"strings"

	"social.craftsky/appview/internal/projectcatalog"
)

// SearchFieldContract is the executable allowlist for submitted keyword search.
// Unknown JSON, facets, URLs, identifiers, timestamps, commercial flags, and
// import provenance are deliberately excluded. See docs/development/search-fields.md.
type SearchFieldContract struct {
	Name       string
	SQL        string
	ValuesSQL  string
	Weight     string
	Project    bool
	Vocabulary bool
}

// Ordinary search uses one text document per field. Exact phrases also need
// the original text[] so adjacent entries cannot form a synthetic phrase.
func searchField(name, sql, weight string, project, vocabulary bool) SearchFieldContract {
	return SearchFieldContract{name, sql, "ARRAY[" + sql + "]::text[]", weight, project, vocabulary}
}

// Preserve list boundaries for multiword equivalents in craftsky_search_score.
func searchList(name, values, weight string, project, vocabulary bool) SearchFieldContract {
	return SearchFieldContract{name, "array_to_string(" + values + ",chr(31))", values, weight, project, vocabulary}
}

var submittedSearchFields = []SearchFieldContract{
	searchField("text", "p.text", "1.0", false, false),
	searchList("tags", distinctSearchTagsSQL("p.tags"), "0.2", false, false),
	searchField("project.common.title", "pp.common_title", "1.0", true, false),
	searchField("project.common.duration", "pp.common_duration", "0.3", true, false),
	searchList("project.common.materials.text", "pp.materials", "0.4", true, false),
	searchList("project.common.tags", distinctSearchTagsSQL("pp.project_tags"), "0.2", true, false),
	searchList("project.common.craftType/additionalCrafts", projectCraftValuesSQL, "0.4", true, true),
	searchField("project.common.status", "pp.common_status", "0.4", true, true),
	searchList("project.common.colors", "pp.colors", "0.4", true, true),
	searchList("project.common.designTags", "pp.design_tags", "0.2", true, true),
	searchField("project.details.projectType", projectItemTypeSQL, "0.4", true, true),
	searchField("project.details.projectSubtype", projectItemSubtypeSQL, "0.4", true, true),
	searchList("project.details.yarnWeight", "ARRAY[pp.knitting_yarn_weight,pp.crochet_yarn_weight]::text[]", "0.4", true, true),
	searchList("project.details.needleSizeMm/needleSizesMm", effectiveToolSizesSQL("knitting", "needleSizeMm", "needleSizesMm", "pp.knitting_needle_size_mm"), "0.3", true, false),
	searchList("project.details.hookSizeMm/hookSizesMm", effectiveToolSizesSQL("crochet", "hookSizeMm", "hookSizesMm", "pp.crochet_hook_size_mm"), "0.3", true, false),
	searchList("project.details.finishedSize/size/sizeMade", "ARRAY[pp.knitting_finished_size,pp.crochet_finished_size,pp.quilting_size,pp.sewing_size_made,"+macrameFinishedSizeSQL+","+weavingFinishedSizeSQL+"]::text[]", "0.3", true, false),
	searchField("project.details.fitNotes", "pp.sewing_fit_notes", "0.4", true, false),
	searchField("project.details.piecingTechnique", "pp.quilting_piecing_technique", "0.4", true, true),
	searchField("project.details.quiltingMethod", "pp.quilting_quilting_method", "0.4", true, true),
	searchList("project.details.gauge", "ARRAY[pp.knitting_gauge->>'stitches',pp.knitting_gauge->>'rows',pp.knitting_gauge->>'measurement',pp.knitting_gauge->>'unit',pp.crochet_gauge->>'stitches',pp.crochet_gauge->>'rows',pp.crochet_gauge->>'measurement',pp.crochet_gauge->>'unit']::text[]", "0.3", true, false),
	searchList("project.details.techniques.technique", detailObjectTermsSQL("knitting", "techniques", "technique")+" || "+detailObjectTermsSQL("crochet", "techniques", "technique")+" || "+detailObjectTermsSQL("sewing", "techniques", "technique"), "0.4", true, true),
	searchList("project.details.techniques.subtypes.subtype", detailNestedTermsSQL("knitting", "techniques", "subtypes", "subtype"), "0.4", true, true),
	searchList("project.details.methods", textArraySearchValuesSQL(knittingMethodsArraySQL)+" || "+textArraySearchValuesSQL(crochetMethodsArraySQL)+" || "+textArraySearchValuesSQL(feltingMethodsArraySQL), "0.4", true, true),
	searchList("project.details.method", embroideryEffectiveValuesSQL("method", detailObjectTermsSQL("embroidery", "methods", "method")), "0.4", true, true),
	searchList("project.details.style", embroideryEffectiveValuesSQL("style", detailNestedTermsSQL("embroidery", "methods", "styles", "style")), "0.4", true, true),
	searchList("project.details.draftingTechniques.technique", detailObjectTermsSQL("spinning", "draftingTechniques", "technique"), "0.4", true, true),
	searchList("project.details.plyingTechniques.technique", detailObjectTermsSQL("spinning", "plyingTechniques", "technique"), "0.4", true, true),
	searchField("project.details.applicationMethod", detailStringSQL("dyeing", "applicationMethod"), "0.4", true, true),
	searchList("project.details.knots.knot", detailObjectTermsSQL("macrame", "knots", "knot"), "0.4", true, true),
	searchField("project.details.loomType", detailStringSQL("weaving", "loomType"), "0.4", true, true),
	searchField("project.details.structure", detailStringSQL("weaving", "structure"), "0.4", true, true),
	searchField("project.details.form", detailStringSQL("felting", "form"), "0.4", true, true),
}

// Keep each pattern's fields separate, just like individual image alt texts.
var patternSearchFields = []SearchFieldContract{
	searchField("project.common.patterns.name", jsonStringSQL("pattern", "name"), "1.0", true, false),
	searchField("project.common.patterns.designer", jsonStringSQL("pattern", "designer"), "0.7", true, false),
	searchField("project.common.patterns.publisher", jsonStringSQL("pattern", "publisher"), "0.7", true, false),
	searchField("project.common.patterns.difficulty", jsonStringSQL("pattern", "difficulty"), "0.4", true, true),
	searchField("project.common.patterns.selfDrafted", "CASE WHEN pattern->'selfDrafted'='true'::jsonb THEN 'self drafted' END", "0.4", true, false),
}

const rawPatternsSQL = `pp.raw_project#>'{common,patterns}'`

const effectivePatternsSQL = `(CASE
	WHEN ` + rawPatternsSQL + ` IS NOT NULL THEN
		CASE WHEN jsonb_typeof(` + rawPatternsSQL + `)='array' THEN ` + rawPatternsSQL + ` ELSE '[]'::jsonb END
	WHEN jsonb_typeof(pp.raw_project#>'{common,pattern}')='object' THEN jsonb_build_array(pp.raw_project#>'{common,pattern}')
	ELSE jsonb_build_array(jsonb_build_object('name',pp.pattern_name,'designer',pp.pattern_designer,'publisher',pp.pattern_publisher,'difficulty',pp.pattern_difficulty,'selfDrafted',pp.pattern_self_drafted))
END)`

var patternNamesSQL = `(SELECT string_agg(` + jsonStringSQL("pattern", "name") + `, ' ') FROM jsonb_array_elements(` + effectivePatternsSQL + `) pattern)`

func patternFilterSQL(difficultyParam, selfDraftedParam string) string {
	return `(cardinality(` + difficultyParam + `::text[]) = 0 AND NOT ` + selfDraftedParam + `::boolean OR EXISTS (
		SELECT 1 FROM jsonb_array_elements(` + effectivePatternsSQL + `) pattern
		WHERE (cardinality(` + difficultyParam + `::text[]) = 0 OR ` + tokenFilterSQL(jsonStringSQL("pattern", "difficulty"), difficultyParam, `social[.]craftsky[.]feed[.]defs`) + `)
		AND (NOT ` + selfDraftedParam + `::boolean OR pattern->'selfDrafted'='true'::jsonb)
	))`
}

func tokenFilterSQL(value, param, tokenNSID string) string {
	strip := func(expression string) string {
		return `regexp_replace(lower(` + expression + `), '^` + tokenNSID + `#', '')`
	}
	return strip(value) + ` = ANY(ARRAY(SELECT ` + strip("filter_value") + ` FROM unnest(` + param + `::text[]) filter_value))`
}

var (
	knittingMethodsArraySQL = guardedArraySQL(detailObjectSQL("knitting") + `->'methods'`)
	feltingMethodsArraySQL  = effectiveDetailMethodsSQL("felting", `jsonb_build_array(`+detailStringSQL("felting", "method")+`)`)
	crochetMethodsArraySQL  = effectiveDetailMethodsSQL("crochet", `(SELECT coalesce(jsonb_agg(entry->'technique'),'[]'::jsonb)
		FROM jsonb_array_elements(`+guardedArraySQL(detailObjectSQL("crochet")+`->'techniques'`)+`) entry
		WHERE regexp_replace(lower(`+jsonStringSQL("entry", "technique")+`), '^social[.]craftsky[.]project[.]crochet[.]defs#', '') = 'tunisiancrochet')`)
	projectItemTypeSQL     = projectItemValueSQL("projectType", "_project_type")
	projectItemSubtypeSQL  = projectItemValueSQL("projectSubtype", "_project_subtype")
	macrameFinishedSizeSQL = detailStringSQL("macrame", "finishedSize")
	weavingFinishedSizeSQL = detailStringSQL("weaving", "finishedSize")
)

func effectiveDetailMethodsSQL(craft, fallback string) string {
	details := detailObjectSQL(craft)
	return `(CASE WHEN ` + details + ` ? 'methods' THEN ` + guardedArraySQL(details+`->'methods'`) + ` ELSE ` + fallback + ` END)`
}

func embroideryEffectiveValuesSQL(key, legacy string) string {
	details := detailObjectSQL("embroidery")
	return `(CASE WHEN ` + details + ` ? '` + key + `' THEN ARRAY[` + jsonStringSQL(details, key) + `] ELSE ` + legacy + ` END)`
}

func projectItemValueSQL(field, projectedSuffix string) string {
	var sql strings.Builder
	sql.WriteString("(CASE")
	for _, craft := range []string{"knitting", "crochet", "sewing", "quilting", "embroidery", "crossStitch", "punchNeedle", "macrame", "weaving", "felting", "dyeing"} {
		matchesCraft := "lower(pp.common_craft_type) = '" + strings.ToLower(craftTypePrefix+craft) + "'"
		value := detailStringSQL(craft, field)
		switch craft {
		case "knitting", "crochet", "sewing", "quilting":
			// Earlier projections can carry a literal craft with only the
			// typed columns. Raw details still require the canonical variant.
			matchesCraft += " OR (pp.raw_details IS NULL AND lower(pp.common_craft_type) = '" + craft + "')"
			value = "CASE WHEN pp.raw_details IS NULL THEN pp." + craft + projectedSuffix + " ELSE " + value + " END"
		case "dyeing":
			if field == "projectType" {
				legacy := `regexp_replace(` + detailStringSQL(craft, "materialForm") + `, '^([[:alnum:]]+)$', 'social.craftsky.project.dyeing#\1')`
				value = "CASE WHEN " + detailObjectSQL(craft) + " ? 'projectType' THEN " + value +
					" ELSE " + legacy + " END"
			}
		}
		sql.WriteString(" WHEN " + matchesCraft + " THEN " + value)
	}
	sql.WriteString(" END)")
	return sql.String()
}

func projectItemFilterSQL(param, field string) string {
	match := func(value string) string {
		return "nullif(lower(" + value + "),'') = ANY(" + param + "::text[])"
	}
	filter := match(projectItemSubtypeSQL)
	if field == "projectType" {
		// A known historical item can also match its current parent while the
		// original saved parent still matches directly.
		filter = match(projectItemTypeSQL) + " OR (" + projectItemTypeSQL + " IS NOT NULL AND " + filter + ")"
	}
	return "(cardinality(" + param + "::text[]) = 0 OR " + filter + ")"
}

func detailObjectSQL(craft string) string {
	entry, ok := projectcatalog.Craft(craftTypePrefix + craft)
	if !ok {
		panic("missing project search taxonomy for " + craft)
	}
	detailType := `pp.raw_details->>'$type'='` + entry.DetailsType + `'`
	if entry.ID == projectcatalog.CrossStitchCraft {
		// Promoted legacy records retain the original details in the source
		// projection. Their project type and subtype use the same vocabulary.
		detailType = `(` + detailType + ` OR pp.raw_details->>'$type'='` + projectcatalog.LegacyEmbroideryDetails + `')`
	}
	return `(CASE WHEN lower(pp.common_craft_type)='` + strings.ToLower(entry.ID) + `'
		AND ` + detailType + ` THEN pp.raw_details ELSE '{}'::jsonb END)`
}

func guardedArraySQL(value string) string {
	return `(CASE WHEN jsonb_typeof(` + value + `)='array' THEN ` + value + ` ELSE '[]'::jsonb END)`
}

func jsonStringSQL(object, field string) string {
	return `CASE WHEN jsonb_typeof(` + object + `->'` + field + `')='string' THEN ` + object + `->>'` + field + `' END`
}

func detailStringSQL(craft, field string) string {
	return jsonStringSQL(detailObjectSQL(craft), field)
}

func textArraySearchValuesSQL(array string) string {
	return `ARRAY(SELECT value#>>'{}' FROM jsonb_array_elements(` + array + `) value WHERE jsonb_typeof(value)='string')`
}

func effectiveToolSizesSQL(craft, singular, plural, legacyColumn string) string {
	details := detailObjectSQL(craft)
	return `CASE WHEN ` + details + ` ? '` + plural + `' THEN ` + textArraySearchValuesSQL(guardedArraySQL(details+`->'`+plural+`'`)) + ` ELSE ARRAY[coalesce(` + jsonStringSQL(details, singular) + `,` + legacyColumn + `)] END`
}

func detailObjectTermsSQL(craft, array, field string) string {
	return `ARRAY(SELECT ` + jsonStringSQL("entry", field) + ` FROM jsonb_array_elements(` + guardedArraySQL(detailObjectSQL(craft)+`->'`+array+`'`) + `) entry)`
}

func detailNestedTermsSQL(craft, array, items, field string) string {
	return `ARRAY(SELECT ` + jsonStringSQL("item", field) + ` FROM jsonb_array_elements(` + guardedArraySQL(detailObjectSQL(craft)+`->'`+array+`'`) + `) entry CROSS JOIN LATERAL jsonb_array_elements(` + guardedArraySQL(`entry->'`+items+`'`) + `) item)`
}

func distinctSearchTagsSQL(column string) string {
	return `ARRAY(SELECT DISTINCT lower(tag) COLLATE "C" FROM unnest(coalesce(` + column + `,'{}'::text[])) tag WHERE tag IS NOT NULL ORDER BY lower(tag) COLLATE "C")`
}

// Raw project JSON is already retained by projection. This expression lets new
// additional crafts participate without duplicating or rewriting source data.
const projectCraftValuesSQL = `(ARRAY[lower(pp.common_craft_type)] || ARRAY(
 SELECT DISTINCT lower(craft->>'craftType')
 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(pp.raw_project#>'{common,additionalCrafts}')='array'
 THEN pp.raw_project#>'{common,additionalCrafts}' ELSE '[]'::jsonb END) craft
 WHERE jsonb_typeof(craft->'craftType')='string'))`

const imageAltValuesSQL = `ARRAY(SELECT image->>'alt' FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p.images)='array' THEN p.images ELSE '[]'::jsonb END) image WHERE jsonb_typeof(image->'alt')='string')`

func submittedSearchFieldSQL(project bool, catalog string) (string, string) {
	fields, weights := []string{}, []string{}
	for _, field := range submittedSearchFields {
		if field.Project && !project {
			continue
		}
		expression := field.SQL
		if field.Vocabulary {
			// Labels, aliases and ancestors come from the pinned application
			// catalog, never arbitrary extension JSON or inferred data.
			expression = vocabularySearchValueSQL(expression, catalog)
		}
		fields = append(fields, expression)
		weights = append(weights, field.Weight)
	}
	fieldArray := `ARRAY[` + strings.Join(fields, ",") + `]::text[]`
	weightArray := `ARRAY[` + strings.Join(weights, ",") + `]::real[]`
	if project {
		for _, field := range patternSearchFields {
			expression := field.SQL
			if field.Vocabulary {
				expression = vocabularySearchValueSQL(expression, catalog)
			}
			fieldArray += ` || ARRAY(SELECT ` + expression + ` FROM jsonb_array_elements(` + effectivePatternsSQL + `) pattern)`
			weightArray += ` || array_fill(` + field.Weight + `::real,ARRAY[jsonb_array_length(` + effectivePatternsSQL + `)])`
		}
	}
	// Alt text is weighted per image so phrases cannot span unrelated images.
	return fieldArray + ` || ` + imageAltValuesSQL,
		weightArray + ` || array_fill(0.1::real,ARRAY[cardinality(` + imageAltValuesSQL + `)])`
}

func vocabularySearchValueSQL(expression, catalog string) string {
	return `array_to_string(ARRAY(SELECT term FROM unnest(string_to_array(coalesce(` + expression + `,''),chr(31))) value CROSS JOIN LATERAL jsonb_array_elements_text(coalesce(` + catalog + `::jsonb->lower(value),jsonb_build_array(value))) term),chr(31))`
}

// exactSearchValuesSQL emits one row per individual searchable value.
// Exclusions use authored text and canonical labels, without aliases or alt text.
func (a *AdvancedCriteria) exactSearchValuesSQL(catalog string, includeAlt bool) string {
	var common, projects []string
	add := func(field SearchFieldContract, values string) {
		if field.Project && a.PostType == "regular" {
			return
		}
		if catalog != "" && field.Vocabulary && !includeAlt {
			// SearchTerms stores the displayed label first, before aliases and parents.
			values = `ARRAY(SELECT coalesce(` + catalog + `::jsonb->lower(token)->>0,token)
                FROM unnest(` + values + `) AS source(token) WHERE token IS NOT NULL)`
		} else if catalog != "" && field.Vocabulary {
			values = `ARRAY(SELECT term FROM unnest(` + values + `) AS source(token)
				CROSS JOIN LATERAL jsonb_array_elements_text(coalesce(` + catalog + `::jsonb->lower(token),jsonb_build_array(token))) AS expanded(term)
				WHERE token IS NOT NULL)`
		}
		row := "(" + values + "," + field.Weight + ")"
		if field.Project {
			projects = append(projects, row)
		} else {
			common = append(common, row)
		}
	}
	for _, field := range submittedSearchFields {
		add(field, field.ValuesSQL)
	}
	for _, field := range patternSearchFields {
		add(field, `ARRAY(SELECT `+field.SQL+` FROM jsonb_array_elements(`+effectivePatternsSQL+`) pattern)`)
	}
	if includeAlt {
		common = append(common, "("+imageAltValuesSQL+",0.1)")
	}
	// Skip the project branch entirely for regular posts.
	rows := "VALUES " + strings.Join(common, ",")
	if len(projects) > 0 {
		rows += " UNION ALL SELECT * FROM (VALUES " + strings.Join(projects, ",") + ") project_fields WHERE p.is_project"
	}
	return "(" + rows + ") fields(parts, weight) CROSS JOIN LATERAL unnest(fields.parts) AS item(value)"
}
