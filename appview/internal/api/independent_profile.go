package api

import (
	"context"
	"encoding/json"
	"errors"

	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/jackc/pgx/v5"
	craftskylex "social.craftsky/appview/internal/lexicon/craftsky"
	"social.craftsky/appview/internal/lexicon/schema"
	"social.craftsky/appview/internal/pdscommands"
	"social.craftsky/appview/internal/profilelinks"
	"social.craftsky/appview/internal/recordjson"
)

// The Bluesky record participates only as a versioned source. Never dispatch
// link removals, even if a client sends the original Bluesky strong references.
func buildSeparateProfile(current []pdscommands.AuthoritativeRecord, req ProfilePutRequest) ([]json.RawMessage, error) {
	if len(current) != 2 || req.SyncBluesky == nil {
		return nil, pdscommands.ErrMalformedCommand
	}
	local := map[string]any{}
	if len(current[1].Record) > 0 {
		if err := recordjson.Unmarshal(current[1].Record, &local); err != nil {
			return nil, err
		}
	}
	local = mergeCraftskyRecord(local, req)
	previous := local["syncBluesky"]
	if req.CraftsOnly {
		// Never replace identity from the previous onboarding step's stale form.
		if previous != nil && previous != *req.SyncBluesky {
			return nil, pdscommands.ErrRepositoryConflict
		}
	} else if *req.SyncBluesky {
		for _, key := range []string{"displayName", "description", "avatar", "banner", "links", "pronouns"} {
			delete(local, key)
		}
		if req.Pronouns != nil && *req.Pronouns != "" {
			var source map[string]any
			if len(current[0].Record) > 0 {
				if err := recordjson.Unmarshal(current[0].Record, &source); err != nil {
					return nil, err
				}
			}
			if source["pronouns"] != *req.Pronouns {
				local["pronouns"] = *req.Pronouns
			}
		}
	} else {
		if previous != false && req.BlueskyCID != "" {
			if current[0].CID.String() != req.BlueskyCID {
				return nil, pdscommands.ErrRepositoryConflict
			}
			var source map[string]any
			if err := recordjson.Unmarshal(current[0].Record, &source); err != nil {
				return nil, err
			}
			for _, key := range []string{"avatar", "banner"} {
				delete(local, key)
				if source[key] != nil {
					local[key] = source[key]
				}
			}
		}
		for key, value := range map[string]*string{"displayName": req.DisplayName, "description": req.Description, "pronouns": req.Pronouns} {
			delete(local, key)
			if value != nil && *value != "" {
				local[key] = *value
			}
		}
		applyProfileImageUpdate(local, "avatar", req.Avatar)
		applyProfileImageUpdate(local, "banner", req.Banner)
		if req.Links != nil {
			links := append([]ProfileLinkInput{}, (*req.Links)...)
			for i := range links {
				links[i].CID = ""
			}
			local["links"] = links
		}
	}
	local["syncBluesky"] = *req.SyncBluesky
	raw, err := json.Marshal(local)
	if err != nil {
		return nil, err
	}
	if err := schema.ValidateCraftskyRecord(raw, craftskyProfileNSID); err != nil {
		return nil, err
	}
	return []json.RawMessage{current[0].Record, raw}, nil
}

func (s *ProfileStore) readProfileLinks(ctx context.Context, owner syntax.DID, viewer string) ([]profilelinks.View, []profilelinks.View, error) {
	var raw json.RawMessage
	var cid syntax.CID
	var clear bool
	err := s.pool.QueryRow(ctx, `
 SELECT c.identity_record,c.record_cid,coalesce(i.visibility_state='clear' AND i.source_cid=c.record_cid,false)
 FROM craftsky_profiles c LEFT JOIN image_subject_states i ON i.subject_uri='at://'||c.did||'/social.craftsky.actor.profile/self'
 WHERE c.did=$1 AND c.identity_record->'syncBluesky'='false'::jsonb AND NOT appview_owner_is_terminal(c.did)`, owner).Scan(&raw, &cid, &clear)
	if errors.Is(err, pgx.ErrNoRows) {
		return s.readBlueskyLinks(ctx, owner, viewer)
	}
	if err != nil {
		return nil, nil, err
	}
	return inlineProfileLinks(owner, cid, raw, viewer == owner.String(), clear)
}

func inlineProfileLinks(owner syntax.DID, cid syntax.CID, raw json.RawMessage, editing, clear bool) ([]profilelinks.View, []profilelinks.View, error) {
	var p craftskylex.ActorProfile
	if err := json.Unmarshal(raw, &p); err != nil {
		return nil, nil, err
	}
	var public, editable []profilelinks.View
	seen := map[string]bool{}
	for _, link := range p.Links {
		if link == nil {
			continue
		}
		url, err := profilelinks.Normalize(link.Url)
		if err != nil || seen[url] || seen[link.Rkey] {
			continue
		}
		seen[url] = true
		seen[link.Rkey] = true
		v := profilelinks.View{URI: syntax.ATURI("at://" + owner.String() + "/social.craftsky.actor.profile/self"), CID: cid, Rkey: link.Rkey, URL: url}
		if link.Title != nil {
			v.Title = profilelinks.Title(*link.Title, 30)
		}
		if link.Icon != nil && clear {
			id, mime := link.Icon.Ref.String(), link.Icon.MimeType
			v.Icon = synthBlobURL("avatar", owner.String(), &id, &mime)
		}
		public = append(public, v)
		if editing {
			v.IconBlob = link.Icon
			v.CreatedAt = link.CreatedAt
			editable = append(editable, v)
		}
	}
	return public, editable, nil
}

func (s *ProfileStore) blueskyPreview(ctx context.Context, owner syntax.DID, handle syntax.Handle, cid string) (*ProfileResponse, error) {
	row := &ProfileRow{DID: owner.String()}
	err := s.pool.QueryRow(ctx, `SELECT display_name,description,pronouns,avatar_cid,avatar_mime,banner_cid,banner_mime FROM bluesky_profiles WHERE did=$1 AND record_cid=$2`, owner, cid).Scan(&row.DisplayName, &row.Description, &row.Pronouns, &row.AvatarCID, &row.AvatarMime, &row.BannerCID, &row.BannerMime)
	if err != nil {
		return nil, err
	}
	row.Links, _, err = s.readBlueskyLinks(ctx, owner, "")
	if err != nil {
		return nil, err
	}
	out := BuildProfileResponse(row, handle, false)
	return &out, nil
}
