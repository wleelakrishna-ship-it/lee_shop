// Supabase Edge Function: work-hire-webhook
//
// Receives Razorpay webhooks. The raw request bytes are verified with the
// dedicated webhook secret before any parsing/business action. Verified events
// are durably accepted into the work_gateway_events inbox with dedupe on
// (provider, event_id); duplicate deliveries are acknowledged without
// reprocessing. Deploy with --no-verify-jwt (Razorpay does not send a Supabase
// JWT); signature verification is the authentication for this endpoint.

import {
  ApiError,
  errorResponse,
  jsonResponse,
  serviceRpc,
} from '../_shared/backend.ts';
import { ConfigError, readPaymentConfig, readWebhookConfig } from '../_shared/config.ts';
import {
  redactWebhookPayload,
  sha256Hex,
  verifyWebhookSignature,
  type RazorpayPayment,
} from '../_shared/razorpay.ts';
import {
  ProviderError,
  fetchOrderPayments,
} from '../_shared/razorpay_api.ts';

type Json = Record<string, unknown>;

function asObject(value: unknown): Json | null {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
  return value as Json;
}

function asNumber(value: unknown): number | null {
  if (typeof value === 'number' && Number.isInteger(value) && value >= 0) {
    return value;
  }
  return null;
}

function asString(value: unknown): string | null {
  return typeof value === 'string' && value.trim() ? value.trim() : null;
}

