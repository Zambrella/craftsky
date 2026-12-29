// Package ingestion persists Tap source state before asynchronous projection.
package ingestion

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/guestvisibility"
	"social.craftsky/appview/internal/guestvisibilitydb"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/postfence"
	"social.craftsky/appview/internal/postpublication"
	"social.craftsky/appview/internal/recordjson"
	"social.craftsky/appview/internal/sourcevalidation"
	"social.craftsky/appview/internal/tap"
)

var (
	ErrProjectionLeaseLost = errors.New("tap projection lease lost")
)

const maxDurableRecordBytes = 1 << 20

type Store struct {
	pool           *pgxpool.Pool
	now            func() time.Time
	lifecycleAware bool
	trackWrites    bool
	writeObserver  *observability.Observer
}

func NewStore(pool *pgxpool.Pool, now func() time.Time) (*Store, error) {
	if pool == nil {
		return nil, errors.New("ingestion store requires a database pool")
	}
	if now == nil {
		now = time.Now
	}
	return &Store{pool: pool, now: now}, nil
}

type SourceRecord struct {
	Historical bool // Origin-aware projection of backfill or snapshot data.
	// ProjectionKind is populated only while executing a claimed projection job.
	ProjectionKind             string
	URI                        syntax.ATURI
	DID                        syntax.DID
	Collection                 syntax.NSID
	Rkey                       syntax.RecordKey
	SourceEventID              uint64
	SourceFingerprint          [32]byte
	Revision                   syntax.TID
	CID                        syntax.CID
	Action                     string
	Record                     json.RawMessage
	RecordBytes                int
	Live                       bool
	OrderingStatus             string
	ProjectionDisposition      string
	ProjectionGeneration       *int64
	ProjectionVersion          int
	ValidationVersion          int
	StructuralValidationStatus sourcevalidation.Status
	SemanticValidationStatus   sourcevalidation.Status
	ValidationReason           string
	ObservedAt                 time.Time
	UpdatedAt                  time.Time
}

type ProjectionJob struct {
	ID             int64
	SourceURI      syntax.ATURI
	ProjectionKind string
	SourceEventID  uint64
	State          string
	Dependency     tap.Dependency
	Attempts       int
	LeaseOwner     string
	LeaseToken     uuid.UUID
	LeaseExpiresAt time.Time
}

type ProjectionClaimRequest struct {
	Worker        string
	LeaseToken    uuid.UUID
	LeaseDuration time.Duration
	Limit         int
}

type ProjectionClaim struct {
	ProjectionJob
}

type Projector func(context.Context, pgx.Tx, SourceRecord) (tap.Outcome, error)

type sourceVersionDecision uint8

const (
	sourceVersionNewer sourceVersionDecision = iota
	sourceVersionStale
	sourceVersionDuplicate
	sourceVersionConflict
)

type sourceVersion struct {
	revision syntax.TID
	cid      *string
	action   string
	record   []byte
}

func selectSourceVersion(current *sourceVersion, incoming sourceVersion) sourceVersionDecision {
	if current == nil || current.revision < incoming.revision {
		return sourceVersionNewer
	}
	if current.revision > incoming.revision {
		return sourceVersionStale
	}
	if current.action == incoming.action && nullableStringsEqual(current.cid, incoming.cid) &&
		sameRecord(current.record, incoming.record) {
		return sourceVersionDuplicate
	}
	return sourceVersionConflict
}

func sameRecord(a, b []byte) bool {
	if bytes.Equal(a, b) {
		return true
	}
	var left, right any
	return recordjson.Unmarshal(a, &left) == nil && recordjson.Unmarshal(b, &right) == nil && reflect.DeepEqual(left, right)
}

func nullableStringsEqual(left, right *string) bool {
	if left == nil || right == nil {
		return left == nil && right == nil
	}
	return *left == *right
}

