package api

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"time"

	"github.com/bluesky-social/indigo/atproto/atclient"
	"github.com/bluesky-social/indigo/atproto/auth/oauth"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/google/uuid"
	"github.com/ipfs/go-cid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"

	"social.craftsky/appview/internal/auth"
	"social.craftsky/appview/internal/blueskycrosspostdb"
	"social.craftsky/appview/internal/imagesafety"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/ownerlifecycle"
	"social.craftsky/appview/internal/pdscommands"
)

const (
	blueskyInFlight    = "in_flight"
	blueskyPosted      = "posted"
	blueskyFailed      = "failed"
	blueskyUnconfirmed = "unconfirmed"
	blueskySettleTime  = 3 * time.Second
)

type BlueskyCrossPostResult struct {
	Status string `json:"status"`
	Reason string `json:"reason,omitempty"`
}

type BlueskyCrossPostReservation struct {
	CommandID   uuid.UUID
	Token       uuid.UUID
	Deadline    time.Time
	Accepted    pdscommands.AuthoritativeRecord
	unavailable bool
}

type BlueskyCrossPostAttempt struct {
	Owner           syntax.DID
	OwnerGeneration int64
	SessionID       string
	OperationKey    uuid.UUID
	Reservation     BlueskyCrossPostReservation
	Intent          BlueskyCrossPostIntent
}

type ProjectBlueskyCrossPoster interface {
	Reserve(context.Context, pgx.Tx, uuid.UUID, pdscommands.AuthoritativeRecord) (BlueskyCrossPostReservation, error)
	Publish(context.Context, BlueskyCrossPostAttempt) BlueskyCrossPostResult
}

type blueskyCapabilitySession interface {
	WithCapabilityEffect(context.Context, []ownerlifecycle.ExpectedOwner, syntax.DID, string, []string, auth.OAuthSessionOperation) error
}

type ProjectBlueskyService struct {
	receipts  *blueskycrosspostdb.Queries
	owners    *ownerlifecycle.Store
	sessions  blueskyCapabilitySession
	newClient func(*oauth.ClientSession) (*atclient.APIClient, error)
	covers    imagesafety.BlobFetcher
	blobs     BlobEffectFactory
	timeout   time.Duration
}

func NewProjectBlueskyService(pool *pgxpool.Pool, owners *ownerlifecycle.Store, sessions *auth.OAuthSessionCoordinator, client *http.Client, timeout time.Duration, covers imagesafety.BlobFetcher, blobs BlobEffectFactory) *ProjectBlueskyService {
	return &ProjectBlueskyService{receipts: blueskycrosspostdb.New(pool), owners: owners, sessions: sessions, timeout: timeout, covers: covers, blobs: blobs,
		newClient: func(session *oauth.ClientSession) (*atclient.APIClient, error) {
			return auth.CapabilityAPIClient(session, client)
		},
	}
}

func projectBlueskyCommandResult(ctx context.Context, primary pdscommands.CommandResult, bluesky ProjectBlueskyCrossPoster, attempt BlueskyCrossPostAttempt) pdscommands.CommandResult {
	// Only the accepting request holds the single-use reservation. If local
	// indexing lags, settle the share now and preserve the primary 202. A
	// later ready replay reads the receipt without dispatching again.
	if primary.State != pdscommands.CommandAccepted && !(primary.AcceptedPendingIndex && attempt.Reservation.Token != uuid.Nil) {
		return primary
	}
	result := BlueskyCrossPostResult{Status: blueskyFailed}
	if attempt.Reservation.unavailable {
		result.Status = blueskyUnconfirmed
	} else if bluesky != nil {
		ctx = observability.WithPrivateDiagnosticContext(ctx, attempt.Owner, "")
		result = bluesky.Publish(ctx, attempt)
	}
	if primary.AcceptedPendingIndex {
		return primary
	}
	if result.Status == blueskyInFlight {
		return pdscommands.CommandResult{TerminalResult: pdscommands.TerminalResult{State: pdscommands.CommandAmbiguous}, RetryAfterSeconds: 1}
	}
	var body map[string]json.RawMessage
	if err := json.Unmarshal(primary.ResponseBody, &body); err != nil || body == nil {
		return primary
	}
	body["blueskyCrossPost"], _ = json.Marshal(result)
	primary.ResponseBody, _ = json.Marshal(body)
	return primary
}

