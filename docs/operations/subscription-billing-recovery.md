# Subscription identity and recovery

Subscriptions belong to one CraftSky DID. AppView stores one stable private
RevenueCat customer UUID for that DID. Flutter keeps the UUID in memory for
signed-in sessions that have loaded billing. AppView is the identity and
paid-access authority.
There is no billing-holder selection or licence assignment. See
[ADR 027](../adr/027-per-did-subscriptions.md).

## New installation and account switching

Sign in with the original CraftSky account. `PUT /v1/billing/account` is
idempotent by DID and returns the original customer UUID. The client identifies
RevenueCat with that UUID, serializing SDK identity changes with purchase,
restore and management operations. An account switch invalidates delayed UI
results; it never reassigns provider transactions. Keep RevenueCat configured
with **Keep with original App User ID** for production and sandbox. Do not use
anonymous checkout, redemption links or receipt transfers.

Flutter discards older cached billing UUIDs when loading the secure session
snapshot. After a local database reset, sign in again to obtain the current
AppView identity. Preserve the production AppView mapping when recovering
existing purchases.

With the existing subscription integration flag enabled, customer setup starts
after an account becomes active and its onboarding and eligibility checks have
completed. This covers sign-in, switching accounts and restoring a signed-in
session on launch. It runs separately from account readiness; network, provider
or store errors must not prevent normal sign-in or switching. Guests and
disabled integrations do not initiate this background setup.

AppView durably queues initial customer registration when it ensures the UUID.
Its RevenueCat worker creates the exact identified customer if absent, so web
accounts and accounts blocked by a native store conflict can still be
registered. Repeated setup preserves pending work and retry backoff, and does
not repeatedly advance completed reconciliation generations. Provider calls run
in the worker, outside the sign-in request. The worker still requires
`REVENUECAT_ENABLED`; changing this lifecycle does not enable the integration.

On mobile, first SDK setup includes the server-issued UUID; later identity
changes use direct identified-to-identified login without SDK logout. SDK work
remains serialized with purchases, restores and management, with current-session
checks around asynchronous boundaries. Billing-screen setup remains available
as a retry and every billing operation still verifies the current identity.

Native SDK activation must wait for that server-issued UUID and a successful
store ownership preflight. Configure the SDK with the UUID explicitly; an
anonymous startup can sync interrupted purchases before the app's own purchase
controls run. Recheck ownership before changing SDK identities. A conflict in
the local Apple or Google account must still allow the app to display AppView's
confirmed subscription and access for the signed-in CraftSky account.

A new independent native purchase also requires explicit store evidence that
there is no current subscription. An existing receipt with the same UUID is not
permission to buy another tier independently: a payment can survive process
death or reinstallation while RevenueCat and AppView are still catching up.
Refresh status or restore purchases in that case. Only the explicit plan-change
path may replace an owned current subscription. SDK startup synchronization and
paywall product-change settings do not substitute for this final store check.

The native preflight reads store transaction ownership before dispatching a
purchase or restore. A conflicting or unverifiable transaction prevents the
operation. This is a safety gate, not proof that a store account cannot change
after the query; test it with the real supported stores before release. Show an
account handle only when ownership has been securely verified. Generic receipt
errors do not identify another DID. Do not collect receipts, tokens or private
customer IDs in support messages.

## Launch Plus offer

