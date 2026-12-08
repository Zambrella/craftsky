// appview/internal/api/post_request_test.go
package api_test

import (
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"testing"

	"social.craftsky/appview/internal/api"
)

func TestDecodePostCreate_HappyPathTextOnly(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{"text":"hello","sponsored":false}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if req.Text != "hello" {
		t.Errorf("text = %q", req.Text)
	}
}

func TestValidatePostProjectTextContracts(t *testing.T) {
	for _, tc := range []struct {
		name, text string
		valid      bool
	}{
		{"fit notes 600", strings.Repeat("é", 600), true},
		{"fit notes 601", strings.Repeat("a", 601), false},
		{"fit notes byte boundary", strings.Repeat("👨‍👩‍👧‍👦", 240), true},
		{"fit notes bytes exceeded", strings.Repeat("👨‍👩‍👧‍👦", 241), false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			details, _ := json.Marshal(map[string]any{"$type": "social.craftsky.project.sewing#details", "fitNotes": tc.text})
			err := api.ValidatePostCreate(api.PostCreateRequest{Text: "project", Project: &api.Project{
				Common: api.ProjectCommon{CraftType: api.ProjectCraftTypeSewing}, Details: details,
			}})
			if (err == nil) != tc.valid {
				t.Fatalf("valid=%v, error=%v", tc.valid, err)
			}
		})
	}
	// The title's byte budget is smaller than its grapheme budget permits
	// for multibyte text. Reject before publishing, as ingestion would.
	title := strings.Repeat("界", 167)
	err := api.ValidatePostCreate(api.PostCreateRequest{Text: "project", Project: &api.Project{
		Common: api.ProjectCommon{CraftType: api.ProjectCraftTypeSewing, Title: &title},
	}})
	if err == nil {
		t.Fatal("accepted title exceeding 500 bytes")
	}
}

func TestDecodePostCreate_RequiresExplicitSponsored(t *testing.T) {
	t.Parallel()
	for _, body := range []string{`{"text":"hello"}`, `{"text":"hello","sponsored":null}`} {
		_, err := api.DecodePostCreate(strings.NewReader(body))
		var fieldError *api.FieldError
		if !errors.As(err, &fieldError) || fieldError.Fields["sponsored"] == "" {
			t.Fatalf("body %s error = %#v, want explicit sponsored boolean error", body, err)
		}
	}
}

func TestValidatePostCreate_LanguageTags(t *testing.T) {
	t.Parallel()
	tests := []struct {
		name    string
		langs   []string
		wantErr bool
	}{
		{name: "omitted", langs: nil},
		{name: "empty", langs: []string{}},
		{name: "one", langs: []string{"en"}},
		{name: "three", langs: []string{"en", "fr", "cy"}},
		{name: "region tag preserved", langs: []string{"fr-CA"}},
		{name: "duplicate", langs: []string{"en", "en"}, wantErr: true},
		{name: "invalid", langs: []string{"not_a_tag"}, wantErr: true},
		{name: "four", langs: []string{"en", "fr", "cy", "es"}, wantErr: true},
	}

	for _, test := range tests {
		test := test
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()
			err := api.ValidatePostCreate(api.PostCreateRequest{
				Text:  "hello",
				Langs: test.langs,
			})
			if !test.wantErr {
				if err != nil {
					t.Fatalf("ValidatePostCreate: %v", err)
				}
				return
			}
			var fieldError *api.FieldError
			if !errors.As(err, &fieldError) {
				t.Fatalf("error = %v, want FieldError", err)
			}
			if _, exists := fieldError.Fields["langs"]; !exists {
				t.Fatalf("fields = %v, want langs", fieldError.Fields)
			}
		})
	}
}

func TestDecodePostCreate_AcceptsImagesField(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{"text":"hi","sponsored":false,"images":[{"image":{"$type":"blob","ref":{"$link":"bafk1"},"mimeType":"image/jpeg","size":1},"alt":"alt"}]}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if len(req.Images) != 1 {
		t.Fatalf("images len = %d, want 1", len(req.Images))
	}
}

