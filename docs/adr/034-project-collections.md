# 034. Project Collections

24 December 2026 · Accepted for local implementation

## Context

[Collections](../changes/2026-12-24-project-collections/01-requirements.md) organise up to 200 of a maker's projects without changing post records.

## Decision

Use one public social.craftsky.project.collection record per collection, keyed by TID. Make and source fields are TID keys within the owner's social.craftsky.feed.post namespace. Reconstruct DID-based identities before applying [ADR 030](030-project-update-identity-and-post-links.md). Validate source membership and blob identity when resolving photographs. Preserve unavailable entries. Never persist CDN URLs. A missing choice uses automatic selection. A cover uses focal coordinates in ten-thousandths. Order items by array and collections by increasing position, then canonical URI in byte order. Use integer positions within the exact JavaScript range, using creation time in milliseconds for new entries and zero-based ranks after manual reordering.

The initial 200-item DAG-CBOR sizing experiment used 68,557 bytes with relative keys versus 94,687 to 905,521 with full URIs depending on DID length. It used padded CID strings. Provider interoperability remains a release check. Names and descriptions use 50 and 500 graphemes with ten bytes per grapheme as independent total budgets.

AppView mediates conditional writes and enforces creation limits. Public repository records remain authoritative, including valid externally authored excess records. Guest policy, holds and viewer visibility apply on every display. Scheduled selections and recovery are private AppView state.

Only the authenticated owner may explicitly confirm removal of their own specific collection record through the collection action. Bind the current revision and lifecycle. Never cascade to projects, photos or sibling collections. Permanent account deletion uses the existing registry and separate confirmation. No automatic deletion for quota, moderation or missing content.

## Alternatives and consequences

Separate membership records complicate ordering and partial failures. AppView-only storage loses portable curation. Photo galleries cannot express current make identity and independent historical image selection. Whole-record replacement requires strict revision checks and conflict recovery. Extend consent, Tap filters and ingestion before enablement. Publication and deployment require separate authorisation.
