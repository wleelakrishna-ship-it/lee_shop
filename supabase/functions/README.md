# Work Hire payment Edge Functions (Phase 4, test mode only)

Two functions implement the server side of test-mode Razorpay checkout for Work Hire:

- `work-hire-payments` — customer checkout/reconciliation and service-role/admin batch jobs.
- `work-hire-webhook` — Razorpay webhook verification, durable inbox write and processing.

**Status:** written in `lee_shop_clone`, **not deployed or executed live**. The Phase 4 SQL
(`supabase/manual/work_hire_phase4_setup.sql`) is also unapplied. Do not deploy or call real
Razorpay APIs until the owner approves, the SQL is applied, and test-mode credentials are
configured in the server secret store.

## Required server environment

Configure these as Supabase Edge Function secrets (never in Flutter, `env/dev.json`, Android
resources or source control):

| Secret | Purpose |
|---|---|
| `SUPABASE_URL` | Project URL (provided by Supabase runtime) |
| `SUPABASE_SERVICE_ROLE_KEY` | Service-role key for backend RPCs (server only) |
| `RAZORPAY_KEY_ID` | Razorpay **test** key ID (`rzp_test_...`) |
| `RAZORPAY_KEY_SECRET` | Razorpay **test** key secret |
| `RAZORPAY_WEBHOOK_SECRET` | Dedicated webhook signing secret |
| `WORKER_HIRING_ENABLED` | `true` only when Work Hire is enabled |
| `WORKER_HIRING_PAYMENT_MODE` | Must be `test` (any other value fails closed) |
| `WORKER_HIRING_LIVE_PAYMENTS_ENABLED` | Must be `false` (hard-gated) |
| `WORKER_HIRING_PAYOUTS_ENABLED` | Must be `false` (hard-gated) |

`WORKER_HIRING_PAYMENT_MODE=live`, live payments or payouts enabled are rejected by config and
by database CHECK constraints. Flutter receives only the server-returned public `rzp_test_...`
key ID and order data.

## `work-hire-payments` API (POST JSON)

Success responses are JSON. Errors use `{"error":{"code":"...","message":"..."}}` with safe,
already-redacted messages. Client auth is the Supabase user JWT; `service_role` may call admin
and batch actions. Actions:

| `action` | Who | Body | Result |
|---|---|---|---|
| `create_order` | Customer (or service) | `booking_id, purpose, request_key` | `PaymentOrderModel` JSON (`attempt_id, gateway_order_id, gateway_key_id, amount_paise, currency, status, provider, test_mode, ...`) |
| `verify` | Customer | `booking_id, attempt_id, razorpay_order_id, razorpay_payment_id, razorpay_signature, request_key` | Booking JSON + `payment_result` |
| `reconcile` | Customer | `booking_id, attempt_id, request_key` | Booking JSON + `payment_result` |
| `reconcile_due` | Service role only | `limit` | `{processed, results}` |
| `process_refunds` | Admin or service role | `limit` | `{claimed, results}` |
| `reconcile_refunds` | Admin or service role | `limit` | `{checked, results}` |
| `admin_refund` | Admin or service role | `booking_id, amount_paise, reason, request_key` (+ `actor_id` for service role) | `{refund_id, booking_id, amount_paise, status, provider}` |

Key behaviors:

- `create_order` begins a durable server operation, calls Razorpay test Orders API and persists
  the provider order ID before returning checkout data. Ambiguous/timeout outcomes return
  `PROVIDER_AMBIGUOUS` (503) and are reconciled instead of blindly creating another order.
- `verify` checks Razorpay checkout signature against the **stored server order ID** using
  constant-time comparison, then queries the authenticated provider payment and matches order,
  environment, amount, currency and status. An authorized payment is not treated as captured.
  Extra or late captures are recorded and reconciled/refunded, never fulfilled twice.
- `reconcile` fetches current provider state for an attempt and resolves ambiguous/lost
  callbacks. `external wallet`/unknown/failure callbacks are refreshed from the server before
  the app shows failure or offers retry.
- Webhook events are verified against the raw request bytes with `RAZORPAY_WEBHOOK_SECRET`,
  deduplicated in `work_gateway_events` by provider + event ID + payload hash, processed
  idempotently and redacted before storage.
- Refunds move `REQUESTED → PROCESSING → PROCESSED` (or `FAILED` /
  `RECONCILIATION_REQUIRED`) only after provider confirmation. Retries reuse the operation key
  persisted before the provider call; ambiguous responses reconcile instead of blind retries.
  Cumulative refunds cannot exceed the captured amount.
- `work-hire-webhook` is deployed with `--no-verify-jwt` (Razorpay does not send a Supabase
  JWT); it validates the Razorpay signature itself and only writes after durable acceptance.

## Local checks

With Node 26+ (no Deno runtime is installed in this workspace):

```powershell
node --test supabase/functions/tests/razorpay.test.ts supabase/functions/tests/backend.test.ts
```

This exercises the pure TypeScript helpers (`razorpay.ts`, signature verification, outcome
mapping, request validation) and the shared backend helpers with a mocked `fetch`/explicit env
(`backend.ts`: PostgREST error mapping including `WH429` -> 429 `RATE_LIMITED`, safe error
responses, auth/service-token guards, and `requireAdminPermission` using
`work_hire_admin_has_permission`). It is **not** a substitute for Deno typechecking/execution,
local Supabase, or a real Razorpay test-mode transaction. The action-to-permission wiring in
`work-hire-payments/index.ts` is only statically reviewed until a Deno runtime is available.

## Deployment / live run (requires owner approval)

1. Back up the project and apply `supabase/manual/work_hire_phase3_setup.sql`,
   `supabase/manual/work_hire_phase4_setup.sql` then `supabase/manual/work_hire_phase5_setup.sql`
   in a controlled environment (Phase 5 adds the admin permission checks used by `admin_refund`,
   `process_refunds` and `reconcile_refunds`).
2. Set the function secrets above with Razorpay **test-mode** credentials only.
3. Deploy `work-hire-payments` (JWT verification on) and `work-hire-webhook`
   (`--no-verify-jwt`), then configure the Razorpay test webhook URL and secret.
4. Run one authorized Razorpay test-mode payment and one test refund; record transaction/refund
   IDs and webhook delivery evidence as the Phase 4 provider evidence.
5. Schedule `reconcile_due`, `process_refunds` and `reconcile_refunds` sweeps with the service
   role (for example `pg_cron` + `pg_net`, or an approved scheduler).
6. Native Razorpay checkout must still be verified on a real Android device/emulator in gateway
   test mode before any release claim.

Never enable live payments or payouts in this phase.
