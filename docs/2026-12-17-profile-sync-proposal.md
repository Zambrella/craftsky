# Separate CraftSky and Bluesky profiles

Original proposal for [#458](https://github.com/Zambrella/craftsky/issues/458) · 17 December 2026

[ADR 033](adr/033-independent-profiles.md) records the implementation decision, including independent links. The checks below describe planned coverage.

## What a maker sees

Use the same choices in Flutter and Svelte. For a first setup with a Bluesky profile, offer **Import from Bluesky** and **Start from scratch** before showing the profile form. With no Bluesky profile, open a blank form. A failed lookup should offer retry and the option to continue from scratch. Never treat a network failure as a deletion.

| Choice | Initial form | What happens after Save |
| --- | --- | --- |
| Import, leave sync on | Preview Bluesky details, read-only | Future Bluesky changes appear on CraftSky |
| Import, turn sync off | Editable copy of the preview | Only the saved copy appears on CraftSky |
| Start from scratch | Empty, sync off | Only details added here appear on CraftSky |

Show **Keep in sync with Bluesky** in the import form and Edit profile. Suggested help text while enabled is “Your name, bio, photo and banner come from Bluesky. Turn this off to edit them here.” Keep crafts, business details and CraftSky styling independently editable. The handle belongs to the same AT Protocol account in either mode.

Turning sync off starts from what the user sees, including the current images. Turning it on previews the Bluesky values before Save. Preserve unsaved edits if the user switches back before saving. Explain that saving with sync on replaces the independent details. Cancel leaves both profiles unchanged. Never send an edit back to Bluesky through this switch.

## Evidence from Colibri

The [onboarding component](https://github.com/colibri-social/colibri.social/blob/e31d668f38146f0176f09bd02230f3b116cbc090/packages/app/src/screens/onboarding/ProfileOnboarding.tsx#L96-L144) selects a seed and enables sync for import. The [editor](https://github.com/colibri-social/colibri.social/blob/e31d668f38146f0176f09bd02230f3b116cbc090/packages/app/src/screens/edit-profile/edit-profile.contract.tsx#L270-L478) disables mirrored controls. The [save path](https://github.com/colibri-social/colibri.social/blob/e31d668f38146f0176f09bd02230f3b116cbc090/packages/app/src/data/remote/source.ts#L775-L802) carries over untouched image blobs when disconnecting.

The [checked-out beta Lexicon](https://github.com/colibri-social/api/blob/bc9f0a3f73cb33726fd0350c56023f65231da677/packages/lexicons/lexicons/social/colibri/beta/actor/profile.json) defines optional identity fields and a syncBluesky boolean. The [AppView resolver](https://github.com/colibri-social/api/blob/bc9f0a3f73cb33726fd0350c56023f65231da677/apps/appview/src/views/actor.ts#L69-L83) selects one source at read time. Pronouns are a local override with Bluesky fallback during sync. See also the [user guide](https://colibri.social/docs/users/integrations/bluesky-profile/).

## Proposed CraftSky record

Extend the existing [singleton](../lexicon/social/craftsky/actor/profile.json) at `social.craftsky.actor.profile/self`. Keep crafts and unknown fields. Add only optional properties. Use the existing [Bluesky constraints](../appview/internal/lexicon/schema/standard/app/bsky/actor/profile.json).

| Property | Proposed contract |
| --- | --- |
| syncBluesky | Boolean. Write explicitly on first profile save. Absence on legacy records preserves current Bluesky presentation. |
| displayName | String, 64 graphemes and 640 bytes maximum |
| description | String, 256 graphemes and 2,560 bytes maximum |
| pronouns | String, 20 graphemes and 200 bytes maximum. Use Colibri’s local override and synced fallback. |
| avatar, banner | Each a JPEG or PNG blob up to 1,000,000 bytes |

Example of a public, independent profile with no photo or bio, even if Bluesky has both.

```json
{
  "$type": "social.craftsky.actor.profile",
  "crafts": ["knitting"],
  "syncBluesky": false,
  "displayName": "Doug Makes"
}
```

For sync on, omit redundant mirrored fields. Do not keep a hidden public backup of replaced details. If the Bluesky record is deleted while synced, show the handle and empty mirrored fields. Keep the switch accessible so the owner can disconnect. If a source image is unavailable or blocked, never substitute the other profile’s photo.

## CraftSky integration

1. [Login](../appview/internal/auth/initialize_profile.go) creates an empty crafts record. Use [onboarding completion](../appview/internal/api/onboarding_store.go) and the explicit saved choice together. An incomplete account with no choice gets setup. Resume an explicit choice without reimporting. Completed legacy accounts retain their current presentation and can disconnect in Edit profile. Do not infer setup from an empty crafts list.
2. Provide an owner-only Bluesky preview and source version separately from the displayed profile. Keep the preview out of public responses. Retain separate source projections in Postgres. Resolve identity once using a shared SQL view or equivalent for profiles, timelines, search matching and results, social lists, mentions, notifications, push and public pages. Keep moderation, owner lifecycle and guest visibility checks on the underlying sources. The shared logged-out visibility label remains account-wide.
3. Replace the automatic two-record [profile write](../appview/internal/api/profile.go) in both command and fallback paths. Keep the write AppView-mediated, preserve record versions and idempotency, and verify the preview version before copying. If stale, offer a refreshed preview. Reuse validated same-repo blob references on import or disconnect, respecting explicit removal and replacement. Apply image clearance, rescan and serving rules to the CraftSky record owner and source. A later Bluesky event must never overwrite independent fields.
4. Update [Flutter onboarding](../app/lib/onboarding/data/onboarding_profile_payload.dart), [save reconciliation](../app/lib/profile/providers/profile_record_overlay.dart) and the [web editor](../web-client/src/lib/features/social/ProfileEditor.svelte). A crafts-only save must preserve the profile choice without resubmitting stale identity fields. Reconcile against the records actually written.
5. Before schema changes, record the decision in an ADR. Regenerate Go types and embedded schemas with `just lexgen`. Review OAuth permissions separately because guest visibility still uses the Bluesky record. No background replication job is needed.

## Profile links

[ADR 022](adr/022-shared-bluesky-profile-links.md) currently shares Bluesky links. For complete separation, mirror the ordered links while synced and copy safe link values into an independent CraftSky list when disconnecting. Use the same URL, title, icon, ordering, moderation and count limits. Never mutate or delete Bluesky link records when editing the copy. Starting from scratch must leave the list empty. ADR 033 amends ADR 022 for independent links.

## Acceptance checks for implementation

- Run all three setup paths on both clients, including no Bluesky record, failed lookup, cancel, retry and resume after the profile step.
- Change the Bluesky name and remove the photo externally. Only synced profiles should change. Verify search, feed, profile, notification and guest views agree.
- Disconnect, clear every optional field and reload on the other client. Confirm no Bluesky values reappear and no Bluesky record CID changed.
- Test stale preview, simultaneous edit, retry with the same operation key, delayed and duplicate Tap delivery, blocked images, removed links and visibility opt-out.
- Replay legacy crafts-only records and new records in both arrival orders. Verify a returning account keeps its identity and a newly created placeholder still gets the choice.
