# 033. Independent CraftSky profiles

Date: 2026-12-17

Status: Accepted for implementation in issue #458

## Decision

Extend social.craftsky.actor.profile/self with optional syncBluesky, displayName,
description, pronouns, avatar, banner and ordered links. Keep the existing crafts
and preserve unknown fields. Missing syncBluesky retains legacy Bluesky display.
An explicit false selects only CraftSky values, even when empty. True selects
Bluesky values at read time, including pronouns. A local override would
prevent later Bluesky edits or removals from reaching CraftSky.
The DID, handle and guest visibility policy remain shared.

Amend ADR 022 for independent profiles. Store ordered link values inline,
including a stable editor key, creation time and optional icon. Copying or
removing a link never edits or deletes its Bluesky source. This avoids shared
mutable references and additional collection permissions. Apply existing URL,
image and moderation checks. All public records remain on the owner's PDS.

## Consequences

Import defaults to one-way sync. Disconnect copies the displayed values.
Starting from scratch clears inherited media and links. Reconnecting replaces
independent details on save. AppView reads a stable repository snapshot for
writes and indexes each source separately. A replication worker would require
additional writes and conflict handling. Account deletion retains the existing
collection boundary. Schema publication and deployment are separate operations.
