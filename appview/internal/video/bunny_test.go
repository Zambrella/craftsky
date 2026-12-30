package video

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"image"
	"image/jpeg"
	"io"
	"net/http"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/pdseffects"
	"social.craftsky/appview/internal/testdb"
)

type bunnyRoundTrip func(*http.Request) (*http.Response, error)

func (f bunnyRoundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

type bunnyEffects struct {
	calls int
	err   error
	body  []byte
}

func (f *bunnyEffects) UploadBlob(ctx context.Context, r pdseffects.UploadBlobRequest) (*auth.UploadedBlob, error) {
	f.calls++
	if f.err != nil {
		return nil, f.err
	}
	if r.Body == nil || len(r.Bytes) != 0 {
		return nil, errors.New("video must be streamed")
	}
	body, err := io.ReadAll(r.Body)
	if err != nil {
		return nil, err
	}
	f.body = body
	cid, _, err := pdseffects.PredictBlobCID(body)
	if err != nil {
		return nil, err
	}
	return &auth.UploadedBlob{CID: cid.String(), MIME: r.MIME, Size: int64(len(body)), Raw: map[string]any{"$type": "blob"}}, nil
}
func TestBunnyPublicationOwnershipDurabilityAndPlayback(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := context.Background()
	owner := syntax.DID("did:plc:bunny-owner")
	_, err := pool.Exec(ctx, `INSERT INTO owner_lifecycles(owner_did,state,generation,auth_epoch,transition_reason,transitioned_at) VALUES($1,'active',1,1,'test',now())`, owner)
	if err != nil {
		t.Fatal(err)
	}
	effects := &bunnyEffects{}
	runner := &fakeSessionRunner{session: &oauth.ClientSession{Data: &oauth.ClientSessionData{HostURL: "https://pds.example"}}}
	b, err := NewBunny(pool, "123", "private-key-canary", "test.b-cdn.net", func(context.Context, syntax.DID, string) (BunnyBlobEffects, error) { return effects, nil }, nil, runner)
	if err != nil {
		t.Fatal(err)
	}
	discoveries := 0
	b.SetPDSBlobLimits(NewPDSBlobLimits(&http.Client{Transport: bunnyRoundTrip(func(*http.Request) (*http.Response, error) {
		discoveries++
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"blobUploadLimit":50}`))}, nil
	})}))
	const video = "aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa"
	const mp4 = "\x00\x00\x00\x18ftypisomsynthetic-video"
	const collection = "bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb"
	var title, metadataJob, metadataCID string
	var coverUploads, scheduledUploads int
	var cover bytes.Buffer
	if err := jpeg.Encode(&cover, image.NewRGBA(image.Rect(0, 0, 90, 90)), nil); err != nil {
		t.Fatal(err)
	}
	b.client.Transport = bunnyRoundTrip(func(r *http.Request) (*http.Response, error) {
		data := ""
		switch {
		case r.Method == http.MethodPut && r.URL.Path == "/library/123/videos/"+video:
			body, err := io.ReadAll(r.Body)
			if err != nil || string(body) != mp4 || r.ContentLength != int64(len(mp4)) || r.Header.Get("AccessKey") != "private-key-canary" {
				t.Fatal("invalid scheduled source upload")
			}
			scheduledUploads++
		case r.URL.Host == "test.b-cdn.net":
			if r.Header.Get("AccessKey") != "" {
				t.Fatal("key forwarded to CDN")
			}
			data = mp4
		case strings.HasSuffix(r.URL.Path, "/collections"):
			if r.URL.Query().Get("search") != owner.String() {
				t.Fatal("collection lookup must use the owner DID")
			}
			data = `{"totalItems":1,"items":[{"guid":"` + collection + `","name":"` + owner.String() + `"}]}`
		case r.Method == "POST" && strings.HasSuffix(r.URL.Path, "/videos"):
			if r.Header.Get("AccessKey") != "private-key-canary" {
				t.Fatal("missing management key")
			}
			var input map[string]string
			if err := json.NewDecoder(r.Body).Decode(&input); err != nil || input["collectionId"] != collection {
				t.Fatal("video must be created in its owner's collection", err)
			}
			title = input["title"]
			data = `{"guid":"` + video + `"}`
		case r.Method == "POST" && strings.HasSuffix(r.URL.Path, "/"+video+"/thumbnail"):
			if r.Header.Get("AccessKey") != "private-key-canary" || r.Header.Get("Content-Type") != "application/octet-stream" {
				t.Fatal("invalid Bunny thumbnail request headers")
			}
			config, err := jpeg.DecodeConfig(r.Body)
			if err != nil || config.Width != 90 || config.Height != 51 {
				t.Fatalf("thumbnail does not match the video ratio: %+v %v", config, err)
			}
			coverUploads++
			data = `{"success":true}`
		case r.Method == "POST":
			var input struct {
				Tags []struct{ Property, Value string } `json:"metaTags"`
			}
			if err := json.NewDecoder(r.Body).Decode(&input); err != nil {
				t.Fatal(err)
			}
			for _, tag := range input.Tags {
				switch tag.Property {
				case "craftsky:uploadJobId":
					metadataJob = tag.Value
				case "craftsky:source":
					if tag.Value != "upload" {
						t.Fatal("wrong upload source")
					}
				case "craftsky:pdsBlobCid":
					metadataCID = tag.Value
				default:
					t.Fatal("unexpected metadata field")
				}
			}
			data = `{}`
		default:
			filename := "thumbnail.jpg"
			if coverUploads > 0 {
				filename = "custom-cover.jpg"
			}
			data = `{"guid":"` + video + `","videoLibraryId":123,"status":4,"length":3,"width":1920,"height":1080,"encodeProgress":100,"hasMP4Fallback":true,"availableResolutions":"360p,720p","thumbnailFileName":"` + filename + `"}`
		}
		return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(data)), ContentLength: int64(len(data))}, nil
	})
	authorization, err := b.IssueUploadWithThumbnail(ctx, owner, "session", cover.Bytes())
	if err != nil {
		t.Fatal(err)
	}
	if discoveries != 1 {
		t.Fatal("capability discovery must precede source upload", discoveries)
	}
	if !strings.HasSuffix(title, " UTC · "+authorization.JobID[:8]) || authorization.Title != title || authorization.CollectionID != collection || metadataJob != authorization.JobID || metadataCID != "" {
		t.Fatal("missing unique title or initial technical metadata")
	}
	expected := sha256.Sum256([]byte("123private-key-canary" + strconv.FormatInt(authorization.ExpiresAt.Unix(), 10) + video))
	if authorization.Provider != "bunny" || authorization.Token != hex.EncodeToString(expected[:]) {
		t.Fatal("incorrect upload signature")
	}
	if _, err = b.Status(ctx, "did:plc:foreign", "foreign-session", authorization.JobID); !errors.Is(err, ErrVideoJobNotFound) {
		t.Fatal("foreign owner could access job", err)
	}
	for _, recovering := range []bool{false, true} {
		if err := b.UploadScheduled(ctx, owner, 1, authorization.JobID, strings.NewReader(mp4), int64(len(mp4)), "video/mp4", recovering); err != nil {
			t.Fatal(err)
		}
	}
	if scheduledUploads != 1 {
		t.Fatalf("source uploaded %d times", scheduledUploads)
	}
	status, err := b.Status(ctx, owner, "session", authorization.JobID)
	if err != nil {
		t.Fatal(err)
	}
	if discoveries != 1 {
		t.Fatal("cached PDS capability was not reused", discoveries)
	}
	if status.State != "JOB_STATE_COMPLETED" || effects.calls != 1 || string(effects.body) != mp4 {
		t.Fatalf("incomplete handoff: %+v, calls %d", status, effects.calls)
	}
	result, failed, err := b.ScheduledResult(ctx, owner, "session", authorization.JobID)
	if err != nil || failed || result.Size != int64(len(mp4)) || result.CID == "" {
		t.Fatal("scheduled proof unavailable", err)
	}
	// A restarted service can recover the exact proof without another PDS upload.
	again, err := b.Status(ctx, owner, "session", authorization.JobID)
	if err != nil || again.State != "JOB_STATE_COMPLETED" || effects.calls != 1 || coverUploads != 1 {
		t.Fatal("completion was not durable", err)
	}
	var cleared bool
	if err = pool.QueryRow(ctx, "SELECT pending_thumbnail IS NULL FROM bunny_video_jobs WHERE id=$1", authorization.JobID).Scan(&cleared); err != nil || !cleared {
		t.Fatal("completed job retained its staged thumbnail", err)
	}
	contentCID, _, _ := pdseffects.PredictBlobCID([]byte(mp4))
	if metadataCID != contentCID.String() {
		t.Fatal("PDS blob CID not attached after handoff")
	}
	proof := Blob{CID: contentCID, MIMEType: "video/mp4", Size: int64(len(mp4))}
	if _, err = b.Verify(ctx, owner, authorization.JobID, proof); err != nil {
		t.Fatal(err)
	}
	proof.Size++
	if _, err = b.Verify(ctx, owner, authorization.JobID, proof); err == nil {
		t.Fatal("forged proof accepted")
	}
	playlist, poster := b.URLs(owner, contentCID)
	if playlist != "https://test.b-cdn.net/"+video+"/playlist.m3u8" || poster != "https://test.b-cdn.net/"+video+"/custom-cover.jpg" {
		t.Fatal("incorrect playback mapping")
	}
	_, _, embedURL := b.URLsWithEmbed(owner, contentCID)
	if embedURL != "https://player.mediadelivery.net/embed/123/"+video {
		t.Fatal("incorrect hosted player mapping")
	}
	if _, _, foreign := b.URLsWithEmbed("did:plc:foreign", contentCID); foreign != "" {
		t.Fatal("foreign owner received hosted mapping")
	}
	_, err = pool.Exec(ctx, "UPDATE bunny_video_jobs SET created_at=now()-interval '8 days' WHERE id=$1", authorization.JobID)
	if err != nil {
		t.Fatal(err)
	}
	count, err := b.Cleanup(ctx, false)
	if err != nil || count != 1 {
		t.Fatal("cleanup preview", count, err)
	}
	_, err = pool.Exec(ctx, `INSERT INTO craftsky_posts(uri,did,rkey,cid,text,record,created_at)
 VALUES($1,$2,'testvideo','postcid','video',jsonb_build_object('embed',jsonb_build_object('video',jsonb_build_object('ref',jsonb_build_object('$link',$3::text)))) ,now())`, "at://"+owner.String()+"/social.craftsky.feed.post/testvideo", owner, contentCID.String())
	if err != nil {
		t.Fatal(err)
	}
	count, err = b.Cleanup(ctx, true)
	if err != nil || count != 0 {
		t.Fatal("referenced video must be retained", count, err)
	}
	_, err = pool.Exec(ctx, "DELETE FROM craftsky_posts WHERE did=$1", owner)
	if err != nil {
		t.Fatal(err)
	}
	count, err = b.Cleanup(ctx, true)
	if err != nil || count != 1 {
		t.Fatal("unreferenced cleanup", count, err)
	}
	_, err = pool.Exec(ctx, "UPDATE owner_lifecycles SET generation=2,state='departed',transition_reason='test departure',transitioned_at=now(),updated_at=now() WHERE owner_did=$1", owner)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = b.Status(ctx, owner, "session", authorization.JobID); !errors.Is(err, ErrVideoJobNotFound) {
		t.Fatal("stale owner generation accepted", err)
	}
}

func TestBunnyDownloadRejectsRedirectOversizeAndInvalidMP4(t *testing.T) {
	for _, test := range []struct {
		name   string
		status int
		size   int64
		body   string
	}{{"redirect", 302, 0, ""}, {"oversize", 200, 300000001, ""}, {"invalid", 200, 16, "not-an-mp4-file!"}} {
		t.Run(test.name, func(t *testing.T) {
			b := &Bunny{cdn: "test.b-cdn.net", client: &http.Client{Timeout: time.Second, Transport: bunnyRoundTrip(func(*http.Request) (*http.Response, error) {
				return &http.Response{StatusCode: test.status, ContentLength: test.size, Body: io.NopCloser(strings.NewReader(test.body))}, nil
			})}}
			if file, err := b.download(context.Background(), "video", "720p", maxVideoBlobBytes); err == nil {
				file.Close()
				t.Fatal("unsafe media accepted")
			}
		})
	}
}

type rejectedBunnySession struct{ err error }

func (r rejectedBunnySession) WithActiveSession(context.Context, syntax.DID, string, auth.OAuthSessionOperation) error {
	return r.err
}
func TestBunnyRejectsExpiredPDSSessionBeforeAllocating(t *testing.T) {
	for _, cause := range []error{auth.ErrPDSSessionExpired, auth.ErrPDSPermissionsRequired} {
		b := &Bunny{sessions: rejectedBunnySession{err: cause}}
		if _, err := b.IssueUpload(context.Background(), "did:plc:owner", "session"); !errors.Is(err, cause) {
			t.Fatal("lost PDS authentication error", err)
		}
	}
}

func TestBunnyUploadTimeoutPersistsAcrossStatusPolls(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := context.Background()
	owner := syntax.DID("did:plc:timeout-owner")
	if _, err := pool.Exec(ctx, "INSERT INTO owner_lifecycles(owner_did,state,generation,auth_epoch,transition_reason,transitioned_at) VALUES($1,'active',1,1,'test',now())", owner); err != nil {
		t.Fatal(err)
	}
	const job = "cccccccc-cccc-4ccc-accc-cccccccccccc"
	const video = "aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa"
	if _, err := pool.Exec(ctx, "INSERT INTO bunny_video_jobs(id,owner_did,owner_generation,library_id,video_id) VALUES($1,$2,1,'123',$3)", job, owner, video); err != nil {
		t.Fatal(err)
	}
	effects := &bunnyEffects{err: &pdseffects.OutcomeAmbiguousError{Cause: context.DeadlineExceeded}}
	b, err := NewBunny(pool, "123", "private-key-canary", "test.b-cdn.net", func(context.Context, syntax.DID, string) (BunnyBlobEffects, error) { return effects, nil }, nil)
	if err != nil {
		t.Fatal(err)
	}
	b.client.Transport = bunnyRoundTrip(func(r *http.Request) (*http.Response, error) {
		data := `{"guid":"` + video + `","videoLibraryId":123,"status":4,"length":600,"hasMP4Fallback":true,"availableResolutions":"720p"}`
		if r.URL.Host == "test.b-cdn.net" {
			data = "\x00\x00\x00\x18ftypisomsynthetic-video"
		}
		return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(data)), ContentLength: int64(len(data))}, nil
	})
	for range 2 {
		status, err := b.Status(ctx, owner, "session", job)
		if err != nil || status.State != "JOB_STATE_FAILED" || status.Error != "video_upload_timeout" {
			t.Fatalf("timeout status = %+v, error = %v", status, err)
		}
	}
	if effects.calls != 1 {
		t.Fatal("uncertain upload repeated")
	}
}

func TestBunnyPDSLimitRejectsBeforeUploadAndPersistsFailure(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	ctx := t.Context()
	owner := syntax.DID("did:plc:limited-owner")
	const job = "cccccccc-cccc-4ccc-accc-cccccccccccc"
	const video = "aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa"
	_, err := pool.Exec(ctx, `INSERT INTO owner_lifecycles(owner_did,state,generation,auth_epoch,transition_reason,transitioned_at) VALUES($1,'active',1,1,'test',now())`, owner)
	if err != nil {
		t.Fatal(err)
	}
	_, err = pool.Exec(ctx, `INSERT INTO bunny_video_jobs(id,owner_did,owner_generation,library_id,video_id) VALUES($1,$2,1,'123',$3)`, job, owner, video)
	if err != nil {
		t.Fatal(err)
	}
	effects := &bunnyEffects{}
	runner := &fakeSessionRunner{session: &oauth.ClientSession{Data: &oauth.ClientSessionData{HostURL: "https://pds.example"}}}
	b, err := NewBunny(pool, "123", "key", "test.b-cdn.net", func(context.Context, syntax.DID, string) (BunnyBlobEffects, error) { return effects, nil }, nil, runner)
	if err != nil {
		t.Fatal(err)
	}
	discoveries := 0
	b.SetPDSBlobLimits(NewPDSBlobLimits(&http.Client{Transport: bunnyRoundTrip(func(*http.Request) (*http.Response, error) {
		discoveries++
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"blobUploadLimit":12}`))}, nil
	})}))
	downloads := 0
	b.client.Transport = bunnyRoundTrip(func(r *http.Request) (*http.Response, error) {
		body := `{"guid":"` + video + `","videoLibraryId":123,"status":4,"length":3,"hasMP4Fallback":true,"availableResolutions":"720p,360p"}`
		if r.URL.Host == b.cdn {
			downloads++
			body = "\x00\x00\x00\x18ftypisomtoo-large"
		}
		return &http.Response{StatusCode: 200, ContentLength: int64(len(body)), Body: io.NopCloser(strings.NewReader(body))}, nil
	})
	for range 2 {
		status, err := b.Status(ctx, owner, "session", job)
		if err != nil || status.State != "JOB_STATE_FAILED" || status.Error != "pds_blob_too_large" {
			t.Fatal(status, err)
		}
	}
	if effects.calls != 0 || downloads != 2 || discoveries != 1 {
		t.Fatal("unexpected upload or repeated processing", effects.calls, downloads, discoveries)
	}
	// Rollback retains the failed job and maps the new code to an older one.
	for _, direction := range []string{"down", "up"} {
		migration, err := os.ReadFile("../../migrations/000121_video_blob_limits." + direction + ".sql")
		if err != nil {
			t.Fatal(err)
		}
		if _, err = pool.Exec(ctx, string(migration)); err != nil {
			t.Fatal(err)
		}
	}
	var code string
	if err := pool.QueryRow(ctx, "SELECT failure_code FROM bunny_video_jobs WHERE id=$1", job).Scan(&code); err != nil || code != "processing_failed" {
		t.Fatal(code, err)
	}
}
