package chat

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	comatproto "github.com/bluesky-social/indigo/api/atproto"
	appbsky "github.com/bluesky-social/indigo/api/bsky"
	upstream "github.com/bluesky-social/indigo/api/chat"
	"github.com/bluesky-social/indigo/atproto/identity"
	"github.com/bluesky-social/indigo/atproto/syntax"
	"github.com/ipfs/go-cid"
	"github.com/rivo/uniseg"
)

type MessageHandleDirectory interface {
	LookupHandle(context.Context, syntax.Handle) (*identity.Identity, error)
}

type MessageEnricher struct {
	client    *http.Client
	directory MessageHandleDirectory
}

func NewMessageEnricher(client *http.Client, directory MessageHandleDirectory) *MessageEnricher {
	if client != nil {
		copy := *client
		copy.Jar = nil
		copy.CheckRedirect = func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }
		client = &copy
	}
	return &MessageEnricher{client: client, directory: directory}
}

var messageFacetPattern = regexp.MustCompile(`(?i)https?://[^\p{Z}\p{C}<>"“”]+|@[a-z0-9][a-z0-9.-]*|[#＃][^\p{Z}\p{Cc}\x{200b}<>]+`)

// Enrich derives provider annotations without changing the submitted text.
// Network queries receive only a recognized handle or a canonical public post URI.
func (enricher *MessageEnricher) Enrich(ctx context.Context, text string) ([]*appbsky.RichtextFacet, *upstream.ConvoDefs_MessageInput_Embed) {
	if enricher == nil || ValidateMessageText(text) != nil {
		return nil, nil
	}
	ctx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	resolved := make(map[syntax.Handle]syntax.DID)
	resolve := func(handle syntax.Handle) syntax.DID {
		handle = handle.Normalize()
		if did, ok := resolved[handle]; ok {
			return did
		}
		const maxHandleLookups = 5
		if enricher.directory == nil || len(resolved) >= maxHandleLookups || ctx.Err() != nil {
			return ""
		}
		var did syntax.DID
		if resolvedIdentity, err := enricher.directory.LookupHandle(ctx, handle); err == nil && resolvedIdentity != nil {
			did, _ = syntax.ParseDID(resolvedIdentity.DID.String())
		}
		resolved[handle] = did
		return did
	}

	var facets []*appbsky.RichtextFacet
	var embed *upstream.ConvoDefs_MessageInput_Embed
	postLookupAttempted := false
	for _, span := range messageFacetPattern.FindAllStringIndex(text, -1) {
		start := span[0]
		if start != 0 {
			previous, _ := utf8.DecodeLastRuneInString(text[:start])
			if unicode.IsLetter(previous) || unicode.IsNumber(previous) || unicode.IsMark(previous) || strings.ContainsRune("@._", previous) {
				continue
			}
		}
		candidate := text[start:span[1]]
		prefix, prefixBytes := utf8.DecodeRuneInString(candidate)
		feature := &appbsky.RichtextFacet_Features_Elem{}
		switch prefix {
		case '@':
			candidate = strings.TrimRight(candidate, ".")
			handle, err := syntax.ParseHandle(candidate[prefixBytes:])
			if err != nil {
				continue
			}
			did := resolve(handle)
			if did == "" {
				continue
			}
			feature.RichtextFacet_Mention = &appbsky.RichtextFacet_Mention{Did: did.String()}
		case '#', '＃':
			candidate = strings.TrimRightFunc(candidate, unicode.IsPunct)
			if len(candidate) <= prefixBytes {
				continue
			}
			tag := candidate[prefixBytes:]
			if len(tag) > 640 || uniseg.GraphemeClusterCount(tag) > 64 || strings.IndexFunc(tag, func(r rune) bool { return !unicode.IsNumber(r) }) < 0 {
				continue
			}
			feature.RichtextFacet_Tag = &appbsky.RichtextFacet_Tag{Tag: tag}
		default:
			candidate = strings.TrimRight(candidate, ".,;!:]}")
			unmatched := strings.Count(candidate, ")") - strings.Count(candidate, "(")
			for unmatched > 0 && strings.HasSuffix(candidate, ")") {
				candidate = strings.TrimSuffix(candidate, ")")
				unmatched--
			}
			link, err := url.Parse(candidate)
			if err != nil || (link.Scheme != "http" && link.Scheme != "https") || link.Hostname() == "" || link.User != nil {
				continue
			}
			feature.RichtextFacet_Link = &appbsky.RichtextFacet_Link{Uri: link.String()}
			if account, key := blueskyMessagePost(link); account != "" && !postLookupAttempted && enricher.client != nil {
				postLookupAttempted = true
				did := account.DID()
				if account.IsHandle() {
					did = resolve(account.Handle())
				}
				if did != "" {
					uri := syntax.ATURI("at://" + did.String() + "/app.bsky.feed.post/" + key.String())
					embed = enricher.getPostEmbed(ctx, uri)
				}
			}
		}
		facets = append(facets, &appbsky.RichtextFacet{
			Index:    &appbsky.RichtextFacet_ByteSlice{ByteStart: int64(start), ByteEnd: int64(start + len(candidate))},
			Features: []*appbsky.RichtextFacet_Features_Elem{feature},
		})
	}
	return facets, embed
}

func blueskyMessagePost(link *url.URL) (syntax.AtIdentifier, syntax.RecordKey) {
	if link.Scheme != "https" || !strings.EqualFold(link.Host, "bsky.app") || link.Fragment != "" {
		return "", ""
	}
	parts := strings.Split(link.Path, "/")
	if len(parts) != 5 || parts[1] != "profile" || parts[3] != "post" {
		return "", ""
	}
	account, err := syntax.ParseAtIdentifier(parts[2])
	if err != nil {
		return "", ""
	}
	key, err := syntax.ParseRecordKey(parts[4])
	if err != nil {
		return "", ""
	}
	return account, key
}

func (enricher *MessageEnricher) getPostEmbed(ctx context.Context, uri syntax.ATURI) *upstream.ConvoDefs_MessageInput_Embed {
	const endpoint = "https://public.api.bsky.app/xrpc/app.bsky.feed.getPosts"
	query := url.Values{"uris": {uri.String()}}
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint+"?"+query.Encode(), nil)
	if err != nil {
		return nil
	}
	request.Header.Set("Accept", "application/json")
	response, err := enricher.client.Do(request)
	if err != nil {
		return nil
	}
	defer response.Body.Close()
	if response.StatusCode != http.StatusOK {
		return nil
	}
	const maxPostBytes = 512 << 10
	raw, err := io.ReadAll(io.LimitReader(response.Body, maxPostBytes+1))
	if err != nil || len(raw) > maxPostBytes {
		return nil
	}
	var result struct {
		Posts []struct {
			URI syntax.ATURI `json:"uri"`
			CID string       `json:"cid"`
		} `json:"posts"`
	}
	if json.Unmarshal(raw, &result) != nil || len(result.Posts) != 1 || result.Posts[0].URI != uri {
		return nil
	}
	parsedCID, err := cid.Parse(result.Posts[0].CID)
	if err != nil {
		return nil
	}
	return &upstream.ConvoDefs_MessageInput_Embed{EmbedRecord: &appbsky.EmbedRecord{
		Record: &comatproto.RepoStrongRef{Uri: uri.String(), Cid: parsedCID.String()},
	}}
}
