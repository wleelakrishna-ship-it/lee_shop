# 06 — Booking and availability engine

This file is the authoritative proposed booking lifecycle. Payment/refund/payout lifecycles remain independent. Implement a server-side transition service with authorization, preconditions, database locking, version checks, status history and reliable notifications.

## Booking state machine

```mermaid
stateDiagram-v2
  [*] --> PENDING_ADVANCE
  PENDING_ADVANCE --> AWAITING_WORKER: verified advance captured before hold expires
  PENDING_ADVANCE --> EXPIRED: hold expires
  PENDING_ADVANCE --> CANCELLED: cancellation
  AWAITING_WORKER --> CONFIRMED: worker accepts before deadline
  AWAITING_WORKER --> CANCELLED: reject/timeout/cancel
  CONFIRMED --> IN_PROGRESS: worker starts
  CONFIRMED --> CANCELLED: eligible pre-service cancellation
  IN_PROGRESS --> WORK_DONE: worker marks work done
  WORK_DONE --> BALANCE_DUE: customer confirms with balance
  WORK_DONE --> COMPLETED: customer confirms with zero balance
  BALANCE_DUE --> COMPLETED: verified balance captured
  CONFIRMED --> DISPUTED: valid dispute
  IN_PROGRESS --> DISPUTED: valid dispute
  WORK_DONE --> DISPUTED: valid dispute
  BALANCE_DUE --> DISPUTED: valid dispute
  DISPUTED --> CANCELLED: authorized resolution with applicable refund
  DISPUTED --> COMPLETED: authorized resolution and monetary obligations met
```

Admin dispute resolution may also restore the recorded prior state if the approved policy permits it, revalidating reservations and payment obligations. A post-completion complaint is a separate dispute case; do not silently reverse completion. EXPIRED, CANCELLED and COMPLETED are terminal for normal user transitions.

| Transition | Actor / mandatory guard |
|---|---|
| Create PENDING_ADVANCE | Customer, active approved worker + compatible service/slot, future slot and lead time, accepted price and policy, active reservation inserted atomically |
| To AWAITING_WORKER | Verified captured advance for exact order/amount/currency; valid active hold; set acceptance deadline |
| To CONFIRMED | Assigned approved active worker, paid advance, active reservation, before deadline |
| To IN_PROGRESS | Assigned worker, confirmed booking, allowed service start window |
| To WORK_DONE | Assigned worker, in progress |
| To BALANCE_DUE or COMPLETED | Customer confirms after WORK_DONE; zero balance completes, otherwise enable balance payment |
| To COMPLETED from BALANCE_DUE | Exactly required balance captured and verified, no unresolved blocking dispute |
| To EXPIRED | Scheduler or request-time expiry check; release reservation; reconcile any late capture |
| To CANCELLED | Eligible actor/action and policy; release reservation, record refund obligation if funds captured |
| To DISPUTED | Authorized participant while applicable; record previous state and freeze conflicting transitions/payouts |
| Resolve dispute | Privileged admin, recorded reason, policy, audited financial disposition; never bypass payment checks |

## Reserve atomically

1. Request checks actor, valid service and active worker, schedule and policy; then begin transaction.
2. Lock worker row (consistent global lock order); resolve expired reservations using same guarded transition logic.
3. Re-read worker, service, slot, current price/policy and active overlapping reservations.
4. If overlap (start < existing.end AND end > existing.start), return conflict. If invalid/changed quote, return appropriate error.
5. Persist immutable quote, status and reservation plus history/outbox in one transaction; commit.
6. Create payment order outside the database lock, using durable local attempt and retry/reconciliation protocol.

Need worker acceptance deadline comfortably before slot start. Reject new reservations not meeting minimum lead time. Validate duration matches service, prevent workers editing/deleting reserved availability. A service price change affects future reservations only.

## Expiry and cancellation

- Scheduled job claims due bookings safely (distributed lock/atomic claim), handles expired holds and response deadlines; also check expiry in accept/pay paths.
- If advance arrives after expiry/cancellation or slot is no longer reserved, do not resurrect booking or steal another reservation. Persist capture as financial exception and initiate authorized full refund for MVP test policy; notify customer/admin.
- If worker rejects or misses deadline after paid advance, cancel and create refund obligation once.
- Pre-service cancellation: proposed full refund in test policy; record original actor, reason/policy snapshot. For after-start cancellation, no-show, partial work or disputes, require support workflow and production policy approval.
- Slot freed on eligible cancellation/expiry; accepted reservations remain active through the service slot. Release after expiry of the occupied interval or terminal completion/cancellation without permitting overlapping active work.
- Admin suspension blocks new bookings and approvals; handle existing confirmed bookings case-by-case, do not silently cancel obligations.
- If refund is pending/failed, cancellation still exists; expose refund state separately, reconcile until terminal.

## Race conditions

Implement idempotent transitions with row locks and/or optimistic version checks. Test simultaneous booking, duplicate accept, accept vs expiry, cancellation vs capture, duplicate capture, work confirmation vs dispute, refund retries and gateway timeout. Record repeated valid events without repeated effects. Use durable DB event/outbox and reconcile exceptions.
