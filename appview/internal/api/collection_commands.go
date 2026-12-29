package api

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"reflect"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"

	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/collections"
	"social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/lexicon/schema"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/subscriptions"
)

func DeleteCollectionHandler(commands AddressedDeleteCommandExecutor) http.Handler {
	return http.HandlerFunc(func(writer http.ResponseWriter, request *http.Request) {
		runID := middleware.GetRunID(request.Context())
		caller, ok := middleware.GetDID(request.Context())
		if !ok {
			envelope.WriteError(writer, http.StatusInternalServerError, "internal_error", "no did in context", runID, nil)
			return
		}
		ownerGeneration, ok := requirePDSEffectGeneration(writer, request, runID)
		if !ok {
			return
		}
		operationKey, ok := requireCommandOperationKey(writer, request, runID)
		if !ok {
			return
		}
		owner, err := syntax.ParseDID(request.PathValue("did"))
		if err != nil {
			envelope.WriteError(writer, http.StatusBadRequest, "invalid_identifier", "did path segment is not a valid DID", runID, nil)
			return
		}
		if owner != caller {
			envelope.WriteError(writer, http.StatusForbidden, "forbidden", "cannot delete another user's collection", runID, nil)
			return
		}
		rkey, err := syntax.ParseTID(request.PathValue("rkey"))
		if err != nil {
			envelope.WriteError(writer, http.StatusBadRequest, "invalid_identifier", "rkey path segment is not a valid record key", runID, nil)
			return
		}
		expectedCID, err := ParseBusinessIfMatch(request)
		if err != nil || expectedCID == "*" {
			WritePDSRecordConflict(writer, runID)
			return
		}
		uri := syntax.ATURI("at://" + owner.String() + "/" + collectionNSID + "/" + rkey.String())
		intent, err := json.Marshal(struct {
			URI         syntax.ATURI `json:"uri"`
			ExpectedCID syntax.CID   `json:"expectedCid"`
		}{URI: uri, ExpectedCID: expectedCID})
		if err != nil {
			envelope.WriteError(writer, http.StatusInternalServerError, "internal_error", "could not prepare collection delete", runID, nil)
			return
		}
		sessionID, _ := middleware.GetOAuthSessionID(request.Context())
		result, err := commands.Delete(request.Context(), pdscommands.AddressedDeleteCommandRequest{
			Owner: owner, OwnerGeneration: ownerGeneration, SessionID: sessionID,
			OperationKind: "collection.delete", OperationKey: operationKey,
			URI: uri, ExpectedCID: expectedCID, Intent: intent,
			AcceptedAbsent: func() pdscommands.TerminalResult {
				return pdscommands.TerminalResult{State: pdscommands.CommandAccepted, HTTPStatus: http.StatusNoContent}
			},
			Rejected: func(err error) pdscommands.TerminalResult {
				return RejectedCommandResult(runID, err, request.Context())
			},
		})
		if err != nil {
			WriteCommandError(writer, runID, err, request.Context())
			return
		}
		WriteCommandResponse(writer, CommandResultFromStored(result))
	})
}

const collectionNSID = "social.craftsky.project.collection"

func postURI(owner syntax.DID, key string) syntax.ATURI {
	return syntax.ATURI("at://" + owner.String() + "/social.craftsky.feed.post/" + key)
}

func photoChoice(owner syntax.DID, photo *craftsky.ProjectCollection_Photo) *collections.Photo {
	if photo == nil {
		return nil
	}
	return &collections.Photo{Source: postURI(owner, photo.Source), Image: syntax.CID(photo.Image)}
}

func validChoice(m *CollectionMake, choice *collections.Photo) bool {
	if choice == nil {
		return true
	}
	img, ok := m.selectImage(choice)
	return ok && !img.Video && img.Source == choice.Source && img.Image.CID == choice.Image.String()
}

