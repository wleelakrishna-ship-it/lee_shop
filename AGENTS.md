# AGENTS.md

## What this repo is
- Flutter **Android-only** e-commerce app (package `lee_shop`, applicationId `com.leeshop.lee_shop`). No ios/web/desktop targets.
- Product spec lives in `.cline/skills/*/SKILL.md`: one app for admin + customers, weight- and piece-based products, delivery/pickup, COD/UPI.
- **Phase status**: Phase 0 (demo replaced, manifest fixed) and Phase 1 (theme, router, shared widgets, foundation) are done. Supabase is linked but **not connected to Dart yet** — no `supabase_flutter` dependency, no migrations, seed, or edge functions.

## Architecture (follow this layout)
- `lib/app/` — root widget, `router/app_router.dart` + `app_routes.dart`, `theme/app_theme.dart`, spacing tokens.
- `lib/core/` — `config/env.dart`, `errors/` (sealed `AppException` + `mapError`), `format/money.dart`, `validation/validators.dart`, shared `widgets/`.
- `lib/features/<feature>/presentation/` — screens. Add a screen by registering its route in `app_router.dart` and its path in `AppRoutes`.
- State: Riverpod (`ProviderScope` in `main.dart`). Navigation: `go_router` (`context.go`, `MaterialApp.router`). No codegen and no `build_runner`.
- Money is **integer paise** everywhere. Use `Money.formatPaise` / `Money.parseRupeesToPaise`; never store/compare rupees as `double`.
- New UI should reuse `AppButton`, `AppTextField`, `LoadingView`, `EmptyState`, `ErrorView`, `PriceText`; do not put Supabase queries in widgets.

## Commands
```
flutter pub get
dart format lib test
flutter analyze                  # must be clean
flutter test                     # 16 tests, all pass
flutter test test/core/format/money_test.dart
flutter run --dart-define-from-file=env/dev.json
flutter build apk --debug        # -> build/app/outputs/flutter-apk/app-debug.apk
```
- `env/dev.json` is gitignored; copy `env/example.json` and fill in `SUPABASE_URL` and the **anon** key. Never put a service-role key in the app.
- Supabase CLI is a root npm devDependency (v3.4.0), no npm scripts: always `npx supabase ...`.
- CLI 3.x defaults to the **local** stack; remote commands need `--remote` (`--linked` is deprecated).
- Remote project `ozqktruzxyjcozalsbqj` is linked (`supabase/.temp/`) and currently has **zero migrations and no user tables**. `db push`/`db reset --linked` write to production: confirm before any remote write.
- Config is `supabase/config.jsonc` (JSONC, not `config.toml`). Seeding is enabled from `./seed.sql`, which does not exist yet.
- Local Supabase needs Docker Desktop running (it currently is not); without it local `start`, `db reset`, and `db dump` fail.

## Toolchain
- Flutter 3.47.9 / Dart 3.13.7 (`environment.sdk: ^3.13.7`). Dot-shorthand syntax is used (`.fromSeed(...)`, `.center`) — valid here, don't "fix" it.
- Android: AGP 9.1.0, Kotlin 2.4.0, Gradle 9.3.1, Java 17 target with JDK 21 installed.
- Lints: `flutter_lints` 6; analyzer ignores `android/**` and `build/**`.

## Gotchas
- `INTERNET` permission is now in `android/app/src/main/AndroidManifest.xml` (Phase 0). Keep it — release builds need it for Supabase.
- Release builds are signed with the debug key (`android/app/build.gradle.kts`) — not shippable.
- `node_modules/` is only the Supabase CLI install. `android/local.properties` is machine-specific and gitignored.
- No `.git` exists yet: `git status`/`git diff` do not work; review edits by reading files.
- No Android device or emulator is configured, so APK installation must be tested on a plugged-in phone.

## Working expectations (from `.cline` skills)
- Work one phase at a time, inspect first, explain plan and DB/security impact, wait for approval on architecture and remote DB changes.
- Before finishing: `dart format lib test`, `flutter analyze` clean, relevant tests run, changed files + DB changes reported. Never claim a build/APK/DB change without verifying it.
