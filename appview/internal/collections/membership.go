// Package collections validates the owner's ordered selection of project makes.
package collections

import (
	"errors"

	"github.com/bluesky-social/indigo/atproto/syntax"
)

const MaxProjects = 200

var ErrInvalidSelection = errors.New("invalid collection selection")

// Project is an AppView-resolved candidate, never a client eligibility claim.
type Project struct {
	Post     syntax.ATURI
	Make     syntax.ATURI
	Eligible bool
}

func ValidateEdit(owner syntax.DID, prior []syntax.ATURI, next []Project) error {
	if len(next) > MaxProjects {
		return ErrInvalidSelection
	}
	retained := make(map[syntax.ATURI]bool, len(prior))
	for _, makeURI := range prior {
		retained[makeURI] = true
	}
	seen := make(map[syntax.ATURI]bool, len(next))
	for _, p := range next {
		if seen[p.Make] || (!p.Eligible && !retained[p.Make]) {
			return ErrInvalidSelection
		}
		for _, u := range []syntax.ATURI{p.Post, p.Make} {
			if u.Authority().String() != owner.String() || u.Collection() != "social.craftsky.feed.post" || u.RecordKey() == "" {
				return ErrInvalidSelection
			}
		}
		seen[p.Make] = true
	}
	return nil
}

func ValidateCreate(owner syntax.DID, next []Project) error {
	if len(next) == 0 {
		return ErrInvalidSelection
	}
	return ValidateEdit(owner, nil, next)
}
