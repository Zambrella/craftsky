package api

import (
	"bytes"
	"context"
	"image"
	"image/jpeg"
	"time"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"golang.org/x/image/draw"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdseffects"
)

// A derivative is optional. Leave at least half the remaining write budget
// for createRecord and never retry publication to repair a missing thumbnail.
func (service *ProjectBlueskyService) prepareThumbnail(ctx context.Context, attempt BlueskyCrossPostAttempt, owner ownerlifecycle.ExpectedOwner, card *acceptedBlueskyProject) {
	deadline, _ := ctx.Deadline()
	ctx, cancel := context.WithTimeout(ctx, time.Until(deadline)/2)
	defer cancel()
	expected := []ownerlifecycle.ExpectedOwner{owner}
	var restricted bool
	err := service.sessions.WithCapabilityEffect(ctx, expected, attempt.Owner, attempt.SessionID, []string{auth.BlueskyPostCreateScope}, func(ctx context.Context, _ *oauth.ClientSession) error {
		var err error
		restricted, err = service.coverPolicy(ctx, attempt, *card)
		return err
	})
	if err != nil || restricted {
		return
	}

	payload, err := service.covers.Fetch(ctx, *card.Source)
	if err != nil {
		return
	}
	thumb := blueskyThumbnail(ctx, card.Source.DeclaredMIME, payload)
	if len(thumb) == 0 || ctx.Err() != nil {
		return
	}
	predicted, _, err := pdseffects.PredictBlobCID(thumb)
	if err != nil {
		return
	}
	card.ThumbnailCID = predicted.String()
	// Check both identities before uploading, and again at the record boundary.
	err = service.owners.WithActiveEffects(ctx, expected, func(ctx context.Context) error {
		var err error
		restricted, err = service.coverPolicy(ctx, attempt, *card)
		return err
	})
	if err != nil || restricted {
		return
	}
	effects, err := service.blobs(ctx, attempt.Owner, attempt.SessionID)
	if err != nil {
		return
	}
	id, key := immediateEffectIdentity(attempt.Reservation.CommandID.String(), "bluesky.thumbnail")
	uploaded, err := effects.UploadBlob(ctx, pdseffects.UploadBlobRequest{
		OperationID: id, MutationKey: key, Owner: attempt.Owner, OwnerGeneration: attempt.OwnerGeneration,
		ExpectedOwners: expected, MIME: "image/jpeg", Bytes: thumb,
	})
	if err != nil || uploaded == nil || uploaded.CID != card.ThumbnailCID || uploaded.Size != int64(len(thumb)) || uploaded.MIME != "image/jpeg" {
		return
	}
	card.Cover = map[string]any{"$type": "blob", "ref": map[string]any{"$link": uploaded.CID}, "mimeType": uploaded.MIME, "size": uploaded.Size}
}

// Bound peak memory across concurrent cross-posts, including the resize.
var blueskyDecoder = func() *boundedImageValidator {
	validator, err := newImageValidator(DefaultImageDecodeLimits(), registeredImageDecoder{}, nil, time.Now)
	if err != nil {
		panic(err)
	}
	return validator
}()

func blueskyThumbnail(ctx context.Context, mime string, payload []byte) []byte {
	var buf bytes.Buffer
	_, err := blueskyDecoder.validateAndProcess(ctx, mime, payload, func(src image.Image) error {
		w, h := src.Bounds().Dx(), src.Bounds().Dy()
		longest := max(w, h)
		for _, limit := range []int{1200, 800, 512} {
			if ctx.Err() != nil {
				return ctx.Err()
			}
			side := min(limit, longest)
			dst := image.NewRGBA(image.Rect(0, 0, max(1, w*side/longest), max(1, h*side/longest)))
			draw.Draw(dst, dst.Bounds(), image.White, image.Point{}, draw.Src)
			draw.ApproxBiLinear.Scale(dst, dst.Bounds(), src, src.Bounds(), draw.Over, nil)
			buf.Reset()
			if err := jpeg.Encode(&buf, dst, &jpeg.Options{Quality: 85}); err != nil {
				return err
			}
			if buf.Len() <= maxExternalThumbBytes {
				break
			}
		}
		return nil
	})
	if err != nil || buf.Len() > maxExternalThumbBytes {
		return nil
	}
	return buf.Bytes()
}
