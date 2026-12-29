package ownerlifecycle

// TerminalDIDAction declares the physical treatment of one persisted DID
// role after the terminal tombstone has made the row invisible/ineffective.
type TerminalDIDAction string

const (
	TerminalDeleteRow       TerminalDIDAction = "delete_row"
	TerminalAnonymizeRow    TerminalDIDAction = "anonymize_row"
	TerminalRetainTombstone TerminalDIDAction = "retain_tombstone"
	TerminalRetainCleanup   TerminalDIDAction = "retain_cleanup"
)

// TerminalDIDEntry is one schema-backed DID role. Component and Role form the
// fixed owner_purge_components key installed before a terminal Tap event may
// be acknowledged. KeyColumns define the stable delete order used by bounded
// component workers.
type TerminalDIDEntry struct {
	Table      string
	Column     string
	Component  string
	Role       string
	Action     TerminalDIDAction
	KeyColumns []string
	Rationale  string
}

func deleteDID(table, column, role string, keyColumns ...string) TerminalDIDEntry {
	return TerminalDIDEntry{
		Table: table, Column: column, Component: table, Role: role,
		Action: TerminalDeleteRow, KeyColumns: keyColumns,
	}
}

func retainDID(table, column, role, rationale string, keyColumns ...string) TerminalDIDEntry {
	return TerminalDIDEntry{
		Table: table, Column: column, Component: table, Role: role,
		Action: TerminalRetainTombstone, KeyColumns: keyColumns, Rationale: rationale,
	}
}

func cleanupDID(table, column, role, rationale string, keyColumns ...string) TerminalDIDEntry {
	return TerminalDIDEntry{
		Table: table, Column: column, Component: table, Role: role,
		Action: TerminalRetainCleanup, KeyColumns: keyColumns, Rationale: rationale,
	}
}

func anonymizeDID(table, column, role, rationale string, keyColumns ...string) TerminalDIDEntry {
	return TerminalDIDEntry{
		Table: table, Column: column, Component: table, Role: role,
		Action: TerminalAnonymizeRow, KeyColumns: keyColumns, Rationale: rationale,
	}
}