func (store *Store) IngestRecord(ctx context.Context, event tap.Event) (tap.Outcome, error) {
	if err := validateRecordEvent(event); err != nil {
		return tap.Retryable(tap.ReasonMalformedRecord), err
	}
	fingerprint, err := recordFingerprint(event)
	if err != nil {
		return tap.Retryable(tap.ReasonMalformedRecord), err
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	var outcome tap.Outcome
	err = pgx.BeginFunc(ctx, store.pool, func(tx pgx.Tx) error {
		var ingestErr error
		outcome, ingestErr = store.ingestRecordTx(ctx, tx, event, fingerprint, now, nil)
		return ingestErr
	})
	if err != nil {
		return tap.Retryable(tap.ReasonStorageUnavailable), err
	}
	return outcome, nil
}

type sourceAuthority struct {
	Lifecycle ownerlifecycle.Lifecycle
}

func (store *Store) ingestRecordTx(
	ctx context.Context,
	tx pgx.Tx,
	event tap.Event,
	fingerprint [32]byte,
	now time.Time,
	authority *sourceAuthority,
) (tap.Outcome, error) {
	sourceFingerprint, err := repositorySourceFingerprint(event)
	if err != nil {
		return tap.Outcome{}, err
	}
	if event.Collection == "social.craftsky.feed.post" && (event.Action == "delete" || (store.trackWrites && event.Live && event.Action == "create")) {
		if err := postfence.LockTx(ctx, tx, event.URI); err != nil {
			return tap.Outcome{}, err
		}
	}
	decision, err := lockSourceVersionTx(ctx, tx, event)
	if err != nil {
		return tap.Outcome{}, err
	}
	switch decision {
	case sourceVersionStale:
		outcome := tap.Applied()
		return outcome, insertReceipt(ctx, tx, fingerprint, event.ID, "record", outcome, event.URI, tap.ReasonStaleSource, now)
	case sourceVersionDuplicate:
		if store.trackWrites && event.Live && event.Action == "create" {
			if err := promoteLiveCreate(ctx, tx, event, sourceFingerprint, now); err != nil {
				return tap.Outcome{}, err
			}
		}
		if err := store.initializeDuplicateGuestVisibility(ctx, tx, event, authority); err != nil {
			return tap.Outcome{}, err
		}
		outcome, err := readCurrentJobOutcome(ctx, tx, event.URI)
		if err != nil {
			return tap.Outcome{}, err
		}
		return outcome, insertReceipt(ctx, tx, fingerprint, event.ID, "record", outcome, event.URI, outcome.Reason, now)
	case sourceVersionConflict:
		return markSourceConflictTx(ctx, tx, event, fingerprint, now)
	}

	outcome, err := store.initialProjectionOutcome(ctx, tx, event)
	if err != nil {
		return tap.Outcome{}, err
	}
	disposition := "eligible"
	orderingStatus := "authoritative"
	var projectionGeneration any
	independentBusiness := isIndependentBusinessCollection(event.Collection)
	if authority != nil {
		if !independentBusiness {
			projectionGeneration = authority.Lifecycle.Generation
		}
		switch authority.Lifecycle.State {
		case "terminal":
			disposition = "denied_terminal"
			outcome = tap.PermanentInvalid(tap.ReasonOwnerTerminal)
		case "departed":
			if event.Action != "delete" && !independentBusiness {
				disposition = "blocked_departed"
				outcome = tap.Blocked(tap.ReasonOwnerDeparted, tap.Dependency{Kind: "member_did", Key: event.DID.String()})
			}
		case "deletion_pending", "deleting":
			if event.Action != "delete" {
				disposition = "blocked_departed"
				outcome = tap.Blocked(tap.ReasonOwnerDeparted, tap.Dependency{Kind: "member_did", Key: event.DID.String()})
			}
		}
	}
	if outcome.Kind == tap.OutcomeBlocked && disposition == "eligible" {
		disposition = "pending"
	}
	state := "pending"
	var dependencyKind, dependencyKey any
	if outcome.Kind == tap.OutcomeBlocked {
		state = "blocked"
		dependencyKind = outcome.Dependency.Kind
		dependencyKey = outcome.Dependency.Key
	} else if outcome.Kind == tap.OutcomePermanentInvalid {
		state = "permanent_denied"
	}
	var completedAt any
	if state == "permanent_denied" {
		completedAt = now
	}
	if err := store.installSourceProjectionTx(
		ctx, tx, event, sourceFingerprint, orderingStatus, disposition,
		projectionGeneration, nil, state, dependencyKind,
		dependencyKey, completedAt, outcome.Reason, now,
	); err != nil {
		return tap.Outcome{}, err
	}
	if orderingStatus == "uncertain" {
		if err := enqueueRepositoryJob(ctx, tx, event.DID, string(RepositoryJobPDSReconcile), now); err != nil {
			return tap.Outcome{}, err
		}
	}
	return outcome, insertReceipt(ctx, tx, fingerprint, event.ID, "record", outcome, event.URI, outcome.Reason, now)
}

// An actual normal duplicate delivery is authoritative evidence for just its
// subject. It does not request replay, inspect other owners, or reopen completed
// projection jobs. Lifecycle/source locks are already held by the ingestor.
func (store *Store) initializeDuplicateGuestVisibility(ctx context.Context, tx pgx.Tx, event tap.Event, authority *sourceAuthority) error {
	if authority == nil || authority.Lifecycle.State != ownerlifecycle.StateActive || event.Collection != "app.bsky.actor.profile" || event.Rkey != "self" {
		return nil
	}
	validation := sourcevalidation.Validate(event)
	if validation.StructuralStatus != sourcevalidation.Valid || validation.SemanticStatus != sourcevalidation.Valid {
		return nil
	}
	source, err := sourceTx(ctx, tx, event.URI)
	if err != nil {
		return err
	}
	if source.OrderingStatus != "authoritative" || source.ProjectionDisposition != "eligible" || source.ProjectionGeneration == nil || *source.ProjectionGeneration != authority.Lifecycle.Generation {
		return nil
	}
	unknown, err := guestvisibilitydb.New(tx).GuestVisibilityNeedsInitialization(ctx, event.DID.String())
	if err != nil || !unknown {
		return err
	}
	preference := guestvisibility.Unknown
	if event.Action != "delete" {
		preference = guestvisibility.ParsePreference(event.Record)
	}
	_, err = guestvisibility.ApplyTx(ctx, tx, event.DID, preference, guestvisibility.Evidence{Revision: event.Rev, CID: event.CID, Kind: guestvisibility.Source})
	return err
}

func lockSourceVersionTx(ctx context.Context, tx pgx.Tx, event tap.Event) (sourceVersionDecision, error) {
	// FOR UPDATE cannot lock a first insertion. Serialize that gap across
	// the stream and the request path as well.
	if _, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 413))", event.URI.String()); err != nil {
		return 0, err
	}
	var current sourceVersion
	var live bool
	err := tx.QueryRow(ctx, `
		SELECT revision,cid,action,record,live
		FROM index_source_records
		WHERE uri=$1
		FOR UPDATE
	`, event.URI).Scan(&current.revision, &current.cid, &current.action, &current.record, &live)
	if errors.Is(err, pgx.ErrNoRows) {
		return selectSourceVersion(nil, sourceVersion{revision: event.Rev}), nil
	}
	if err != nil {
		return 0, fmt.Errorf("read current Tap source: %w", err)
	}
	// A snapshot proves presence, but cannot distinguish create from update.
	// Preserve strict action matching for two live events and for receipt evidence.
	if (!live || !event.Live) && current.action != "delete" && event.Action != "delete" {
		current.action = event.Action
	}
	var incomingCID *string
	if event.CID != "" {
		cid := string(event.CID)
		incomingCID = &cid
	}
	return selectSourceVersion(&current, sourceVersion{
		revision: event.Rev,
		cid:      incomingCID,
		action:   event.Action,
		record:   event.Record,
	}), nil
}

