package app

import (
	"context"
	"testing"

	"social.craftsky/appview/internal/ingestion"
)

func TestDevRepositoryAllowlist(t *testing.T) {
	calls := 0
	handler, err := devRepositoryHandler("../../../dev/tap-repos.json", func(_ context.Context, claim ingestion.RepositoryClaim) (string, error) {
		if claim.DID != "did:plc:jt3cxdyrhjhrkpwzdvonheax" {
			t.Fatal("unexpected repository")
		}
		calls++
		return "handled", nil
	})
	if err != nil {
		t.Fatal(err)
	}
	for _, kind := range []ingestion.RepositoryJobKind{ingestion.RepositoryJobTapAddRepo, ingestion.RepositoryJobPDSReconcile} {
		claim := ingestion.RepositoryClaim{}
		claim.Kind = kind
		claim.DID = "did:plc:unlisted"
		if result, err := handler(t.Context(), claim); err != nil || result != "" {
			t.Fatalf("unlisted %s: %q %v", kind, result, err)
		}
		claim.DID = "did:plc:jt3cxdyrhjhrkpwzdvonheax"
		if result, err := handler(t.Context(), claim); err != nil || result != "handled" {
			t.Fatalf("listed %s: %q %v", kind, result, err)
		}
	}
	if calls != 2 {
		t.Fatalf("handled %d jobs", calls)
	}
}
