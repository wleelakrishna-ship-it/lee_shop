# Phase 1 implementation report — Foundation and worker registration

Date: 2026-12-18
Scope: tracker Phase 0 baseline + Phase 1 only (per `10_FLUTTER_IMPLEMENTATION_TRACKER.md`).
No remote database, no production data, no live payment, no new packages.

## Summary

| Area | Status | Evidence |
|---|---|---|
| Baseline re-run (Flutter now on PATH) | Done | `flutter analyze` 0 errors / 0 warnings (40 `info` `material.dart` deprecation notices from Flutter 3.50.3); `flutter test` 60/60 pass |
| Feature flag + navigation | Done | `Env.workerHiringEnabled` (`WORKER_HIRING_ENABLED`, default **false**), Home `Hire a Worker` card, routes `/hire`, `/hire/apply`, `/hire/status`, admin `Worker Verification` button |
| Database migration 0007 | **Written, not applied** | `supabase/migrations/0007_lee_shop_worker_hiring_foundation.sql` — blocked: no Docker/Postgres locally, remote push needs owner approval |
| Worker onboarding (categories, draft, submit, status) | Done (client + RPC; DB untested live) | `lib/features/worker_hiring/**`, `test/features/worker_hiring/**` |
| Admin approval queue | Done (client + RPC; DB untested live) | `lib/features/admin/presentation/worker_verification_queue_screen.dart` |
| Regression of existing app | Passed | 25 pre-existing tests still pass; full suite 60/60 |

## Files changed

### Database (new, additive)
- `supabase/migrations/0007_lee_shop_worker_hiring_foundation.sql`
  - Tables (all `lee_shop_` prefixed, RLS enabled from creation):
    `lee_shop_service_categories`, `lee_shop_workers`, `lee_shop_worker_categories`,
    `lee_shop_worker_skills`, `lee_shop_worker_status_history`.
  - Seed: 10 candidate Chennai launch categories (owner selects final set — D2).
  - Storage: public `worker-photos` bucket (5 MB, jpeg/png/webp); writes restricted to
    `<auth.uid()>/…` folder by storage RLS.
  - RPCs (`SECURITY DEFINER`, `REVOKE ALL … FROM PUBLIC`, `GRANT EXECUTE … TO authenticated`):
    - `lee_shop_worker_save_draft(...)` — creates/updates the caller's own draft or rejected
      application; re-validates every field server-side; only `DRAFT`/`REJECTED` editable.
    - `lee_shop_worker_submit_application()` — `DRAFT|REJECTED → SUBMITTED`, writes status
      history, notifies admins through the existing `notifications` table (no policy change).
    - `lee_shop_admin_set_worker_status(p_worker_id, p_action, p_reason)` — admin-only
      `CLAIM`/`APPROVE`/`REJECT`/`SUSPEND` with guarded transitions, mandatory reason for
      reject/suspend, `profile_active` derived from status, status history row.
  - RLS: SELECT only for owner or admin (`is_admin()`); **no** INSERT/UPDATE/DELETE policies
    for `authenticated` — the client cannot set `verification_status`, `profile_active`,
    `version`, `reviewed_*`. No public select on `lee_shop_workers` in Phase 1.

### Flutter (new module, isolated)
- `lib/features/worker_hiring/domain/worker_verification_status.dart` — status enum with safe
  `unknown` fallback (`isPublic`, `canEdit`, `isPendingReview`, copy for status screen).
- `lib/features/worker_hiring/domain/worker_draft_input.dart` — draft input + `WorkerAdminAction`.
- `lib/features/worker_hiring/data/models/service_category_model.dart`
- `lib/features/worker_hiring/data/models/worker_profile_model.dart` — defensive parsing.
- `lib/features/worker_hiring/data/repositories/worker_hiring_repository.dart` (contract)
- `lib/features/worker_hiring/data/repositories/supabase_worker_hiring_repository.dart`
  — RLS selects + `.rpc(...)` writes; batched hydration (no N+1); photo upload to own folder.
- `lib/features/worker_hiring/presentation/providers/worker_hiring_providers.dart`
  — repo provider (null when Supabase not configured), `serviceCategoriesProvider`,
  `myWorkerProfileProvider`, `pendingApplicationsProvider`, `approvedWorkersProvider`,
  `workerApplicationControllerProvider` (duplicate-tap guard, maps errors with `mapError`).
- `lib/features/worker_hiring/presentation/screens/marketplace_home_screen.dart`
  — hub: Hire a Worker (placeholder → Phase 2), Become a Worker, My bookings (placeholder →
  Phase 3), active category chips.
- `lib/features/worker_hiring/presentation/screens/worker_registration_screen.dart`
  — form (name, experience, city, locality, bio, skills, ≤5 categories, optional photo,
  declaration); Save draft / Submit for review; validation, loading/disabled states, locked
  state for non-editable applications.
- `lib/features/worker_hiring/presentation/screens/worker_application_status_screen.dart`
  — status badge, copy, reviewer reason, 3-step progress, submitted details, edit/resubmit.
- `lib/features/worker_hiring/presentation/widgets/worker_status_badge.dart` — icon + text
  (never colour alone).
- `lib/features/admin/presentation/worker_verification_queue_screen.dart`
  — Pending / Approved tabs, detail dialog, approve/reject/suspend with reason rules.

### Existing files (minimal, additive edits)
- `lib/core/config/env.dart` — added `workerHiringEnabled` dart-define flag (default false).
- `lib/core/errors/error_mapper.dart` — added `AuthException` and `PostgrestException` mapping
  (business-rule codes → `ValidationFailureException`, `42501` → permission, `P0002` →
  not found, everything else stays generic; raw DB errors never surfaced).