func (store *Store) installSourceProjectionTx(
	ctx context.Context,
	tx pgx.Tx,
	event tap.Event,
	sourceFingerprint [32]byte,
	orderingStatus string,
	disposition string,
	projectionGeneration any,
	effectOperationID any,
	state string,
	dependencyKind any,
	dependencyKey any,
	completedAt any,
	reason tap.ReasonCode,
	now time.Time,
) error {
	var deliveryID any
	if event.ID != 0 {
		deliveryID = event.ID
	}
	if store.trackWrites {
		if err := tx.QueryRow(ctx, "SELECT nextval('pds_source_token')").Scan(&event.ID); err != nil {
			return err
		}
	}
	validation := sourcevalidation.Validate(event)
	publication, err := preparePostPublicationTx(ctx, tx, event, validation, orderingStatus, disposition)
	if err != nil {
		return err
	}
	var editMentions []syntax.DID
	if event.Collection == "social.craftsky.feed.post" && event.Action == "update" && event.Live &&
		orderingStatus == "authoritative" && disposition == "eligible" &&
		validation.StructuralStatus == sourcevalidation.Valid && validation.SemanticStatus == sourcevalidation.Valid {
		editMentions, err = postpublication.AddedMentions(ctx, tx, event.URI, event.Record)
		if err != nil {
			return fmt.Errorf("compare post edit mentions: %w", err)
		}
	}
	var record, cid any
	recordBytes := 0
	if event.Action != "delete" {
		record = event.Record
		cid = event.CID
		recordBytes = len(event.Record)
	} else if event.CID != "" {
		cid = event.CID
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO index_source_records(
			uri,did,collection,rkey,source_event_id,source_fingerprint,
			revision,cid,action,record,record_bytes,live,ordering_status,
			projection_disposition,projection_generation,effect_operation_id,
			validation_version,structural_validation_status,semantic_validation_status,
			validation_reason,observed_at,updated_at
		) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21,$21)
		ON CONFLICT(uri) DO UPDATE SET
			did=EXCLUDED.did,collection=EXCLUDED.collection,rkey=EXCLUDED.rkey,
			source_event_id=EXCLUDED.source_event_id,
			source_fingerprint=EXCLUDED.source_fingerprint,revision=EXCLUDED.revision,
			cid=EXCLUDED.cid,action=EXCLUDED.action,record=EXCLUDED.record,
			record_bytes=EXCLUDED.record_bytes,
			live=EXCLUDED.live,ordering_status=EXCLUDED.ordering_status,
			projection_disposition=EXCLUDED.projection_disposition,
			projection_generation=EXCLUDED.projection_generation,
			effect_operation_id=EXCLUDED.effect_operation_id,
			validation_version=EXCLUDED.validation_version,
			structural_validation_status=EXCLUDED.structural_validation_status,
			semantic_validation_status=EXCLUDED.semantic_validation_status,
			validation_reason=EXCLUDED.validation_reason,
			observed_at=EXCLUDED.observed_at,updated_at=EXCLUDED.updated_at
	`, event.URI, event.DID, event.Collection, event.Rkey, event.ID, sourceFingerprint[:],
		event.Rev, cid, event.Action, record, recordBytes, event.Live, orderingStatus,
		disposition, projectionGeneration, effectOperationID, 1,
		validation.StructuralStatus, validation.SemanticStatus, nullableString(validation.Reason), now); err != nil {
		return fmt.Errorf("upsert Tap source: %w", err)
	}
	if store.trackWrites {
		if _, err := tx.Exec(ctx, "UPDATE index_source_records SET delivery_event_id=$2 WHERE uri=$1", event.URI, deliveryID); err != nil {
			return err
		}
	}
	if err := postpublication.Persist(ctx, tx, event.URI, event.DID, publication); err != nil {
		return err
	}
	if err := postpublication.QueueEditMentions(ctx, tx, event.URI, editMentions, now); err != nil {
		return fmt.Errorf("queue post edit mentions: %w", err)
	}
	if err := restrictPostPublicationTx(ctx, tx, event, validation, orderingStatus, disposition, now); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO index_projection_jobs(
			source_uri,projection_kind,source_event_id,state,
			dependency_kind,dependency_key,next_attempt_at,last_reason_code,
			completed_at,created_at,updated_at
		) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$7,$7)
		ON CONFLICT(source_uri,projection_kind) DO UPDATE SET
			source_event_id=EXCLUDED.source_event_id,state=EXCLUDED.state,
			dependency_kind=EXCLUDED.dependency_kind,
			dependency_key=EXCLUDED.dependency_key,attempts=0,
			next_attempt_at=EXCLUDED.next_attempt_at,
			lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
			last_reason_code=EXCLUDED.last_reason_code,
			completed_at=EXCLUDED.completed_at,updated_at=EXCLUDED.updated_at
	`, event.URI, projectionKind(event.Collection), event.ID, state,
		dependencyKind, dependencyKey, now, nullableString(string(reason)), completedAt); err != nil {
		return fmt.Errorf("upsert Tap projection job: %w", err)
	}
	return resetNotificationJobs(ctx, tx, event.URI, event.Collection)
}

