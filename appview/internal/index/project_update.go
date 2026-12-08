package index

import (
	"github.com/bluesky-social/indigo/atproto/syntax"

	craftskylex "social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/tap"
)

func postPublicationOrder(key syntax.RecordKey) *int64 {
	tid, err := syntax.ParseTID(key.String())
	if err != nil {
		return nil
	}
	order := tid.Time().UnixMicro()
	return &order
}

func indexedProjectUpdate(event tap.Event, update *craftskylex.ProjectDefs_ProjectUpdate, order *int64) (makeURI, previousURI *syntax.ATURI) {
	if update == nil || order == nil {
		return nil, nil
	}
	makePost, makeOrder, ok := earlierOwnedProjectPost(event, update.MakeUri, *order)
	if !ok {
		return nil, nil
	}
	previous, previousOrder, ok := earlierOwnedProjectPost(event, update.PreviousUri, *order)
	if !ok || previousOrder < makeOrder || (previousOrder == makeOrder && previous < makePost) {
		return nil, nil
	}
	return &makePost, &previous
}

func earlierOwnedProjectPost(event tap.Event, raw string, order int64) (syntax.ATURI, int64, bool) {
	uri, err := syntax.ParseATURI(raw)
	if err != nil || uri.Authority().DID() != event.DID || uri.Collection() != event.Collection {
		return "", 0, false
	}
	postOrder := postPublicationOrder(uri.RecordKey())
	if postOrder == nil || *postOrder > order || (*postOrder == order && uri >= event.URI) {
		return "", 0, false
	}
	return uri, *postOrder, true
}