func TestDecodePostCreate_AcceptsProjectField(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{"text":"hi","sponsored":false,"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting"}}}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if req.Project == nil || req.Project.Common.CraftType != "social.craftsky.feed.defs#knitting" {
		t.Fatalf("project = %+v", req.Project)
	}
}

func TestDecodePostCreate_PreservesRawProjectFacets(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{
		"text":"hi",
		"sponsored":false,
		"project":{
			"common":{
				"craftType":"social.craftsky.feed.defs#knitting",
				"materials":[{
					"text":"future #fiber",
					"facets":[{"index":{"byteStart":7,"byteEnd":13},"features":[{"$type":"app.bsky.richtext.facet#futureTag","tag":"fiber","future":true}]}]
				}],
				"pattern":{
					"name":"#futurepattern",
					"nameFacets":[{"index":{"byteStart":0,"byteEnd":14},"features":[{"$type":"app.bsky.richtext.facet#futureTag","tag":"futurepattern","future":true}]}]
				}
			}
		}
	}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if req.Project == nil || len(req.Project.Common.Materials) != 1 || req.Project.Common.Pattern == nil {
		t.Fatalf("project = %+v", req.Project)
	}
	if !json.Valid(req.Project.Common.Materials[0].Facets) {
		t.Fatalf("material facets are not valid raw JSON: %s", req.Project.Common.Materials[0].Facets)
	}
	if !strings.Contains(string(req.Project.Common.Materials[0].Facets), `"future":true`) {
		t.Fatalf("material facets lost future field: %s", req.Project.Common.Materials[0].Facets)
	}
	if !strings.Contains(string(req.Project.Common.Pattern.NameFacets), `"futurepattern"`) {
		t.Fatalf("pattern facets not preserved: %s", req.Project.Common.Pattern.NameFacets)
	}
}

func TestDecodePostCreate_RejectsCreatedAtField(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{"text":"hi","sponsored":false,"createdAt":"2026-05-04T12:00:00Z"}`)
	_, err := api.DecodePostCreate(body)
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "unexpected_field" {
		t.Fatalf("want unexpected_field, got %v", err)
	}
}

func TestDecodePostCreate_MalformedJSON(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{not json`)
	_, err := api.DecodePostCreate(body)
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "malformed_body" {
		t.Fatalf("want malformed_body, got %v", err)
	}
}

func TestValidatePostCreate_RejectsEmptyText(t *testing.T) {
	t.Parallel()
	err := api.ValidatePostCreate(api.PostCreateRequest{Text: ""})
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "validation_failed" {
		t.Fatalf("want validation_failed, got %v", err)
	}
	if _, ok := fe.Fields["text"]; !ok {
		t.Errorf("expected text in fields")
	}
}

func TestValidatePostCreate_AcceptsMinimalProject(t *testing.T) {
	t.Parallel()
	err := api.ValidatePostCreate(api.PostCreateRequest{
		Text:    "hi",
		Project: &api.Project{Common: api.ProjectCommon{CraftType: "social.craftsky.feed.defs#knitting"}},
	})
	if err != nil {
		t.Fatalf("ValidatePostCreate: %v", err)
	}
}

func TestPostCreateRejectsCallerSuppliedProjectUpdateRelationship(t *testing.T) {
	const request = `{
		"text":"an update", "sponsored":false,
		"project":{
			"common":{"craftType":"social.craftsky.feed.defs#knitting"},
			"update":{"makeUri":"at://did:plc:another/social.craftsky.feed.post/3aaaaaaaaaaa2","previousUri":"at://did:plc:another/social.craftsky.feed.post/3aaaaaaaaaaa2"}
		}
	}`
	_, err := api.DecodePostCreate(strings.NewReader(request))
	if field, ok := err.(*api.FieldError); !ok || field.Fields["project.update"] == "" {
		t.Fatalf("expected project.update rejection, got %v", err)
	}
}

