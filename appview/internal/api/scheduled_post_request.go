package api

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/url"
	"social.craftsky/appview/internal/collections"
	"strings"
	"time"

	"github.com/google/uuid"

	"social.craftsky/appview/internal/languages"
	craftskylex "social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/scheduledposts"
)

type scheduledPostCreateRequest struct {
	OperationID string                      `json:"operationId"`
	ScheduledAt time.Time                   `json:"scheduledAt"`
	Payload     scheduledPostPayloadRequest `json:"payload"`
}

type scheduledPostUpdateRequest struct {
	ScheduledAt time.Time                   `json:"scheduledAt"`
	Payload     scheduledPostPayloadRequest `json:"payload"`
}

type scheduledPostPublicationRequest struct {
	Payload scheduledPostPayloadRequest `json:"payload"`
}

type scheduledPostPayloadRequest struct {
	CollectionKeys      []string                            `json:"collectionKeys,omitempty"`
	Kind                scheduledposts.PostKind             `json:"kind"`
	Text                string                              `json:"text"`
	Sponsored           bool                                `json:"sponsored"`
	Facets              json.RawMessage                     `json:"facets,omitempty"`
	Langs               []string                            `json:"langs,omitempty"`
	Crafts              []*craftskylex.FeedPost_Craft       `json:"crafts,omitempty"`
	Project             json.RawMessage                     `json:"project,omitempty"`
	ProjectUpdateSource *scheduledposts.ProjectUpdateSource `json:"projectUpdateSource,omitempty"`
	Video               *scheduledposts.PayloadVideo        `json:"video,omitempty"`
	Media               []scheduledposts.PayloadMedia       `json:"media,omitempty"`
	Reply               json.RawMessage                     `json:"reply,omitempty"`
	Embed               json.RawMessage                     `json:"embed,omitempty"`
	External            *scheduledposts.PayloadExternal     `json:"external,omitempty"`
}

func (payload scheduledPostPayloadRequest) canonical() scheduledposts.Payload {
	return scheduledposts.Payload{
		CollectionKeys: payload.CollectionKeys, Kind: payload.Kind, Text: payload.Text, Sponsored: payload.Sponsored, Facets: payload.Facets,
		Langs: languages.PostTagsOrEnglish(payload.Langs), Crafts: payload.Crafts, Project: payload.Project, Media: payload.Media, Video: payload.Video,
		External: payload.External, ProjectUpdateSource: payload.ProjectUpdateSource,
	}
}

func decodeScheduledPostCreate(body io.Reader) (scheduledPostCreateRequest, error) {
	var request scheduledPostCreateRequest
	if err := decodeScheduledRequest(body, &request); err != nil {
		return scheduledPostCreateRequest{}, err
	}
	return request, nil
}

func decodeScheduledPostUpdate(body io.Reader) (scheduledPostUpdateRequest, error) {
	var request scheduledPostUpdateRequest
	if err := decodeScheduledRequest(body, &request); err != nil {
		return scheduledPostUpdateRequest{}, err
	}
	return request, nil
}

func decodeScheduledPostPublication(body io.Reader) (scheduledPostPublicationRequest, error) {
	var request scheduledPostPublicationRequest
	if err := decodeScheduledRequest(body, &request); err != nil {
		return scheduledPostPublicationRequest{}, err
	}
	return request, nil
}

func decodeScheduledRequest(body io.Reader, destination any) error {
	raw, err := io.ReadAll(body)
	if err != nil {
		return err
	}
	var envelope struct {
		Payload map[string]json.RawMessage `json:"payload"`
	}
	if err := json.Unmarshal(raw, &envelope); err != nil {
		return err
	}
	sponsoredRaw, present := envelope.Payload["sponsored"]
	var sponsoredValue any
	if present {
		_ = json.Unmarshal(sponsoredRaw, &sponsoredValue)
	}
	if _, valid := sponsoredValue.(bool); !present || !valid {
		return errors.New("payload.sponsored must be an explicit boolean")
	}
	decoder := json.NewDecoder(bytes.NewReader(raw))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(destination); err != nil {
		return err
	}
	if err := decoder.Decode(&struct{}{}); !errors.Is(err, io.EOF) {
		if err == nil {
			return errors.New("request contains multiple values")
		}
		return err
	}
	return nil
}

func validateScheduledPostRequest(
	now time.Time,
	request scheduledPostCreateRequest,
	limits MediaLimits,
) (uuid.UUID, []uuid.UUID, []byte, error) {
	operationID, err := uuid.Parse(request.OperationID)
	if err != nil {
		return uuid.Nil, nil, nil, &FieldError{Code: "validation_failed", Fields: map[string]string{
			"operationId": "must be a UUID",
		}}
	}
	if err := scheduledposts.ValidateScheduledAt(now, request.ScheduledAt); err != nil {
		return uuid.Nil, nil, nil, err
	}
	mediaIDs, payload, err := validateScheduledPostPayload(request.Payload, limits)
	return operationID, mediaIDs, payload, err
}

