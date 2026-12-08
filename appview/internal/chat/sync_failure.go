package chat

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"syscall"
	"time"

	"github.com/bluesky-social/indigo/atproto/atclient"
	"github.com/bluesky-social/indigo/atproto/identity"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5/pgtype"
	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/chatdb"
	"social.craftsky/appview/internal/federatedhttp"
	"social.craftsky/appview/internal/ownerlifecycle"
)

const upstreamSyncReportAfter = 2 * time.Minute

type syncFailureEpisode struct {
	since    pgtype.Timestamptz
	reported bool
	outcome  string
}

func upstreamSyncFailureEpisode(state chatdb.ChatSyncState, err error, failedAt time.Time) syncFailureEpisode {
	if errors.Is(err, context.Canceled) {
		// A stopped worker has no new provider result. Resume the same streak.
		return syncFailureEpisode{since: state.UpstreamFailureSince, reported: state.UpstreamFailureReported, outcome: "error"}
	}
	if !transientSyncUpstreamFailure(err) {
		return syncFailureEpisode{outcome: "error"}
	}
	episode := syncFailureEpisode{since: state.UpstreamFailureSince, reported: state.UpstreamFailureReported, outcome: "retry"}
	if !episode.since.Valid {
		episode.since = dbTime(failedAt)
	}
	if !episode.reported && failedAt.Sub(episode.since.Time) >= upstreamSyncReportAfter {
		episode.reported = true
		episode.outcome = "exhausted"
	}
	return episode
}

// Check typed outbound failures only. A database timeout can implement the same
// timeout interface as an HTTP failure, and a joined error can include both.
func transientSyncUpstreamFailure(err error) bool {
	switch cause := err.(type) {
	case *auth.RateLimitError:
		return true
	case *atclient.APIError:
		return transientSyncHTTPStatus(cause.StatusCode)
	case interface{ UpstreamStatusCode() int }:
		if status := cause.UpstreamStatusCode(); status != 0 {
			return transientSyncHTTPStatus(status)
		}
		return transientSyncUpstreamFailure(errors.Unwrap(err))
	case *federatedhttp.Error:
		return cause.Kind == federatedhttp.KindTimeout ||
			cause.Kind == federatedhttp.KindUpstreamFailure && transientSyncHTTPTransport(cause.Cause)
	case *url.Error:
		var outbound *federatedhttp.Error
		if errors.As(cause.Err, &outbound) {
			return transientSyncUpstreamFailure(cause.Err)
		}
		return transientSyncHTTPTransport(cause)
	case interface{ Unwrap() []error }:
		hasUpstreamCause := false
		for _, inner := range cause.Unwrap() {
			// Indigo pairs these resolution markers with the underlying HTTP
			// error. Require a concrete transient cause in addition to a marker.
			if inner == identity.ErrDIDResolutionFailed || inner == identity.ErrHandleResolutionFailed {
				continue
			}
			if !transientSyncUpstreamFailure(inner) {
				return false
			}
			hasUpstreamCause = true
		}
		return hasUpstreamCause
	default:
		inner := errors.Unwrap(err)
		return inner != nil && transientSyncUpstreamFailure(inner)
	}
}

func transientSyncHTTPStatus(status int) bool {
	switch status {
	case http.StatusTooManyRequests, http.StatusBadGateway, http.StatusServiceUnavailable, http.StatusGatewayTimeout:
		return true
	default:
		return false
	}
}

func transientSyncHTTPTransport(err error) bool {
	var timeout interface{ Timeout() bool }
	return errors.Is(err, context.DeadlineExceeded) ||
		errors.As(err, &timeout) && timeout.Timeout() ||
		errors.Is(err, syscall.ECONNABORTED) || errors.Is(err, syscall.ECONNREFUSED) || errors.Is(err, syscall.ECONNRESET) ||
		errors.Is(err, syscall.EHOSTUNREACH) || errors.Is(err, syscall.ENETUNREACH) || errors.Is(err, syscall.EPIPE) || errors.Is(err, syscall.ETIMEDOUT)
}

func syncNeedsAuthorization(err error) bool {
	return errors.Is(err, auth.ErrNoUsableBackgroundSession) || errors.Is(err, auth.ErrPDSPermissionsRequired) ||
		errors.Is(err, auth.ErrPDSSessionExpired) || errors.Is(err, auth.ErrOAuthSessionNotFound)
}

func expectedSyncFailure(err error) bool {
	return errors.Is(err, context.Canceled) || syncNeedsAuthorization(err) ||
		errors.Is(err, ErrDisabled) || errors.Is(err, ErrRestricted) || errors.Is(err, ErrConnectionChanged) ||
		errors.Is(err, ownerlifecycle.ErrOwnerNotActive) || errors.Is(err, ownerlifecycle.ErrTerminalOwner)
}

func (worker *Synchronizer) reportSyncFailure(ctx context.Context, owner syntax.DID, err error) {
	if worker.observer == nil {
		return
	}
	var failure *syncFailure
	if !errors.As(err, &failure) {
		return
	}
	if failure.finalizationErr != nil {
		if expectedSyncFailure(failure.finalizationErr) {
			return
		}
		// Cancellation normally suppresses Sentry capture. The caller retains
		// both causes, but the diagnostic can still report the local failure.
		if errors.Is(err, context.Canceled) {
			err = failure.finalizationErr
		}
	} else if expectedSyncFailure(err) {
		return
	}
	worker.observer.ObservePrivateFailure(ctx, err, owner, "", "chat.sync", failure.stage, failure.outcome, failure.attempt)
}
