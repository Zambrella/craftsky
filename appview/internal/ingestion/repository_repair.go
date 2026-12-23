package ingestion

import (
	"context"
	"crypto/sha256"
	"encoding/binary"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/sourcevalidation"
	"social.craftsky/appview/internal/tap"
)

const RepositoryRepairBatchSize = 100

type RepositoryCollectionRegistry interface {
	Collections() []syntax.NSID
}

type RepositoryRepairAction string

const (
	RepositoryRepairCreate RepositoryRepairAction = "create"
	RepositoryRepairUpdate RepositoryRepairAction = "update"
	RepositoryRepairDelete RepositoryRepairAction = "delete"
	RepositoryRepairNoop   RepositoryRepairAction = "no-op"
)

// RepositoryRepairDescription describes one deterministic comparison result.
type RepositoryRepairDescription struct {
	Collection syntax.NSID
	URI        syntax.ATURI
	Action     RepositoryRepairAction
	CID        syntax.CID
	Record     []byte
}

type RepositoryRepairIngestor interface {
	IngestSnapshotRecord(context.Context, tap.Event) (tap.Outcome, error)
	IngestRecord(context.Context, tap.Event) (tap.Outcome, error)
	ReconcileSource(context.Context, ReconciledSource) (tap.Outcome, error)
}

type RepositoryRepairConfig struct {
	Store     *Store
	Ingestor  RepositoryRepairIngestor
	Projector Projector
}

type RepositoryRepair struct {
	store     *Store
	ingestor  RepositoryRepairIngestor
	projector Projector
}

func NewRepositoryRepair(config RepositoryRepairConfig) (*RepositoryRepair, error) {
	if config.Store == nil || config.Ingestor == nil || config.Projector == nil {
		return nil, errors.New("repository repair requires store, ingestor, and projector")
	}
	return &RepositoryRepair{store: config.Store, ingestor: config.Ingestor, projector: config.Projector}, nil
}

// Apply compares one fully verified repository and runs every winning source
// change through the normal durable ingestion and transactional projector path.
func (repair *RepositoryRepair) Apply(
	ctx context.Context,
	snapshot VerifiedRepositorySnapshot,
	registry RepositoryCollectionRegistry,
) (string, error) {
	verified := snapshot.verified
	collections, err := verifiedRepairCollections(verified, registry)
	if err != nil {
		return "", err
	}
	ownerGeneration, err := repair.store.repositoryRepairOwnerGeneration(ctx, verified.did)
	if err != nil {
		return "", err
	}

	sources := repositoryRepairSources{store: repair.store, did: verified.did, collections: collections}
	current, err := sources.next(ctx)
	if err != nil {
		return "", err
	}
	// Both streams use bytewise URI order. An indexed source precedes a
	// snapshot record only when the complete snapshot has proved it absent.
	if err := verified.walkRecords(func(record RepositorySnapshotRecord) error {
		if err := ctx.Err(); err != nil {
			return err
		}
		if !slices.Contains(collections, record.URI.Collection()) {
			return nil
		}
		for current != nil && current.URI < record.URI {
			if err := repair.applySource(ctx, verified, ownerGeneration, nil, current); err != nil {
				return err
			}
			current, err = sources.next(ctx)
			if err != nil {
				return err
			}
		}
		if current == nil || current.URI != record.URI {
			return repair.applySource(ctx, verified, ownerGeneration, &record, nil)
		}
		if err := repair.applySource(ctx, verified, ownerGeneration, &record, current); err != nil {
			return err
		}
		current, err = sources.next(ctx)
		return err
	}); err != nil {
		return "", err
	}
	for current != nil {
		if err := repair.applySource(ctx, verified, ownerGeneration, nil, current); err != nil {
			return "", err
		}
		current, err = sources.next(ctx)
		if err != nil {
			return "", err
		}
	}

	if repair.store.trackWrites {
		if err := repair.settleHeldGroup(ctx, verified, collections, ownerGeneration); err != nil {
			return "", err
		}
	}
	// Re-read after durable application so a retry also resumes projection jobs
	// created by a prior attempt that stopped between ingestion and projection.
	sources = repositoryRepairSources{store: repair.store, did: verified.did, collections: collections}
	for {
		current, err := sources.next(ctx)
		if err != nil {
			return "", err
		}
		if current == nil {
			if repair.store.trackWrites {
				_, err := repair.store.pool.Exec(ctx, `UPDATE pds_command_steps s SET verified_at=$1,observed_revision=$4,verification_basis='verified_snapshot'
 FROM pds_commands c WHERE c.id=s.command_id AND COALESCE(s.activation_generation,c.owner_generation)=$2 AND s.repo_did=$3
 AND s.accepted_revision COLLATE "C" <= $4 AND s.collection=ANY($5::text[]) AND s.observed_live_at IS NULL AND s.verified_at IS NULL AND s.applied_at IS NOT NULL`, repair.store.now().UTC(), ownerGeneration, verified.did, verified.revision, collections)
				if err != nil {
					return "", err
				}
			}
			return verified.revision.String(), nil
		}
		if current.Revision > verified.revision {
			continue
		}
		claim, ok, err := repair.store.claimProjectionSource(ctx, current.URI, verified.revision)
		if err != nil {
			return "", err
		}
		if ok {
			if err := repair.store.Project(ctx, claim, repair.projector); err != nil {
				return "", fmt.Errorf("project repository repair source %s: %w", current.URI, err)
			}
		}
	}
}

