# 02 — Read-only repository audit (Phase 0)

Do not edit source files, dependencies or data until this report is reviewed. Inspect repository instructions, branches and uncommitted changes. Never overwrite unrelated user modifications.

## Inventory

Record exact paths and evidence for:

1. Flutter/Dart SDK constraints and actual installed versions, pubspec.yaml and pubspec.lock, lib/ entrypoints, flavors, Android package/application ID, platform configuration, plugins and dependencies.
2. Actual routing solution (Navigator, GoRouter, GetX or other), existing Flutter state management (Provider, Riverpod, Bloc/Cubit, GetX, ChangeNotifier or other), widgets/theme, login/OTP, secure session/token storage, role authorization, networking (Dio/http/existing), error/loading conventions and DTO/model serialization.
3. Backend language/framework, routes/controllers/services, middleware, auth tokens, user schema, ownership checks, migrations, seed scripts, job/scheduler infrastructure, storage and logging.
4. Database engine/version, tables and FK conventions, existing payment/order data, indexes, transaction/locking support, time and money data types.
5. Existing gateway and credentials mechanism (names only), checkout callback verification, webhooks, environment separation; verify whether provider already used for another app feature.
6. Admin interface and authentication; notification/push support; CI/tests; staging/deployment procedure; any known failing tests.
7. Check localization/ARB files, existing widgets, assets and feature flags; check plugin platform permissions, privacy policy and existing APIs that must remain compatible.
8. Repository ownership: are Flutter, backend and admin separate? If missing, list blocked work rather than fabricate files or simulate production endpoints.

## Baseline

- Read working-tree status before changes; note untracked/modified files.
- Identify and run safe local Flutter baseline: flutter --version, flutter doctor -v as appropriate, flutter analyze, flutter test and a supported debug build if possible; inspect dependency lockfile before flutter pub get. Do not upgrade all dependencies or regenerate unrelated models. Do not install/update dependencies globally or run production migrations.
- Record exit codes and existing failures. Redact secrets. If unavailable, document actual blocker.
- Document current API prefix/version and role IDs; map proposed routes/model references to established conventions.

## Required audit report template

### Observed architecture
| Component | Actual technology | Path/evidence | Integration approach |
|---|---|---|---|
| Flutter/Dart | TBD | TBD | TBD |
| Routing/state/networking | TBD | TBD | TBD |
| Backend | TBD | TBD | TBD |
| Database | TBD | TBD | TBD |
| Auth | TBD | TBD | TBD |
| Admin / notifications / payments | TBD | TBD | TBD |

### Candidate file changes
| Phase | Existing file or proposed new path | Expected change | Rationale / regression risk |
|---|---|---|---|

### Compatibility and decision log
- Conflicting role/table names:
- Existing payment flow that must not change:
- Potential dependency conflicts:
- Current test baseline and commands/results:
- Missing repositories/test credentials:
- Decisions requiring owner approval:
- Launch-blocking security and compliance gaps:

### Recommended integration
State the minimum additive design. Reuse existing user identity and app shell. Namespace marketplace entities/endpoints to avoid collisions; adapt names to actual conventions. If structure differs from these specs, document the mapping and obtain approval before changes.

Stop and wait for owner approval of this report. Do not implement a framework migration just to follow the examples.

---

# Completed audit — 2026-12-17 (Phase 0)

All kit files copied to `docs/worker-hiring/` in the project root. Evidence paths below are repo-relative.

## Observed architecture

