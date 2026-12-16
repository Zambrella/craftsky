package api_test

import (
	"errors"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"social.craftsky/appview/internal/api"
	"social.craftsky/appview/internal/moderation"
	"social.craftsky/appview/internal/testdb"
)

func TestStandaloneFeedbackRejectsInvalidMessages(t *testing.T) {
	h := api.PublicReportHandler(nil, nil, nil, "feedback")
	for _, body := range []string{
		`{"reasonType":"feedback","details":" "}`,
		`{"reasonType":"spam","details":"test"}`,
		`{"reasonType":"childSafety","details":"test","subjectDid":"did:plc:alice"}`,
		`{"reasonType":"bug","details":"` + strings.Repeat("x", 1001) + `"}`,
	} {
		w := httptest.NewRecorder()
		h.ServeHTTP(w, httptest.NewRequest("POST", "/v1/public/feedback/reports", strings.NewReader(body)))
		if w.Code != 400 {
			t.Fatal(w.Code)
		}
	}
}

func TestStandaloneFeedbackCases(t *testing.T) {
	pool := testdb.WithMigratedSchema(t)
	cases := moderation.NewStore(pool)
	h := api.PublicReportHandler(nil, nil, api.NewReportStore(pool, cases), "feedback")
	for _, kind := range []string{"childSafety", "childSafety", "safetyConcern", "bug", "feedback"} {
		w := httptest.NewRecorder()
		req := httptest.NewRequest("POST", "/v1/public/feedback/reports", strings.NewReader(`{"reasonType":"`+kind+`","details":"  private canary  "}`))
		h.ServeHTTP(w, req)
		if w.Code != 201 || strings.Contains(w.Body.String(), "canary") {
			t.Fatalf("%d %s", w.Code, w.Body)
		}
	}
	page, err := cases.Queue(t.Context(), moderation.QueueFilter{SubjectType: "feedback"})
	if err != nil || len(page.Items) != 5 {
		t.Fatalf("queue: %v %v", page, err)
	}
	for _, item := range page.Items {
		detail, err := cases.AdminDetail(t.Context(), item.CaseReference)
		if err != nil || detail.OwnerDID != "" || len(detail.Reports) != 1 || detail.Reports[0].Details != "private canary" || detail.Reports[0].ReporterDID != "" {
			t.Fatalf("invalid feedback detail: %v", err)
		}
		ref, err := moderation.ParseCaseReference(item.CaseReference)
		if err != nil {
			t.Fatal(err)
		}
		service := moderation.NewService(cases, &api.ModerationStore{}, time.Now)
		command := moderation.TrustedCommand{
			CaseID: ref.UUID(), SourceSystem: "console", ActorID: "moderator", ReplayID: item.CaseReference, SourceDID: "did:plc:moderator",
			Decision: moderation.Decision{
				Disposition: moderation.DispositionViolation, Reason: moderation.ReasonSpam, Evidence: "test",
				Consequences: []moderation.EffectType{moderation.EffectStrike},
			},
		}
		if _, err = service.ResolveCase(t.Context(), command); !errors.Is(err, moderation.ErrInvalidDecision) {
			t.Fatalf("penalty: %v", err)
		}
		command.Decision = moderation.Decision{Disposition: moderation.DispositionNoAction}
		if _, err = service.ResolveCase(t.Context(), command); err != nil {
			t.Fatal(err)
		}
	}
}
