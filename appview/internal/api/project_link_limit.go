package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/postutil"
)

const maxLinkedProjects = 10

var ErrProjectLinkLimit = errors.New("post links to more than ten distinct projects")

type projectLinkQuerier interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}

func ValidateProjectLinks(ctx context.Context, db projectLinkQuerier, owner syntax.DID, text string, facets json.RawMessage) error {
	return validateProjectLinkTargets(ctx, db, owner, postutil.ProjectLinkTargets(text, facets))
}

func validateProjectLinkTargets(ctx context.Context, db projectLinkQuerier, owner syntax.DID, targets []string) error {
	if len(targets) <= maxLinkedProjects {
		return nil
	}
	var count int
	err := db.QueryRow(ctx, `
		SELECT count(DISTINCT membership.make_uri)
		FROM craftsky_project_memberships membership
		JOIN craftsky_posts p ON p.uri=membership.uri
		WHERE p.uri=ANY($1::text[]) AND membership.top_level
		`+postVisibleModerationPredicate+relationshipTopLevelPredicate("$2")+postUnwarnedPredicate, targets, owner).Scan(&count)
	if err != nil {
		return fmt.Errorf("resolve linked project makes: %w", err)
	}
	if count > maxLinkedProjects {
		return ErrProjectLinkLimit
	}
	return nil
}

func (s *PostStore) ValidateProjectLinks(ctx context.Context, owner syntax.DID, text string, facets json.RawMessage) error {
	return ValidateProjectLinks(ctx, s.pool, owner, text, facets)
}

type projectLinkValidator interface {
	ValidateProjectLinks(context.Context, syntax.DID, string, json.RawMessage) error
}

func projectLinkLimitFieldError() *FieldError {
	return &FieldError{Code: "project_link_limit", Fields: map[string]string{"facets": "link to up to 10 distinct projects"}}
}
