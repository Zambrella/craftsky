package api

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"social.craftsky/appview/internal/api/envelope"
	"social.craftsky/appview/internal/business"
	"social.craftsky/appview/internal/observability"
)

type PublicAccountTypeReader interface {
	AccountTypeBatchReader
	ReadAccountType(context.Context, syntax.DID) (business.AccountType, error)
}

type PublicPageStore struct {
	accountTypes PublicAccountTypeReader
	pool         *pgxpool.Pool
	posts        *PostStore
	resolver     HandleResolver
}

func NewPublicPageStore(pool *pgxpool.Pool, posts *PostStore, resolver HandleResolver, accountTypes PublicAccountTypeReader) *PublicPageStore {
	return &PublicPageStore{pool: pool, posts: posts, resolver: resolver, accountTypes: accountTypes}
}

// Membership, active lifecycle, account moderation and suspension are checked
// for every anonymous resource, including author feeds and post detail.
var publicOwnerBasePredicate = `
 AND appview_owner_is_active(cp.did)
 AND NOT EXISTS (SELECT 1 FROM moderation_account_standings standing WHERE standing.owner_did=cp.did AND standing.effective_suspended)
 ` + strings.ReplaceAll(profileVisibleModerationPredicate, "('hide', 'takedown')", "('hide', 'takedown', 'warn')")

var publicOwnerPredicate = publicOwnerBasePredicate + `
 AND bp.guest_visibility_hidden IS NOT TRUE
`

func (s *PublicPageStore) publicProfileBase(ctx context.Context, did syntax.DID) (*PublicProfile, error) {
	row, err := publicProfileRow(ctx, s.pool, did)
	if err != nil {
		return nil, err
	}
	return s.buildPublicProfile(ctx, did, row)
}

func publicProfileRow(ctx context.Context, db profileReader, did syntax.DID) (*ProfileRow, error) {
	var row ProfileRow
	err := db.QueryRow(ctx, `
 SELECT cp.did,cp.crafts,cp.created_at,bp.display_name,bp.description,bp.pronouns,
 bp.avatar_cid,bp.avatar_mime,bp.banner_cid,bp.banner_mime
 FROM craftsky_profiles cp LEFT JOIN effective_profiles bp ON bp.did=cp.did
 WHERE cp.did=$1 `+publicOwnerPredicate, did).Scan(&row.DID, &row.Crafts, &row.CreatedAt, &row.DisplayName, &row.Description, &row.Pronouns, &row.AvatarCID, &row.AvatarMime, &row.BannerCID, &row.BannerMime)
	if errors.Is(err, pgx.ErrNoRows) {
		// A known opt-out may offer sign-in, but other public-policy exclusions
		// remain indistinguishable from unavailable.
		var optedOut bool
		if err := db.QueryRow(ctx, `SELECT EXISTS(
			SELECT 1 FROM craftsky_profiles cp LEFT JOIN effective_profiles bp ON bp.did=cp.did
			WHERE cp.did=$1 `+publicOwnerBasePredicate+`
			AND bp.guest_visibility_hidden IS TRUE
		)`, did).Scan(&optedOut); err != nil {
			return nil, err
		}
		if optedOut {
			return nil, ErrPublicAuthenticationRequired
		}
		return nil, ErrProfileNotFound
	}
	if err != nil {
		return nil, observability.WrapError("load public profile", err)
	}
	return &row, nil
}

