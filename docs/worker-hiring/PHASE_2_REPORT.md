# Phase 2 — Worker listing, service and availability

Date: 2026-12-24
Scope: Work Hire Phase 2 only, additive to existing app and Phase 1 objects.
SQL status: **`supabase/manual/work_hire_phase2_setup.sql` is written but NOT applied** to the remote Supabase project `ozqktruzxyjcozalsbqj` or any local database.

## What changed

### Database (manual additive script, unapplied)
`supabase/manual/work_hire_phase2_setup.sql` (run **after** `supabase/manual/work_hire_setup.sql` in the Supabase SQL Editor):

- New tables only:
  - `public.work_categories` — admin-managed Work Hire service catalogue, 10 illustrative Chennai seed rows (`on conflict (slug) do nothing`; D2 final list still pending).
  - `public.worker_services` — fixed-price service owned by a worker profile, integer `price_paise` (`BIGINT`), `INR` only.
  - `public.worker_slots` — future availability slot with `reservation_state` (`UNRESERVED`/`RESERVED`) and `version`.
- New safe public views:
  - `public.worker_public_services` — active services for approved, available workers, safe columns only (category name joined).
  - `public.worker_public_slots` — future (`starts_at > now()`), active, `UNRESERVED` slots for approved, available workers.
- New `SECURITY DEFINER` trigger functions (execute revoked from `public, anon, authenticated`):
  - `work_hire_work_categories_guard` — trims/normalises fields, sets timestamps, rejects non-admin writes when called as an authenticated user (SQL-editor seeding allowed because `auth.uid()` is null), immutable `created_at`.
  - `work_hire_worker_services_guard` — ownership via `worker_profiles.user_id = auth.uid()`, blocks SUSPENDED workers, requires an active category on insert/changed category, immutable identity/currency/created_at; admin bypass.
  - `work_hire_worker_slots_guard` — ownership, blocks SUSPENDED workers, future start (`now()`), 15 min–12 h duration, per-worker transaction advisory lock + overlap check for active slots, immutable schedule fields, only future `UNRESERVED` active slots may be deactivated, `reservation_state` cannot be changed by workers; admin bypass.
- RLS enabled on the 3 new tables only: workers select/insert/update their own non-suspended rows; admins full access via `public.is_admin()`; authenticated users read active categories (admins see all); no anon access.
- Explicit grants: `select, insert, update` on the 3 tables to `authenticated` (no `DELETE`), `select` on the two public views to `authenticated`; all revoked from `public, anon`.
- No existing table, row, policy, trigger, function, bucket or migration was altered, renamed or dropped.

### Dart — validation, models, data layer
- Inputs (client validation mirrors server constraints; `toRow()` sends only editable columns):
  - `lib/features/worker_hiring/domain/work_category_input.dart`
  - `lib/features/worker_hiring/domain/worker_service_input.dart`
  - `lib/features/worker_hiring/domain/worker_slot_input.dart` (UTC ISO instants, future/duration bounds)
- Models (defensive parsing, integer paise, UTC instants):
  - `lib/features/worker_hiring/data/models/work_category_model.dart`
  - `lib/features/worker_hiring/data/models/worker_service_model.dart`
  - `lib/features/worker_hiring/data/models/worker_slot_model.dart` (`isBookableAt(now)`)
- Repository interface + Supabase implementation:
  - `lib/features/worker_hiring/data/repositories/worker_hiring_repository.dart`
  - `lib/features/worker_hiring/data/repositories/supabase_worker_hiring_repository.dart`
  - New methods: `listWorkCategories`, `createWorkCategory`, `updateWorkCategory`, `listMyWorkerServices`, `createMyWorkerService`, `updateMyWorkerService`, `listMyWorkerSlots`, `createMyWorkerSlot`, `deactivateMyWorkerSlot`, `listPublicWorkerServices`, `listPublicWorkerSlots`.
  - Public reads use the safe views only; worker owner id resolved from `worker_profiles` by `auth.uid()`; `PostgrestException` codes mapped to `ValidationFailureException` / `NotFoundException` and then `mapError`.

