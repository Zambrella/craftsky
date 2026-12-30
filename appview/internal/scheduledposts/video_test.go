package scheduledposts

import (
	"bytes"
	"context"
	"crypto/sha256"
	"errors"
	"image"
	"image/jpeg"
	"io"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"

	"social.craftsky/appview/internal/video"
)

type scheduledVideoFake struct {
	allocations, uploads, polls int
	source                      string
}

func (f *scheduledVideoFake) IssueUploadWithThumbnail(context.Context, syntax.DID, string, []byte) (video.UploadAuthorization, error) {
	f.allocations++
	return video.UploadAuthorization{JobID: uuid.NewString()}, nil
}
func (f *scheduledVideoFake) UploadScheduled(_ context.Context, _ syntax.DID, _ int64, _ string, body io.Reader, _ int64, _ string, _ bool) error {
	f.uploads++
	data, err := io.ReadAll(body)
	f.source = string(data)
	return err
}
func (f *scheduledVideoFake) ScheduledResult(context.Context, syntax.DID, string, string) (video.Blob, bool, error) {
	f.polls++
	if f.polls < 3 {
		return video.Blob{}, false, nil
	}
	return video.Blob{CID: "bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a", MIMEType: "video/mp4", Size: 345}, false, nil
}

func TestScheduledVideoResumesEncodingWithoutPublishingOriginal(t *testing.T) {
	for _, manual := range []bool{false, true} {
		name := "due"
		if manual {
			name = "publish now"
		}
		t.Run(name, func(t *testing.T) { testScheduledVideo(t, manual, newMemoryPrivateObjectStore(), false) })
	}
}

func TestScheduledVideoAccessLostBeforeProvider(t *testing.T) {
	testScheduledVideo(t, false, newMemoryPrivateObjectStore(), true)
}

func TestScheduledVideoMultipartMinIO(t *testing.T) {
	endpoint := os.Getenv("TEST_S3_ENDPOINT")
	if endpoint == "" {
		t.Skip("TEST_S3_ENDPOINT is not configured")
	}
	objects, err := NewS3ObjectStore(t.Context(), S3ObjectStoreConfig{
		Endpoint: endpoint, Region: requiredTestEnv(t, "TEST_S3_REGION"),
		Bucket: requiredTestEnv(t, "TEST_S3_BUCKET"), AccessKeyID: requiredTestEnv(t, "TEST_S3_ACCESS_KEY_ID"),
		SecretAccessKey: requiredTestEnv(t, "TEST_S3_SECRET_ACCESS_KEY"), Environment: "test",
	})
	if err != nil {
		t.Fatal(err)
	}
	testScheduledVideo(t, false, objects, false)
}

func testScheduledVideo(t *testing.T, manual bool, objects PrivateObjectStore, loseAccess bool) {
	store := NewStore(newScheduledPostStoreTestPool(t))

	media, _ := newScheduledTestMediaService(t, store, objects)
	ctx := context.Background()
	now := time.Now().UTC().Truncate(time.Second)
	ids := []uuid.UUID{uuid.New(), uuid.New()}
	source := "0000ftypisom" + strings.Repeat("a", VideoPartBytes-12) + "private-tail"
	for i, id := range ids {
		staged, err := media.Put(ctx, PutPrivateMediaParams{
			ID: id, OwnerDID: "did:plc:alice", OwnerGeneration: 1, MIMEType: VideoPartMIME,
			Bytes: []byte(source[i*VideoPartBytes : min((i+1)*VideoPartBytes, len(source))]), Now: now,
		})
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = objects.Delete(context.Background(), staged.ObjectKey) })
	}
	payload, err := EncodePayload(Payload{Kind: PostKindStandard, Text: "video", Video: &PayloadVideo{
		Parts: []string{ids[0].String(), ids[1].String()}, SizeBytes: int64(len(source)),
		MIMEType: "video/mp4", Alt: "knitting", Width: 16, Height: 9,
	}})
	if err != nil {
		t.Fatal(err)
	}
	created, err := store.Create(ctx, CreateParams{
		ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(), RequestHash: [32]byte{1},
		ScheduledAt: now.Add(time.Minute), PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), PayloadVersion: 1, MediaIDs: ids,
	})
	if err != nil {
		t.Fatal(err)
	}
	pds := &recordingScheduledPDS{}
	videos := &scheduledVideoFake{}
	for i := 0; i < 5; i++ {
		clock := func() time.Time { return now }
		processor, err := NewPublicationProcessor(PublicationProcessorOptions{Store: store, Sessions: stubPublicationSessionSelector{wantOwner: "did:plc:alice", sessionID: "owner-session"}, NewCommands: recordingGuardedFactory(pds, nil), Objects: objects, Now: clock, Video: videos,
			WithPlusAccess: func(ctx context.Context, _ syntax.DID, effect func(context.Context) error) error {
				if loseAccess {
					return ErrSubscriptionRequired
				}
				return effect(ctx)
			},
		})
		if err != nil {
			t.Fatal(err)
		}
		worker, err := NewWorker(WorkerOptions{Store: store, Processor: processor, Now: clock})
		if err != nil {
			t.Fatal(err)
		}
		if _, err = worker.ProcessBatch(ctx); err != nil {
			t.Fatalf("poll %d: %v", i, err)
		}
		if i == 1 && loseAccess {
			post, err := store.Get(ctx, created.OwnerDID, created.ID)
			if err != nil || post.LastErrorCode != "subscription_required" || videos.allocations != 0 || videos.uploads != 0 || videos.polls != 0 {
				t.Fatalf("code=%s allocations=%d uploads=%d polls=%d err=%v", post.LastErrorCode, videos.allocations, videos.uploads, videos.polls, err)
			}
			return
		}
		if i == 0 && videos.allocations != 0 {
			t.Fatal("allocated before due time")
		}
		if i < 3 && pds.putCalls != 0 {
			t.Fatal("published before processing")
		}
		if i == 0 && manual {
			service, err := NewManualPublicationService(store, processor)
			if err != nil {
				t.Fatal(err)
			}
			outcome, err := service.PublishManual(ctx, UpdateParams{ID: created.ID, OwnerDID: created.OwnerDID, PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), ScheduledAt: now, Now: now, MediaIDs: ids})
			if err != nil || outcome != ManualPublicationReconciling || videos.allocations != 0 {
				t.Fatalf("manual publication: %s %v", outcome, err)
			}
		} else {
			now = now.Add(time.Minute)
		}
	}
	if videos.allocations != 1 || videos.uploads != 1 || videos.source != source || pds.uploadCalls != 0 || pds.putCalls != 1 {
		t.Fatalf("allocations %d, uploads %d, raw uploads %d, posts %d", videos.allocations, videos.uploads, pds.uploadCalls, pds.putCalls)
	}
	embed := pds.record["embed"].(map[string]any)
	if embed["$type"] != "app.bsky.embed.video" || embed["alt"] != "knitting" || embed["video"].(map[string]any)["size"] != float64(345) || pds.record["images"] != nil {
		t.Fatalf("record: %#v", pds.record)
	}
}