func TestValidatePostCreate_RejectsProjectWithReplyQuoteOrUnsupportedCraft(t *testing.T) {
	t.Parallel()

	cases := []struct {
		name string
		req  api.PostCreateRequest
		key  string
	}{
		{
			name: "reply",
			req: api.PostCreateRequest{
				Text:    "hi",
				Project: &api.Project{Common: api.ProjectCommon{CraftType: api.ProjectCraftTypeKnitting}},
				Reply: &api.ReplyRef{
					Root:   api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk1", CID: "bafy1"},
					Parent: api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk2", CID: "bafy2"},
				},
			},
			key: "project",
		},
		{
			name: "quote",
			req: api.PostCreateRequest{
				Text:    "hi",
				Project: &api.Project{Common: api.ProjectCommon{CraftType: api.ProjectCraftTypeKnitting}},
				Embed:   &api.EmbedRequest{Quote: &api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk1", CID: "bafy1"}},
			},
			key: "project",
		},
		{
			name: "unsupported craft type",
			req: api.PostCreateRequest{
				Text:    "hi",
				Project: &api.Project{Common: api.ProjectCommon{CraftType: "social.craftsky.feed.defs#future"}},
			},
			key: "project.common.craftType",
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			err := api.ValidatePostCreate(tc.req)
			var fe *api.FieldError
			if !errors.As(err, &fe) || fe.Code != "validation_failed" {
				t.Fatalf("want validation_failed, got %v", err)
			}
			if _, ok := fe.Fields[tc.key]; !ok {
				t.Fatalf("fields = %v, want %s", fe.Fields, tc.key)
			}
		})
	}
}

func TestValidatePostCreate_RejectsInvalidProjectMaterials(t *testing.T) {
	t.Parallel()

	cases := []struct {
		name      string
		materials []api.ProjectMaterial
		key       string
	}{
		{
			name:      "too many",
			materials: make([]api.ProjectMaterial, 11),
			key:       "project.common.materials",
		},
		{
			name:      "empty text",
			materials: []api.ProjectMaterial{{Text: "   "}},
			key:       "project.common.materials[0].text",
		},
		{
			name:      "too long",
			materials: []api.ProjectMaterial{{Text: strings.Repeat("a", 101)}},
			key:       "project.common.materials[0].text",
		},
		{
			name:      "multiline",
			materials: []api.ProjectMaterial{{Text: "linen\ncotton"}},
			key:       "project.common.materials[0].text",
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			err := api.ValidatePostCreate(api.PostCreateRequest{
				Text: "hi",
				Project: &api.Project{Common: api.ProjectCommon{
					CraftType: api.ProjectCraftTypeKnitting,
					Materials: tc.materials,
				}},
			})
			var fe *api.FieldError
			if !errors.As(err, &fe) || fe.Code != "validation_failed" {
				t.Fatalf("want validation_failed, got %v", err)
			}
			if _, ok := fe.Fields[tc.key]; !ok {
				t.Fatalf("fields = %v, want %s", fe.Fields, tc.key)
			}
		})
	}
}

func TestValidatePostCreate_RejectsProjectWithoutCraftType(t *testing.T) {
	t.Parallel()
	err := api.ValidatePostCreate(api.PostCreateRequest{
		Text:    "hi",
		Project: &api.Project{Common: api.ProjectCommon{}},
	})
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "validation_failed" {
		t.Fatalf("want validation_failed, got %v", err)
	}
	if _, ok := fe.Fields["project.common.craftType"]; !ok {
		t.Fatalf("fields = %v, want project.common.craftType", fe.Fields)
	}
}

func TestValidatePostCreate_RejectsTextOver2000Graphemes(t *testing.T) {
	t.Parallel()
	long := strings.Repeat("a", 2001)
	err := api.ValidatePostCreate(api.PostCreateRequest{Text: long})
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "validation_failed" {
		t.Fatalf("want validation_failed, got %v", err)
	}
}

func TestValidatePostCreate_AcceptsValidReply(t *testing.T) {
	t.Parallel()
	err := api.ValidatePostCreate(api.PostCreateRequest{
		Text: "hi",
		Reply: &api.ReplyRef{
			Root:   api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk1", CID: "bafy1"},
			Parent: api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk2", CID: "bafy2"},
		},
	})
	if err != nil {
		t.Fatalf("want nil, got %v", err)
	}
}

