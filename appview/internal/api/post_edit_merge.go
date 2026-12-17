package api

import (
	"bytes"
	"encoding/json"
	"errors"
	"strings"

	craftskylex "social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/projectcatalog"
)

type postEditObjectMerger func(json.RawMessage, json.RawMessage) (json.RawMessage, error)

// Keep server-only fields on retained crafts, even if the picker reordered them.
func mergePostEditCrafts(base, changes json.RawMessage) (json.RawMessage, error) {
	var previous, selected []json.RawMessage
	if len(base) > 0 {
		if err := json.Unmarshal(base, &previous); err != nil {
			return nil, err
		}
	}
	invalid := &FieldError{Code: "validation_failed", Fields: map[string]string{"crafts": "choose up to three distinct crafts"}}
	if json.Unmarshal(changes, &selected) != nil || len(selected) > 3 {
		return nil, invalid
	}
	retained := map[string]json.RawMessage{}
	for _, raw := range previous {
		var craft craftskylex.FeedPost_Craft
		if err := json.Unmarshal(raw, &craft); err != nil {
			return nil, err
		}
		retained[craft.CraftType] = raw
	}
	seen := map[string]bool{}
	for i, raw := range selected {
		var craft craftskylex.FeedPost_Craft
		if json.Unmarshal(raw, &craft) != nil || strings.TrimSpace(craft.CraftType) == "" || seen[craft.CraftType] {
			return nil, invalid
		}
		seen[craft.CraftType] = true
		merged, err := mergeSupportedPostEditObject(retained[craft.CraftType], raw, []string{"craftType"}, nil)
		if err != nil {
			return nil, err
		}
		selected[i] = merged
	}
	return json.Marshal(selected)
}

func mergePostEditAspectRatio(base, changes json.RawMessage) (json.RawMessage, error) {
	return mergeSupportedPostEditObject(base, changes, []string{"width", "height"}, nil)
}

// mergeSupportedPostEditObject applies only a server-selected field inventory.
// Unknown authored siblings remain in the authoritative raw object.
func mergeSupportedPostEditObject(base, changes json.RawMessage, allowed []string, nested map[string]postEditObjectMerger) (json.RawMessage, error) {
	fields := map[string]json.RawMessage{}
	if len(base) != 0 && !bytes.Equal(bytes.TrimSpace(base), []byte("null")) {
		if err := json.Unmarshal(base, &fields); err != nil {
			return nil, err
		}
	}
	var patch map[string]json.RawMessage
	if err := json.Unmarshal(changes, &patch); err != nil {
		return nil, err
	}
	if patch == nil {
		return nil, errors.New("post edit requires an object")
	}
	for _, pair := range [][2]string{{"text", "facets"}, {"name", "nameFacets"}, {"designer", "designerFacets"}, {"publisher", "publisherFacets"}} {
		changed, present := patch[pair[0]]
		if _, supplied := patch[pair[1]]; !present || supplied {
			continue
		}
		var originalText, changedText string
		_ = json.Unmarshal(fields[pair[0]], &originalText)
		_ = json.Unmarshal(changed, &changedText)
		if originalText != changedText {
			delete(fields, pair[1])
		}
	}
	for key, value := range patch {
		known := false
		for _, field := range allowed {
			if field == key {
				known = true
				break
			}
		}
		if !known {
			return nil, errors.New("unsupported post edit field")
		}
		if bytes.Equal(bytes.TrimSpace(value), []byte("null")) {
			delete(fields, key)
			continue
		}
		if merge := nested[key]; merge != nil {
			merged, err := merge(fields[key], value)
			if err != nil {
				return nil, err
			}
			fields[key] = merged
		} else {
			fields[key] = value
		}
	}
	return json.Marshal(fields)
}

