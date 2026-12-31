// Pure Razorpay adapter helpers shared by Edge Functions and Node self-checks.
// No Deno or Node-specific APIs are used here: Web Crypto only.
// Secrets are supplied by the backend environment and never returned to Flutter.

export type PaymentOutcome =
  | 'CAPTURED'
  | 'AUTHORIZED'
  | 'PENDING'
  | 'FAILED'
  | 'RECONCILIATION_REQUIRED';

export type RefundOutcome =
  | 'PROCESSED'
  | 'PROCESSING'
  | 'FAILED'
  | 'RECONCILIATION_REQUIRED';

export interface RazorpayPayment {
  id?: string;
  order_id?: string;
  status?: string;
  amount?: number;
  currency?: string;
  captured?: boolean;
  [key: string]: unknown;
}

export interface RazorpayOrder {
  id?: string;
  status?: string;
  amount?: number;
  currency?: string;
  receipt?: string;
  [key: string]: unknown;
}

export interface RazorpayRefund {
  id?: string;
  payment_id?: string;
  amount?: number;
  currency?: string;
  status?: string;
  receipt?: string;
  notes?: Record<string, unknown>;
  [key: string]: unknown;
}

export interface AttemptReference {
  attempt_id?: string;
  provider_order_id?: string | null;
  amount_paise?: number;
  currency?: string;
  provider_payment_id?: string | null;
  status?: string;
}

export interface PaymentMatchResult {
  ok: boolean;
  reason?: string;
}

function toHex(bytes: Uint8Array): string {
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    out += bytes[i].toString(16).padStart(2, '0');
  }
  return out;
}

function utf8Bytes(value: string): Uint8Array {
  return new TextEncoder().encode(value);
}

