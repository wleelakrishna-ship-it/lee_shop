# 03 — Database logical design and migrations

Adapt to the existing database engine, migration tooling and primary key/auth types. Names below are logical, not mandatory SQL. Prefer a marketplace prefix (e.g. `wh_`) to avoid collision with legacy orders/payments. All amounts are integer minor units (paise), currency INR, and all persisted event times are UTC. Do not store raw card data, OTP values, or payment secrets.

## Relationship overview

```mermaid
erDiagram
  users ||--o| wh_workers : owns
  wh_workers ||--o{ wh_worker_services : offers
  wh_service_categories ||--o{ wh_worker_services : categorizes
  wh_workers ||--o{ wh_slots : available
  users ||--o{ wh_bookings : customer
  wh_workers ||--o{ wh_bookings : assigned
  wh_slots ||--o{ wh_bookings : references
  wh_bookings ||--o{ wh_status_history : records
  wh_bookings ||--o{ wh_payment_attempts : has
  wh_payment_attempts ||--o{ wh_refunds : refunded
  wh_bookings ||--o| wh_reviews : reviewed
  wh_bookings ||--o{ wh_payouts : reconciled
```

## Core tables

| Logical table | Key fields and constraints |
|---|---|
| users (existing) | Reuse identity; do not add duplicate password/OTP store |
| wh_workers | id PK, user_id FK UNIQUE, display_name, photo_ref, experience_years, bio, service_city, locality, verification_status (DRAFT/SUBMITTED/UNDER_REVIEW/APPROVED/REJECTED/SUSPENDED), profile_active, version, created_at, updated_at |
| wh_service_categories | id, slug UNIQUE, display_name, description, active, ordering |
| wh_worker_services | id, worker_id, category_id, title, scope_description, price_paise (>0), currency, duration_minutes (>0), active; indexes worker/category and search |
| wh_worker_skills | id, worker_id, skill_name, optional certification_ref (protected), UNIQUE(worker_id, skill_name) |
| wh_slots | id, worker_id, starts_at, ends_at (> start), active, version; UNIQUE(worker_id, starts_at, ends_at), indexed worker and interval |
| wh_bookings | id, public_ref UNIQUE, customer_id, worker_id, service_id, slot_id, booking_status, start/end snapshot, private service_address/notes, total_paise, advance_paise, balance_paise, commission_basis_points, commission_paise, currency, quote/policy snapshot and version, hold_expires_at, acceptance_expires_at, completion fields, version, timestamps |
| wh_active_reservations | slot_id PK/FK, booking_id UNIQUE FK, worker_id, starts_at, ends_at, reservation_state, expires_at nullable; active rows only, lock worker or enforce exclusion for overlap |
| wh_status_history | id, booking_id, from_status, to_status, actor_type, actor_id nullable, reason_code, event_id/request_id, timestamp; append-only |
| wh_payment_attempts | id, booking_id, purpose ADVANCE/BALANCE, amount_paise, currency, status, provider, provider_order_id UNIQUE nullable, provider_payment_id UNIQUE nullable, operation_key UNIQUE, created_at, updated_at; support failed/retried attempts |
| wh_payment_obligations | id, booking_id, purpose UNIQUE with booking_id, required_paise, captured_payment_attempt_id nullable UNIQUE, net_refunded_paise, status; at most one successful obligation fulfillment; separately record any unexpected additional capture for reconciliation/refund |
| wh_gateway_events | id, provider, event_id, UNIQUE(provider,event_id), payload_hash, processing_status, attempts, received_at, processed_at, minimal redacted payload or protected reference |
| wh_refunds | id, payment_attempt_id, booking_id, amount_paise, reason, provider_refund_id UNIQUE nullable, operation_key UNIQUE, status, timestamps |
| wh_payouts | id, booking_id, worker_id, amount_paise, currency, status, provider_transfer_id UNIQUE nullable, operation_key UNIQUE, timestamps; records only until live payout approved |
| wh_reviews | id, booking_id UNIQUE, reviewer_id, worker_id, rating 1..5, text, moderation_status, created_at |
| wh_verifications | id, worker_id, verification_type, protected_artifact_ref (nullable), status, reviewer_id, reason_code, verified_at, retention_until |
| wh_disputes | id, booking_id, opened_by, category, protected details, status, assigned_admin_id, resolution, timestamps |
| wh_notifications / outbox | event_id, user_id, template_key, safe payload, status, dedup_key UNIQUE, timestamps |
| wh_audit_log | actor_id/type, action, object_ref, redacted change summary, reason, correlation_id, timestamp |
| wh_idempotency | actor_id, operation, request_key, request_hash, result_ref/status, expiry; UNIQUE(actor_id, operation, request_key) |

Sensitive worker contact, payout onboarding refs, verification artifacts and private service address must have restricted access and retention. Prefer provider-managed onboarding over storing bank numbers.

## Critical constraints/invariants

- Worker/service/slot must be active and compatible when reserving; slot belongs to worker.
- 0 < advance <= total; balance = total - advance; commission <= approved basis amount. Exact rounding is server-defined and tested.
- Active reservations must never overlap for a worker. In PostgreSQL consider a range exclusion constraint. In MySQL/other engines serialize reserve/release using a worker row lock plus overlap check in one transaction. Unique same-slot reservation alone is insufficient if slots overlap.
- Do not delete booking history or captured payments. Restrict deletion of linked records; use inactive/status markers and privacy-safe retention handling.
- Booking/payment/refund statuses use checked values or validated enums; backend transition function is source of truth.
- Refund cumulative total never exceeds verified captured amount; lock relevant payment when reserving refund amount, include pending refunds and account for external refund reconciliation.
- Index public workers by verification/active/city/locality, services by category/active, bookings by customer/worker/status/start, payments by order/provider IDs, refund statuses and jobs by due time.
- FK/index lengths/type consistency must match the actual DB; migration review is mandatory.

## Migration workflow

1. Map logical names to existing schema; generate versioned additive migrations and rollback/forward fix strategy.
2. Apply to a backed-up local test DB, seed synthetic categories and users/workers only in development.
3. Test FK/unique/check constraints and concurrent booking/payment operations.
4. Verify legacy app reads/writes/order history unaffected; no real data or credentials in fixtures.
5. Staging migration rehearsal and backup/restore verification. Production migration requires owner approval.
