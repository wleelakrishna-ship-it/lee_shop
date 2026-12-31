# Phase 4 — Test-mode payments

Date: 2026-12-24
Scope: Work Hire Phase 4 only, additive to the existing app and Phase 1–3 objects.
SQL status: **`supabase/manual/work_hire_phase4_setup.sql` is written (2,325 lines) but NOT applied** to remote project `ozqktruzxyjcozalsbqj` or any local database. Edge Functions are **written but NOT deployed or executed live** (no Deno runtime, no local Supabase/Docker, no authorized Razorpay test credentials).
Provider evidence: **none obtained** — no authorized Razorpay test account/credentials/webhook were available, so no real test-mode transaction, webhook delivery or refund was executed. Native `razorpay_flutter` checkout remains unverified on a device/emulator (none available).

## What changed

### Database (manual additive script, unapplied, service-role backend RPCs)
`supabase/manual/work_hire_phase4_setup.sql` (run **after** `work_hire_setup.sql`, `work_hire_phase2_setup.sql`, `work_hire_phase3_setup.sql`):

- Widens `work_payment_attempts` provider/status checks for Razorpay test mode (`CREATED`, `ORDER_READY`, `PENDING`, `AUTHORIZED`, `CAPTURED`, `FAILED`, `RECONCILIATION_REQUIRED`, keeping Phase 3 statuses/rows), adds provider order/payment metadata and one active gateway attempt per booking/purpose (partial unique index excludes old fake rows).
- Widens `work_refund_obligations` for `PROCESSING`, `PROCESSED`, `FAILED`, `RECONCILIATION_REQUIRED` (keeping legacy statuses), adds provider refund id, operation key, provider payment id/status, failure reason, attempt counter and `processed_at`; provider inherited from the captured attempt.
- Adds `work_hire_payment_settings` singleton with **test mode only** CHECK constraints (`live payments` and `payouts` forced disabled), `work_gateway_events` durable webhook inbox (unique provider + event id + payload hash, redacted payload only, processing/dead-letter metadata) and `work_payment_reconciliation_cases`.
- Replaces `_work_hire_obligate_refund` (same signature, provider-aware) so worker rejection, acceptance timeout, approved cancellation and late capture create a single refund obligation per captured transaction, preventing cumulative refunds above captured amount.
- Adds **SECURITY DEFINER RPCs granted ONLY to `service_role`** for order begin/attach/ambiguous outcome, attempt lookup, verified payment result/capture-once fulfillment, reconciliation, webhook inbox/process/dead-letter, admin refund request, refund claim/list/result and server runtime settings. Existing Phase 3 fake RPCs remain granted to `authenticated` with unchanged behavior; no existing table/row/policy/trigger/function was dropped or renamed.

### Backend Edge Functions (written, not deployed)
- `supabase/functions/_shared/config.ts`: fail-closed config validation (`WORKER_HIRING_PAYMENT_MODE=test`, live payments false, payouts false, `rzp_test_` key check, required server secrets only).
- `supabase/functions/_shared/razorpay.ts`: HMAC-SHA256 checkout signature verification against the stored server order ID with constant-time comparison, raw-byte webhook signature verification, payment/refund status mapping (authorized is not captured; unknown maps to reconciliation), order/payment validation with amount/currency/order/environment matching, webhook redaction.
- `supabase/functions/_shared/razorpay_api.ts`: authenticated Razorpay test API client for create order/payment fetch/refund create/fetch/refund list, Basic auth from server secrets only, timeouts and ambiguity handling.
- `supabase/functions/_shared/backend.ts`: service-role RPC client, auth context, JSON response/error helpers, service-role self-auth.
- `supabase/functions/work-hire-payments/index.ts`: `create_order`, `verify`, `reconcile`, `reconcile_due` (service only), `process_refunds`, `reconcile_refunds`, `admin_refund`; error contract `{"error":{"code","message"}}`; ambiguous provider outcomes return `PROVIDER_AMBIGUOUS` rather than blindly retrying; extra/late captures are recorded and reconciled/refunded rather than fulfilled twice.
- `supabase/functions/work-hire-webhook/index.ts`: raw-body signature validation, durable inbox acceptance before processing, dedupe/process/dead-letter handling; deploy with `--no-verify-jwt` because Razorpay does not send a Supabase JWT.
- `supabase/functions/tests/razorpay.test.ts`: Node pure-helper tests (7 tests); `supabase/functions/README.md` documents secrets, actions, deployment gates, scheduler and limitations; `.env.example` lists placeholder names only (no credentials).

