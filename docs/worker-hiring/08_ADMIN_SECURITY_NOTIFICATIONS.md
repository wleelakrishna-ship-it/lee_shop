# 08 — Admin operations, privacy, security and notifications

Build within existing admin framework if present; otherwise scope a separately authenticated admin interface/API, after owner approves stack. No public or client-controlled admin roles.

## Admin pages and operations

| Page | Data / authorized actions |
|---|---|
| Worker verification queue | Submitted profiles, restricted verification review, approve/reject with reason, suspend with reason |
| Categories | Create/edit/deactivate, prevent accidental impact on historical quote snapshots |
| Bookings | Filter by status/date/ref, safe timeline and flags, route disputed cases to support |
| Payments | Provider IDs, amount/status, reconciliation issues, no card credentials |
| Refunds | View eligible case, request authorized refund, status/errors, retry/reconcile with operation safeguards |
| Disputes | Participants, role-restricted evidence, assigned handler, recorded resolution and financial outcome |
| Payout readiness | Worker onboarding refs, estimated entitlement, verified transfer status only; disabled execution until approved |
| Audit log | Actor, action, timestamp, target, reason, correlation ID; redacted immutable history |

Use separate permissions e.g. verification.review, booking.support, refund.request, refund.approve, payment.reconcile, category.manage. Apply least privilege and MFA if supported. For sensitive financial actions consider two-person approval, limits and alerts. No generic edit of captured amounts or arbitrary status.

## Worker verification

Draft -> submitted -> under review -> approved/rejected; approved may be suspended. Only approved and active workers are listed, verified badges are server-driven. Applicant can correct rejection and resubmit; changes to sensitive identity fields may require re-verification. Provide a reason visible to applicant without exposing internal security notes.

- Reuse verified account/mobile OTP; rate limit OTP requests and checks, never log OTP.
- Request only verification information necessary for chosen use case. Do not mandate a specific government ID without approved business/legal/provider requirements.
- Use protected uploads with server-side MIME/size validation, random identifiers, malware scanning where available, restricted bucket access and short-lived authorized links.
- Do not include documents in public profile, analytics, notification or unredacted logs. Record who viewed private verification artifacts.
- Prefer provider-managed bank/KYC onboarding. Do not expose bank details to customers.
- Define consent/notice, purpose, retention, deletion, correction, grievance and incident response procedures. Review applicable India DPDP requirements and effective dates with qualified counsel before processing production data. Reference: https://www.meity.gov.in/static/uploads/2024/06/2bf1f0e9f04e6fb4f8fef35e82c42aa5.pdf

## Backend/Android security checklist

- Authenticate via existing validated session. Check role and object ownership on every protected route; do not infer authorization from Flutter UI.
- Enforce HTTPS, parameterized DB access, safe rendering, CSRF protections for cookie-backed web admin, secure session/token storage, least-privileged DB/service accounts.
- Rate-limit login, registration, search, booking/checkout, uploads and refund actions. Set request size limits and validation.
- Expose minimal public worker data; disclose exact service address only to authorized customer, accepted worker and scoped support personnel.
- Mask identifiers where possible; no tokens, raw gateway signatures, identity artifacts or private addresses in logs/analytics.
- Rotate secrets; separate test/live environments and gateway credentials. Use no production personal data in development.
- Monitor suspicious bookings, failed signatures, unusual refund attempts and permission failures with redacted events.
- Audit admin verification, suspension, dispute, payment and refund actions; verify backup/recovery and data deletion policies.

## Notifications

Persist notification/outbox in the same transaction as status change; worker consumes reliably with event/user deduplication. In-app inbox must work without FCM. If repository supports Firebase Cloud Messaging, reuse token registration; refresh/revoke device tokens on login/logout and handle notification permission gracefully. Push contains generic status and safe booking ID; app fetches authoritative data post-auth.

| Event | Recipient | Message idea |
|---|---|---|
| Application submitted | Worker | Verification pending |
| Approved/rejected | Worker | Application status updated |
| Advance captured | Customer + assigned worker | Advance received / new booking request |
| Acceptance/rejection/expiry | Customer | Booking status updated |
| Upcoming appointment | Participants | Appointment reminder |
| Work marked done | Customer | Confirm completion |
| Balance verified | Participants | Payment status updated |
| Cancel/refund update | Participants as applicable | Booking/refund status updated |
| Dispute or reconciliation exception | Scoped admin/support | Review required |

Include next action, not sensitive details. Implement duplicate event suppression, retry and delivery failure tracking. Never use push receipt as proof that a user accepted, attended or paid.
