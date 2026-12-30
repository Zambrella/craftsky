package scheduledposts

import (
	"fmt"

	"github.com/google/uuid"
)

const MaxExternalThumbnailBytes int64 = 1_000_000

type scheduledMediaRole uint8

const (
	scheduledMediaImage scheduledMediaRole = iota
	scheduledVideoPart
	scheduledVideoThumbnail
	scheduledMediaExternalThumbnail
)

type scheduledMediaReference struct {
	id   uuid.UUID
	role scheduledMediaRole
	size int64
}

func decodeScheduledMediaReferences(payloadBytes []byte) ([]scheduledMediaReference, error) {
	payload, err := DecodePayload(payloadBytes)
	if err != nil {
		return nil, err
	}
	if payload.Video != nil {
		if len(payload.Media) > 0 || payload.External != nil {
			return nil, ErrScheduledMediaInvalid
		}
		ids, err := payload.Video.IDs()
		if err != nil {
			return nil, err
		}
		refs := make([]scheduledMediaReference, len(ids))
		for i, id := range ids {
			refs[i] = scheduledMediaReference{id: id, role: scheduledVideoPart, size: min(VideoPartBytes, payload.Video.SizeBytes-int64(i)*VideoPartBytes)}
		}
		if payload.Video.ThumbMediaID != "" {
			refs[len(ids)-1].role = scheduledVideoThumbnail
		}
		return refs, nil
	}
	if len(payload.Media) > 4 {
		return nil, ErrScheduledMediaInvalid
	}
	references := make([]scheduledMediaReference, 0, len(payload.Media)+1)
	for _, media := range payload.Media {
		id, err := uuid.Parse(media.ID)
		if err != nil {
			return nil, fmt.Errorf("invalid scheduled image reference: %w", err)
		}
		references = append(references, scheduledMediaReference{id: id, role: scheduledMediaImage})
	}
	if payload.External != nil && payload.External.ThumbMediaID != "" {
		id, err := uuid.Parse(payload.External.ThumbMediaID)
		if err != nil {
			return nil, fmt.Errorf("invalid scheduled external reference: %w", err)
		}
		references = append(references, scheduledMediaReference{id: id, role: scheduledMediaExternalThumbnail})
	}
	return references, nil
}

func validateScheduledAttachment(reference scheduledMediaReference, mimeType string, sizeBytes int64, validVideoCover bool) error {
	if reference.role == scheduledVideoThumbnail && !validVideoCover {
		return ErrScheduledMediaInvalid
	}
	return validateScheduledMediaReference(reference, mimeType, sizeBytes)
}

func validateScheduledMediaReference(reference scheduledMediaReference, mimeType string, sizeBytes int64) error {
	if reference.role == scheduledVideoPart {
		if mimeType != VideoPartMIME || sizeBytes < 1 || sizeBytes != reference.size || sizeBytes > VideoPartBytes {
			return ErrScheduledMediaInvalid
		}
		return nil
	}
	if mimeType == VideoPartMIME {
		return ErrScheduledMediaInvalid
	}
	if reference.role == scheduledVideoThumbnail && mimeType != "image/jpeg" {
		return ErrScheduledMediaInvalid
	}
	if reference.role == scheduledMediaImage {
		return nil
	}
	if sizeBytes < 1 || sizeBytes > MaxExternalThumbnailBytes {
		return ErrScheduledMediaInvalid
	}
	switch mimeType {
	case "image/jpeg", "image/png", "image/webp":
		return nil
	default:
		return ErrScheduledMediaInvalid
	}
}

func referencesMatchIDs(references []scheduledMediaReference, ids []uuid.UUID) bool {
	if len(references) != len(ids) {
		return false
	}
	for index := range references {
		if references[index].id != ids[index] {
			return false
		}
	}
	return true
}
