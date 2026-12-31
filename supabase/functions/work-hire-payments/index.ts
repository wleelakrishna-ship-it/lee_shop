// Supabase Edge Function: work-hire-payments
//
// Handles authenticated customer payment operations and admin/service
// reconciliation/refund processing. Provider secrets stay in this runtime and
// are never returned to Flutter. Deploy with JWT verification disabled at the
// platform layer if using non-JWT secret keys; this function authenticates
// every request itself via Supabase Auth or constant-time service key match.

import {
  ApiError,
  attachPaymentResult,
  authenticateRequest,
  errorResponse,
  getBookingForUser,
  jsonResponse,
  normalizeRequestKey,
  readJsonBody,
  requireAdminPermission,
  requireString,
  serviceRpc,
  type AuthContext,
} from '../_shared/backend.ts';
import { readPaymentConfig } from '../_shared/config.ts';
import {
  buildOrderPayload,
  buildRefundPayload,
  chooseReconciliationPayment,
  mapPaymentOutcome,
  mapRefundOutcome,
  validateOrderResponse,
  validatePaymentAgainstAttempt,
  verifyPaymentSignature,
  type AttemptReference,
  type RazorpayPayment,
} from '../_shared/razorpay.ts';
import {
  ProviderError,
  createRazorpayOrder,
  createRazorpayRefund,
  fetchOrderPayments,
  fetchPaymentRefunds,
  fetchRazorpayOrder,
  fetchRazorpayPayment,
} from '../_shared/razorpay_api.ts';

type Json = Record<string, unknown>;

function asObject(value: unknown, label: string): Json {
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    throw new ApiError(502, 'BAD_GATEWAY', `Unexpected ${label} response.`);
  }
  return value as Json;
}

function mapProviderError(error: unknown): ApiError {
  if (error instanceof ProviderError) {
    if (error.providerCode === 'PROVIDER_NETWORK' || error.ambiguous) {
      return new ApiError(
        503,
        'PROVIDER_AMBIGUOUS',
        'The payment provider did not confirm the result. Check status before retrying.',
      );
    }
    if (error.status >= 400 && error.status < 500) {
      return new ApiError(
        409,
        'PROVIDER_REJECTED',
        'The payment provider rejected this request.',
      );
    }
    return new ApiError(
      503,
      'PROVIDER_UNAVAILABLE',
      'The payment provider is unavailable. Check status before retrying.',
    );
  }
  return error instanceof ApiError
    ? error
    : new ApiError(500, 'INTERNAL_ERROR', 'Something went wrong. Please try again.');
}