Set `REVENUECAT_LAUNCH_PLUS_START_AT` to the launch instant in RFC 3339 format
and `REVENUECAT_LAUNCH_PLUS_ENTITLEMENT_ID` to the internal RevenueCat ID of the
active `plus` entitlement in the `craftsky-appview-prod-config` environment
group. Configure both before the launch instant. The offer uses
`REVENUECAT_ENABLED=true` and `REVENUECAT_ENVIRONMENT=production`. The v2
server key needs `customer_information:customers:read_write` to create customers
and grant access, and `project_configuration:entitlements:read` to verify the
entitlement maps to Plus before the first grant. Use a separate RevenueCat
project to test real promotional grants before launch because RevenueCat records
these grants in its production environment. [Customer API](https://www.revenuecat.com/docs/api-v2/customer#grant-an-entitlement-to-a-customer) [Entitlement API](https://www.revenuecat.com/docs/api-v2/entitlement#get-an-entitlement)

AppView reserves the first 1,000 places in committed onboarding order for
accounts first created in CraftSky at or after the launch instant. People who
join with an existing AT Protocol account qualify when their CraftSky account is
new. The six calendar months run from reservation. The worker uses the stable
AppView customer UUID, reuses the recorded expiry across retries, and queues
ordinary billing reconciliation after it confirms the RevenueCat grant. Plus
access then appears through the existing complimentary access flow on both
clients. The offer carries no charge and expires automatically.

To inspect delivery without exposing customer details, count rows and rows with
`granted_at` set in `billing_launch_plus_grants`. Rows with `slot` set belong to
the capped new-account offer. A reserved slot is retained
after account deletion and cannot be issued again. Remove both launch settings
to pause reservations and grant processing. Previously delivered grants expire
on their original dates. Preserve the allocation table when rolling back the
application and when resuming the offer.

### Give Plus to existing members

After deploying the migration and configuring the launch offer, run this from
the AppView service shell to preview the number of eligible accounts:

```sh
/app/backfill-launch-plus.sh
```

To queue the grants, run:

```sh
/app/backfill-launch-plus.sh --apply
```

The script includes active CraftSky profiles whose account was created before
`REVENUECAT_LAUNCH_PLUS_START_AT`, including members who have never opened
billing. These grants use the same RevenueCat worker and have their own
six-month expiry from the time they are queued. They use none of the 1,000
new-account slots. Paid subscriptions continue billing under their existing
terms alongside the grant. If the command is interrupted, rerun it to queue members
who are still missing a grant. Previously queued members retain their original
expiry. The script reports queued counts. AppView confirms delivery separately.

## Web checkout

Use RevenueCat's **Stripe Billing** integration and shared published paywalls.
Enable **Use Managed Payments when available**; ordinary Stripe Billing fallback
is accepted. CraftSky retains merchant/tax responsibility on fallback purchases.
Paddle rejected CraftSky and is not an available provider. Keep Stripe server
credentials out of both client build configurations.

Configure these AppView settings together, or leave all absent to disable web
checkout:

| Setting | Purpose |
| --- | --- |
| `REVENUECAT_WEB_PUBLIC_API_KEY` | Public Stripe app SDK key: `strp_sb_` for sandbox, `strp_` for production |
| `STRIPE_SECRET_KEY` | Server-only Stripe key for the environment selected by `REVENUECAT_ENVIRONMENT` |
| `STRIPE_ACCOUNT_ID` | Expected direct Stripe merchant account, verified before session creation |
| `STRIPE_PUBLISHABLE_KEY` | Same-account, matching-mode publishable key for Embedded Checkout |
| `STRIPE_PLUS_PRICE_ID` | Approved recurring Plus price |
| `STRIPE_BUSINESS_PRICE_ID` | Approved recurring Business price |
| `STRIPE_CHECKOUT_SUCCESS_URL` | Fixed web destination after checkout completion |
| `STRIPE_CHECKOUT_CANCEL_URL` | Fixed web destination after leaving checkout |
| `STRIPE_BILLING_RETURN_URL` | Fixed web destination after leaving the Customer Portal |

`STRIPE_PORTAL_CONFIGURATION_ID` optionally selects an approved Customer Portal
configuration. Keep upgrades, downgrades and quantity changes disabled while web
tier changes remain deferred.

Local sandbox checkout may return to fixed `http://localhost`, `127.0.0.1` or
`[::1]` URLs with a chosen local port. Remote HTTP URLs remain invalid, and
production always requires HTTPS. The local web app still uses Stripe's actual
sandbox Checkout; it does not simulate a successful payment in the client.

Add the RevenueCat Stripe app to `REVENUECAT_APP_IDS` and map its **internal
RevenueCat product IDs** (`prod...`) to that app and tier in
`REVENUECAT_PRODUCT_MAPPINGS`. AppView reconciles the v2 subscription's
`product_id`. Imported Stripe products use a Stripe price ID (`price_...`) as
their store identifier; that identifier belongs in the corresponding
`STRIPE_*_PRICE_ID` setting, not the RevenueCat product mapping. Use actual
provider read-back for both identifiers.
Attach each product to its `plus` or `business` entitlement. Configure external
purchase tracking to read `app_user_id` metadata, recognize paid invoices and
reject incomplete, unpaid/delinquent and paused imports. The same UUID must be
present in Checkout Session metadata and subscription metadata. Disable anonymous
redemption and use the six documented Stripe events plus its endpoint signing
secret. The separate RevenueCat-to-AppView production webhook requires matching
authorization and signing configuration; inspect its environment filters and
restrict development receivers before accepting live events. See
[provider setup](../changes/2026-11-13-per-did-subscriptions/provider-setup.md).

For TestFlight, include sandbox events in delivery to the production AppView
webhook. Keep `REVENUECAT_ENVIRONMENT=production` and use the existing Apple App
Store product mappings. RevenueCat reports TestFlight purchases as Apple sandbox
transactions, the same classification used for other Apple sandbox purchases.
Existing purchases are evaluated on the next account refresh or scheduled
reconciliation. [RevenueCat webhook setup](https://www.revenuecat.com/docs/integrations/webhooks)

New purchases use RevenueCat's Web SDK. Attach the Stripe app's Plus/Business
products to the respective existing offering's `$rc_monthly` package, alongside
the native products. The same published paywalls render on mobile and web.
`POST /v1/billing/web-paywall` accepts only a paid tier, performs authenticated
owner preflight and returns the private UUID, public SDK key and offering with
`Cache-Control: no-store`. The SDK is configured only with that identified UUID.
A production key is rejected against sandbox access and vice versa.

The web subscription page reads `GET /v1/billing/web-prices` independently of
account access and reconciliation. This authenticated, read-only endpoint returns
only each tier's amount in currency minor units, currency and tax behavior from
the exact configured Stripe Checkout prices. AppView validates the merchant,
live/test mode and active fixed monthly licensed price, and caches valid catalog
reads for five minutes. No customer ID or provider price ID is returned. If the
catalog is unavailable, the client shows **Price unavailable** and retries when the page is reopened or
restored; existing access and checkout guards remain independent. The web page
omits the manual refresh control and last-checked timestamp.
Native prices continue to come from the current RevenueCat store offerings.

The web SDK loads when opening a modal paywall bottom sheet, with a maximum
width of 720px and rounded top corners. Purchase selection switches to the
larger Stripe checkout modal (up to 1200px wide); cancelling within provider checkout restores the
sheet. The paywall and checkout have separate SDK render targets, preserving
paywall state. Escape dismisses the complete flow; the larger checkout also has a sticky
**Close checkout** control. The bottom sheet also dismisses on a backdrop click,
but content clicks and drags from inside the sheet do not dismiss it. Server state is rechecked before
every SDK purchase. Closing or switching accounts tears down the identified UI;
late results cannot update a different account. The browser account lock prevents
cooperating tabs from opening another paywall. CSP permits Stripe payment frames
and the shared paywall fonts at `fonts.pawwalls.com`.

RevenueCat owns new SDK sessions and retry behavior. AppView's durable operation
table does not track them; its pending flag/cancel endpoint cannot recover an
SDK-created unpaid session. Do not claim a browser lock serializes cross-device
purchases. Sandbox acceptance must cover uncertain payments and cross-device
races before production activation. A successful SDK purchase requests server
reconciliation and never directly unlocks a feature.

### Retained direct Stripe checkouts

`POST /v1/billing/web-checkout` resumes an attempt AppView already recorded.
New web purchases start through the RevenueCat Web SDK. Recovery retains its
strict Managed Payments validation. Migration `000127` preserves embedded versus
hosted arguments so uncertain retries can reuse the original Stripe idempotency
parameters.

`POST /v1/billing/web-checkout/cancel` accepts no customer/session identifier or
request body. It resolves the authenticated account's original operation and
expires only a verified open session. The pending flag clears only after a
provider-confirmed expiration. A completed or ambiguous payment stays protected.
Use **Cancel pending purchase** on either subscription page to recover an
abandoned unpaid checkout; this action does not cancel active subscriptions.

Migration `000125` adds durable pending web-checkout operations. Work is fenced
per billing account and environment. Retries recover the existing session or
reuse its stored request and Stripe idempotency key after an uncertain response.
The migration's rollback refuses a nonempty checkout-operation table; recovery
records for potentially payable sessions must not disappear during rollback.
Checkout and portal dispatch serialize with suspension changes through a
moderation-standing lock bounded to 30 seconds. Recovery uses the operation
committed before the original provider request. Read-only reconciliation of a
known session remains available while suspended or awaiting deletion.
A different tier while an existing checkout remains payable returns
`web_checkout_pending`. Only a provider-observed expired session releases an
unused checkout. After completed payment, another checkout also requires
Stripe's subscription to be canceled and fresh RevenueCat state to establish
that the paid period no longer blocks checkout. The first canceled observation
queues and records a new reconciliation generation; that generation must finish
before cleanup. A recently completed older generation cannot satisfy this gate.
Neither local expiry time nor
a browser cancel redirect is sufficient.

`BillingState.webCheckoutPending` reflects any retained checkout operation for
the billing account, across sandbox and production. It remains true when Stripe
configuration is disabled. Native purchase controls use it to block a new store
purchase before RevenueCat has indexed the web payment. New RevenueCat paywalls stay blocked until the operation is resolved; do not
clear the operation to make the flag disappear.

Web plan changes are deferred. An account with an active, cancelled-but-current,
pending, ambiguous or stale subscription cannot start another checkout. Cancel
through Stripe's Customer Portal, retain access through expiry,
then choose the other plan. Native subscriptions are managed through their
original store. A success redirect does not grant paid access: reconcile with
RevenueCat and read AppView access. Mobile apps contain no web purchase links
or instructions.

### Pending or uncertain Stripe operation

Inspect the billing account's pending operation and Stripe session with
authorized private tooling. Preserve the original customer UUID and operation
identity. A retry with a known session queries Stripe; a lost create response
must reuse the original idempotency key and frozen request. Unknown-session
operations older than 23 hours remain blocked because Stripe's idempotency
retention is bounded. Do not delete the pending row, clear its operation ID or
switch tiers to force a new payment session. Find and resolve the original
provider result and reconcile RevenueCat before a reviewed recovery action.
The persisted attempt is pinned to `STRIPE_ACCOUNT_ID`; do not point an
unresolved attempt at a different merchant when rotating configuration.

Account deletion is blocked by **any** unresolved checkout operation, across
environments. Reconciliation's resolver may read a known provider session and
clear an operation only after its terminal outcome is established. It does not
create a remote session for an unknown-response operation while the account is
`deletion_pending`. An absent provider configuration, unavailable environment
or unknown session keeps the deletion gate closed; it is not evidence that no
payment can occur.

The current web deletion gate is conservative: a completed checkout remains
retained until Stripe reports its subscription canceled and fresh RevenueCat
state no longer shows a current paid period. A subscription canceled at period
end can therefore delay account deletion until that period ends. Do not remove
the checkout record to bypass this gate; validate this behavior in the
application sandbox before live activation.

Use fresh-state reconciliation after completed payment or cancellation. A
checkout return page only reports navigation; AppView's reconciled access is
authoritative. Keep pending state if Stripe or RevenueCat cannot establish a
terminal result.

### Customer-specific subscription management

`POST /v1/billing/web-management` returns `{url}` for a short-lived Stripe
Customer Portal session. For SDK-created purchases, AppView lists subscriptions
for the authenticated DID's private RevenueCat UUID and requires a complete,
unambiguous Stripe subscription in the configured environment. Its
`store_subscription_identifier` resolves a Stripe subscription or subscription
item through the configured merchant credentials. An `si_` item is resolved to
its verified `sub_` parent; Stripe's subscription ID, environment and customer
are verified before creating the portal. Server and clients accept only Stripe's
customer-specific `/p/session/{token}` and `/p/session?secret={token}` formats.
The latter allows exactly one nonempty URL-safe secret, with no extra query
parameters or fragment; both remain private, short-lived capabilities. No persisted checkout mapping
is needed. The retained direct-checkout resolver remains available when no
RevenueCat management provider is configured.

The clients cannot supply a customer or subscription ID. Missing, ambiguous or
mismatched provider evidence fails closed with `web_management_unavailable`.
Native store purchases use RevenueCat Customer Center on mobile and the store's
management page on web. Manage and Upgrade/Downgrade on an existing paid plan
open its provider management flow, rather than creating a second checkout.

Do not use Stripe's static email-login portal as the per-DID management flow.
When multiple Stripe customers share an email, Stripe's no-code login selects
the most recent active customer rather than the authenticated CraftSky DID.
The static portal URL created during sandbox preparation is therefore a
historical setup artifact, not a live management destination. Remove it from
RevenueCat's management configuration before live activation unless replaced
with an authenticated account-specific flow. See [Stripe's portal login
behavior](https://docs.stripe.com/customer-management/activate-no-code-customer-portal).

Both CraftSky sandbox and live portal configurations enable price switching
between the approved Plus and Business monthly prices (£2.49 and £8.99 GBP).
Quantity changes and promotion-code updates remain disabled. Existing billing
behaviour is preserved: no proration charges/credits, unchanged billing cycle,
and the new recurring price applies at the next billing period. Changing this
policy is a separate deliberate billing-configuration change. Enabling these
controls does not itself update any customer's subscription.

The server fixes the portal return URL and optional portal configuration. Portal
URLs are capabilities: do not cache, persist or log them. Account switching must
discard delayed checkout and management responses.

## Triage and recovery boundaries

1. Distinguish an expired CraftSky sign-in (`401`) from missing billing identity.
2. Read the authenticated DID's AppView customer and compare its UUID with the
   correct RevenueCat project/environment using authorized support tools.
3. Check provider ownership, current/pending subscriptions, reconciliation
   generation and AppView effective tier. A different signed-in local account
   is not evidence that it owns the store receipt.
4. Retain request IDs in private support records. Never log checkout URLs,
   provider credentials, payment payloads or private customer UUIDs.
5. If server identity/history is missing or inconsistent, leave purchases
   blocked. Do not create a replacement customer, transfer a receipt or edit
   owner DIDs as an improvised fix. Verify ownership and inspect backup/provider
   history before proposing a reviewed recovery action.

The forward per-DID migration refuses cross-DID legacy allocations and
concurrent paid subscriptions rather than moving access silently. Resolve those
cases explicitly before deploying. Account deletion still requires provider
billing to be resolved; removing the app or a local DID session does not cancel
Apple, Google or Stripe billing. For database loss, use the
[production recovery runbook](production-render.md).
