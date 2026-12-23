package ingestion

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/ipfs/go-cid"
	"github.com/jackc/pgx/v5"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/recordjson"
)

type WriteVerifier func(context.Context, syntax.ATURI) (syntax.TID, syntax.CID, error)

// VerifyNextWrite reserves a check before network I/O. A late echo, owner
// transition or replacement claim invalidates the completion.
func (s *Store) VerifyNextWrite(ctx context.Context, verify WriteVerifier) error {
	var command uuid.UUID
	var version, ordinal int
	var uri syntax.ATURI
	var rev syntax.TID
	var expected syntax.CID
	now := s.now().UTC().Truncate(time.Microsecond)
	next := now.Add(5 * time.Minute)
	token := uuid.New()
	// Neither completed nor permanently denied steps have an application retry.
	// Retire its old generation under row locks without fabricating proof.
	err := s.pool.QueryRow(ctx, `WITH obsolete AS (
 SELECT s.command_id,s.plan_version,s.ordinal FROM pds_command_steps s
 JOIN pds_commands c ON c.id=s.command_id
 JOIN owner_lifecycles l ON l.owner_did=s.repo_did
 WHERE s.accepted_at IS NOT NULL AND s.apply_after IS NULL AND s.verify_after <= $1
 AND s.observed_live_at IS NULL AND s.verified_at IS NULL
 AND l.generation>COALESCE(s.activation_generation,c.owner_generation)
 ORDER BY s.verify_after LIMIT 32 FOR UPDATE OF s,l SKIP LOCKED
 ), cancelled AS (
 UPDATE pds_command_steps s SET verify_after=NULL,verification_basis='owner_changed'
 FROM obsolete o WHERE (s.command_id,s.plan_version,s.ordinal)=(o.command_id,o.plan_version,o.ordinal)
 ), candidate AS (
 SELECT s.command_id,s.plan_version,s.ordinal,s.repo_did FROM pds_command_steps s
 JOIN pds_commands c ON c.id=s.command_id JOIN owner_lifecycles l ON l.owner_did=s.repo_did AND l.generation=COALESCE(s.activation_generation,c.owner_generation) AND l.state='active'
 WHERE s.accepted_at IS NOT NULL AND s.verify_after <= $1 AND s.observed_live_at IS NULL AND s.verified_at IS NULL
 AND NOT EXISTS (SELECT 1 FROM pds_verification_leases v WHERE v.repo_did=s.repo_did AND v.expires_at>$1)
 AND NOT EXISTS (
 SELECT 1 FROM index_repository_jobs j WHERE j.did=s.repo_did AND j.job_kind='pds_reconcile'
 AND j.state IN ('pending','processing'))
 ORDER BY s.verify_after,s.command_id,s.ordinal LIMIT 1 FOR UPDATE OF s SKIP LOCKED),
 reserved AS (
 INSERT INTO pds_verification_leases AS v(repo_did,token,expires_at)
 SELECT repo_did,$3,$2 FROM candidate
 ON CONFLICT(repo_did) DO UPDATE SET token=EXCLUDED.token,expires_at=EXCLUDED.expires_at
 WHERE v.expires_at<=$1 RETURNING repo_did)
 UPDATE pds_command_steps s SET verify_after=$2,verification_attempts=verification_attempts+1 FROM candidate d JOIN reserved v USING(repo_did)
 WHERE (s.command_id,s.plan_version,s.ordinal)=(d.command_id,d.plan_version,d.ordinal)
 RETURNING s.command_id,s.plan_version,s.ordinal,s.selected_uri,s.accepted_revision,COALESCE(s.accepted_cid,'')`, now, next, token).Scan(&command, &version, &ordinal, &uri, &rev, &expected)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return writeClaimFailure{err}
	}
	readCtx, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	readCtx, finish := s.writeObserver.StartWriteIndex(readCtx, "verify")
	head, actual, err := verify(readCtx, uri)
	var limited *auth.RateLimitError
	if errors.As(err, &limited) {
		finish("throttled")
		// Persist the provider's deadline across worker restarts for all steps
		// in this repository. Never shorten the existing retry reservation.
		_, saveErr := s.pool.Exec(ctx, `UPDATE pds_verification_leases SET expires_at=GREATEST(expires_at,$3) WHERE repo_did=$1 AND token=$2`, uri.Authority().DID(), token, s.now().UTC().Add(limited.RetryAfter))
		return errors.Join(err, saveErr)
	}
	if err != nil || head < rev {
		finish("retry")
	} else if actual == expected {
		finish("matched")
	} else {
		finish("changed")
	}
	if err != nil || head < rev {
		return err
	}
	return pgx.BeginFunc(ctx, s.pool, func(tx pgx.Tx) error {
		// Release atomically with settlement. A crashed or failed read retains
		// its cooldown, and a late reply cannot settle a replacement lease.
		released, err := tx.Exec(ctx, "DELETE FROM pds_verification_leases WHERE repo_did=$1 AND token=$2 AND expires_at>$3", uri.Authority().DID(), token, s.now().UTC())
		if err != nil || released.RowsAffected() != 1 {
			return err
		}
		var basis any
		if actual == expected {
			basis = "stable_record"
			if actual == "" {
				basis = "stable_absence"
			}
		}
		tag, err := tx.Exec(ctx, `UPDATE pds_command_steps s SET observed_revision=CASE WHEN $5::text IS NOT NULL THEN $7::text END,
 verified_at=CASE WHEN $5::text IS NOT NULL THEN $6::timestamptz END,verification_basis=$5
 FROM pds_commands c JOIN owner_lifecycles l ON c.owner_did=l.owner_did AND l.state='active'
 WHERE COALESCE(s.activation_generation,c.owner_generation)=l.generation AND c.id=s.command_id AND s.command_id=$1 AND s.plan_version=$2 AND s.ordinal=$3 AND s.verify_after=$4 AND s.observed_live_at IS NULL AND s.verified_at IS NULL`, command, version, ordinal, next, basis, s.now().UTC(), head)
		if err != nil || tag.RowsAffected() == 0 || basis != nil {
			return err
		}
		// A changed record requires verified reconciliation. Preserve active
		// claims and pending retry schedules, including repository budget limits.
		_, err = tx.Exec(ctx, `INSERT INTO index_repository_jobs AS job(id,did,job_kind,state,next_attempt_at,created_at,updated_at)
 VALUES($1,$2,'pds_reconcile','pending',$3,$3,$3)
 ON CONFLICT(did,job_kind) DO UPDATE SET state='pending',attempts=0,next_attempt_at=$3,created_at=$3,updated_at=$3,last_successful_at=NULL,last_reason_code=NULL
 WHERE job.state='complete'`, uuid.New(), uri.Authority().DID(), now)
		return err
	})
}

