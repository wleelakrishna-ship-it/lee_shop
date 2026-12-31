# Hire a Professional — Flutter/Dart OpenCode implementation kit

**Purpose:** Add a worker hiring and advance-booking marketplace to an existing Flutter application (Dart, targeting Android) without breaking its current features.

**Status:** Flutter and Dart are confirmed by the owner. Existing source and backend details have not been inspected. This is an implementation specification, not implemented code.

## How to use

1. Download the Markdown files and keep them together in the existing project's root under `docs/worker-hiring/`.
2. Open the existing Flutter project root (the directory containing pubspec.yaml) in OpenCode. Also open existing backend/admin repositories if separate.
3. Paste the initial prompt below into OpenCode.
4. Complete the audit before approving implementation. Run one phase at a time; review the diff and tests before requesting the next phase.
5. Use `10_FLUTTER_IMPLEMENTATION_TRACKER.md` to record completed work, test evidence and remaining decisions. Do not mark any item done without evidence.

## Initial prompt to paste into OpenCode

> Read every Markdown file under docs/worker-hiring/ in numeric order. Begin with 02_FLUTTER_REPOSITORY_AUDIT.md only. Inspect the current Flutter and Dart codebase, pubspec.yaml, lib/ architecture, state management, routing, existing API client, backend/database/auth, existing payment integration and deployment setup; report exact observed paths and current risks. Do not implement or change anything yet. Produce a gap analysis, propose file-level changes, identify missing repositories and present open business decisions from 01_PRODUCT_REQUIREMENTS.md. Do not rewrite the existing app, replace its technology stack, expose secrets or change production data. After I approve the audit, execute one phase at a time using 10_FLUTTER_IMPLEMENTATION_TRACKER.md. At each phase, explain changes, show tests/run results, update the tracker, and stop for my review.

## File map

| File | Role |
|---|---|
| 01_PRODUCT_REQUIREMENTS.md | Scope, roles, flows, business rules, decision gates |
| 02_FLUTTER_REPOSITORY_AUDIT.md | Read-only audit and integration plan |
| 03_DATABASE_DESIGN.md | Logical data model, constraints, migrations |
| 04_BACKEND_API.md | REST contracts, authorization, errors |
| 05_FLUTTER_UI.md | Customer and worker screens, navigation, app behavior |
| 06_BOOKING_ENGINE.md | Reservation, state transitions, expirations, cancellation |
| 07_FLUTTER_PAYMENTS_AND_PAYOUTS.md | Razorpay test integration, verification, refunds, settlement |
| 08_ADMIN_SECURITY_NOTIFICATIONS.md | Admin, privacy, identity verification and notifications |
| 09_FLUTTER_TESTING_RELEASE.md | Test matrix, acceptance and release gates |
| 10_FLUTTER_IMPLEMENTATION_TRACKER.md | Phased implementation checklist and OpenCode prompts |

## Non-negotiable constraints for OpenCode

- Read repository-level instructions first. Locate and use existing source, coding conventions, existing auth and API patterns. Do not invent paths or services.
- Reuse the existing Flutter/Dart project and its backend. Keep its current package name, theme, routing, state management, networking, session storage, API contracts and build configuration. Do not rebuild the UI in Kotlin, Java, Compose, React Native, or another framework.
- The existing backend technology is unknown; inspect it and extend it without replacing its framework, database or auth. If separate code is unavailable, report the blocker. Do not infer the current project is FarmMillet.
- Prefer additive marketplace modules, migrations and routes; use feature flags, including a separate live-payment flag.
- Keep credentials, API secrets, personal documents, and bank data out of Flutter app, Git, logs, test fixtures and screenshots.
- Do not change or remove existing user roles, app IDs, sign-in behavior, order/payment tables or production configuration without an explicitly approved migration plan.
- No real payment, refund, transfer, deployment, destructive migration, or release without owner approval and verified provider setup.
- All examples use synthetic data; prices and policies are provisional.
- If an essential decision is unresolved, test with clearly labelled defaults and block production usage.

## Flutter project placement

The kit belongs under `docs/worker-hiring/` alongside the existing `pubspec.yaml`. Do not run `flutter create` or scaffold a replacement app. Inspect `lib/`, `test/`, `integration_test/` (if present), `android/`, assets and flavors before making changes. Native platform changes are permitted only when required for an approved plugin and should be minimal.
