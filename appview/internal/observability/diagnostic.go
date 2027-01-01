package observability

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"github.com/bluesky-social/indigo/atproto/atclient"
	"github.com/bluesky-social/indigo/atproto/identity"
	"log/slog"
	"net"
	"path/filepath"
	"reflect"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"syscall"

	smithyhttp "github.com/aws/smithy-go/transport/http"
	"github.com/getsentry/sentry-go"
	"github.com/jackc/pgx/v5/pgconn"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/federatedhttp"
	"social.craftsky/appview/internal/integrations/instagrammeta"
	"social.craftsky/appview/internal/integrations/revenuecat"
	lexiconschema "social.craftsky/appview/internal/lexicon/schema"
	"social.craftsky/appview/internal/linkpreview"
)

// DiagnosticCause contains selected error details, never an unknown error's
// rendered message. Ordinary errors deliberately carry no synthetic stack.
type DiagnosticCause struct {
	Type         string
	Message      string
	Code         string
	ProviderCode string `json:",omitempty"`
}

var sqlStatePattern = regexp.MustCompile(`^[0-9A-Z]{5}$`)

// DescribeError selects each cause independently. A public target does not
// establish that an exception's message is public.
func DescribeError(err error, eventCtx EventContext) []DiagnosticCause {
	nodes, omitted := boundedErrorNodes(err)
	causes := make([]DiagnosticCause, 0, len(nodes)+1)
	if omitted && len(nodes) >= 8 {
		nodes = nodes[:7]
	}
	for _, current := range nodes {
		cause := DiagnosticCause{Type: fmt.Sprintf("%T", current), Message: ClassifyError(current, eventCtx).Message}
		switch current := current.(type) {
		case *oauthRequestDiagnostic:
			cause = current.diagnosticCause()
		case *auth.OAuthLoginDiagnostic:
			cause.Message = current.DiagnosticMessage()
			if provider, ok := OAuthRequestFailure(current.Unwrap()).(*oauthRequestDiagnostic); ok {
				selected := provider.diagnosticCause()
				cause.Code, cause.ProviderCode = selected.Code, selected.ProviderCode
				cause.Message += "; " + selected.Message
			}
		case *auth.OAuthCallbackDiagnostic:
			cause.Message = current.DiagnosticMessage()
			if provider, ok := OAuthRequestFailure(current.Unwrap()).(*oauthRequestDiagnostic); ok {
				selected := provider.diagnosticCause()
				cause.Code, cause.ProviderCode = selected.Code, selected.ProviderCode
				cause.Message += "; " + selected.Message
			}
		case *lexiconschema.ValidationError:
			cause.Message = current.DiagnosticMessage()
		case *DiagnosticError:
			cause.Message = boundDiagnosticText(current.Message, 512)
		case *federatedhttp.Error:
			switch current.Kind {
			case federatedhttp.KindDestinationRejected, federatedhttp.KindRedirectRejected, federatedhttp.KindResponseTooLarge,
				federatedhttp.KindTimeout, federatedhttp.KindCanceled, federatedhttp.KindUpstreamFailure:
				cause.Message = "federated HTTP: " + string(current.Kind)
				switch current.Purpose {
				case federatedhttp.PurposeOAuthMetadata, federatedhttp.PurposeOAuthRequest, federatedhttp.PurposePDSJSON,
					federatedhttp.PurposePDSUpload, federatedhttp.PurposePDSVideo, federatedhttp.PurposePDSRepository,
					federatedhttp.PurposePDSRepositoryRepair:
					cause.Message = "federated HTTP " + string(current.Purpose) + ": " + string(current.Kind)
				}
			}
		case interface{ ReasonCode() string }:
			switch reason := current.ReasonCode(); reason {
			case "car_ambiguous_root", "car_malformed", "commit_invalid", "commit_wrong_did", "commit_wrong_root",
				"download_failed", "download_incomplete", "download_oversized", "mst_invalid", "registry_invalid",
				"repository_invalid", "scratch_unavailable", "signature_invalid", "signing_key_invalid",
				"source_changed", "source_invalid", "source_unavailable", "verification_budget_exceeded":
				cause.Message = "repository snapshot failure (" + reason + ")"
			}
		case syscall.Errno:
			switch current {
			case syscall.ECONNABORTED, syscall.ECONNREFUSED, syscall.ECONNRESET, syscall.EHOSTUNREACH, syscall.ENETUNREACH, syscall.EPIPE, syscall.ETIMEDOUT:
				cause.Message = current.Error()
			}
		case *revenuecat.ProviderError:
			cause.Message = current.DiagnosticMessage()
			if status := current.StatusCode(); status >= 100 && status <= 599 {
				cause.Code = strconv.Itoa(status)
				cause.Message += " (HTTP " + cause.Code + ")"
			}
		case *linkpreview.UpstreamError:
			cause.Message = "link preview upstream failed"
			if status := current.StatusCode(); status >= 100 && status <= 599 {
				cause.Code = strconv.Itoa(status)
				cause.Message += " (HTTP " + cause.Code + ")"
			}
		case *runtime.TypeAssertionError, *runtime.PanicNilError:
			cause.Message = sanitizeKnownDiagnosticText(current.Error())
		}
		if network, ok := current.(net.Error); ok && network.Timeout() {
			cause.Message = "network request timed out"
			message := network.Error()
			switch {
			case message == "net/http: timeout awaiting response headers", message == "http2: timeout awaiting response headers":
				cause.Message = "network request timed out awaiting response headers"
			case cause.Type == "*http.timeoutError" && strings.HasSuffix(message, " (Client.Timeout exceeded while awaiting headers)"):
				cause.Message = "HTTP client deadline reached before response headers"
			case cause.Type == "*http.timeoutError" && strings.HasSuffix(message, " (Client.Timeout or context cancellation while reading body)"):
				cause.Message = "HTTP client interrupted while reading the response body"
			case message == "net/http: TLS handshake timeout":
				cause.Message = "network request timed out during TLS handshake"
			}
		}
		if operation, ok := current.(*net.OpError); ok {
			switch operation.Op {
			case "dial", "read", "write":
				cause.Message += " (network operation=" + operation.Op + ")"
			}
		}
		if dns, ok := current.(*net.DNSError); ok {
			cause.Message = fmt.Sprintf("DNS lookup failed (not_found=%t timeout=%t temporary=%t)", dns.IsNotFound, dns.IsTimeout, dns.IsTemporary)
		}
		for _, sentinel := range []error{context.DeadlineExceeded, context.Canceled, identity.ErrHandleResolutionFailed, identity.ErrHandleNotFound, identity.ErrHandleMismatch, identity.ErrHandleNotDeclared, identity.ErrHandleReservedTLD, identity.ErrDIDNotFound, identity.ErrDIDResolutionFailed, identity.ErrKeyNotDeclared, identity.ErrInvalidHandle, auth.ErrRecordNotFound, auth.ErrAuthTokenInvalid, auth.ErrCraftskySessionNotFound, auth.ErrOAuthSessionNotFound, auth.ErrPDSSessionExpired, auth.ErrPDSLatestCommitMissingCID, auth.ErrCallbackAttemptInvalid, auth.ErrAuthRequestState, auth.ErrSessionVersionChanged, auth.ErrAuthRequestMetadataInvalid} {
			if sameDiagnosticError(current, sentinel) {
				cause.Message = sentinel.Error()
				break
			}
		}
		if pg, ok := current.(*pgconn.PgError); ok && sqlStatePattern.MatchString(pg.Code) {
			cause.Code = pg.Code
			cause.Message = "database error (SQLSTATE " + pg.Code + ")"
			// Match against pg_constraint by name without sending arbitrary database
			// identifiers, row details, or the statement to either diagnostics sink.
			if pg.Code == "23514" && pg.ConstraintName != "" {
				digest := sha256.Sum256([]byte(pg.ConstraintName))
				cause.Message += fmt.Sprintf(" (check=%x)", digest[:8])
			}
		}
		if upstream, ok := current.(*atclient.APIError); ok && upstream.StatusCode >= 100 && upstream.StatusCode <= 599 {
			cause.Code = strconv.Itoa(upstream.StatusCode)
			cause.Message = "PDS request failed (HTTP " + cause.Code + ")"
			if code := "pds." + upstream.Name; knownProviderDiagnosticCode(code) {
				cause.ProviderCode = code
				cause.Message += " " + code
			}
		}
		if message, status := identityHTTPDiagnostic(current); status != "" {
			cause.Message, cause.Code = message, status
		}
		if code, status := firebaseDiagnostic(current); code != "" || status != 0 {
			cause.ProviderCode = code
			cause.Message = "Firebase request failed"
			if status != 0 {
				cause.Code = strconv.Itoa(status)
				cause.Message += " (HTTP " + cause.Code + ")"
			}
			if code != "" {
				cause.Message += " " + code
				if status == 0 {
					cause.Message += " (HTTP response unavailable)"
				}
			}
		}
		if storage, ok := current.(*smithyhttp.ResponseError); ok && storage.Response != nil && storage.Response.Response != nil {
			status := storage.HTTPStatusCode()
			if status >= 100 && status <= 599 {
				cause.Code = strconv.Itoa(status)
				cause.Message = "Storage request failed (HTTP " + cause.Code + ")"
			}
		}
		if provider, ok := current.(*instagrammeta.ProviderError); ok {
			switch provider.Kind() {
			case instagrammeta.ProviderErrorTransient, instagrammeta.ProviderErrorAuthentication, instagrammeta.ProviderErrorRateLimited, instagrammeta.ProviderErrorNotFound, instagrammeta.ProviderErrorInvalidResponse, instagrammeta.ProviderErrorPermanent:
				cause.Message = "Instagram provider request failed (" + string(provider.Kind()) + ")"
			}
			if provider.StatusCode() >= 100 && provider.StatusCode() <= 599 {
				cause.Code = strconv.Itoa(provider.StatusCode())
			}
		}
		causes = append(causes, cause)
	}
	if omitted {
		causes = append(causes, DiagnosticCause{Type: "DiagnosticOmission", Message: "[OMITTED: cyclic or excess causes]"})
	}

	return causes
}