var errUnverified = errors.New("PDS record could not be verified")

// VerifyRecord brackets a public record read with an unchanged head and
// rechecks DID authority. A bare HTTP 404 never proves deletion.
func (f *RepositorySnapshotFetcher) VerifyRecord(ctx context.Context, uri syntax.ATURI) (syntax.TID, syntax.CID, error) {
	did := uri.Authority().DID()
	source, err := f.resolveSource(ctx, did)
	if err != nil {
		return "", "", err
	}
	get := func(method string, query url.Values, out any) error {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, source.pds+"/xrpc/"+method+"?"+query.Encode(), nil)
		if err != nil {
			return err
		}
		resp, err := f.client.Do(req)
		if err != nil {
			return err
		}
		defer resp.Body.Close()
		if resp.StatusCode == http.StatusTooManyRequests {
			return &auth.RateLimitError{RetryAfter: auth.RetryAfter(resp.Header.Get("Retry-After"), time.Now()), Cause: errUnverified}
		}
		const maxResponseBytes = 2 << 20
		raw, err := io.ReadAll(io.LimitReader(resp.Body, maxResponseBytes+1))
		if err != nil {
			return err
		}
		if len(raw) > maxResponseBytes {
			return errUnverified
		}
		if resp.StatusCode != http.StatusOK {
			var failure struct{ Error string }
			if method == "com.atproto.repo.getRecord" && resp.StatusCode == 400 && json.Unmarshal(raw, &failure) == nil && failure.Error == "RecordNotFound" {
				return pgx.ErrNoRows
			}
			return errUnverified
		}
		return json.Unmarshal(raw, out)
	}
	type commit struct {
		CID syntax.CID
		Rev syntax.TID
	}
	var a, b commit
	query := url.Values{"did": {did.String()}}
	if err = get("com.atproto.sync.getLatestCommit", query, &a); err != nil {
		return "", "", err
	}
	var record struct {
		URI   syntax.ATURI
		CID   syntax.CID
		Value json.RawMessage
	}
	err = get("com.atproto.repo.getRecord", url.Values{"repo": {did.String()}, "collection": {uri.Collection().String()}, "rkey": {uri.RecordKey().String()}}, &record)
	if err == nil {
		cid, err := recordjson.RecordCID(record.Value)
		if err != nil || record.URI != uri || record.CID != cid {
			return "", "", errUnverified
		}
	} else if !errors.Is(err, pgx.ErrNoRows) {
		return "", "", err
	}
	if err = get("com.atproto.sync.getLatestCommit", query, &b); err != nil {
		return "", "", err
	}
	if _, decodeErr := cid.Decode(a.CID.String()); a != b || decodeErr != nil || a.Rev == "" {
		return "", "", errUnverified
	}
	if err = f.checkSource(ctx, did, source); err != nil {
		return "", "", err
	}
	return a.Rev, record.CID, nil
}