func reserveProjectBluesky(ctx context.Context, tx pgx.Tx, service ProjectBlueskyCrossPoster, command pdscommands.PreparedCommand, record pdscommands.AuthoritativeRecord) BlueskyCrossPostReservation {
	var reservation BlueskyCrossPostReservation
	// A receipt error cannot abort the primary acceptance transaction. A
	// replay without a stored receipt only observes an unconfirmed share.
	err := pgx.BeginFunc(ctx, tx, func(savepoint pgx.Tx) error {
		var err error
		reservation, err = service.Reserve(ctx, savepoint, command.ID, record)
		return err
	})
	if err != nil {
		ctx = observability.WithPrivateDiagnosticContext(ctx, record.URI.Authority().DID(), "")
		observability.ReportRequestFailure(ctx, err, "project.bluesky_cross_post", "receipt_reserve")
		return BlueskyCrossPostReservation{unavailable: true}
	}
	return reservation
}

// Reserve joins the primary result transaction. Only its committing invocation
// receives the token and accepted record. Observers can never resume dispatch.
func (service *ProjectBlueskyService) Reserve(ctx context.Context, tx pgx.Tx, id uuid.UUID, record pdscommands.AuthoritativeRecord) (BlueskyCrossPostReservation, error) {
	token := uuid.New()
	deadline, err := service.receipts.WithTx(tx).ReserveBlueskyCrossPost(ctx, blueskycrosspostdb.ReserveBlueskyCrossPostParams{
		CommandID: id, ReservationToken: token, TimeoutSeconds: (service.timeout + blueskySettleTime).Seconds(),
	})
	if errors.Is(err, pgx.ErrNoRows) {
		return BlueskyCrossPostReservation{}, nil
	}
	if err != nil {
		return BlueskyCrossPostReservation{}, err
	}
	return BlueskyCrossPostReservation{CommandID: id, Token: token, Deadline: deadline.Time, Accepted: record}, nil
}

func (service *ProjectBlueskyService) Publish(ctx context.Context, attempt BlueskyCrossPostAttempt) BlueskyCrossPostResult {
	if attempt.Reservation.Token == uuid.Nil || !time.Now().Before(attempt.Reservation.Deadline) {
		return service.observe(ctx, attempt)
	}
	writeCtx, cancel := context.WithDeadline(ctx, attempt.Reservation.Deadline.Add(-blueskySettleTime))
	defer cancel()
	result := service.dispatch(writeCtx, attempt)
	settleCtx, settleCancel := context.WithTimeout(context.WithoutCancel(ctx), blueskySettleTime)
	defer settleCancel()
	owner := ownerlifecycle.ExpectedOwner{Owner: attempt.Owner, Generation: attempt.OwnerGeneration}
	err := service.owners.WithActiveEffects(settleCtx, []ownerlifecycle.ExpectedOwner{owner}, func(ctx context.Context) error {
		return service.owners.WithEffectTransaction(ctx, func(tx pgx.Tx) error {
			return service.receipts.WithTx(tx).SettleBlueskyCrossPost(ctx, blueskycrosspostdb.SettleBlueskyCrossPostParams{
				CommandID: attempt.Reservation.CommandID, ReservationToken: attempt.Reservation.Token,
				Status: result.Status, Reason: pgtype.Text{String: result.Reason, Valid: result.Reason != ""},
			})
		})
	})
	observability.ReportRequestFailure(settleCtx, err, "project.bluesky_cross_post", "receipt_finalize")
	return result
}