func validateScheduledPostPayload(
	request scheduledPostPayloadRequest,
	limits MediaLimits,
) ([]uuid.UUID, []byte, error) {
	if err := scheduledposts.ValidateScheduleEligibility(scheduledposts.PostShape{
		Kind:              request.Kind,
		HasReplyReference: hasScheduledJSONValue(request.Reply),
		HasQuoteEmbed:     hasScheduledJSONValue(request.Embed),
		HasExternal:       request.External != nil,
	}); err != nil {
		return nil, nil, err
	}
	payload := request.canonical()
	if len(payload.CollectionKeys) > 0 && (payload.Kind != scheduledposts.PostKindProject || payload.ProjectUpdateSource != nil || !collections.ValidTargets(payload.CollectionKeys)) {
		return nil, nil, &FieldError{Code: "validation_failed", Fields: map[string]string{"payload.collectionKeys": "choose distinct collections for a new project"}}
	}
	if source := payload.ProjectUpdateSource; source != nil && (payload.Kind != scheduledposts.PostKindProject || source.MakeURI == "" || source.PreviousURI == "") {
		return nil, nil, &FieldError{Code: "validation_failed", Fields: map[string]string{
			"payload.projectUpdateSource": "a project update requires both source addresses",
		}}
	}
	mediaIDs := make([]uuid.UUID, 0, len(payload.Media))
	if payload.Video != nil {
		ids, err := payload.Video.IDs()
		if err != nil {
			return nil, nil, err
		}
		mediaIDs = ids
	}
	for _, media := range payload.Media {
		mediaID, err := uuid.Parse(media.ID)
		if err != nil {
			return nil, nil, &FieldError{Code: "validation_failed", Fields: map[string]string{
				"payload.media": "contains an invalid media ID",
			}}
		}
		mediaIDs = append(mediaIDs, mediaID)
	}
	if external := payload.External; external != nil {
		sourceURI, err := canonicalScheduledExternalSourceURI(external.SourceURI)
		if err != nil {
			return nil, nil, &FieldError{Code: "validation_failed", Fields: map[string]string{
				"payload.external.sourceUri": "must be a normalized fragmentless HTTP or HTTPS URL",
			}}
		}
		normalized := *external
		normalized.SourceURI = sourceURI
		payload.External = &normalized
		if external.ThumbMediaID != "" {
			mediaID, err := uuid.Parse(external.ThumbMediaID)
			if err != nil {
				return nil, nil, &FieldError{Code: "validation_failed", Fields: map[string]string{
					"payload.external.thumbMediaId": "must be a valid media ID",
				}}
			}
			mediaIDs = append(mediaIDs, mediaID)
		}
	}
	postRequest, err := scheduledPostPolicyRequest(payload, limits)
	if err != nil {
		return nil, nil, err
	}
	if postRequest.Project != nil {
		if err := rejectClientProjectUpdate(postRequest.Project); err != nil {
			return nil, nil, err
		}
		project, err := projectForPublication(postRequest.Project)
		if err != nil {
			return nil, nil, err
		}
		payload.Project, err = json.Marshal(project)
		if err != nil {
			return nil, nil, err
		}
	}
	payloadBytes, err := scheduledposts.EncodePayload(payload)
	return mediaIDs, payloadBytes, err
}

func canonicalScheduledExternalSourceURI(source string) (string, error) {
	if source == "" || source != strings.TrimSpace(source) || len(source) > maxLinkPreviewURLBytes || strings.Contains(source, "#") {
		return "", errors.New("invalid source URI")
	}
	parsed, err := url.Parse(source)
	if err != nil || parsed.Opaque != "" || parsed.User != nil || parsed.Hostname() == "" {
		return "", errors.New("invalid source URI")
	}
	scheme := strings.ToLower(parsed.Scheme)
	if scheme != "http" && scheme != "https" {
		return "", errors.New("invalid source URI")
	}
	hostname := strings.ToLower(parsed.Hostname())
	port := parsed.Port()
	if scheme == "http" && port == "80" || scheme == "https" && port == "443" {
		port = ""
	}
	host := hostname
	if port != "" {
		host = net.JoinHostPort(hostname, port)
	} else if strings.Contains(hostname, ":") {
		host = "[" + hostname + "]"
	}
	return (&url.URL{
		Scheme: scheme, Host: host, Path: parsed.Path, RawPath: parsed.RawPath,
		RawQuery: parsed.RawQuery, ForceQuery: parsed.ForceQuery,
	}).String(), nil
}

func hasScheduledJSONValue(value json.RawMessage) bool {
	trimmed := bytes.TrimSpace(value)
	return len(trimmed) > 0 && !bytes.Equal(trimmed, []byte("null"))
}