// ---------------------------------------------------------------------------
// Order creation
// ---------------------------------------------------------------------------
async function createOrder(auth: AuthContext, body: Json): Promise<Response> {
  if (auth.serviceRole || !auth.user) {
    throw new ApiError(403, 'FORBIDDEN', 'Only the signed-in customer can pay.');
  }
  const bookingId = requireString(body, 'booking_id', 8, 80);
  const purpose = requireString(body, 'purpose', 7, 10).toUpperCase();
  if (purpose !== 'ADVANCE' && purpose !== 'BALANCE') {
    throw new ApiError(422, 'VALIDATION_FAILED', 'Choose a valid payment purpose.');
  }
  const requestKey = normalizeRequestKey(body.request_key, 'order');
  const config = readPaymentConfig();
  const settings = asObject(
    await serviceRpc<Json>('work_hire_get_payment_settings', {}),
    'payment settings',
  );
  if (settings.provider !== 'razorpay' || settings.payment_mode !== 'test') {
    throw new ApiError(503, 'PAYMENTS_DISABLED', 'Test-mode payments are not enabled.');
  }

  const begun = asObject(
    await serviceRpc<Json>('work_hire_begin_gateway_order', {
      p_actor_id: auth.user.id,
      p_booking_id: bookingId,
      p_purpose: purpose,
      p_request_key: requestKey,
      p_provider: 'razorpay',
    }),
    'order begin',
  );
  const attemptId = String(begun.attempt_id ?? '');
  const existingOrderId = String(begun.gateway_order_id ?? '');
  const status = String(begun.status ?? '');
  if (!attemptId) {
    throw new ApiError(500, 'INTERNAL_ERROR', 'Could not create a payment attempt.');
  }
  if (existingOrderId || status === 'RECONCILIATION_REQUIRED' || status === 'CAPTURED') {
    return jsonResponse(200, { ...begun, gateway_key_id: config.keyId });
  }
  if (status !== 'CREATED') {
    return jsonResponse(200, { ...begun, gateway_key_id: config.keyId });
  }

  const attemptRef: AttemptReference = {
    attempt_id: attemptId,
    provider_order_id: null,
    amount_paise: Number(begun.amount_paise ?? 0),
    currency: String(begun.currency ?? 'INR'),
  };
  let providerOrder;
  try {
    providerOrder = await createRazorpayOrder(
      { keyId: config.keyId, keySecret: config.keySecret },
      buildOrderPayload(attemptRef, { bookingId, purpose }),
    );
  } catch (error) {
    if (error instanceof ProviderError && !error.ambiguous) {
      // Definite provider rejection: keep the failed attempt for audit and
      // allow an explicit retry to create a new attempt.
      await serviceRpc('work_hire_mark_gateway_order_failed', {
        p_actor_id: auth.user.id,
        p_booking_id: bookingId,
        p_attempt_id: attemptId,
        p_request_key: requestKey,
        p_reason: `${error.providerCode}: ${error.message}`,
      });
      throw mapProviderError(error);
    }
    // Timeout/ambiguous result: never retry order creation blindly.
    await serviceRpc('work_hire_mark_gateway_order_ambiguous', {
      p_actor_id: auth.user.id,
      p_booking_id: bookingId,
      p_attempt_id: attemptId,
      p_request_key: requestKey,
      p_reason: 'Provider order creation outcome is ambiguous. Reconcile before retrying.',
    });
    throw mapProviderError(error);
  }

  const match = validateOrderResponse(providerOrder, attemptRef);
  if (!match.ok) {
    await serviceRpc('work_hire_mark_gateway_order_ambiguous', {
      p_actor_id: auth.user.id,
      p_booking_id: bookingId,
      p_attempt_id: attemptId,
      p_request_key: requestKey,
      p_reason: match.reason ?? 'Provider order validation failed.',
    });
    throw new ApiError(503, 'PROVIDER_AMBIGUOUS', 'The provider order could not be verified. Reconcile before retrying.');
  }

  const attached = asObject(
    await serviceRpc<Json>('work_hire_attach_gateway_order', {
      p_actor_id: auth.user.id,
      p_booking_id: bookingId,
      p_attempt_id: attemptId,
      p_request_key: requestKey,
      p_provider_order_id: String(providerOrder.id),
    }),
    'order attach',
  );
  return jsonResponse(200, { ...attached, gateway_key_id: config.keyId });
}

// ---------------------------------------------------------------------------
// Verify checkout callback
// ---------------------------------------------------------------------------
async function loadOwnedBooking(
  auth: AuthContext,
  bookingId: string,
): Promise<Json> {
  return getBookingForUser(auth.token, bookingId);
}

async function verifyCheckout(auth: AuthContext, body: Json): Promise<Response> {
  if (auth.serviceRole || !auth.user) {
    throw new ApiError(403, 'FORBIDDEN', 'Only the signed-in customer can verify payment.');
  }
  const bookingId = requireString(body, 'booking_id', 8, 80);
  const attemptId = requireString(body, 'attempt_id', 8, 80);
  const returnedOrderId = requireString(body, 'razorpay_order_id', 1, 200);
  const paymentId = requireString(body, 'razorpay_payment_id', 1, 200);
  const signature = requireString(body, 'razorpay_signature', 16, 200);
  const requestKey = normalizeRequestKey(body.request_key, 'verify');
  const config = readPaymentConfig();

  const attempt = asObject(
    await serviceRpc<Json>('work_hire_get_attempt_for_verification', {
      p_actor_id: auth.user.id,
      p_booking_id: bookingId,
      p_attempt_id: attemptId,
    }),
    'payment attempt',
  );
  const storedOrderId = String(attempt.provider_order_id ?? '');
  if (!storedOrderId) {
    throw new ApiError(409, 'ORDER_NOT_READY', 'The payment order is not ready. Check status before retrying.');
  }
  if (returnedOrderId !== storedOrderId) {
    throw new ApiError(422, 'PAYMENT_SIGNATURE_INVALID', 'Payment verification failed.');
  }

  // Signature verification uses the order id stored on the server.
  const signatureOk = await verifyPaymentSignature(
    storedOrderId,
    paymentId,
    signature,
    config.keySecret,
  );
  if (!signatureOk) {
    throw new ApiError(422, 'PAYMENT_SIGNATURE_INVALID', 'Payment verification failed.');
  }

  let providerPayment: RazorpayPayment;
  try {
    providerPayment = await fetchRazorpayPayment(
      { keyId: config.keyId, keySecret: config.keySecret },
      paymentId,
    );
  } catch (error) {
    throw mapProviderError(error);
  }

  const match = validatePaymentAgainstAttempt(providerPayment, {
    attempt_id: attemptId,
    provider_order_id: storedOrderId,
    amount_paise: Number(attempt.amount_paise ?? 0),
    currency: String(attempt.currency ?? 'INR'),
  });
  let outcome: string;
  let reason: string | null = null;
  if (!match.ok) {
    outcome = 'RECONCILIATION_REQUIRED';
    reason = match.reason ?? 'Provider payment did not match the stored attempt.';
  } else {
    outcome = mapPaymentOutcome(providerPayment.status);
    if (outcome === 'RECONCILIATION_REQUIRED') {
      reason = `Provider returned payment status ${providerPayment.status ?? 'unknown'}.`;
    }
  }

  const result = asObject(
    await serviceRpc<Json>('work_hire_verify_gateway_payment', {
      p_actor_id: auth.user.id,
      p_booking_id: bookingId,
      p_attempt_id: attemptId,
      p_payment_id: paymentId,
      p_provider_status: String(providerPayment.status ?? ''),
      p_outcome: outcome,
      p_request_key: requestKey,
      p_reason: reason,
    }),
    'payment verification',
  );
  const booking = await loadOwnedBooking(auth, bookingId);
  return jsonResponse(200, attachPaymentResult(booking, result));
}

