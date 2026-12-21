package api

import (
	"bytes"
	"context"
	"errors"
	"image"
	"image/jpeg"
	"testing"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/imagesafety"
	"social.craftsky/appview/internal/pdseffects"
)

func testOversizedJPEG(t *testing.T) []byte {
	t.Helper()
	var buf bytes.Buffer
	if err := jpeg.Encode(&buf, image.NewGray(image.Rect(0, 0, 2250, 4000)), nil); err != nil {
		t.Fatal(err)
	}
	// Pad a synthetic JPEG to the reported file size without storing user media.
	return append(buf.Bytes(), make([]byte, 1772247-buf.Len())...)
}

func TestBlueskyThumbnail(t *testing.T) {
	payload := testOversizedJPEG(t)
	thumb := blueskyThumbnail(t.Context(), "image/jpeg", payload)
	config, err := jpeg.DecodeConfig(bytes.NewReader(thumb))
	if err != nil || config.Width != 675 || config.Height != 1200 || len(thumb) > maxExternalThumbBytes {
		t.Fatalf("thumbnail: %v, %d bytes, %v", config, len(thumb), err)
	}
	if blueskyThumbnail(t.Context(), "image/png", payload) != nil || blueskyThumbnail(t.Context(), "image/jpeg", payload[:500]) != nil {
		t.Fatal("accepted invalid cover")
	}
}

type testBlueskyMedia struct {
	t                *testing.T
	payload          []byte
	fetches, uploads int
	failUpload       bool
	cid              string
}

func (m *testBlueskyMedia) Fetch(_ context.Context, source imagesafety.BlobSource) ([]byte, error) {
	m.fetches++
	if source.DID != blueskyTestOwner || source.BlobCID != blueskyTestCover || source.DeclaredMIME != "image/jpeg" || source.DeclaredSize != 1772247 {
		m.t.Fatalf("wrong source: %+v", source)
	}
	if m.payload == nil {
		return nil, imagesafety.ErrBlobUnavailable
	}
	return m.payload, nil
}
func (m *testBlueskyMedia) UploadBlob(_ context.Context, r pdseffects.UploadBlobRequest) (*auth.UploadedBlob, error) {
	m.uploads++
	if r.Owner != blueskyTestOwner || r.OwnerGeneration != 1 || r.MIME != "image/jpeg" || len(r.Bytes) > maxExternalThumbBytes || len(r.Bytes) == 0 {
		m.t.Fatal("invalid thumbnail upload")
	}
	if m.failUpload {
		return nil, errors.New("upload unavailable")
	}
	cid, _, err := pdseffects.PredictBlobCID(r.Bytes)
	if err != nil {
		return nil, err
	}
	m.cid = cid.String()
	return &auth.UploadedBlob{CID: m.cid, Size: int64(len(r.Bytes)), MIME: r.MIME}, nil
}