export async function hmacSha256Hex(
  secret: string,
  message: string | Uint8Array,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    'raw',
    utf8Bytes(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const data = typeof message === 'string' ? utf8Bytes(message) : message;
  const signature = await crypto.subtle.sign('HMAC', key, data);
  return toHex(new Uint8Array(signature));
}

export async function sha256Hex(message: string | Uint8Array): Promise<string> {
  const data = typeof message === 'string' ? utf8Bytes(message) : message;
  const digest = await crypto.subtle.digest('SHA-256', data);
  return toHex(new Uint8Array(digest));
}

/** Constant-time comparison for hex signatures of potentially different sizes. */
export function constantTimeEqual(a: string, b: string): boolean {
  const left = a.toLowerCase();
  const right = b.toLowerCase();
  const length = Math.max(left.length, right.length);
  let diff = left.length === right.length ? 0 : 1;
  for (let i = 0; i < length; i++) {
    const ca = i < left.length ? left.charCodeAt(i) : 0;
    const cb = i < right.length ? right.charCodeAt(i) : 0;
    diff |= ca ^ cb;
  }
  return diff === 0;
}

/**
 * Razorpay checkout signature: HMAC-SHA256("order_id|payment_id", key_secret).
 * The order id MUST be the order id stored on the server, never the client
 * supplied order id alone.
 */
export async function verifyPaymentSignature(
  orderId: string,
  paymentId: string,
  signature: string,
  keySecret: string,
): Promise<boolean> {
  if (!orderId || !paymentId || !signature || !keySecret) return false;
  const expected = await hmacSha256Hex(keySecret, `${orderId}|${paymentId}`);
  return constantTimeEqual(expected, signature);
}

/** Razorpay webhook signature: HMAC-SHA256(raw_request_bytes, webhook_secret). */
export async function verifyWebhookSignature(
  rawBody: string | Uint8Array,
  signature: string,
  webhookSecret: string,
): Promise<boolean> {
  if (!rawBody || !signature || !webhookSecret) return false;
  const expected = await hmacSha256Hex(webhookSecret, rawBody);
  return constantTimeEqual(expected, signature);
}

/** Only a provider-confirmed captured payment is proof of capture. */
export function mapPaymentOutcome(status: string | null | undefined): PaymentOutcome {
  switch ((status ?? '').toLowerCase().trim()) {
    case 'captured':
      return 'CAPTURED';
    case 'authorized':
      return 'AUTHORIZED';
    case 'failed':
      return 'FAILED';
    case 'created':
    case 'pending':
      return 'PENDING';
    // refunded/partially_refunded mean money moved earlier; do not attempt a
    // second capture/refund from a callback or stale webhook.
    default:
      return 'RECONCILIATION_REQUIRED';
  }
}

export function mapRefundOutcome(
  status: string | null | undefined,
): RefundOutcome {
  switch ((status ?? '').toLowerCase().trim()) {
    case 'processed':
      return 'PROCESSED';
    case 'created':
    case 'pending':
    case 'processing':
      return 'PROCESSING';
    case 'failed':
      return 'FAILED';
    default:
      return 'RECONCILIATION_REQUIRED';
  }
}

export function buildOrderPayload(
  attempt: AttemptReference,
  ids: { bookingId: string; purpose: string },
): Record<string, unknown> {
  const attemptId = String(attempt.attempt_id ?? '');
  if (!attemptId) throw new Error('attempt_id is required');
  const amount = Number(attempt.amount_paise ?? 0);
  if (!Number.isInteger(amount) || amount <= 0) {
    throw new Error('amount_paise must be a positive integer');
  }
  const receipt = `wh_${attemptId.replace(/-/g, '').slice(0, 32)}`;
  return {
    amount,
    currency: attempt.currency ?? 'INR',
    receipt,
    notes: {
      booking_id: ids.bookingId,
      attempt_id: attemptId,
      purpose: ids.purpose,
      source: 'work_hire',
    },
  };
}

export function buildRefundPayload(
  refund: {
    refund_id?: string;
    operation_key?: string;
    amount_paise?: number;
    booking_id?: string;
  },
): Record<string, unknown> {
  const amount = Number(refund.amount_paise ?? 0);
  if (!Number.isInteger(amount) || amount <= 0) {
    throw new Error('refund amount must be a positive integer');
  }
  const receipt = String(refund.operation_key ?? refund.refund_id ?? '')
    .slice(0, 40);
  return {
    amount,
    receipt,
    notes: {
      refund_obligation_id: String(refund.refund_id ?? ''),
      booking_id: String(refund.booking_id ?? ''),
      operation_key: String(refund.operation_key ?? ''),
      source: 'work_hire',
    },
  };
}

export function validateOrderResponse(
  order: RazorpayOrder,
  attempt: AttemptReference,
): PaymentMatchResult {
  if (!order || typeof order.id !== 'string' || order.id.length < 5) {
    return { ok: false, reason: 'Provider order id missing.' };
  }
  if (Number(order.amount) !== Number(attempt.amount_paise)) {
    return { ok: false, reason: 'Provider order amount mismatch.' };
  }
  if ((order.currency ?? '').toUpperCase() !== (attempt.currency ?? 'INR').toUpperCase()) {
    return { ok: false, reason: 'Provider order currency mismatch.' };
  }
  return { ok: true };
}

export function validatePaymentAgainstAttempt(
  payment: RazorpayPayment,
  attempt: AttemptReference,
): PaymentMatchResult {
  if (!payment || typeof payment.id !== 'string' || payment.id.length < 5) {
    return { ok: false, reason: 'Provider payment id missing.' };
  }
  if (!attempt.provider_order_id || payment.order_id !== attempt.provider_order_id) {
    return { ok: false, reason: 'Provider payment order does not match the stored order.' };
  }
  if (Number(payment.amount) !== Number(attempt.amount_paise)) {
    return { ok: false, reason: 'Provider payment amount does not match the attempt.' };
  }
  if (
    (payment.currency ?? '').toUpperCase() !==
      (attempt.currency ?? 'INR').toUpperCase()
  ) {
    return { ok: false, reason: 'Provider payment currency does not match the attempt.' };
  }
  return { ok: true };
}

/**
 * Chooses the authoritative payment from `GET /orders/:id/payments` for
 * reconciliation: prefer the stored payment id, then captured, authorized,
 * and finally the most recent created/failed payment. Never guesses capture.
 */
export function chooseReconciliationPayment(
  payments: RazorpayPayment[],
  attempt: AttemptReference,
): RazorpayPayment | null {
  const list = Array.isArray(payments) ? payments.filter(Boolean) : [];
  if (list.length === 0) return null;
  if (attempt.provider_payment_id) {
    const stored = list.find((p) => p.id === attempt.provider_payment_id);
    if (stored) return stored;
  }
  const rank = (status: string | undefined): number => {
    switch ((status ?? '').toLowerCase()) {
      case 'captured':
        return 0;
      case 'authorized':
        return 1;
      case 'created':
      case 'pending':
        return 2;
      case 'failed':
        return 3;
      default:
        return 4;
    }
  };
  return [...list].sort((a, b) => rank(a.status) - rank(b.status))[0] ?? null;
}

/** Redacts a Razorpay webhook to only the metadata needed for accounting. */
export function redactWebhookPayload(
  event: Record<string, unknown>,
): Record<string, unknown> {
  const payload = (event.payload ?? {}) as Record<string, unknown>;
  const out: Record<string, unknown> = {
    event: typeof event.event === 'string' ? event.event : null,
  };
  const paymentEntity = (
    (payload.payment as Record<string, unknown> | undefined)?.entity ??
      null
  ) as Record<string, unknown> | null;
  if (paymentEntity) {
    out.payment = {
      id: paymentEntity.id ?? null,
      order_id: paymentEntity.order_id ?? null,
      status: paymentEntity.status ?? null,
      amount: paymentEntity.amount ?? null,
      currency: paymentEntity.currency ?? null,
    };
  }
  const refundEntity = (
    (payload.refund as Record<string, unknown> | undefined)?.entity ?? null
  ) as Record<string, unknown> | null;
  if (refundEntity) {
    out.refund = {
      id: refundEntity.id ?? null,
      payment_id: refundEntity.payment_id ?? null,
      status: refundEntity.status ?? null,
      amount: refundEntity.amount ?? null,
      currency: refundEntity.currency ?? null,
      receipt: refundEntity.receipt ?? null,
    };
  }
  const orderEntity = (
    (payload.order as Record<string, unknown> | undefined)?.entity ?? null
  ) as Record<string, unknown> | null;
  if (orderEntity) {
    out.order = {
      id: orderEntity.id ?? null,
      status: orderEntity.status ?? null,
      amount: orderEntity.amount ?? null,
      amount_paid: orderEntity.amount_paid ?? null,
      currency: orderEntity.currency ?? null,
    };
  }
  return out;
}
