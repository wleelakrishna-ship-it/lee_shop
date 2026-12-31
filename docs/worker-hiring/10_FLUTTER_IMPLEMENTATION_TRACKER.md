# 10 — Phased implementation tracker for OpenCode

Status at kit delivery: Flutter/Dart confirmed; implementation not started. All checkboxes uncompleted. Estimated schedule approximately 13 weeks, subject to actual repository, team and compliance scope; do not treat as guaranteed.

## Phase 0 — Audit and decisions
- [x] Read project instructions and all documents
- [x] Complete 02_FLUTTER_REPOSITORY_AUDIT.md with evidence and exact change plan
- [ ] Run flutter analyze, flutter test and existing safe build/test commands; record actual results — **BLOCKED: no Flutter/Dart SDK found on this machine; owner must install/provide path**
- [x] Identify missing code/repositories; resolve owner decisions in 01 (business decisions D2–D8 remain pending but are not Phase 1 blockers)
- [ ] Owner approves implementation plan

Note (2026-12-18): `flutter` is now available on PATH (Flutter 3.50.3 / Dart 3.14.3). The baseline line above is kept as the historical record; actual results are in the Phase 1 entry below and in `02_FLUTTER_REPOSITORY_AUDIT.md` → "Baseline re-run".

## Phase 1 — Foundation and worker registration (requirements/design ~1 week, registration ~2 weeks)
Evidence: `docs/worker-hiring/PHASE_1_REPORT.md`, `supabase/migrations/0007_lee_shop_worker_hiring_foundation.sql`, `lib/features/worker_hiring/**`, `lib/features/admin/presentation/worker_verification_queue_screen.dart`, `test/features/worker_hiring/**`, `test/core/errors/error_mapper_test.dart`.
- [x] Add marketplace feature flag and isolated navigation entries — `Env.workerHiringEnabled` (`WORKER_HIRING_ENABLED`, default **false**), Home "Hire a Worker" card (flag-gated), routes `/hire`, `/hire/apply`, `/hire/status`, admin "Worker Verification" button
- [x] Add approved versioned migrations, authorization/capability model — **migration `0007` written, NOT applied** (no Docker/Postgres locally; remote `db push` needs owner approval). RLS SELECT-only for owner/admin, all writes via 3 `SECURITY DEFINER` RPCs (grants revoked from PUBLIC, granted to `authenticated`), public `worker-photos` bucket with owner-folder write policies, status enum + history, no new `profiles.role` values
- [x] Category/worker onboarding, protected verification, submit/status — 10 seeded Chennai categories (final list D2 pending), `lee_shop_worker_save_draft`, `lee_shop_worker_submit_application`, admin notified via existing `notifications` table (admin-only policy unchanged)
- [x] Admin approval endpoint/minimal queue so profiles can be published safely — `lee_shop_admin_set_worker_status` (CLAIM/APPROVE/REJECT/SUSPEND, reason required for reject/suspend, admin check server-side) + `WorkerVerificationQueueScreen` (Pending/Approved tabs)
- [x] Worker registration UI; test access and existing app regression — hub, registration form (validation, ≤5 categories, optional photo, declaration, Save draft / Submit), status screen (badge, reason, 3-step progress, edit/resubmit); `flutter test` 60/60 pass, `flutter analyze` 0 errors / 0 warnings (40 info-level `material.dart` deprecation notices)
- [ ] Review diff and test evidence — **awaiting owner review + approval (D12)**; DB migration still needs a live test DB run before Phase 2 depends on it

## Phase 2 — Worker listing, service and availability (~2 weeks)
- [ ] Worker service and slot management with guards
- [ ] Published profile, safe search/filter/pagination, public DTO
- [ ] Flutter category, results, profiles, slot selection
- [ ] Admin category management and regression tests
- [ ] Review diff and test evidence

## Phase 3 — Booking engine (~2 weeks)
- [ ] Immutable price/policy quote and atomic reservations
- [ ] Lifecycle transition service, history, expiry and notifications
- [ ] Booking/customer/worker endpoints and UI
- [ ] Fake gateway; cancellation/dispute/refund obligation placeholder
- [ ] Concurrency and ownership tests; review diff before payment work

## Phase 4 — Test-mode payments (~2 weeks)
- [ ] Razorpay adapter, local attempts/obligations and backend checkout
- [ ] Signature verification, captured-state validation, inbox/dedupe/reconciliation
- [ ] Advance and balance UI; lost callback recovery
- [ ] Refund workflow/worker rejection/timeout, late capture handling
- [ ] Test mode only; provider test transaction and refund evidence where authorized
- [ ] Live payments/payouts remain disabled

## Phase 5 — Admin and security completion (~2 weeks)
- [ ] Moderation, bookings, reconciliation dashboard, refund and dispute queue
- [ ] Admin permission model, audit and restricted document access
- [ ] In-app notifications; optional FCM
- [ ] Review and privacy/security tests; payout readiness planning only

## Phase 6 — Test and release readiness (~2 weeks)
- [ ] Run 09_FLUTTER_TESTING_RELEASE.md matrix and document results
- [ ] Rehearse migration/backup and feature rollback
- [ ] Verify staging APK and existing app regressions
- [ ] Review policy, provider setup, tax/settlement decisions
- [ ] Release sign-off; no deploy/live money without approval