func diagnosticExceptions(causes []DiagnosticCause) []sentry.Exception {
	exceptions := make([]sentry.Exception, 0, len(causes))
	// Sentry orders the root cause first and the outer wrapper last.
	for i := len(causes) - 1; i >= 0; i-- {
		exceptions = append(exceptions, sentry.Exception{Type: causes[i].Type, Value: causes[i].Message})
	}
	return exceptions
}

// LogDiagnostic formats selected fields only. The supplied error is never
// handed to slog for automatic formatting.
func LogDiagnostic(ctx context.Context, logger *slog.Logger, input DiagnosticInput) {
	level := slog.LevelError
	if input.Context["result"] == "retry" || input.Context["result"] == "expected" || (input.Context["error_category"] == "validation" && input.Context["result"] == "quarantine") {
		level = slog.LevelWarn
	}
	logDiagnosticAt(ctx, logger, input, level)
}
func logDiagnosticAt(ctx context.Context, logger *slog.Logger, input DiagnosticInput, level slog.Level) {
	if logger == nil || input.Error == nil {
		return
	}
	if input.Workflow == nil {
		input.Workflow = RequestFailureWorkflow(ctx, input.Error)
	}
	causes := DescribeError(input.Error, input.Context)
	fields := withDiagnosticCorrelation(ctx, input.Context)
	addRequestDiagnosticRoute(ctx, fields)
	for key, value := range providerDiagnosticFields(causes) {
		fields[key] = value
	}
	attrs := eventContextSlogAttrs(SanitizeEventContext(fields))
	attrs = append(attrs, slog.Any("causes", causes))
	if selected := workflowForRequest(ctx, input.Workflow); selected != nil {
		attrs = append(attrs, slog.Any("diagnostic", workflowLogValue{selected}))
	}
	message := "operation failed"
	if input.Context["result"] == "quarantine" && input.Context["error_category"] == "validation" {
		var failure *lexiconschema.ValidationError
		if errors.As(input.Error, &failure) {
			message = failure.DiagnosticMessage()
		}
	}
	logger.Log(ctx, level, message, attrs...)
}

