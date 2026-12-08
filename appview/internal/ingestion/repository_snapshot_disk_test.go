package ingestion_test

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net/http"
	"slices"
	"testing"

	"github.com/bluesky-social/indigo/atproto/atcrypto"
	"github.com/bluesky-social/indigo/atproto/identity"
	"github.com/bluesky-social/indigo/atproto/syntax"
	blocks "github.com/ipfs/go-block-format"
	"github.com/ipfs/go-cid"
	"github.com/ipld/go-car"
	carutil "github.com/ipld/go-car/util"

	"social.craftsky/appview/internal/ingestion"
)

func TestDiskRepositorySnapshotStagesOnlyCompleteVerifiedCollections(t *testing.T) {
	did := syntax.DID("did:plc:disksnapshot")
	collection := syntax.NSID("app.bsky.graph.follow")
	excluded := repairFixtureRecord(did, "com.example.archive.entry", "self", "excluded")
	first := repairFixtureRecord(did, collection, "a", "original")
	second := repairFixtureRecord(did, collection, "z", "updated")
	key := repairSnapshotKey(t)
	body := buildSignedRepairCAR(t, did, "3aaaaaaaaaaa2", key, []repairFixture{second, excluded, first})
	registry := repairRegistry{collection}

	t.Run("reordered blocks and duplicates", func(t *testing.T) {
		reordered := rewriteDiskSnapshotFixture(t, body, "", false)
		fetcher := diskSnapshotFixtureFetcher(t, did, key, reordered)
		snapshot, err := fetcher.Fetch(t.Context(), did, registry)
		if err != nil {
			t.Fatalf("fetch reordered snapshot: %v: %v", err, errors.Unwrap(err))
		}
		t.Cleanup(func() { _ = snapshot.Close() })
		for range 2 {
			_, records, err := snapshot.Collection(did, collection)
			if err != nil || len(records) != 2 || records[0].URI != first.uri || records[1].URI != second.uri {
				t.Fatalf("staged records = (%v, %v), want %s followed by %s", records, err, first.uri, second.uri)
			}
		}
		_, excludedRecords, err := snapshot.Collection(did, excluded.collection)
		if err != nil || len(excludedRecords) != 0 {
			t.Fatalf("excluded records = (%v, %v), want empty", excludedRecords, err)
		}
		if err := snapshot.Close(); err != nil {
			t.Fatal(err)
		}
		if _, _, err := snapshot.Collection(did, collection); err == nil {
			t.Fatal("closed scratch data remained readable")
		}
	})

	t.Run("missing record outside retained collections", func(t *testing.T) {
		partial := rewriteDiskSnapshotFixture(t, body, excluded.cid, false)
		fetcher := diskSnapshotFixtureFetcher(t, did, key, partial)
		snapshot, err := fetcher.Fetch(t.Context(), did, registry)
		assertUnverifiedDiskSnapshot(t, snapshot, did, collection, err, "mst_invalid")
	})

	t.Run("complete tree followed by truncated section", func(t *testing.T) {
		partial := rewriteDiskSnapshotFixture(t, body, "", true)
		fetcher := diskSnapshotFixtureFetcher(t, did, key, partial)
		snapshot, err := fetcher.Fetch(t.Context(), did, registry)
		assertUnverifiedDiskSnapshot(t, snapshot, did, collection, err, "car_malformed")
	})
}

func assertUnverifiedDiskSnapshot(
	t *testing.T,
	snapshot ingestion.VerifiedRepositorySnapshot,
	did syntax.DID,
	collection syntax.NSID,
	err error,
	reason string,
) {
	t.Helper()
	t.Cleanup(func() { _ = snapshot.Close() })
	var snapshotErr *ingestion.RepositorySnapshotError
	if !errors.As(err, &snapshotErr) || snapshotErr.ReasonCode() != reason {
		t.Fatalf("snapshot error = %v, want %s", err, reason)
	}
	if _, _, err := snapshot.Collection(did, collection); !errors.Is(err, ingestion.ErrRepositorySnapshotUnverified) {
		t.Fatalf("failed fetch returned a verified snapshot: %v", err)
	}
}

func rewriteDiskSnapshotFixture(t *testing.T, body []byte, omit syntax.CID, truncate bool) []byte {
	t.Helper()
	reader, err := car.NewCarReader(bytes.NewReader(body))
	if err != nil {
		t.Fatal(err)
	}
	var sections []blocks.Block
	for {
		section, err := reader.Next()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		if syntax.CID(section.Cid().String()) != omit {
			sections = append(sections, section)
		}
	}
	slices.Reverse(sections)
	sections = append(sections, sections[0])
	var result bytes.Buffer
	if err := car.WriteHeader(&car.CarHeader{Roots: []cid.Cid{reader.Header.Roots[0]}, Version: 1}, &result); err != nil {
		t.Fatal(err)
	}
	for _, section := range sections {
		if err := carutil.LdWrite(&result, section.Cid().Bytes(), section.RawData()); err != nil {
			t.Fatal(err)
		}
	}
	if truncate {
		result.WriteByte(1) // a section length with no section data
	}
	return result.Bytes()
}

type diskSnapshotFixtureTransport func(*http.Request) (*http.Response, error)

func (transport diskSnapshotFixtureTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	return transport(req)
}

func diskSnapshotFixtureFetcher(t *testing.T, did syntax.DID, key atcrypto.PrivateKey, body []byte) *ingestion.DiskRepositorySnapshotFetcher {
	t.Helper()
	public, err := key.PublicKey()
	if err != nil {
		t.Fatal(err)
	}
	directory := repairDirectoryFunc(func(context.Context, syntax.DID) (*identity.Identity, error) {
		return &identity.Identity{
			DID:      did,
			Keys:     map[string]identity.VerificationMethod{"atproto": {Type: "Multikey", PublicKeyMultibase: public.Multibase()}},
			Services: map[string]identity.ServiceEndpoint{"atproto_pds": {Type: "AtprotoPersonalDataServer", URL: "https://pds.example"}},
		}, nil
	})
	client := &http.Client{Transport: diskSnapshotFixtureTransport(func(*http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(bytes.NewReader(body))}, nil
	})}
	fetcher, err := ingestion.NewDiskRepositorySnapshotFetcher(directory, client)
	if err != nil {
		t.Fatal(err)
	}
	return fetcher
}