## Prompt for each subsequent OpenCode phase

> Read the approved audit, all worker-hiring specs, and the tracker. Implement Phase N only using the existing Flutter/Dart frontend. Before modifying, show the file-level plan and note conflicts with existing architecture. Reuse actual conventions and keep marketplace changes isolated, preserving existing features. Do not use live credentials or production data. Write implementation and tests for this phase, run safe local validation and record exact commands/results. Update tracker with paths, evidence, changes, and remaining blockers. Summarize diff and stop for my approval before beginning another phase.

## Work log (append each phase)

| Date | Phase | Files changed | Tests and actual result | Decisions/blockers | Owner review |
|---|---|---|---|---|---|
| 2026-12-17 | 0 | `docs/worker-hiring/` (11 kit files copied), `02_FLUTTER_REPOSITORY_AUDIT.md` completed | Not run — `flutter`/`dart` not found on PATH; SDK absent from standard locations (blocker) | Entry point = Home card; prefix = `lee_shop_`; server-logic split deferred to Phase 3; pace = one phase per approval | Pending |
| 2026-12-18 | 0 (baseline re-run) | none (baseline only) | `flutter` found on PATH: Flutter 3.50.3 / Dart 3.14.3. `flutter analyze` exit 1 — 0 errors, 0 warnings, 32 `info` (`material.dart` deprecation; pre-existing). `flutter test` 25/25 passed | Toolchain newer than AGENTS.md (3.47.9); imports not migrated (repo-wide change, out of scope) | — |
| 2026-12-18 | 1 | `supabase/migrations/0007_lee_shop_worker_hiring_foundation.sql` (new, **not applied**); `lib/features/worker_hiring/**` (new); `lib/features/admin/presentation/worker_verification_queue_screen.dart` (new); edits: `lib/core/config/env.dart`, `lib/core/errors/error_mapper.dart`, `lib/app/router/app_routes.dart`, `lib/app/router/app_router.dart`, `lib/features/home/presentation/home_screen.dart`, `lib/features/admin/presentation/admin_home_screen.dart`, `env/example.json`; tests: `test/features/worker_hiring/**` (6 files), `test/core/errors/error_mapper_test.dart`; docs: `PHASE_1_REPORT.md` (new), `02_FLUTTER_REPOSITORY_AUDIT.md` (baseline re-run appended), this tracker | `dart format lib test` clean; `flutter analyze` 0 errors / 0 warnings, 40 `info` (`material.dart` deprecation, 8 in new files); `flutter test` **60/60 passed** (25 pre-existing + 35 new); `flutter build apk --debug --dart-define=WORKER_HIRING_ENABLED=true` failed at Gradle configuration (Flutter 3.50.3 needs AGP ≥ 9.1.1, project pins 9.1.0; `android/` untouched); retried with `--android-skip-build-dependency-validation` → **`√ Built build\app\outputs\flutter-apk\app-debug.apk`** (167,614,226 bytes, exit 0) | Migration 0007 unverified live: no Docker/Postgres locally; owner will execute `supabase/manual/phase1_setup.sql` (0001+0002+0003+0007 + VERIFY block) manually in Supabase SQL Editor — awaiting execution result, not yet applied. No new dependencies. Identity documents not collected (D8 pending). D2–D8 still pending | **Pending** (D12: stop for approval before Phase 2) |

## Decision log

| ID | Decision | Proposed value | Owner approval / date |
|---|---|---|---|
| D1 | Existing repo stack and ownership | Confirmed: single Flutter app + Supabase (no backend repo); Riverpod/go_router/repositories pattern | Approved 2026-12-17 (audit review) |
| D2 | Initial categories + locality | Limited Chennai pilot | Pending |
| D3 | Advance and quote policy | Test 20%, fixed price | Pending |
| D4 | Commission and fees/taxes | Illustrative 10%, contract not finalized | Pending |
| D5 | Checkout hold and worker SLA | Test 15 min / 30 min | Pending |
| D6 | Cancellation/refund/dispute | Test full eligible pre-service refund | Pending |
| D7 | Legal/provider settlement and payout | Disabled pending approval | Pending |
| D8 | Identity data/retention and support | Minimal protected verification | Pending |
| D9 | Feature entry point | "Hire a Worker" card on Home → `/hire` marketplace hub; behind `WORKER_HIRING_ENABLED` (default false) | Approved 2026-12-17 |
| D10 | DB table prefix | `lee_shop_` (e.g. `lee_shop_workers`, `lee_shop_bookings`), matching existing `lee_sale_` convention | Approved 2026-12-17 |
| D11 | Server-authoritative logic location | Deferred to Phase 3 design review (Postgres RPC + RLS vs Supabase Edge Functions) | Approved 2026-12-17 (defer) |
| D12 | Delivery pace | One phase per approval; stop and show diff/tests/tracker after each | Approved 2026-12-17 |

## Definition of done per phase

- Reviewed diffs isolate feature and preserve existing contracts.
- Tests/build run and actual results recorded; failing tests explained.
- Security, authorization and data integrity acceptance met.
- No secrets, production records or undocumented changes committed.
- Documentation and tracker aligned with actual code.
- Owner explicitly approves phase handoff.