### Dart — client gateway, models, repository, controllers
- `pubspec.yaml` / `pubspec.lock`: added official `razorpay_flutter: ^1.4.7` (Flutter 3.50.3 / Dart 3.14.3 `flutter pub get` resolved successfully). No secrets are embedded in Dart/assets/Android config; only the server-returned public `rzp_test_...` key ID reaches the SDK.
- `lib/features/worker_hiring/data/payment_gateway.dart`: extended `WorkPaymentGateway` (`providerName`, `isTestMode`, `isFake`, `cancelPendingCheckout`, `dispose`); `PaymentGatewayCallback` extended with order/payment/signature fields, failure info, external wallet and `requiresReconciliation`; `FakeCheckoutGateway` behavior/ref preserved. Added `RazorpayCheckoutSdk` seam + `PluginRazorpayCheckoutSdk` and `RazorpayCheckoutGateway`: registers success/failure/external-wallet listeners once per lifecycle, clears on disposal, refuses non-Razorpay/non-test/live/non-`rzp_test_`/settled/zero-amount/currency-mismatch orders, opens checkout with backend order id, exact paise amount, currency and public key only, validates callback order id against pending order, maps complete success fields to verification proof, and marks missing fields/failure/external-wallet/cancel/stale events as reconciliation-required instead of trusting callbacks.
- `lib/features/worker_hiring/data/models/work_payment_engine_models.dart`: `PaymentOrderModel` status/provider getters (`isFake`, `isRazorpay`, `isReconciliationRequired`, `isCaptured`, `isPending`, `isOrderReady`, `canLaunchRazorpayCheckout` enforcing `rzp_test_`), `copyWith`, `fromJson`; `PaymentConfirmationResult` handles `payment_result` (`reconciliationRequired`, `AUTHORIZED`/`ORDER_READY`/captured getters) and never treats callback/authorization as capture; `RefundRequestResult.fromJson`; `GatewayBatchSummary.fromJson`.
- `lib/features/worker_hiring/data/models/work_booking_engine_models.dart`: refund lifecycle getters/labels/details (`REQUESTED`, `PROCESSING`, `PROCESSED`, `FAILED`, `RECONCILIATION_REQUIRED`, legacy states kept), attempt lifecycle getters/labels/details (`ORDER_READY`, `PENDING`, `AUTHORIZED`, `RECONCILIATION_REQUIRED`, provider labels, legacy fake `Captured (test)` and Phase 3 labels preserved).
- `lib/core/errors/app_exception.dart` / `error_mapper.dart`: `PaymentUnavailableException` + `FunctionException` mapping for Edge error codes (`ORDER_NOT_READY`, `RECONCILIATION_PENDING`, `PAYMENT_SIGNATURE_INVALID`, `PROVIDER_REJECTED` → conflict; `PROVIDER_AMBIGUOUS`/`PROVIDER_UNAVAILABLE`/`PAYMENTS_DISABLED`/`BACKEND_NOT_CONFIGURED`/`SERVICE_UNAVAILABLE`/`BAD_GATEWAY`/`INTERNAL_ERROR` → payment unavailable; fetch/relay/HTTP fallbacks) with user-safe messages and no provider/secret leakage. Existing Postgrest and Work Hire mappings retained.
- Repository interface + `SupabaseWorkerHiringRepository`: `createGatewayOrder`, `verifyGatewayPayment`, `reconcileGatewayPayment`, `requestAdminRefund`, `reconcileDueGatewayPayments`, `processDueGatewayRefunds`, `reconcileDueGatewayRefunds` via `_client.functions.invoke('work-hire-payments', ...)`, response parsing for booking + `payment_result` / batch summaries, client-side input guards.
- Providers: `WorkPaymentOrderController.createGatewayOrder` and `WorkPaymentEngineController.verify`/`reconcile` (in-flight guards, mapped errors, request-key idempotency, invalidation of booking/list/slot providers). Existing fake `createOrder`/`confirm` flow unchanged.

### Dart — UI
- `AdvanceCheckoutScreen`:
  - Fake gateway path preserved exactly (fake test banner copy, outcome selector, `Pay ₹... (test)` label, pending/failure/success/late-capture copy and keys, stable request keys, conflict handling).
  - Razorpay test path selected when the injected gateway is non-fake: separate Razorpay test banner, hides fake outcome selector, calls `createGatewayOrder`, launches Razorpay checkout, sends success proof to `verifyGatewayPayment` only, and **never shows success from the SDK callback alone**.
  - Failure/external-wallet/missing fields/lost callback, app resume during active checkout (`WidgetsBindingObserver` cancels pending checkout), and screen recreation with an unresolved provider attempt all route to `reconcileGatewayPayment` / server refresh before offering retry. `AUTHORIZED`/`PENDING` shows pending card; `RECONCILIATION_REQUIRED` / `RECONCILIATION_PENDING` shows a dedicated reconciliation card with status check and hides pay controls; order-ready without checkout data refreshes the order server-side.
  - Updated stale Phase 3 copy about refunds being "for Phase 4"; final status always comes from the server.
- `BookingDetailScreen`:
  - Refund rows show server status detail/progress copy (requested/processing/processed/failed/reconciliation); stale "processing happens in a later phase" copy replaced with server-authoritative test-mode refund wording.
  - Payment attempts show provider label and Phase 4 status detail.
  - Price/commission card adds **test-only estimated worker share** (`total - commission` in integer paise) with explicit "estimate only, not settled earnings" note and **payouts disabled** note. No transfer action exists. Existing keys/values (e.g. `booking_commission`) unchanged.
  - Note: a dedicated admin refund UI is not added in Phase 4; the backend `admin_refund` action and repository method exist for the Phase 5 admin/reconciliation dashboard.

