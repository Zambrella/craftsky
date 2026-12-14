package projectcatalog

import (
	"encoding/json"
	"errors"
	"strings"
)

const (
	CrossStitchCraft        = "social.craftsky.feed.defs#crossStitch"
	CrossStitchDetails      = "social.craftsky.project.crossStitch#details"
	LegacyEmbroideryDetails = "social.craftsky.project.embroidery#details"
)

type LegacyCrossStitchStatus int

const (
	NotLegacyCrossStitch LegacyCrossStitchStatus = iota
	LegacyCrossStitchMatch
	LegacyCrossStitchNeedsReview
)

type legacyCrossStitchProject struct {
	project          map[string]json.RawMessage
	common           map[string]json.RawMessage
	details          map[string]json.RawMessage
	additionalCrafts json.RawMessage
}

// LegacyCrossStitch classifies source JSON without changing the stored record.
func LegacyCrossStitch(raw json.RawMessage) LegacyCrossStitchStatus {
	_, status := inspectLegacyCrossStitch(raw)
	return status
}

func IsLegacyEmbroideryCraft(craft string) bool {
	switch strings.ToLower(strings.TrimSpace(craft)) {
	case "social.craftsky.feed.defs#embroidery", "embroidery":
		return true
	default:
		return false
	}
}

// PromoteLegacyCrossStitch returns a converted project for presentation or a
// new record write. The caller's source JSON stays intact.
func PromoteLegacyCrossStitch(raw json.RawMessage) (json.RawMessage, error) {
	legacy, status := inspectLegacyCrossStitch(raw)
	if status != LegacyCrossStitchMatch {
		return raw, nil
	}
	legacy.common["craftType"] = json.RawMessage(`"` + CrossStitchCraft + `"`)
	if legacy.additionalCrafts != nil {
		legacy.common["additionalCrafts"] = legacy.additionalCrafts
	}
	details, err := crossStitchDetails(legacy.project["details"], legacy.details)
	if err != nil {
		return nil, err
	}
	common, err := json.Marshal(legacy.common)
	if err != nil {
		return nil, err
	}
	legacy.project["details"] = details
	legacy.project["common"] = common
	return json.Marshal(legacy.project)
}

// CarryEmbroideryDetailsToCrossStitch preserves the source details when an
// author explicitly chooses Cross-stitch, including previous styles.
func CarryEmbroideryDetailsToCrossStitch(raw json.RawMessage) (json.RawMessage, error) {
	var details map[string]json.RawMessage
	if json.Unmarshal(raw, &details) != nil || rawString(details["$type"]) != LegacyEmbroideryDetails {
		return raw, nil
	}
	return crossStitchDetails(raw, details)
}

func crossStitchDetails(raw json.RawMessage, details map[string]json.RawMessage) (json.RawMessage, error) {
	converted := map[string]json.RawMessage{"$type": json.RawMessage(`"` + CrossStitchDetails + `"`)}
	for key, value := range details {
		switch key {
		case "projectType", "projectSubtype":
			converted[key] = value
		case "$type":
		case "style":
			if !isCrossStitchStyle(rawString(value)) {
				converted["legacyEmbroidery"] = raw
			}
		default:
			converted["legacyEmbroidery"] = raw
		}
	}
	return json.Marshal(converted)
}

func inspectLegacyCrossStitch(raw json.RawMessage) (legacyCrossStitchProject, LegacyCrossStitchStatus) {
	var legacy legacyCrossStitchProject
	if json.Unmarshal(raw, &legacy.project) != nil ||
		json.Unmarshal(legacy.project["common"], &legacy.common) != nil ||
		!IsLegacyEmbroideryCraft(rawString(legacy.common["craftType"])) ||
		json.Unmarshal(legacy.project["details"], &legacy.details) != nil ||
		rawString(legacy.details["$type"]) != LegacyEmbroideryDetails {
		return legacy, NotLegacyCrossStitch
	}
	status := legacyCrossStitchStyle(legacy.details)
	if status != LegacyCrossStitchMatch {
		return legacy, status
	}
	var err error
	legacy.additionalCrafts, err = DropRedundantCrossStitchCraft(legacy.common["additionalCrafts"])
	if err != nil {
		return legacy, LegacyCrossStitchNeedsReview
	}
	return legacy, status
}

// DropRedundantCrossStitchCraft removes plain duplicate additional craft IDs.
// A duplicate with other authored fields requires an explicit edit before
// conversion, so the migration cannot silently discard their metadata.
func DropRedundantCrossStitchCraft(raw json.RawMessage) (json.RawMessage, error) {
	if len(raw) == 0 {
		return raw, nil
	}
	var entries []json.RawMessage
	if err := json.Unmarshal(raw, &entries); err != nil {
		return nil, err
	}
	kept := make([]json.RawMessage, 0, len(entries))
	for _, entry := range entries {
		var craft map[string]json.RawMessage
		if err := json.Unmarshal(entry, &craft); err != nil {
			return nil, err
		}
		if !isCrossStitchCraft(rawString(craft["craftType"])) {
			kept = append(kept, entry)
		} else if len(craft) != 1 {
			return nil, errors.New("additional Cross-stitch contains saved data")
		}
	}
	if len(kept) == len(entries) {
		return raw, nil
	}
	return json.Marshal(kept)
}

func legacyCrossStitchStyle(details map[string]json.RawMessage) LegacyCrossStitchStatus {
	if style, present := details["style"]; present {
		if isCrossStitchStyle(rawString(style)) {
			return LegacyCrossStitchMatch
		}
		return NotLegacyCrossStitch
	}
	var methods []struct {
		Styles []struct{ Style string }
	}
	if json.Unmarshal(details["methods"], &methods) != nil {
		return NotLegacyCrossStitch
	}
	var matched, other bool
	for _, method := range methods {
		for _, style := range method.Styles {
			if isCrossStitchStyle(style.Style) {
				matched = true
			} else {
				other = true
			}
		}
	}
	if matched && other {
		return LegacyCrossStitchNeedsReview
	}
	if matched {
		return LegacyCrossStitchMatch
	}
	return NotLegacyCrossStitch
}

func isCrossStitchStyle(style string) bool {
	return strings.EqualFold(strings.TrimSpace(style), "social.craftsky.project.embroidery.defs#crossStitch") || isShortCrossStitch(style)
}

func isCrossStitchCraft(craft string) bool {
	return strings.EqualFold(strings.TrimSpace(craft), CrossStitchCraft) || isShortCrossStitch(craft)
}

func isShortCrossStitch(value string) bool {
	switch strings.ToLower(strings.TrimSpace(value)) {
	case "crossstitch", "cross-stitch", "cross stitch":
		return true
	default:
		return false
	}
}

func rawString(raw json.RawMessage) string {
	var value string
	_ = json.Unmarshal(raw, &value)
	return value
}
