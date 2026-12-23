# 04 — Backend API contract

Map this namespace to the existing backend convention, e.g. `/api/v1/worker-hiring`. Reuse auth middleware. Never derive actor identity, permission, total or payment status from untrusted client fields. Every route enforces object-level access on server.

## Endpoint inventory

| Method + relative path | Actor | Purpose |
|---|---|---|
| GET /categories | authenticated user | Active catalogue |
| POST /workers/me | user | Create own draft worker profile |
| GET/PATCH /workers/me | worker applicant | Read/update allowed private fields |
| POST /workers/me/verification-uploads | applicant | Initiate restricted upload or provider verification |
| POST /workers/me/submit | applicant | Submit for approval |
| GET /workers | customer | Approved public profiles, category/city/locality/sort/pagination |
| GET /workers/{workerId} | customer | Safe public profile / active services |
| GET /workers/{workerId}/slots?from=&to= | customer | Available concrete slots |
| GET/POST /workers/me/services | worker | Read/create own service |
| PATCH /workers/me/services/{serviceId} | worker | Update own service |
| GET/POST /workers/me/slots | worker | List/create own working slots |
| DELETE /workers/me/slots/{slotId} | worker | Deactivate unreserved future slot |
| POST /bookings | customer | Validate and reserve (idempotent) |
| GET /bookings | customer or worker | Scope to actor and view; status/pagination |
| GET /bookings/{id} | participant or authorized admin | Role-safe booking projection |
| POST /bookings/{id}/accept | assigned worker | Accept paid request |
| POST /bookings/{id}/reject | assigned worker | Reject paid request |
| POST /bookings/{id}/cancel | participant | Eligible cancellation request |
| POST /bookings/{id}/start | assigned worker | Start accepted service |
| POST /bookings/{id}/mark-work-done | assigned worker | Await customer confirmation |
| POST /bookings/{id}/confirm-work | customer | Confirm work, enable balance or complete |
| POST /bookings/{id}/disputes | participant | Open case |
| POST /bookings/{id}/payments/order | customer | Create/reuse advance or balance gateway order |
| POST /bookings/{id}/payments/verify | customer | Submit checkout result for backend verification |
| GET /bookings/{id}/payments | participant | Safe payment/refund summary |
| POST /payments/webhook | gateway | Raw-body signature verification and durable processing |
| POST /bookings/{id}/review | customer | One review after completed service |
| GET /notifications | user | Own in-app notifications |
| PATCH /notifications/{id}/read | user | Own notification only |
| GET /admin/workers | authorized admin | Queue and search |
| POST /admin/workers/{id}/approve or /reject or /suspend | admin | Moderated worker state changes |
| GET/POST/PATCH /admin/categories[...] | admin | Catalogue management |
| GET /admin/bookings, /admin/payments, /admin/refunds, /admin/disputes | admin | Scoped operations/reconciliation |
| POST /admin/bookings/{id}/refunds | privileged admin | Policy-authorized refund request |
| POST /admin/disputes/{id}/resolve | privileged admin | Auditable resolution; state/payment guards remain |

Use an explicit action endpoint for sensitive transitions; never generic status PATCH. Add private provider onboarding routes only if approved. Do not expose a public payout execution endpoint.

## Example request/response — reservation

```http
POST /api/v1/worker-hiring/bookings
Authorization: Bearer <existing-session-token>
Idempotency-Key: reserve-client-generated-uuid
Content-Type: application/json
```

```json
{
  "worker_id": "w_demo",
  "service_id": "s_demo",
  "slot_id": "slot_demo",
  "expected_total_paise": 100000,
  "accepted_policy_version": "mvp-test-v1",
  "service_address": {"locality": "Panaiyur", "address": "Synthetic test address"},
  "task_notes": "Example repair"
}
```

```json
{
  "data": {
    "id": "b_demo",
    "status": "PENDING_ADVANCE",
    "currency": "INR",
    "total_paise": 100000,
    "advance_paise": 20000,
    "balance_paise": 80000,
    "policy_version": "mvp-test-v1",
    "hold_expires_at": "2027-01-01T05:15:00Z",
    "next_actions": ["PAY_ADVANCE"]
  }
}
```

All values are synthetic. Calculate from current DB price; if expected total or accepted policy is stale return 409 and a new quote for explicit customer acceptance. Never bill silently at a changed price.

## Payment order and verify

```json
{"purpose":"ADVANCE"}
```

Server returns `attempt_id, gateway_order_id, gateway_key_id, amount_paise, currency, status` (never key secret). Same-purpose active attempt may be reused after provider reconciliation. Balance allowed only in BALANCE_DUE.

```json
{
  "attempt_id":"pa_demo",
  "razorpay_order_id":"order_demo",
  "razorpay_payment_id":"pay_demo",
  "razorpay_signature":"<gateway-provided-signature>"
}
```

Success response reflects server-known status; use pending if capture not confirmed. Flutter polls/refreshes booking state; callback alone is not confirmation.

## Public vs private response

Public worker fields: id, display_name, safe photo URL, category/service summaries, locality, years, published price, rating/count, availability summary. No exact residential address, verification artifacts, bank details, personal phone/email or admin notes.

Booking includes role-safe payment summaries and actions. Before acceptance the worker sees approximate locality and task details only; after acceptance reveal minimum service address/contact needed for fulfillment. Admin access must be permission-scoped and logged.

## HTTP and validation

- 200/201 success; 202 accepted for asynchronous processing where appropriate.
- 400 invalid syntax; 401 unauthenticated; 403 forbidden (or 404 for private inaccessible resource); 404 missing; 409 conflict/stale state/sold slot/idempotency mismatch; 422 invalid fields/business rule; 429 throttled; 5xx generic recoverable error.
- Use existing envelope or `{"error":{"code":"SLOT_UNAVAILABLE","message":"This time is no longer available.","request_id":"..."}}`.
- Validate IDs, enums, text lengths, dates, locale, page size, upload type/size. Whitelist sort keys. Parameterize queries.
- Put actor/operation/request key plus hash in durable idempotency store for reservation, checkout, lifecycle actions, admin refund; reject same key/different payload.
- Never return stack traces, raw provider payloads or secrets. Test every endpoint's authentication, ownership, role and validation.