func (repair *RepositoryRepair) applySource(
	ctx context.Context,
	snapshot *verifiedRepositorySnapshot,
	ownerGeneration int64,
	record *RepositorySnapshotRecord,
	source *SourceRecord,
) error {
	if source != nil && (source.Revision > snapshot.revision || (record == nil && source.Action == "delete")) {
		return nil
	}
	description := describeRepositoryRepairSource(record, source)
	if source != nil {
		generationCurrent := isIndependentBusinessCollection(source.Collection) ||
			(source.ProjectionGeneration != nil && *source.ProjectionGeneration == ownerGeneration)
		if description.Action == RepositoryRepairNoop && source.OrderingStatus == "authoritative" && generationCurrent &&
			source.StructuralValidationStatus != sourcevalidation.Pending &&
			source.SemanticValidationStatus != sourcevalidation.Pending {
			return nil
		}
		outcome, err := repair.ingestor.ReconcileSource(ctx, ReconciledSource{
			URI: description.URI, DID: snapshot.did,
			ExpectedEventID: source.SourceEventID, ExpectedFingerprint: source.SourceFingerprint,
			Revision: snapshot.revision, CID: description.CID,
			Record: description.Record, Present: description.Action != RepositoryRepairDelete,
		})
		if err == nil && outcome.Kind != tap.OutcomeApplied {
			return fmt.Errorf("repository repair source %s returned %s/%s", description.URI, outcome.Kind, outcome.Reason)
		}
		return err
	}

	event := tap.Event{

		URI: description.URI, DID: snapshot.did,
		Collection: description.Collection, Rkey: description.URI.RecordKey(),
		Rev: snapshot.revision, CID: description.CID,
		Action: "create", Record: append([]byte(nil), description.Record...),
	}
	ingest := repair.ingestor.IngestSnapshotRecord
	if !repair.store.trackWrites {
		// Legacy schemas have no independent source token.
		event.ID = deterministicRepairEventID(snapshot, description)
		ingest = repair.ingestor.IngestRecord
	}
	outcome, err := ingest(ctx, event)
	if err == nil && outcome.Kind != tap.OutcomeApplied {
		return fmt.Errorf("repository repair source %s returned %s/%s", description.URI, outcome.Kind, outcome.Reason)
	}
	return err
}

func (store *Store) repositoryRepairOwnerGeneration(ctx context.Context, did syntax.DID) (int64, error) {
	var generation int64
	if err := store.pool.QueryRow(ctx, `
		SELECT generation FROM owner_lifecycles WHERE owner_did=$1
	`, did).Scan(&generation); err != nil {
		return 0, fmt.Errorf("read repository repair owner generation: %w", err)
	}
	return generation, nil
}

func deterministicRepairEventID(snapshot *verifiedRepositorySnapshot, description RepositoryRepairDescription) uint64 {
	digest := sha256.Sum256([]byte(snapshot.did.String() + "\x00" + snapshot.root.String() + "\x00" +
		snapshot.revision.String() + "\x00" + string(description.Action) + "\x00" +
		description.URI.String() + "\x00" + description.CID.String()))
	return (binary.BigEndian.Uint64(digest[:8]) & ((1 << 63) - 2)) + 1
}

