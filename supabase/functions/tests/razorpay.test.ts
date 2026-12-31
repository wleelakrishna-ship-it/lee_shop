// Node-runnable self-checks for the pure Razorpay adapter helpers.
// Run with: node --test supabase/functions/tests/razorpay.test.ts
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import test from 'node:test';

import {
  buildOrderPayload,
  buildRefundPayload,
  chooseReconciliationPayment,
  constantTimeEqual,
  hmacSha256Hex,
  mapPaymentOutcome,
  mapRefundOutcome,
  redactWebhookPayload,
  sha256Hex,
  validateOrderResponse,
  validatePaymentAgainstAttempt,
  verifyPaymentSignature,
  verifyWebhookSignature,
} from '../_shared/razorpay.ts';

const SECRET = 'test_secret_value';

test('HMAC-SHA256 matches node crypto and signatures verify constant-time', async () => {
  const message = 'order_test123|pay_test456';
  const expected = createHmac('sha256', SECRET).update(message).digest('hex');
  assert.equal(await hmacSha256Hex(SECRET, message), expected);
  assert.equal(await verifyPaymentSignature('order_test123', 'pay_test456', expected, SECRET), true);
  assert.equal(await verifyPaymentSignature('order_test123', 'pay_test456', `${expected}00`, SECRET), false);
  assert.equal(await verifyPaymentSignature('order_other', 'pay_test456', expected, SECRET), false);
  assert.equal(await verifyPaymentSignature('order_test123', 'pay_test456', 'not-hex', SECRET), false);
  assert.equal(await verifyPaymentSignature('', 'pay_test456', expected, SECRET), false);
  assert.equal(constantTimeEqual('abc', 'abc'), true);
  assert.equal(constantTimeEqual('abc', 'abd'), false);
  assert.equal(constantTimeEqual('abc', 'abcd'), false);
});

test('webhook signature verifies raw bytes and rejects tampering', async () => {
  const rawBody = '{"event":"payment.captured","id":"evt_1"}';
  const signature = createHmac('sha256', SECRET).update(rawBody).digest('hex');
  assert.equal(await verifyWebhookSignature(rawBody, signature, SECRET), true);
  assert.equal(
    await verifyWebhookSignature(new TextEncoder().encode(rawBody), signature, SECRET),
    true,
  );
  assert.equal(
    await verifyWebhookSignature(rawBody.replace('captured', 'failed'), signature, SECRET),
    false,
  );
  assert.equal(await verifyWebhookSignature(rawBody, '', SECRET), false);
  assert.equal(await sha256Hex(rawBody).then((h) => h.length), 64);
});

test('payment/refund status mapping never treats authorization or callback as capture', () => {
  assert.equal(mapPaymentOutcome('captured'), 'CAPTURED');
  assert.equal(mapPaymentOutcome('CAPTURED'), 'CAPTURED');
  assert.equal(mapPaymentOutcome('authorized'), 'AUTHORIZED');
  assert.equal(mapPaymentOutcome('created'), 'PENDING');
  assert.equal(mapPaymentOutcome('pending'), 'PENDING');
  assert.equal(mapPaymentOutcome('failed'), 'FAILED');
  assert.equal(mapPaymentOutcome('refunded'), 'RECONCILIATION_REQUIRED');
  assert.equal(mapPaymentOutcome('partially_refunded'), 'RECONCILIATION_REQUIRED');
  assert.equal(mapPaymentOutcome(undefined), 'RECONCILIATION_REQUIRED');
  assert.equal(mapRefundOutcome('processed'), 'PROCESSED');
  assert.equal(mapRefundOutcome('pending'), 'PROCESSING');
  assert.equal(mapRefundOutcome('created'), 'PROCESSING');
  assert.equal(mapRefundOutcome('failed'), 'FAILED');
  assert.equal(mapRefundOutcome('weird'), 'RECONCILIATION_REQUIRED');
});

