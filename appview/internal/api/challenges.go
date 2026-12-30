package api

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/challengecontent"
	"social.craftsky/appview/internal/challengedb"
	"social.craftsky/appview/internal/middleware"
	"social.craftsky/appview/internal/observability"
	"social.craftsky/appview/internal/projectcatalog"
)

var challengeSlug = regexp.MustCompile(`^[a-z0-9]+(-[a-z0-9]+)*$`)

type challengeCursor struct {
	Priority int32  `json:"priority"`
	Slug     string `json:"slug"`
}

func (c challengeCursor) encode() string {
	b, _ := json.Marshal(c)
	return base64.RawURLEncoding.EncodeToString(b)
}

func challengePage(raw string) (challengedb.ActiveChallengesParams, bool) {
	q, err := url.ParseQuery(raw)
	var p challengedb.ActiveChallengesParams
	if err != nil {
		return p, false
	}
	for k, v := range q {
		if len(v) != 1 || v[0] == "" || (k != "limit" && k != "cursor") {
			return p, false
		}
	}
	limit := 20
	if q.Has("limit") {
		limit, err = strconv.Atoi(q.Get("limit"))
		if err != nil || limit < 1 || limit > 20 {
			return p, false
		}
	}
	p.PageSize = int32(limit + 1)
	p.FirstPage = !q.Has("cursor")
	if !p.FirstPage {
		b, err := base64.RawURLEncoding.DecodeString(q.Get("cursor"))
		var c challengeCursor
		if err != nil || json.Unmarshal(b, &c) != nil || len(c.Slug) > 100 || !challengeSlug.MatchString(c.Slug) || c.encode() != q.Get("cursor") {
			return p, false
		}
		p.Priority, p.AfterSlug = c.Priority, c.Slug
	}
	return p, true
}

func ChallengesHandler(pool *pgxpool.Pool, clock func() time.Time, logger *slog.Logger) http.Handler {
	if logger == nil {
		logger = slog.Default()
	}
	if clock == nil {
		clock = time.Now
	}
	db := challengedb.New(pool)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		ctx := r.Context()
		fail := func(code int, key string) {
			envelope.WriteError(w, code, key, http.StatusText(code), middleware.GetRunID(ctx), nil)
		}
		failed := func(err error) {
			observability.ReportRequestFailure(ctx, err, "challenges.read", "store")
			fail(500, "internal_error")
		}
		// Emit at most one bounded warning per response. Never include raw
		// configuration, query parameters or viewer data.
		rejected := false
		defer func() {
			if rejected {
				logger.WarnContext(ctx, "challenge artwork rejected")
			}
		}()
		icon := func(raw string) *string {
			result := challengecontent.Icon(raw)
			if raw != "" && result == nil {
				rejected = true
			}
			return result
		}
		instant := clock().UTC()
		at := pgtype.Timestamptz{Time: instant, Valid: true}
		if slug := r.PathValue("slug"); slug != "" {
			if r.URL.RawQuery != "" {
				fail(400, "invalid_request")
				return
			}
			if len(slug) > 100 || !challengeSlug.MatchString(slug) {
				fail(404, "challenge_not_found")
				return
			}
			c, err := db.StartedChallenge(ctx, challengedb.StartedChallengeParams{Slug: slug, AsOf: at})
			if errors.Is(err, pgx.ErrNoRows) {
				fail(404, "challenge_not_found")
				return
			}
			if err != nil {
				failed(err)
				return
			}
			status := "active"
			if !instant.Before(c.EndsAt.Time) {
				status = "ended"
			}
			detail := map[string]any{
				"serverTime": instant, "slug": slug, "status": status,
				"hashtag": c.Hashtag, "name": c.Name, "shortName": c.ShortName,
				"startsAt": c.StartsAt.Time.UTC(), "endsAt": c.EndsAt.Time.UTC(),
				"crafts": c.Crafts, "maxEntriesPerPerson": c.MaxEntriesPerPerson,
				"displayPriority": c.DisplayPriority, "iconSvg": icon(c.IconSvg.String),
			}
			for key, raw := range map[string]string{"description": c.Description, "rules": c.Rules, "terms": c.Terms, "prizes": c.Prizes} {
				runs, preview := challengecontent.Markdown(raw)
				if preview != "" {
					detail[key] = runs
					if key == "description" {
						detail["summary"] = preview
					}
				}
			}
			if cover := challengecontent.PublicURL(c.CoverImageUrl.String); cover != "" {
				detail["coverImageUrl"] = cover
			} else if c.CoverImageUrl.String != "" {
				rejected = true
			}
			writeJSON(w, 200, detail)
			return
		}
		p, ok := challengePage(r.URL.RawQuery)
		if !ok {
			fail(400, "invalid_request")
			return
		}
		p.AsOf = at
		p.Selected = []string{}
		if r.URL.Path == "/v1/challenges" {
			viewer, ok := middleware.GetDID(ctx)
			if !ok {
				fail(401, "unauthorized")
				return
			}
			crafts, err := db.ChallengeProfile(ctx, viewer.String())
			if err != nil && !errors.Is(err, pgx.ErrNoRows) {
				failed(err)
				return
			}
			// Older profiles may carry full craft tokens. Keep unsupported
			// preferences nonempty so they cannot opt a viewer into every craft.
			for _, value := range crafts {
				if token, err := CanonicalCraftType(value); err == nil {
					if craft, ok := projectcatalog.Craft(token); ok {
						value = craft.ProfileID
					}
				}
				p.Selected = append(p.Selected, value)
			}
		}
		rows, err := db.ActiveChallenges(ctx, p)
		if err != nil {
			failed(err)
			return
		}
		result := map[string]any{"serverTime": instant}
		if len(rows) == int(p.PageSize) {
			rows = rows[:len(rows)-1]
			last := rows[len(rows)-1]
			result["cursor"] = challengeCursor{last.DisplayPriority, last.Slug}.encode()
		}
		items := make([]map[string]any, 0, len(rows))
		for _, c := range rows {
			items = append(items, map[string]any{"slug": c.Slug, "shortName": c.ShortName, "endsAt": c.EndsAt.Time.UTC(), "displayPriority": c.DisplayPriority, "iconSvg": icon(c.IconSvg.String)})
		}
		result["items"] = items
		writeJSON(w, 200, result)
	})
}