func (s *PublicPageStore) buildPublicProfile(ctx context.Context, did syntax.DID, row *ProfileRow) (*PublicProfile, error) {
	handle, err := s.resolver.ResolveHandle(ctx, did)
	if err != nil {
		return nil, observability.WrapError("resolve public profile handle", err)
	}
	accountType, err := s.accountTypes.ReadAccountType(ctx, did)
	if err != nil {
		return nil, observability.WrapError("load public profile account type", err)
	}
	out := &PublicProfile{CreatedAt: row.CreatedAt, PublicAuthor: PublicAuthor{DID: did, Handle: handle, DisplayName: row.DisplayName, Business: accountType == business.AccountTypeBusiness, AccountType: accountType}, Description: row.Description, Pronouns: row.Pronouns, Crafts: nonNilStrings(row.Crafts), Links: []PublicLink{}}
	// Profile indexing promotes each cleared image into its serving columns,
	// preserving the last cleared image while replacements are scanned. Profile
	// images do not use the record-level image_subject_states used for posts.
	if v := synthBlobURL("avatar", row.DID, row.AvatarCID, row.AvatarMime); v != "" {
		out.Avatar = &v
	}
	if v := synthBlobURL("banner", row.DID, row.BannerCID, row.BannerMime); v != "" {
		out.Banner = &v

	}
	customisation, err := NewProfileCustomisationStore(s.pool).Read(ctx, did)
	if err != nil {
		return nil, observability.WrapError("load public profile customisation", err)
	}
	out.Customisation = &customisation
	return out, nil
}

