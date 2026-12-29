package api

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/collections"
	"social.craftsky/appview/internal/collectionsdb"
	"social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/lexicon/schema"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/moderation"
	"social.craftsky/appview/internal/pdscommands"
)

var errCollectionOwnerSuspended = errors.New("collection owner suspended")

func checkCollectionParticipation(ctx context.Context, reader middleware.SuspensionReader, owner syntax.DID) error {
	suspended, err := reader.IsSuspended(ctx, owner)
	if err != nil {
		return err
	}
	if suspended {
		return errCollectionOwnerSuspended
	}
	return nil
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
	q := collectionsdb.New(p.Store.pool)
	j, err := q.ClaimPublication(ctx)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	state, applyErr := p.apply(ctx, j)
	if applyErr != nil {
		state = "pending"
	}
	if state == "pending" && j.Attempts >= 6 {
		state = "retry"
	}
	finishErr := q.FinishPublication(ctx, collectionsdb.FinishPublicationParams{OperationKey: j.OperationKey, State: state, Attempts: j.Attempts})
	return 1, errors.Join(applyErr, finishErr)
}

func (p CollectionProcessor) apply(ctx context.Context, j collectionsdb.ClaimPublicationRow) (string, error) {
	owner, makeURI := syntax.DID(j.OwnerDid), syntax.ATURI(j.MakeUri)
	s := p.Store
	if err := checkCollectionParticipation(ctx, moderation.NewStore(s.pool), owner); err != nil {
		if errors.Is(err, errCollectionOwnerSuspended) {
			return "retry", nil
		}
		return "", err
	}
	records, err := collectionsdb.New(s.pool).ReadCollectionRecords(ctx, collectionsdb.ReadCollectionRecordsParams{OwnerDid: owner.String(), Target: j.TargetKey})
	if err != nil {
		return "", err
	}
	if len(records) == 0 {
		return "missing", nil
	}
	row := records[0]
	current, _, err := parseCollection(owner, row)
	if err != nil {
		return "unavailable", nil
	}
	for _, e := range current.Items {
		if e.Make == makeURI.RecordKey().String() {
			return "complete", nil
		}
	}
	if len(current.Items) >= collections.MaxProjects {
		return "full", nil
	}
	media, err := s.CollectionMedia(ctx, owner, owner, []string{makeURI.String()})
	if err != nil {
		return "", err
	}
	if _, ok := media[makeURI.String()].selectImage(nil); !ok {
		return "pending", nil
	}
	session, err := p.Sessions.Select(ctx, owner)
	if errors.Is(err, auth.ErrNoUsableBackgroundSession) {
		return "retry", nil
	}
	if err != nil {
		return "", err
	}
	if j.Expected == "" {
		j.Expected = row.Cid.String
		count, err := collectionsdb.New(s.pool).BindPublicationRevision(ctx, collectionsdb.BindPublicationRevisionParams{Cid: j.Expected, OperationKey: j.OperationKey})
		if err != nil || count != 1 {
			return "pending", err
		}
	}
	intent, _ := json.Marshal(map[string]string{"makeUri": makeURI.String(), "collection": row.Uri})
	result, err := p.Commands.Put(ctx, pdscommands.AddressedPutCommandRequest{
		Owner: owner, OwnerGeneration: j.OwnerGeneration, SessionID: session, OperationKind: "collection.addPublished", OperationKey: uuid.UUID(j.OperationKey.Bytes), URI: syntax.ATURI(row.Uri), ExpectedCID: syntax.CID(j.Expected), StrictExpectedCID: true, Intent: intent,
		AuthorizeDispatch: func(ctx context.Context, tx pgx.Tx) error {
			return checkCollectionParticipation(ctx, moderation.NewStore(tx), owner)
		},
		BuildRecord: func(old pdscommands.AuthoritativeRecord) (json.RawMessage, error) {
			var rec craftsky.ProjectCollection
			if json.Unmarshal(old.Record, &rec) != nil || collections.ValidateRecord(&rec) != nil {
				return nil, collections.ErrInvalidSelection
			}
			for _, e := range rec.Items {
				if e.Make == makeURI.RecordKey().String() {
					return old.Record, nil
				}
			}
			var raw map[string]json.RawMessage
			var items []json.RawMessage
			if json.Unmarshal(old.Record, &raw) != nil || json.Unmarshal(raw["items"], &items) != nil {
				return nil, collections.ErrInvalidSelection
			}
			entry, _ := json.Marshal(craftsky.ProjectCollection_Item{Make: makeURI.RecordKey().String()})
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
	if errors.Is(err, errCollectionOwnerSuspended) {
		return "retry", nil
	}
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
	Make  syntax.RecordKey `json:"make"`
	Rkey  string           `json:"rkey"`
	State string           `json:"state"`
}

func (s *PostStore) pendingCollections(ctx context.Context, owner syntax.DID, makeURI syntax.ATURI) ([]collectionPending, error) {
	generation, _ := middleware.GetOwnerGeneration(ctx)
	rows, err := collectionsdb.New(s.pool).PendingPublications(ctx, collectionsdb.PendingPublicationsParams{OwnerDid: owner.String(), OwnerGeneration: generation, MakeUri: makeURI.String()})
	if err != nil {
		return nil, err
	}
	pending := make([]collectionPending, len(rows))
	for i, row := range rows {
		pending[i] = collectionPending{Make: makeURI.RecordKey(), Rkey: row.TargetKey, State: row.State}
	}
	return pending, nil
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
		count, err := collectionsdb.New(s.pool).ResolvePublication(ctx, collectionsdb.ResolvePublicationParams{
			OwnerDid: owner.String(), OwnerGeneration: generation, MakeUri: postURI(owner, req.Make).String(), TargetKey: key, Dismiss: req.Action == "dismiss", NewKey: pgtype.UUID{Bytes: uuid.New(), Valid: true},
		})
		if err != nil {
			WriteCommandError(w, run, err, ctx)
			return
		}
		if count != 1 {
			envelope.WriteError(w, 409, "conflict", "Refresh this project and try again.", run, nil)
			return
		}
		w.WriteHeader(204)
	})
}
