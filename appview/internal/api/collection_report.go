package api

import (
	"context"
	"log/slog"
	"net/http"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"social.craftsky/appview/internal/collectionsdb"
	"social.craftsky/appview/internal/middleware"
)

const ReportSubjectCollection ReportSubjectType = "collection"

type collectionReportResolver struct{ store *PostStore }

func (resolver collectionReportResolver) ResolvePostReportTarget(ctx context.Context, owner syntax.DID, key syntax.RecordKey) (*PostReportTarget, error) {
	viewer, _ := middleware.GetDID(ctx)
	return resolver.store.collectionReportTarget(ctx, owner, key, viewer)
}
func (s *PostStore) collectionReportTarget(ctx context.Context, owner syntax.DID, key syntax.RecordKey, viewer syntax.DID) (*PostReportTarget, error) {
	records, err := collectionsdb.New(s.pool).ReadCollectionRecords(ctx, collectionsdb.ReadCollectionRecordsParams{OwnerDid: owner.String(), Target: key.String()})
	if err != nil {
		return nil, err
	}
	if len(records) != 1 {
		return nil, ErrPostNotFound
	}
	record := records[0]
	rec, keys, err := parseCollection(owner, record)
	if err != nil {
		return nil, ErrPostNotFound
	}
	media, err := s.CollectionMedia(ctx, owner, viewer, keys)
	if err != nil {
		return nil, err
	}
	if collectionPresentation(owner, record, rec, media, false, false).Count == 0 {
		return nil, ErrPostNotFound
	}
	return &PostReportTarget{DID: owner.String(), Rkey: key.String(), URI: record.Uri, CIDSnapshot: record.Cid.String}, nil
}
func ReportCollectionHandler(store *PostStore, reports ReportCreator, forwarder ReportForwarder, logger *slog.Logger) http.Handler {
	return reportRecordHandler(collectionReportResolver{store}, reports, forwarder, logger, ReportSubjectCollection, collectionNSID)
}