// The private adapter also keeps selection intact with an injected plain slog
// logger. Production's protected handler recognizes it before resolving it.
type workflowLogValue struct{ workflow WorkflowContext }

func (v workflowLogValue) LogValue() slog.Value {
	return slog.AnyValue(boundSelectedFields(v.workflow.diagnosticFields()))
}

// LogPanic preserves selected recovered detail and a recovery-time stack in
// local output even when no remote reporter exists.
func LogPanic(ctx context.Context, logger *slog.Logger, eventCtx EventContext, recovered any) {
	if logger == nil || recovered == nil {
		return
	}
	exceptions := diagnosticPanicExceptions(recovered, eventCtx)
	attrs := eventContextSlogAttrs(SanitizeEventContext(withDiagnosticCorrelation(ctx, eventCtx)))
	attrs = append(attrs, slog.Any("panic", panicLogRecord{Exceptions: exceptions}))
	message := "panic recovered"
	if eventCtx["component"] == "http" {
		message = "HTTP panic recovered"
	}
	logger.Log(ctx, slog.LevelError, message, attrs...)
}

func diagnosticPanicExceptions(recovered any, eventCtx EventContext) []sentry.Exception {
	exceptions := []sentry.Exception{{Type: fmt.Sprintf("%T", recovered), Value: "panic recovered"}}
	if err, ok := recovered.(error); ok {
		exceptions = diagnosticExceptions(DescribeError(err, eventCtx))
	}
	stack := sentry.NewStacktrace()
	if stack != nil {
		for i := range stack.Frames {
			frame := &stack.Frames[i]
			if frame.AbsPath != "" {
				frame.Filename = filepath.Base(frame.AbsPath)
				frame.AbsPath = ""
			}
		}
	}
	exceptions[len(exceptions)-1].Stacktrace = stack
	return exceptions
}