| Component | Actual technology | Path/evidence | Integration approach |
|---|---|---|---|
| Flutter/Dart | Flutter, Dart SDK `^3.13.7`, package `lee_shop`, Android-only | `pubspec.yaml`, `android/app/build.gradle.kts` (applicationId `com.leeshop.lee_shop`) | Extend in place; no re-scaffold, no new platforms |
| Routing | go_router `^18.1.4`, single flat `GoRouter`, string constants; mixed with `Navigator.push` inside screens | `lib/app/router/app_router.dart`, `lib/app/router/app_routes.dart` | Add `/hire/*` route constants + routes; follow existing mix (router for top-level, push for sub-screens) |
| State | Riverpod `flutter_riverpod ^3.5.0`, plain `Provider`/`AsyncValue`, no codegen | `lib/main.dart` (`ProviderScope`), `lib/features/*/presentation/providers/` | Add `worker_hiring` providers in same style; no build_runner |
| Networking/data | `supabase_flutter ^2.8.0`; pattern = abstract repository + `supabase_*` impl in `data/repositories/`; client from `supabaseClientProvider` | `lib/core/providers/supabase_provider.dart`, `lib/features/cart/data/repositories/` | Same repository pattern for worker hiring; no queries in widgets |
| Backend | **No backend repo.** Supabase (Postgres + RLS) is the backend; logic lives in SQL migrations, `SECURITY DEFINER` functions and RLS policies | `supabase/migrations/0001_initial_schema.sql` (`is_admin()`), `0003_notifications.sql` (`notify_admins_on_order_items()`) | Additive migrations with new prefix; server-logic split (RPC vs Edge Functions) **deferred to Phase 3** per owner |
| Database | PostgreSQL (Supabase). Money = `BIGINT` paise (`price_paise`), times = `TIMESTAMPTZ`, FKs + per-table RLS | `0001_initial_schema.sql` (profiles, addresses, categories, products, orders, payment_records, store_settings), `0003_notifications.sql`, `0004–0006_lee_sale_*` | New tables prefixed `lee_shop_` (owner decision), additive migration `0007+` |
| Auth/roles | Supabase auth (`auth.users`) + `profiles.role IN ('customer','admin')`; `is_admin()` gate | `0001_initial_schema.sql` L9–34, `lib/features/auth/data/repositories/supabase_auth_repository.dart` | Reuse identity unchanged. Worker = `lee_shop_workers.user_id → profiles(id)`; **no new value in `profiles.role`** |
| Admin | In-app admin screens behind `is_admin()` RLS; no separate admin service | `lib/features/admin/presentation/admin_home_screen.dart` etc. | Add worker verification queue screens under existing admin home |
| Notifications | `notifications` table + repository + in-app inbox; DB trigger notifies admins | `supabase/migrations/0003_notifications.sql`, `lib/features/notifications/` | Reuse for marketplace events (in-app first, no FCM in MVP) |
| Payments (existing) | Orders use COD/UPI recorded in `payment_records`; **no gateway SDK in pubspec** | `pubspec.yaml` dependencies, `0001_initial_schema.sql` L192 | Must not change. Razorpay (`razorpay_flutter`) only in Phase 4, test mode |
| Tests | 10 test files / 16 tests: unit + widget, `app_navigation_test` covers routes | `test/` | Add `test/features/worker_hiring/` in same style (fake repositories) |
| Toolchain | AGP 9.1.0, Kotlin 2.4.0, Gradle 9.3.1, Java 17 target; `flutter_lints` 6 | `android/app/build.gradle.kts`, `analysis_options.yaml` | Unchanged |

## Baseline (required commands)

| Command | Result |
|---|---|
| `flutter analyze` | **BLOCKED — not run.** `flutter` not found on PATH; SDK not present in standard locations (`%LOCALAPPDATA%\flutter`, `C:\flutter`, scoop/winget/etc. searched) |
| `flutter test` | **BLOCKED — same reason.** Baseline of 16 tests unverified on this machine |
| `flutter build apk --debug` | Blocked by same dependency |

**Action needed from owner:** install Flutter 3.47.9 / Dart 3.13.7 or provide the SDK path, then re-run baseline before Phase 1 review can be signed off. `pub get` has never run here (no `.dart_tool/`).

## Candidate file changes

| Phase | Existing file or proposed new path | Expected change | Rationale / regression risk |
|---|---|---|---|
| 0 | `docs/worker-hiring/*` | Kit docs + this audit (done) | None — docs only |
| 1 | `supabase/migrations/0007_lee_shop_worker_hiring_foundation.sql` | New: `lee_shop_workers`, `lee_shop_service_categories` (+seed), `lee_shop_worker_status_history`, RLS policies, `is_worker_admin`-style helpers; all `lee_shop_` prefixed | Additive only; zero touch to existing tables. Low risk |
| 1 | `lib/features/worker_hiring/` (new: `data/`, `domain/`, `presentation/screens|widgets|state/`) | Worker registration, application status, marketplace hub screen | New module; follows repo layout conventions |
| 1 | `lib/app/router/app_routes.dart`, `app_router.dart` | Add `/hire`, `/hire/apply`, `/hire/status` constants + routes | Additive; covered by existing `app_navigation_test` |
| 1 | `lib/features/home/presentation/home_screen.dart` | Add "Hire a Worker" card (owner-approved entry point) | Small additive UI change; hidden when `WORKER_HIRING_ENABLED` is false |
| 1 | `lib/core/config/env.dart` | Add `WORKER_HIRING_ENABLED` dart-define flag (default `false`) | Matches existing `Env` pattern; no secret involved |
| 1 | `lib/features/admin/presentation/admin_home_screen.dart` + new queue screen | Minimal worker approve/reject queue | Additive; guarded by existing `is_admin()` |
| 1 | `test/features/worker_hiring/*` (new) | Registration/status/provider tests with fake repository | None to existing tests |
| 2+ | (per kit phases 2–6) services/slots, booking engine, Razorpay, disputes, release | Deferred; plan re-validated at each phase gate | — |