// repositoryRepairSources reads one page of comparison metadata at a time.
// Record bodies are supplied by the verified snapshot or loaded by Project.
type repositoryRepairSources struct {
	store       *Store
	did         syntax.DID
	collections []syntax.NSID
	page        []SourceRecord
	after       syntax.ATURI
	exhausted   bool
}

func (sources *repositoryRepairSources) next(ctx context.Context) (*SourceRecord, error) {
	if len(sources.page) == 0 && !sources.exhausted {
		page, err := sources.readPage(ctx)
		if err != nil {
			return nil, err
		}
		sources.page = page
		sources.exhausted = len(page) < RepositoryRepairBatchSize
	}
	if len(sources.page) == 0 {
		return nil, nil
	}
	source := &sources.page[0]
	sources.page = sources.page[1:]
	sources.after = source.URI
	return source, nil
}

func (sources *repositoryRepairSources) readPage(ctx context.Context) ([]SourceRecord, error) {
	rows, err := sources.store.pool.Query(ctx, `
		SELECT uri,collection,source_event_id,source_fingerprint,revision,cid,action,
		       ordering_status,projection_generation,structural_validation_status,semantic_validation_status
		FROM index_source_records
		WHERE did=$1 AND collection=ANY($2) AND uri COLLATE "C">$3
		ORDER BY uri COLLATE "C" LIMIT $4
	`, sources.did, sources.collections, sources.after, RepositoryRepairBatchSize)
	if err != nil {
		return nil, fmt.Errorf("list repository repair sources: %w", err)
	}
	defer rows.Close()
	page := make([]SourceRecord, 0, RepositoryRepairBatchSize)
	for rows.Next() {
		var source SourceRecord
		var fingerprint []byte
		var cid *string
		if err := rows.Scan(&source.URI, &source.Collection, &source.SourceEventID, &fingerprint,
			&source.Revision, &cid, &source.Action, &source.OrderingStatus, &source.ProjectionGeneration,
			&source.StructuralValidationStatus, &source.SemanticValidationStatus); err != nil {
			return nil, fmt.Errorf("scan repository repair source: %w", err)
		}
		if source.SourceEventID == 0 || len(fingerprint) != len(source.SourceFingerprint) {
			return nil, errors.New("invalid persisted repository repair source")
		}
		copy(source.SourceFingerprint[:], fingerprint)
		if cid != nil {
			source.CID = syntax.CID(*cid)
		}
		page = append(page, source)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate repository repair sources: %w", err)
	}
	return page, nil
}

func (store *Store) claimProjectionSource(ctx context.Context, uri syntax.ATURI, revision syntax.TID) (ProjectionClaim, bool, error) {
	now := store.now().UTC().Truncate(time.Microsecond)
	claim := ProjectionClaim{ProjectionJob: ProjectionJob{LeaseOwner: "repository-repair", LeaseToken: uuid.New(), LeaseExpiresAt: now.Add(time.Minute)}}
	err := store.pool.QueryRow(ctx, `
		UPDATE index_projection_jobs AS job
		SET state='processing',attempts=job.attempts+1,dependency_kind=NULL,dependency_key=NULL,
		    lease_owner=$2,lease_token=$3,lease_expires_at=$4,updated_at=$1
		FROM index_source_records AS source
		WHERE job.source_uri=$5 AND source.uri=job.source_uri
		  AND source.source_event_id=job.source_event_id
		  AND source.revision COLLATE "C" <= $6
		  AND job.projection_kind=replace(source.collection,'.','_')
		  `+store.compoundProjectionGuard("job.source_uri", "NULL")+`
		  AND (job.state IN ('pending','blocked')
		       OR (job.state='processing' AND job.lease_expires_at<=$1))
		RETURNING job.id,job.source_uri,job.projection_kind,job.source_event_id,
		          job.state,job.attempts,job.lease_owner,job.lease_token,job.lease_expires_at
	`, now, claim.LeaseOwner, claim.LeaseToken, claim.LeaseExpiresAt, uri, revision).Scan(
		&claim.ID, &claim.SourceURI, &claim.ProjectionKind, &claim.SourceEventID,
		&claim.State, &claim.Attempts, &claim.LeaseOwner, &claim.LeaseToken, &claim.LeaseExpiresAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		var state string
		var currentRevision syntax.TID
		if readErr := store.pool.QueryRow(ctx, `
			SELECT job.state,source.revision
			FROM index_projection_jobs AS job
			JOIN index_source_records AS source ON source.uri=job.source_uri
			WHERE job.source_uri=$1 AND job.projection_kind=replace(source.collection,'.','_')
		`, uri).Scan(&state, &currentRevision); readErr != nil {
			return ProjectionClaim{}, false, fmt.Errorf("read repository repair projection %s: %w", uri, readErr)
		}
		if currentRevision > revision || state == "complete" || state == "permanent_denied" {
			return ProjectionClaim{}, false, nil
		}
		return ProjectionClaim{}, false, fmt.Errorf("repository repair projection %s is not settled", uri)
	}
	if err != nil {
		return ProjectionClaim{}, false, fmt.Errorf("claim repository repair projection %s: %w", uri, err)
	}
	return claim, true, nil
}

