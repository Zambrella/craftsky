# Project update identity and post links

- Status: Accepted for implementation
- Date: 2026-12-04
- Aspect: Public project record contracts

## Context

Owners can post several snapshots of the same make. Project discovery and counts need a shared identity, while each post keeps its own URL, media, and social interactions. Regular posts can link to specific project updates alongside existing attachments. [Requirements](../changes/2026-11-10-project-linking-and-updates/01-requirements.md) · [Coding plan](../changes/2026-11-10-project-linking-and-updates/04-coding-plan.md)

## Decision

Add optional `project.update` to `social.craftsky.feed.post` through the shared `social.craftsky.project.defs#project` object. When present, it contains two `at-uri` strings. AppView requires each to be a DID-based record URI in the author's `social.craftsky.feed.post` collection.

| Field | Meaning |
| --- | --- |
| `makeUri` | The original project post's URI. This is the make identity and remains usable for grouping after that post is deleted. |
| `previousUri` | The exact project post the author continued from. Concurrent updates can share a predecessor. |

An initial project post omits `update` and uses its own URI as the make identity. Copying details to create a new make follows the same rule. Each update carries a full structured snapshot, and a first-party edit preserves both references. Existing posts stay valid. AppView owns first-party relationship validation and uses the existing post collection and OAuth permissions.

AppView checks that both references precede the update in publication order. It uses the timestamp component of the post's TID, then the canonical post URI in descending byte order to select the current update. An externally allocated TID expresses the author's declared order. Existing display dates and social timeline ordering continue using their current fields.

Missing project records can arrive out of order or be deleted. AppView resolves effective membership using the surviving records. A missing root can still identify a make. A present root that is itself an update or lacks a valid project makes the declaration ineligible for grouping. A predecessor link appears when that exact post is available, eligible, and belongs to the same make. An invalid external declaration leaves the otherwise valid post available as a standalone make.

Regular posts use standard `app.bsky.richtext.facet#link` features pointing to exact existing canonical CraftSky post URLs. The authored label stays in the post text. Selecting a newer update later leaves earlier links pointing to their original posts. AppView derives history from eligible exact targets and counts each source post once per make. A regular link leaves project update order and ownership unchanged.

## Alternatives

- A previous-post chain would lose the make identity when its links were incomplete.
- A separate project record would add a collection and a lifecycle for the current snapshot.
- A strong reference would pin a CID to a record revision. These relationships address the same post across its edits.
- A quote embed would use the existing embed slot and support a single quoted post. Standard link facets support multiple projects alongside attachments.

## Consequences

Project discovery selects the latest structurally valid snapshot before applying project filters and viewer visibility. A reader opening an older post can follow the latest visible navigation and browse associated posts under the existing access rules. AppView rebuilds its projections from available public records, including qualifying pre-feature link facets. Earlier PDS posts need no rewrite, and the make identity has no separate public URL.
