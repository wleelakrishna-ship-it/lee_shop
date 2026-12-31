# 01 — Product requirements and MVP

## Goal and roles

Customers find and book approved workers for physical services. Workers self-register, manage availability and respond to bookings. Admin verifies profiles, manages disputes/refunds and monitors payments.

- Customer: discover, book, pay advance, track, complete, pay balance, review.
- Worker: apply, update permitted profile fields, define bookable slots, accept/reject requests, mark work performed; view own bookings and payment status.
- Admin: approve/reject/suspend workers, manage categories, monitor bookings and payment reconciliation, review cancellation/refund and dispute cases.
- Existing app users retain their existing permissions. Worker capability is an approved marketplace profile linked to the authenticated user, not a client-controlled admin/role switch.

## MVP scope

- Two feature entry points: **Hire a Worker** and **Become a Worker**.
- Worker onboarding, approval and safe public profile.
- Category/location filter, experience, indicative rate, available slot selection.
- Fixed-price quote for a single chosen service/slot; exact inclusions shown before paying.
- Advance checkout, server-confirmed booking, worker acceptance, progress, customer completion and remaining balance.
- Cancellation, timeout, refund status, basic completed-booking review.
- Admin workflow, audit trail, reliable in-app notifications.
- Start with Chennai and a configurable category catalogue. Example seeds: electrician, plumber, carpenter, painter, AC technician, house cleaning, driver, construction worker, mechanic, gardener. Owner selects launch categories and service definitions.

Exclude marketplace chat, AI matching, dynamic pricing, subscriptions, recurring bookings, automatic live payouts and route-distance tracking from MVP. Maps and push are optional enhancements; typed locality and in-app updates must work without location or push permission.

## Customer journey

1. Existing authenticated customer enters marketplace and selects category/locality.
2. Browse published workers, see experience, verified status, rating/count, price and service details.
3. Pick a service and a concrete future slot; confirm service address, task description, quote, cancellation terms.
4. Backend calculates quote, reserves slot for a short configurable time, creates pending booking.
5. Customer pays advance in gateway test mode initially. Server confirms captured payment; app shows awaiting worker acceptance (not yet confirmed appointment).
6. Worker accepts within deadline or rejects; rejection/timeout triggers cancellation and refund workflow.
7. Accepted worker can see required service address, start and mark work done.
8. Customer confirms work done (or opens dispute), then pays remaining balance if any.
9. Verified captured balance (or zero balance) completes the booking. Customer may leave one review.
10. Customer tracks cancellation/refund status and can contact support; no false promise that refund is instant.

## Provisional business decisions — owner must confirm before any live launch

| Decision | Suggested test-mode default | Production requirement |
|---|---|---|
| Payment ordering | Pay advance before worker accepts, as described in the idea | Confirm customer messaging and worker response SLA |
| Pricing | Fixed total per quote; 20% advance, configurable with bounds | Decide rate, taxes, fees, inclusions and any minimum |
| Commission | Illustrative 10% of approved pre-defined service amount | Define contractual calculation basis, rounding, fee payer, taxes, payout policy |
| Slot hold | 15 minutes for initial checkout | Configure expiration/retry and handle late captures |
| Acceptance deadline | 30 minutes from capture; bookings far enough ahead | Confirm operational SLA, lead time and customer support |
| Cancellations | Full refund of captured payments for eligible pre-service cancellations/rejections/timeouts in test mode | Approve policy including late cancellation, no-show, partial work, disputes |
| Final payment | In-app, after customer's confirmation | Confirm customer/worker obligations, collection options |
| Payout | Disabled/mock until gateway marketplace eligibility and settlement agreement approved | Implement only allowed payout/transfer process |
| Identity | Minimal necessary verification, manual review of protected artifacts/references | Confirm acceptable IDs, lawful handling, retention, deletion and access |

Examples: ₹1,000 total, ₹200 advance, ₹800 balance, ₹100 illustrative commission and ₹900 worker contractual gross entitlement before applicable fees/taxes/adjustments. These are test calculations, not production pricing advice or actual settlement amounts.

## Functional acceptance

- Approved, active workers only appear publicly; unapproved workers can view their own application.
- Unauthorized users cannot read another customer's booking or another worker's sensitive data.
- Active reservation prevents two customers booking the same worker/overlapping time.
- Price/advance/policy are immutable snapshots at reservation; app cannot dictate amounts.
- Payment success requires backend verification; worker accepts only a paid, active request.
- Repeated callbacks/retries cannot duplicate charges, bookings, refunds, or payout records.
- Cancellation and monetary refund lifecycle are visible independently.
- Existing app flows still pass regression tests.

## Non-functional target

Responsive Flutter UI, reliable pagination, resilient retry, UTC persistence and India local-time display, accessibility, server-enforced authorization, auditable actions, no PII/secrets in telemetry. Establish measurable latency/error-rate targets after repository and infrastructure audit.