func mergePostProjectEdit(base, changes json.RawMessage) (json.RawMessage, error) {
	if len(base) == 0 || bytes.Equal(bytes.TrimSpace(base), []byte("null")) || bytes.Equal(bytes.TrimSpace(changes), []byte("null")) {
		return nil, errors.New("post type cannot be changed")
	}
	var original struct {
		Common struct {
			CraftType        string          `json:"craftType"`
			AdditionalCrafts json.RawMessage `json:"additionalCrafts"`
		}
		Details struct {
			Type             string          `json:"$type"`
			LegacyEmbroidery json.RawMessage `json:"legacyEmbroidery"`
		}
	}
	if err := json.Unmarshal(base, &original); err != nil {
		return nil, err
	}
	var patch map[string]json.RawMessage
	if err := json.Unmarshal(changes, &patch); err != nil {
		return nil, err
	}
	if original.Details.Type != "" {
		if _, supported := projectcatalog.DetailCraft(original.Details.Type); !supported {
			if _, changed := patch["details"]; changed {
				return nil, errors.New("unsupported project details must be preserved")
			}
		}
	}
	var newCommon struct {
		CraftType string `json:"craftType"`
	}
	if common, supplied := patch["common"]; supplied {
		if err := json.Unmarshal(common, &newCommon); err != nil {
			return nil, err
		}
	}
	promoting := newCommon.CraftType == projectcatalog.CrossStitchCraft && projectcatalog.IsLegacyEmbroideryCraft(original.Common.CraftType)
	if promoting {
		if _, err := projectcatalog.DropRedundantCrossStitchCraft(original.Common.AdditionalCrafts); err != nil {
			return nil, &FieldError{Code: "validation_failed", Fields: map[string]string{
				"project.common.additionalCrafts": "resolve the saved Cross-stitch entry before changing the primary craft",
			}}
		}
	}
	convertingDetails := promoting && original.Details.Type == projectcatalog.LegacyEmbroideryDetails
	if convertingDetails {
		var source map[string]json.RawMessage
		if err := json.Unmarshal(base, &source); err != nil {
			return nil, err
		}
		var err error
		source["details"], err = projectcatalog.CarryEmbroideryDetailsToCrossStitch(source["details"])
		if err != nil {
			return nil, err
		}
		base, err = json.Marshal(source)
		if err != nil {
			return nil, err
		}
	}
	keepingLegacyDetails := original.Details.Type == projectcatalog.CrossStitchDetails && len(original.Details.LegacyEmbroidery) > 0 &&
		(newCommon.CraftType == "" || newCommon.CraftType == projectcatalog.CrossStitchCraft)
	if (convertingDetails || keepingLegacyDetails) && bytes.Equal(bytes.TrimSpace(patch["details"]), []byte("null")) {
		// Clear editable fields without discarding the conversion metadata.
		patch["details"] = json.RawMessage(`{"projectType":null,"projectSubtype":null}`)
		var err error
		changes, err = json.Marshal(patch)
		if err != nil {
			return nil, err
		}
	}
	return mergeSupportedPostEditObject(base, changes, []string{"common", "details"}, map[string]postEditObjectMerger{
		"details": mergePostDetailsEdit,
		"common": func(base, changes json.RawMessage) (json.RawMessage, error) {
			merged, err := mergeProjectListEdit(base, changes, projectCommonKeys, map[string]postEditObjectMerger{
				"materials":        mergePostEditEntries(projectMaterialKeys),
				"additionalCrafts": mergePostEditEntries(projectCraftKeys),
				"patterns":         mergePostEditEntries(projectPatternKeys),
			}, projectPatternFields, "project.common.")
			if err != nil || !promoting {
				return merged, err
			}
			var common map[string]json.RawMessage
			if err := json.Unmarshal(merged, &common); err != nil {
				return nil, err
			}
			if additional, present := common["additionalCrafts"]; present {
				common["additionalCrafts"], err = projectcatalog.DropRedundantCrossStitchCraft(additional)
				if err != nil {
					return nil, err
				}
			}
			return json.Marshal(common)
		},
	})
}