// ---------------------------------------------------------------------------
// Reconciliation (lost callback recovery and scheduled sweep)
// ---------------------------------------------------------------------------
async function reconcileAttempt(
  attempt: Json,
  auth: AuthContext | null,
  requestKey: string | null,
): Promise<Json | null> {
  const bookingId = String(attempt.booking_id ?? '');
  const attemptId = String(attempt.attempt_id ?? attempt.id ?? '');
  const orderId = String(attempt.provider_order_id ?? '');
  const status = String(attempt.status ?? '');
  if (!bookingId || !attemptId) return null;
  if (!orderId) {
    // Order creation was ambiguous; provider order id was never persisted.
    // Do not guess or create a duplicate order.
    return {
      attempt_id: attemptId,
      attempt_status: status || 'RECONCILIATION_REQUIRED',
      purpose: attempt.purpose,
      reconciliation_required: true,
    };
  }

  const config = readPaymentConfig();
  const authConfig = { keyId: config.keyId, keySecret: config.keySecret };
  let providerOrder;
  let payments: RazorpayPayment[];
  try {
    providerOrder = await fetchRazorpayOrder(authConfig, orderId);
    payments = await fetchOrderPayments(authConfig, orderId);
  } catch (error) {
    throw mapProviderError(error);
  }

  const orderMatch = validateOrderResponse(providerOrder, {
    attempt_id: attemptId,
    provider_order_id: orderId,
    amount_paise: Number(attempt.amount_paise ?? 0),
    currency: String(attempt.currency ?? 'INR'),
  });
  let outcome: string | null = null;
  let providerPayment: RazorpayPayment | null = null;
  let providerStatus = '';
  let reason: string | null = null;

  if (!orderMatch.ok) {
    outcome = 'RECONCILIATION_REQUIRED';
    reason = orderMatch.reason ?? 'Provider order does not match the local attempt.';
  } else {
    providerPayment = chooseReconciliationPayment(payments, {
      attempt_id: attemptId,
      provider_order_id: orderId,
      provider_payment_id: attempt.provider_payment_id
        ? String(attempt.provider_payment_id)
        : null,
      amount_paise: Number(attempt.amount_paise ?? 0),
      currency: String(attempt.currency ?? 'INR'),
    });
    if (!providerPayment) {
      // No payment yet on an ORDER_READY attempt stays ORDER_READY. Never mark
      // failed or paid by guess.
      if (status === 'CREATED' || status === 'ORDER_READY') {
        return {
          attempt_id: attemptId,
          attempt_status: status === 'CREATED' ? 'ORDER_READY' : status,
          purpose: attempt.purpose,
          reconciliation_required: false,
        };
      }
      if (status === 'PENDING' || status === 'AUTHORIZED') {
        return {
          attempt_id: attemptId,
          attempt_status: status,
          purpose: attempt.purpose,
          reconciliation_required: false,
        };
      }
      outcome = 'RECONCILIATION_REQUIRED';
      reason = 'Provider has no payment for an attempt marked as needing reconciliation.';
    } else {
      providerStatus = String(providerPayment.status ?? '');
      const paymentMatch = validatePaymentAgainstAttempt(providerPayment, {
        attempt_id: attemptId,
        provider_order_id: orderId,
        amount_paise: Number(attempt.amount_paise ?? 0),
        currency: String(attempt.currency ?? 'INR'),
      });
      if (!paymentMatch.ok) {
        outcome = 'RECONCILIATION_REQUIRED';
        reason = paymentMatch.reason ?? 'Provider payment does not match the local attempt.';
      } else {
        outcome = mapPaymentOutcome(providerStatus);
        if (outcome === 'RECONCILIATION_REQUIRED') {
          reason = `Provider returned payment status ${providerStatus || 'unknown'}.`;
        }
      }
    }
  }

  if (outcome === null) return null;
  const paymentId = providerPayment?.id ? String(providerPayment.id) : null;

  if (auth?.user) {
    return asObject(
      await serviceRpc<Json>('work_hire_reconcile_gateway_attempt', {
        p_actor_id: auth.user.id,
        p_booking_id: bookingId,
        p_attempt_id: attemptId,
        p_payment_id: paymentId,
        p_provider_status: providerStatus,
        p_outcome: outcome,
        p_reason: reason,
        p_request_key: requestKey ?? normalizeRequestKey(undefined, 'reconcile'),
      }),
      'reconciliation',
    );
  }
  return asObject(
    await serviceRpc<Json>('work_hire_reconcile_internal', {
      p_booking_id: bookingId,
      p_attempt_id: attemptId,
      p_payment_id: paymentId,
      p_provider_status: providerStatus,
      p_outcome: outcome,
      p_reason: reason,
      p_request_id: requestKey,
    }),
    'reconciliation',
  );
}

