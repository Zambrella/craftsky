package ingestion

import (
	"cmp"
	"errors"
	"slices"

	"github.com/bluesky-social/indigo/atproto/syntax"
)

var ErrRepositorySnapshotUnverified = errors.New("repository snapshot is not verified")

// RepositorySnapshotRecord is one record decoded from a complete repository.
type RepositorySnapshotRecord struct {
	URI    syntax.ATURI
	CID    syntax.CID
	Record []byte
}

func (snapshot VerifiedRepositorySnapshot) Collection(
	did syntax.DID,
	collection syntax.NSID,
) (syntax.CID, []RepositorySnapshotRecord, error) {
	if snapshot.verified == nil || snapshot.verified.did != did {
		return "", nil, ErrRepositorySnapshotUnverified
	}
	records := make([]RepositorySnapshotRecord, 0)
	if err := snapshot.verified.walkRecords(func(record RepositorySnapshotRecord) error {
		if record.URI.Collection() == collection {
			record.Record = slices.Clone(record.Record)
			records = append(records, record)
		}
		return nil
	}); err != nil {
		return "", nil, err
	}
	return snapshot.verified.root, records, nil
}

// VerifiedRepositorySnapshot can only receive its verification marker from the
// concrete bounded repository fetcher in this package.
type VerifiedRepositorySnapshot struct {
	verified *verifiedRepositorySnapshot
}

type verifiedRepositorySnapshot struct {
	did         syntax.DID
	revision    syntax.TID
	root        syntax.CID
	records     []RepositorySnapshotRecord
	stage       *repositoryRecordStage
	collections map[syntax.NSID]struct{}
}

// Close releases the scratch space of a staged snapshot. In-memory snapshots
// have no resources to release.
func (snapshot VerifiedRepositorySnapshot) Close() error {
	if snapshot.verified == nil || snapshot.verified.stage == nil {
		return nil
	}
	return snapshot.verified.stage.file.Close()
}

// walkRecords yields the repository's registered records in bytewise URI order.
func (snapshot *verifiedRepositorySnapshot) walkRecords(yield func(RepositorySnapshotRecord) error) error {
	if snapshot.stage != nil {
		return snapshot.stage.walk(yield)
	}
	for _, record := range snapshot.records {
		if err := yield(record); err != nil {
			return err
		}
	}
	return nil
}

func newVerifiedRepositorySnapshot(
	did syntax.DID,
	revision syntax.TID,
	root syntax.CID,
	records []RepositorySnapshotRecord,
) VerifiedRepositorySnapshot {
	cloned := make([]RepositorySnapshotRecord, len(records))
	for i, record := range records {
		record.Record = append([]byte(nil), record.Record...)
		cloned[i] = record
	}
	slices.SortFunc(cloned, func(a, b RepositorySnapshotRecord) int { return cmp.Compare(a.URI, b.URI) })
	return VerifiedRepositorySnapshot{verified: &verifiedRepositorySnapshot{
		did: did, revision: revision, root: root, records: cloned,
	}}
}