### Tests
- `test/features/worker_hiring/fake_worker_hiring_repository.dart`: fake Phase 4 provider seams and implementations (gateway order with `provider='razorpay'` + `rzp_test_...`, signature/field verification, capture reuse of server-confirm logic, forced reconciliation, success/pending/order-ready reconciliation outcomes, admin refund idempotency/ownership/amount guards, refund processing/reconciliation sweeps, payment reconciliation sweep, call counters). Existing fake behavior and legacy tests preserved.
- New `test/features/worker_hiring/phase4_payments_test.dart` (**14 tests**):
  - models (2) — order/confirmation status safety, refund/attempt labels/details/legacy states.
  - `RazorpayCheckoutGateway` (4) — public options only + listeners once + disposal clear, missing fields/failure/external wallet/cancel require reconciliation, stale/mismatched events ignored, refuses live/non-test-key/non-Razorpay/settled/invalid orders.
  - error mapping (1) — Edge code mapping, safe unknown errors without secret leakage, network mapping.
  - fake repository/controllers (2) — gateway order/verify/admin refund/idempotency/non-admin rejection; ambiguous verify → reconcile pending → reconcile success.
  - checkout screen (4) — Razorpay success calls server verify and shows verified card; ambiguous verification shows reconciliation then resolves via check status; failure callback reconciles before UI; recreated screen reconciles unresolved provider attempt before retry.
  - booking detail UI (1) — refund progress copy and test-only estimated share/payout-disabled note.
- Existing 264 tests remain green, including 10 fake checkout widget tests and legacy/Phase 2/3 regressions.

## Verification (run in `lee_shop_clone/` with Flutter 3.50.3 / Dart 3.14.3)

- `dart format lib test` → `Formatted 178 files (0 changed)`.
- `flutter analyze lib test --no-pub` → **0 errors**; 3 pre-existing unused-import warnings in untouched tests (`test/app/app_navigation_test.dart`, `test/features/startup/startup_screen_test.dart`); **79 issues total** = 3 warnings + 76 `info` (material deprecation notices; Phase 3 baseline was 75 info, +1 from the new Phase 4 test file following the repo's `material.dart` import convention). No warnings/errors in Phase 4 files.
- `flutter test --no-pub` → **278/278 passed** (264 prior + 14 new Phase 4 tests).
- `node --test supabase/functions/tests/razorpay.test.ts` → **7/7 passed** (Node v26; pure helpers only).
- `flutter pub get` → succeeded with `razorpay_flutter 1.4.7`.
- **Release APK built** from this tree with `env/dev.json` and `--android-skip-build-dependency-validation` (AGP 9.1.0 < Flutter minimum 9.1.1; `android/` untouched):
  - `build/app/outputs/flutter-apk/app-release.apk` — **63,874,749 bytes**, SHA-256 `2DECA41EDBB871DC9191FA8B0CF2A02363D368B255B037AFE78291B9E431E23E`.
- **Release AAB built** with the same command variant:
  - `build/app/outputs/bundle/release/app-release.aab` — **61,904,146 bytes**, SHA-256 `12117F06849D35FFDFFA067266CABA57552E4EDDE1BFEF85D1A0FC74A629FA59`.
- Signing verified: `apksigner verify --print-certs` → V2 signer `C=US, O=Android, CN=Android Debug`; `jarsigner -verify` on AAB exits 0 but certificate is **self-signed `CN=Android Debug`** (`android/key.properties` absent; release signing not configured). **Not shippable to Play/live**; no secrets were added to the app (only Supabase URL/anon key + `WORKER_HIRING_ENABLED` in `env/dev.json`).
- No Android device/emulator available: no install/visual check and no native Razorpay checkout run.

## Not done / blockers / awaiting approval

- Phase 2, 3 and 4 SQL are **unapplied and unverified live** (no local Docker/Postgres; remote writes require explicit owner approval). PL/pgSQL syntax and RPC behavior of the Phase 4 script have not been executed.
- Edge Functions are **not deployed/typechecked/runtime-tested** (no Deno/local Supabase). Node helper tests are the only backend execution evidence.
- **No authorized Razorpay test transaction, webhook delivery or refund evidence** exists; no test credentials were available or requested. `razorpay_flutter` native checkout is not device-tested.
- **Live payments and payouts remain disabled** by config, client model/adapter checks and DB CHECK constraints. Flutter receives no `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`, service-role key or live key; only the server-returned public `rzp_test_` key ID. Payout/transfer is not implemented; UI shows test-only estimated worker share and disabled-transfer copy.
- Scheduler/cron for `reconcile_due`, `process_refunds`, `reconcile_refunds` is not configured (documented in `supabase/functions/README.md`; requires deployed environment and owner approval).
- Admin refund request backend/repository exists, but no Phase 4 admin UI screen was added (deferred to Phase 5 admin/reconciliation dashboard).
- Release builds are debug-key signed and unshippable; production signing keystore is absent.
- Phase 5 was not started.