func TestValidatePostCreate_RejectsSponsoredReply(t *testing.T) {
	t.Parallel()
	err := api.ValidatePostCreate(api.PostCreateRequest{
		Text:      "hi",
		Sponsored: true,
		Reply: &api.ReplyRef{
			Root:   api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk1", CID: "bafy1"},
			Parent: api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk2", CID: "bafy2"},
		},
	})
	var fieldError *api.FieldError
	if !errors.As(err, &fieldError) || fieldError.Fields["sponsored"] == "" {
		t.Fatalf("error = %#v, want sponsored reply rejection", err)
	}
}

func TestDecodePostCreate_PreservesSelfDraftedPattern(t *testing.T) {
	t.Parallel()
	req, err := api.DecodePostCreate(strings.NewReader(`{"text":"project","sponsored":false,"project":{"common":{"craftType":"social.craftsky.feed.defs#knitting","pattern":{"selfDrafted":true}}}}`))
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if req.Project == nil || req.Project.Common.Pattern == nil || req.Project.Common.Pattern.SelfDrafted == nil || !*req.Project.Common.Pattern.SelfDrafted {
		t.Fatalf("project pattern = %#v, want selfDrafted true", req.Project)
	}
	record, err := json.Marshal(req.Project)
	if err != nil || !strings.Contains(string(record), `"selfDrafted":true`) {
		t.Fatalf("marshaled project = %s, err = %v", record, err)
	}
}

func TestValidatePostCreate_RejectsReplyWithBadURI(t *testing.T) {
	t.Parallel()
	err := api.ValidatePostCreate(api.PostCreateRequest{
		Text: "hi",
		Reply: &api.ReplyRef{
			Root:   api.StrongRef{URI: "not-a-uri", CID: "bafy1"},
			Parent: api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk2", CID: "bafy2"},
		},
	})
	var fe *api.FieldError
	if !errors.As(err, &fe) {
		t.Fatalf("want *FieldError, got %v", err)
	}
	if _, ok := fe.Fields["reply.root.uri"]; !ok {
		t.Errorf("expected reply.root.uri in fields, got %v", fe.Fields)
	}
}

func TestValidatePostCreate_RejectsReplyWithEmptyCID(t *testing.T) {
	t.Parallel()
	err := api.ValidatePostCreate(api.PostCreateRequest{
		Text: "hi",
		Reply: &api.ReplyRef{
			Root:   api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk1", CID: ""},
			Parent: api.StrongRef{URI: "at://did:plc:abc/social.craftsky.feed.post/rk2", CID: "bafy2"},
		},
	})
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "validation_failed" {
		t.Fatalf("want validation_failed, got %v", err)
	}
	if _, ok := fe.Fields["reply.root.cid"]; !ok {
		t.Errorf("expected reply.root.cid in fields, got %v", fe.Fields)
	}
}

func TestDecodeAndValidatePostCreate_AcceptsValidImagesPayload(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{
		"text":"hi",
		"sponsored":false,
		"images":[
			{
				"image":{"$type":"blob","ref":{"$link":"bafkimage"},"mimeType":"image/jpeg","size":253496},
				"alt":"project photo",
				"aspectRatio":{"width":919,"height":2000}
			}
		]
	}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if err := api.ValidatePostCreate(req); err != nil {
		t.Fatalf("ValidatePostCreate: %v", err)
	}
}

func TestDecodeAndValidatePostCreate_AcceptsImagesWithoutAltText(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{
		"text":"hi",
		"sponsored":false,
		"images":[
			{"image":{"$type":"blob","ref":{"$link":"bafkimage"},"mimeType":"image/jpeg","size":253496}},
			{"image":{"$type":"blob","ref":{"$link":"bafkimage2"},"mimeType":"image/png","size":123},"alt":""}
		]
	}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if err := api.ValidatePostCreate(req); err != nil {
		t.Fatalf("ValidatePostCreate: %v", err)
	}
}

