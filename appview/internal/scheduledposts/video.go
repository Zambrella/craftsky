package scheduledposts

import (
	"bytes"
	"context"
	"crypto/sha256"
	"errors"
	"io"
	"os"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"

	"social.craftsky/appview/internal/video"
)

const (
	VideoPartBytes = 6_000_000
	MaxVideoParts  = 50
	VideoPartMIME  = "application/octet-stream"
)

type PayloadVideo struct {
	SizeBytes    int64    `json:"sizeBytes"`
	DurationMs   int      `json:"durationMs,omitempty"`
	Parts        []string `json:"parts"`
	MIMEType     string   `json:"mimeType"`
	Alt          string   `json:"alt,omitempty"`
	Width        int      `json:"width,omitempty"`
	Height       int      `json:"height,omitempty"`
	ThumbMediaID string   `json:"thumbMediaId,omitempty"`
}

func (v PayloadVideo) IDs() ([]uuid.UUID, error) {
	if v.SizeBytes < 12 || v.SizeBytes > MaxVideoParts*VideoPartBytes ||
		v.DurationMs < 0 || v.DurationMs > 600_000 ||
		int((v.SizeBytes+VideoPartBytes-1)/VideoPartBytes) != len(v.Parts) ||
		(v.MIMEType != "video/mp4" && v.MIMEType != "video/quicktime") {
		return nil, ErrIneligibleScheduledPost
	}
	ids := make([]uuid.UUID, 0, len(v.Parts)+1)
	references := v.Parts
	if v.ThumbMediaID != "" {
		references = append(v.Parts[:len(v.Parts):len(v.Parts)], v.ThumbMediaID)
	}
	for _, raw := range references {
		id, err := uuid.Parse(raw)
		if err != nil || id == uuid.Nil {
			return nil, ErrIneligibleScheduledPost
		}
		ids = append(ids, id)
	}
	if hasDuplicateUUIDs(ids) {
		return nil, ErrIneligibleScheduledPost
	}
	return ids, nil
}

type ScheduledVideoService interface {
	IssueUploadWithThumbnail(context.Context, syntax.DID, string, []byte) (video.UploadAuthorization, error)
	UploadScheduled(context.Context, syntax.DID, int64, string, io.Reader, int64, string, bool) error
	ScheduledResult(context.Context, syntax.DID, string, string) (video.Blob, bool, error)
}

func (p *PublicationProcessor) readPart(ctx context.Context, m publicationMedia) ([]byte, error) {
	body, err := p.objects.Open(ctx, m.ObjectKey)
	if err != nil {
		return nil, errors.Join(ErrObjectUnavailable, err)
	}
	defer body.Close()
	data, err := io.ReadAll(io.LimitReader(body, m.SizeBytes+1))
	if err != nil {
		return nil, errors.Join(ErrObjectUnavailable, err)
	}
	if int64(len(data)) != m.SizeBytes || sha256.Sum256(data) != m.SHA256 {
		return nil, ErrMediaInvalid
	}
	return data, nil
}

// Save progress only while the exact owner generation, lease and payload still match.
// Encoding polls release the worker without consuming the six failure attempts.
func (s *Store) saveVideoProgress(ctx context.Context, c PublishingClaim, job string, uploaded, poll bool, now time.Time) error {
	result, err := s.publicationDB(ctx).Exec(ctx, `UPDATE scheduled_posts SET
 video_job_id=NULLIF($6,'')::uuid,video_poll_pending=$8,video_uploaded=$7,
 lease_expires_at=$9::timestamptz+CASE WHEN $8 THEN interval '10 seconds' ELSE interval '10 minutes' END,
 attempt_count=CASE WHEN $8 THEN greatest(0,attempt_count-1) ELSE attempt_count END
 WHERE owner_did=$1 AND id=$2 AND owner_generation=$3 AND lease_token=$4 AND payload_version=$5 AND status='publishing'
 AND EXISTS (SELECT 1 FROM owner_lifecycles o WHERE o.owner_did=$1 AND o.generation=$3 AND o.state='active')`,
		c.OwnerDID, c.ID, c.OwnerGeneration, c.LeaseToken, c.PayloadVersion, job, uploaded, poll, now)
	if err != nil {
		return err
	}
	if result.RowsAffected() != 1 {
		return ErrWorkerLeaseLost
	}
	return nil
}