## Compatibility and decision log

- **Conflicting role/table names:** none. `profiles.role` stays `customer|admin`; worker state lives only in `lee_shop_workers.verification_status`. Prefix `lee_shop_` avoids all collisions with shop tables and the `lee_sale_*` module.
- **Existing payment flow that must not change:** `orders` + `payment_records` COD/UPI checkout. Marketplace payments are a separate stack (Phase 4) with separate purposes/tables.
- **Potential dependency conflicts:** none for Phase 1 (no new packages). Phase 4 must verify `razorpay_flutter` vs Flutter 3.47.9/AGP 9.1 before adding.
- **Current test baseline:** unverified on this machine (no SDK). Do not claim passing tests until re-run.
- **Missing repositories/test credentials:** no backend/admin repos (Supabase only — not a blocker, but every "API endpoint" in `04_BACKEND_API.md` maps to RLS/RPC/Edge Function work); no `env/dev.json` (copy from `env/example.json`); no `.git` (diffs reviewed by reading files); no `integration_test/`.
- **Hygiene note (do not touch without approval):** `supabase/migrations/_tmp_*.sql` are ad-hoc leftovers; `0006` grants anon on `lee_sale_*` tables. Out of scope, flagged only.
- **Decisions requiring owner approval:** kit D1–D8 (business/pricing/legal — needed before live, not before Phase 1). Resolved this session: see tracker decision log.
- **Launch-blocking security/compliance gaps:** Razorpay secrets/webhooks (Phase 4), identity-document handling + DPDP review (Phase 5), payout eligibility (blocked indefinitely), release signing still debug key.

## Recommended integration (minimum additive design)

1. **Module, not migration of the app:** `lib/features/worker_hiring/{data,domain,presentation}` with repository → provider → screen layers exactly like `cart`/`orders`. Reuse `AppButton`, `AppTextField`, `LoadingView`, `EmptyState`, `ErrorView`, `PriceText`, `Money.formatPaise`, `AppException`/`mapError`.
2. **Entry:** one "Hire a Worker" card on `HomeScreen` → marketplace hub (`/hire`), behind `WORKER_HIRING_ENABLED` (default off). No product-category rows, no shell changes.
3. **DB:** one new migration per phase, everything prefixed `lee_shop_`, additive-only, RLS from day one, money as `BIGINT` paise, times `TIMESTAMPTZ`. Reuse `profiles` for identity; never duplicate auth.
4. **Server logic:** Phase 1 uses RLS + minimal `SECURITY DEFINER` RPC for submit/approve. The RPC-vs-Edge-Function split for booking/payments is decided at Phase 3 design review (owner decision).
5. **Payments:** untouched until Phase 4; test mode only; no secrets in the app.
6. **Pace:** one phase per approval (owner decision), tracker updated with evidence each phase.

---

# Baseline re-run — 2026-12-18 (Phase 1 entry)

`flutter` is now on PATH. Toolchain: **Flutter 3.50.3 stable / Dart 3.14.3** (newer than the 3.47.9 / 3.13.7 recorded at kit delivery and in `AGENTS.md`; `pubspec.yaml` `environment.sdk: ^3.13.7` is still satisfied, no `pubspec.yaml` change). Results before any Phase 1 code was analysed:

| Command | Result |
|---|---|
| `flutter analyze` | Exit 1 — **0 errors, 0 warnings**, 32 `info` (`deprecated_member_use`: `package:flutter/material.dart` deprecated after v3.47.0 → use `material_ui`). Repo-wide notice; imports not migrated in Phase 1 |
| `flutter test` | **25/25 passed** (the 16 tests recorded at kit delivery plus tests added in the shop phases since) |
| `flutter build apk --debug` | See Phase 1 work log (attempted with `--dart-define=WORKER_HIRING_ENABLED=true`) |
| Supabase CLI / Docker | `node_modules/` absent (CLI not installed locally; `npx` would fetch it); Docker not on PATH — local stack not runnable, no migration has been applied from this machine |

The Phase 0 "Baseline (required commands)" table above is kept as the historical kit-delivery record (SDK was absent then). This section supersedes it as the current baseline.

Post-Phase 1 validation (same day, after all Phase 1 files were added): `flutter analyze` — 0 errors, 0 warnings, 40 `info` (`material.dart` deprecation: 32 pre-existing + 8 in new files); `flutter test` — **60/60 passed**; debug APK build result recorded in the tracker work log. No existing test was changed or removed. `supabase/migrations/0007_…sql` is written but not applied/verified against any database (see `PHASE_1_REPORT.md` → "Not verified / blockers").