test('order and payment validation require matching stored order, amount and currency', () => {
  const attempt = {
    attempt_id: 'att-1',
    provider_order_id: 'order_abc',
    amount_paise: 10000,
    currency: 'INR',
  };
  assert.equal(validateOrderResponse({ id: 'order_abc', amount: 10000, currency: 'INR' }, attempt).ok, true);
  assert.equal(validateOrderResponse({ id: 'order_abc', amount: 9999, currency: 'INR' }, attempt).ok, false);
  assert.equal(validateOrderResponse({ id: 'order_abc', amount: 10000, currency: 'USD' }, attempt).ok, false);
  assert.equal(validateOrderResponse({ amount: 10000, currency: 'INR' }, attempt).ok, false);

  const payment = {
    id: 'pay_abc',
    order_id: 'order_abc',
    status: 'captured',
    amount: 10000,
    currency: 'INR',
  };
  assert.equal(validatePaymentAgainstAttempt(payment, attempt).ok, true);
  assert.equal(validatePaymentAgainstAttempt({ ...payment, order_id: 'order_other' }, attempt).ok, false);
  assert.equal(validatePaymentAgainstAttempt({ ...payment, amount: 1 }, attempt).ok, false);
  assert.equal(validatePaymentAgainstAttempt({ ...payment, currency: 'USD' }, attempt).ok, false);
  assert.equal(validatePaymentAgainstAttempt({ ...payment, id: '' }, attempt).ok, false);
});

test('reconciliation chooses stored then captured then authorized; never invents capture', () => {
  const attempt = { attempt_id: 'att-1', provider_order_id: 'order_abc', amount_paise: 100, currency: 'INR' };
  assert.equal(chooseReconciliationPayment([], attempt), null);
  const failed = { id: 'pay_failed', status: 'failed' };
  const authorized = { id: 'pay_auth', status: 'authorized' };
  const captured = { id: 'pay_cap', status: 'captured' };
  assert.equal(chooseReconciliationPayment([failed, authorized, captured], attempt)?.id, 'pay_cap');
  assert.equal(chooseReconciliationPayment([failed, authorized], attempt)?.id, 'pay_auth');
  assert.equal(chooseReconciliationPayment([failed], attempt)?.id, 'pay_failed');
  assert.equal(
    chooseReconciliationPayment([captured, failed], { ...attempt, provider_payment_id: 'pay_failed' })?.id,
    'pay_failed',
  );
});

test('payload builders preserve paise, booking/attempt refs and operation key notes', () => {
  const order = buildOrderPayload(
    { attempt_id: '12345678-1234-1234-1234-123456789012', amount_paise: 10000, currency: 'INR' },
    { bookingId: 'booking-1', purpose: 'ADVANCE' },
  );
  assert.equal(order.amount, 10000);
  assert.equal(order.currency, 'INR');
  assert.equal((order.receipt as string).startsWith('wh_'), true);
  assert.equal((order.notes as Record<string, unknown>).attempt_id, '12345678-1234-1234-1234-123456789012');
  assert.throws(() => buildOrderPayload({ attempt_id: 'att', amount_paise: 0 }, { bookingId: 'b', purpose: 'ADVANCE' }));

  const refund = buildRefundPayload({
    refund_id: 'refund-1',
    operation_key: 'refund:booking-1:LATE_CAPTURE:attempt-1',
    amount_paise: 10000,
    booking_id: 'booking-1',
  });
  assert.equal(refund.amount, 10000);
  assert.equal((refund.notes as Record<string, unknown>).operation_key, 'refund:booking-1:LATE_CAPTURE:attempt-1');
  assert.throws(() => buildRefundPayload({ refund_id: 'r', amount_paise: -5 }));
});

test('webhook redaction drops customer contact/payment instrument data', () => {
  const redacted = redactWebhookPayload({
    event: 'payment.captured',
    payload: {
      payment: {
        entity: {
          id: 'pay_1',
          order_id: 'order_1',
          status: 'captured',
          amount: 10000,
          currency: 'INR',
          email: 'customer@example.com',
          contact: '+919999999999',
          card: { last4: '1234' },
        },
      },
    },
  });
  assert.equal((redacted.payment as Record<string, unknown>).id, 'pay_1');
  assert.equal('email' in (redacted.payment as Record<string, unknown>), false);
  assert.equal('contact' in (redacted.payment as Record<string, unknown>), false);
  assert.equal('card' in (redacted.payment as Record<string, unknown>), false);
});
