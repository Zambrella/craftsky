# Home feeds

Home combines Following, Extended network and craft project discovery in one
retained navigation branch. `/feed` opens the first visible feed for signed-in
users and All crafts for guests. Specific feeds remain available at
`/feed?source=following`, `/feed?source=extended-network`, and craft links such as
`/feed?craft=knitting`, including when their tabs are hidden. Legacy `/projects`
links redirect into the same branch. Tab changes replace the current URL, so
browser Back does not step through every tab selection.

`HomeFeedDefinition` gives each tab a stable ID, source, display metadata and
supported controls. IDs, rather than tab positions, identify retained scroll
controllers and sort choices. The initial tab order is Following, Extended
network, then craft feeds with the profile's preferred crafts first. The Home
page is keyed by account to reset local state when the signed-in account changes.

The shell owns the title, tabs and contextual actions. Following and Extended
network expose the existing new-post chooser on compact layouts; project tabs
expose their existing Filters FAB and sort menu. Wide layouts retain the shell's
shared New post action.
In Flutter, reselecting Home returns to the first visible tab, scrolls it to the
top, and refreshes it. Returning from another section or a post retains the
selected feed and its loaded content. On the web, reselecting Home scrolls and
refreshes the active feed.

## Manage feeds

The Home app bar opens Manage feeds at `/feed/manage` for signed-in users. On
Flutter, the editor covers the bottom navigation. Users can reorder visible
feeds and hide any feed as long as one remains visible. Hiding a feed moves it
to the bottom of the list. Showing it again places it at the end of the visible
feeds. Edits stay in the editor until Save applies the full layout and returns
to Home. Leaving with unsaved edits prompts the user to discard or keep editing.
Reordering keeps the current feed selected. Saving a layout that hides the
current feed selects the first visible feed.

Signed-in clients use `GET` and `PUT`
`/v1/home/feed-preferences` with `feedOrder`, `hiddenFeedIds` and `revision`.
IDs are `following`, `extended-network`, and `projects:<craft profile ID>`.
An account with no saved preference receives empty arrays and revision `0` and
uses the initial order. AppView stores the layout privately by account. A save
must match the current revision and returns the next revision. On a revision
conflict, the editor loads the latest layout so users can see the saved changes
before trying their edit again.

Newly available feeds appear at the end of the visible group. Both clients load
the saved layout before showing feed tabs on a fresh session, and check again
when Manage feeds opens. If the initial read fails, Home uses the default feeds.
Returning to bare Home through browser history restores the feed selected on
that visit if it is still visible.

## Data boundaries

The following timeline continues to use `timelineProvider` and
`GET /v1/feed/timeline`. This includes the viewer's own posts and repost activity
from the viewer and followed accounts. Feed item identity and repost attribution
must be preserved; a timeline is not simply a list of distinct post URIs.

Extended network uses `GET /v1/feed/extended-network`. An author qualifies when
the viewer follows an account that follows that author. One such path is enough;
multiple paths do not duplicate a post or boost its position. The viewer and
accounts they already follow are excluded. Only original root posts qualify,
including quote posts; replies and straight repost activity are excluded.
Instagram-imported history follows the same exclusion as authored Following
items. Ordering uses the existing stable, clamped post chronology.

Both the intermediary and author must have an indexed CraftSky profile and pass
the viewer's mute/block and owner-lifecycle checks. Blocks between the
intermediary and author also invalidate that path. Posts retain the existing
moderation and content-language policy. The optional item-level `followedBy`
author identifies one eligible intermediary, selected deterministically, for the
"Followed by …" attribution. A follow is an eligibility signal, not an endorsement
of an individual post. Membership is evaluated before pagination and reflects
indexed follow changes on refresh. The source has independent loaded content,
cursor and scroll position, and never inserts the viewer's optimistic posts.
Successful follow, mute and block changes invalidate feed state in both clients;
the web client also discards offscreen history and adjacent-tab snapshots so
returning from an intermediary's profile re-evaluates membership.
Web invalidation runs at the account-bound API client for every relationship
mutation, including Notifications and Messages. Loads started before a policy
change cannot overwrite the refreshed feed or its cache; a successful fresh load
restores normal page retention. Flutter applies accepted follow intent while
indexing catches up and refreshes the network again when a profile read confirms
the indexed follow change, superseding older in-flight feed reads.

Coverage is limited to the indexed graph: Tap discovers repositories with
CraftSky profile records, rather than collecting every AT Protocol account's
follows. A path through an untracked Bluesky-only intermediary cannot qualify
until that intermediary's graph is indexed. Extending collection to the whole
network is a separate ingestion decision. No PDS record or lexicon change is
needed for this read-side feed.

The Extended network query materializes first-degree connections, groups
second-degree paths by author, then checks each distinct author's eligibility
before joining posts. Grouping avoids repeated visibility checks per shared
path. Evaluate query-plan changes against both broad overlapping networks and
sparse networks whose eligible posts are old: scanning recent posts until enough
qualify can be quick for dense feeds but expensive for sparse or empty results.
The result-page limit does not cap network membership or truncate post history.

Craft feeds continue to use `projectFeedProvider(ProjectBrowseQuery)` and
`GET /v1/projects`, with separate filters and sort choices per craft. Each source
retains its existing pagination, language filtering, visibility policy and
optimistic interaction handling. A craft tab offers the current shared and
craft-specific filters, including its reviewed project types and subtypes.
The browse API applies them to the primary craft and existing project data.
[Project browse filters](search-fields.md#filtering-and-visibility)

## Future custom feeds

Add further built-in sources through feed definitions with stable IDs and
explicit capabilities. Evaluate membership and paginate on the
server: filtering a downloaded following timeline would produce incomplete pages
and incorrect cursors. Preserve chronology by default.

User-saved feeds should store validated, versioned query definitions rather than
result snapshots. Separate a definition (what to show) from user preferences
(which feeds are pinned and their order) and runtime state (rows, cursor, offset).
Include account identity, definition identity/revision and effective query in
cache identity, and discard pagination when the definition changes.

Private saved definitions belong in AppView private storage alongside existing
Home feed preferences. Publishing or sharing a definition requires an explicit
product decision and, for PDS records, the normal lexicon and ADR process. Export
can support portability without making saved preferences public by default.

Manage feeds can include saved feeds once query definitions are supported.