func (s *PostStore) validateSelection(ctx context.Context, owner syntax.DID, r *craftsky.ProjectCollection, prior *craftsky.ProjectCollection) error {
	if r.Items == nil || collections.ValidateRecord(r) != nil {
		return collections.ErrInvalidSelection
	}
	keys := make([]string, len(r.Items))
	for i, item := range r.Items {
		keys[i] = postURI(owner, item.Make).String()
	}
	media, err := s.CollectionMedia(ctx, owner, owner, keys)
	if err != nil {
		return errors.Join(pdscommands.ErrDispatchUnavailable, err)
	}
	previous := map[string]*craftsky.ProjectCollection_Photo{}
	var retained []syntax.ATURI
	if prior != nil {
		for _, item := range prior.Items {
			previous[item.Make] = item.Photo
			retained = append(retained, postURI(owner, item.Make))
		}
	}
	var candidates []collections.Project
	for i, item := range r.Items {
		m := media[keys[i]]
		_, eligible := m.selectImage(nil)
		if !reflect.DeepEqual(previous[item.Make], item.Photo) && !validChoice(m, photoChoice(owner, item.Photo)) {
			return collections.ErrInvalidSelection
		}
		uri := syntax.ATURI(keys[i])
		candidates = append(candidates, collections.Project{Make: uri, Post: uri, Eligible: eligible})
	}
	if c := r.Cover; c != nil && (prior == nil || !reflect.DeepEqual(prior.Cover, c)) {
		if c.Photo == nil || !validChoice(media[postURI(owner, c.Make).String()], photoChoice(owner, c.Photo)) {
			return collections.ErrInvalidSelection
		}
	}
	if prior == nil {
		return collections.ValidateCreate(owner, candidates)
	}
	return collections.ValidateEdit(owner, retained, candidates)
}

func SaveCollectionHandler(store *PostStore, create AppendCommandExecutor, edit AddressedPutCommandExecutor, env string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ctx := r.Context()
		run := middleware.GetRunID(ctx)
		owner, ok := middleware.GetDID(ctx)
		if !ok || r.Method == http.MethodPut && r.PathValue("did") != owner.String() {
			envelope.WriteError(w, 403, "forbidden", "Only the owner can edit this collection.", run, nil)
			return
		}
		generation, ok := requirePDSEffectGeneration(w, r, run)
		if !ok {
			return
		}
		key, ok := requireCommandOperationKey(w, r, run)
		if !ok {
			return
		}
		session, _ := middleware.GetOAuthSessionID(ctx)
		invalid := func() {
			envelope.WriteError(w, 400, "invalid_collection", "Check the collection details and selected projects.", run, nil)
		}
		var rec craftsky.ProjectCollection
		dec := json.NewDecoder(r.Body)
		dec.DisallowUnknownFields()
		if dec.Decode(&rec) != nil || dec.Decode(new(any)) != io.EOF {
			invalid()
			return
		}
		rec.LexiconTypeID = collectionNSID
		rec.CreatedAt = "2000-01-01T00:00:00Z"
		intent, err := json.Marshal(rec)
		if err != nil || schema.ValidateCraftskyRecord(intent, collectionNSID) != nil || collections.ValidateRecord(&rec) != nil {
			invalid()
			return
		}
		status := http.StatusOK
		accepted := func(a pdscommands.AuthoritativeRecord) (pdscommands.TerminalResult, error) {
			if a.URI.Collection() != collectionNSID || a.URI.Authority().String() != owner.String() || a.CID == "" {
				return pdscommands.TerminalResult{}, pdscommands.ErrMalformedCommand
			}
			body, err := json.Marshal(map[string]any{"uri": a.URI, "cid": a.CID, "did": owner, "rkey": a.URI.RecordKey()})
			return pdscommands.TerminalResult{State: pdscommands.CommandAccepted, HTTPStatus: status, ResponseBody: body}, err
		}
		rejected := func(err error) pdscommands.TerminalResult { return RejectedCommandResult(run, err, ctx) }
		var result pdscommands.CommandResult
		if r.Method == http.MethodPost {
			status = http.StatusCreated
			// A dispatched create may already exist on the PDS. Allow Execute to
			// verify identity, generation and intent before reconciling it even
			// if the original projects have since become unavailable.
			var prior *pdscommands.ReplayCommand
			if lookup, ok := create.(commandReplayLookup); ok {
				prior, err = lookup.LookupCommand(ctx, owner, "collection.create", key)
				if err != nil {
					WriteCommandError(w, run, err, ctx)
					return
				}
			}
			if prior == nil || prior.Result.State == pdscommands.CommandPrepared {
				err = store.validateSelection(ctx, owner, &rec, nil)
			}
			if err != nil {
				if errors.Is(err, collections.ErrInvalidSelection) {
					invalid()
				} else {
					WriteCommandError(w, run, err, ctx)
				}
				return
			}
			result, err = create.Execute(ctx, pdscommands.AppendCommandRequest{
				Owner: owner, OwnerGeneration: generation, SessionID: session, OperationKind: "collection.create", OperationKey: key, Collection: collectionNSID, Intent: intent,
				BuildRecord: func(now time.Time) (json.RawMessage, error) {
					rec.CreatedAt = now.UTC().Format(time.RFC3339Nano)
					return json.Marshal(rec)
				},
				AuthorizeDispatch: func(ctx context.Context, tx pgx.Tx) error {
					if _, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock_shared($1)", subscriptions.AccessFenceKey(owner)); err != nil {
						return err
					}
					var paid bool
					if err := tx.QueryRow(ctx, "SELECT EXISTS(SELECT FROM appview_effective_subscription_access($2) WHERE owner_did=$1 AND gives_access)", owner, env).Scan(&paid); err != nil {
						return err
					}
					return collections.CheckCapacity(ctx, tx, owner, key, paid)
				}, Accepted: accepted, Rejected: rejected})
		} else {
			rk, e := syntax.ParseTID(r.PathValue("rkey"))
			if e != nil {
				invalid()
				return
			}
			expected, e := ParseBusinessIfMatch(r)
			if e != nil || expected == "*" {
				WritePDSRecordConflict(w, run)
				return
			}
			result, err = edit.Put(ctx, pdscommands.AddressedPutCommandRequest{Owner: owner, OwnerGeneration: generation, SessionID: session, OperationKind: "collection.update", OperationKey: key, URI: syntax.ATURI("at://" + owner.String() + "/" + collectionNSID + "/" + rk.String()), ExpectedCID: expected, StrictExpectedCID: true, Intent: intent,
				BuildRecord: func(current pdscommands.AuthoritativeRecord) (json.RawMessage, error) {
					var old craftsky.ProjectCollection
					if json.Unmarshal(current.Record, &old) != nil || collections.ValidateRecord(&old) != nil {
						return nil, pdscommands.ErrMalformedCommand
					}
					if err := store.validateSelection(ctx, owner, &rec, &old); err != nil {
						return nil, err
					}
					rec.CreatedAt = old.CreatedAt
					return mergeCollectionRecord(current.Record, &rec)
				}, Accepted: accepted, Rejected: rejected})
		}
		if errors.Is(err, collections.ErrFull) {
			envelope.WriteError(w, 409, "collection_limit", "Your collection limit has been reached.", run, nil)
			return
		}
		if err != nil {
			WriteCommandError(w, run, err, ctx)
			return
		}
		WriteCommandResponse(w, CommandResultFromStored(result))
	})
}