// Post and quote authors share the profile visibility gate and presentation,
// but never need profile links, activity counts or business event queries.
func (s *PublicPageStore) PublicProfile(ctx context.Context, did syntax.DID) (*PublicProfile, error) {
	tx, err := s.pool.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx)
	row, err := publicProfileRow(ctx, tx, did)
	if err != nil {
		return nil, err
	}
	links, _, err := readProfileLinks(ctx, tx, did, "")
	if err != nil {
		return nil, observability.WrapError("load public profile links", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, err
	}
	out, err := s.buildPublicProfile(ctx, did, row)
	if err != nil {
		return nil, err
	}
	if err := s.publicProfileCounts(ctx, did, out); err != nil {
		return nil, observability.WrapError("count public profile activity", err)
	}
	if reader, ok := s.accountTypes.(BusinessProfileReader); ok && out.AccountType == business.AccountTypeBusiness {
		profile, err := reader.ReadEligibleProfile(ctx, did)
		if err != nil {
			return nil, observability.WrapError("load public business profile", err)
		}
		out.BusinessProfile = BuildBusinessProfileResponse(did, profile)
		upcoming, err := reader.HasUpcomingEvents(ctx, did, time.Now().UTC())
		if err != nil {
			return nil, observability.WrapError("check public business events", err)
		}
		out.HasUpcomingEvents = upcoming
	}
	for _, link := range links {
		out.Links = append(out.Links, PublicLink{URL: link.URL, Title: link.Title})
	}
	return out, nil
}
func (s *PublicPageStore) PublicPost(ctx context.Context, did syntax.DID, key syntax.RecordKey) (*PublicPost, error) {
	profile, err := s.publicProfileBase(ctx, did)
	if err != nil {
		return nil, err
	}
	row, err := scanPostRow(s.pool.QueryRow(ctx, `SELECT `+postSelectColumns+`
 FROM craftsky_posts p LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri
 LEFT JOIN effective_profiles bp ON bp.did=p.did
 WHERE p.did=$1 AND p.rkey=$2
 `+publicPostPredicate, did, key))
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrPostNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("public post read: %w", err)
	}
	post := s.publicPost(row, profile.PublicAuthor)
	ctx = withReadAudience(ctx, GuestAudience)
	if row.IsProject {
		post.ProjectNavigation, err = s.posts.ReadProjectNavigation(ctx, syntax.ATURI(row.URI), "")
		if err != nil && !errors.Is(err, ErrPostNotFound) {
			return nil, err
		}
	}
	if err := s.enrichPublicPosts(ctx, []*PublicPost{post}, []*PostRow{row}); err != nil {
		return nil, err
	}
	return post, nil
}
func (s *PublicPageStore) PublicPosts(ctx context.Context, did syntax.DID, projects bool, limit int, cursor string) (*PublicPostPage, error) {
	profile, err := s.publicProfileBase(ctx, did)
	if err != nil {
		return nil, err
	}
	if limit < 1 || limit > 20 {
		limit = 20
	}
	at, uri, err := decodeSeekCursor(cursor, "indexedAt")
	if err != nil {
		return nil, err
	}
	rows, err := s.pool.Query(ctx, `SELECT `+postSelectColumns+`
 FROM craftsky_posts p LEFT JOIN craftsky_project_posts pp ON pp.uri=p.uri
 LEFT JOIN effective_profiles bp ON bp.did=p.did
 WHERE p.did=$1 AND p.is_project=$2 AND p.reply_root_uri IS NULL AND p.reply_parent_uri IS NULL
 AND (NOT $2 OR EXISTS (SELECT 1 FROM craftsky_current_projects current_project WHERE current_project.did=$1 AND current_project.uri=p.uri))
 `+publicPostPredicate+`
 AND ($3::timestamptz IS NULL OR (p.profile_sort_at,p.uri)<($3::timestamptz,$4::text))
 ORDER BY p.profile_sort_at DESC,p.uri DESC LIMIT $5`, did, projects, at, uri, limit+1)
	if err != nil {
		return nil, fmt.Errorf("public author posts: %w", err)
	}
	defer rows.Close()
	out := &PublicPostPage{Items: []PublicPost{}}
	var last *PostRow
	var postRows []*PostRow
	for rows.Next() {
		row, err := scanPostRow(rows)
		if err != nil {
			return nil, err
		}
		if len(out.Items) == limit {
			out.Cursor, err = envelope.EncodeCursor(map[string]any{"indexedAt": last.ProfileSortAt.UTC().Format(time.RFC3339Nano), "uri": last.URI})
			if err != nil {
				return nil, err
			}
			break
		}
		out.Items = append(out.Items, *s.publicPost(row, profile.PublicAuthor))
		postRows = append(postRows, row)
		last = row
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	posts := make([]*PublicPost, len(out.Items))
	for i := range out.Items {
		posts[i] = &out.Items[i]
	}
	if err := s.enrichPublicPosts(withReadAudience(ctx, GuestAudience), posts, postRows); err != nil {
		return nil, err
	}
	return out, nil
}
func (s *PublicPageStore) publicPost(row *PostRow, author PublicAuthor) *PublicPost {
	response := buildPostResponse(row, author.Handle, s.posts)
	images := response.Images
	if images == nil {
		images = []PostImageView{}
	}
	return &PublicPost{URI: syntax.ATURI(row.URI), CID: syntax.CID(row.CID), Facets: response.Facets, Crafts: response.Crafts, ExternalImport: response.ExternalImport, Tags: nonNilStrings(response.Tags), Langs: nonNilStrings(response.Langs), External: response.External, Rkey: syntax.RecordKey(row.Rkey), Text: row.Text, Author: author, CreatedAt: response.CreatedAt, EditedAt: response.EditedAt, Images: images, Video: response.Video, Project: response.Project, Sponsored: row.Sponsored}
}

var publicPostPredicate = strings.ReplaceAll(postVisibleModerationPredicate, "('hide', 'takedown')", "('hide', 'takedown', 'warn')") + guestPostOwnerPredicate

func (s *PublicPageStore) publicProfileCounts(ctx context.Context, did syntax.DID, out *PublicProfile) error {
	return s.pool.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM craftsky_posts p WHERE p.did=$1 AND p.is_project IS FALSE AND p.reply_root_uri IS NULL AND p.reply_parent_uri IS NULL `+publicPostPredicate+`),
 (SELECT count(*) FROM craftsky_current_projects current_project JOIN craftsky_posts p ON p.uri=current_project.uri WHERE current_project.did=$1 `+publicPostPredicate+`),
 (SELECT count(*) FROM craftsky_posts p WHERE p.did=$1 AND p.reply_root_uri IS NULL AND p.reply_parent_uri IS NULL AND p.created_at >= now() - interval '7 days' `+publicPostPredicate+`),
 (SELECT count(*) FROM pds_set_aggregates f JOIN craftsky_profiles member ON member.did=f.actor_did WHERE f.kind='follow' AND f.subject_did=$1 AND appview_owner_is_active(f.actor_did)),
 (SELECT count(*) FROM pds_set_aggregates f JOIN craftsky_profiles member ON member.did=f.subject_did WHERE f.kind='follow' AND f.actor_did=$1 AND appview_owner_is_active(f.subject_did))`, did).Scan(&out.PostCount, &out.ProjectCount, &out.PostsLast7Days, &out.FollowerCount, &out.FollowingCount)
}
