package ingestion

import (
	"context"
	"fmt"
	"time"

	"social.craftsky/appview/internal/postpublication"
	"social.craftsky/appview/internal/tap"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
)

const PostNotificationsProjection = "post_notifications"

// Source updates/deletes invalidate old notification leases and dependencies.
// Copy the serving job's authority decision rather than bypassing lifecycle or
// uncertain-source ordering gates for auxiliary work.
func resetNotificationJobs(ctx context.Context, tx pgx.Tx, uri syntax.ATURI, collection syntax.NSID) error {
	if collection == "app.bsky.graph.follow" || collection == "social.craftsky.feed.like" || collection == "social.craftsky.feed.repost" {
		_, err := tx.Exec(ctx, "DELETE FROM index_projection_jobs WHERE source_uri=$1 AND projection_kind=$2", uri, LiveSetProjection)
		return err
	}
	if collection != "social.craftsky.feed.post" {
		return nil
	}
	_, err := tx.Exec(ctx, `
		UPDATE index_projection_jobs auxiliary
		SET source_event_id=serving.source_event_id,state=serving.state,
		    dependency_kind=serving.dependency_kind,dependency_key=serving.dependency_key,
		    attempts=0,next_attempt_at=serving.next_attempt_at,
		    lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
		    last_reason_code=serving.last_reason_code,completed_at=serving.completed_at,
		    updated_at=serving.updated_at
		FROM index_projection_jobs serving
		WHERE auxiliary.source_uri=$1 AND auxiliary.projection_kind=$2
		  AND serving.source_uri=auxiliary.source_uri AND serving.projection_kind=$3
	`, uri, PostNotificationsProjection, projectionKind(collection))
	if err != nil {
		return fmt.Errorf("reset post notification job: %w", err)
	}
	return nil
}

// EnqueuePostNotifications commits notification work with the serving post.
// Reprojecting an unchanged source must not reset a completed/blocked job.
func EnqueuePostNotifications(ctx context.Context, tx pgx.Tx, source SourceRecord) error {
	_, err := tx.Exec(ctx, `
		INSERT INTO index_projection_jobs(source_uri,projection_kind,source_event_id,state)
		VALUES($1,$2,$3,'pending')
		ON CONFLICT(source_uri,projection_kind) DO NOTHING
	`, source.URI, PostNotificationsProjection, source.SourceEventID)
	if err != nil {
		return fmt.Errorf("enqueue post notifications: %w", err)
	}
	return nil
}

const LiveSetProjection = "set_live_activation"

// Only the first exact live create can turn a historical source into live
// work. The caller has locked the URI and compared revision, CID and content.
func promoteLiveCreate(ctx context.Context, tx pgx.Tx, e tap.Event, fingerprint [32]byte, now time.Time) error {
	switch e.Collection {
	case "social.craftsky.feed.post", "social.craftsky.feed.like", "social.craftsky.feed.repost", "app.bsky.graph.follow":
	default:
		return nil
	}
	tag, err := tx.Exec(ctx, `UPDATE index_source_records SET live=true,action='create',source_fingerprint=$2 WHERE uri=$1 AND NOT live AND ordering_status='authoritative' AND structural_validation_status='valid' AND semantic_validation_status='valid'`, e.URI, fingerprint[:])
	if err != nil || tag.RowsAffected() == 0 {
		return err
	}
	if e.Collection == "social.craftsky.feed.post" {
		return postpublication.SeedAcceptedCreate(ctx, tx, e.URI, e.Record)
	}
	// Pending primary work will see live=true itself. A previously completed
	// aggregate needs only the missed activation, never another count change.
	_, err = tx.Exec(ctx, `INSERT INTO index_projection_jobs(source_uri,projection_kind,source_event_id,state,next_attempt_at,created_at,updated_at)
 SELECT source_uri,$2,source_event_id,'pending',$3,$3,$3 FROM index_projection_jobs
 WHERE source_uri=$1 AND projection_kind=$4 AND state='complete'
 ON CONFLICT(source_uri,projection_kind) DO NOTHING`, e.URI, LiveSetProjection, now, projectionKind(e.Collection))
	return err
}