// Preserve external fields only on objects that survive an edit. In particular,
// array position is not identity, and clearing a known optional field removes it.
func mergeCollectionRecord(old json.RawMessage, next *craftsky.ProjectCollection) (json.RawMessage, error) {
	var previous, updated map[string]any
	decoder := json.NewDecoder(bytes.NewReader(old))
	decoder.UseNumber()
	if err := decoder.Decode(&previous); err != nil {
		return nil, err
	}
	raw, err := json.Marshal(next)
	if err != nil {
		return nil, err
	}
	decoder = json.NewDecoder(bytes.NewReader(raw))
	decoder.UseNumber()
	if err := decoder.Decode(&updated); err != nil {
		return nil, err
	}
	prior := map[string]map[string]any{}
	items, _ := previous["items"].([]any)
	for _, v := range items {
		item, _ := v.(map[string]any)
		makeKey, _ := item["make"].(string)
		prior[makeKey] = item
	}
	mergeItem := func(before, after map[string]any) {
		if after == nil || before == nil || before["make"] != after["make"] {
			return
		}
		for k, v := range before {
			if k != "photo" {
				if _, exists := after[k]; !exists {
					after[k] = v
				}
			}
		}
		a, _ := before["photo"].(map[string]any)
		b, _ := after["photo"].(map[string]any)
		if b != nil && a["source"] == b["source"] && a["image"] == b["image"] {
			after["photo"] = a
		}
	}
	entries, _ := updated["items"].([]any)
	for _, v := range entries {
		item := v.(map[string]any)
		mergeItem(prior[item["make"].(string)], item)
	}
	before, _ := previous["cover"].(map[string]any)
	after, _ := updated["cover"].(map[string]any)
	mergeItem(before, after)
	for k, v := range previous {
		if k != "description" && k != "cover" {
			if _, exists := updated[k]; !exists {
				updated[k] = v
			}
		}
	}
	return json.Marshal(updated)
}
