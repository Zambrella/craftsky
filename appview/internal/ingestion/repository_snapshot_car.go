package ingestion

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"

	"github.com/bluesky-social/indigo/atproto/repo/mst"
	"github.com/ipfs/go-cid"
	"github.com/ipld/go-car"
	carutil "github.com/ipld/go-car/util"
)

const (
	maxRepositoryCARSections   = 512_000
	maxRepositoryCARIndexBytes = 24 << 20 // total retained bytes in index keys
	maxRepositoryTreeVisits    = 512_000
	maxRepositoryTreeDepth     = 32
	maxRepositoryTreeNodeBytes = 256 << 10
	maxRepositoryTreeEntries   = 2_048
)

var errRepositoryVerificationBudget = errors.New("repository verification budget exceeded")

type repositoryBlockLocation struct {
	offset int64
	size   int
}

// A CAR may place blocks in any order. Index offsets into the scratch file
// rather than retaining the bytes or imposing a traversal order on the export.
type repositoryCARIndex struct {
	file   *os.File
	blocks map[cid.Cid]repositoryBlockLocation
}

type repositoryCARReader struct {
	reader io.Reader
	offset int64
}

func (reader *repositoryCARReader) Read(data []byte) (int, error) {
	n, err := reader.reader.Read(data)
	reader.offset += int64(n)
	return n, err
}

func indexRepositoryCAR(ctx context.Context, file *os.File, size int64) (*repositoryCARIndex, cid.Cid, error) {
	source := &repositoryCARReader{reader: io.NewSectionReader(file, 0, size)}
	reader := bufio.NewReader(source)
	header, err := car.ReadHeader(reader)
	if err != nil {
		return nil, cid.Undef, snapshotFailure("car_malformed", err)
	}
	if header.Version != 1 {
		return nil, cid.Undef, snapshotFailure("car_malformed", errors.New("unexpected repository CAR version"))
	}
	if len(header.Roots) != 1 {
		return nil, cid.Undef, snapshotFailure("car_ambiguous_root", fmt.Errorf("repository CAR has %d roots", len(header.Roots)))
	}

	index := &repositoryCARIndex{file: file, blocks: make(map[cid.Cid]repositoryBlockLocation)}
	indexBytes := 0
	for sections := 0; ; sections++ {
		if err := ctx.Err(); err != nil {
			return nil, cid.Undef, snapshotFailure("car_malformed", err)
		}
		// EOF between sections is valid. EOF within a section is a truncation.
		if _, err := reader.Peek(1); err != nil {
			if errors.Is(err, io.EOF) {
				return index, header.Roots[0], nil
			}
			return nil, cid.Undef, snapshotFailure("car_malformed", err)
		}
		if sections == maxRepositoryCARSections {
			return nil, cid.Undef, snapshotFailure(repositoryVerificationBudgetReason, errRepositoryVerificationBudget)
		}
		id, data, err := carutil.ReadNode(reader)
		if err != nil {
			return nil, cid.Undef, snapshotFailure("car_malformed", err)
		}
		verified, err := id.Prefix().Sum(data)
		if err != nil {
			return nil, cid.Undef, snapshotFailure("car_malformed", err)
		}
		if !verified.Equals(id) {
			return nil, cid.Undef, snapshotFailure("car_malformed", errors.New("CAR block CID does not match its contents"))
		}
		if _, duplicate := index.blocks[id]; duplicate {
			continue
		}
		indexBytes += len(id.KeyString())
		if indexBytes > maxRepositoryCARIndexBytes {
			return nil, cid.Undef, snapshotFailure(repositoryVerificationBudgetReason, errRepositoryVerificationBudget)
		}
		index.blocks[id] = repositoryBlockLocation{
			offset: source.offset - int64(reader.Buffered()+len(data)),
			size:   len(data),
		}
	}
}

func (index *repositoryCARIndex) readBlock(id cid.Cid) ([]byte, error) {
	block, exists := index.blocks[id]
	if !exists {
		return nil, errors.New("referenced CAR block is missing")
	}
	data := make([]byte, block.size)
	_, err := index.file.ReadAt(data, block.offset)
	return data, err
}

func (index *repositoryCARIndex) readMSTNode(id cid.Cid) (*mst.NodeData, error) {
	if index.blocks[id].size > maxRepositoryTreeNodeBytes {
		return nil, errRepositoryVerificationBudget
	}
	raw, err := index.readBlock(id)
	if err != nil {
		return nil, err
	}
	node, err := mst.NodeDataFromCBOR(bytes.NewReader(raw))
	if err != nil {
		return nil, err
	}
	if len(node.Entries) > maxRepositoryTreeEntries {
		return nil, errRepositoryVerificationBudget
	}
	// Indigo's canonical encoder also establishes the supported MST CID
	// format. CAR block hashing alone does not establish canonical encoding.
	_, canonical, err := node.Bytes()
	if err != nil {
		return nil, err
	}
	if !canonical.Equals(id) {
		return nil, errors.New("MST node does not match its canonical CID")
	}
	return node, nil
}

func (index *repositoryCARIndex) walkMST(ctx context.Context, root cid.Cid, visit func([]byte, cid.Cid) error) error {
	var lastKey []byte
	visits := 0
	var walk func(cid.Cid, int, bool) error
	walk = func(id cid.Cid, height int, root bool) error {
		visits++
		if visits > maxRepositoryTreeVisits {
			return errRepositoryVerificationBudget
		}
		if err := ctx.Err(); err != nil {
			return err
		}
		if height < 0 && !root {
			return errors.New("MST child below zero height")
		}
		node, err := index.readMSTNode(id)
		if err != nil {
			return err
		}
		if root {
			if len(node.Entries) == 0 {
				if node.Left != nil {
					return errors.New("MST root contains only a child")
				}
				return nil
			}
			height = mst.HeightForKey(node.Entries[0].KeySuffix)
		}
		if height > maxRepositoryTreeDepth {
			return errRepositoryVerificationBudget
		}
		if len(node.Entries) == 0 && node.Left == nil {
			return errors.New("empty non-root MST leaf")
		}
		if node.Left != nil {
			if err := walk(*node.Left, height-1, false); err != nil {
				return err
			}
		}

		var previous []byte
		for _, entry := range node.Entries {
			if err := ctx.Err(); err != nil {
				return err
			}
			visits++
			if visits > maxRepositoryTreeVisits {
				return errRepositoryVerificationBudget
			}
			if entry.PrefixLen < 0 || entry.PrefixLen > int64(len(previous)) {
				return errors.New("invalid MST key prefix length")
			}
			if entry.PrefixLen+int64(len(entry.KeySuffix)) > mst.MAX_KEY_BYTES {
				return errors.New("invalid MST key length")
			}
			key := make([]byte, int(entry.PrefixLen)+len(entry.KeySuffix))
			copy(key, previous[:entry.PrefixLen])
			copy(key[entry.PrefixLen:], entry.KeySuffix)
			if mst.CountPrefixLen(previous, key) != int(entry.PrefixLen) || bytes.Compare(lastKey, key) >= 0 {
				return errors.New("MST keys are not canonically ordered")
			}
			if mst.HeightForKey(key) != height {
				return errors.New("MST key is at the wrong height")
			}
			if err := visit(key, entry.Value); err != nil {
				return err
			}
			previous, lastKey = key, key
			if entry.Right != nil {
				if err := walk(*entry.Right, height-1, false); err != nil {
					return err
				}
			}
		}
		return nil
	}
	return walk(root, 0, true)
}
