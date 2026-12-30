package video

import (
	"context"
	"io"
	"net/http"

	"github.com/bluesky-social/indigo/atproto/syntax"
)

// UploadScheduled reuses the same allocation if the worker lost the PUT response.
func (b *Bunny) UploadScheduled(ctx context.Context, owner syntax.DID, generation int64, id string, source io.Reader, size int64, mime string, recovering bool) error {
	j, err := b.job(ctx, owner, id)
	if err != nil {
		return err
	}
	if j.generation != generation || j.video == "" || j.imported || size < 1 || size > maxVideoBlobBytes {
		return ErrVideoJobNotFound
	}
	if recovering {
		var remote struct {
			Status int    `json:"status"`
			GUID   string `json:"guid"`
		}
		if err := b.api(ctx, "GET", "/"+j.video, nil, &remote); err != nil {
			return err
		}
		if remote.GUID != j.video {
			return ErrBunnyUnavailable
		}
		if remote.Status != 0 {
			return nil
		}
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPut, "https://video.bunnycdn.com/library/"+b.library+"/videos/"+j.video, source)
	if err != nil {
		return err
	}
	req.ContentLength = size
	req.Header.Set("AccessKey", b.apiKey)
	req.Header.Set("Content-Type", mime)
	res, err := b.client.Do(req)
	if err != nil {
		return ErrBunnyUnavailable
	}
	defer res.Body.Close()
	if res.StatusCode < 200 || res.StatusCode >= 300 {
		return ErrBunnyUnavailable
	}
	return nil
}

func (b *Bunny) ScheduledResult(ctx context.Context, owner syntax.DID, session, id string) (Blob, bool, error) {
	status, err := b.Status(ctx, owner, session, id)
	if err != nil {
		return Blob{}, false, err
	}
	if status.State == "JOB_STATE_FAILED" {
		return Blob{}, true, nil
	}
	if status.State != "JOB_STATE_COMPLETED" {
		return Blob{}, false, nil
	}
	j, err := b.job(ctx, owner, id)
	if err != nil {
		return Blob{}, false, err
	}
	blob, err := b.Verify(ctx, owner, id, Blob{CID: syntax.CID(j.cid), Size: j.size, MIMEType: "video/mp4"})
	return blob, false, err
}
