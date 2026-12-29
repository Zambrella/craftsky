package collections

import (
	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/lexicon/craftsky"
)

// ValidateRecord checks local invariants only. Referenced updates may arrive later.
func ValidateRecord(r *craftsky.ProjectCollection) error {
	if r == nil || len(r.Items) > MaxProjects {
		return ErrInvalidSelection
	}
	var description string
	if r.Description != nil {
		description = *r.Description
	}
	if err := ValidateText(r.Name, description); err != nil {
		return err
	}
	seen := make(map[string]bool, len(r.Items))
	for _, item := range r.Items {
		if item == nil || seen[item.Make] {
			return ErrInvalidSelection
		}
		if _, err := syntax.ParseTID(item.Make); err != nil {
			return ErrInvalidSelection
		}
		seen[item.Make] = true
	}
	if r.Cover != nil && !seen[r.Cover.Make] {
		return ErrInvalidSelection
	}
	return nil
}
