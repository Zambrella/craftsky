package api

import (
	"context"
	"encoding/json"
	"fmt"

	"github.com/bluesky-social/indigo/atproto/syntax"

	"social.craftsky/appview/internal/relationships"
	"social.craftsky/appview/internal/scheduledposts"
)

// ScheduledPublicationPolicy is the current membership and directed-
// interaction policy required immediately before a delayed public write.
type ScheduledPublicationPolicy interface {
	RequireCurrentMember(context.Context, syntax.DID) error
	DirectedInteractionAuthorizer
}

// ValidateScheduledPublication reapplies the current post, membership, mention,
// and block rules without changing the member-authored scheduled payload.
func ValidateScheduledPublication(
	ctx context.Context,
	policy ScheduledPublicationPolicy,
	owner syntax.DID,
	payload scheduledposts.Payload,
	limits MediaLimits,
) error {
	if policy == nil {
		return fmt.Errorf("scheduled publication policy is required")
	}
	if err := policy.RequireCurrentMember(ctx, owner); err != nil {
		return err
	}
	request, err := scheduledPostPolicyRequest(payload, limits)
	if err != nil {
		return err
	}
	mentioned, err := mentionedDIDs(request)
	if err != nil {
		return err
	}
	for _, subject := range mentioned {
		if err := policy.AuthorizeDirectedInteraction(
			ctx,
			owner,
			subject,
			relationships.OperationMentionCreate,
		); err != nil {
			return err
		}
	}
	return nil
}

// Scheduled media is referenced privately; role, type, and size of actual bytes
// are checked by the scheduled post store and publisher.
func scheduledPostPolicyRequest(payload scheduledposts.Payload, limits MediaLimits) (PostCreateRequest, error) {
	request := PostCreateRequest{
		Text:      payload.Text,
		Sponsored: payload.Sponsored,
		Facets:    payload.Facets,
		Langs:     payload.Langs,
		Crafts:    payload.Crafts,
	}
	if len(payload.Project) > 0 {
		if err := json.Unmarshal(payload.Project, &request.Project); err != nil {
			return PostCreateRequest{}, &FieldError{Code: "validation_failed", Fields: map[string]string{
				"payload.project": "must be a valid project",
			}}
		}
	}
	if (payload.Kind == scheduledposts.PostKindProject) != (request.Project != nil) {
		return PostCreateRequest{}, scheduledposts.ErrIneligibleScheduledPost
	}
	if v := payload.Video; v != nil {
		if !limits.ScheduledVideo || len(payload.Media) > 0 || payload.External != nil {
			return PostCreateRequest{}, scheduledposts.ErrIneligibleScheduledPost
		}
		if _, err := v.IDs(); err != nil {
			return PostCreateRequest{}, err
		}
		video := &VideoEmbedRequest{JobID: "scheduled", Alt: v.Alt, Blob: VideoBlob{Type: "blob", MIMEType: "video/mp4", Size: 1, Ref: VideoBlobRef{Link: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"}}}
		if v.Width != 0 || v.Height != 0 {
			video.AspectRatio = &PostImageAspectRatio{Width: v.Width, Height: v.Height}
		}
		request.Embed = &EmbedRequest{Video: video}
	}
	for _, media := range payload.Media {
		image := PostImage{
			Image: map[string]any{
				"ref":      map[string]any{"$link": "bafk-scheduled-placeholder"},
				"mimeType": "image/jpeg",
				"size":     1,
			},
			Alt: media.Alt,
		}
		if media.Width != 0 || media.Height != 0 {
			image.AspectRatio = &PostImageAspectRatio{
				Width:  media.Width,
				Height: media.Height,
			}
		}
		request.Images = append(request.Images, image)
	}
	if external := payload.External; external != nil {
		request.Embed = &EmbedRequest{External: &ExternalEmbedRequest{
			URI: external.URI, Title: external.Title, Description: external.Description,
		}}
		if external.ThumbMediaID != "" {
			request.Embed.External.Thumb = map[string]any{
				"$type":    "blob",
				"ref":      map[string]any{"$link": "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},
				"mimeType": "image/jpeg", "size": 1,
			}
		}
	}
	return request, ValidatePostCreateWithLimits(request, limits)
}
