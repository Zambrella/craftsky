package api

import (
	"context"
	"errors"
	"log/slog"

	lexiconschema "social.craftsky/appview/internal/lexicon/schema"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
)

func logProjectValidationFailure(ctx context.Context, logger *slog.Logger, err error, operation string, status int, code string) {
	var failure *lexiconschema.ProjectValidationError
	if !errors.As(err, &failure) {
		return
	}
	did, _ := middleware.GetDID(ctx)
	observability.LogDiagnostic(ctx, logger, observability.DiagnosticInput{
		Error: failure,
		Context: observability.EventContext{
			"component": "api", "operation": operation, "failure_stage": "validation",
			"result": "expected", "error_category": "validation", "http_status": status,
			"api_error_code": code, "failure_reason": failure.Field + "." + failure.Rule,
		},
		Workflow: observability.PrivateFailureContext(failure, did, ""),
	})
}
