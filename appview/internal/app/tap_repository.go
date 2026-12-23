package app

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/tap"
)

const indexRepositoryLeaseMargin = 5 * time.Second

type repositoryRepairSnapshotFetcher interface {
	Fetch(context.Context, syntax.DID, ingestion.RepositoryCollectionRegistry) (ingestion.VerifiedRepositorySnapshot, error)
}

func newIndexRepositoryJobHandler(
	repositoryTracker tap.RepositoryTracker,
	snapshotFetcher repositoryRepairSnapshotFetcher,
	registry ingestion.RepositoryCollectionRegistry,
	repair *ingestion.RepositoryRepair,
	observer *observability.Observer,
) ingestion.RepositoryJobHandler {
	return func(ctx context.Context, claim ingestion.RepositoryClaim) (string, error) {
		if repositoryTracker == nil || snapshotFetcher == nil || registry == nil || repair == nil {
			return "", errors.New("tap repository reconciliation dependencies are unavailable")
		}
		remaining := time.Until(claim.LeaseExpiresAt) - indexRepositoryLeaseMargin
		if remaining <= 0 {
			return "", ingestion.ErrProjectionLeaseLost
		}
		jobCtx, cancel := context.WithTimeout(ctx, remaining)
		defer cancel()

		switch claim.Kind {
		case ingestion.RepositoryJobTapAddRepo:
			return "", repositoryTracker.AddRepo(jobCtx, claim.DID)
		case ingestion.RepositoryJobPDSReconcile:
			started := time.Now()
			snapshot, err := snapshotFetcher.Fetch(jobCtx, claim.DID, registry)
			if err != nil {
				reason := "remote_unavailable"
				var reasoned interface{ ReasonCode() string }
				if errors.As(err, &reasoned) {
					reason = reasoned.ReasonCode()
				}
				observer.ObserveRepositorySnapshotVerification("error", reason, time.Since(started))
				return "", err
			}
			defer snapshot.Close()
			observer.ObserveRepositorySnapshotVerification("success", "none", time.Since(started))
			return repair.Apply(jobCtx, snapshot, registry)
		default:
			return "", fmt.Errorf("unsupported Tap repository job kind %q", claim.Kind)
		}
	}
}

// OAuth and repository repair can independently schedule imports after bootstrap.
// In local Compose, consume out-of-scope requests without fetching those repos.
func devRepositoryHandler(path string, next ingestion.RepositoryJobHandler) (ingestion.RepositoryJobHandler, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var list struct {
		DIDs []string `json:"dids"`
	}
	if err := json.Unmarshal(data, &list); err != nil {
		return nil, err
	}
	if len(list.DIDs) == 0 {
		return nil, errors.New("empty repository list")
	}
	allowed := make(map[syntax.DID]bool, len(list.DIDs))
	for _, raw := range list.DIDs {
		did, err := syntax.ParseDID(raw)
		if err != nil {
			return nil, err
		}
		if allowed[did] {
			return nil, fmt.Errorf("duplicate repository %s", did)
		}
		allowed[did] = true
	}
	return func(ctx context.Context, claim ingestion.RepositoryClaim) (string, error) {
		if !allowed[claim.DID] {
			return "", nil
		}
		return next(ctx, claim)
	}, nil
}
