package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/auth"
)

var ErrProjectUpdateSourceUnavailable = errors.New("project update source is unavailable")

type ProjectUpdateSource struct {
	MakeURI     syntax.ATURI `json:"makeUri"`
	PreviousURI syntax.ATURI `json:"previousUri"`
}

type ProjectUpdateSeed struct {
	Source  *ProjectTarget      `json:"source"`
	Update  ProjectUpdateSource `json:"update"`
	Project json.RawMessage     `json:"project"`
}

func ValidateProjectUpdateSource(ctx context.Context, db projectLinkQuerier, owner syntax.DID, ref ProjectUpdateSource, allowMissingPredecessor bool) error {
	for _, uri := range []syntax.ATURI{ref.MakeURI, ref.PreviousURI} {
		if uri.Authority().DID() != owner || uri.Collection() != craftskyPostNSID {
			return ErrProjectUpdateSourceUnavailable
		}
		if _, err := syntax.ParseTID(uri.RecordKey().String()); err != nil {
			return ErrProjectUpdateSourceUnavailable
		}
	}
	if ref.MakeURI > ref.PreviousURI {
		return ErrProjectUpdateSourceUnavailable
	}
	var eligible bool
	err := db.QueryRow(ctx, `SELECT EXISTS (
		SELECT 1 FROM craftsky_project_memberships membership
		JOIN craftsky_posts p ON p.uri=membership.uri
		WHERE membership.did=$1 AND membership.make_uri=$2 AND membership.top_level
		  AND (p.uri=$3 OR ($4 AND NOT EXISTS (SELECT 1 FROM craftsky_posts predecessor WHERE predecessor.uri=$3)))
		`+postVisibleModerationPredicate+`
	)`, owner, ref.MakeURI, ref.PreviousURI, allowMissingPredecessor).Scan(&eligible)
	if err != nil {
		return fmt.Errorf("validate project update source: %w", err)
	}
	if !eligible {
		return ErrProjectUpdateSourceUnavailable
	}
	return nil
}

func (s *PostStore) readProjectUpdateSeed(ctx context.Context, read PostEditRecordReader, owner syntax.DID, anchor syntax.ATURI, generation int64, sessionID string) (*ProjectUpdateSeed, error) {
	if anchor.Authority().DID() != owner {
		return nil, ErrPostNotFound
	}
	if read == nil {
		return nil, fmt.Errorf("project update reader is unavailable")
	}
	target, err := s.readProjectTarget(ctx, anchor, owner, true)
	if err != nil {
		return nil, err
	}
	raw, _, err := read(ctx, owner, target.PostRef.Rkey, generation, sessionID)
	if errors.Is(err, auth.ErrRecordNotFound) {
		return nil, ErrPostNotFound
	}
	if err != nil {
		return nil, err
	}
	var record struct {
		Project map[string]json.RawMessage `json:"project"`
	}
	if err := json.Unmarshal(raw, &record); err != nil {
		return nil, err
	}
	if len(record.Project["common"]) == 0 {
		return nil, ErrPostNotFound
	}
	delete(record.Project, "update")
	project, err := json.Marshal(record.Project)
	if err != nil {
		return nil, err
	}
	return &ProjectUpdateSeed{Source: target, Update: ProjectUpdateSource{MakeURI: target.MakeURI, PreviousURI: target.PostRef.URI}, Project: project}, nil
}