async function reconcileOne(auth: AuthContext, body: Json): Promise<Response> {
  if (auth.serviceRole || !auth.user) {
    throw new ApiError(403, 'FORBIDDEN', 'Sign in as the customer to reconcile this payment.');
  }
  const bookingId = requireString(body, 'booking_id', 8, 80);
  const attemptId = requireString(body, 'attempt_id', 8, 80);
  const requestKey = normalizeRequestKey(body.request_key, 'reconcile');
  const attempt = asObject(
    await serviceRpc<Json>('work_hire_get_attempt_for_verification', {
      p_actor_id: auth.user.id,
      p_booking_id: bookingId,
      p_attempt_id: attemptId,
    }),
    'payment attempt',
  );
  const result = await reconcileAttempt(
    {
      ...attempt,
      attempt_id: attemptId,
      booking_id: bookingId,
    },
    { ...auth, user: auth.user },
    requestKey,
  );
  if (!result) {
    throw new ApiError(409, 'RECONCILIATION_PENDING', 'Payment status could not be refreshed yet.');
  }
  const booking = await loadOwnedBooking(auth, bookingId);
  return jsonResponse(200, attachPaymentResult(booking, result));
}

async function reconcileDue(auth: AuthContext, body: Json): Promise<Response> {
  if (!auth.serviceRole) {
    throw new ApiError(
      403,
      'FORBIDDEN',
      'Scheduled reconciliation runs with the server service credential.',
    );
  }
  const rows = await serviceRpc<Json[]>('work_hire_list_attempts_for_reconciliation', {
    p_limit: Math.min(Math.max(Number(body.limit ?? 20) || 20, 1), 50),
  });
  const items = Array.isArray(rows) ? rows : [];
  const results: Json[] = [];
  for (const item of items) {
    try {
      const result = await reconcileAttempt(asObject(item, 'attempt'), null, null);
      results.push({ attempt_id: item.attempt_id, ok: true, result });
    } catch (error) {
      results.push({
        attempt_id: item.attempt_id,
        ok: false,
        error: error instanceof ApiError ? error.code : 'RECONCILIATION_FAILED',
      });
    }
  }
  return jsonResponse(200, { processed: results.length, results });
}

