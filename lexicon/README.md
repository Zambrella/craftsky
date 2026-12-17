# lexicon

Craftsky atproto lexicon schemas, under the `social.craftsky.*` namespace.

Lexicons are JSON schemas that define the shape of records stored on user PDSes. They are load-bearing: once users create records against a lexicon, changing it is painful because existing data on PDSes can't be easily migrated.

**Design carefully upfront.** Schema changes need an ADR. Agree on scope before implementation, following [CONTRIBUTING.md](../CONTRIBUTING.md). Record the decision in `docs/adr/` using the existing documents as examples.

**Before editing or adding schemas, read the [project Lexicon rules](../.agents/skills/atproto-lexicon/SKILL.md).** Coding agents should invoke this skill; human contributors can follow its naming, type, style, and evolution checklist directly. No agent tooling is required to contribute.

After a schema change, run `just lexgen` from the repository root and commit the regenerated Go packages alongside the schema. Run `just lexgen-check` to detect drift, then the applicable AppView and client checks. See the [code generation design](../docs/superpowers/specs/2026-04-26-lexicon-codegen-design.md).

## Defined namespaces

| Lexicon | Purpose |
|---|---|
| `social.craftsky.authFull` | Readable OAuth permission set for the six CraftSky public record collections; see ADR 017. |
| `social.craftsky.feed.post` | A post — general or a craft project (via optional `project` sub-object with `common` + open-union `details`). Supports replies, up to 8 images, rich-text facets, quote embeds, standard external cards, and standard video. |
| `social.craftsky.feed.defs` | Shared feed/project tokens for craft type, project status, and pattern difficulty. |
| `social.craftsky.feed.repost` | A repost of a Craftsky post |
| `social.craftsky.feed.like` | A like on a Craftsky post (distinct NSID for firehose-filter efficiency) |
| `social.craftsky.actor.profile` | CraftSky membership, craft preferences, optional independent identity and ordered links (key `self`). See [ADR 033](../docs/adr/033-independent-profiles.md). |
| `social.craftsky.business.defs` | Shared action, product, price, and image objects for business records. |
| `social.craftsky.business.profile` | Optional public business declaration (single record, key `self`) with general details and ordered featured products. |
| `social.craftsky.business.event` | Independently addressable TID-keyed public business event appearance. |
| `social.craftsky.project.defs` | Shared project metadata definitions used by `feed.post.project` and craft detail lexicons, including `#project`, `#projectCommon`, `#pattern`, broad project type tokens, design tags, yarn weight tokens, and the structured `#gauge` object. |
| `social.craftsky.project.sewing` | Sewing-specific `#details` referenced from `project.defs#project.details`. Defines a referenced type only — no `main` record. |
| `social.craftsky.project.sewing.defs` | Sewing project subtype tokens. |
| `social.craftsky.project.quilting` | Quilting-specific `#details` referenced from `project.defs#project.details`. Defines a referenced type only — no `main` record. |
| `social.craftsky.project.quilting.defs` | Quilting subtype tokens plus piecing technique and quilting method tokens. |
| `social.craftsky.project.crochet` | Crochet-specific `#details` referenced from `project.defs#project.details`. Defines a referenced type only — no `main` record. |
| `social.craftsky.project.crochet.defs` | Crochet project subtype tokens. |
| `social.craftsky.project.knitting` | Knitting-specific `#details` referenced from `project.defs#project.details`. Defines a referenced type only — no `main` record. |
| `social.craftsky.project.knitting.defs` | Knitting project subtype tokens. |

**Reused from `app.bsky.*` (not redefined here):**

| Lexicon | Why reuse |
|---|---|
| `app.bsky.actor.profile` | Source for one-way sync and import. The guest visibility label remains shared. |
| `app.bsky.graph.follow` | Standard follow semantics |
| `app.bsky.graph.block` | Standard block semantics |
| `app.bsky.richtext.facet` | Byte-range rich-text annotations (mentions/links/tags); referenced from `social.craftsky.feed.post.facets` |
| `app.bsky.embed.external` | Standard external-card embed variant in the open post embed union |
| `app.bsky.embed.video` | Standard video blob, alt text, aspect ratio, caption, and presentation metadata in the open post embed union |

Business declarations also reference the complete, locally vendored
`community.lexicon.location.address` value from
`at://did:plc:mtr7qrqtcyseedx3jyr5o7db/com.atproto.lexicon.schema/community.lexicon.location.address`
at CID `bafyreicdvexolyvp6j6yksqiib7hihwktt6ogalbvyzvtkj6ecrtqqw5fq`.
Generation resolves this dependency offline from the CID-named file under
`appview/cmd/lexgen/external/`; see [ADR 010](../docs/adr/010-business-profile-event-lexicons-and-pinned-data.md).

Note: comments are not a separate record type — a "comment" is a `social.craftsky.feed.post` with its `reply` field set. Quote posts are regular posts whose `embed` carries a `#quoteEmbed` wrapping a strongRef to the quoted record.

Project metadata lives under `social.craftsky.project.defs`; `social.craftsky.feed.post.project` references `project.defs#project`. Per-craft `#details` lexicons live under the `social.craftsky.project.*` branch (one file per craft). They define a `#details` object type only — they are referenced types, not standalone records. See [ADR 001](../docs/adr/001-post-lexicon-project-extensibility.md) for the extensibility rationale.

## References

- [AT Protocol Lexicon Spec](https://atproto.com/specs/lexicon)
- [Bluesky's `app.bsky` lexicons](https://github.com/bluesky-social/atproto/tree/main/lexicons) — good reference for conventions