// terminalDIDInventory deliberately names every persisted plaintext DID role
// in the fully migrated schema. Do not merge entries merely because one row
// can match more than one role: role-complete accounting is what makes the
// pre-ACK ledger exhaustive and auditable.
var terminalDIDInventory = []TerminalDIDEntry{
	cleanupDID("bunny_video_jobs", "owner_did", "owner", "Bunny cleanup authority remains until the remote copy is deleted", "id"),
	deleteDID("account_deletion_operations", "owner_did", "owner", "id"),
	cleanupDID("account_deletion_safety_tombstones", "owner_did", "owner", "exact-key cleanup authority remains until uncertainty converges", "id"),
	deleteDID("account_age_eligibility", "account_did", "owner", "account_did"),
	deleteDID("account_age_eligibility_events", "account_did", "owner", "id"),
	deleteDID("account_home_feed_preferences", "account_did", "owner", "account_did"),
	deleteDID("account_language_preferences", "account_did", "owner", "account_did"),
	deleteDID("account_onboarding_completions", "account_did", "owner", "account_did"),
	deleteDID("account_policy_acceptances", "account_did", "owner", "account_did"),
	deleteDID("actor_mutes", "owner_did", "owner", "owner_did", "subject_did"),
	deleteDID("actor_mutes", "subject_did", "subject", "owner_did", "subject_did"),
	deleteDID("atproto_identity_cache", "did", "owner", "did"),
	deleteDID("atproto_identity_refresh_state", "did", "owner", "did"),
	cleanupDID("auth_auxiliary_cleanup_jobs", "owner_did", "owner", "remote revocation cleanup remains durable after local denial", "id"),
	deleteDID("bluesky_profile_links", "did", "owner", "uri"),
	deleteDID("bluesky_profiles", "did", "owner", "did"),
	cleanupDID("billing_accounts", "owner_did", "owner", "subscription deletion participant closes owner billing authority", "id"),
	cleanupDID("billing_licenses", "assigned_did", "beneficiary", "subscription deletion participant clears beneficiary assignment", "id"),
	deleteDID("chat_accounts", "owner_did", "owner", "owner_did"),
	deleteDID("chat_sync_state", "owner_did", "owner", "owner_did"),
	deleteDID("chat_view_activity", "owner_did", "owner", "owner_did", "child_token_hash"),
	deleteDID("chat_conversation_state", "owner_did", "owner", "owner_did", "conversation_id"),
	deleteDID("chat_message_dedupe", "owner_did", "owner", "owner_did", "conversation_id", "message_id"),
	deleteDID("chat_notifications", "owner_did", "owner", "owner_did", "id"),
	deleteDID("chat_push_deliveries", "owner_did", "owner", "owner_did", "id"),
	deleteDID("chat_continuations", "owner_did", "owner", "owner_did", "id"),
	deleteDID("chat_operations", "owner_did", "owner", "owner_did", "operation_id"),
	deleteDID("craftsky_business_events", "owner_did", "owner", "owner_did", "rkey"),
	deleteDID("craftsky_business_profiles", "owner_did", "owner", "owner_did"),
	deleteDID("craftsky_business_record_tombstones", "owner_did", "owner", "uri"),
	deleteDID("craftsky_post_mentions", "mentioned_did", "mentioned", "post_uri", "mentioned_did"),
	deleteDID("craftsky_posts", "did", "owner", "uri"),
	deleteDID("craftsky_profiles", "did", "owner", "did"),
	deleteDID("craftsky_recent_searches", "viewer_did", "owner", "id"),
	deleteDID("craftsky_sessions", "account_did", "owner", "token_hash"),
	deleteDID("follower_growth_snapshots", "profile_did", "owner", "profile_did", "snapshot_date"),
	deleteDID("external_safety_appeal_links", "verified_owner_did", "owner", "intake_id"),
	deleteDID("image_blob_sources", "source_did", "owner", "blob_cid", "source_uri", "source_cid"),
	deleteDID("instagram_account_links", "owner_did", "owner", "id"),
	anonymizeDID("instagram_audit_events", "owner_did", "owner", "DID-free security history is retained without a subject identifier", "id"),
	deleteDID("instagram_automatic_follow_ledger", "importer_did", "actor", "id"),
	deleteDID("instagram_automatic_follow_ledger", "target_did", "target", "id"),
	deleteDID("instagram_graph_imports", "owner_did", "owner", "id"),
	deleteDID("instagram_post_imports", "owner_did", "owner", "owner_did", "source_key"),
	deleteDID("instagram_identity_claims", "owner_did", "owner", "id"),
	deleteDID("instagram_private_suggestions", "importer_did", "actor", "id"),
	deleteDID("instagram_private_suggestions", "target_did", "target", "id"),
	deleteDID("instagram_reconciliation_jobs", "owner_did", "owner", "id"),
	deleteDID("instagram_reconciliation_jobs", "target_did", "target", "id"),
	deleteDID("instagram_verification_attempts", "owner_did", "owner", "id"),
	deleteDID("moderation_outputs", "source_did", "source", "id"),
	deleteDID("moderation_outputs", "subject_did", "subject", "id"),
	deleteDID("moderation_cases", "owner_did", "owner", "id"),
	deleteDID("moderation_cases", "subject_did", "subject", "id"),
	deleteDID("moderation_account_standings", "owner_did", "owner", "owner_did"),
	deleteDID("moderation_case_strikes", "owner_did", "owner", "case_id"),
	deleteDID("moderation_reports", "reporter_did", "reporter", "id"),
	deleteDID("moderation_reports", "subject_did", "subject", "id"),
	deleteDID("moderation_restoration_outbox", "target_did", "target", "moderation_output_id"),
	deleteDID("notification_events", "actor_did", "actor", "id"),
	deleteDID("notification_events", "recipient_did", "recipient", "id"),
	deleteDID("notification_preferences", "account_did", "owner", "account_did", "category"),
	deleteDID("notification_seen_state", "account_did", "owner", "account_did"),
	deleteDID("oauth_auth_requests", "account_deletion_owner_did", "deletion_owner", "state"),
	deleteDID("oauth_auth_requests", "owner_did", "owner", "state"),
	deleteDID("oauth_handoff_exchanges", "owner_did", "owner", "id"),
	deleteDID("oauth_sessions", "account_did", "owner", "account_did", "session_id"),
	deleteDID("operator_oauth_attempts", "did", "operator", "state"),
	deleteDID("owner_effect_attempts", "owner_did", "owner", "operation_id"),
	retainDID("owner_lifecycles", "owner_did", "owner", "irreversible terminal visibility tombstone", "owner_did"),
	retainDID("owner_purge_components", "owner_did", "owner", "fixed terminal purge completion ledger", "owner_did", "owner_generation", "component", "did_role"),
	deleteDID("pds_verification_leases", "repo_did", "repository", "repo_did"),
	deleteDID("pds_command_steps", "repo_did", "repository", "command_id", "plan_version", "ordinal"),
	deleteDID("pds_command_tombstones", "owner_did", "owner", "owner_did", "operation_kind", "scoped_key_hash"),
	deleteDID("pds_commands", "expected_owner_did", "expected_owner", "id"),
	deleteDID("pds_commands", "expected_target_did", "expected_target", "id"),
	deleteDID("pds_commands", "owner_did", "owner", "id"),
	deleteDID("pds_set_aggregates", "actor_did", "actor", "kind", "actor_did", "scope_key"),
	deleteDID("pds_set_aggregates", "subject_did", "subject", "kind", "actor_did", "scope_key"),
	deleteDID("pds_set_sources", "actor_did", "actor", "source_uri"),
	deleteDID("pds_set_sources", "subject_did", "subject", "source_uri"),
	deleteDID("post_publication_state", "owner_did", "owner", "uri"),
	deleteDID("post_publication_mentions", "recipient_did", "recipient", "post_uri", "recipient_did"),
	deleteDID("profile_customisations", "owner_did", "owner", "owner_did"),
	deleteDID("profile_image_candidates", "profile_did", "owner", "profile_did", "slot"),
	deleteDID("profile_pins", "owner_did", "owner", "owner_did", "slot"),
	deleteDID("push_account_subscriptions", "account_did", "recipient", "id"),
	deleteDID("saved_post_folders", "owner_did", "owner", "id"),
	deleteDID("saved_posts", "owner_did", "owner", "owner_did", "post_uri"),
	cleanupDID("scheduled_post_cleanup_jobs", "owner_did", "owner", "object deletion intent remains until absence is proven", "id"),
	deleteDID("scheduled_post_media", "owner_did", "owner", "id"),
	deleteDID("scheduled_post_object_attempts", "owner_did", "owner", "upload_attempt_id"),
	deleteDID("scheduled_post_publication_tombstones", "owner_did", "owner", "schedule_id"),
	deleteDID("project_collections", "owner_did", "owner", "uri"),
	deleteDID("collection_publication_targets", "owner_did", "owner", "operation_key"),
	deleteDID("scheduled_posts", "owner_did", "owner", "id"),
	retainDID("safety_incident_subjects", "owner_did", "owner", "restricted incident linkage remains subject to safety retention and legal holds", "incident_id", "subject_uri", "image_slot"),
	retainDID("safety_operators", "did", "operator", "operator identity and audit linkage are retained independently of consumer membership; terminal DIDs are denied by operator authentication", "did"),
	deleteDID("index_repository_jobs", "did", "owner", "id"),
	deleteDID("index_source_records", "did", "owner", "uri"),
}

// TerminalDIDInventory returns the complete immutable-by-convention schema
// inventory. The slice and nested key-column slices are copied so callers
// cannot weaken the catalogue used by Terminalize.
func TerminalDIDInventory() []TerminalDIDEntry {
	inventory := make([]TerminalDIDEntry, len(terminalDIDInventory))
	for index, entry := range terminalDIDInventory {
		inventory[index] = entry
		inventory[index].KeyColumns = append([]string(nil), entry.KeyColumns...)
	}
	return inventory
}

// TerminalPurgeCatalogue is the one package-owned, fixed-size ledger
// catalogue. Terminalize never accepts caller-selected security coverage.
func TerminalPurgeCatalogue() []PurgeComponent {
	components := make([]PurgeComponent, 0, len(terminalDIDInventory))
	for _, entry := range terminalDIDInventory {
		components = append(components, PurgeComponent{
			Component: entry.Component,
			DIDRole:   entry.Role,
		})
	}
	canonical, err := canonicalPurgeComponents(components)
	if err != nil || len(canonical) != len(components) {
		panic("ownerlifecycle: invalid or duplicate terminal DID inventory")
	}
	return canonical
}
