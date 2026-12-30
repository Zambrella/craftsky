package scheduledposts

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"

	"github.com/bluesky-social/indigo/atproto/syntax"

	craftskylex "social.craftsky/appview/internal/lexicon/craftsky"
)

type Payload struct {
	CollectionKeys      []string                      `json:"collectionKeys,omitempty"`
	Kind                PostKind                      `json:"kind"`
	Text                string                        `json:"text"`
	Sponsored           bool                          `json:"sponsored"`
	Facets              json.RawMessage               `json:"facets,omitempty"`
	Langs               []string                      `json:"langs,omitempty"`
	Crafts              []*craftskylex.FeedPost_Craft `json:"crafts,omitempty"`
	Project             json.RawMessage               `json:"project,omitempty"`
	ProjectUpdateSource *ProjectUpdateSource          `json:"projectUpdateSource,omitempty"`
	Video               *PayloadVideo                 `json:"video,omitempty"`
	Media               []PayloadMedia                `json:"media,omitempty"`
	External            *PayloadExternal              `json:"external,omitempty"`
}

type ProjectUpdateSource struct {
	MakeURI     syntax.ATURI `json:"makeUri"`
	PreviousURI syntax.ATURI `json:"previousUri"`
}

type PayloadMedia struct {
	ID     string `json:"id"`
	Alt    string `json:"alt"`
	Width  int    `json:"width,omitempty"`
	Height int    `json:"height,omitempty"`
}

type PayloadExternal struct {
	SourceURI    string `json:"sourceUri"`
	URI          string `json:"uri"`
	Title        string `json:"title"`
	Description  string `json:"description"`
	ThumbMediaID string `json:"thumbMediaId,omitempty"`
}

func EncodePayload(payload Payload) ([]byte, error) {
	return json.Marshal(payload)
}

func DecodePayload(encoded []byte) (Payload, error) {
	var payload Payload
	decoder := json.NewDecoder(bytes.NewReader(encoded))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&payload); err != nil {
		return Payload{}, err
	}
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		if err == nil {
			return Payload{}, errors.New("scheduled payload contains multiple values")
		}
		return Payload{}, err
	}
	return payload, nil
}
