# Running official challenges

Use an authorised SQL role with SELECT, INSERT and UPDATE only. Keep table ownership, trigger changes and TRUNCATE with the migration role. Start with a draft in an isolated database. Replace the sample values before publication.

~~~sql
INSERT INTO craftsky_challenges
(slug, hashtag, name, short_name, starts_at, ends_at, crafts, display_priority,
 description, rules, prizes, terms, max_entries_per_person, icon_svg, cover_image_url)
VALUES ('stitch-2027', 'Stitch2027', 'Stitch together', 'Stitch',
 '2027-09-01T00:00:00Z', '2027-10-01T00:00:00Z', '{sewing}', 10,
 'Share a **sewn** project.', '- Include #Stitch2027', 'A fabric bundle',
 'Read the [terms](https://craftsky.social/).', 1,
 '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="8"/></svg>', NULL);
~~~

Review the row and dates before setting published. Start is inclusive, end exclusive. The link remains available after closing. Unpublish to withdraw it. Preserve the row during rollback.

~~~sql
SELECT *, now() >= starts_at AND now() < ends_at AS in_window
FROM craftsky_challenges WHERE slug='stitch-2027';

UPDATE craftsky_challenges SET published=true WHERE slug='stitch-2027';
UPDATE craftsky_challenges SET rules='Use **any** fabric.' WHERE slug='stitch-2027';
UPDATE craftsky_challenges SET published=false WHERE slug='stitch-2027';
~~~

- Choose a fresh lowercase alphanumeric slug with optional single separating hyphens (100 characters maximum) and a fresh tag without # (up to 128 ASCII letters, digits or underscores, including a letter). Both remain reserved from first public availability. Case variants of a tag share one identity. Repeat the insert with a new pair to replace an event.
- Supply a title and short label (200 and 60 characters maximum). Keep the four Markdown fields within 32 KiB combined. Use headings, lists, emphasis and HTTPS links. Nested styling inside a link becomes one clickable label. Excessive links or formatting may appear as plain text. Use an optional public HTTPS cover and a simple monochrome SVG with a viewBox under the [artwork limits](../changes/2026-12-30-official-challenges/01-requirements.md#17-security-privacy-and-permissions).
- Keep edits short and leave deferred constraints enabled. If a scheduled challenge launches during an edit and the commit fails, reread the row and keep its public slug and tag. Use a fresh pair for a different event.
- Leave crafts empty for everyone. List each target craft once in a one-dimensional array. Use profile IDs from the [migration](../../appview/migrations/000163_challenges.up.sql) to target discovery. Lower priorities appear first, then slug. Overlap is allowed.
- Check eligibility and any positive per-person limit manually. Only the first ten distinct accepted tags count. Ordinary edits can add older projects. Only the current update counts and the feed continues to change after closing. Capture judging evidence separately if needed.

## Verify a change

1. Before publishing, request `GET /v1/public/challenges/stitch-2027` against the intended AppView. Draft and future records return the same 404 as an unknown slug.
2. After the configured start, compare `GET /v1/public/challenges` with the current member's `GET /v1/challenges`. The first includes every active event. The second includes universal events and those matching the member's profile. Members without preferences see every active event. Follow each opaque cursor using `?limit=20&cursor=...`.
3. Inspect the public detail. Check the title, tag, target crafts, local display of the UTC instants, rules, terms and prizes. A null icon selects the trophy. A missing cover selects default share artwork. For a rejected asset, check the bounded “challenge artwork rejected” warning and inspect the row directly. Never paste raw configuration into logs.
4. Refresh Home on both clients. Check the link `https://app.craftsky.social/feed?challenge=stitch-2027` as a guest and from a profile with the group hidden. Confirm Search shows projects with just the configured tag. Verify Enter opens a new project, then cancel without publishing.
5. At the end, verify discovery drops the event and its link still resolves with ended status. For an urgent withdrawal, set published to false and verify both discovery and detail after refresh. Third-party preview caches can outlive withdrawal.

## Release and rollback

Apply migration 000163 with the normal AppView release before rolling out the clients. Publish the updated Apple association file with the verified-links release and check Android and iOS link delivery separately. A new challenge only requires an operator change once these releases are in place.

Roll back an individual event by unpublishing it. For an application rollback retain the table and trigger to protect public slug and tag reservations. The down migration drops the table and is suitable only for disposable or verified empty environments.