### Dart — providers and screens
- `lib/features/worker_hiring/presentation/providers/worker_hiring_providers.dart`: `workCategoriesProvider`, `adminWorkCategoriesProvider`, `myWorkerServicesProvider`, `myWorkerSlotsProvider`, `publicWorkerServicesProvider`, `publicWorkerSlotsProvider`, plus duplicate-tap-guarded `WorkerServiceController`, `WorkerSlotController`, `WorkCategoryAdminController`.
- `lib/features/worker_hiring/presentation/screens/worker_services_screen.dart`: signed-in worker lists own services (active/inactive), adds/edits in a stateful dialog with category dropdown, paise price parsed with `Money.parseRupeesToPaise`, duration, active switch; toggle activates/deactivates.
- `lib/features/worker_hiring/presentation/screens/worker_availability_screen.dart`: lists own slots with state (Available / Reserved / Inactive / Past), adds future slot via date/time pickers, deactivates only future unreserved slots with confirmation; reserved/past/inactive have no deactivate action.
- `lib/features/admin/presentation/work_hire_category_management_screen.dart`: admin category list (active + inactive), add/edit dialog, deactivate via switch; no delete UI.
- `lib/features/worker_hiring/presentation/screens/worker_public_profile_screen.dart`: adds Services and Available time slots cards (loading/empty/error states inline), selectable service cards and slot chips, selection summary, keeps existing worker details/privacy contract (`9876543210` never shown), adds Manage services/availability buttons on own profile.
- `lib/features/worker_hiring/presentation/screens/hire_worker_screen.dart`: accepts optional preferred service/slot parameters from the profile selection; shows a "Your selection" card and prefills the existing work date from the slot start date. Existing date + number-of-days form and submit payload are unchanged because `work_bookings` has no `service_id`/`slot_id` yet (Phase 3 booking/quote engine work).
- Navigation:
  - `lib/app/router/app_routes.dart`: `workHireServices`, `workHireAvailability`, `workHireCategories`, optional query params on `workHireHireWorkerPath`.
  - `lib/app/router/app_router.dart`: routes registered; hire route forwards query params.
  - `lib/features/worker_hiring/presentation/screens/marketplace_home_screen.dart`: My Services and My Availability entry cards added to the hub (existing four sections preserved).
  - `lib/features/admin/presentation/admin_home_screen.dart`: "Work Hire Categories" button added.

### Tests
- `test/features/worker_hiring/fake_worker_hiring_repository.dart`: in-memory support and call counters for all new methods.
- New test files (32 tests):
  - `worker_phase2_inputs_models_test.dart` (12) — input validation/row mapping, UTC instants, paise integers, defensive model parsing/copyWith.
  - `worker_phase2_controllers_test.dart` (3) — duplicate-tap guards, mapped errors, create/update/deactivate flows.
  - `worker_services_screen_test.dart` (4) — empty/add with validation and paise price, edit + toggle, load error, signed-out.
  - `worker_availability_screen_test.dart` (5) — slot states and guarded deactivation, add default 1-hour future slot, overlap error, load error, signed-out.
  - `work_hire_category_management_test.dart` (4) — list active/inactive, create with validation, edit deactivate without delete, load error, signed-out.
  - `worker_public_profile_services_test.dart` (4) — safe services/slots display, hidden inactive/reserved, selection carried to hire form with prefilled date, own profile management buttons, inline service/slot errors, unavailable worker blocks selection/hire.

## Verification (run in `lee_shop_clone/` with Flutter 3.50.3 / Dart 3.14.3)

- `dart format lib test` → clean, 161 files, 0 changed.
- `flutter analyze lib test` → exit 1 (pre-existing lint policy): **0 errors**, 3 pre-existing unused-import warnings in untouched test files (`test/app/app_navigation_test.dart`, `test/features/startup/startup_screen_test.dart`), 69 `info` (`material.dart` deprecation notices, same class as baseline). No errors or warnings in new source files.
- `flutter test` → **177/177 passed** (145 existing + 32 new).
- `pubspec.lock` was touched transiently by implicit `flutter pub get` during tooling runs and restored; no dependency changes.
- Follow-up release build from the current Phase 2 tree with `env/dev.json` (`WORKER_HIRING_ENABLED=true`):
  - `flutter build apk --release --dart-define-from-file=env/dev.json --android-skip-build-dependency-validation` → `build/app/outputs/flutter-apk/app-release.apk` (62,229,331 bytes, SHA-256 `B90DFEF115649B08B2095FD20FC72165F1B398368C2854442550566BD7AFC489`), apksigner v2 verified, signer `CN=Android Debug` (debug key; not shippable).
  - `flutter build appbundle --release --dart-define-from-file=env/dev.json --android-skip-build-dependency-validation` → `build/app/outputs/bundle/release/app-release.aab` (60,061,587 bytes, SHA-256 `577AB270CCE1C0F672C08E32A9E820B6A7D62E1A04A3C59DF857F1163F04E250`), jarsigner verified (exit 0), same `CN=Android Debug` cert.
  - The skip flag was required because project AGP 9.1.0 is below Flutter 3.50.3's minimum 9.1.1; `android/` sources were not modified. Artifacts also copied to the root snapshot and hash-matched.
- Phase 2 SQL is **not executed/verified live**: no local Docker/Supabase, remote untouched, no device/emulator for visual/install verification.

## Remaining blockers / decisions for owner

1. **Approve and apply `supabase/manual/work_hire_phase2_setup.sql`** after `work_hire_setup.sql` (and verify the read-only post-check queries at the bottom of the script); no remote DB change was made.
2. D2 launch category list and locality still pending (seed rows are illustrative Chennai list).
3. Booking linkage (`service_id`/`slot_id`, quote immutability, atomic slot reservation) is intentionally deferred to Phase 3 per phase separation; current profile selection only prefills/displays.
4. No device/emulator or release keystore: installation/visual checks and release signing remain unverified.
5. Pending owner review before starting Phase 3.
