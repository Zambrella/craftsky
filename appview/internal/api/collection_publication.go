package api

import (
	"context"
	"encoding/json"
	"errors"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"net/http"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/collections"
	"social.craftsky/appview/internal/collectionsdb"
	"social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/lexicon/schema"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/pdscommands"
)

type collectionJob struct {
	owner      syntax.DID
	generation int64
	makeURI    syntax.ATURI
	key        string
	operation  uuid.UUID
	expected   string
	attempts   int
}
type CollectionProcessor struct {
	Store    *PostStore
	Commands AddressedPutCommandExecutor
	Sessions interface {
		Select(context.Context, syntax.DID) (string, error)
	}
}

// Claim briefly, then release the transaction before taking the normal PDS
// session and owner fences. A crashed dispatch reuses its exact key and CID.
func (p CollectionProcessor) ProcessBatch(ctx context.Context) (int, error) {
	var j collectionJob
	err := p.Store.pool.QueryRow(ctx, `UPDATE collection_publication_targets t SET due_at=now()+interval '2 minutes',attempts=t.attempts+1
WHERE operation_key=(SELECT operation_key FROM collection_publication_targets q JOIN owner_lifecycles o ON o.owner_did=q.owner_did AND o.generation=q.owner_generation AND o.state='active'
WHERE q.state='pending' AND q.due_at<=now() ORDER BY q.due_at LIMIT 1 FOR UPDATE OF q SKIP LOCKED)
RETURNING owner_did,owner_generation,make_uri,target_key,operation_key,coalesce(expected_cid,''),attempts`).Scan(&j.owner, &j.generation, &j.makeURI, &j.key, &j.operation, &j.expected, &j.attempts)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	state, err := p.apply(ctx, j)
	if err != nil {
		return 0, err
	}
	if state == "pending" && j.attempts >= 6 {
		state = "retry"
	}
	_, err = p.Store.pool.Exec(ctx, `UPDATE collection_publication_targets SET state=$2,due_at=now()+interval '10 seconds' WHERE operation_key=$1 AND attempts=$3 AND state='pending'`, j.operation, state, j.attempts)
	return 1, err
}
func (p CollectionProcessor) apply(ctx context.Context, j collectionJob) (string, error) {
	s := p.Store
	records, err := collectionsdb.New(s.pool).ReadCollectionRecords(ctx, collectionsdb.ReadCollectionRecordsParams{OwnerDid: j.owner.String(), Target: j.key})
	if err != nil {
		return "", err
	}
	if len(records) == 0 {
		return "missing", nil
	}
	row := records[0]
	current, _, err := parseCollection(j.owner, row)
	if err != nil {
		return "unavailable", nil
	}
	for _, e := range current.Items {
		if e.Make == j.makeURI.RecordKey().String() {
			return "complete", nil
		}
	}
	if len(current.Items) >= collections.MaxProjects {
		return "full", nil
	}
	media, err := s.CollectionMedia(ctx, j.owner, j.owner, []string{j.makeURI.String()})
	if err != nil {
		return "", err
	}
	if _, ok := media[j.makeURI.String()].selectImage(nil); !ok {
		return "pending", nil
	}
	session, err := p.Sessions.Select(ctx, j.owner)
	if errors.Is(err, auth.ErrNoUsableBackgroundSession) {
		return "retry", nil
	}
	if err != nil {
		return "", err
	}
	if j.expected == "" {
		j.expected = row.Cid.String
		tag, err := s.pool.Exec(ctx, `UPDATE collection_publication_targets SET expected_cid=$2 WHERE operation_key=$1 AND state='pending' AND expected_cid IS NULL`, j.operation, j.expected)
		if err != nil || tag.RowsAffected() != 1 {
			return "pending", err
		}
	}
	intent, _ := json.Marshal(map[string]string{"makeUri": j.makeURI.String(), "collection": row.Uri})
	result, err := p.Commands.Put(ctx, pdscommands.AddressedPutCommandRequest{
		Owner: j.owner, OwnerGeneration: j.generation, SessionID: session, OperationKind: "collection.addPublished", OperationKey: j.operation, URI: syntax.ATURI(row.Uri), ExpectedCID: syntax.CID(j.expected), StrictExpectedCID: true, Intent: intent,
		BuildRecord: func(old pdscommands.AuthoritativeRecord) (json.RawMessage, error) {
			var rec craftsky.ProjectCollection
			if json.Unmarshal(old.Record, &rec) != nil || collections.ValidateRecord(&rec) != nil {
				return nil, collections.ErrInvalidSelection
			}
			for _, e := range rec.Items {
				if e.Make == j.makeURI.RecordKey().String() {
					return old.Record, nil
				}
			}
			var raw map[string]json.RawMessage
			var items []json.RawMessage
			if json.Unmarshal(old.Record, &raw) != nil || json.Unmarshal(raw["items"], &items) != nil {
				return nil, collections.ErrInvalidSelection
			}
			entry, _ := json.Marshal(craftsky.ProjectCollection_Item{Make: j.makeURI.RecordKey().String()})
			raw["items"], _ = json.Marshal(append(items, entry))
			body, err := json.Marshal(raw)
			if err != nil || schema.ValidateCraftskyRecord(body, collectionNSID) != nil {
				return nil, collections.ErrInvalidSelection
			}
			return body, nil
		},
		Accepted: func(pdscommands.AuthoritativeRecord) (pdscommands.TerminalResult, error) {
			return pdscommands.TerminalResult{State: pdscommands.CommandAccepted, HTTPStatus: 204}, nil
		},
		Rejected: func(error) pdscommands.TerminalResult {
			return pdscommands.TerminalResult{State: pdscommands.CommandRejected, HTTPStatus: 409}
		},
	})
	if err != nil {
		return "pending", nil
	}
	switch result.State {
	case pdscommands.CommandAccepted:
		return "complete", nil
	case pdscommands.CommandRejected:
		return "unavailable", nil
	}
	return "pending", nil
}