func markSourceConflictTx(ctx context.Context, tx pgx.Tx, event tap.Event, fingerprint [32]byte, now time.Time) (tap.Outcome, error) {
	outcome := tap.Blocked(
		tap.ReasonSourceOrderUncertain,
		tap.Dependency{Kind: "repository_did", Key: event.DID.String()},
	)
	sourceResult, err := tx.Exec(ctx, `
		UPDATE index_source_records
		SET ordering_status='uncertain',projection_disposition='pending',updated_at=$2
		WHERE uri=$1
	`, event.URI, now)
	if err != nil {
		return tap.Outcome{}, fmt.Errorf("mark uncertain Tap source: %w", err)
	}
	if sourceResult.RowsAffected() != 1 {
		return tap.Outcome{}, errors.New("mark uncertain Tap source: source row missing")
	}
	// Block the serving job and any auxiliary notification jobs together.
	var servingBlocked bool
	err = tx.QueryRow(ctx, `WITH blocked AS (
		UPDATE index_projection_jobs
		SET state='blocked',dependency_kind='repository_did',dependency_key=$2,
		    lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
		    last_reason_code=$3,completed_at=NULL,updated_at=$4
		WHERE source_uri=$1 RETURNING projection_kind)
SELECT EXISTS(SELECT FROM blocked WHERE projection_kind=$5)
	`, event.URI, event.DID, tap.ReasonSourceOrderUncertain, now, projectionKind(event.Collection)).Scan(&servingBlocked)
	if err != nil {
		return tap.Outcome{}, fmt.Errorf("block uncertain Tap projection: %w", err)
	}
	if !servingBlocked {
		return tap.Outcome{}, errors.New("block uncertain Tap projection: projection job missing")
	}
	if err := enqueueRepositoryJob(ctx, tx, event.DID, string(RepositoryJobPDSReconcile), now); err != nil {
		return tap.Outcome{}, err
	}
	return outcome, insertReceipt(ctx, tx, fingerprint, event.ID, "record", outcome, event.URI, outcome.Reason, now)
}

func validateRecordEvent(event tap.Event) error {
	if event.ID == 0 {
		return errors.New("missing Tap delivery ID")
	}
	return validateRecordSource(event)
}
func validateRecordSource(event tap.Event) error {
	if event.URI == "" || event.DID == "" || event.Collection == "" ||
		event.Rkey == "" {
		return errors.New("invalid Tap record envelope")
	}
	if _, err := syntax.ParseTID(event.Rev.String()); err != nil {
		return fmt.Errorf("invalid Tap repository revision: %w", err)
	}
	switch event.Action {
	case "create", "update":
		if event.CID == "" || len(event.Record) == 0 || len(event.Record) > maxDurableRecordBytes || !json.Valid(event.Record) {
			return errors.New("invalid Tap record body")
		}
	case "delete":
	default:
		return errors.New("unsupported Tap record action")
	}
	return nil
}

func recordFingerprint(event tap.Event) ([32]byte, error) {
	canonical := struct {
		ID       uint64          `json:"id"`
		URI      syntax.ATURI    `json:"uri"`
		CID      syntax.CID      `json:"cid,omitempty"`
		Revision syntax.TID      `json:"revision"`
		Action   string          `json:"action"`
		Record   json.RawMessage `json:"record,omitempty"`
	}{event.ID, event.URI, event.CID, event.Rev, event.Action, event.Record}
	encoded, err := json.Marshal(canonical)
	if err != nil {
		return [32]byte{}, fmt.Errorf("fingerprint Tap record: %w", err)
	}
	return sha256.Sum256(encoded), nil
}

// repositorySourceFingerprint identifies repository state independently of a
// Tap installation's database-local delivery ID. It is safe to retain across a
// Tap reset; recordFingerprint remains the delivery receipt identity.
func repositorySourceFingerprint(event tap.Event) ([32]byte, error) {
	canonical := struct {
		URI      syntax.ATURI    `json:"uri"`
		CID      syntax.CID      `json:"cid,omitempty"`
		Revision syntax.TID      `json:"revision"`
		Action   string          `json:"action"`
		Record   json.RawMessage `json:"record,omitempty"`
	}{event.URI, event.CID, event.Rev, event.Action, event.Record}
	encoded, err := json.Marshal(canonical)
	if err != nil {
		return [32]byte{}, fmt.Errorf("fingerprint repository source: %w", err)
	}
	return sha256.Sum256(encoded), nil
}

