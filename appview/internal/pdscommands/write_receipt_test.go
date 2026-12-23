package pdscommands

import (
	"context"
	"errors"
	"testing"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/auth"
)

type receiptProtocol struct {
	PDSProtocol
	err     error
	receipt auth.RepositoryWriteReceipt
}

func (p receiptProtocol) ApplyWritesWithCommit(context.Context, syntax.DID, syntax.CID, []auth.RepositoryWrite) (auth.RepositoryWriteReceipt, error) {
	return p.receipt, p.err
}

func TestWriteReceiptBindsEveryStep(t *testing.T) {
	const uri syntax.ATURI = "at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaaaaa2"
	steps := []DispatchStep{{Action: "create", URI: uri, Body: []byte(`{"text":"hello"}`)}}
	cid, err := postEditTestRecordCID(map[string]any{"text": "hello"})
	if err != nil {
		t.Fatal(err)
	}
	valid := auth.RepositoryRecordResult{URI: uri, CID: cid, Type: "com.atproto.repo.applyWrites#createResult"}
	for _, tc := range []struct {
		name    string
		results []auth.RepositoryRecordResult
		ok      bool
	}{
		{"valid", []auth.RepositoryRecordResult{valid}, true},
		{"untyped", []auth.RepositoryRecordResult{{URI: uri, CID: cid}}, false},
		{"wrong action", []auth.RepositoryRecordResult{{Type: "com.atproto.repo.applyWrites#updateResult", URI: uri, CID: cid}}, false},
		{"different key", []auth.RepositoryRecordResult{{Type: valid.Type, URI: "at://did:plc:alice/social.craftsky.feed.post/3aaaaaaaaaaa3", CID: cid}}, false},
		{"mismatch", []auth.RepositoryRecordResult{{Type: valid.Type, URI: uri, CID: "bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq"}}, false},
		{"missing", nil, false},
		{"extra", []auth.RepositoryRecordResult{valid, valid}, false},
		{"missing CID", []auth.RepositoryRecordResult{{URI: uri}}, false},
		{"other owner", []auth.RepositoryRecordResult{{Type: valid.Type, URI: "at://did:plc:bob/social.craftsky.feed.post/3aaaaaaaaaaa2", CID: valid.CID}}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			p := receiptProtocol{receipt: auth.RepositoryWriteReceipt{Commit: auth.RepositoryCommit{CID: "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m", Revision: "3aaaaaaaaaaa4"}, Records: tc.results}}
			transport, err := NewPDSTransport(p)
			if err != nil {
				t.Fatal(err)
			}
			_, err = transport.ApplyWritesWithCommit(t.Context(), "did:plc:alice", "bafy-head", steps)
			if tc.ok && err != nil || !tc.ok && !errors.Is(err, auth.ErrCommitMetadataUnavailable) {
				t.Fatalf("unexpected evidence result %v", err)
			}
		})
	}
}

func TestWriteReceiptDeleteEvidence(t *testing.T) {
	const uri syntax.ATURI = "at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa2"
	commit := auth.RepositoryCommit{CID: "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m", Revision: "3aaaaaaaaaaa4"}
	result := auth.RepositoryRecordResult{Type: "com.atproto.repo.applyWrites#deleteResult"}
	for _, tc := range []struct {
		name   string
		head   auth.RepositoryCommit
		result auth.RepositoryRecordResult
		ok     bool
	}{
		{"ordinal", commit, result, true},
		{"malformed head", auth.RepositoryCommit{CID: "broken", Revision: commit.Revision}, result, false},
		{"no head", auth.RepositoryCommit{Revision: commit.Revision}, result, false},
		{"no order", auth.RepositoryCommit{CID: commit.CID}, result, false},
		{"bad order", auth.RepositoryCommit{CID: commit.CID, Revision: "bad"}, result, false},
		{"wrong action", commit, auth.RepositoryRecordResult{URI: uri, Type: "com.atproto.repo.applyWrites#createResult"}, false},
		{"untyped removal", commit, auth.RepositoryRecordResult{URI: uri}, false},
		{"content on removal", commit, auth.RepositoryRecordResult{URI: uri, Type: result.Type, CID: "bafy-value"}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			transport, err := NewPDSTransport(receiptProtocol{receipt: auth.RepositoryWriteReceipt{Commit: tc.head, Records: []auth.RepositoryRecordResult{tc.result}}})
			if err != nil {
				t.Fatal(err)
			}
			got, err := transport.ApplyWritesWithCommit(t.Context(), "did:plc:alice", "bafy-old", []DispatchStep{{URI: uri, Action: "delete"}})
			if tc.ok && (err != nil || got.Records[0].URI != uri || got.Records[0].CID != "") || !tc.ok && !errors.Is(err, auth.ErrCommitMetadataUnavailable) {
				t.Fatalf("invalid evidence accepted or valid evidence lost: %v", err)
			}
		})
	}
}

func TestWriteReceiptRejectsIncompleteBatchAndRemoteFailures(t *testing.T) {
	const owner syntax.DID = "did:plc:alice"
	steps := []DispatchStep{{Action: "delete", URI: "at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa2"}, {Action: "delete", URI: "at://did:plc:alice/app.bsky.graph.follow/3aaaaaaaaaaa3"}}
	removal := auth.RepositoryRecordResult{Type: "com.atproto.repo.applyWrites#deleteResult"}
	for _, failure := range []error{nil, context.DeadlineExceeded, auth.ErrRepositorySwapConflict} {
		receipt := auth.RepositoryWriteReceipt{Commit: auth.RepositoryCommit{CID: "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m", Revision: "3aaaaaaaaaaa4"}, Records: []auth.RepositoryRecordResult{removal}}
		if failure != nil {
			receipt.Records = append(receipt.Records, removal)
		}
		transport, err := NewPDSTransport(receiptProtocol{receipt: receipt, err: failure})
		if err != nil {
			t.Fatal(err)
		}
		result, err := transport.ApplyWritesWithCommit(t.Context(), owner, "bafy-head", steps)
		if err == nil || len(result.Records) != 0 || result.Commit.CID != "" || failure != nil && !errors.Is(err, failure) {
			t.Fatalf("failure %v yielded %v, %v", failure, result, err)
		}
	}
}

func (p receiptProtocol) LatestCommitMetadata(context.Context, syntax.DID) (auth.RepositoryCommit, error) {
	return p.receipt.Commit, p.err
}

func TestWriteObservationRejectsMalformedHead(t *testing.T) {
	for _, head := range []auth.RepositoryCommit{
		{CID: "bafyreicommit", Revision: "3aaaaaaaaaaa5"},
		{CID: "bafyreif7dhriwzuzrl3gsrxjo3mzxt5jdls7yo3jwoashfx74og6n3ck4m", Revision: "invalid"},
	} {
		transport, err := NewPDSTransport(receiptProtocol{receipt: auth.RepositoryWriteReceipt{Commit: head}})
		if err != nil {
			t.Fatal(err)
		}
		if _, err := transport.LatestCommitMetadata(t.Context(), "did:plc:alice"); !errors.Is(err, auth.ErrCommitMetadataUnavailable) {
			t.Errorf("accepted malformed head %+v: %v", head, err)
		}
	}
}
