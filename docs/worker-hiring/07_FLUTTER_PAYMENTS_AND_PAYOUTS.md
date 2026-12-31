# 07 — Advance and final payments, refunds and payout readiness

**Gate:** Begin with sandbox/test mode only and fake gateway in automated tests. No live collection, refund, transfer, holding or payout until owner approval, payment provider onboarding/eligibility, settlement rules, policy/legal/tax review and release gates. Physical service checkout is separate from any future subscription or digital visibility feature.

## Money example (test fixture)

| Field | Paise | Display |
|---|---:|---:|
| total | 100000 | ₹1,000 |
| advance | 20000 | ₹200 |
| balance | 80000 | ₹800 |
| commission (illustrative 10%) | 10000 | ₹100 |
| contractual gross worker share before adjustments | 90000 | ₹900 |

Compute on backend in integer paise. Snapshot amount, basis, tax/fee rules and policy version. Owner must decide tax treatment, fees, rounding, customer disclosures, worker settlement basis and cancellations. Do not interpret the example as actual earnings or a promise of settlement.

## Provider adapter

Define equivalent of `createOrder`, `fetchOrder/payment`, `verifyCheckoutSignature`, `verifyWebhook`, `requestRefund/fetchRefund`, and disabled `transfer/fetchTransfer`. Implement fake gateway for deterministic tests and Razorpay adapter using official docs/support. Reuse existing integration pattern if available, with separate marketplace purposes and references.

Configuration examples (actual names follow repository):
- WORKER_HIRING_ENABLED=false
- WORKER_HIRING_PAYMENT_MODE=test
- WORKER_HIRING_LIVE_PAYMENTS_ENABLED=false
- WORKER_HIRING_PAYOUTS_ENABLED=false
- RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, RAZORPAY_WEBHOOK_SECRET (server secret store; Flutter receives only required public key ID)
- Never commit real credentials. Include placeholder names in example environment only.

## Flutter checkout adapter (client)

- Inspect pubspec.yaml and pubspec.lock for an existing Razorpay Flutter integration. Reuse it if compatible; otherwise add the official `razorpay_flutter` plugin with a version compatible with the project's SDK and platform requirements. Verify current official package documentation before changing dependencies.
- Register the plugin payment success, failure and external wallet listeners once per adapter lifecycle; clear listeners on disposal. Preserve booking/attempt IDs for reconciliation.
- Call checkout with the backend-returned order ID, public key ID, exact amount in paise and currency. The plugin events are not proof of capture. Never embed RAZORPAY_KEY_SECRET or the webhook secret in Dart assets, app config or Android resources.
- Map PaymentSuccessResponse to server verification fields; handle failure and external-wallet callbacks as pending/failed UI only after backend refresh where appropriate. Handle nullable/missing callback fields defensively.
- Restore state after app resume/process recreation using booking and payment attempt IDs. A lost callback is not evidence of a failed payment. Reconcile with backend before offering retry.
- Add a fake checkout adapter for widget/unit tests; native SDK checkout must be tested on a supported emulator/device in gateway test mode.

## Checkout flow

1. Customer reserves slot. Backend validates booking ownership, status, hold/deadline and purpose.
2. Create a local durable payment operation with immutable expected amount/order reference. Call provider order creation from backend. Persist provider order ID before returning public checkout data.
3. Flutter opens Razorpay checkout with server-provided order ID, amount, currency, public key ID and safe prefill only if required.
4. On callback send attempt ID, order ID, payment ID, signature to backend. Backend reads original stored order ID, verifies provider signature using secret and constant-time comparison/official SDK; reject mismatch.
5. Query authenticated provider payment/order data (or consume a verified captured event) and match stored order, payment, environment, amount, currency; do not treat authorization/callback as capture.
6. In a transaction lock booking and obligation, save capture, fulfill exactly once, apply allowed booking transition if eligible, record history/outbox. Unexpected extra capture or late capture must be recorded and reconciled/refunded, not fulfill twice.
7. Return authoritative status. App refreshes; pending is possible. Retry checkout only after provider state reconciliation. Never create duplicate orders blindly after a timeout.

Client signature verification must use the order ID stored on server, not merely the returned ID. Typical provider procedure is HMAC-SHA256 over stored order ID, a separator and returned payment ID with the provider key secret. Follow current Razorpay SDK/docs for exact API and configuration.

## Webhook handling

- HTTPS, preserve raw request bytes for provider signature validation, use dedicated webhook secret, reject malformed/invalid request before business actions.
- Deduplicate verified provider event ID in durable inbox atomically; separately ensure business action idempotency across different events referring to same payment.
- Process captured/paid/failed and refund/transfer events appropriate to enabled features. Do not regress a verified payment when older events arrive late. Reconcile provider current state if events are incomplete.
- Store only required event metadata/redacted payload; restrict raw payload access and retention. Respond successful HTTP only after durable acceptance; workers retry safely and alert on dead letters.
- Scheduled reconciliation compares local pending/exception records with authenticated provider API. Handle network ambiguity rather than marking failed or paid by guess.

## Payment and refund states

Payment attempts: CREATED, ORDER_READY, PENDING, AUTHORIZED, CAPTURED, FAILED, RECONCILIATION_REQUIRED. Captures remain immutable in accounting; refund status stored separately. On retries retain all attempts and fulfill one obligation per purpose.

Refunds: REQUESTED, PROCESSING, PROCESSED, FAILED, RECONCILIATION_REQUIRED. Lock captured balance and pending/refunded amounts; persist unique operation before provider call; retry with same supported provider idempotency key and payload where documented. Do not assume universal provider idempotency headers; for ambiguous order creation or refund response, reconcile instead of blind duplicate requests. Never claim refund complete until provider confirms. Worker rejection, timeout, approved cancellation and late capture create a single refund obligation per captured transaction; prevent cumulative refunds above captured amount.

## Payout/commission readiness

Do not implement internal escrow or indefinite holding of customer funds. Integrate the provider-supported marketplace transfer/linked account arrangement only if approved for this merchant/business model. Store provider onboarding/account refs rather than collecting sensitive bank data directly where possible. Keep financial records (captured advance, captured balance, refunds, commission, provider fees, applicable taxes/adjustments, transfer IDs/status) auditable and reconcilable. Define responsibility for failed refunds, disputes, chargebacks, reversal and withdrawal of worker approval before enabling payouts. Until then, show test-only estimated worker share and disabled transfer action; never represent estimated earnings as settled funds.

## Official reference links (re-check at implementation and launch)

- Razorpay documentation: https://razorpay.com/docs/
- Razorpay Flutter SDK integration: https://razorpay.com/docs/payments/payment-gateway/flutter-integration/standard/
- Razorpay Flutter plugin API and lifecycle: https://razorpay.com/docs/payments/payment-gateway/flutter-integration/standard/payment-methods/api/
- Flutter SDK package: https://pub.dev/packages/razorpay_flutter
- Razorpay webhook validation: https://github.com/razorpay/markdown-docs/blob/master/webhooks/validate-test.md
- Razorpay webhook duplicates/events: https://github.com/razorpay/markdown-docs/blob/master/webhooks/best-practices.md
- Razorpay Route transfer/settlement reference: https://razorpay.com/docs/api/payments/route/fetch-transfers-for-a-settlement/
- Google Play payments policy: https://support.google.com/googleplay/android-developer/answer/9858738?hl=en — physical service purchases must not use Play Billing; future digital subscriptions/promotions need separate policy review.

These are technical references, not confirmation of merchant eligibility or production approval.
