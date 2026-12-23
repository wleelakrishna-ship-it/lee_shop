# 09 — Testing, acceptance and release

Run automated tests with fake gateway and synthetic data. Test real Razorpay test-mode checkout and webhook on authorized staging separately. Capture exact commands, output/exit codes, dates and relevant redacted evidence. Do not claim tests ran unless executed.

## Test matrix

| Area | Case | Expected result |
|---|---|---|
| Registration | Submit valid profile | Pending status, invisible publicly |
| Verification | Normal user calls admin approve | Rejected; no change |
| Verification | Approve/suspend worker | Listed/hidden correctly, existing obligations preserved |
| Discovery | Filters, pagination, no results | Only safe approved active profiles, stable sorting |
| Access | User requests another booking/private verification/payment | Forbidden/not found; no data leak |
| Availability | Two requests same slot concurrently | Exactly one active reservation |
| Availability | Distinct overlapping slots for same worker | Reject conflicting reservation |
| Availability | Slot edited after reserve | Protected; quote/schedule unchanged |
| Price | Tampered amount, stale quote or policy | Rejected or explicit reconfirmation |
| Advance | Success callback with invalid signature | No capture/confirmation |
| Advance | Authorized only, not captured | Pending |
| Advance | Verified correct capture | AWAITING_WORKER once |
| Advance | Wrong currency/order/amount or environment | Financial exception, no fulfillment |
| Advance | App killed after provider checkout | Backend reconciliation restores state |
| Advance | Duplicate verify/webhook, out-of-order webhook | No duplicate fulfillment or status regression |
| Advance | Gateway timeout during order creation | Reconcile existing operation, no blind new charge |
| Booking | Worker accepts/rejects paid request | Correct confirmation/cancellation |
| Booking | Accept vs expiry race | One valid outcome; no payment/reservation inconsistency |
| Booking | Cancel vs capture race / late capture | No revival, record capture, refund as authorized |
| Booking | Unassigned worker accepts | Access denied |
| Booking | Worker marks work done; customer confirms | BALANCE_DUE or COMPLETED if zero balance |
| Balance | Pay before work confirmation | Denied |
| Balance | Correct captured payment | COMPLETED once |
| Dispute | Open vs completion/payment race | Guarded resolution, no unauthorized payout |
| Refund | Duplicate request after capture | Single authorized refund obligation |
| Refund | Pending + processed refund exceeds amount | Reject |
| Refund | Failure or timeout | Honest status and reconciliation; not falsely refunded |
| Payout | Payout disabled in test MVP | No live transfer |
| Reviews | Before completion/duplicate/non-owner | Denied |
| Notifications | Duplicate event/failed device token | Dedup/retry; no sensitive push content |
| Privacy | Upload unsupported file, direct artifact access | Rejected; private by default |
| UI | Offline, retry, process recreation, lost payment callback | Recoverable UI and authoritative sync |
| Regression | Existing login/dashboard/orders/settings etc. | Baseline flows still pass |
| Migration | Fresh install, upgrade copy of DB, rollback/forward fix | No data loss; constraints work |

## Level and tools

- Backend unit: pricing/rounding, booking transitions, eligibility, policy snapshots, idempotency and refund limits.
- Backend integration: real test DB constraints, transactions/locks, auth ownership, concurrency, webhook raw body, reconciliation.
- Contract: actual API payloads and status codes vs Flutter/Dart DTOs.
- Flutter unit/widget/integration: existing controller/notifier/Bloc state, race/double tap, navigation, locale/time/formatting/accessibility, emulator/device integration_test. Use fake repositories and gateway adapter.
- Admin: role matrix, audit history, content access and refund safeguards.
- Staging E2E: synthetic customer -> approved worker -> reserve -> test advance -> accept -> service -> confirm -> test balance -> review; separate cancellation/refund and late capture cases.
- Security review: threat model, dependency vulnerabilities, secret scanning, object-level auth, privacy review. Do not run attacks against systems not authorized for testing.

## Release checklist (all must pass)

- [ ] Owner approved launch categories, pricing/advance/commission, worker acceptance and cancellation/refund/dispute policies.
- [ ] Existing baseline and all new acceptance tests pass or explicit owner-reviewed noncritical exceptions.
- [ ] Additive migration rehearsed on staging, verified backup and restore plan.
- [ ] Privacy notice, terms, support flow, document retention, identity handling and applicable legal/payment policy reviewed.
- [ ] Provider test mode checkout, signature, webhooks, refund and reconciliation verified.
- [ ] Live provider account/marketplace eligibility, settlement, fees/tax and dispute responsibilities approved before live collection; payout gate independently approved.
- [ ] Logs/alerts, pending payment monitor, refund queue, reconciliation jobs and scheduler operate.
- [ ] Feature flag rollout and rollback documented; disabling feature prevents new bookings while preserving existing booking/refund/support access.
- [ ] Staging build tested, Flutter Android signing/release process follows existing project, no secret keys in APK.
- [ ] Production deployment/release requires explicit owner approval.

No live payment or production data change from the coding agent without approval. A feature flag is not a substitute for server authorization or payment verification.

## Flutter validation commands (run from existing pubspec.yaml root)

```bash
flutter --version
flutter analyze
flutter test
# Run only with a configured test device/emulator and mock/test backend:
flutter test integration_test
# Build with existing flavor/entrypoint flags if required:
flutter build apk --debug
```

Run dart format only on changed Dart files. Reuse existing flavor, build_runner (if already used), generated code workflow and CI. Do not run broad dependency upgrades, alter app identifiers or release signing, or claim a successful build without evidence. Flutter test reference: https://docs.flutter.dev/testing/overview
