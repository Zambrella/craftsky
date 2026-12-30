package scheduledposts

import (
	"context"
	"errors"
	"fmt"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
)

type ManualPublicationOutcome string

const (
	ManualPublicationPublished   ManualPublicationOutcome = "published"
	ManualPublicationReconciling ManualPublicationOutcome = "reconciling"
)

type ManualPublisher interface {
	PublishManual(context.Context, UpdateParams) (ManualPublicationOutcome, error)
}

type ManualPublicationStore interface {
	PrepareManualPublication(context.Context, UpdateParams) (WorkItem, error)
	Get(context.Context, syntax.DID, uuid.UUID) (Resource, error)
}

type ManualPublicationService struct {
	store     ManualPublicationStore
	processor *PublicationProcessor
}

func NewManualPublicationService(
	store ManualPublicationStore,
	processor *PublicationProcessor,
) (*ManualPublicationService, error) {
	if store == nil || processor == nil {
		return nil, errors.New("manual scheduled publication dependencies are required")
	}
	return &ManualPublicationService{store: store, processor: processor}, nil
}

func (service *ManualPublicationService) PublishManual(
	ctx context.Context,
	params UpdateParams,
) (ManualPublicationOutcome, error) {
	item, err := service.store.PrepareManualPublication(ctx, params)
	if err != nil {
		return "", err
	}
	if payload, err := DecodePayload(params.PayloadBytes); err == nil && payload.Video != nil {
		return ManualPublicationReconciling, nil
	}
	if err := service.processor.Process(ctx, item); err != nil {
		if errors.Is(err, ErrPublicationAmbiguous) {
			return ManualPublicationReconciling, nil
		}
		return "", fmt.Errorf("manual scheduled publication: %w", err)
	}
	resource, err := service.store.Get(ctx, params.OwnerDID, params.ID)
	if errors.Is(err, ErrScheduleNotFound) {
		return ManualPublicationPublished, nil
	}
	if err != nil {
		return "", err
	}
	if resource.Status == StatusNeedsAttention {
		if resource.LastErrorCode == "project_link_limit" {
			return "", ErrProjectLinkLimit
		}
		if resource.LastErrorCode == "project_update_source_unavailable" {
			return "", ErrProjectUpdateSourceUnavailable
		}
		return "", ErrManualPublicationFailed
	}
	if resource.Status == StatusPublishing {
		return ManualPublicationReconciling, nil
	}
	return "", fmt.Errorf("unexpected manual publication status %s", resource.Status)
}
