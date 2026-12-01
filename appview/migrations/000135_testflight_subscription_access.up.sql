-- Keep the provider's reported environment for billing history and diagnostics.
-- Production access also includes mapped Apple sandbox subscriptions.
CREATE FUNCTION appview_subscription_environment_matches(
    candidate_environment TEXT,
    provider_environment TEXT,
    provider_store TEXT,
    mapped_app_id TEXT
) RETURNS BOOLEAN LANGUAGE SQL IMMUTABLE AS $$
    SELECT provider_environment = candidate_environment
        OR (candidate_environment = 'production'
            AND provider_environment = 'sandbox'
            AND provider_store = 'app_store'
            AND mapped_app_id IS NOT NULL)
$$;

CREATE OR REPLACE FUNCTION appview_effective_subscription_access(
    candidate_environment TEXT,
    as_of TIMESTAMPTZ DEFAULT statement_timestamp()
) RETURNS TABLE (
    owner_did TEXT,
    tier TEXT,
    gives_access BOOLEAN,
    access_ends_at TIMESTAMPTZ
) LANGUAGE SQL STABLE AS $$
    SELECT DISTINCT ON (source.owner_did)
        source.owner_did,source.tier,source.gives_access,source.access_ends_at
    FROM (
        SELECT license.assigned_did AS owner_did,license.tier,
            COALESCE(subscription.gives_access
            AND subscription.app_id IS NOT NULL
            AND subscription.mapped_tier=license.tier
            AND subscription.anomaly='none'
            AND customer.owner_did=license.assigned_did AND customer.state='active',false) AS gives_access,
            subscription.current_period_ends_at AS access_ends_at
        FROM billing_licenses license
        JOIN provider_subscriptions subscription ON subscription.id=license.provider_subscription_id
        JOIN billing_accounts customer ON customer.id=subscription.billing_account_id
        WHERE license.assigned_did IS NOT NULL
          AND appview_subscription_environment_matches(candidate_environment,subscription.environment,subscription.store,subscription.app_id)
          AND subscription.store <> 'promotional'
        UNION ALL
        SELECT customer.owner_did,grant_access.tier,true,grant_access.expires_at
        FROM billing_promotional_grants grant_access
        JOIN billing_accounts customer ON customer.id=grant_access.billing_account_id
        WHERE customer.state='active' AND customer.owner_did IS NOT NULL
          AND grant_access.environment=candidate_environment AND grant_access.gives_access
          AND (grant_access.expires_at IS NULL OR grant_access.expires_at > as_of)
    ) AS source
    ORDER BY source.owner_did,source.gives_access DESC,
        CASE source.tier WHEN 'business' THEN 2 WHEN 'plus' THEN 1 ELSE 0 END DESC,
        source.access_ends_at DESC NULLS FIRST
$$;