func (service *ProjectBlueskyService) observe(ctx context.Context, attempt BlueskyCrossPostAttempt) BlueskyCrossPostResult {
	result, err := service.receipts.ObserveBlueskyCrossPost(ctx, blueskycrosspostdb.ObserveBlueskyCrossPostParams{
		OwnerDid: attempt.Owner.String(), OwnerGeneration: attempt.OwnerGeneration, OperationKey: attempt.OperationKey,
	})
	if err != nil {
		if !errors.Is(err, pgx.ErrNoRows) {
			observability.ReportRequestFailure(ctx, err, "project.bluesky_cross_post", "receipt_read")
		}
		return BlueskyCrossPostResult{Status: blueskyUnconfirmed}
	}
	return BlueskyCrossPostResult{Status: result.Status, Reason: result.Reason.String}
}

var errBlueskyProjectRestricted = errors.New("project is restricted for Bluesky sharing")

func (service *ProjectBlueskyService) dispatch(ctx context.Context, attempt BlueskyCrossPostAttempt) BlueskyCrossPostResult {
	card, err := blueskyProjectCard(attempt.Owner, attempt.Reservation.Accepted)
	if err != nil {
		observability.ReportRequestFailure(ctx, err, "project.bluesky_cross_post", "card")
		return BlueskyCrossPostResult{Status: blueskyFailed}
	}
	owner := ownerlifecycle.ExpectedOwner{Owner: attempt.Owner, Generation: attempt.OwnerGeneration}
	if card.Source != nil {
		service.prepareThumbnail(ctx, attempt, owner, &card)
	}
	var invoked, sent, accepted bool
	var dispatchErr error
	err = service.sessions.WithCapabilityEffect(ctx, []ownerlifecycle.ExpectedOwner{owner}, attempt.Owner, attempt.SessionID,
		[]string{auth.BlueskyPostCreateScope}, func(ctx context.Context, session *oauth.ClientSession) error {
			// The session coordinator can re-enter this callback if its own row
			// version changes. Keep this invocation's authority single-use.
			if invoked {
				return dispatchErr
			}
			return service.owners.WithPostPublicationFence(ctx, attempt.Reservation.Accepted.URI, func(ctx context.Context) error {
				client, err := service.newClient(session)
				if err != nil {
					return err
				}
				createdAt := time.Now()
				record, err := card.record(attempt.Intent, createdAt)
				if err != nil {
					return err
				}
				httpClient := *client.Client
				httpClient.Transport = service.policyTransport(httpClient.Transport, attempt, card, createdAt, func() { sent = true })
				client.Client = &httpClient
				invoked = true
				dispatchErr = createBlueskyRecord(ctx, client, attempt.Owner, record)
				accepted = dispatchErr == nil
				return dispatchErr
			})
		})
	if accepted {
		observability.ReportRequestFailure(ctx, err, "project.bluesky_cross_post", "authorization_finalize")
		return BlueskyCrossPostResult{Status: blueskyPosted}
	}
	var provider *atclient.APIError
	switch {
	case errors.Is(err, errBlueskyProjectRestricted):
		return reportBlueskyDenial(ctx, err, "visibility_policy", "project_restricted")
	case errors.Is(err, auth.ErrPDSPermissionsRequired), errors.Is(err, auth.ErrPDSSessionExpired), errors.Is(err, auth.ErrOAuthSessionNotFound):
		return reportBlueskyDenial(ctx, err, "permission", "permission_required")
	case errors.As(dispatchErr, &provider) && provider.StatusCode >= 400 && provider.StatusCode < 500 && provider.StatusCode != http.StatusRequestTimeout:
		observability.ReportRequestFailure(ctx, dispatchErr, "project.bluesky_cross_post", "provider_rejected")
		return BlueskyCrossPostResult{Status: blueskyFailed, Reason: "provider_rejected"}
	case !sent:
		observability.ReportRequestFailure(ctx, err, "project.bluesky_cross_post", "dispatch_preparation")
		return BlueskyCrossPostResult{Status: blueskyFailed}
	default:
		if err == nil || !errors.Is(err, dispatchErr) {
			err = errors.Join(err, dispatchErr)
		}
		observability.ReportRequestFailure(ctx, err, "project.bluesky_cross_post", "dispatch_unconfirmed")
		return BlueskyCrossPostResult{Status: blueskyUnconfirmed}
	}
}

