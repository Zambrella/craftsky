package ingestion

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"

	"github.com/bluesky-social/indigo/atproto/atdata"
	"github.com/bluesky-social/indigo/atproto/identity"
	atrepo "github.com/bluesky-social/indigo/atproto/repo"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/ipfs/go-cid"

	"social.craftsky/appview/internal/federatedhttp"
)

const maxRepositorySnapshotStageBytes = 256 << 20

// DiskRepositorySnapshotFetcher prepares a bounded, verified stream for
// background reconciliation. Request-path reads use RepositorySnapshotFetcher.
type DiskRepositorySnapshotFetcher struct {
	source *RepositorySnapshotFetcher
}

func NewDiskRepositorySnapshotFetcher(directory identity.Directory, client *http.Client) (*DiskRepositorySnapshotFetcher, error) {
	source, err := NewRepositorySnapshotFetcher(directory, client)
	if err != nil {
		return nil, err
	}
	return &DiskRepositorySnapshotFetcher{source: source}, nil
}

// Fetch stages a complete verified snapshot. The caller closes it after repair.
func (fetcher *DiskRepositorySnapshotFetcher) Fetch(
	ctx context.Context,
	did syntax.DID,
	registry RepositoryCollectionRegistry,
) (VerifiedRepositorySnapshot, error) {
	if fetcher == nil || fetcher.source == nil || did == "" || registry == nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("invalid_request", errors.New("repository snapshot request is invalid"))
	}
	ctx, cancel := context.WithTimeout(ctx, RepositorySnapshotTimeout)
	defer cancel()

	registered, err := resolveRepositoryCollections(registry.Collections())
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}
	before, body, err := fetcher.source.open(ctx, did)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}
	defer body.Close()

	archive, size, err := downloadRepositoryCAR(body)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}
	defer archive.Close()
	_ = body.Close()

	index, root, err := indexRepositoryCAR(ctx, archive.File, size)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}
	rawCommit, err := index.readBlock(root)
	if err != nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("repository_invalid", err)
	}
	var commit atrepo.Commit
	raw := bytes.NewReader(rawCommit)
	if err := commit.UnmarshalCBOR(raw); err != nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("repository_invalid", err)
	}
	if raw.Len() != 0 {
		return VerifiedRepositorySnapshot{}, snapshotFailure("repository_invalid", errors.New("trailing data in repository commit"))
	}
	if err := commit.VerifyStructure(); err != nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("repository_invalid", err)
	}
	revision, err := verifyRepositoryCommit(&commit, did, before)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}

	stage, err := stageRepositoryRecords(ctx, index, did, commit.Data, registered)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}

	if err := fetcher.source.checkSource(ctx, did, before); err != nil {
		_ = stage.file.Close()
		return VerifiedRepositorySnapshot{}, err
	}
	if err := ctx.Err(); err != nil {
		_ = stage.file.Close()
		return VerifiedRepositorySnapshot{}, snapshotFailure("source_unavailable", err)
	}
	return VerifiedRepositorySnapshot{verified: &verifiedRepositorySnapshot{
		did: did, revision: revision, root: syntax.CID(root.String()), collections: registered,
		stage: stage,
	}}, nil
}

func downloadRepositoryCAR(body io.Reader) (*repositoryScratch, int64, error) {
	archive, err := openRepositoryScratch()
	if err != nil {
		return nil, 0, snapshotFailure("scratch_unavailable", err)
	}

	// Keep local write errors distinct from remote read failures. The reader
	// probes one extra byte, including when the supplied client has no cap.
	writer := &repositoryScratchWriter{file: archive.File, remaining: federatedhttp.MaxPDSRepositoryRepairResponseBytes}
	size, err := io.Copy(writer, io.LimitReader(body, writer.remaining+1))
	switch {
	case writer.err != nil:
		_ = archive.Close()
		if errors.Is(writer.err, errRepositoryScratchLimit) {
			return nil, 0, snapshotFailure(repositoryDownloadOversizedReason, writer.err)
		}
		return nil, 0, snapshotFailure("scratch_unavailable", writer.err)
	case err != nil:
		_ = archive.Close()
		return nil, 0, repositoryDownloadFailure("download_incomplete", err)
	}

	return archive, size, nil
}