- `lib/app/router/app_routes.dart`, `lib/app/router/app_router.dart` — `/hire`, `/hire/apply`,
  `/hire/status`.
- `lib/features/home/presentation/home_screen.dart` — `Hire a Worker` card rendered only when
  the flag is on.
- `lib/features/admin/presentation/admin_home_screen.dart` — `Worker Verification` button.
- `env/example.json` — added `"WORKER_HIRING_ENABLED": "true"` (dev example only; code default
  remains off when the define is absent).

### Tests (new)
- `test/features/worker_hiring/fake_worker_hiring_repository.dart` — in-memory fake.
- `test/features/worker_hiring/worker_verification_status_test.dart`
- `test/features/worker_hiring/worker_profile_model_test.dart`
- `test/features/worker_hiring/worker_registration_screen_test.dart`
- `test/features/worker_hiring/marketplace_home_screen_test.dart` (includes router resolution)
- `test/features/worker_hiring/worker_verification_queue_test.dart`
- `test/core/errors/error_mapper_test.dart`

## Commands and actual results (2026-12-18, Flutter 3.50.3 / Dart 3.14.3)

| Command | Result |
|---|---|
| `flutter --version` | Flutter 3.50.3 stable, Dart 3.14.3 (newer than the 3.47.9 / 3.13.7 recorded in AGENTS.md; `environment.sdk: ^3.13.7` still satisfied) |
| `flutter analyze` | Exit 1 — **0 errors, 0 warnings**, 40 `info` (`deprecated_member_use`: `package:flutter/material.dart` deprecated in 3.50.x; 32 pre-existing, 8 in new files using the same import as the rest of the app) |
| `flutter test` | **60/60 passed** (25 pre-existing + 35 new) |
| `flutter test test/features/worker_hiring` | 31/31 passed |
| `flutter build apk --debug --dart-define=WORKER_HIRING_ENABLED=true` | **Failed before any Dart compilation** — Flutter 3.50.3 requires AGP ≥ 9.1.1; project pins AGP 9.1.0, so the Flutter Gradle plugin aborts. `android/` was **not** modified |
| `flutter build apk --debug --dart-define=WORKER_HIRING_ENABLED=true --android-skip-build-dependency-validation` | **Passed** — `√ Built build\app\outputs\flutter-apk\app-debug.apk` (167,614,226 bytes, exit 0). Only a benign "SDK XML version 4" Android SDK warning; no code or Gradle changes |
| `flutter test` (after final review fix) | 60/60 passed; `flutter analyze` unchanged (0 errors / 0 warnings, 40 `info`) |

No `pubspec.yaml` changes; no dependency added or upgraded.

## Security / privacy notes for Phase 1

- Identity documents are **not** collected yet (D8 pending). Only an optional public profile
  photo is uploaded, to a public bucket, inside the caller's own folder prefix.
- Status is never taken from the client; only `lee_shop_admin_set_worker_status` (admin check
  inside) can change it, and every change writes `lee_shop_worker_status_history`.
- `status_reason` is applicant-visible copy only (internal notes stay out of that column).
- Worker-facing in-app notifications are deferred (the existing `notifications` table has an
  admin-only SELECT policy that was intentionally not altered). Workers see status on the
  status screen; admins get a `worker_application` notification on submit.

## Not verified / blockers

1. **Migration not applied anywhere.** This machine has no Docker and no local PostgreSQL, and
   the linked Supabase project is production — pushing `0007` requires explicit owner approval.
   Static review only: SQL was written against the 0001/0003 conventions; constraint, RLS and
   RPC behaviour must be exercised on a test database before Phase 2 relies on it.
2. **Remote migration**: owner chose to execute the SQL manually in the Supabase SQL Editor
   (no CLI login present on this machine). Ready-to-paste combined script:
   `supabase/manual/phase1_setup.sql` — contains `0001` + `0002` + `0003` + `0007` in order
   (all idempotent) plus a read-only VERIFY section; `0004`–`0006` (`lee_sale_*`, separate
   Firebase monitor app) are intentionally excluded. It lives outside `supabase/migrations/`
   so `db push` never re-applies it as a migration. **Status: awaiting owner execution result.**
   Caveat: SQL Editor runs do not write `supabase_migrations.schema_migrations`, so a future
   `supabase db push` would list `0001`–`0007` as pending again (all are idempotent; run
   `supabase migration repair --status applied <version>` for each after login to avoid it).
3. **Flutter analyze baseline**: 40 info-level `material.dart` deprecation notices are caused
   by the newer Flutter SDK on this machine; migrating imports is a separate, repo-wide change
   not done here.
4. **Android toolchain mismatch (pre-existing)**: the installed Flutter 3.50.3 requires Android
   Gradle Plugin ≥ 9.1.1 but the project pins AGP 9.1.0, so a plain `flutter build apk` stops
   in Gradle configuration before compiling app code. Upgrading AGP / Gradle is an `android/`
   toolchain change outside Phase 1 and was not done. A debug build was retried with
   `--android-skip-build-dependency-validation` (no file changes); result is in the tracker
   work log. `agp`/`gradle` versions in `AGENTS.md` (9.1.0 / 9.3.1) also need updating if the
   owner upgrades Flutter on other machines.

## Suggested Phase 2 entry criteria

1. Owner approves this report and `0007` migration.
2. Apply `0007` to a staging/test Supabase project (or local stack once Docker exists) and run
   the authorization checks (normal user cannot approve; owner can read own draft only; admin
   can list/approve; category seed present; photo upload restricted to own folder).
3. Then Phase 2: `lee_shop_worker_services`, `lee_shop_slots` (+ overlap-safe reservation
   later), public safe profile/search projection, worker service/slot management UI, customer
   category/worker list/profile/slot selection UI, admin category management.