type collectionPending struct {
	Rkey  string `json:"rkey"`
	State string `json:"state"`
}

func (s *PostStore) pendingCollections(ctx context.Context, owner syntax.DID, makeURI string) ([]collectionPending, error) {
	generation, _ := middleware.GetOwnerGeneration(ctx)
	rows, err := s.pool.Query(ctx, `SELECT target_key,state FROM collection_publication_targets WHERE owner_did=$1 AND owner_generation=$2 AND make_uri=$3 AND state NOT IN ('complete','dismissed') ORDER BY target_key`, owner, generation, makeURI)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, pgx.RowToStructByPos[collectionPending])
}
func CollectionRecoveryHandler(s *PostStore) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := r.Context()
		run := middleware.GetRunID(ctx)
		owner, ok := middleware.GetDID(ctx)
		generation, active := middleware.GetOwnerGeneration(ctx)
		if !ok || !active || owner.String() != r.PathValue("did") {
			envelope.WriteError(w, 403, "forbidden", "Only the owner can resolve this addition.", run, nil)
			return
		}
		var req struct {
			Make   string `json:"make"`
			Action string `json:"action"`
		}
		key := r.PathValue("rkey")
		if json.NewDecoder(r.Body).Decode(&req) != nil || !collections.ValidTargets([]string{key}) || !collections.ValidTargets([]string{req.Make}) || (req.Action != "retry" && req.Action != "dismiss") {
			envelope.WriteError(w, 400, "invalid_request", "Check the selected project.", run, nil)
			return
		}
		tag, err := s.pool.Exec(ctx, `UPDATE collection_publication_targets SET state=CASE WHEN $5='dismiss' THEN 'dismissed' ELSE 'pending' END,
operation_key=CASE WHEN state='retry' THEN operation_key ELSE $6 END,expected_cid=CASE WHEN state='retry' THEN expected_cid ELSE NULL END,
attempts=0,due_at=now() WHERE owner_did=$1 AND owner_generation=$2 AND make_uri=$3 AND target_key=$4 AND state IN ('full','missing','unavailable','retry')`, owner, generation, postURI(owner, req.Make), key, req.Action, uuid.New())
		if err != nil {
			WriteCommandError(w, run, err, ctx)
			return
		}
		if tag.RowsAffected() != 1 {
			envelope.WriteError(w, 409, "conflict", "Refresh this project and try again.", run, nil)
			return
		}
		w.WriteHeader(204)
	})
}