// ---------------------------------------------------------------------------
// Refund processing and reconciliation
// ---------------------------------------------------------------------------
function refundMatches(
  refund: Json,
  candidate: Record<string, unknown>,
): boolean {
  const providerId = String(refund.provider_refund_id ?? '');
  const operationKey = String(refund.operation_key ?? '');
  const candidateId = String(candidate.id ?? '');
  if (providerId && candidateId && providerId === candidateId) return true;
  const notes = (
    candidate.notes && typeof candidate.notes === 'object'
      ? (candidate.notes as Record<string, unknown>)
      : {}
  );
  const noteKey = String(notes.operation_key ?? '');
  if (operationKey && noteKey && noteKey === operationKey) return true;
  const receipt = String(candidate.receipt ?? '');
  const expectedReceipt = operationKey.slice(0, 40);
  return Boolean(expectedReceipt && receipt && receipt === expectedReceipt);
}

async function processRefunds(auth: AuthContext, body: Json): Promise<Response> {
  await requireAdminPermission(auth, 'refund.approve', Deno.env);
  const config = readPaymentConfig();
  const authConfig = { keyId: config.keyId, keySecret: config.keySecret };
  const claimed = await serviceRpc<Json[]>('work_hire_claim_refunds_for_processing', {
    p_limit: Math.min(Math.max(Number(body.limit ?? 10) || 10, 1), 50),
  });
  const rows = Array.isArray(claimed) ? claimed : [];
  const results: Json[] = [];

  for (const rowRef of rows) {
    const row = asObject(rowRef, 'refund claim');
    const refundId = String(row.refund_id ?? '');
    const paymentId = String(row.payment_id ?? '');
    try {
      const payload = buildRefundPayload({
        refund_id: refundId,
        operation_key: String(row.operation_key ?? ''),
        amount_paise: Number(row.amount_paise ?? 0),
        booking_id: String(row.booking_id ?? ''),
      });
      const refund = await createRazorpayRefund(authConfig, paymentId, payload);
      const outcome = mapRefundOutcome(refund.status);
      await serviceRpc('work_hire_record_gateway_refund_result', {
        p_refund_id: refundId,
        p_provider_refund_id: String(refund.id ?? ''),
        p_provider_status: String(refund.status ?? ''),
        p_outcome: outcome,
        p_failure_reason:
          outcome === 'RECONCILIATION_REQUIRED'
            ? `Provider returned refund status ${refund.status ?? 'unknown'}.`
            : null,
      });
      results.push({ refund_id: refundId, ok: true, outcome });
    } catch (error) {
      const ambiguous = !(error instanceof ProviderError) || error.ambiguous;
      if (ambiguous) {
        // Network/timeout/5xx: provider may have created the refund. Never
        // retry blindly; flag for reconciliation.
        await serviceRpc('work_hire_record_gateway_refund_result', {
          p_refund_id: refundId,
          p_provider_refund_id: null,
          p_provider_status: null,
          p_outcome: 'RECONCILIATION_REQUIRED',
          p_failure_reason:
            error instanceof ProviderError
              ? `${error.providerCode}: ${error.message}`
              : 'Refund request outcome is ambiguous.',
        }).catch(() => undefined);
      } else {
        await serviceRpc('work_hire_record_gateway_refund_result', {
          p_refund_id: refundId,
          p_provider_refund_id: null,
          p_provider_status: null,
          p_outcome: 'FAILED',
          p_failure_reason: `${error.providerCode}: ${error.message}`,
        }).catch(() => undefined);
      }
      results.push({ refund_id: refundId, ok: false, error: 'REFUND_REQUEST_UNCONFIRMED' });
    }
  }
  return jsonResponse(200, { claimed: rows.length, results });
}