func TestValidatePostCreate_ImageCountBoundary(t *testing.T) {
	t.Parallel()
	for _, count := range []int{8, 9} {
		t.Run(fmt.Sprintf("%d images", count), func(t *testing.T) {
			images := make([]string, count)
			for i := range images {
				images[i] = `{"image":{"$type":"blob","ref":{"$link":"bafkimage"},"mimeType":"image/jpeg","size":1}}`
			}
			req, err := api.DecodePostCreate(strings.NewReader(`{"text":"hi","sponsored":false,"images":[` + strings.Join(images, ",") + `]}`))
			if err != nil {
				t.Fatalf("DecodePostCreate: %v", err)
			}
			err = api.ValidatePostCreate(req)
			if count == 8 {
				if err != nil {
					t.Fatalf("eight images must be accepted: %v", err)
				}
				return
			}
			var fe *api.FieldError
			if !errors.As(err, &fe) || fe.Code != "validation_failed" || fe.Fields["images"] != "exceeds maximum of 8 entries" {
				t.Fatalf("want image count validation failure, got %v", err)
			}
		})
	}
}

func TestValidatePostCreate_UsesConfiguredImageCountLimit(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{
		"text":"hi",
		"sponsored":false,
		"images":[
			{"image":{"$type":"blob","ref":{"$link":"bafk1"},"mimeType":"image/jpeg","size":1},"alt":"1"},
			{"image":{"$type":"blob","ref":{"$link":"bafk2"},"mimeType":"image/jpeg","size":1},"alt":"2"}
		]
	}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	err = api.ValidatePostCreateWithLimits(req, api.MediaLimits{MaxPostImages: 1, MaxImageUploadBytes: api.DefaultMaxImageUploadBytes})
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "validation_failed" {
		t.Fatalf("want validation_failed, got %v", err)
	}
	if got := fe.Fields["images"]; got != "exceeds maximum of 1 entries" {
		t.Fatalf("images error = %q", got)
	}
}

func TestValidatePostCreate_RejectsImageBlobOutsideUploadPolicy(t *testing.T) {
	t.Parallel()
	for _, test := range []struct {
		name     string
		mimeType string
		size     int
		field    string
	}{
		{name: "unsupported MIME", mimeType: "image/gif", size: 1, field: "images[0].image.mimeType"},
		{name: "oversized", mimeType: "image/jpeg", size: 2_000_001, field: "images[0].image.size"},
	} {
		test := test
		t.Run(test.name, func(t *testing.T) {
			req, err := api.DecodePostCreate(strings.NewReader(fmt.Sprintf(`{
				"text":"hi",
				"sponsored":false,
				"images":[{"image":{"$type":"blob","ref":{"$link":"bafkimage"},"mimeType":%q,"size":%d}}]
			}`, test.mimeType, test.size)))
			if err != nil {
				t.Fatalf("DecodePostCreate: %v", err)
			}
			err = api.ValidatePostCreate(req)
			var fieldErr *api.FieldError
			if !errors.As(err, &fieldErr) || fieldErr.Fields[test.field] == "" {
				t.Fatalf("error = %#v, want field %q", err, test.field)
			}
		})
	}
}

func TestValidatePostCreate_RejectsMissingBlobOrInvalidAspectRatio(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{
		"text":"hi",
		"sponsored":false,
		"images":[
			{"alt":"missing blob"},
			{"image":{"$type":"blob","ref":{"$link":"bafk2"},"mimeType":"image/jpeg","size":1},"alt":"ok","aspectRatio":{"width":0,"height":10}},
			{"image":{"$type":"blob","ref":{"$link":"bafk3"},"mimeType":"image/jpeg","size":1},"alt":"ok","aspectRatio":{"width":10,"height":-1}}
		]
	}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	err = api.ValidatePostCreate(req)
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "validation_failed" {
		t.Fatalf("want validation_failed, got %v", err)
	}
	for _, key := range []string{"images[0].image", "images[1].aspectRatio.width", "images[2].aspectRatio.height"} {
		if _, ok := fe.Fields[key]; !ok {
			t.Fatalf("fields=%v, want key %q", fe.Fields, key)
		}
	}
}