func stageRepositoryRecords(
	ctx context.Context,
	index *repositoryCARIndex,
	did syntax.DID,
	dataRoot cid.Cid,
	registered map[syntax.NSID]struct{},
) (*repositoryRecordStage, error) {
	stage, err := openRepositoryScratch()
	if err != nil {
		return nil, snapshotFailure("scratch_unavailable", err)
	}
	keepStage := false
	defer func() {
		if !keepStage {
			_ = stage.Close()
		}
	}()
	writer := &repositoryScratchWriter{file: stage.File, remaining: maxRepositorySnapshotStageBytes}
	encoder := json.NewEncoder(writer)
	recordCount := 0

	err = index.walkMST(ctx, dataRoot, func(key []byte, recordCID cid.Cid) error {
		collection, rkey, err := syntax.ParseRepoPath(string(key))
		if err != nil {
			return err
		}
		block, exists := index.blocks[recordCID]
		if !exists {
			return errors.New("repository record block is missing")
		}
		if _, wanted := registered[collection]; !wanted {
			return nil
		}
		if block.size > maxDurableRecordBytes {
			return errRepositoryVerificationBudget
		}
		rawRecord, err := index.readBlock(recordCID)
		if err != nil {
			return err
		}
		decoded, err := atdata.UnmarshalCBOR(rawRecord)
		if err != nil {
			return err
		}
		record, err := json.Marshal(decoded)
		if err != nil {
			return err
		}
		if len(record) > maxDurableRecordBytes {
			return errRepositoryVerificationBudget
		}
		err = encoder.Encode(stagedRepositoryRecord{
			URI: syntax.ATURI("at://" + did.String() + "/" + collection.String() + "/" + rkey.String()),
			CID: recordCID.String(), Record: record,
		})
		if err == nil {
			recordCount++
		}
		return err
	})
	if err != nil {
		switch {
		case errors.Is(err, errRepositoryVerificationBudget), errors.Is(writer.err, errRepositoryScratchLimit):
			return nil, snapshotFailure(repositoryVerificationBudgetReason, err)
		case writer.err != nil:
			return nil, snapshotFailure("scratch_unavailable", err)
		default:
			return nil, snapshotFailure("mst_invalid", err)
		}
	}

	keepStage = true
	return &repositoryRecordStage{
		file: stage, size: maxRepositorySnapshotStageBytes - writer.remaining, count: recordCount,
	}, nil
}

type repositoryScratch struct {
	*os.File
	path string
}

func openRepositoryScratch() (*repositoryScratch, error) {
	file, err := os.CreateTemp("", "craftsky-repository-*")
	if err != nil {
		return nil, err
	}
	// Unlink while open where supported. The OS can then reclaim the file even
	// when AppView stops mid-job. Platforms which require a close remove it there.
	path := file.Name()
	if err := os.Remove(path); err == nil {
		path = ""
	}
	return &repositoryScratch{File: file, path: path}, nil
}

func (scratch *repositoryScratch) Close() error {
	err := scratch.File.Close()
	if errors.Is(err, os.ErrClosed) {
		err = nil
	}
	if scratch.path != "" {
		if removeErr := os.Remove(scratch.path); !errors.Is(removeErr, os.ErrNotExist) {
			err = errors.Join(err, removeErr)
		}
	}
	return err
}

var errRepositoryScratchLimit = errors.New("repository scratch space limit reached")

type repositoryScratchWriter struct {
	file      *os.File
	remaining int64
	err       error
}

func (writer *repositoryScratchWriter) Write(data []byte) (int, error) {
	if int64(len(data)) > writer.remaining {
		writer.err = errRepositoryScratchLimit
		return 0, writer.err
	}
	n, err := writer.file.Write(data)
	writer.remaining -= int64(n)
	writer.err = err
	return n, err
}

type stagedRepositoryRecord struct {
	URI    syntax.ATURI
	CID    string
	Record json.RawMessage
}

type repositoryRecordStage struct {
	file  *repositoryScratch
	size  int64
	count int
}

func (stage *repositoryRecordStage) walk(yield func(RepositorySnapshotRecord) error) error {
	info, err := stage.file.Stat()
	if err != nil {
		return fmt.Errorf("read repository stage: %w", err)
	}
	if info.Size() != stage.size {
		return errors.New("repository stage size changed")
	}
	decoder := json.NewDecoder(io.NewSectionReader(stage.file.File, 0, stage.size))
	for range stage.count {
		var record stagedRepositoryRecord
		if err := decoder.Decode(&record); err != nil {
			return fmt.Errorf("read staged repository record: %w", err)
		}
		if err := yield(RepositorySnapshotRecord{URI: record.URI, CID: syntax.CID(record.CID), Record: record.Record}); err != nil {
			return err
		}
	}
	_, err = decoder.Token()
	if errors.Is(err, io.EOF) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("read end of repository stage: %w", err)
	}
	return errors.New("unexpected data after staged repository records")
}
