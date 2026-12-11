# Cross-stitch as a project craft

- Status: Accepted
- Date: 2026-12-11
- Aspect: Project taxonomy and public record migration

## Context

Stitchers asked for a top-level Cross-stitch craft so they can describe their work and find each other through a dedicated feed. Existing Cross-stitch projects were saved with Embroidery as the primary craft and Cross-stitch as a style. [Community feedback](https://userinput.app/d/did:plc:exbra7bwy7faa2fzlwoum6f7/3n4aimd4nyd2u)

## Decision

Add `social.craftsky.feed.defs#crossStitch` to the open primary and additional craft suggestions. Use `social.craftsky.project.crossStitch#details` in the existing open details union for optional project type and subtype. Reuse the existing item identifiers and the `cross-stitch` profile interest ID. Retire the Cross-stitch style choice from Embroidery authoring and browse pickers. Existing style values remain valid.

AppView classifies a legacy project as Cross-stitch when its primary craft and details are Embroidery and its effective style explicitly identifies Cross-stitch. A present flat style has precedence. With grouped styles alone, at least one saved style must identify Cross-stitch and every saved style must agree. Match the full legacy token or the exact forms `crossStitch`, `cross-stitch`, and `cross stitch`, ignoring letter case and surrounding whitespace. A method choice, caption, or profile interest provides no style classification. Conflicting grouped styles continue to surface as Embroidery.

Use the effective primary craft consistently across feeds, search, project browse, post views and statistics. Rebuild derived classification for existing AppView rows from their saved source records. Keep raw record data and repository identity available to Tap and AppView. Existing project item values, including custom text, continue to work with Cross-stitch. Drop a plain duplicate Cross-stitch additional-craft entry during conversion. Entries with additional metadata require review.

Flutter and web convert matching unpublished drafts. Pending scheduled records can adopt the new shape before the publication effect is prepared. A previously prepared record keeps the bytes bound to its existing publication attempt and is classified by AppView after publication.

An owner can persist the new craft on their PDS through the existing conditional edit flow. Preserve post identity, original publication time, project links and shared project data. Store prior details in optional `legacyEmbroidery` when the old details carry method information, grouped styles or extension data. This preserves the original context, including earlier grouped styles superseded by the flat selection. A derived reclassification by itself requires no owner credentials or repository write.

## Item suggestions

Offer Greeting card under Decorative piece, Coaster and Biscornu under Home goods, and Scissor fob under Accessory. Reuse the existing Coaster identifier. Biscornu also matches the broader Pincushion filter. Keep Sampler as the choice for samplers displayed in a frame or hoop. Add the searchable names Bell pull for Wall hanging or banner and Needlebook for Needle case or scissor keep.

Keep Garment and Repair in Cross-stitch authoring. Offer Top or shirt and Jacket or coat under Garment. Remove Dress or skirt and the Toy or hobby group from the Cross-stitch suggestions. Saved item identifiers remain valid and keep their labels and search relationships. This vocabulary update uses the same optional fields and open strings.

## Consequences

The Cross-stitch feed can include eligible existing posts as soon as AppView finishes its backfill. A compatible PDS record continues to work if an owner never opens the editor. An owner can select Cross-stitch in the editor to save the new classification. Authoritative changes have the same CID and edit-time behavior as other [published-post edits](022-published-post-editing.md).

From `appview/`, `go run ./cmd/cli --env dev project-cross-stitch-inventory` reports matching and review-needed counts in the configured development database. It reads indexed snapshots in a read-only transaction. Migration `000142` adds a marker for the source snapshot the projection worker has classified. A previous AppView binary can keep indexing during pre-deploy without marking those snapshots as classified. If a binary rollback updates a post, the worker picks up that newer snapshot on the next rollout.