func TestScheduledVideoCoverAdmission(t *testing.T) {
	store := NewStore(newScheduledPostStoreTestPool(t))
	media, _ := newScheduledTestMediaService(t, store, newMemoryPrivateObjectStore())
	now := time.Now().UTC()
	stage := func(mime string, data []byte) uuid.UUID {
		id := uuid.New()
		_, err := media.Put(t.Context(), PutPrivateMediaParams{ID: id, OwnerDID: "did:plc:alice", OwnerGeneration: 1, MIMEType: mime, Bytes: data, Now: now})
		if err != nil {
			t.Fatal(err)
		}
		return id
	}
	part := stage(VideoPartMIME, []byte("0000ftypisom"))
	cover := func(width int) uuid.UUID {
		var buf bytes.Buffer
		if err := jpeg.Encode(&buf, image.NewGray(image.Rect(0, 0, width, 1080)), nil); err != nil {
			t.Fatal(err)
		}
		if buf.Len() >= video.MaxThumbnailBytes {
			t.Fatal("fixture exceeds byte limit")
		}
		return stage("image/jpeg", buf.Bytes())
	}
	oversized, valid := cover(1920), cover(1600)
	params := func(id uuid.UUID) CreateParams {
		payload, err := EncodePayload(Payload{Kind: PostKindStandard, Text: "video", Video: &PayloadVideo{Parts: []string{part.String()}, SizeBytes: 12, MIMEType: "video/mp4", ThumbMediaID: id.String()}})
		if err != nil {
			t.Fatal(err)
		}
		return CreateParams{ID: uuid.New(), OwnerDID: "did:plc:alice", OperationID: uuid.New(), RequestHash: sha256.Sum256(payload), ScheduledAt: now.Add(time.Minute), PayloadBytes: payload, PayloadHash: sha256.Sum256(payload), PayloadVersion: 1, MediaIDs: []uuid.UUID{part, id}}
	}
	bad := params(oversized)
	if _, err := store.Create(t.Context(), bad); !errors.Is(err, ErrScheduledMediaInvalid) {
		t.Fatalf("oversized cover create: %v", err)
	}
	good := params(valid)
	if _, err := store.Create(t.Context(), good); err != nil {
		t.Fatal(err)
	}
	if _, err := store.Update(t.Context(), UpdateParams{ID: good.ID, OwnerDID: good.OwnerDID, PayloadBytes: bad.PayloadBytes, PayloadHash: bad.PayloadHash, ScheduledAt: good.ScheduledAt, Now: now, MediaIDs: bad.MediaIDs}); !errors.Is(err, ErrScheduledMediaInvalid) {
		t.Fatalf("oversized cover edit: %v", err)
	}
}