func (store *Store) initialProjectionOutcome(ctx context.Context, tx pgx.Tx, event tap.Event) (tap.Outcome, error) {
	switch event.Collection {
	case "social.craftsky.actor.profile":
		return tap.Applied(), nil
	case "social.craftsky.business.profile", "social.craftsky.business.event":
		// Public business records are independent source data. Membership and
		// private account type affect serving, never durable ingestion.
		return tap.Applied(), nil
	case "social.craftsky.project.collection", "social.craftsky.feed.post", "social.craftsky.feed.like", "social.craftsky.feed.repost",
		"app.bsky.actor.profile", "app.bsky.actor.link", "app.bsky.graph.follow", "app.bsky.graph.block":
	default:
		return tap.Outcome{}, fmt.Errorf("unsupported Tap collection %s", event.Collection)
	}
	if event.Action == "delete" {
		return tap.Applied(), nil
	}
	var member bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM craftsky_profiles WHERE did=$1)`, event.DID).Scan(&member); err != nil {
		return tap.Outcome{}, fmt.Errorf("check projection membership: %w", err)
	}
	if !member {
		return tap.Blocked(tap.ReasonMissingMember, tap.Dependency{Kind: "member_did", Key: event.DID.String()}), nil
	}
	// Semantic record validation and subject-dependency discovery belong to the
	// transactional projector. The ACK boundary retains every syntactically
	// valid source first, so a malformed supported record can be quarantined and
	// an interaction whose subject arrives later can become explicitly blocked
	// without losing the original event.
	return tap.Applied(), nil
}

func isIndependentBusinessCollection(collection syntax.NSID) bool {
	return collection == "social.craftsky.business.profile" || collection == "social.craftsky.business.event"
}

func projectionKind(collection syntax.NSID) string {
	return strings.ReplaceAll(collection.String(), ".", "_")
}

func insertReceipt(ctx context.Context, tx pgx.Tx, fingerprint [32]byte, eventID uint64, eventType string, outcome tap.Outcome, sourceURI syntax.ATURI, reason tap.ReasonCode, now time.Time) error {
	// A local observation has no Tap delivery.
	if eventID == 0 || fingerprint == ([32]byte{}) {
		return nil
	}
	_, err := insertReceiptIfNew(ctx, tx, fingerprint, eventID, eventType, outcome, sourceURI, reason, now)
	return err
}

func insertReceiptIfNew(ctx context.Context, tx pgx.Tx, fingerprint [32]byte, eventID uint64, eventType string, outcome tap.Outcome, sourceURI syntax.ATURI, reason tap.ReasonCode, now time.Time) (bool, error) {
	if reason == "" {
		reason = tap.ReasonNone
	}
	result, err := tx.Exec(ctx, `
		INSERT INTO tap_ingestion_receipts(
			event_fingerprint,tap_event_id,event_type,outcome,source_uri,reason_code,received_at
		) VALUES($1,$2,$3,$4,$5,$6,$7)
		ON CONFLICT(event_fingerprint) DO NOTHING
	`, fingerprint[:], eventID, eventType, outcome.Kind, nullableString(sourceURI.String()), reason, now)
	if err != nil {
		return false, fmt.Errorf("insert Tap ingestion receipt: %w", err)
	}
	return result.RowsAffected() == 1, nil
}

func enqueueIdentityRefreshTx(ctx context.Context, tx pgx.Tx, did syntax.DID, eventID uint64, now time.Time) error {
	if _, err := tx.Exec(ctx, `
		INSERT INTO atproto_identity_refresh_state(
			did,next_attempt_at,attempt_count,last_result,updated_at,tap_event_id
		) VALUES($1,$2,0,'pending',$2,$3)
		ON CONFLICT(did) DO UPDATE SET
			next_attempt_at=EXCLUDED.next_attempt_at,
			attempt_count=0,
			last_result='pending',
			updated_at=EXCLUDED.updated_at,
			tap_event_id=EXCLUDED.tap_event_id,
			refresh_version=atproto_identity_refresh_state.refresh_version+1
	`, did, now, eventID); err != nil {
		return fmt.Errorf("enqueue Tap identity refresh %s: %w", did, err)
	}
	return nil
}

func readCurrentJobOutcome(ctx context.Context, tx pgx.Tx, uri syntax.ATURI) (tap.Outcome, error) {
	var state string
	var kind, key *string
	var reason *tap.ReasonCode
	if err := tx.QueryRow(ctx, `
		SELECT state,dependency_kind,dependency_key,last_reason_code
		FROM index_projection_jobs job JOIN index_source_records source ON source.uri=job.source_uri
		WHERE job.source_uri=$1 AND job.projection_kind=replace(source.collection,'.','_')
	`, uri).Scan(&state, &kind, &key, &reason); err != nil {
		return tap.Outcome{}, fmt.Errorf("read current projection job: %w", err)
	}
	if state == "blocked" && kind != nil && key != nil {
		blockedReason := tap.ReasonMissingMember
		if reason != nil {
			blockedReason = *reason
		} else {
			switch *kind {
			case "subject_uri":
				blockedReason = tap.ReasonMissingSubject
			case "repository_did":
				blockedReason = tap.ReasonSourceOrderUncertain
			}
		}
		return tap.Blocked(blockedReason, tap.Dependency{Kind: *kind, Key: *key}), nil
	}
	if state == "permanent_denied" {
		deniedReason := tap.ReasonOwnerTerminal
		if reason != nil {
			deniedReason = *reason
		}
		return tap.PermanentInvalid(deniedReason), nil
	}
	return tap.Applied(), nil
}

func (store *Store) ClaimProjectionJobs(ctx context.Context, request ProjectionClaimRequest) ([]ProjectionClaim, error) {
	if strings.TrimSpace(request.Worker) == "" || len(request.Worker) > 256 || request.LeaseToken == uuid.Nil ||
		request.LeaseDuration <= 0 || request.Limit <= 0 {
		return nil, errors.New("invalid Tap projection claim")
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	expires := now.Add(request.LeaseDuration).Truncate(time.Microsecond)
	// Notification jobs also retry once a minute: a dependency may commit
	// between the readiness check and registering the blocked job, before its
	// wake query can see that job. The timer closes that missed-wake window.
	groupGuard := store.compoundProjectionGuard("index_projection_jobs.source_uri", "NULL")
	rows, err := store.pool.Query(ctx, `
		WITH candidates AS (
			SELECT id FROM index_projection_jobs
			WHERE next_attempt_at <= $1
			  AND (state='pending' OR (state='processing' AND lease_expires_at <= $1)
			       OR (state='blocked' AND projection_kind='post_notifications'))
			  `+groupGuard+`
			ORDER BY next_attempt_at,id
			LIMIT $2
			FOR UPDATE SKIP LOCKED
		)
		UPDATE index_projection_jobs AS job
		SET state='processing',attempts=job.attempts+1,
		    dependency_kind=NULL,dependency_key=NULL,
		    lease_owner=$3,lease_token=$4,lease_expires_at=$5,updated_at=$1
		FROM candidates
		WHERE job.id=candidates.id
		RETURNING job.id,job.source_uri,job.projection_kind,job.source_event_id,
		          job.state,job.attempts,job.lease_owner,job.lease_token,job.lease_expires_at
	`, now, request.Limit, strings.TrimSpace(request.Worker), request.LeaseToken, expires)
	if err != nil {
		return nil, fmt.Errorf("claim Tap projection jobs: %w", err)
	}
	defer rows.Close()
	claims := make([]ProjectionClaim, 0, request.Limit)
	for rows.Next() {
		var claim ProjectionClaim
		if err := rows.Scan(&claim.ID, &claim.SourceURI, &claim.ProjectionKind, &claim.SourceEventID,
			&claim.State, &claim.Attempts, &claim.LeaseOwner, &claim.LeaseToken, &claim.LeaseExpiresAt); err != nil {
			return nil, fmt.Errorf("scan Tap projection claim: %w", err)
		}
		claims = append(claims, claim)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate Tap projection claims: %w", err)
	}
	return claims, nil
}

func (store *Store) Project(ctx context.Context, claim ProjectionClaim, projector Projector) error {
	return store.project(ctx, claim, projector, time.Second)
}

func (store *Store) project(ctx context.Context, claim ProjectionClaim, projector Projector, retryDelay time.Duration) error {
	if claim.ID <= 0 || claim.LeaseToken == uuid.Nil || projector == nil {
		return ErrProjectionLeaseLost
	}
	if retryDelay <= 0 {
		return errors.New("tap projection retry delay must be positive")
	}
	now := store.now().UTC().Truncate(time.Microsecond)
	ctx, settle := observability.BeginWriteSignals(ctx)
	err := pgx.BeginFunc(ctx, store.pool, func(tx pgx.Tx) error {
		return store.projectTx(ctx, tx, claim, projector, now, uuid.Nil)
	})
	settle(err == nil)
	if err == nil || errors.Is(err, ErrProjectionLeaseLost) {
		return err
	}
	rescheduleErr := store.rescheduleProjection(ctx, claim, now.Add(retryDelay), tap.ReasonProjectionFailure)
	return errors.Join(err, rescheduleErr)
}

func (store *Store) rescheduleProjection(ctx context.Context, claim ProjectionClaim, next time.Time, reason tap.ReasonCode) error {
	now := store.now().UTC().Truncate(time.Microsecond)
	result, err := store.pool.Exec(ctx, `
		UPDATE index_projection_jobs
		SET state='pending',dependency_kind=NULL,dependency_key=NULL,
		    next_attempt_at=$3,lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
		    last_reason_code=$4,updated_at=$5
		WHERE id=$1 AND state='processing' AND lease_token=$2 AND lease_expires_at>$5
	`, claim.ID, claim.LeaseToken, next, reason, now)
	if err != nil {
		return fmt.Errorf("reschedule Tap projection: %w", err)
	}
	if result.RowsAffected() != 1 {
		return ErrProjectionLeaseLost
	}
	return nil
}

func (store *Store) projectionEligibility(ctx context.Context, tx pgx.Tx, source SourceRecord, now time.Time) (tap.Outcome, error) {
	if !store.lifecycleAware {
		return tap.Outcome{}, nil
	}
	var state string
	var generation int64
	err := tx.QueryRow(ctx, `
		SELECT state,generation FROM owner_lifecycles WHERE owner_did=$1
	`, source.DID).Scan(&state, &generation)
	if errors.Is(err, pgx.ErrNoRows) {
		return tap.Blocked(tap.ReasonMissingMember, tap.Dependency{Kind: "member_did", Key: source.DID.String()}), nil
	}
	if err != nil {
		return tap.Outcome{}, fmt.Errorf("read owner projection lifecycle: %w", err)
	}
	if state == "terminal" || source.ProjectionDisposition == "denied_terminal" {
		return tap.PermanentInvalid(tap.ReasonOwnerTerminal), nil
	}
	if isIndependentBusinessCollection(source.Collection) {
		if source.Action != "delete" && (state == "deletion_pending" || state == "deleting") {
			return tap.Blocked(tap.ReasonOwnerDeparted, tap.Dependency{Kind: "member_did", Key: source.DID.String()}), nil
		}
		return tap.Outcome{}, nil
	}
	if source.ProjectionDisposition == "not_accepted" {
		return tap.PermanentInvalid(tap.ReasonStaleSource), nil
	}
	if source.Action == "delete" {
		return tap.Outcome{}, nil
	}
	if state != "active" {
		return tap.Blocked(tap.ReasonOwnerDeparted, tap.Dependency{Kind: "member_did", Key: source.DID.String()}), nil
	}
	if source.ProjectionGeneration == nil || *source.ProjectionGeneration != generation || source.OrderingStatus == "uncertain" {
		if err := enqueueRepositoryJob(ctx, tx, source.DID, string(RepositoryJobPDSReconcile), now); err != nil {
			return tap.Outcome{}, err
		}
		return tap.Blocked(tap.ReasonSourceOrderUncertain, tap.Dependency{Kind: "repository_did", Key: source.DID.String()}), nil
	}
	return tap.Outcome{}, nil
}

func (store *Store) WakeDependency(ctx context.Context, dependency tap.Dependency) error {
	if dependency.Kind == "" || dependency.Key == "" {
		return errors.New("invalid Tap projection dependency")
	}
	return pgx.BeginFunc(ctx, store.pool, func(tx pgx.Tx) error {
		return wakeDependencyTx(ctx, tx, dependency, store.now().UTC().Truncate(time.Microsecond))
	})
}

func wakeDependencyTx(ctx context.Context, tx pgx.Tx, dependency tap.Dependency, now time.Time) error {
	_, err := tx.Exec(ctx, `
		UPDATE index_projection_jobs
		SET state='pending',dependency_kind=NULL,dependency_key=NULL,
		    next_attempt_at=$3,last_reason_code=NULL,updated_at=$3
		WHERE state='blocked' AND dependency_kind=$1 AND dependency_key=$2
	`, dependency.Kind, dependency.Key, now)
	if err != nil {
		return fmt.Errorf("wake Tap projection dependency: %w", err)
	}
	return nil
}

func (store *Store) Source(ctx context.Context, uri syntax.ATURI) (SourceRecord, error) {
	return sourceRow(store.pool.QueryRow(ctx, sourceSelect+` WHERE uri=$1`, uri))
}

func sourceTx(ctx context.Context, tx pgx.Tx, uri syntax.ATURI) (SourceRecord, error) {
	return sourceRow(tx.QueryRow(ctx, sourceSelect+` WHERE uri=$1 FOR UPDATE`, uri))
}

const sourceSelect = `
	SELECT uri,did,collection,rkey,source_event_id,source_fingerprint,
	       revision,cid,action,record,record_bytes,live,ordering_status,projection_disposition,
	       projection_generation,effect_operation_id,projection_version,
	       validation_version,structural_validation_status,semantic_validation_status,
	       validation_reason,observed_at,updated_at
	FROM index_source_records`

type rowScanner interface{ Scan(...any) error }

func sourceRow(row rowScanner) (SourceRecord, error) {
	var source SourceRecord
	var fingerprint []byte
	var cid, legacyEffectOrigin, validationReason *string
	var record []byte
	var sourceEventID int64
	if err := row.Scan(&source.URI, &source.DID, &source.Collection, &source.Rkey,
		&sourceEventID, &fingerprint, &source.Revision, &cid, &source.Action, &record,
		&source.RecordBytes, &source.Live, &source.OrderingStatus, &source.ProjectionDisposition,
		&source.ProjectionGeneration, &legacyEffectOrigin, &source.ProjectionVersion,
		&source.ValidationVersion, &source.StructuralValidationStatus, &source.SemanticValidationStatus,
		&validationReason,
		&source.ObservedAt, &source.UpdatedAt); err != nil {
		return SourceRecord{}, err
	}
	if sourceEventID < 0 || len(fingerprint) != sha256.Size || source.RecordBytes < 0 || source.RecordBytes > maxDurableRecordBytes || source.ValidationVersion < 1 {
		return SourceRecord{}, errors.New("invalid persisted Tap source")
	}
	source.SourceEventID = uint64(sourceEventID)
	copy(source.SourceFingerprint[:], fingerprint)
	if cid != nil {
		source.CID = syntax.CID(*cid)
	}
	if validationReason != nil {
		source.ValidationReason = *validationReason
	}
	if record != nil {
		source.Record = append(json.RawMessage(nil), record...)
	}
	return source, nil
}

func (store *Store) ProjectionJob(ctx context.Context, uri syntax.ATURI) (ProjectionJob, error) {
	var job ProjectionJob
	var kind, key, owner, token *string
	var expires *time.Time
	var sourceEventID int64
	if err := store.pool.QueryRow(ctx, `
		SELECT id,source_uri,projection_kind,source_event_id,state,
		       dependency_kind,dependency_key,attempts,lease_owner,
		       lease_token::text,lease_expires_at
		FROM index_projection_jobs WHERE source_uri=$1 AND projection_kind <> 'post_notifications'
	`, uri).Scan(&job.ID, &job.SourceURI, &job.ProjectionKind, &sourceEventID, &job.State,
		&kind, &key, &job.Attempts, &owner, &token, &expires); err != nil {
		return ProjectionJob{}, err
	}
	job.SourceEventID = uint64(sourceEventID)
	if kind != nil {
		job.Dependency.Kind = *kind
	}
	if key != nil {
		job.Dependency.Key = *key
	}
	if owner != nil {
		job.LeaseOwner = *owner
	}
	if token != nil {
		job.LeaseToken, _ = uuid.Parse(*token)
	}
	if expires != nil {
		job.LeaseExpiresAt = *expires
	}
	return job, nil
}

func enqueueRepositoryJob(ctx context.Context, tx pgx.Tx, did syntax.DID, kind string, now time.Time) error {
	return upsertRepositoryJob(ctx, tx, did, kind, now, false)
}

func upsertRepositoryJob(ctx context.Context, tx pgx.Tx, did syntax.DID, kind string, now time.Time, immediate bool) error {
	// Automatic enqueues leave a scheduled budget retry in place. An active
	// claim can still be superseded on a source change or operator request.
	_, err := tx.Exec(ctx, `
		INSERT INTO index_repository_jobs AS job(id,did,job_kind,state,next_attempt_at,created_at,updated_at)
		VALUES($1,$2,$3,'pending',$4,$4,$4)
		ON CONFLICT(did,job_kind) DO UPDATE SET
			state='pending',next_attempt_at=EXCLUDED.next_attempt_at,
			attempts=CASE WHEN job.state='complete' THEN 0 ELSE job.attempts END,
			created_at=CASE WHEN job.state='complete' THEN EXCLUDED.created_at ELSE job.created_at END,
			lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
			last_reason_code=CASE
				WHEN job.job_kind='pds_reconcile' AND job.last_reason_code=ANY($5::text[]) THEN job.last_reason_code
				ELSE NULL END,
			last_successful_at=NULL,updated_at=EXCLUDED.updated_at
		WHERE $6 OR job.job_kind<>'pds_reconcile' OR job.state<>'pending'
		      OR NOT COALESCE(job.last_reason_code=ANY($5::text[]),false)
	`, uuid.New(), did, kind, now, repositoryBudgetFailureReasons, immediate)
	if err != nil {
		return fmt.Errorf("enqueue Tap repository job: %w", err)
	}
	return nil
}

func nullableString(value string) any {
	if value == "" {
		return nil
	}
	return value
}

func (store *Store) projectTx(ctx context.Context, tx pgx.Tx, claim ProjectionClaim, projector Projector, now time.Time, command uuid.UUID) error {
	var fencedActor syntax.DID
	if store.lifecycleAware {
		fencedActor = claim.SourceURI.Authority().DID()
		if fencedActor == "" {
			return errors.New("tap projection source URI has no DID authority")
		}
		// The actor fence must precede the source/job row locks below.
		// Profile lifecycle transitions take the exclusive owner fence
		// before updating this same source row; reversing that order would
		// create a row-lock/advisory-lock deadlock.
		if _, err := ownerlifecycle.LockOwnerStatesTx(ctx, tx, []syntax.DID{fencedActor}); err != nil {
			return fmt.Errorf("lock Tap projection actor lifecycle: %w", err)
		}
	}
	if claim.SourceURI.Collection() == "social.craftsky.feed.post" {
		if err := postfence.LockTx(ctx, tx, claim.SourceURI); err != nil {
			return err
		}
	}
	source, err := sourceTx(ctx, tx, claim.SourceURI)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && source.SourceEventID != claim.SourceEventID) {
		return ErrProjectionLeaseLost
	}
	if err != nil {
		return fmt.Errorf("lock Tap projection source: %w", err)
	}
	if store.lifecycleAware && source.DID != fencedActor {
		return errors.New("tap projection source DID does not match URI authority")
	}
	var state string
	var token uuid.UUID
	var expires time.Time
	var sourceEventID int64
	if err := tx.QueryRow(ctx, `
			SELECT state,lease_token,lease_expires_at,source_event_id
			FROM index_projection_jobs WHERE id=$1 FOR UPDATE
		`, claim.ID).Scan(&state, &token, &expires, &sourceEventID); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrProjectionLeaseLost
		}
		return fmt.Errorf("lock Tap projection job: %w", err)
	}
	if state != "processing" || token != claim.LeaseToken || !expires.After(now) || sourceEventID != int64(claim.SourceEventID) {
		return ErrProjectionLeaseLost
	}
	if store.trackWrites {
		// A lease may predate the dispatch. Recheck under the source and job locks.
		var allowed bool
		if err := tx.QueryRow(ctx, `SELECT true `+store.compoundProjectionGuard("$1", "$2::uuid"), claim.SourceURI, command).Scan(&allowed); err != nil {
			return err
		}
		if !allowed {
			return ErrProjectionLeaseLost
		}
	}
	outcome, eligibleErr := store.projectionEligibility(ctx, tx, source, now)
	if eligibleErr != nil {
		return eligibleErr
	}
	if outcome.Kind == "" {
		source.Historical = store.trackWrites && !source.Live
		source.ProjectionKind = claim.ProjectionKind
		outcome, err = projector(ctx, tx, source)
	} else {
		err = nil
	}
	if err != nil || outcome.Kind == tap.OutcomeRetryable {
		if err != nil {
			return err
		}
		return errors.New("projector returned retryable outcome")
	}
	switch outcome.Kind {
	case tap.OutcomeApplied:
		result, err := tx.Exec(ctx, `
				UPDATE index_projection_jobs
				SET state='complete',lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
				    dependency_kind=NULL,dependency_key=NULL,last_reason_code=NULL,
				    completed_at=$3,updated_at=$3
				WHERE id=$1 AND lease_token=$2 AND source_event_id=$4
			`, claim.ID, claim.LeaseToken, now, claim.SourceEventID)
		if err != nil {
			return fmt.Errorf("complete Tap projection: %w", err)
		}
		if result.RowsAffected() != 1 {
			return ErrProjectionLeaseLost
		}
		if store.trackWrites && claim.ProjectionKind == projectionKind(source.Collection) {
			if err := store.closeSupersededTx(ctx, tx, source.URI, now); err != nil {
				return err
			}
		}
		if source.Action != "delete" && claim.ProjectionKind != PostNotificationsProjection {
			switch source.Collection {
			case "social.craftsky.actor.profile":
				if err := wakeDependencyTx(ctx, tx, tap.Dependency{Kind: "member_did", Key: source.DID.String()}, now); err != nil {
					return err
				}
			case "social.craftsky.feed.post":
				if err := wakeDependencyTx(ctx, tx, tap.Dependency{Kind: "subject_uri", Key: source.URI.String()}, now); err != nil {
					return err
				}
			}
		}
	case tap.OutcomeBlocked:
		if outcome.Dependency.Kind == "" || outcome.Dependency.Key == "" {
			return errors.New("blocked projection omitted dependency")
		}
		result, err := tx.Exec(ctx, `
				UPDATE index_projection_jobs
				SET state='blocked',dependency_kind=$3,dependency_key=$4,
				    lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
				    next_attempt_at=CASE WHEN projection_kind='post_notifications'
				        THEN $6::timestamptz + interval '1 minute' ELSE next_attempt_at END,
				    last_reason_code=$5,updated_at=$6
				WHERE id=$1 AND lease_token=$2
			`, claim.ID, claim.LeaseToken, outcome.Dependency.Kind, outcome.Dependency.Key, outcome.Reason, now)
		if err != nil {
			return fmt.Errorf("block Tap projection: %w", err)
		}
		if result.RowsAffected() != 1 {
			return ErrProjectionLeaseLost
		}
	case tap.OutcomePermanentInvalid:
		if validQuarantineReason(outcome.Reason) {
			delivery := source.SourceEventID
			if store.trackWrites {
				if err := tx.QueryRow(ctx, "SELECT COALESCE(delivery_event_id,0) FROM index_source_records WHERE uri=$1", source.URI).Scan(&delivery); err != nil {
					return err
				}
			}
			if err := quarantineSourceTx(ctx, tx, source, delivery, outcome.Reason, now); err != nil {
				return err
			}
		}
		result, err := tx.Exec(ctx, `
				UPDATE index_projection_jobs
				SET state='permanent_denied',dependency_kind=NULL,dependency_key=NULL,
				    lease_owner=NULL,lease_token=NULL,lease_expires_at=NULL,
				    last_reason_code=$3,completed_at=$4,updated_at=$4
				WHERE id=$1 AND lease_token=$2
			`, claim.ID, claim.LeaseToken, outcome.Reason, now)
		if err != nil {
			return fmt.Errorf("deny Tap projection: %w", err)
		}
		if result.RowsAffected() != 1 {
			return ErrProjectionLeaseLost
		}
	default:
		return errors.New("projector returned invalid outcome")
	}
	return nil
}
