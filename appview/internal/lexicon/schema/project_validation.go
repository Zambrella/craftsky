package schema

import (
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"

	lexicon "github.com/bluesky-social/indigo/atproto/lexicon"
	"social.craftsky/appview/internal/recordjson"
)

const projectPostNSID = "social.craftsky.feed.post"

// ProjectValidationError identifies a field from the embedded schema. The
// original validator error stays private because its text can include values.
type ProjectValidationError struct {
	Field   string
	Rule    string
	Message string
	cause   error
}

func (e *ProjectValidationError) Error() string { return "project validation failed" }
func (e *ProjectValidationError) Unwrap() error { return e.cause }

func ValidateProjectPost(raw json.RawMessage) *ProjectValidationError {
	err := ValidateCraftskyRecord(raw, projectPostNSID)
	if err == nil {
		return nil
	}
	failure := &ProjectValidationError{
		Field: "project", Rule: "invalid", Message: "Review your project details and try again.",
		cause: err,
	}
	var invalid *ValidationError
	if errors.As(err, &invalid) && invalid.Cause != nil {
		failure.cause = invalid.Cause
	}
	record, parseErr := recordjson.Parse(raw)
	root, schemaErr := craftskyCatalog.Resolve(projectPostNSID)
	if parseErr == nil && schemaErr == nil {
		def := root.Def.(lexicon.SchemaRecord).Record.Properties["project"]
		locateProjectFailure(failure, projectPostNSID, def, record["project"], "project", 0)
	}
	return failure
}

// Indigo reports the violated rule without its location. On rejection only,
// revalidate individual subtrees using the same catalog and validator. Paths
// come from schema properties and array positions, never submitted map keys.
func locateProjectFailure(failure *ProjectValidationError, nsid string, def lexicon.SchemaDef, value any, path string, depth int) bool {
	if depth >= 16 || len(path) > 160 {
		return false
	}
	err := checkProjectField(def, value)
	if err == nil {
		return false
	}

	failure.Field = path
	failure.Rule, failure.Message = projectValidationRule(err)
	locate := func(def lexicon.SchemaDef, value any, path string) bool {
		return locateProjectFailure(failure, nsid, def, value, path, depth+1)
	}
	resolve := func(ref string) {
		if strings.HasPrefix(ref, "#") {
			ref = nsid + ref
		}
		if next, err := craftskyCatalog.Resolve(ref); err == nil {
			base, _, _ := strings.Cut(ref, "#")
			locateProjectFailure(failure, base, lexicon.SchemaDef{Inner: next.Def}, value, path, depth+1)
		}
	}
	switch shape := def.Inner.(type) {
	case lexicon.SchemaRef:
		resolve(shape.Ref)
	case lexicon.SchemaUnion:
		if object, ok := value.(map[string]any); ok {
			if ref, ok := object["$type"].(string); ok &&
				(shape.Closed == nil || !*shape.Closed || slices.ContainsFunc(shape.Refs, func(allowed string) bool {
					return allowed == ref || (strings.HasPrefix(allowed, "#") && nsid+allowed == ref)
				})) {
				resolve(ref)
			}
		}
	case lexicon.SchemaObject:
		if object, ok := value.(map[string]any); ok {
			for _, name := range shape.Required {
				if _, present := object[name]; !present && len(path)+1+len(name) <= 160 {
					failure.Field, failure.Rule, failure.Message = path+"."+name, "required", "Add a value."
					return true
				}
			}
			keys := make([]string, 0, len(shape.Properties))
			for name := range shape.Properties {
				keys = append(keys, name)
			}
			slices.Sort(keys)
			for _, name := range keys {
				item, present := object[name]
				if present && (item != nil || !shape.IsNullable(name)) && locate(shape.Properties[name], item, path+"."+name) {
					break
				}
			}
		}
	case lexicon.SchemaArray:
		if values, ok := value.([]any); ok &&
			(shape.MinLength == nil || len(values) >= *shape.MinLength) &&
			(shape.MaxLength == nil || len(values) <= *shape.MaxLength) {
			for index, item := range values {
				if locate(shape.Items, item, fmt.Sprintf("%s[%d]", path, index)) {
					break
				}
			}
		}
	}
	return true
}

// ValidateRecord is Indigo's public entry point. Give the subtree a temporary
// record wrapper while keeping its original resolved references intact.
type projectFieldCatalog struct{ field lexicon.SchemaDef }

const projectFieldNSID = "social.craftsky.internal.projectField"

func (c projectFieldCatalog) Resolve(ref string) (*lexicon.Schema, error) {
	if ref != projectFieldNSID {
		return craftskyCatalog.Resolve(ref)
	}
	return &lexicon.Schema{Def: lexicon.SchemaRecord{
		Record: lexicon.SchemaObject{Properties: map[string]lexicon.SchemaDef{"value": c.field}},
	}}, nil
}

func checkProjectField(field lexicon.SchemaDef, value any) error {
	record := map[string]any{"$type": projectFieldNSID, "value": value}
	return lexicon.ValidateRecord(projectFieldCatalog{field}, record, projectFieldNSID, 0)
}

func projectValidationRule(err error) (rule, message string) {
	// Select only fixed strings. Indigo's error text may contain private input.
	switch text := err.Error(); {
	case strings.HasPrefix(text, "array length out of bounds:"):
		return "count", "Check how many entries you added."
	case strings.HasPrefix(text, "string length"):
		return "length", "Check the length of this text."
	case strings.HasPrefix(text, "required field missing:"):
		return "required", "Add a value."
	case strings.HasPrefix(text, "integer val outside specified range:"):
		return "range", "Enter a number within the allowed range."
	case strings.HasPrefix(text, "expected "), strings.HasPrefix(text, "union data "),
		strings.HasPrefix(text, "data did not match any variant of closed union:"):
		return "type", "Re-enter or select a value for this field."
	default:
		return "invalid", "Check the format or select a different value."
	}
}