async function reconcileRefunds(auth: AuthContext, body: Json): Promise<Response> {
  await requireAdminPermission(auth, 'payment.reconcile', Deno.env);
  const config = readPaymentConfig();
  const authConfig = { keyId: config.keyId, keySecret: config.keySecret };
  const listed = await serviceRpc<Json[]>('work_hire_list_refunds_for_reconciliation', {
    p_limit: Math.min(Math.max(Number(body.limit ?? 20) || 20, 1), 50),
  });
  const rows = Array.isArray(listed) ? listed : [];
  const results: Json[] = [];

  for (const rowRef of rows) {
    const row = asObject(rowRef, 'refund row');
    const refundId = String(row.refund_id ?? '');
    const paymentId = String(row.payment_id ?? '');
    try {
      const providerRefunds = await fetchPaymentRefunds(authConfig, paymentId);
      const candidates = providerRefunds as Record<string, unknown>[];
      const matched = candidates.find((candidate) => refundMatches(row, candidate));
      if (!matched) {
        results.push({ refund_id: refundId, ok: true, outcome: 'NOT_SEEN_YET' });
        continue;
      }
      const localRefundId = String(row.provider_refund_id ?? '');
      const matchedId = String(matched.id ?? '');
      if (localRefundId && matchedId && localRefundId !== matchedId) {
        // Two provider refunds matched one obligation: never mark processed;
        // flag for manual reconciliation using the service-only helper.
        await serviceRpc('_work_hire_reconciliation_case', {
          p_booking_id: row.booking_id,
          p_attempt_id: row.payment_attempt_id,
          p_refund_id: refundId,
          p_event_id: null,
          p_provider: 'razorpay',
          p_kind: 'REFUND_STATE_UNKNOWN',
          p_payment_id: paymentId,
          p_refund_ref: matchedId,
          p_amount_paise: Number(matched.amount ?? 0),
          p_details: 'Multiple provider refunds matched one local obligation.',
        }).catch(() => undefined);
        results.push({ refund_id: refundId, ok: false, error: 'MULTIPLE_PROVIDER_REFUNDS' });
        continue;
      }
      const outcome = mapRefundOutcome(String(matched.status ?? ''));
      await serviceRpc('work_hire_record_gateway_refund_result', {
        p_refund_id: refundId,
        p_provider_refund_id: matchedId,
        p_provider_status: String(matched.status ?? ''),
        p_outcome: outcome,
        p_failure_reason:
          outcome === 'FAILED'
            ? 'Provider reported the refund failed.'
            : outcome === 'RECONCILIATION_REQUIRED'
              ? `Provider returned refund status ${matched.status ?? 'unknown'}.`
              : null,
      });
      results.push({ refund_id: refundId, ok: true, outcome });
    } catch (error) {
      const code = error instanceof ApiError ? error.code : 'RECONCILIATION_FAILED';
      results.push({ refund_id: refundId, ok: false, error: code });
    }
  }
  return jsonResponse(200, { checked: rows.length, results });
}

// ---------------------------------------------------------------------------
// Admin refund request
// ---------------------------------------------------------------------------
async function adminRefund(auth: AuthContext, body: Json): Promise<Response> {
  await requireAdminPermission(auth, 'refund.request', Deno.env);
  let actorId = '';
  if (auth.serviceRole) {
    actorId = requireString(body, 'actor_id', 8, 80);
  } else if (auth.user) {
    actorId = auth.user.id;
  }
  const bookingId = requireString(body, 'booking_id', 8, 80);
  const amountRaw = body.amount_paise;
  const amount = typeof amountRaw === 'number' ? amountRaw : Number(amountRaw);
  if (!Number.isInteger(amount) || amount <= 0 || amount > 1000000000) {
    throw new ApiError(422, 'VALIDATION_FAILED', 'Enter a valid refund amount in paise.');
  }
  const reason = typeof body.reason === 'string' ? body.reason.trim() : '';
  if (reason.length < 3 || reason.length > 500) {
    throw new ApiError(422, 'VALIDATION_FAILED', 'Enter a refund reason (3 to 500 characters).');
  }
  const requestKey = normalizeRequestKey(body.request_key, 'admin_refund');
  const result = await serviceRpc<Json>('work_hire_admin_request_refund', {
    p_actor_id: actorId,
    p_booking_id: bookingId,
    p_amount_paise: amount,
    p_reason: reason,
    p_request_key: requestKey,
  });
  return jsonResponse(200, result);
}

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    if (req.method !== 'POST') {
      return jsonResponse(405, {
        error: { code: 'METHOD_NOT_ALLOWED', message: 'Use POST.' },
      });
    }
    const auth = await authenticateRequest(req, { allowService: true });
    const body = await readJsonBody(req);
    const action = requireString(body, 'action', 3, 40);
    switch (action) {
      case 'create_order':
        return await createOrder(auth, body);
      case 'verify':
        return await verifyCheckout(auth, body);
      case 'reconcile':
        return await reconcileOne(auth, body);
      case 'reconcile_due':
        return await reconcileDue(auth, body);
      case 'process_refunds':
        return await processRefunds(auth, body);
      case 'reconcile_refunds':
        return await reconcileRefunds(auth, body);
      case 'admin_refund':
        return await adminRefund(auth, body);
      default:
        throw new ApiError(404, 'UNKNOWN_ACTION', 'Unknown payment action.');
    }
  } catch (error) {
    return errorResponse(error);
  }
});
