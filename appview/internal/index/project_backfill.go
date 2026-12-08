package index

import (
	"context"
	"encoding/json"
	"fmt"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	craftskylex "social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/postutil"
	"social.craftsky/appview/internal/tap"
)

// BackfillProjectProjectionBatch projects existing serving records. A serving
// row lock serializes the derived writes with edits and deletions of that post.
func BackfillProjectProjectionBatch(ctx context.Context, pool *pgxpool.Pool, limit int) (int, error) {
	if limit < 1 || limit > 64 {
		return 0, fmt.Errorf("project projection batch size must be between 1 and 64")
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		return 0, err
	}
	defer func() { _ = tx.Rollback(ctx) }()
	rows, err := tx.Query(ctx, `
		SELECT p.uri,p.did,p.rkey,p.text,p.facets,p.is_project,pp.raw_project
		FROM craftsky_posts p LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri
		WHERE NOT p.project_projection_ready
		ORDER BY p.uri LIMIT $1 FOR UPDATE OF p SKIP LOCKED`, limit)
	if err != nil {
		return 0, err
	}
	type candidate struct {
		event   tap.Event
		text    string
		facets  json.RawMessage
		project bool
		raw     json.RawMessage
	}
	batch, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (candidate, error) {
		var item candidate
		item.event.Collection = craftskyPostNSID
		err := row.Scan(&item.event.URI, &item.event.DID, &item.event.Rkey, &item.text, &item.facets, &item.project, &item.raw)
		return item, err
	})
	if err != nil {
		return 0, err
	}
	for _, item := range batch {
		order := postPublicationOrder(item.event.Rkey)
		if item.project {
			var relation struct {
				Update *craftskylex.ProjectDefs_ProjectUpdate `json:"update"`
			}
			if json.Unmarshal(item.raw, &relation) == nil {
				makeURI, previousURI := indexedProjectUpdate(item.event, relation.Update, order)
				if _, err := tx.Exec(ctx, `UPDATE craftsky_project_posts SET declared_make_uri=$2,declared_previous_uri=$3 WHERE uri=$1`, item.event.URI, makeURI, previousURI); err != nil {
					return 0, err
				}
			}
		}
		if err := replaceProjectLinkEdges(ctx, tx, item.event.URI, item.project, item.text, item.facets); err != nil {
			return 0, err
		}
		if _, err := tx.Exec(ctx, `UPDATE craftsky_posts SET publication_order=$2,project_projection_ready=true WHERE uri=$1`, item.event.URI, order); err != nil {
			return 0, err
		}
	}
	return len(batch), tx.Commit(ctx)
}

func replaceProjectLinkEdges(ctx context.Context, tx pgx.Tx, source syntax.ATURI, isProject bool, text string, facets json.RawMessage) error {
	var targets []string
	if !isProject {
		targets = postutil.ProjectLinkTargets(text, facets)
	}
	_, err := tx.Exec(ctx, `
		WITH targets AS (SELECT target_uri FROM unnest($2::text[]) AS target_uri), removed AS (
			DELETE FROM craftsky_project_link_edges edge
			WHERE edge.source_uri = $1
			  AND NOT EXISTS (SELECT 1 FROM targets WHERE targets.target_uri = edge.target_uri)
		)
		INSERT INTO craftsky_project_link_edges (source_uri, target_uri)
		SELECT $1, target_uri FROM targets
		ON CONFLICT DO NOTHING`, source, targets)
	return err
}
