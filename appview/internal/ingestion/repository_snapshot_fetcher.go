package ingestion

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/atcrypto"
	"github.com/bluesky-social/indigo/atproto/atdata"
	"github.com/bluesky-social/indigo/atproto/identity"
	atrepo "github.com/bluesky-social/indigo/atproto/repo"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/ipfs/go-cid"
	"github.com/ipld/go-car"

	"social.craftsky/appview/internal/federatedhttp"

	_ "social.craftsky/appview/internal/lexicon/craftsky"
)

const (
	MaxRepositorySnapshotBytes int64         = 64 << 20
	RepositorySnapshotTimeout  time.Duration = 2 * time.Minute
)

type RepositorySnapshotFetcher struct {
	directory identity.Directory
	client    *http.Client
}

type singleRepositoryCollection struct{ collection syntax.NSID }

func (registry singleRepositoryCollection) Collections() []syntax.NSID {
	return []syntax.NSID{registry.collection}
}

func (fetcher *RepositorySnapshotFetcher) FetchCollection(
	ctx context.Context,
	did syntax.DID,
	collection syntax.NSID,
) (VerifiedRepositorySnapshot, error) {
	return fetcher.Fetch(ctx, did, singleRepositoryCollection{collection: collection})
}

func NewRepositorySnapshotFetcher(directory identity.Directory, client *http.Client) (*RepositorySnapshotFetcher, error) {
	if directory == nil || client == nil {
		return nil, errors.New("repository snapshot fetcher dependencies are unavailable")
	}
	return &RepositorySnapshotFetcher{directory: directory, client: client}, nil
}

func (fetcher *RepositorySnapshotFetcher) Fetch(
	ctx context.Context,
	did syntax.DID,
	registry RepositoryCollectionRegistry,
) (VerifiedRepositorySnapshot, error) {
	if fetcher == nil || fetcher.directory == nil || fetcher.client == nil || did == "" || registry == nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("invalid_request", errors.New("repository snapshot request is invalid"))
	}
	ctx, cancel := context.WithTimeout(ctx, RepositorySnapshotTimeout)
	defer cancel()

	before, body, err := fetcher.open(ctx, did)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}
	defer body.Close()
	carBytes, err := io.ReadAll(io.LimitReader(body, MaxRepositorySnapshotBytes+1))
	if err != nil {
		return VerifiedRepositorySnapshot{}, repositoryDownloadFailure("download_incomplete", err)
	}
	if int64(len(carBytes)) > MaxRepositorySnapshotBytes {
		return VerifiedRepositorySnapshot{}, snapshotFailure(repositoryDownloadOversizedReason, errors.New("repository snapshot exceeds size limit"))
	}

	verified, err := verifyRepositoryCAR(ctx, carBytes, did, before, registry.Collections())
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}

	if err := fetcher.checkSource(ctx, did, before); err != nil {
		return VerifiedRepositorySnapshot{}, err
	}
	return verified, nil
}

func (fetcher *RepositorySnapshotFetcher) open(ctx context.Context, did syntax.DID) (repositorySnapshotSource, io.ReadCloser, error) {
	before, err := fetcher.resolveSource(ctx, did)
	if err != nil {
		return repositorySnapshotSource{}, nil, snapshotFailure("source_unavailable", err)
	}
	repositoryURL, err := repositorySnapshotURL(before.pds, did)
	if err != nil {
		return repositorySnapshotSource{}, nil, snapshotFailure("source_invalid", err)
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, repositoryURL, nil)
	if err != nil {
		return repositorySnapshotSource{}, nil, snapshotFailure("request_invalid", err)
	}
	req.Header.Set("Accept", "application/vnd.ipld.car")
	response, err := fetcher.client.Do(req)
	if err != nil {
		return repositorySnapshotSource{}, nil, repositoryDownloadFailure("download_failed", err)
	}
	if response.StatusCode != http.StatusOK {
		_ = response.Body.Close()
		return repositorySnapshotSource{}, nil, snapshotFailure("download_failed", fmt.Errorf("getRepo status %d", response.StatusCode))
	}
	return before, response.Body, nil
}

func repositoryDownloadFailure(code string, err error) error {
	if errors.Is(err, federatedhttp.ErrResponseTooLarge) {
		code = repositoryDownloadOversizedReason
	}
	return snapshotFailure(code, err)
}

func (fetcher *RepositorySnapshotFetcher) checkSource(ctx context.Context, did syntax.DID, before repositorySnapshotSource) error {
	after, err := fetcher.resolveSource(ctx, did)
	if err != nil {
		return snapshotFailure("source_unavailable", err)
	}
	if before.pds != after.pds || before.key != after.key {
		return snapshotFailure("source_changed", errors.New("repository authority changed during fetch"))
	}
	return nil
}

type repositorySnapshotSource struct {
	pds string
	key identity.VerificationMethod
}

func (fetcher *RepositorySnapshotFetcher) resolveSource(ctx context.Context, did syntax.DID) (repositorySnapshotSource, error) {
	resolved, err := fetcher.directory.LookupDID(ctx, did)
	if err != nil {
		return repositorySnapshotSource{}, err
	}
	if resolved == nil || resolved.DID != did {
		return repositorySnapshotSource{}, errors.New("resolved repository identity is invalid")
	}
	pds, err := canonicalRepositoryOrigin(resolved.PDSEndpoint())
	if err != nil {
		return repositorySnapshotSource{}, err
	}
	key, ok := resolved.Keys["atproto"]
	if !ok {
		return repositorySnapshotSource{}, identity.ErrKeyNotDeclared
	}
	if _, err := resolved.PublicKey(); err != nil {
		return repositorySnapshotSource{}, err
	}
	return repositorySnapshotSource{pds: pds, key: key}, nil
}

