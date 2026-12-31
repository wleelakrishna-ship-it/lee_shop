import type {
  RazorpayOrder,
  RazorpayPayment,
  RazorpayRefund,
} from './razorpay.ts';

const RAZORPAY_BASE_URL = 'https://api.razorpay.com/v1';

export class ProviderError extends Error {
  readonly status: number;
  readonly ambiguous: boolean;
  readonly providerCode: string;

  constructor(message: string, options: { status?: number; ambiguous?: boolean; providerCode?: string } = {}) {
    super(message);
    this.name = 'ProviderError';
    this.status = options.status ?? 0;
    this.ambiguous = options.ambiguous ?? false;
    this.providerCode = options.providerCode ?? 'PROVIDER_ERROR';
  }
}

export interface RazorpayAuth {
  keyId: string;
  keySecret: string;
}

function basicAuth(auth: RazorpayAuth): string {
  return `Basic ${btoa(`${auth.keyId}:${auth.keySecret}`)}`;
}

async function providerRequest<T>(
  auth: RazorpayAuth,
  method: 'GET' | 'POST',
  path: string,
  body?: Record<string, unknown>,
): Promise<T> {
  let response: Response;
  try {
    response = await fetch(`${RAZORPAY_BASE_URL}${path}`, {
      method,
      headers: {
        Authorization: basicAuth(auth),
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(15000),
    });
  } catch (_error) {
    // A network error/timeout on a mutating call is ambiguous: the provider may
    // have processed it, so callers must reconcile instead of retrying blindly.
    throw new ProviderError('Payment provider request could not be completed.', {
      ambiguous: true,
      providerCode: 'PROVIDER_NETWORK',
    });
  }

  let parsed: unknown = null;
  const text = await response.text();
  if (text) {
    try {
      parsed = JSON.parse(text);
    } catch (_error) {
      if (response.ok) {
        throw new ProviderError('Payment provider returned an unexpected response.', {
          status: response.status,
          ambiguous: true,
          providerCode: 'PROVIDER_MALFORMED_RESPONSE',
        });
      }
    }
  }

  if (!response.ok) {
    const errorObj = ((parsed as Record<string, unknown> | null)?.error ??
      {}) as Record<string, unknown>;
    const code = typeof errorObj.code === 'string' ? errorObj.code : 'PROVIDER_HTTP_ERROR';
    // 429/5xx (and any malformed 2xx) are treated as ambiguous for mutations.
    const ambiguous = response.status >= 500 || response.status === 429;
    throw new ProviderError('Payment provider rejected or failed the request.', {
      status: response.status,
      ambiguous,
      providerCode: code.slice(0, 80),
    });
  }

  if (parsed === null || typeof parsed !== 'object') {
    throw new ProviderError('Payment provider returned an empty response.', {
      status: response.status,
      ambiguous: true,
      providerCode: 'PROVIDER_EMPTY_RESPONSE',
    });
  }
  return parsed as T;
}

export function createRazorpayOrder(
  auth: RazorpayAuth,
  payload: Record<string, unknown>,
): Promise<RazorpayOrder> {
  return providerRequest<RazorpayOrder>(auth, 'POST', '/orders', payload);
}

export function fetchRazorpayOrder(
  auth: RazorpayAuth,
  orderId: string,
): Promise<RazorpayOrder> {
  return providerRequest<RazorpayOrder>(
    auth,
    'GET',
    `/orders/${encodeURIComponent(orderId)}`,
  );
}

export function fetchRazorpayPayment(
  auth: RazorpayAuth,
  paymentId: string,
): Promise<RazorpayPayment> {
  return providerRequest<RazorpayPayment>(
    auth,
    'GET',
    `/payments/${encodeURIComponent(paymentId)}`,
  );
}

export async function fetchOrderPayments(
  auth: RazorpayAuth,
  orderId: string,
): Promise<RazorpayPayment[]> {
  const response = await providerRequest<{ items?: RazorpayPayment[] }>(
    auth,
    'GET',
    `/orders/${encodeURIComponent(orderId)}/payments`,
  );
  return Array.isArray(response.items) ? response.items : [];
}

export function createRazorpayRefund(
  auth: RazorpayAuth,
  paymentId: string,
  payload: Record<string, unknown>,
): Promise<RazorpayRefund> {
  return providerRequest<RazorpayRefund>(
    auth,
    'POST',
    `/payments/${encodeURIComponent(paymentId)}/refund`,
    payload,
  );
}

export function fetchRazorpayRefund(
  auth: RazorpayAuth,
  refundId: string,
): Promise<RazorpayRefund> {
  return providerRequest<RazorpayRefund>(
    auth,
    'GET',
    `/refunds/${encodeURIComponent(refundId)}`,
  );
}

export async function fetchPaymentRefunds(
  auth: RazorpayAuth,
  paymentId: string,
): Promise<RazorpayRefund[]> {
  const response = await providerRequest<{ items?: RazorpayRefund[] }>(
    auth,
    'GET',
    `/payments/${encodeURIComponent(paymentId)}/refunds`,
  );
  return Array.isArray(response.items) ? response.items : [];
}