func reportBlueskyDenial(ctx context.Context, err error, stage, reason string) BlueskyCrossPostResult {
	observability.ReportRequestDiagnostic(ctx, observability.DiagnosticInput{
		Error: err,
		Context: observability.EventContext{
			"component": "api", "operation": "project.bluesky_cross_post", "failure_stage": stage,
			"failure_reason": reason, "result": "expected",
		},
	})
	return BlueskyCrossPostResult{Status: blueskyFailed, Reason: reason}
}

type blueskyRoundTripper func(*http.Request) (*http.Response, error)

func (transport blueskyRoundTripper) RoundTrip(request *http.Request) (*http.Response, error) {
	return transport(request)
}

func (service *ProjectBlueskyService) coverPolicy(ctx context.Context, attempt BlueskyCrossPostAttempt, card acceptedBlueskyProject) (bool, error) {
	var allowed, coverRestricted bool
	err := service.owners.WithEffectTransaction(ctx, func(tx pgx.Tx) error {
		// Guest opt-out controls access to the CraftSky link. The author's
		// explicit Bluesky share can point to a project that requires sign-in.
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM (SELECT $1::text AS did,$2::text AS uri) p
				WHERE EXISTS (SELECT 1 FROM craftsky_profiles cp WHERE cp.did=p.did `+publicOwnerBasePredicate+`)
				`+postOwnerModerationPredicate+postUnwarnedPredicate+`),
				EXISTS (SELECT 1 FROM image_scan_results WHERE blob_cid IN ($3,$4) AND state='match')`,
			attempt.Owner, attempt.Reservation.Accepted.URI, card.CoverCID, card.ThumbnailCID).Scan(&allowed, &coverRestricted)
	})
	if err == nil && !allowed {
		err = errBlueskyProjectRestricted
	}
	return coverRestricted, err
}

// Run the policy at the resource request boundary, including any request made
// after a pre-write authentication challenge. The transaction closes before
// the HTTP transport sends the record.
func (service *ProjectBlueskyService) policyTransport(base http.RoundTripper, attempt BlueskyCrossPostAttempt, card acceptedBlueskyProject, createdAt time.Time, onDispatch func()) http.RoundTripper {
	if base == nil {
		base = http.DefaultTransport
	}
	return blueskyRoundTripper(func(request *http.Request) (*http.Response, error) {
		coverRestricted, err := service.coverPolicy(request.Context(), attempt, card)
		if err != nil {
			_ = request.Body.Close()
			return nil, err
		}
		if coverRestricted {
			_ = request.Body.Close()
			withoutCover := card
			withoutCover.Cover = nil
			record, err := withoutCover.record(attempt.Intent, createdAt)
			if err != nil {
				return nil, err
			}
			raw, err := json.Marshal(blueskyCreateBody(attempt.Owner, record))
			if err != nil {
				return nil, err
			}
			request = request.Clone(request.Context())
			request.Body = io.NopCloser(bytes.NewReader(raw))
			request.ContentLength = int64(len(raw))
			request.GetBody = nil
		}
		onDispatch()
		return base.RoundTrip(request)
	})
}

func blueskyCreateBody(owner syntax.DID, record map[string]any) map[string]any {
	return map[string]any{"repo": owner, "collection": BlueskyPostCollection, "record": record}
}

func createBlueskyRecord(ctx context.Context, client *atclient.APIClient, owner syntax.DID, record map[string]any) error {
	var receipt struct {
		URI string `json:"uri"`
		CID string `json:"cid"`
	}
	err := client.Post(ctx, "com.atproto.repo.createRecord", blueskyCreateBody(owner, record), &receipt)
	if err != nil {
		return err
	}
	uri, uriErr := syntax.ParseATURI(receipt.URI)
	_, keyErr := syntax.ParseTID(uri.RecordKey().String())
	parsedCID, cidErr := cid.Parse(receipt.CID)
	if uriErr != nil || uri.Authority().DID() != owner || uri.Collection() != BlueskyPostCollection ||
		keyErr != nil || receipt.URI != "at://"+owner.String()+"/"+BlueskyPostCollection+"/"+uri.RecordKey().String() ||
		cidErr != nil || parsedCID.String() != receipt.CID {
		return errors.New("unusable receipt from Bluesky create")
	}
	return nil
}