func TestValidatePostCreate_RejectsImageWithMissingBlobMetadata(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{
		"text":"hi",
		"sponsored":false,
		"images":[
			{"image":{"$type":"blob","mimeType":"image/jpeg","size":1},"alt":"ok"},
			{"image":{"$type":"blob","ref":{},"mimeType":"image/jpeg","size":1},"alt":"ok"},
			{"image":{"$type":"blob","ref":{"$link":"bafk3"},"mimeType":"","size":1},"alt":"ok"},
			{"image":{"$type":"blob","ref":{"$link":"bafk4"},"mimeType":"image/jpeg","size":0},"alt":"ok"}
		]
	}`)
	req, err := api.DecodePostCreate(body)
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	err = api.ValidatePostCreate(req)
	var fe *api.FieldError
	if !errors.As(err, &fe) || fe.Code != "validation_failed" {
		t.Fatalf("want validation_failed, got %v", err)
	}
	for _, key := range []string{"images[0].image.ref", "images[1].image.ref.$link", "images[2].image.mimeType", "images[3].image.size"} {
		if _, ok := fe.Fields[key]; !ok {
			t.Fatalf("fields=%v, want key %q", fe.Fields, key)
		}
	}
}

func TestDecodePostCreate_RejectsVideoField(t *testing.T) {
	t.Parallel()
	body := strings.NewReader(`{"text":"hi","sponsored":false,"video":{"blob":"x"}}`)
	_, err := api.DecodePostCreate(body)
	var fe *api.FieldError
	if !errors.As(err, &fe) {
		t.Fatalf("want *FieldError, got %v", err)
	}
	if fe.Code != "unexpected_field" {
		t.Fatalf("code = %q, want unexpected_field", fe.Code)
	}
}

func TestDecodeAndValidatePostCreate_VideoProof(t *testing.T) {
	t.Parallel()
	const videoBlob = `{"$type":"blob","ref":{"$link":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},"mimeType":"video/mp4","size":300000000}`

	req, err := api.DecodePostCreate(strings.NewReader(`{
		"text":"video post",
		"sponsored":false,
		"embed":{"video":{"jobId":"job-1","blob":` + videoBlob + `,"alt":"Knitting in progress","aspectRatio":{"width":16,"height":9}}}
	}`))
	if err != nil {
		t.Fatalf("DecodePostCreate: %v", err)
	}
	if req.Embed == nil || req.Embed.Video == nil {
		t.Fatalf("embed = %+v, want video proof", req.Embed)
	}
	if req.Embed.Video.JobID != "job-1" || req.Embed.Video.Blob.MIMEType != "video/mp4" || req.Embed.Video.Blob.Size != 300_000_000 {
		t.Fatalf("video = %+v", req.Embed.Video)
	}
	if err := api.ValidatePostCreate(req); err != nil {
		t.Fatalf("ValidatePostCreate: %v", err)
	}

	tests := []struct {
		name  string
		body  string
		field string
	}{
		{name: "empty job ID", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"","blob":` + videoBlob + `}}}`, field: "embed.video.jobId"},
		{name: "noncanonical CID", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":{"$type":"blob","ref":{"$link":"not-a-cid"},"mimeType":"video/mp4","size":1}}}}`, field: "embed.video.blob.ref.$link"},
		{name: "wrong blob type", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":{"$type":"not-blob","ref":{"$link":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},"mimeType":"video/mp4","size":1}}}}`, field: "embed.video.blob.$type"},
		{name: "wrong MIME", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":{"$type":"blob","ref":{"$link":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},"mimeType":"video/webm","size":1}}}}`, field: "embed.video.blob.mimeType"},
		{name: "oversized", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":{"$type":"blob","ref":{"$link":"bafkreie3w2xq7u6rs5szu6vllsq5xh7y7uv3f6blql6uz4ep6txv6m4o6a"},"mimeType":"video/mp4","size":300000001}}}}`, field: "embed.video.blob.size"},
		{name: "alt too long", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":` + videoBlob + `,"alt":` + fmt.Sprintf("%q", strings.Repeat("a", 1001)) + `}}}`, field: "embed.video.alt"},
		{name: "invalid aspect ratio", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":` + videoBlob + `,"aspectRatio":{"width":0,"height":9}}}}`, field: "embed.video.aspectRatio.width"},
		{name: "with images", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":` + videoBlob + `}},"images":[{"image":{"$type":"blob","ref":{"$link":"bafkimage"},"mimeType":"image/jpeg","size":1}}]}`, field: "embed.video"},
		{name: "with quote", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":` + videoBlob + `},"quote":{"uri":"at://did:plc:abc/social.craftsky.feed.post/rk1","cid":"bafy1"}}}`, field: "embed"},
		{name: "with external", body: `{"text":"hi","sponsored":false,"embed":{"video":{"jobId":"job-1","blob":` + videoBlob + `},"external":{"uri":"https://example.com","title":"Example","description":""}}}`, field: "embed"},
		{name: "in reply", body: `{"text":"hi","sponsored":false,"reply":{"root":{"uri":"at://did:plc:abc/social.craftsky.feed.post/rk1","cid":"bafy1"},"parent":{"uri":"at://did:plc:abc/social.craftsky.feed.post/rk2","cid":"bafy2"}},"embed":{"video":{"jobId":"job-1","blob":` + videoBlob + `}}}`, field: "embed.video"},
	}

	for _, test := range tests {
		test := test
		t.Run(test.name, func(t *testing.T) {
			t.Parallel()
			req, err := api.DecodePostCreate(strings.NewReader(test.body))
			if err != nil {
				t.Fatalf("DecodePostCreate: %v", err)
			}
			err = api.ValidatePostCreate(req)
			var fieldErr *api.FieldError
			if !errors.As(err, &fieldErr) || fieldErr.Fields[test.field] == "" {
				t.Fatalf("error = %#v, want field %q", err, test.field)
			}
		})
	}
}

func TestValidateProjectExpansionWrites(t *testing.T) {
	phaseTwo := api.IsSupportedProjectCraftType("social.craftsky.feed.defs#spinning")
	for _, tc := range []struct {
		name, project string
		valid         bool
	}{
		{"Spinning primary", `{"common":{"craftType":"social.craftsky.feed.defs#spinning"},"details":{"$type":"social.craftsky.project.spinning#details","plyCount":2}}`, phaseTwo},
		{"Spinning additional", `{"common":{"craftType":"social.craftsky.feed.defs#knitting","additionalCrafts":[{"craftType":"social.craftsky.feed.defs#spinning"}]},"details":{"$type":"social.craftsky.project.knitting#details"}}`, phaseTwo},
		{"Spinning details on Knitting with Spinning additional", `{"common":{"craftType":"social.craftsky.feed.defs#knitting","additionalCrafts":[{"craftType":"social.craftsky.feed.defs#spinning"}]},"details":{"$type":"social.craftsky.project.spinning#details","plyCount":2}}`, false},
		{"Punch Needle primary", `{"common":{"craftType":"social.craftsky.feed.defs#punchNeedle"},"details":{"$type":"social.craftsky.project.punchNeedle#details","loopHeight":{"amount":"2","unit":"mm"}}}`, phaseTwo},
		{"six patterns", `{"common":{"craftType":"social.craftsky.feed.defs#sewing","patterns":[{"name":"A"},{"name":"B"},{"name":"C"},{"name":"D"},{"name":"E"},{"name":"F"}]}}`, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			req, err := api.DecodePostCreate(strings.NewReader(`{"text":"Project","sponsored":false,"project":` + tc.project + `}`))
			if err != nil {
				t.Fatal(err)
			}
			if err := api.ValidatePostCreate(req); (err == nil) != tc.valid {
				t.Fatalf("valid=%v error=%v", tc.valid, err)
			}
		})
	}
}