func canonicalRepositoryOrigin(raw string) (string, error) {
	parsed, err := url.Parse(raw)
	if err != nil || parsed.Scheme == "" || parsed.Host == "" || parsed.User != nil || parsed.RawQuery != "" || parsed.Fragment != "" || (parsed.Path != "" && parsed.Path != "/") {
		return "", errors.New("repository PDS endpoint is not an origin")
	}
	parsed.Scheme = strings.ToLower(parsed.Scheme)
	parsed.Host = strings.ToLower(parsed.Host)
	parsed.Path, parsed.RawPath, parsed.RawQuery, parsed.Fragment = "", "", "", ""
	return parsed.String(), nil
}

func repositorySnapshotURL(origin string, did syntax.DID) (string, error) {
	parsed, err := url.Parse(origin)
	if err != nil {
		return "", err
	}
	parsed.Path = "/xrpc/com.atproto.sync.getRepo"
	query := parsed.Query()
	query.Set("did", did.String())
	parsed.RawQuery = query.Encode()
	return parsed.String(), nil
}

func verifyRepositoryCAR(
	ctx context.Context,
	carBytes []byte,
	did syntax.DID,
	source repositorySnapshotSource,
	collections []syntax.NSID,
) (VerifiedRepositorySnapshot, error) {
	reader, err := car.NewCarReader(bytes.NewReader(carBytes))
	if err != nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("car_malformed", err)
	}
	if len(reader.Header.Roots) != 1 {
		return VerifiedRepositorySnapshot{}, snapshotFailure("car_ambiguous_root", fmt.Errorf("repository CAR has %d roots", len(reader.Header.Roots)))
	}
	root := reader.Header.Roots[0]
	for {
		if _, err := reader.Next(); err != nil {
			if errors.Is(err, io.EOF) {
				break
			}
			return VerifiedRepositorySnapshot{}, snapshotFailure("car_malformed", err)
		}
	}
	commit, repository, err := atrepo.LoadRepoFromCAR(ctx, bytes.NewReader(carBytes))
	if err != nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("repository_invalid", err)
	}

	revision, err := verifyRepositoryCommit(commit, did, source)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}
	if err := repository.MST.Verify(); err != nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("mst_invalid", err)
	}
	dataRoot, err := repository.MST.RootCID()
	if err != nil || dataRoot == nil || !dataRoot.Equals(commit.Data) {
		return VerifiedRepositorySnapshot{}, snapshotFailure("commit_wrong_root", errors.New("repository MST root does not match commit"))
	}

	registered, err := resolveRepositoryCollections(collections)
	if err != nil {
		return VerifiedRepositorySnapshot{}, err
	}

	records := make([]RepositorySnapshotRecord, 0)
	err = repository.MST.Walk(func(key []byte, recordCID cid.Cid) error {
		collection, rkey, err := syntax.ParseRepoPath(string(key))
		if err != nil {
			return err
		}
		block, err := repository.RecordStore.Get(ctx, recordCID)
		if err != nil {
			return err
		}
		if _, wanted := registered[collection]; !wanted {
			return nil
		}
		decoded, err := atdata.UnmarshalCBOR(block.RawData())
		if err != nil {
			return err
		}
		encoded, err := json.Marshal(decoded)
		if err != nil {
			return err
		}
		records = append(records, RepositorySnapshotRecord{
			URI: syntax.ATURI("at://" + did.String() + "/" + collection.String() + "/" + rkey.String()),
			CID: syntax.CID(recordCID.String()), Record: encoded,
		})
		return nil
	})
	if err != nil {
		return VerifiedRepositorySnapshot{}, snapshotFailure("mst_invalid", err)
	}
	snapshot := newVerifiedRepositorySnapshot(did, revision, syntax.CID(root.String()), records)
	snapshot.verified.collections = registered
	return snapshot, nil
}

func verifyRepositoryCommit(commit *atrepo.Commit, did syntax.DID, source repositorySnapshotSource) (syntax.TID, error) {
	if commit.DID != did.String() {
		return "", snapshotFailure("commit_wrong_did", errors.New("repository commit DID does not match request"))
	}
	revision, err := syntax.ParseTID(commit.Rev)
	if err != nil {
		return "", snapshotFailure("commit_invalid", err)
	}
	publicKey, err := identityKey(source.key)
	if err != nil {
		return "", snapshotFailure("signing_key_invalid", err)
	}
	if err := commit.VerifySignature(publicKey); err != nil {
		return "", snapshotFailure("signature_invalid", err)
	}
	return revision, nil
}

func resolveRepositoryCollections(collections []syntax.NSID) (map[syntax.NSID]struct{}, error) {
	registered := make(map[syntax.NSID]struct{}, len(collections))
	for _, collection := range collections {
		if _, err := syntax.ParseNSID(collection.String()); err != nil {
			return nil, snapshotFailure("registry_invalid", err)
		}
		registered[collection] = struct{}{}
	}
	return registered, nil
}

func identityKey(method identity.VerificationMethod) (atcrypto.PublicKey, error) {
	ident := identity.Identity{Keys: map[string]identity.VerificationMethod{"atproto": method}}
	return ident.PublicKey()
}

type RepositorySnapshotError struct {
	code string
	err  error
}

func snapshotFailure(code string, err error) error {
	return &RepositorySnapshotError{code: code, err: err}
}

func (err *RepositorySnapshotError) Error() string {
	return "repository snapshot verification: " + err.code
}
func (err *RepositorySnapshotError) Unwrap() error      { return err.err }
func (err *RepositorySnapshotError) ReasonCode() string { return err.code }
