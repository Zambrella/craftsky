package ingestion_test

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"social.craftsky/appview/internal/auth"
	"strings"
	"testing"
	"time"

	"github.com/bluesky-social/indigo/atproto/identity"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/ingestion"
	"social.craftsky/appview/internal/recordjson"
)

func TestWriteVerificationStableHead(t *testing.T) {
	const did syntax.DID = "did:plc:alice"
	const uri syntax.ATURI = "at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa2"
	key, err := repairSnapshotKey(t).PublicKey()
	if err != nil {
		t.Fatal(err)
	}
	directory := repairDirectoryFunc(func(context.Context, syntax.DID) (*identity.Identity, error) {
		return &identity.Identity{DID: did, Keys: map[string]identity.VerificationMethod{"atproto": {Type: "Multikey", PublicKeyMultibase: key.Multibase()}}, Services: map[string]identity.ServiceEndpoint{"atproto_pds": {Type: "AtprotoPersonalDataServer", URL: "https://pds.example"}}}, nil
	})
	const body = `{"subject":"did:plc:bob"}`
	cid, err := recordjson.RecordCID([]byte(body))
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name   string
		status int
		valid  bool
	}{
		{"throttled", 429, false}, {"present", 200, true}, {"absence", 400, true}, {"ambiguous", 404, false}, {"moving", 200, false}, {"bad commit", 200, false}, {"invalid cid bytes", 200, false}, {"oversize", 200, false}, {"wrong uri", 200, false}, {"wrong body", 200, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			n := 0
			client := &http.Client{Transport: diskSnapshotFixtureTransport(func(r *http.Request) (*http.Response, error) {
				n++
				if r.URL.Host != "pds.example" || r.Header.Get("Authorization") != "" {
					t.Fatal("unexpected request authority")
				}
				status := 200
				head := cid.String()
				if tc.name == "bad commit" {
					head = "broken"
				}
				if tc.name == "invalid cid bytes" {
					head = "bafyreicommit"
				}
				rev := "3aaaaaaaaaaa5"
				if n == 3 && tc.name == "moving" {
					rev = "3aaaaaaaaaaa6"
				}
				raw := fmt.Sprintf(`{"cid":%q,"rev":%q}`, head, rev)
				if n == 2 {
					if r.URL.Path != "/xrpc/com.atproto.repo.getRecord" || r.URL.Query().Get("repo") != did.String() {
						t.Fatal("wrong record request")
					}
					status = tc.status
					raw = fmt.Sprintf(`{"uri":%q,"cid":%q,"value":%s}`, uri, cid, body)
					if tc.name == "oversize" {
						raw += strings.Repeat(" ", 2<<20) + "!"
					}
					if tc.name == "wrong uri" {
						raw = strings.Replace(raw, "alice", "bob", 1)
					}
					if tc.name == "wrong body" {
						raw = strings.Replace(raw, "bob", "eve", 1)
					}
					if status != 200 {
						raw = `{"error":"RecordNotFound"}`
					}
				} else if r.URL.Path != "/xrpc/com.atproto.sync.getLatestCommit" {
					t.Fatal("expected latest commit")
				}
				return &http.Response{StatusCode: status, Header: http.Header{"Retry-After": []string{"900"}}, Body: io.NopCloser(strings.NewReader(raw))}, nil
			})}
			f, err := ingestion.NewRepositorySnapshotFetcher(directory, client)
			if err != nil {
				t.Fatal(err)
			}
			rev, got, err := f.VerifyRecord(t.Context(), uri)
			if tc.status == 429 {
				var limited *auth.RateLimitError
				if !errors.As(err, &limited) || limited.RetryAfter != 15*time.Minute || n != 2 {
					t.Fatalf("throttle evidence %v requests %d", err, n)
				}
			}
			if (err == nil) != tc.valid || tc.valid && (n != 3 || rev != "3aaaaaaaaaaa5" || (tc.status == 200 && got != cid) || (tc.status == 400 && got != "")) {
				t.Fatalf("head=%v cid=%v err=%v calls=%d", rev, got, err, n)
			}
		})
	}
}