func mergeProjectListEdit(base, changes json.RawMessage, allowed []string, nested map[string]postEditObjectMerger, keys projectListFields, path string) (json.RawMessage, error) {
	if keys.list == "" {
		return mergeSupportedPostEditObject(base, changes, allowed, nested)
	}
	var patch map[string]json.RawMessage
	if err := json.Unmarshal(changes, &patch); err != nil {
		return nil, err
	}
	legacy, hasLegacyEdit := patch[keys.legacy]
	list, hasListEdit := patch[keys.list]
	if keys == projectPatternFields && hasLegacyEdit && !hasListEdit {
		var edits map[string]json.RawMessage
		if json.Unmarshal(legacy, &edits) == nil && edits != nil && len(edits) == 0 {
			delete(patch, keys.legacy)
			unambiguous, err := json.Marshal(patch)
			if err != nil {
				return nil, err
			}
			return mergeSupportedPostEditObject(base, unambiguous, allowed, nested)
		}
	}
	if !hasLegacyEdit && !hasListEdit {
		return mergeSupportedPostEditObject(base, changes, allowed, nested)
	}
	fields := map[string]json.RawMessage{}
	if len(base) > 0 && !bytes.Equal(bytes.TrimSpace(base), []byte("null")) {
		if err := json.Unmarshal(base, &fields); err != nil {
			return nil, err
		}
	}
	effective := keys.effective(fields)
	if !hasListEdit {
		var originals []json.RawMessage
		if len(effective) > 0 {
			if err := json.Unmarshal(effective, &originals); err != nil {
				return nil, err
			}
		}
		if len(originals) > 1 {
			return nil, &FieldError{Code: "validation_failed", Fields: map[string]string{path + keys.list: "use the multi-entry editor to change these values"}}
		}
		list = json.RawMessage("[]")
		if string(legacy) != "null" {
			if keys == projectPatternFields {
				var original json.RawMessage
				if len(originals) == 1 {
					original = originals[0]
				}
				merged, err := mergeSupportedPostEditObject(original, legacy, projectPatternKeys, nil)
				if err != nil {
					return nil, err
				}
				legacy = merged
			}
			list = append(append(json.RawMessage{'['}, legacy...), ']')
		}
		// The singleton was already merged against the raw object above.
		fields[keys.list] = list
		delete(patch, keys.list)
	} else {
		if len(effective) > 0 {
			fields[keys.list] = effective
		}
		if string(list) == "null" {
			patch[keys.list] = json.RawMessage("[]")
		}
	}
	delete(fields, keys.legacy)
	delete(patch, keys.legacy)
	base, err := json.Marshal(fields)
	if err != nil {
		return nil, err
	}
	changes, err = json.Marshal(patch)
	if err != nil {
		return nil, err
	}
	return mergeSupportedPostEditObject(base, changes, allowed, nested)
}

func mergePostDetailsEdit(base, changes json.RawMessage) (json.RawMessage, error) {
	var original, patch struct {
		Type string `json:"$type"`
	}
	if len(base) > 0 {
		if err := json.Unmarshal(base, &original); err != nil {
			return nil, err
		}
	}
	if err := json.Unmarshal(changes, &patch); err != nil {
		return nil, err
	}
	variant := original.Type
	if patch.Type != "" {
		variant = patch.Type
	}
	spec, known := projectDetailEdits[variant]
	if !known {
		return nil, errors.New("unsupported project detail edit")
	}
	if variant != original.Type {
		base = nil
	}
	return mergeProjectListEdit(base, changes, strings.Fields(spec.fields), spec.childMergers(),
		projectToolSizeFields(variant), "project.details.")
}

func mergePostEditEntries(allowed []string) postEditObjectMerger {
	return mergePostEditEntryObjects(allowed, map[string]postEditObjectMerger{"aspectRatio": mergePostEditAspectRatio})
}

func mergePostEditEntryObjects(allowed []string, nested map[string]postEditObjectMerger) postEditObjectMerger {
	return func(base, changes json.RawMessage) (json.RawMessage, error) {
		var originals, entries []json.RawMessage
		if len(base) > 0 && !bytes.Equal(bytes.TrimSpace(base), []byte("null")) {
			if err := json.Unmarshal(base, &originals); err != nil {
				return nil, err
			}
		}
		if err := json.Unmarshal(changes, &entries); err != nil {
			return nil, err
		}
		if entries == nil {
			return nil, errors.New("post edit entries require an array")
		}
		result := make([]json.RawMessage, 0, len(entries))
		seen := map[int]bool{}
		for _, entry := range entries {
			var patch map[string]json.RawMessage
			if err := json.Unmarshal(entry, &patch); err != nil {
				return nil, err
			}
			var original json.RawMessage
			if raw, present := patch["existingIndex"]; present {
				var index int
				if bytes.Equal(bytes.TrimSpace(raw), []byte("null")) || json.Unmarshal(raw, &index) != nil || index < 0 || index >= len(originals) || seen[index] {
					return nil, errors.New("invalid retained post edit entry")
				}
				seen[index] = true
				original = originals[index]
				delete(patch, "existingIndex")
			}
			patchRaw, err := json.Marshal(patch)
			if err != nil {
				return nil, err
			}
			merged, err := mergeSupportedPostEditObject(original, patchRaw, allowed, nested)
			if err != nil {
				return nil, err
			}
			result = append(result, merged)
		}
		return json.Marshal(result)
	}
}