// DescribeRepositoryRepair compares a verified snapshot without mutating projection state.
func DescribeRepositoryRepair(
	snapshot VerifiedRepositorySnapshot,
	indexed []SourceRecord,
	registry RepositoryCollectionRegistry,
) ([]RepositoryRepairDescription, error) {
	collections, err := verifiedRepairCollections(snapshot.verified, registry)
	if err != nil {
		return nil, err
	}
	registered := make(map[syntax.NSID]struct{}, len(collections))
	for _, collection := range collections {
		registered[collection] = struct{}{}
	}

	authoritative := make(map[syntax.ATURI]RepositorySnapshotRecord)
	if err := snapshot.verified.walkRecords(func(record RepositorySnapshotRecord) error {
		uri, err := syntax.ParseATURI(record.URI.String())
		if err == nil && uri.Authority().DID() == snapshot.verified.did {
			if _, ok := registered[uri.Collection()]; ok {
				authoritative[uri] = record
			}
		}
		return nil
	}); err != nil {
		return nil, err
	}

	current := make(map[syntax.ATURI]SourceRecord)
	for _, source := range indexed {
		if source.DID != snapshot.verified.did || source.Action == "delete" {
			continue
		}
		if _, ok := registered[source.Collection]; !ok {
			continue
		}
		current[source.URI] = source
	}

	uris := make([]syntax.ATURI, 0, len(authoritative)+len(current))
	for uri := range authoritative {
		uris = append(uris, uri)
	}
	for uri := range current {
		if _, exists := authoritative[uri]; !exists {
			uris = append(uris, uri)
		}
	}
	slices.Sort(uris)

	descriptions := make([]RepositoryRepairDescription, 0, len(uris))
	for _, uri := range uris {
		record := authoritative[uri]
		source := current[uri]
		var currentSource *SourceRecord
		if source.URI != "" {
			currentSource = &source
		}
		var snapshotRecord *RepositorySnapshotRecord
		if record.URI != "" {
			snapshotRecord = &record
		}
		description := describeRepositoryRepairSource(snapshotRecord, currentSource)
		description.Record = slices.Clone(description.Record)
		descriptions = append(descriptions, description)
	}
	return descriptions, nil
}

func verifiedRepairCollections(snapshot *verifiedRepositorySnapshot, registry RepositoryCollectionRegistry) ([]syntax.NSID, error) {
	if snapshot == nil {
		return nil, ErrRepositorySnapshotUnverified
	}
	if registry == nil {
		return nil, errors.New("repository collection registry is required")
	}
	collections := registry.Collections()
	for _, collection := range collections {
		if _, verified := snapshot.collections[collection]; snapshot.collections != nil && !verified {
			return nil, fmt.Errorf("%w: collection was not included in the snapshot", ErrRepositorySnapshotUnverified)
		}
	}
	return collections, nil
}

func describeRepositoryRepairSource(record *RepositorySnapshotRecord, source *SourceRecord) RepositoryRepairDescription {
	if record == nil {
		return RepositoryRepairDescription{Collection: source.Collection, URI: source.URI, Action: RepositoryRepairDelete}
	}
	description := RepositoryRepairDescription{Collection: record.URI.Collection(), URI: record.URI, CID: record.CID, Record: record.Record}
	switch {
	case source == nil || source.Action == "delete":
		description.Action = RepositoryRepairCreate
	case source.CID != record.CID:
		description.Action = RepositoryRepairUpdate
	default:
		description.Action = RepositoryRepairNoop
	}
	return description
}