// Never delegate traversal to errors.Is/As: arbitrary cause graphs may cycle.
func sameDiagnosticError(a, b error) bool {
	return a != nil && b != nil && reflect.TypeOf(a).Comparable() && a == b
}
func boundedErrorNodes(root error) ([]error, bool) {
	pending := []error{root}
	nodes := make([]error, 0, 8)
	omitted := false
	for len(pending) > 0 && len(nodes) < 8 {
		current := pending[len(pending)-1]
		pending = pending[:len(pending)-1]
		if current == nil {
			continue
		}
		seen := false
		for _, previous := range nodes {
			if sameDiagnosticError(current, previous) {
				seen = true
				break
			}
		}
		if seen {
			omitted = true
			continue
		}
		nodes = append(nodes, current)
		switch wrapped := current.(type) {
		case interface{ Unwrap() []error }:
			children := wrapped.Unwrap()
			if len(children) > 8 {
				children = children[:8]
				omitted = true
			}
			for i := len(children) - 1; i >= 0; i-- {
				pending = append(pending, children[i])
			}
		case interface{ Unwrap() error }:
			pending = append(pending, wrapped.Unwrap())
		}
	}
	return nodes, omitted || len(pending) > 0
}

func diagnosticHasCause(err, target error) bool {
	nodes, _ := boundedErrorNodes(err)
	for _, node := range nodes {
		if sameDiagnosticError(node, target) {
			return true
		}
	}
	return false
}

// DiagnosticWorkflowAttr preserves the closed, bounded selection even for an
// injected plain logger. A private request cannot authorize public activity.
func DiagnosticWorkflowAttr(ctx context.Context, workflow WorkflowContext) slog.Attr {
	if selected := workflowForRequest(ctx, workflow); selected != nil {
		return slog.Any("diagnostic", workflowLogValue{selected})
	}
	return slog.Attr{}
}
