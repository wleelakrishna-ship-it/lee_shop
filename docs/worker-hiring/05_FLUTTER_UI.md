# 05 — Flutter/Dart UI, architecture and navigation

Use the existing Flutter theme, shared widgets, navigation, dependency injection, HTTP client, auth and state management. Flutter/Dart is mandatory. If Provider/Riverpod/Bloc/GetX/ChangeNotifier is already used, extend that approach; do not introduce a second competing state system. No Kotlin/Java/Compose UI rewrite. Make minimal native Android changes only to meet verified Flutter plugin requirements.

## Proposed module structure (adapt to repository conventions)

```text
lib/
  features/
    worker_hiring/
      data/
        models/
        worker_hiring_api.dart
        worker_hiring_repository.dart
        payment_gateway.dart
      domain/
        booking_status.dart
        booking.dart
        worker_profile.dart
      presentation/
        state/
        screens/
          marketplace_home_screen.dart
          worker_list_screen.dart
          worker_profile_screen.dart
          booking_review_screen.dart
          booking_detail_screen.dart
          my_bookings_screen.dart
          worker_registration_screen.dart
          worker_dashboard_screen.dart
          worker_availability_screen.dart
        widgets/
test/
  features/worker_hiring/
integration_test/
  worker_hiring_flow_test.dart
```

This is a proposal, not an instruction to restructure an existing layered project. Reuse common widgets, API configuration, auth interceptors, caching, error models, logging and localization. Implement typed Dart models using the existing serialization strategy, and map unknown server statuses safely; never hardcode authorization in widgets.

## Suggested Dart architecture

- Screen/widgets: display state and dispatch user actions, not raw HTTP or payment rules.
- Controller/Notifier/Cubit/ViewModel: orchestrate UI state using existing state-management pattern.
- Repository: maps API DTOs to typed domain models, handles existing error conventions and refresh.
- API service: extends existing HTTP client, bearer/session interceptor and base URL configuration.
- Gateway abstraction: fake adapter for tests and Flutter Razorpay checkout adapter; backend owns all order/capture/refund decisions.

For async operations guard against duplicate taps and stale responses; cancel pending screen requests when appropriate and never call setState after disposal. Reuse app theme, text styles, accessibility and localized currency formatting.

## Entry points and screens

| Screen | Main contents | Actions / states |
|---|---|---|
| Marketplace home | Hire a Worker, Become a Worker, My bookings; active categories | Navigate; feature-flag hidden for unavailable rollout |
| Category/search | Category filter, city/locality, sort, pagination | Clear filters, retry, empty results |
| Worker list | Photo, name, verified badge only when approved, experience, rating and review count, starting rate with its basis | Open profile, pagination/refresh |
| Worker profile | Bio, skills, service scope, actual fixed prices, reviews and bookable slots | Choose service/slot; disabled if not currently available |
| Booking review | Local date/time, task, address, scope, total, advance, balance, cancellation terms | Confirm policy and reserve; display quote change/conflict |
| Advance checkout | Reservation timer, amount, payment method via provider | Open gateway, cancel/refresh; show pending server verification |
| Booking details | Status, next action, timeline, price breakdown, refund state, support | Pay/retry when eligible, cancel, confirm work, dispute, review |
| My bookings | Upcoming/past rows and status filters | Details, refresh, pagination |
| Review | 1–5 stars, optional text | Submit once after completed service |
| Worker application | Name, verified mobile/account, category/services, experience, locality, skills, photo, availability, minimal verification consent | Save draft, upload securely, submit |
| Application status | Pending/approved/rejected/suspended, safe correction reason | Correct/resubmit when permitted |
| Worker dashboard | Upcoming requests with acceptance deadline, schedule, service profile, payment summary | Accept/reject/start/mark work done |
| Worker service editor | Scope, fixed total, duration | Create/edit service; changes affect future quotes only |
| Worker schedule | Future slot dates/times | Add/deactivate eligible slots, show reserved states |
| Worker booking details | Task, deadline, safe customer details | After acceptance reveal needed address; action buttons reflect backend next_actions |

## Proposed route IDs (adapt to actual navigator)

```
marketplace/home
marketplace/categories
marketplace/workers?categoryId&locality
marketplace/workers/{id}
marketplace/book/review/{workerId}/{serviceId}/{slotId}
marketplace/bookings
marketplace/booking/{bookingId}
marketplace/review/{bookingId}
marketplace/worker/apply
marketplace/worker/application-status
marketplace/worker/dashboard
marketplace/worker/services
marketplace/worker/availability
marketplace/worker/booking/{bookingId}
```

Keep route parameters as non-sensitive identifiers; do not put addresses, tokens or card/payment data into route strings. Handle deep links by loading data and enforcing authenticated ownership in backend.

## UI implementation contract

- DTOs map to domain models. Render amounts with INR formatting from integer paise; no floating point totals.
- Explicit loading, empty, content, validation error, recoverable error, conflict, offline and success states. Disable duplicate action while request is in flight. Maintain per-transaction idempotency keys across retries and process death.
- Preserve search/list UI when returning from profile; preserve booking draft fields carefully; never retain documents in public/shared storage.
- Re-fetch availability on selection and booking state on screen resume. Server decides access/availability/actions, not cached client.
- Save only non-sensitive IDs and necessary state across process death. Payment activity result may be delayed/lost: reconcile from server by booking/attempt ID.
- Do not display payment success or a confirmed appointment immediately after SDK callback. Show verifying/pending, then show backend status.
- Render exact dates/time in local Asia/Kolkata for launch, with timezone indication if needed. Server UTC snapshots are authoritative; countdown is approximate UI only.
- Accessible touch targets, text scaling, semantic labels, adequate contrast, screen-reader support and error text. Avoid color-only status.
- Location permission is optional; initially filter by manually entered locality/city. Never continuously track worker location.
- Notifications must not show address, phone, identity documents or bank details on lock screen.

## Customer journey state copy (examples)

- PENDING_ADVANCE: "Pay the booking advance to send your request."
- AWAITING_WORKER: "Advance received. Waiting for the worker to accept."
- CONFIRMED: "Booking confirmed."
- WORK_DONE: "Has the work been completed?"
- BALANCE_DUE: "Pay the remaining balance."
- CANCELLED: "Booking cancelled." separate refund line: "Refund requested / processing / refunded / needs assistance."
- COMPLETED: "Service completed and payment recorded."
- DISPUTED: "Support is reviewing your booking."

## Test requirements

Use Flutter unit and widget tests with fake repository/payment adapters, plus integration_test on the supported device/emulator. Reuse existing test tooling. Cover search, empty/error states, validation, disabled duplicate payment, app recreation, pending verification after lost callback, worker application status, role-restricted actions, and legacy navigation. Test on at least one supported device/emulator with real Flutter Android debug build and synthetic test data. No payment secrets in APK.