Deno.serve(async (req: Request): Promise<Response> => {
  try {
    if (req.method !== 'POST') {
      return jsonResponse(405, {
        error: { code: 'METHOD_NOT_ALLOWED', message: 'Use POST.' },
      });
    }

    const config = readWebhookConfig();
    let rawBytes: Uint8Array;
    try {
      rawBytes = new Uint8Array(await req.arrayBuffer());
    } catch (_error) {
      throw new ApiError(400, 'INVALID_BODY', 'Webhook body could not be read.');
    }
    const signature = (req.headers.get('x-razorpay-signature') ?? '').trim();
    if (!signature) {
      throw new ApiError(401, 'INVALID_SIGNATURE', 'Missing webhook signature.');
    }
    const valid = await verifyWebhookSignature(rawBytes, signature, config.webhookSecret);
    if (!valid) {
      throw new ApiError(401, 'INVALID_SIGNATURE', 'Webhook signature verification failed.');
    }

    let parsed: unknown;
    try {
      parsed = JSON.parse(new TextDecoder().decode(rawBytes));
    } catch (_error) {
      throw new ApiError(400, 'INVALID_BODY', 'Webhook body is not valid JSON.');
    }
    const event = asObject(parsed);
    if (!event) {
      throw new ApiError(400, 'INVALID_BODY', 'Webhook body must be a JSON object.');
    }
    const eventType = asString(event.event);
    const headerEventId = (req.headers.get('x-razorpay-event-id') ?? '').trim();
    const eventId = headerEventId || asString(event.id);
    if (!eventType || !eventId) {
      throw new ApiError(400, 'INVALID_BODY', 'Webhook event id/type is missing.');
    }
    if (eventId.length > 200 || eventType.length > 120) {
      throw new ApiError(400, 'INVALID_BODY', 'Webhook event metadata is too long.');
    }

    const payloadHash = await sha256Hex(rawBytes);
    const redacted = redactWebhookPayload(event);
    const ingested = asObject(
      await serviceRpc<Json>('work_hire_ingest_gateway_event', {
        p_provider: 'razorpay',
        p_event_id: eventId,
        p_event_type: eventType,
        p_payload_hash: payloadHash,
        p_redacted_payload: redacted,
      }),
    );
    if (!ingested) {
      throw new ApiError(500, 'INTERNAL_ERROR', 'Webhook could not be accepted.');
    }
    const rowId = String(ingested.event_row_id ?? '');
    const inboxStatus = String(ingested.status ?? '');
    // Durable acceptance is complete from here on. Duplicate/terminal events
    // are acknowledged without repeating business actions.
    if (inboxStatus === 'PROCESSED' || inboxStatus === 'IGNORED') {
      return jsonResponse(200, { received: true, duplicate: true, status: inboxStatus });
    }
    if (inboxStatus === 'DEAD_LETTER') {
      return jsonResponse(200, { received: true, duplicate: true, status: 'dead_letter' });
    }

    const payload = asObject(event.payload) ?? {};
    const paymentEntity = asObject(asObject(payload.payment)?.entity);
    const refundEntity = asObject(asObject(payload.refund)?.entity);
    const orderEntity = asObject(asObject(payload.order)?.entity);

    let payment: Json | null = paymentEntity;
    // order.paid may not include a payment entity. Query the provider's
    // payments for the order so we never mark capture from order metadata alone.
    if (!payment && (eventType === 'order.paid' || eventType === 'order.payment.captured')) {
      const orderId = asString(orderEntity?.id);
      if (orderId) {
        try {
          const paymentConfig = readPaymentConfig();
          const payments = await fetchOrderPayments(
            { keyId: paymentConfig.keyId, keySecret: paymentConfig.keySecret },
            orderId,
          );
          const captured = payments.find((p: RazorpayPayment) =>
            String(p.status ?? '').toLowerCase() === 'captured'
          );
          payment = captured ? (captured as unknown as Json) : null;
        } catch (_error) {
          // Provider lookup failed; process the event below with what we have
          // so it is either flagged or failed safely, never guessed.
          payment = null;
        }
      }
    }

    const orderId = asString(payment?.order_id) ?? asString(orderEntity?.id);
    const paymentId = asString(payment?.id);
    const refundId = asString(refundEntity?.id);
    const refundPaymentId =
      asString(refundEntity?.payment_id) ?? asString(payment?.id);

    try {
      const processed = await serviceRpc<Json>('work_hire_process_gateway_event', {
        p_event_row_id: rowId,
        p_event_type: eventType,
        p_order_id: orderId,
        p_payment_id: paymentId,
        p_payment_status: asString(payment?.status),
        p_payment_amount_paise: asNumber(payment?.amount),
        p_currency: asString(payment?.currency),
        p_refund_id: refundId,
        p_refund_amount_paise: asNumber(refundEntity?.amount),
        p_refund_payment_id: refundPaymentId,
        p_refund_status: asString(refundEntity?.status),
      });
      return jsonResponse(200, {
        received: true,
        duplicate: Boolean(processed.duplicate),
        status: String(processed.status ?? 'PROCESSED'),
      });
    } catch (error) {
      // The event is already durably stored. Mark failure for retry/dead-letter
      // visibility and return 5xx so Razorpay redelivers when not dead-lettered.
      let failureStatus = 'FAILED';
      try {
        const marked = asObject(
          await serviceRpc<Json>('work_hire_mark_gateway_event_failed', {
            p_event_row_id: rowId,
            p_error_code:
              error instanceof ApiError ? error.code : 'WEBHOOK_PROCESSING_FAILED',
            p_permanent: false,
          }),
        );
        failureStatus = String(marked?.status ?? 'FAILED');
      } catch (_markError) {
        failureStatus = 'FAILED';
      }
      if (failureStatus === 'DEAD_LETTER') {
        return jsonResponse(200, {
          received: true,
          status: 'dead_letter',
          alert: 'Event moved to dead letter for manual reconciliation.',
        });
      }
      throw new ApiError(
        503,
        'EVENT_PROCESSING_FAILED',
        'Webhook accepted but not processed yet; retry is safe.',
      );
    }
  } catch (error) {
    if (error instanceof ConfigError) {
      return jsonResponse(503, {
        error: {
          code: 'PAYMENTS_DISABLED',
          message: 'Test-mode payments are not configured on the server.',
        },
      });
    }
    return errorResponse(error);
  }
});