func (p *PublicationProcessor) prepareVideo(ctx context.Context, c PublishingClaim, s publicationSnapshot, v *PayloadVideo) (publicationMedia, error) {
	if p.video == nil {
		return publicationMedia{}, ErrPolicyInvalid
	}
	session, err := SelectPublicationSession(ctx, p.sessions, c.OwnerDID)
	if err != nil {
		return publicationMedia{}, err
	}
	guard, err := p.store.AcquirePublishingEffect(ctx, c)
	if err != nil {
		return publicationMedia{}, err
	}
	// Reserve the claim before leaving the schedule lock. Bunny takes owner
	// locks of its own, in the opposite order to an edit or account departure.
	err = p.store.saveVideoProgress(guard.bind(ctx), c, s.VideoJob, s.VideoUploaded, false, p.now().UTC())
	if err = errors.Join(err, guard.Release(ctx)); err != nil {
		return publicationMedia{}, err
	}
	ctx, cancel := context.WithTimeout(ctx, 9*time.Minute)
	defer cancel()
	var result publicationMedia
	prepare := func(effectCtx context.Context) error {
		var err error
		result, err = p.processVideo(effectCtx, c, s, v, session)
		return err
	}
	if p.withPlusAccess != nil {
		err = p.withPlusAccess(ctx, c.OwnerDID, prepare)
	} else {
		err = prepare(ctx)
	}
	return result, err
}

func (p *PublicationProcessor) processVideo(ctx context.Context, c PublishingClaim, s publicationSnapshot, v *PayloadVideo, session string) (publicationMedia, error) {
	job, uploaded := s.VideoJob, s.VideoUploaded
	save := func(poll bool) error { return p.store.saveVideoProgress(ctx, c, job, uploaded, poll, p.now().UTC()) }
	if !uploaded {
		file, err := os.CreateTemp("", "craftsky-scheduled-*")
		if err != nil {
			return publicationMedia{}, err
		}
		// Unlink immediately so a worker crash cannot strand a private source.
		if err := os.Remove(file.Name()); err != nil {
			file.Close()
			return publicationMedia{}, err
		}
		defer file.Close()
		var size int64
		for i, m := range s.Media[:len(v.Parts)] {
			data, err := p.readPart(ctx, m)
			if err != nil {
				return publicationMedia{}, err
			}
			if i == 0 && (len(data) < 12 || !bytes.Equal(data[4:8], []byte("ftyp"))) {
				return publicationMedia{}, ErrMediaInvalid
			}
			if _, err = file.Write(data); err != nil {
				return publicationMedia{}, err
			}
			size += m.SizeBytes
		}
		if _, err = file.Seek(0, io.SeekStart); err != nil {
			return publicationMedia{}, err
		}
		if !AutomaticPublicationEligible(s.ScheduledAt, p.now().UTC()) {
			return publicationMedia{}, ErrAutomaticCutoffExceeded
		}
		if err := save(false); err != nil {
			return publicationMedia{}, err
		}
		recovering := job != ""
		if !recovering {
			var thumb []byte
			if v.ThumbMediaID != "" {
				thumb, err = p.readPart(ctx, s.Media[len(v.Parts)])
				if err != nil {
					return publicationMedia{}, err
				}
				if video.ValidateThumbnail(thumb) != nil {
					return publicationMedia{}, ErrMediaInvalid
				}
			}
			auth, err := p.video.IssueUploadWithThumbnail(ctx, c.OwnerDID, session, thumb)
			if err != nil {
				return publicationMedia{}, err
			}
			job = auth.JobID
			if err = save(false); err != nil {
				return publicationMedia{}, err
			}
		}
		if err = p.video.UploadScheduled(ctx, c.OwnerDID, c.OwnerGeneration, job, io.LimitReader(file, size), size, v.MIMEType, recovering); err != nil {
			return publicationMedia{}, err
		}
		uploaded = true
		if err = save(false); err != nil {
			return publicationMedia{}, err
		}
	}
	blob, failed, err := p.video.ScheduledResult(ctx, c.OwnerDID, session, job)
	if err != nil {
		return publicationMedia{}, err
	}
	if failed {
		return publicationMedia{}, ErrMediaInvalid
	}
	if blob.CID == "" {
		return publicationMedia{}, save(true)
	}
	if blob.MIMEType != "video/mp4" || blob.Size <= 0 || blob.Size > 300_000_000 {
		return publicationMedia{}, ErrMediaInvalid
	}
	return publicationMedia{BlobCID: blob.CID, MIMEType: blob.MIMEType, SizeBytes: blob.Size}, nil
}
